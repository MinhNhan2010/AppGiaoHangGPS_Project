-- Migration: Nearest-driver concentric dispatch & Driver/Admin Community Chat
begin;

-- ============================================================================
-- PART 1: DRIVER & ADMIN COMMUNITY CHAT ROOM
-- ============================================================================

create table if not exists public.delivery_driver_community_messages (
  id uuid primary key default gen_random_uuid(),
  author_id uuid not null references auth.users(id) on delete cascade,
  author_name text not null check (length(btrim(author_name)) between 1 and 120),
  author_role text not null check (author_role in ('driver', 'operator', 'merchant', 'customer')),
  topic text not null default 'general' check (topic in ('general', 'traffic', 'support', 'dispatch')),
  body text not null check (length(btrim(body)) between 1 and 1000),
  pinned boolean not null default false,
  created_at timestamptz not null default now()
);

create index if not exists delivery_driver_community_messages_topic_idx
  on public.delivery_driver_community_messages(pinned desc, created_at desc);

alter table public.delivery_driver_community_messages enable row level security;
revoke all on table public.delivery_driver_community_messages from public, anon, authenticated;

create or replace function public.delivery_driver_community(
  p_action text,
  p_payload jsonb default '{}'::jsonb
) returns jsonb
language plpgsql security definer set search_path='' as $$
declare
  uid uuid := auth.uid();
  a public.delivery_cloud_accounts;
  is_op boolean := public.delivery_is_operator();
  is_driver boolean := false;
  d jsonb := coalesce(p_payload, '{}'::jsonb);
  v_topic text;
  v_body text;
  v_pinned boolean := false;
  v_msg_id uuid;
  v_role text := 'customer';
  v_name text := 'Thành viên GHST';
  v_messages jsonb;
  inserted_row public.delivery_driver_community_messages;
begin
  if uid is null then
    raise sqlstate 'PT401' using message = 'Cần đăng nhập.';
  end if;
  select * into a from public.delivery_cloud_accounts where user_id = uid;
  is_driver := coalesce(public.delivery_cloud_has_membership(uid, 'driver'), false)
    or coalesce(a.role = 'driver', false);

  if not is_op and (not found or a.blocked) then
    raise sqlstate 'PT403' using message = 'Tài khoản cần được kích hoạt và không bị khóa.';
  end if;

  if jsonb_typeof(d) is distinct from 'object' or octet_length(d::text) > 4000 then
    raise sqlstate 'PT400' using message = 'Dữ liệu trò chuyện cộng đồng không hợp lệ.';
  end if;

  if p_action = 'list' then
    v_topic := nullif(btrim(coalesce(d->>'topic', '')), '');
    select coalesce(jsonb_agg(jsonb_build_object(
      'id', m.id,
      'author_id', m.author_id,
      'author_name', m.author_name,
      'author_role', m.author_role,
      'topic', m.topic,
      'body', m.body,
      'pinned', m.pinned,
      'created_at', m.created_at
    ) order by m.pinned desc, m.created_at asc), '[]'::jsonb)
    into v_messages
    from (
      select * from public.delivery_driver_community_messages
      where v_topic is null or v_topic = 'all' or topic = v_topic
      order by pinned desc, created_at desc
      limit 80
    ) m;
    return jsonb_build_object('messages', v_messages);
  elsif p_action = 'send' then
    v_topic := coalesce(nullif(btrim(d->>'topic'), ''), 'general');
    if v_topic not in ('general', 'traffic', 'support', 'dispatch') then
      raise sqlstate 'PT400' using message = 'Chủ đề không hợp lệ.';
    end if;
    v_body := btrim(coalesce(d->>'body', ''));
    if length(v_body) < 1 or length(v_body) > 1000 then
      raise sqlstate 'PT400' using message = 'Nội dung tin nhắn cần từ 1 đến 1000 ký tự.';
    end if;
    if (select count(*) from public.delivery_driver_community_messages
        where author_id = uid and created_at > now() - interval '1 minute') >= 15 then
      raise sqlstate 'PT429' using message = 'Bạn đang gửi tin nhắn quá nhanh.';
    end if;

    v_role := case
      when is_op then 'operator'
      when is_driver then 'driver'
      when coalesce(public.delivery_cloud_has_membership(uid, 'merchant'), false) then 'merchant'
      else 'customer'
    end;
    v_name := coalesce(nullif(btrim(a.full_name), ''), case when is_op then 'Điều hành viên GHST' else 'Đối tác GHST' end);
    v_pinned := is_op and coalesce((d->>'pinned')::boolean, false);

    insert into public.delivery_driver_community_messages(
      author_id, author_name, author_role, topic, body, pinned
    ) values (
      uid, v_name, v_role, v_topic, v_body, v_pinned
    ) returning * into inserted_row;

    return jsonb_build_object(
      'message', jsonb_build_object(
        'id', inserted_row.id,
        'author_id', inserted_row.author_id,
        'author_name', inserted_row.author_name,
        'author_role', inserted_row.author_role,
        'topic', inserted_row.topic,
        'body', inserted_row.body,
        'pinned', inserted_row.pinned,
        'created_at', inserted_row.created_at
      )
    );
  elsif p_action = 'toggle_pin' then
    if not is_op then
      raise sqlstate 'PT403' using message = 'Chỉ quản trị viên mới có quyền ghim thông báo.';
    end if;
    v_msg_id := (d->>'message_id')::uuid;
    update public.delivery_driver_community_messages
      set pinned = coalesce((d->>'pinned')::boolean, not pinned)
      where id = v_msg_id
      returning * into inserted_row;
    if not found then
      raise sqlstate 'PT404' using message = 'Không tìm thấy tin nhắn.';
    end if;
    return jsonb_build_object('ok', true, 'id', inserted_row.id, 'pinned', inserted_row.pinned);
  else
    raise sqlstate 'PT400' using message = 'Hành động cộng đồng không hợp lệ.';
  end if;
