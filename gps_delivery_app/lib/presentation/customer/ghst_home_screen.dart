import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/config/feature_flags.dart';
import '../../core/integrations/cloud_account_session.dart';
import '../../core/integrations/cloud_session_lease.dart';
import '../../core/theme/ghst_theme_tokens.dart';
import '../../core/utils/currency_formatter.dart';
import '../../core/utils/delivery_order_utilities.dart';
import '../../domain/entities/geo_point.dart';
import '../../domain/entities/vehicle_class.dart';
import '../screens/cloud_order_details_screen.dart';
import '../screens/cloud_promo_events_screen.dart';
import '../screens/ghst_promo_landing_screen.dart';
import '../screens/public_order_tracking_screen.dart';
import '../widgets/animated_3d_ui_icons.dart';
import '../widgets/cloud_order_labels.dart';
import '../widgets/cloud_session_boundary.dart';
import '../widgets/delivery_utilities_widgets.dart';
import '../widgets/ghst_button_icon.dart';
import '../widgets/ghst_home_promo_showcase.dart';
import '../widgets/motion_3d_effects.dart';
import '../widgets/system_state_screens.dart';

/// Original customer home composition, with exclusively session-scoped reads.
class GhstHomeScreen extends StatefulWidget {
  const GhstHomeScreen({
    super.key,
    required this.session,
    required this.onCreateOrder,
    required this.onCatalog,
    required this.onAddresses,
    required this.onOrders,
    required this.onAddressChanged,
    this.onAiAssistant,
    this.onOpenPromoHub,
    this.trackingOnly = false,
  });
  final CloudAccountSession session;
  final ValueChanged<Map<String, dynamic>> onCreateOrder;
  final VoidCallback onCatalog, onAddresses, onOrders;
  final VoidCallback? onAiAssistant;
  final ValueChanged<int>? onOpenPromoHub;
  final ValueChanged<String> onAddressChanged;
  final bool trackingOnly;

  @override
  State<GhstHomeScreen> createState() => _GhstHomeScreenState();
}

class _GhstHomeScreenState extends State<GhstHomeScreen> {
  late final _lease = CloudSessionLease(session: widget.session);
  final _data = <String, List<Map<String, dynamic>>>{};
  final _errors = <String>{};
  final _loading = <String>{};
  int _generation = 0;
  String? _trackedId;
  bool get _allowed => mounted && _lease.valid;

  @override
  void initState() {
    super.initState();
    _lease.addListener(_invalidated);
    unawaited(_load());
  }

  void _invalidated() {
    if (mounted && !_lease.valid) {
      _generation++;
      setState(() {
        _data.clear();
        _errors.clear();
        _loading.clear();
      });
    }
  }

  @override
  void dispose() {
    _generation++;
    _lease.removeListener(_invalidated);
    _lease.dispose();
    super.dispose();
  }

  bool get _showCommerce =>
      GhstFeatures.commerceEnabled && !widget.trackingOnly;

  Future<void> _load() async {
    if (!_allowed) return;
    final generation = ++_generation;
    setState(() {
      _errors.clear();
      _data.clear();
      _loading.addAll(['orders', 'addresses', if (_showCommerce) 'catalog']);
    });
    await Future.wait([
      _read(
        'orders',
        'orders',
        () => widget.session.service.request('orders'),
        generation,
      ),
      _read(
        'addresses',
        'addresses',
        () => widget.session.service.request('addresses'),
        generation,
      ),
      if (_showCommerce)
        _read(
          'catalog',
          'products',
          () => widget.session.service.market('catalog'),
          generation,
        ),
    ]);
  }

  Future<void> _read(
    String section,
    String key,
    Future<Map<String, dynamic>> Function() request,
    int generation,
  ) async {
    try {
      final response = await request();
      if (!_allowed || generation != _generation) return;
      final raw = response[key];
      if (raw is! List || raw.any((row) => row is! Map)) {
        throw const FormatException('Invalid home response');
      }
      final rows = raw
          .map((row) => Map<String, dynamic>.from(row as Map))
          .toList();
      setState(() {
        _data[section] = rows;
        _loading.remove(section);
      });
      if (section == 'addresses') {
        widget.onAddressChanged('${_defaultAddress?['full_address'] ?? ''}');
      }
    } catch (error) {
      if (!_allowed ||
          generation != _generation ||
          _lease.handleAccessFailure(error)) {
        return;
      }
      setState(() {
        _data.remove(section);
        _loading.remove(section);
        _errors.add(section);
      });
    }
  }

  Map<String, dynamic>? get _defaultAddress {
    final addresses = _data['addresses'] ?? const [];
    return addresses.where((row) => row['is_default'] == true).firstOrNull ??
        addresses.firstOrNull;
  }

