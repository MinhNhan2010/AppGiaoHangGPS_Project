import assert from 'node:assert/strict';
import test from 'node:test';

import { buildOperationalInsightsForAi } from './ai-assistant.mjs';

test('buildOperationalInsightsForAi aggregates SLA, hotspots, green CO2, and 3-way reconciliation', () => {
  const now = Date.parse('2026-12-07T13:00:00.000Z');
  const orders = [
    {
      id: '111',
      tracking_code: 'CL-SLA-01',
      status: 'searching',
      updated_at: '2026-12-07T12:20:00.000Z',
      distance_meters: 5000,
      details: { pickup_address: '12 Nguyễn Huệ, Quận 1, TP.HCM', prefer_ev: true },
    },
    {
      id: '222',
      tracking_code: 'CL-SLA-02',
      status: 'accepted',
      updated_at: '2026-12-07T12:35:00.000Z',
      details: { pickup_address: '45 Lê Lợi, Quận 1, TP.HCM', stops_count: 2 },
    },
    {
      id: '333',
      tracking_code: 'CL-OK-03',
      status: 'searching',
      updated_at: '2026-12-07T12:55:00.000Z',
      details: { pickup_address: '99 Điện Biên Phủ, Bình Thạnh, TP.HCM' },
    },
    {
      id: '444',
      tracking_code: 'CL-DEL-UNSETTLED',
      status: 'delivered',
      payable_fee: 30000,
      payment_status: 'UNPAID',
      cash_collected_fee: 0,
      cod_amount: 150000,
      cash_collected_cod: 50000,
      details: { pickup_address: 'Quận 7, TP.HCM' },
    },
  ];

  const insights = buildOperationalInsightsForAi(orders, now);
  assert.equal(insights.sla_summary.total_orders, 4);
  assert.equal(insights.sla_summary.delayed_over_15m_count, 2);
  assert.deepEqual(insights.sla_summary.sample_delayed_codes, ['CL-SLA-01', 'CL-SLA-02']);
  assert.equal(insights.sla_summary.top_delayed_areas[0].area, 'Quận 1');
  assert.equal(insights.hotspot_summary.searching_count, 2);
  assert.equal(insights.hotspot_summary.top_pickup_hotspots[0].area, 'Quận 1');
  assert.equal(insights.green_summary.ev_orders, 1);
  assert.equal(insights.green_summary.multistop_orders, 1);
  assert.ok(insights.green_summary.estimated_co2_saved_grams >= 400);
  assert.equal(insights.reconciliation_summary.delivered_unsettled_fee_count, 1);
  assert.equal(insights.reconciliation_summary.delivered_unsettled_cod_count, 1);
});