end; $$;

revoke all on function public.delivery_driver_community(text, jsonb) from public, anon;
grant execute on function public.delivery_driver_community(text, jsonb) to authenticated;

-- ============================================================================
-- PART 2: NEAREST-DRIVER PRIORITY RINGS (2 / 4 / 8 KM) + SLA WAIT BONUS
-- ============================================================================

create or replace function public.delivery_match_driver_offer_for_order(p_order_id uuid) returns uuid
language plpgsql security definer set search_path='' as $$
declare
  o public.delivery_cloud_orders;
  v_existing uuid;
  v_pickup_lat double precision;
  v_pickup_lng double precision;
  v_prefer_ev boolean;
  v_order_vehicle text;
  v_wait_bonus numeric := 0;
  v_tier integer;
  cand record;
  v_offer_id uuid;
  v_earning bigint;
begin
  if p_order_id is null then return null; end if;

  update public.delivery_driver_offers
    set state = 'expired', responded_at = coalesce(responded_at, now())
    where state = 'pending' and expires_at <= now();

  select * into o from public.delivery_cloud_orders where id = p_order_id;
  if not found
     or o.status <> 'searching'
     or not o.merchant_ready
     or o.driver_id is not null
     or o.fulfillment_provider is not null
     or jsonb_typeof(o.details->'pickup_lat') <> 'number'
     or jsonb_typeof(o.details->'pickup_lng') <> 'number' then
    return null;
  end if;

  if exists (
    select 1 from public.delivery_payment_transactions
    where order_id = o.id and status in ('CREATING', 'PENDING', 'REVIEW')
  ) then
    return null;
  end if;

  select id into v_existing
    from public.delivery_driver_offers
    where order_id = o.id and state = 'pending' and expires_at > now()
    order by created_at desc
    limit 1;
  if v_existing is not null then
    return v_existing;
  end if;

  v_pickup_lat := (o.details->>'pickup_lat')::double precision;
  v_pickup_lng := (o.details->>'pickup_lng')::double precision;
  v_prefer_ev := coalesce((o.details->>'prefer_ev')::boolean, false);
  v_order_vehicle := public.delivery_order_vehicle_type(o.details);
  v_earning := round(greatest(0, o.shipping_fee) * 0.80)::bigint;
  v_wait_bonus := least(20.0, greatest(0.0, extract(epoch from (now() - o.created_at)) / 30.0));

  foreach v_tier in array array[2, 4, 8] loop
    select
      dp.user_id,
      dist_m,
      round(
        greatest(0.0, 100.0 - (dist_m / 80.0))
        + v_wait_bonus
        + coalesce(rt.avg_rating, 4.8) * 6.0
        + case when v_prefer_ev and dp.vehicle_type = 'ev_scooter' then 12.0 else 0.0 end
        + case when coalesce(dw.balance, 0) >= 0 then 5.0 else -15.0 end
      , 2) as match_score
    into cand
    from public.delivery_driver_presence dp
    join public.delivery_cloud_accounts da on da.user_id = dp.user_id and not da.blocked
    left join public.delivery_driver_wallets dw on dw.user_id = dp.user_id
    left join lateral (
      select avg(pr.rating)::numeric as avg_rating
      from public.delivery_partner_reviews pr
      where pr.target_kind = 'driver' and pr.driver_id = dp.user_id and not pr.hidden
    ) rt on true
    cross join lateral (
      select public.delivery_haversine_meters(dp.latitude, dp.longitude, v_pickup_lat, v_pickup_lng) as dist_m
    ) geo
    where dp.is_online
      and dp.last_seen_at >= now() - interval '20 minutes'
      and dp.user_id <> o.owner_id
      and (o.merchant_id is null or dp.user_id <> o.merchant_id)
      and public.delivery_cloud_has_membership(dp.user_id, 'driver')
      and public.delivery_vehicle_can_serve(dp.vehicle_type, v_order_vehicle)
      and geo.dist_m <= v_tier * 1000
      and not exists (
        select 1 from public.delivery_cloud_orders active_o
        where active_o.driver_id = dp.user_id
          and active_o.status not in ('delivered', 'returned', 'cancelled')
      )
      and not exists (
        select 1 from public.delivery_driver_offers cur_off
        where cur_off.driver_id = dp.user_id
          and cur_off.state = 'pending'
          and cur_off.expires_at > now()
      )
      and not exists (
        select 1 from public.delivery_driver_offers prev_off
        where prev_off.order_id = o.id
          and prev_off.driver_id = dp.user_id
          and prev_off.state in ('rejected', 'expired')
          and prev_off.created_at >= now() - interval '10 minutes'
      )
    order by geo.dist_m asc, match_score desc, dp.updated_at asc
    limit 1;

    if cand.user_id is not null then
      insert into public.delivery_driver_offers(
        order_id, driver_id, state, distance_meters, radius_tier_km,
        estimated_earning, score, expires_at
      ) values (
        o.id, cand.user_id, 'pending', cand.dist_m, v_tier,
        v_earning, cand.match_score, now() + interval '28 seconds'
      ) returning id into v_offer_id;

      perform public.delivery_emit_notification(
        cand.user_id,
        'shipping',
        'driver_offer',
        'Cuốc ưu tiên gần bạn cách ' || round((cand.dist_m / 1000.0)::numeric, 1) || ' km · 28s nhận ngay',
        'Thu nhập dự kiến +' || v_earning || ' đ · Mã đơn ' || o.tracking_code,
        'cloud_order',
        o.id,
        jsonb_build_object(
          'offer_id', v_offer_id,
          'tracking_code', o.tracking_code,
          'distance_meters', cand.dist_m,
          'estimated_earning', v_earning,
          'radius_tier_km', v_tier
        )
      );
      return v_offer_id;
    end if;
  end loop;

  return null;