  GeoPoint? get _savedPoint {
    final address = _defaultAddress;
    final lat = address?['latitude'], lng = address?['longitude'];
    if (lat is! num ||
        lng is! num ||
        !lat.isFinite ||
        !lng.isFinite ||
        lat.abs() > 90 ||
        lng.abs() > 180) {
      return null;
    }
    return GeoPoint(latitude: lat.toDouble(), longitude: lng.toDouble());
  }

  Map<String, dynamic>? get _trackedOrder {
    if (_trackedId == '') return null;
    final orders = _data['orders'] ?? const [];
    return orders.where((row) => row['id'] == _trackedId).firstOrNull ??
        orders
            .where(
              (row) => ![
                'delivered',
                'returned',
                'cancelled',
              ].contains(row['status']),
            )
            .firstOrNull;
  }

  List<GeoPoint> _route(Map<String, dynamic>? order) {
    final details = order?['details'];
    if (details is! Map) return const [];
    GeoPoint? parse(Object? lat, Object? lng) {
      if (lat is! num ||
          lng is! num ||
          !lat.isFinite ||
          !lng.isFinite ||
          lat.abs() > 90 ||
          lng.abs() > 180) {
        return null;
      }
      return GeoPoint(latitude: lat.toDouble(), longitude: lng.toDouble());
    }

    final pickup = parse(details['pickup_lat'], details['pickup_lng']);
    final dropoff = parse(details['dropoff_lat'], details['dropoff_lng']);
    if (pickup == null || dropoff == null) return const [];
    final points = <GeoPoint>[pickup];
    final extra = details['extra_stops'];
    if (extra is List) {
      for (final item in extra.take(5)) {
        if (item is Map) {
          final stop = parse(item['lat'], item['lng']);
          if (stop != null) points.add(stop);
        }
      }
    }
    points.add(dropoff);
    return points;
  }

