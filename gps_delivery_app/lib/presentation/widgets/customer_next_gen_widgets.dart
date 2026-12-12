import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/gps/next_gen_logistics_suite_engine.dart';
import '../../core/gps/smart_operations_suite_engine.dart';
import '../../core/theme/ghst_theme_tokens.dart';
import '../../core/utils/currency_formatter.dart';
import '../../domain/entities/geo_point.dart';
import 'ghst_button_icon.dart';

/// Thanh Gợi ý Hạng xe AI (#11), Dự phòng ETA Thời tiết (#1) & Cảnh báo Tuyến Kẹt/Ngập (#10)
/// tích hợp gọn trong biểu mẫu đặt đơn của Khách hàng.
class CustomerParcelAndWeatherBar extends StatefulWidget {
  const CustomerParcelAndWeatherBar({
    super.key,
    required this.pickupPoint,
    required this.dropoffPoint,
    required this.baseEtaMinutes,
    required this.vehicleId,
    required this.packageDescription,
    required this.activeHazards,
    required this.waterproofWrap,
    required this.onWaterproofWrapChanged,
    required this.onApplyParcelRecommendation,
  });

  final GeoPoint? pickupPoint;
  final GeoPoint? dropoffPoint;
  final int baseEtaMinutes;
  final String vehicleId;
  final String packageDescription;
  final List<CommunityHazardPin> activeHazards;
  final bool waterproofWrap;
  final ValueChanged<bool> onWaterproofWrapChanged;
  final ValueChanged<AiParcelRecommendation> onApplyParcelRecommendation;

  @override
  State<CustomerParcelAndWeatherBar> createState() =>
      _CustomerParcelAndWeatherBarState();
}