end; $$;

revoke all on function public.delivery_match_driver_offer_for_order(uuid) from public, anon, authenticated;

create table if not exists public.delivery_simulated_qr_payments (
  id uuid primary key default gen_random_uuid(),
  order_id uuid not null references public.delivery_cloud_orders(id) on delete cascade,
  payer_id uuid not null references auth.users(id) on delete cascade,
  scope text not null check (scope in ('freight', 'cod', 'bundle')),
  amount integer not null check (amount >= 0),
  bank_bin text not null default '970436',
  bank_short_name text not null default 'Vietcombank',
  tx_reference text not null unique,
  qr_payload text not null default '',
  created_at timestamptz not null default now()
);

create index if not exists idx_delivery_simulated_qr_payments_order
  on public.delivery_simulated_qr_payments (order_id, created_at desc);

alter table public.delivery_simulated_qr_payments enable row level security;

create or replace function public.delivery_simulated_order_qr_pay(
  p_action text,
  p_payload jsonb default '{}'::jsonb
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid uuid := auth.uid();
  v_order_id uuid;
  v_order public.delivery_cloud_orders%rowtype;
  v_scope text;
  v_amount integer;
  v_bank_bin text;
  v_bank_name text;
  v_tx_ref text;
  v_qr_payload text;
  v_receipt public.delivery_simulated_qr_payments%rowtype;
  v_receipts jsonb := '[]'::jsonb;
begin
  if v_uid is null then
    raise exception 'Chưa xác thực người dùng.' using errcode = 'PT401';
  end if;

  begin
    v_order_id := nullif(trim(coalesce(p_payload->>'order_id', '')), '')::uuid;
  exception when others then
    raise exception 'Mã đơn hàng không hợp lệ.' using errcode = 'PT400';
  end;
  if v_order_id is null then
    raise exception 'Thiếu mã đơn hàng.' using errcode = 'PT400';
  end if;

  select * into v_order
    from public.delivery_cloud_orders
    where id = v_order_id
    for update;
  if v_order.id is null then
    raise exception 'Không tìm thấy đơn hàng.' using errcode = 'PT404';
  end if;

  if v_order.owner_id <> v_uid
     and coalesce(v_order.merchant_id, '00000000-0000-0000-0000-000000000000'::uuid) <> v_uid
     and coalesce(v_order.driver_id, '00000000-0000-0000-0000-000000000000'::uuid) <> v_uid
     and not public.delivery_cloud_is_operator() then
    raise exception 'Bạn không có quyền truy cập QR thanh toán của đơn hàng này.' using errcode = 'PT403';
  end if;

  if p_action = 'status' then
    select coalesce(jsonb_agg(row_to_json(r) order by r.created_at desc), '[]'::jsonb)
      into v_receipts
      from public.delivery_simulated_qr_payments r
      where r.order_id = v_order.id;
    return jsonb_build_object(
      'ok', true,
      'payment_status', v_order.payment_status,
      'cash_collected_fee', v_order.cash_collected_fee,
      'cash_collected_cod', v_order.cash_collected_cod,
      'receipts', v_receipts
    );
  end if;

  if p_action = 'confirm' then
    v_scope := coalesce(nullif(trim(p_payload->>'scope'), ''), 'bundle');
    if v_scope not in ('freight', 'cod', 'bundle') then
      raise exception 'Phạm vi thanh toán QR không hợp lệ.' using errcode = 'PT400';
    end if;
    v_amount := greatest(0, coalesce((p_payload->>'amount')::integer, 0));
    v_bank_bin := left(coalesce(nullif(trim(p_payload->>'bank_bin'), ''), '970436'), 16);
    v_bank_name := left(coalesce(nullif(trim(p_payload->>'bank_short_name'), ''), 'Vietcombank'), 40);
    v_tx_ref := left(coalesce(nullif(trim(p_payload->>'tx_reference'), ''), 'SIM-QR-' || replace(v_order.id::text, '-', '')), 80);
    v_qr_payload := left(coalesce(p_payload->>'qr_payload', ''), 512);

    insert into public.delivery_simulated_qr_payments (
      order_id, payer_id, scope, amount, bank_bin, bank_short_name, tx_reference, qr_payload
    ) values (
      v_order.id, v_uid, v_scope, v_amount, v_bank_bin, v_bank_name, v_tx_ref, v_qr_payload
    )
    on conflict (tx_reference) do update
      set created_at = public.delivery_simulated_qr_payments.created_at
    returning * into v_receipt;

    update public.delivery_cloud_orders
      set payment_status = case
            when v_scope in ('freight', 'bundle')
              and coalesce(payment_status, 'UNPAID') <> 'PAID'
              and coalesce(cash_collected_fee, 0) <= 0
              then 'PAID'
            else payment_status
          end,
          cash_collected_cod = case
            when v_scope in ('cod', 'bundle') and coalesce(cod_amount, 0) > 0
              then cod_amount
            else cash_collected_cod
          end,
          cash_collected_at = case
            when v_scope in ('cod', 'bundle') and coalesce(cod_amount, 0) > 0
              then coalesce(cash_collected_at, now())
            else cash_collected_at
          end
      where id = v_order.id
      returning * into v_order;

    return jsonb_build_object(
      'ok', true,
      'receipt', row_to_json(v_receipt),
      'payment_status', v_order.payment_status,
      'cash_collected_cod', v_order.cash_collected_cod
    );
  end if;

  raise exception 'Hành động QR thanh toán giả lập không hợp lệ.' using errcode = 'PT400';
end;
$$;

revoke all on function public.delivery_simulated_order_qr_pay(text, jsonb) from public, anon;
grant execute on function public.delivery_simulated_order_qr_pay(text, jsonb) to authenticated;

commit;