  Future<void> _details(Map<String, dynamic> order) async {
    if (!_allowed) return;
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => CloudSessionBoundary(
          session: widget.session,
          builder: (_, lease) =>
              CloudOrderDetailsScreen(lease: lease, order: order),
        ),
      ),
    );
    if (_allowed) await _load();
  }

  Widget _panel(Widget child, {bool interactive = false, Color? accentGlow}) =>
      GhstLuminousCard(
        accentGlow: accentGlow,
        interactive3d: interactive,
        maxTilt: 0.018,
        child: Material(type: MaterialType.transparency, child: child),
      );

  Widget _heading(GhstThemeTokens tokens, String title, {Widget? action}) =>
      Row(
        children: [
          Expanded(
            child: Text(
              title,
              style: TextStyle(
                fontSize: 14.5,
                color: tokens.ink,
                fontWeight: FontWeight.w800,
                letterSpacing: -0.1,
              ),
            ),
          ),
          ?action,
        ],
      );

  Widget _readState(
    GhstThemeTokens tokens,
    String section,
    String empty, {
    bool onDark = false,
  }) {
    if (_loading.contains(section)) return const LinearProgressIndicator();
    if (_errors.contains(section)) {
      return Row(
        children: [
          Expanded(
            child: Text(
              'Chưa tải được dữ liệu.',
              style: TextStyle(
                color: onDark ? Colors.white : tokens.ink,
                fontSize: 12.5,
              ),
            ),
          ),
          TextButton.icon(
            onPressed: _load,
            icon: GhstButtonIcon.glyph(
              GhstActionKind.refresh,
              size: 16,
              color: onDark ? Colors.white : tokens.primary,
            ),
            label: Text(
              'Thử lại',
              style: TextStyle(color: onDark ? Colors.white : tokens.primary),
            ),
          ),
        ],
      );
    }
    return Text(
      empty,
      style: TextStyle(
        fontSize: 12.5,
        color: onDark
            ? Colors.white.withValues(alpha: 0.85)
            : tokens.inkSecondary,
      ),
    );
  }

  Widget _services(GhstThemeTokens tokens) => _panel(
    accentGlow: tokens.sapphire.glow,
    Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _heading(
          tokens,
          GhstFeatures.commerceEnabled
              ? 'Dịch vụ Giao nhận & Ăn uống nhanh'
              : 'Dịch vụ Giao hàng định vị GPS',
        ),
        const SizedBox(height: 12),
        LayoutBuilder(
          builder: (context, constraints) {
            final columns = constraints.maxWidth >= 520 ? 3 : 2;
            final width = (constraints.maxWidth - 10 * (columns - 1)) / columns;
            final entries = <(String, Icon3dStyle, TonePair, VoidCallback?)>[
              (
                'Giao nhanh',
                Icon3dStyle.scooterExpress,
                tokens.rose,
                widget.session.canCreateShippingOrder
                    ? () => widget.onCreateOrder({'service_type': 'express'})
                    : null,
              ),
              (
                'Ghép đơn 2H',
                Icon3dStyle.hub2hBatch,
                tokens.cyan,
                widget.session.canCreateShippingOrder
                    ? () =>
                          widget.onCreateOrder({'service_type': 'same_day_2h'})
                    : null,
              ),
              (
                'Tiêu chuẩn',
                Icon3dStyle.parcelBox,
                tokens.sapphire,
                widget.session.canCreateShippingOrder
                    ? () => widget.onCreateOrder({'service_type': 'standard'})
                    : null,
              ),
              (
                'Tiết kiệm 4h',
                Icon3dStyle.walletVault,
                tokens.emerald,
                widget.session.canCreateShippingOrder
                    ? () => widget.onCreateOrder({'service_type': 'saving'})
                    : null,
              ),
              (
                'Xe tải nhẹ',
                Icon3dStyle.cargoTruck,
                tokens.violet,
                widget.session.canCreateShippingOrder
                    ? () => widget.onCreateOrder({'service_type': 'truck'})
                    : null,
              ),
              GhstFeatures.commerceEnabled
                  ? (
                      'Ăn uống & Mua sắm',
                      Icon3dStyle.foodMarket,
                      tokens.amber,
                      widget.onCatalog,
                    )
                  : (
                      'Theo dõi đơn hàng',
                      Icon3dStyle.gpsPinRadar,
                      tokens.amber,
                      widget.onOrders,
                    ),
            ];
            return Wrap(
              spacing: 10,
              runSpacing: 10,
              children: [
                for (final entry in entries)
                  SizedBox(
                    width: width,
                    child: Tooltip(
                      message: entry.$4 == null
                          ? 'Dịch vụ chưa được mở'
                          : entry.$1,
                      child: Semantics(
                        button: true,
                        enabled: entry.$4 != null,
                        child: Motion3dInteractiveSurface(
                          borderRadius: const BorderRadius.all(
                            Radius.circular(12),
                          ),
                          maxTilt: 0.044,
                          pressScale: 0.976,
                          hoverLift: -1.8,
                          enabled: entry.$4 != null,
                          child: InkWell(
                            borderRadius: BorderRadius.circular(12),
                            onTap: entry.$4,
                            child: Container(
                              constraints: const BoxConstraints(minHeight: 68),
                              padding: const EdgeInsets.all(11),
                              decoration: BoxDecoration(
                                color: entry.$4 == null
                                    ? tokens.cardMuted
                                    : Color.alphaBlend(
                                        entry.$3.fill.withValues(
                                          alpha: tokens.isDark ? 0.55 : 0.42,
                                        ),
                                        tokens.cardSurface,
                                      ),
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(
                                  color: entry.$4 == null
                                      ? tokens.border
                                      : entry.$3.border,
                                  width: 1.1,
                                ),
                              ),
                              child: Row(
                                children: [
                                  GhstAiIcon(
                                    style: entry.$2,
                                    size: 38,
                                    borderRadius: 11,
                                    dimmed: entry.$4 == null,
                                    borderColor: entry.$4 == null
                                        ? tokens.border
                                        : entry.$3.border,
                                    glowColor: entry.$3.icon,
                                  ),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: Text(
                                      entry.$1,
                                      style: TextStyle(
                                        fontSize: 12.5,
                                        fontWeight: FontWeight.w700,
                                        color: tokens.ink,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            );
          },
        ),
      ],
    ),
  );

  void _openPromo(int tab) {
    if (!_allowed) return;
    if (widget.onOpenPromoHub != null) {
      widget.onOpenPromoHub!(tab);
      return;
    }
    unawaited(
      openCloudPromoEvents(
        context,
        widget.session,
        initialTab: tab,
        onOpenCatalog: GhstFeatures.commerceEnabled ? widget.onCatalog : null,
        onCreateShippingOrder: widget.session.canCreateShippingOrder
            ? () => widget.onCreateOrder({})
            : null,
      ),
    );
  }

  Widget _promoHub(GhstThemeTokens tokens) => _panel(
    accentGlow: tokens.amber.glow,
    Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 6,
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(
              GhstFeatures.commerceEnabled
                  ? 'Săn Voucher • Flash Sale • Vòng Xoay'
                  : 'Giải trí & Săn Xu giảm 20% cước',
              style: TextStyle(
                fontSize: 14,
                color: tokens.ink,
                fontWeight: FontWeight.w800,
              ),
            ),
            Wrap(
              spacing: 6,
              runSpacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: tokens.amber.fill,
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(color: tokens.amber.border),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const GhstAiIcon(
                        style: Icon3dStyle.walletVault,
                        size: 18,
                        circular: true,
                      ),
                      const SizedBox(width: 5),
                      Text(
                        '${widget.session.coinBalance} Xu',
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w800,
                          color: tokens.amber.foreground,
                        ),
                      ),
                    ],
                  ),
                ),
                TextButton.icon(
                  key: const ValueKey('btn-home-promo-hub'),
                  onPressed: () => _openPromo(0),
                  icon: const GhstAiIcon(
                    style: Icon3dStyle.luckyWheel,
                    size: 17,
                    circular: true,
                  ),
                  label: const Text('Mở trung tâm'),
                ),
              ],
            ),
          ],
        ),
        const SizedBox(height: 10),
        LayoutBuilder(
          builder: (context, constraints) {
            final cols = constraints.maxWidth >= 520 ? 4 : 2;
            final width = (constraints.maxWidth - 10 * (cols - 1)) / cols;
            final items = <(String, String, Icon3dStyle, TonePair, int)>[
              (
                GhstFeatures.commerceEnabled
                    ? 'Điểm danh & Sale'
                    : 'Điểm danh & Nhiệm vụ',
                GhstFeatures.commerceEnabled
                    ? 'Nhận Xu mỗi ngày'
                    : 'Nhận Xu & Vé quay',
                Icon3dStyle.voucherFlash,
                tokens.rose,
                0,
              ),
              (
                'Vòng Xoay May Mắn',
                GhstFeatures.commerceEnabled
                    ? 'Săn Voucher 50K'
                    : 'Trúng Xu & Quà tặng',
                Icon3dStyle.luckyWheel,
                tokens.violet,
                1,
              ),
              (
                'Hộp Mù Bí Ẩn',
                'Khui quà R/SR/SSR',
                Icon3dStyle.mysteryBox,
                tokens.amber,
                2,
              ),
              (
                GhstFeatures.commerceEnabled
                    ? 'Kho Voucher'
                    : 'Kho Quà & Đổi Xu',
                GhstFeatures.commerceEnabled
                    ? 'Đổi Xu & Mã giảm'
                    : 'Đổi Xu giảm 20% cước',
                Icon3dStyle.voucherFlash,
                tokens.emerald,
                3,
              ),
            ];
            return Wrap(
              spacing: 10,
              runSpacing: 10,
              children: [
                for (final item in items)
                  SizedBox(
                    width: width,
                    child: Motion3dInteractiveSurface(
                      borderRadius: const BorderRadius.all(Radius.circular(12)),
                      maxTilt: 0.044,
                      pressScale: 0.976,
                      hoverLift: -1.8,
                      child: InkWell(
                        key: ValueKey('home-promo-tab-${item.$5}'),
                        borderRadius: BorderRadius.circular(12),
                        onTap: () => _openPromo(item.$5),
                        child: Container(
                          constraints: const BoxConstraints(minHeight: 76),
                          padding: const EdgeInsets.all(11),
                          decoration: BoxDecoration(
                            color: item.$4.fill,
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(color: item.$4.border),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              GhstAiIcon(
                                style: item.$3,
                                size: 36,
                                borderRadius: 10,
                                selected: true,
                                borderColor: item.$4.border,
                                glowColor: item.$4.icon,
                              ),
                              const SizedBox(height: 8),
                              Text(
                                item.$1,
                                style: TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w700,
                                  color: tokens.ink,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                item.$2,
                                style: TextStyle(
                                  fontSize: 11,
                                  color: tokens.inkSecondary,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            );
          },
        ),
      ],
    ),
  );

  Widget _location(GhstThemeTokens tokens) => GhstAuroraBanner(
    gradient: tokens.heroGradient,
    accentOrbColor: const Color(0x526EE7B7),
    interactive3d: true,
    padding: const EdgeInsets.all(18),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            const Animated3dIconBadge(
              style: Icon3dStyle.gpsPinRadar,
              size: 46,
              showRadarPulse: true,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    GhstFeatures.commerceEnabled
                        ? 'Bạn muốn giao hàng hay đặt món đến đâu?'
                        : 'Bạn muốn giao hàng đến đâu?',
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w800,
                      color: Colors.white,
                    ),
                  ),
                  const SizedBox(height: 4),
                  if (_loading.contains('addresses') ||
                      _errors.contains('addresses'))
                    _readState(tokens, 'addresses', '', onDark: true)
                  else
                    Text(
                      'Vị trí hiện tại: ${_defaultAddress?['full_address'] ?? 'Chưa chọn điểm lấy hàng'}',
                      style: TextStyle(
                        fontSize: 12,
                        color: Colors.white.withValues(alpha: 0.88),
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 14),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            OutlinedButton.icon(
              style: OutlinedButton.styleFrom(
                foregroundColor: Colors.white,
                backgroundColor: Colors.white.withValues(alpha: 0.10),
                side: BorderSide(color: Colors.white.withValues(alpha: 0.28)),
              ),
              onPressed: widget.onAddresses,
              icon: const GhstAiIcon(
                style: Icon3dStyle.addressBook,
                size: 18,
                circular: true,
              ),
              label: const Text('Sổ địa chỉ'),
            ),
            OutlinedButton.icon(
              style: OutlinedButton.styleFrom(
                foregroundColor: Colors.white,
                backgroundColor: Colors.white.withValues(alpha: 0.10),
                side: BorderSide(color: Colors.white.withValues(alpha: 0.28)),
              ),
              onPressed: widget.onOrders,
              icon: const GhstAiIcon(
                style: Icon3dStyle.orderReceipt,
                size: 18,
                circular: true,
              ),
              label: const Text('Đơn hàng của tôi'),
            ),
            if (widget.onAiAssistant != null)
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  foregroundColor: Colors.white,
                  backgroundColor: Colors.white.withValues(alpha: 0.10),
                  side: BorderSide(color: Colors.white.withValues(alpha: 0.28)),
                ),
                onPressed: widget.onAiAssistant,
                icon: const GhstAiIcon(
                  style: Icon3dStyle.aiAssistant,
                  size: 18,
                  circular: true,
                ),
                label: const Text('Hỏi Trợ lý AI'),
              ),
            if (widget.session.canCreateShippingOrder)
              FilledButton.icon(
                style: FilledButton.styleFrom(
                  backgroundColor: const Color(0xFF6EE7B7),
                  foregroundColor: tokens.onAccentInk,
                ),
                onPressed: () => widget.onCreateOrder({}),
                icon: const GhstAiIcon(
                  style: Icon3dStyle.createPlus,
                  size: 18,
                  circular: true,
                ),
                label: const Text('Đặt đơn'),
              ),
          ],
        ),
      ],
    ),
  );

  Widget? _activeOrderBanner(GhstThemeTokens tokens) {
    final active = (_data['orders'] ?? const []).where((row) {
      final st = '${row['status'] ?? ''}';
      return !['delivered', 'returned', 'cancelled'].contains(st);
    }).firstOrNull;
    if (active == null) return null;
    final statusLabel =
        cloudStatuses[active['status']] ?? '${active['status'] ?? ''}';
    final driverProfile = active['driver_profile'];
    final driverName = driverProfile is Map
        ? '${driverProfile['full_name'] ?? ''}'.trim()
        : '';
    return GhstLuminousCard(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      accentGlow: tokens.emerald.glow,
      borderColor: tokens.emerald.border,
      onTap: () => _details(active),
      child: Row(
        children: [
          GhstPulseBeacon(color: tokens.emerald.icon),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Đơn đang thực hiện • ${active['tracking_code'] ?? active['id']}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w800,
                    color: tokens.ink,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  driverName.isNotEmpty
                      ? '$statusLabel · Tài xế: $driverName'
                      : statusLabel,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                    color: tokens.emerald.foreground,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            decoration: BoxDecoration(
              color: tokens.emerald.fill,
              borderRadius: BorderRadius.circular(999),
              border: Border.all(color: tokens.emerald.border),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                GhstButtonIcon.glyph(
                  GhstActionKind.route,
                  size: 13.5,
                  color: tokens.emerald.foreground,
                ),
                const SizedBox(width: 5),
                Text(
                  'Hành trình',
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w800,
                    color: tokens.emerald.foreground,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _map(GhstThemeTokens tokens, double viewportHeight) {
    final mapHeight = widget.trackingOnly
        ? (viewportHeight - 220).clamp(480.0, 760.0).toDouble()
        : 440.0;
    final routePts = _route(_trackedOrder);
    return _panel(
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _heading(
            tokens,
            _trackedOrder == null
                ? 'Bản đồ định vị trực tiếp'
                : 'Hành trình • ${_trackedOrder!['tracking_code'] ?? _trackedOrder!['id']}',
          ),
          if ((_data['orders'] ?? const []).any(
            (row) => _route(row).length >= 2,
          )) ...[
            const SizedBox(height: 8),
            DropdownButtonFormField<String>(
              icon: const GhstButtonIcon.glyph(GhstActionKind.down, size: 18),
              key: ValueKey(routePts.length >= 2 ? _trackedOrder!['id'] : ''),
              isExpanded: true,
              initialValue: routePts.length >= 2
                  ? '${_trackedOrder!['id']}'
                  : '',
              decoration: const InputDecoration(
                labelText: 'Hành trình đơn hàng',
              ),
              items: [
                const DropdownMenuItem(
                  value: '',
                  child: Text('Địa chỉ đã lưu'),
                ),
                for (final order in _data['orders'] ?? <Map<String, dynamic>>[])
                  if (_route(order).length >= 2)
                    DropdownMenuItem(
                      value: '${order['id']}',
                      child: Text('${order['tracking_code'] ?? order['id']}'),
                    ),
              ],
              onChanged: (id) => setState(() => _trackedId = id),
            ),
          ],
          const SizedBox(height: 10),
          ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: Map3dPerspectiveWidget(
              key: const ValueKey('ghst-home-map'),
              height: mapHeight,
              showTopBanner: false,
              mode: MapViewMode.customerPreview,
              singlePinPoint: routePts.length >= 2 ? null : _savedPoint,
              singlePinLabel: 'Địa chỉ đã lưu',
              customFleetDrivers: const [],
              useGlobalFallbackRoute: false,
              routePoints: routePts,
              pickupLabel: 'Điểm lấy',
              dropoffLabel: 'Điểm giao',
              onTapGeoPoint:
                  !widget.session.canCreateShippingOrder || routePts.isNotEmpty
                  ? null
                  : (point) {
                      if (_allowed) {
                        widget.onCreateOrder({
                          'dropoff_lat': point.latitude,
                          'dropoff_lng': point.longitude,
                        });
                      }
                    },
            ),
          ),
        ],
      ),
    );
  }

  Widget _recent(GhstThemeTokens tokens) {
    final orders = _data['orders'] ?? const [];
    return _panel(
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _heading(
            tokens,
            'Đơn gần đây',
            action: TextButton.icon(
              onPressed: widget.onOrders,
              icon: const GhstButtonIcon.glyph(
                GhstActionKind.forward,
                size: 15,
              ),
              label: const Text('Xem tất cả'),
            ),
          ),
          if (_loading.contains('orders') ||
              _errors.contains('orders') ||
              orders.isEmpty)
            _readState(tokens, 'orders', 'Chưa có đơn giao hàng.')
          else
            for (final order in orders.take(widget.trackingOnly ? 10 : 3))
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: GhstAiIcon(
                  style: Icon3dStyle.scooterExpress,
                  size: 38,
                  borderRadius: 10,
                  borderColor: tokens.sapphire.border,
                  glowColor: tokens.sapphire.icon,
                ),
                title: Text(
                  '${order['tracking_code'] ?? order['id']}',
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    color: tokens.ink,
                  ),
                ),
                subtitle: Text(
                  '${cloudStatuses[order['status']] ?? order['status'] ?? ''}',
                  style: TextStyle(color: tokens.inkSecondary),
                ),
                trailing: GhstButtonIcon.glyph(
                  GhstActionKind.forward,
                  size: 18,
                  color: tokens.inkMuted,
                ),
                onTap: () => _details(order),
              ),
        ],
      ),
    );
  }

  Widget _discovery(GhstThemeTokens tokens) {
    final products = _data['catalog'] ?? const [];
    return _panel(
      interactive: true,
      accentGlow: tokens.emerald.glow,
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _heading(
            tokens,
            'Khám phá cửa hàng',
            action: TextButton.icon(
              onPressed: widget.onCatalog,
              icon: const GhstButtonIcon.glyph(
                GhstActionKind.forward,
                size: 15,
              ),
              label: const Text('Xem tất cả'),
            ),
          ),
          if (_loading.contains('catalog') ||
              _errors.contains('catalog') ||
              products.isEmpty)
            _readState(tokens, 'catalog', 'Chưa có sản phẩm đang mở bán.')
          else
            for (final product in products.take(4))
              Builder(
                builder: (context) {
                  final flashPrice =
                      (product['flash_sale_price'] as num?) ??
                      ((product['flash_sale'] as Map?)?['sale_price'] as num?);
                  final prep = (product['preparation_minutes'] as num? ?? 0)
                      .toInt();
                  final displayPrice =
                      (flashPrice ?? (product['price'] as num? ?? 0))
                          .toDouble();
                  return ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: ClipRRect(
                      borderRadius: BorderRadius.circular(10),
                      child: SizedBox(
                        width: 48,
                        height: 48,
                        child: (product['image_url'] as String? ?? '').isEmpty
                            ? GhstAiIcon(
                                style: Icon3dStyle.merchantStore,
                                size: 48,
                                borderRadius: 10,
                                borderColor: tokens.sapphire.border,
                              )
                            : Image.network(
                                '${product['image_url']}',
                                fit: BoxFit.cover,
                                errorBuilder: (_, _, _) => Center(
                                  child: GhstButtonIcon.glyph(
                                    GhstActionKind.image,
                                    size: 20,
                                    color: tokens.inkMuted,
                                  ),
                                ),
                              ),
                      ),
                    ),
                    title: Text(
                      '${product['name']}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontWeight: FontWeight.w600,
                        color: tokens.ink,
                      ),
                    ),
                    subtitle: Text(
                      '${product['shop_name']}${prep > 0 ? ' · ~${prep}p chuẩn bị' : ''}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: tokens.inkSecondary),
                    ),
                    trailing: Text(
                      '${CurrencyFormatter.formatVnd(displayPrice)}${flashPrice != null ? ' ⚡' : ''}',
                      style: TextStyle(
                        fontWeight: FontWeight.w800,
                        fontSize: 12.5,
                        color: flashPrice != null
                            ? tokens.emerald.foreground
                            : tokens.sapphire.foreground,
                      ),
                    ),
                    onTap: widget.onCatalog,
                  );
                },
              ),
        ],
      ),
    );
  }

  Widget _deliveryInsightsCard(GhstThemeTokens tokens) {
    final orders = _data['orders'] ?? const [];
    final insights = summarizeCustomerDeliveryInsights(orders);
    final co2Label = insights.co2SavedGrams >= 1000
        ? '${(insights.co2SavedGrams / 1000).toStringAsFixed(2)} kg'
        : '${insights.co2SavedGrams.round()} g';

    final statItems = <(String, String, TonePair)>[
      ('Đang giao', '${insights.activeOrders}', tokens.sapphire),
      ('Hoàn tất', '${insights.deliveredOrders}', tokens.emerald),
      (
        'Tổng cước',
        CurrencyFormatter.formatVnd(insights.totalShippingSpendVnd),
        tokens.amber,
      ),
      ('CO₂ xanh EV', co2Label, tokens.cyan),
    ];

    return _panel(
      accentGlow: tokens.emerald.glow,
      Column(
        key: const ValueKey('home-delivery-insights-card'),
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _heading(tokens, 'Tiện ích giao hàng & Dấu chân Xanh'),
          const SizedBox(height: 10),
          LayoutBuilder(
            builder: (context, constraints) {
              final cols = constraints.maxWidth >= 460 ? 4 : 2;
              final tileWidth = (constraints.maxWidth - 8 * (cols - 1)) / cols;
              return Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final item in statItems)
                    SizedBox(
                      width: tileWidth,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 8,
                        ),
                        decoration: BoxDecoration(
                          color: item.$3.fill,
                          borderRadius: BorderRadius.circular(11),
                          border: Border.all(color: item.$3.border),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              item.$1,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                                color: tokens.inkMuted,
                              ),
                            ),
                            const SizedBox(height: 3),
                            Text(
                              item.$2,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 13.5,
                                fontWeight: FontWeight.w800,
                                color: item.$3.foreground,
                                fontFeatures: const [
                                  FontFeature.tabularFigures(),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                ],
              );
            },
          ),
          const SizedBox(height: 10),
          Builder(
            builder: (context) {
              final loyalty = resolveCustomerLoyaltyTier(
                insights.deliveredOrders,
              );
              final tierTone = switch (loyalty.id) {
                'diamond' => tokens.violet,
                'gold' => tokens.amber,
                'silver' => tokens.cyan,
                _ => tokens.sapphire,
              };
              return Container(
                key: const ValueKey('home-loyalty-tier-strip'),
                padding: const EdgeInsets.symmetric(
                  horizontal: 11,
                  vertical: 9,
                ),
                decoration: BoxDecoration(
                  color: tokens.cardSubtle,
                  borderRadius: BorderRadius.circular(11),
                  border: Border.all(color: tokens.border),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Wrap(
                      spacing: 8,
                      runSpacing: 4,
                      alignment: WrapAlignment.spaceBetween,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color: tierTone.fill,
                            borderRadius: BorderRadius.circular(999),
                            border: Border.all(color: tierTone.border),
                          ),
                          child: Text(
                            loyalty.label,
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w800,
                              color: tierTone.foreground,
                            ),
                          ),
                        ),
                        Text(
                          loyalty.nextTierLabel != null
                              ? 'Còn ${loyalty.ordersToNextTier} đơn lên ${loyalty.nextTierLabel}'
                              : 'Đã đạt hạng cao nhất',
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w700,
                            color: tokens.inkSecondary,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(999),
                      child: LinearProgressIndicator(
                        value: loyalty.progress,
                        minHeight: 5,
                        backgroundColor: tokens.border,
                        color: tierTone.icon,
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              OutlinedButton.icon(
                key: const ValueKey('home-quick-fare-compare'),
                onPressed: widget.session.canCreateShippingOrder
                    ? () => showDeliveryFareComparisonSheet(
                        context,
                        initialDistanceKm: 5,
                        initialWeightKg: 2,
                        selectedVehicle: VehicleClass.motorbike,
                        selectedServiceType: 'standard',
                        onSelect: (vehicle, tier) => widget.onCreateOrder({
                          'vehicle_type': vehicle.id,
                          'service_type': tier,
                          if (vehicle == VehicleClass.evScooter)
                            'prefer_ev': true,
                        }),
                      )
                    : null,
                icon: const GhstButtonIcon(
                  Icons.table_chart_outlined,
                  size: 17,
                ),
                label: const Text('So sánh cước 5 loại xe'),
              ),
              OutlinedButton.icon(
                key: const ValueKey('home-quick-public-track'),
                onPressed: () => Navigator.of(context).push<void>(
                  MaterialPageRoute(
                    builder: (_) => PublicOrderTrackingScreen(
                      cloudService: widget.session.service,
                    ),
                  ),
                ),
                icon: const GhstButtonIcon(
                  Icons.qr_code_scanner_outlined,
                  size: 17,
                ),
                label: const Text('Tra cứu mã vận đơn'),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _frequentRoutesCard(
    GhstThemeTokens tokens,
    List<FrequentDeliveryRoute> routes,
  ) => _panel(
    accentGlow: tokens.cyan.glow,
    Column(
      key: const ValueKey('home-frequent-routes-card'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _heading(tokens, 'Tuyến giao thường xuyên'),
        const SizedBox(height: 8),
        for (final (idx, route) in routes.indexed)
          Container(
            margin: EdgeInsets.only(bottom: idx == routes.length - 1 ? 0 : 8),
            padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 9),
            decoration: BoxDecoration(
              color: tokens.cardSubtle,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: tokens.border),
            ),
            child: Row(
              children: [
                GhstButtonIcon(
                  route.vehicle.heavy
                      ? Icons.local_shipping_outlined
                      : Icons.two_wheeler_rounded,
                  size: 18,
                  color: tokens.sapphire.icon,
                ),
                const SizedBox(width: 9),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${route.pickupAddress} → ${route.dropoffAddress}',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                          color: tokens.ink,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '${route.recipientName} · ${route.vehicle.shortLabel} · ${route.orderCount} lần',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 11.5,
                          color: tokens.inkSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                FilledButton.tonal(
                  key: ValueKey('home-frequent-route-send-$idx'),
                  onPressed: () => widget.onCreateOrder(
                    buildReorderInitialDetails(route.sampleOrder),
                  ),
                  child: const Text('Gửi nhanh'),
                ),
              ],
            ),
          ),
      ],
    ),
  );

  void _openFareCompare() {
    if (!widget.session.canCreateShippingOrder) return;
    showDeliveryFareComparisonSheet(
      context,
      initialDistanceKm: 5,
      initialWeightKg: 2,
      selectedVehicle: VehicleClass.motorbike,
      selectedServiceType: 'standard',
      onSelect: (vehicle, tier) => widget.onCreateOrder({
        'vehicle_type': vehicle.id,
        'service_type': tier,
        if (vehicle == VehicleClass.evScooter) 'prefer_ev': true,
      }),
    );
  }

  void _openPromoLanding() {
    Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (routeContext) => GhstPromoLandingScreen(
          onStartOrder: () {
            Navigator.of(routeContext).pop();
            if (widget.session.canCreateShippingOrder) {
              widget.onCreateOrder({});
            }
          },
          onTrackOrder: () {
            Navigator.of(routeContext).pop();
            Navigator.of(context).push<void>(
              MaterialPageRoute(
                builder: (_) => PublicOrderTrackingScreen(
                  cloudService: widget.session.service,
                ),
              ),
            );
          },
          onQuickOrder: (preset) {
            Navigator.of(routeContext).pop();
            if (widget.session.canCreateShippingOrder) {
              widget.onCreateOrder(preset);
            }
          },
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (!_lease.valid) return const SizedBox.shrink();
    final tokens = GhstThemeTokens.of(context);
    final activeBanner = _activeOrderBanner(tokens);
    final frequentRoutes = widget.session.canCreateShippingOrder
        ? extractFrequentRoutes(_data['orders'] ?? const [])
        : const <FrequentDeliveryRoute>[];
    return RefreshIndicator(
      onRefresh: _load,
      child: SingleChildScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Align(
              alignment: Alignment.centerRight,
              child: IconButton(
                tooltip: 'Tải lại trang chủ',
                onPressed: _loading.isEmpty ? _load : null,
                icon: const GhstButtonIcon.glyph(
                  GhstActionKind.refresh,
                  size: 18,
                ),
              ),
            ),
            if (!widget.trackingOnly) ...[
              _location(tokens),
              const SizedBox(height: 12),
              if (activeBanner != null) ...[
                activeBanner,
                const SizedBox(height: 12),
              ],
            ],
            LayoutBuilder(
              builder: (context, constraints) {
                final viewportHeight = MediaQuery.sizeOf(context).height;
                final services = Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    GhstHomePromoShowcase(
                      canCreateOrder: widget.session.canCreateShippingOrder,
                      onCreateOrder: widget.onCreateOrder,
                      onCompareFares: widget.session.canCreateShippingOrder
                          ? _openFareCompare
                          : null,
                      onOpenLanding: _openPromoLanding,
                      compact: true,
                    ),
                    const SizedBox(height: 12),
                    _services(tokens),
                    const SizedBox(height: 12),
                    _deliveryInsightsCard(tokens),
                    if (frequentRoutes.isNotEmpty) ...[
                      const SizedBox(height: 12),
                      _frequentRoutesCard(tokens, frequentRoutes),
                    ],
                    if (GhstFeatures.commerceEnabled ||
                        GhstFeatures.promoHubEnabled) ...[
                      const SizedBox(height: 12),
                      _promoHub(tokens),
                    ],
                    if (GhstFeatures.commerceEnabled) ...[
                      const SizedBox(height: 12),
                      _discovery(tokens),
                    ],
                  ],
                );
                final tracking = Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _map(tokens, viewportHeight),
                    const SizedBox(height: 12),
                    _recent(tokens),
                  ],
                );
                if (widget.trackingOnly) return tracking;
                if (constraints.maxWidth >= 900) {
                  return Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(flex: 7, child: services),
                      const SizedBox(width: 14),
                      Expanded(flex: 5, child: tracking),
                    ],
                  );
                }
                return Column(
                  children: [services, const SizedBox(height: 12), tracking],
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}