class _CustomerParcelAndWeatherBarState
    extends State<CustomerParcelAndWeatherBar> {
  bool _expanded = false;
  double _simulatedRainMm = 0.0;
  String _selectedPresetId = '';

  @override
  Widget build(BuildContext context) {
    final t =
        Theme.of(context).extension<GhstThemeTokens>() ?? GhstThemeTokens.light;
    final weatherEval = WeatherEtaAdvisor.evaluate(
      rainNextHourMm: _simulatedRainMm,
      windSpeedMps: _simulatedRainMm >= 4.0 ? 8.5 : 3.2,
      baseEtaMinutes: widget.baseEtaMinutes,
      packageDescription: widget.packageDescription,
      vehicleId: widget.vehicleId,
    );
    final routeHazard = (widget.pickupPoint != null &&
            widget.dropoffPoint != null)
        ? HazardAwareRoutingEngine.evaluateRoute(
            pickup: widget.pickupPoint!,
            dropoff: widget.dropoffPoint!,
            activeHazards: widget.activeHazards,
            vehicleId: widget.vehicleId,
          )
        : null;

    return Container(
      key: const Key('customer-parcel-weather-bar'),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: t.cardSubtle,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: (routeHazard?.hasHazard == true || weatherEval.hasWeatherImpact)
              ? t.amber.border
              : t.border,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              GhstButtonIcon.glyph(
                GhstActionKind.camera,
                size: 18,
                color: t.violet.icon,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'AI Cố vấn Kiện hàng, Thời tiết & Né kẹt xe',
                      style: TextStyle(
                        fontWeight: FontWeight.w800,
                        fontSize: 13,
                        color: t.ink,
                      ),
                    ),
                    Text(
                      routeHazard?.hasHazard == true
                          ? routeHazard!.advisoryVi
                          : weatherEval.headlineVi,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 11.5, color: t.inkSecondary),
                    ),
                  ],
                ),
              ),
              TextButton.icon(
                key: const Key('parcel-weather-toggle-btn'),
                onPressed: () => setState(() => _expanded = !_expanded),
                icon: GhstButtonIcon.glyph(
                  _expanded ? GhstActionKind.up : GhstActionKind.down,
                  size: 15,
                  color: t.primary,
                ),
                label: Text(_expanded ? 'Thu gọn' : 'Mở cố vấn'),
              ),
            ],
          ),
          if (routeHazard != null && routeHazard.hasHazard) ...[
            const SizedBox(height: 8),
            Container(
              key: const Key('customer-route-hazard-alert'),
              padding: const EdgeInsets.all(9),
              decoration: BoxDecoration(
                color: t.amber.fill,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: t.amber.border),
              ),
              child: Row(
                children: [
                  GhstButtonIcon.glyph(
                    GhstActionKind.warning,
                    size: 16,
                    color: t.amber.icon,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      routeHazard.advisoryVi,
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                        color: t.amber.foreground,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
          if (_expanded) ...[
            const Divider(height: 18),
            Text(
              '1. Nhận diện nhóm kiện hàng & gợi ý xe + bảo hiểm (AI Vision)',
              style: TextStyle(
                fontWeight: FontWeight.w700,
                fontSize: 12.5,
                color: t.ink,
              ),
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final p in AiParcelAdvisorEngine.presets)
                  ChoiceChip(
                    key: Key('ai-parcel-preset-${p.presetId}'),
                    label: Text(
                      '${p.categoryLabelVi} (${p.estimatedWeightKg}kg)',
                      style: const TextStyle(fontSize: 11.5),
                    ),
                    selected: _selectedPresetId == p.presetId,
                    onSelected: (_) {
                      setState(() => _selectedPresetId = p.presetId);
                      widget.onApplyParcelRecommendation(p);
                    },
                  ),
                if (widget.packageDescription.trim().isNotEmpty)
                  ActionChip(
                    key: const Key('ai-parcel-analyze-desc-btn'),
                    avatar: GhstButtonIcon.glyph(
                      GhstActionKind.sparkle,
                      size: 14,
                      color: t.violet.icon,
                    ),
                    label: const Text(
                      'Phân tích từ mô tả hàng',
                      style: TextStyle(fontSize: 11.5),
                    ),
                    onPressed: () {
                      final rec = AiParcelAdvisorEngine.analyzeFromHint(
                        widget.packageDescription,
                      );
                      setState(() => _selectedPresetId = rec.presetId);
                      widget.onApplyParcelRecommendation(rec);
                    },
                  ),
              ],
            ),
            const Divider(height: 18),
            Text(
              '2. Kiểm tra biên độ ETA theo mưa gió & bọc chống nước',
              style: TextStyle(
                fontWeight: FontWeight.w700,
                fontSize: 12.5,
                color: t.ink,
              ),
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final item in const [
                  (0.0, 'Nắng khô (0 mm)'),
                  (1.8, 'Mưa nhẹ (1.8 mm)'),
                  (6.5, 'Mưa lớn (6.5 mm)'),
                ])
                  ChoiceChip(
                    key: Key('weather-sim-${item.$1.round()}'),
                    label: Text(item.$2, style: const TextStyle(fontSize: 11.5)),
                    selected: _simulatedRainMm == item.$1,
                    onSelected: (_) =>
                        setState(() => _simulatedRainMm = item.$1),
                  ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              '${weatherEval.headlineVi} • ETA điều chỉnh: ~${weatherEval.adjustedEtaMinutes} phút'
              '${weatherEval.suggestedWeatherFeeVnd > 0 ? ' • Dự phòng phụ phí mưa ${CurrencyFormatter.formatVnd(weatherEval.suggestedWeatherFeeVnd)}' : ''}\n${weatherEval.advisoryVi}',
              style: TextStyle(fontSize: 11.5, color: t.inkSecondary),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                GhstButtonIcon.glyph(
                  GhstActionKind.weather,
                  size: 17,
                  color: widget.waterproofWrap ? t.sapphire.icon : t.inkMuted,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Yêu cầu tài xế bọc chống thấm nước cho kiện hàng',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: t.ink,
                    ),
                  ),
                ),
                Switch.adaptive(
                  key: const Key('waterproof-wrap-switch'),
                  value: widget.waterproofWrap,
                  onChanged: widget.onWaterproofWrapChanged,
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

/// Trung tâm Tiện ích Mở rộng Khách hàng:
/// (1) Radar Đa đơn & Link Chia sẻ PIN Có Thời hạn (#2)
/// (2) Đặt lại 1 Chạm & Lịch Giao Định kỳ (#3)
/// (3) Điểm Giao hàng Xanh & Ví Carbon (#12)
class CustomerLogisticsHubDialog extends StatefulWidget {
  const CustomerLogisticsHubDialog({
    super.key,
    required this.userScope,
    required this.orders,
    required this.onLaunchOrderWithDetails,
  });

  final String userScope;
  final List<Map<String, dynamic>> orders;
  final ValueChanged<Map<String, dynamic>> onLaunchOrderWithDetails;

  @override
  State<CustomerLogisticsHubDialog> createState() =>
      _CustomerLogisticsHubDialogState();
}

class _CustomerLogisticsHubDialogState
    extends State<CustomerLogisticsHubDialog> {
  int _tab = 0;
  List<ExpiringOrderShareLink> _shareLinks = const [];
  List<RecurringDeliveryTemplate> _templates = const [];
  int _redeemedPoints = 0;
  String? _bannerNotice;

  @override
  void initState() {
    super.initState();
    _reloadAll();
  }

  Future<void> _reloadAll() async {
    final statusMap = <String, String>{
      for (final o in widget.orders)
        '${o['tracking_code'] ?? o['id'] ?? ''}': '${o['status'] ?? ''}',
    };
    final links = await ExpiringShareStore.loadActive(
      orderStatusByCode: statusMap,
    );
    final tpls = await RecurringScheduleStore.load(widget.userScope);
    final redeemed = await GreenCarbonStore.loadRedeemedPoints(widget.userScope);
    if (!mounted) return;
    setState(() {
      _shareLinks = links;
      _templates = tpls;
      _redeemedPoints = redeemed;
    });
  }

  @override
  Widget build(BuildContext context) {
    final t =
        Theme.of(context).extension<GhstThemeTokens>() ?? GhstThemeTokens.light;
    final liveOrders = MultiOrderShareEngine.extractLiveOrders(widget.orders);
    final green = GreenCarbonWalletEngine.evaluate(
      orders: widget.orders,
      redeemedPoints: _redeemedPoints,
    );

    return AlertDialog(
      key: const Key('customer-logistics-hub-dialog'),
      title: Row(
        children: [
          GhstButtonIcon.glyph(
            GhstActionKind.eco,
            size: 19,
            color: t.emerald.icon,
          ),
          const SizedBox(width: 8),
          const Expanded(
            child: Text(
              'Trung tâm Đa đơn, Lịch Định kỳ & Ví Carbon',
              style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800),
            ),
          ),
        ],
      ),
      content: SizedBox(
        width: 580,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  ChoiceChip(
                    key: const Key('cust-hub-tab-multi'),
                    label: Text('Đa đơn & Link PIN (${liveOrders.length})'),
                    selected: _tab == 0,
                    onSelected: (_) => setState(() => _tab = 0),
                  ),
                  ChoiceChip(
                    key: const Key('cust-hub-tab-recurring'),
                    label: Text('Lịch định kỳ (${_templates.length})'),
                    selected: _tab == 1,
                    onSelected: (_) => setState(() => _tab = 1),
                  ),
                  ChoiceChip(
                    key: const Key('cust-hub-tab-green'),
                    label: Text('Ví Carbon (${green.availableGreenPoints} điểm)'),
                    selected: _tab == 2,
                    onSelected: (_) => setState(() => _tab = 2),
                  ),
                ],
              ),
              if (_bannerNotice != null) ...[
                const SizedBox(height: 8),
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: t.emerald.fill,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: t.emerald.border),
                  ),
                  child: Text(
                    _bannerNotice!,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: t.emerald.foreground,
                    ),
                  ),
                ),
              ],
              const SizedBox(height: 12),
              if (_tab == 0) _buildMultiOrderTab(t, liveOrders),
              if (_tab == 1) _buildRecurringTab(t),
              if (_tab == 2) _buildGreenWalletTab(t, green),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Đóng'),
        ),
      ],
    );
  }

  Widget _buildMultiOrderTab(
    GhstThemeTokens t,
    List<LiveTrackedOrderItem> liveOrders,
  ) {
    final linkByCode = {for (final l in _shareLinks) l.trackingCode: l};
    if (liveOrders.isEmpty) {
      return Text(
        'Hiện chưa có đơn nào đang trên đường giao. Khi có nhiều đơn hoạt động song song, tiến độ từng đơn và nút tạo Link chia sẻ mã PIN tự hủy sau POD sẽ hiển thị tại đây.',
        style: TextStyle(fontSize: 12.5, color: t.inkSecondary),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final item in liveOrders)
          Container(
            margin: const EdgeInsets.only(bottom: 10),
            padding: const EdgeInsets.all(11),
            decoration: BoxDecoration(
              color: t.cardSubtle,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: t.border),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        '${item.trackingCode} • ${item.statusLabelVi}',
                        style: TextStyle(
                          fontWeight: FontWeight.w800,
                          fontSize: 13,
                          color: t.ink,
                        ),
                      ),
                    ),
                    Text(
                      '${(item.progressFraction * 100).round()}%',
                      style: TextStyle(
                        fontWeight: FontWeight.w800,
                        fontSize: 12,
                        color: t.primary,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  '${item.pickupAddress} → ${item.dropoffAddress}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 11.5, color: t.inkSecondary),
                ),
                const SizedBox(height: 6),
                ClipRRect(
                  borderRadius: BorderRadius.circular(99),
                  child: LinearProgressIndicator(
                    value: item.progressFraction,
                    minHeight: 6,
                    backgroundColor: t.cardMuted,
                    color: t.emerald.icon,
                  ),
                ),
                const SizedBox(height: 8),
                if (linkByCode[item.trackingCode] != null) ...[
                  Builder(
                    builder: (_) {
                      final lk = linkByCode[item.trackingCode]!;
                      return Wrap(
                        spacing: 8,
                        runSpacing: 6,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(
                            'PIN nhận hàng: ${lk.pinCode} (tự hủy sau POD)',
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w700,
                              color: t.emerald.foreground,
                            ),
                          ),
                          OutlinedButton.icon(
                            onPressed: () {
                              Clipboard.setData(ClipboardData(text: lk.shareUrl));
                              setState(
                                () => _bannerNotice =
                                    'Đã chép Link bảo mật PIN ${lk.pinCode} cho đơn ${item.trackingCode}.',
                              );
                            },
                            icon: GhstButtonIcon.glyph(
                              GhstActionKind.copy,
                              size: 14,
                              color: t.ink,
                            ),
                            label: const Text('Chép Link'),
                          ),
                          TextButton.icon(
                            key: Key('revoke-share-${item.trackingCode}'),
                            onPressed: () async {
                              final next = await ExpiringShareStore.revoke(
                                item.trackingCode,
                              );
                              if (!mounted) return;
                              setState(() {
                                _shareLinks = next;
                                _bannerNotice =
                                    'Đã thu hồi Link chia sẻ của đơn ${item.trackingCode}.';
                              });
                            },
                            icon: GhstButtonIcon.glyph(
                              GhstActionKind.unlink,
                              size: 14,
                              color: t.rose.icon,
                            ),
                            label: const Text('Thu hồi'),
                          ),
                        ],
                      );
                    },
                  ),
                ] else
                  OutlinedButton.icon(
                    key: Key('create-share-${item.trackingCode}'),
                    onPressed: () async {
                      final created = await ExpiringShareStore.generateAndSave(
                        trackingCode: item.trackingCode,
                      );
                      await _reloadAll();
                      if (!mounted) return;
                      setState(
                        () => _bannerNotice =
                            'Đã tạo Link chia sẻ có mã PIN ${created.pinCode} (hết hạn sau 6h hoặc ngay khi xong POD).',
                      );
                    },
                    icon: GhstButtonIcon.glyph(
                      GhstActionKind.link,
                      size: 14,
                      color: t.primary,
                    ),
                    label: const Text('Tạo Link chia sẻ có mã PIN'),
                  ),
              ],
            ),
          ),
      ],
    );
  }

  Widget _buildRecurringTab(GhstThemeTokens t) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (widget.orders.isNotEmpty)
          FilledButton.tonalIcon(
            key: const Key('save-latest-as-recurring-btn'),
            onPressed: () async {
              final tpl = RecurringDeliveryEngine.fromOrder(
                widget.orders.first,
                weekdays: const [1, 2, 3, 4, 5],
                hour: 9,
                minute: 0,
              );
              final next = await RecurringScheduleStore.upsert(
                widget.userScope,
                tpl,
              );
              if (!mounted) return;
              setState(() {
                _templates = next;
                _bannerNotice =
                    'Đã lưu mẫu giao định kỳ "${tpl.title}" (Thứ 2 – Thứ 6 • 09:00).';
              });
            },
            icon: GhstButtonIcon.glyph(
              GhstActionKind.plus,
              size: 15,
              color: t.primary,
            ),
            label: const Text('Lưu đơn gần nhất thành lịch Thứ 2 – Thứ 6 (09:00)'),
          ),
        const SizedBox(height: 10),
        if (_templates.isEmpty)
          Text(
            'Chưa có mẫu giao định kỳ nào. Bạn có thể lưu đơn hàng gần nhất để đặt lại 1 chạm theo lịch hàng tuần.',
            style: TextStyle(fontSize: 12.5, color: t.inkSecondary),
          )
        else
          for (final tpl in _templates)
            Container(
              margin: const EdgeInsets.only(bottom: 10),
              padding: const EdgeInsets.all(11),
              decoration: BoxDecoration(
                color: t.cardSubtle,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: t.border),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              tpl.title,
                              style: TextStyle(
                                fontWeight: FontWeight.w800,
                                fontSize: 13,
                                color: t.ink,
                              ),
                            ),
                            Text(
                              '${tpl.weekdaysLabel} • Khung giờ ${tpl.timeLabel}',
                              style: TextStyle(
                                fontSize: 11.5,
                                color: t.inkSecondary,
                              ),
                            ),
                          ],
                        ),
                      ),
                      Switch.adaptive(
                        value: tpl.active,
                        onChanged: (val) async {
                          final next = await RecurringScheduleStore.toggleActive(
                            widget.userScope,
                            tpl.id,
                            val,
                          );
                          if (mounted) setState(() => _templates = next);
                        },
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    children: [
                      FilledButton.icon(
                        key: Key('launch-recurring-${tpl.id}'),
                        onPressed: () {
                          final details =
                              RecurringDeliveryEngine.buildOrderLaunchDetails(
                                tpl,
                              );
                          Navigator.of(context).pop();
                          widget.onLaunchOrderWithDetails(details);
                        },
                        icon: const GhstButtonIcon.glyph(
                          GhstActionKind.bolt,
                          size: 14,
                          color: Colors.white,
                        ),
                        label: const Text('Đặt ngay 1 chạm'),
                      ),
                      TextButton.icon(
                        onPressed: () async {
                          final next = await RecurringScheduleStore.remove(
                            widget.userScope,
                            tpl.id,
                          );
                          if (mounted) setState(() => _templates = next);
                        },
                        icon: GhstButtonIcon.glyph(
                          GhstActionKind.delete,
                          size: 14,
                          color: t.rose.icon,
                        ),
                        label: const Text('Xóa mẫu'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
      ],
    );
  }

  Widget _buildGreenWalletTab(GhstThemeTokens t, GreenCarbonSummary green) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: t.emerald.fill,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: t.emerald.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              GhstButtonIcon.glyph(
                GhstActionKind.eco,
                size: 20,
                color: t.emerald.icon,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Danh hiệu: ${green.badgeTitleVi}',
                  style: TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: 14,
                    color: t.emerald.foreground,
                  ),
                ),
              ),
              Text(
                '${green.totalCo2SavedGrams} g CO₂',
                style: TextStyle(
                  fontWeight: FontWeight.w900,
                  fontSize: 15,
                  color: t.emerald.foreground,
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            '${green.equivalentTreesTextVi}\n• Chuyến Xe điện EV: ${green.evOrderCount} đơn • Gom đơn đa điểm TSP: ${green.multiStopOrderCount} đơn\n• Điểm Xanh khả dụng: ${green.availableGreenPoints} điểm (đã đổi ${green.redeemedGreenPoints} điểm)',
            style: TextStyle(fontSize: 12, color: t.ink),
          ),
          const SizedBox(height: 10),
          FilledButton.icon(
            key: const Key('redeem-green-voucher-btn'),
            onPressed: green.canRedeem15kVoucher
                ? () async {
                    final next = await GreenCarbonStore.redeemVoucher(
                      widget.userScope,
                    );
                    if (!mounted) return;
                    setState(() {
                      _redeemedPoints = next;
                      _bannerNotice =
                          'Đã đổi 50 Điểm Xanh nhận Voucher GREEN15K (-15.000đ cước giao xe điện EV)!';
                    });
                  }
                : null,
            icon: const GhstButtonIcon.glyph(
              GhstActionKind.voucher,
              size: 15,
              color: Colors.white,
            ),
            label: Text(
              green.canRedeem15kVoucher
                  ? 'Đổi 50 Điểm Xanh → Voucher GREEN15K (-15.000đ)'
                  : 'Cần đủ 50 Điểm Xanh để đổi Voucher -15.000đ (hiện có ${green.availableGreenPoints})',
            ),
          ),
        ],
      ),
    );
  }
}
