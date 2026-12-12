import 'package:flutter/material.dart';

import '../../core/gps/smart_operations_suite_engine.dart';
import '../../core/theme/ghst_theme_tokens.dart';
import '../../core/utils/currency_formatter.dart';
import '../../domain/entities/geo_point.dart';
import 'ghst_button_icon.dart';

/// Thanh thao tác nhanh cho Tài xế: Ghim kẹt xe/ngập cộng đồng (60p) + SOS 1 chạm.
class DriverHazardAndSosBar extends StatelessWidget {
  const DriverHazardAndSosBar({
    super.key,
    required this.driverPoint,
    required this.driverName,
    required this.driverPhone,
    this.activeOrderCode = '',
    required this.activeHazards,
    required this.onPinAdded,
    required this.onPinDismissed,
    required this.onSosSent,
  });

  final GeoPoint driverPoint;
  final String driverName;
  final String driverPhone;
  final String activeOrderCode;
  final List<CommunityHazardPin> activeHazards;
  final ValueChanged<List<CommunityHazardPin>> onPinAdded;
  final ValueChanged<List<CommunityHazardPin>> onPinDismissed;
  final ValueChanged<DriverSosAlert> onSosSent;

  Future<void> _openHazardDialog(BuildContext context) async {
    String kind = 'traffic_jam';
    final noteCtrl = TextEditingController();
    final added = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) => AlertDialog(
          title: const Text('Ghim cảnh báo giao thông (60 phút)'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Tọa độ GPS: ${driverPoint.latitude.toStringAsFixed(4)}, ${driverPoint.longitude.toStringAsFixed(4)}',
                style: const TextStyle(fontSize: 12),
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final item in const [
                    ('traffic_jam', 'Kẹt xe nặng'),
                    ('flood', 'Ngập nước'),
                    ('truck_ban', 'Chặn đường / Cấm tải'),
                    ('roadwork', 'Thi công'),
                  ])
                    ChoiceChip(
                      label: Text(item.$2),
                      selected: kind == item.$1,
                      onSelected: (_) => setModalState(() => kind = item.$1),
                    ),
                ],
              ),
              const SizedBox(height: 10),
              TextField(
                controller: noteCtrl,
                decoration: const InputDecoration(
                  labelText: 'Mô tả ngắn điểm kẹt / ngập',
                  hintText: 'Ví dụ: Ngã tư Hàng Xanh ngập nửa bánh xe',
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('Hủy'),
            ),
            FilledButton(
              key: const Key('confirm-add-hazard-btn'),
              onPressed: () => Navigator.of(ctx).pop(true),
              child: const Text('Ghim cảnh báo'),
            ),
          ],
        ),
      ),
    );
    final customTitle = noteCtrl.text.trim();
    noteCtrl.dispose();
    if (added != true) return;
    final next = await CommunityHazardStore.addPin(
      kind: kind,
      title: customTitle.isEmpty
          ? (kind == 'flood' ? 'Đoạn đường ngập nước' : 'Điểm ùn tắc giao thông')
          : customTitle,
      latitude: driverPoint.latitude,
      longitude: driverPoint.longitude,
      reporterName: driverName,
    );
    onPinAdded(next);
  }

  Future<void> _openSosDialog(BuildContext context) async {
    String category = 'accident';
    final noteCtrl = TextEditingController();
    final sent = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) => AlertDialog(
          title: const Text('Gửi tín hiệu khẩn cấp SOS'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Tín hiệu SOS và tọa độ GPS hiện tại sẽ được ưu tiên đưa thẳng lên Radar Quản trị viên.',
                style: TextStyle(fontSize: 12.5),
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final item in const [
                    ('accident', 'Va chạm giao thông'),
                    ('breakdown', 'Hỏng xe giữa đường'),
                    ('security', 'Sự cố an ninh'),
                    ('medical', 'Hỗ trợ y tế'),
                  ])
                    ChoiceChip(
                      label: Text(item.$2),
                      selected: category == item.$1,
                      onSelected: (_) => setModalState(() => category = item.$1),
                    ),
                ],
              ),
              const SizedBox(height: 10),
              TextField(
                controller: noteCtrl,
                decoration: const InputDecoration(
                  labelText: 'Tình trạng hiện tại',
                  hintText: 'Mô tả ngắn để điều hành viên liên hệ hỗ trợ',
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('Đóng'),
            ),
            FilledButton(
              key: const Key('confirm-send-sos-btn'),
              onPressed: () => Navigator.of(ctx).pop(true),
              style: FilledButton.styleFrom(backgroundColor: const Color(0xFFDC2626)),
              child: const Text('Xác nhận phát SOS'),
            ),
          ],
        ),
      ),
    );
    final note = noteCtrl.text.trim();
    noteCtrl.dispose();
    if (sent != true) return;
    final list = await DriverSosStore.sendSos(
      driverName: driverName,
      driverPhone: driverPhone,
      orderCode: activeOrderCode.isEmpty ? 'Trực tuyến chung' : activeOrderCode,
      category: category,
      note: note.isEmpty ? 'Tài xế yêu cầu hỗ trợ khẩn cấp tại vị trí GPS.' : note,
      latitude: driverPoint.latitude,
      longitude: driverPoint.longitude,
    );
    if (list.isNotEmpty) {
      onSosSent(list.first);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).extension<GhstThemeTokens>() ?? GhstThemeTokens.light;
    final now = DateTime.now();
    return Container(
      key: const Key('driver-hazard-sos-bar'),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: t.cardSurface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: t.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              OutlinedButton.icon(
                key: const Key('driver-pin-hazard-btn'),
                onPressed: () => _openHazardDialog(context),
                icon: GhstButtonIcon.glyph(
                  GhstActionKind.flag,
                  size: 16,
                  color: t.amber.icon,
                ),
                label: Text('Ghim kẹt xe / ngập (${activeHazards.length})'),
              ),
              FilledButton.icon(
                key: const Key('driver-sos-btn'),
                onPressed: () => _openSosDialog(context),
                style: FilledButton.styleFrom(
                  backgroundColor: const Color(0xFFDC2626),
                  foregroundColor: Colors.white,
                ),
                icon: const GhstButtonIcon.glyph(
                  GhstActionKind.warning,
                  size: 16,
                  color: Colors.white,
                ),
                label: const Text('SOS Khẩn cấp'),
              ),
            ],
          ),
          if (activeHazards.isNotEmpty) ...[
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final pin in activeHazards.take(4))
                  Chip(
                    avatar: GhstButtonIcon.glyph(
                      GhstActionKind.warning,
                      size: 14,
                      color: t.amber.icon,
                    ),
                    label: Text(
                      '${pin.kindLabel}: ${pin.title} (${pin.remainingMinutesAt(now)}p)',
                      style: const TextStyle(fontSize: 11.5),
                    ),
                    backgroundColor: t.amber.fill,
                    side: BorderSide(color: t.amber.border),
                    deleteIcon: GhstButtonIcon.glyph(
                      GhstActionKind.close,
                      size: 13,
                      color: t.amber.foreground,
                    ),
                    onDeleted: () async {
                      final next = await CommunityHazardStore.dismissPin(pin.id);
                      onPinDismissed(next);
                    },
                    visualDensity: VisualDensity.compact,
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

/// Bộ lọc nhận cuốc tiện đường về nhà cho Tài xế.
class DriverDestinationFilterCard extends StatelessWidget {
  const DriverDestinationFilterCard({
    super.key,
    required this.enabled,
    required this.selectedPreset,
    required this.matchedCount,
    required this.onToggle,
    required this.onPresetChanged,
  });

  final bool enabled;
  final DriverDestinationPreset selectedPreset;
  final int matchedCount;
  final ValueChanged<bool> onToggle;
  final ValueChanged<DriverDestinationPreset> onPresetChanged;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).extension<GhstThemeTokens>() ?? GhstThemeTokens.light;
    return Container(
      key: const Key('driver-destination-filter-card'),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: enabled ? t.cyan.fill : t.cardSurface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: enabled ? t.cyan.border : t.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              GhstButtonIcon.glyph(
                GhstActionKind.home,
                size: 17,
                color: enabled ? t.cyan.icon : t.inkMuted,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Chế độ Tiện đường về nhà',
                      style: TextStyle(
                        fontWeight: FontWeight.w800,
                        fontSize: 13,
                        color: t.ink,
                      ),
                    ),
                    Text(
                      enabled
                          ? 'Đang lọc đơn hướng về ${selectedPreset.label} ($matchedCount đơn phù hợp)'
                          : 'Bật để ưu tiên các đơn có điểm giao cùng hướng về',
                      style: TextStyle(fontSize: 11.5, color: t.inkSecondary),
                    ),
                  ],
                ),
              ),
              Switch.adaptive(
                key: const Key('driver-go-home-switch'),
                value: enabled,
                onChanged: onToggle,
              ),
            ],
          ),
          if (enabled) ...[
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final p in DriverGoHomeFilter.presets)
                  ChoiceChip(
                    key: Key('gohome-preset-${p.id}'),
                    label: Text(p.label, style: const TextStyle(fontSize: 12)),
                    selected: selectedPreset.id == p.id,
                    onSelected: (_) => onPresetChanged(p),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

/// Bảng nhiệm vụ thưởng theo mốc chuyến trong ngày của Tài xế (5 / 10 / 15 chuyến).
class DriverDailyQuestCard extends StatelessWidget {
  const DriverDailyQuestCard({
    super.key,
    required this.summary,
    required this.onClaimTier,
  });

  final DriverQuestSummary summary;
  final ValueChanged<int> onClaimTier;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).extension<GhstThemeTokens>() ?? GhstThemeTokens.light;
    final progress = (summary.completedToday / 15).clamp(0.0, 1.0);
    return Container(
      key: const Key('driver-daily-quest-card'),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: t.cardSurface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: t.emerald.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              GhstButtonIcon.glyph(
                GhstActionKind.gift,
                size: 18,
                color: t.emerald.icon,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Nhiệm vụ thưởng ngày (${summary.completedToday}/15 chuyến)',
                  style: TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: 13,
                    color: t.ink,
                  ),
                ),
              ),
              if (summary.totalClaimedVnd > 0)
                Text(
                  'Đã nhận ${CurrencyFormatter.formatVnd(summary.totalClaimedVnd)}',
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                    color: t.emerald.foreground,
                  ),
                ),
            ],
          ),
          const SizedBox(height: 8),
          ClipRRect(
            borderRadius: BorderRadius.circular(99),
            child: LinearProgressIndicator(
              value: progress,
              minHeight: 7,
              backgroundColor: t.cardMuted,
              color: t.emerald.icon,
            ),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              for (final tier in summary.tiers)
                FilledButton.tonalIcon(
                  key: Key('quest-tier-${tier.targetTrips}'),
                  onPressed: tier.unlocked && !tier.claimed
                      ? () => onClaimTier(tier.targetTrips)
                      : null,
                  icon: GhstButtonIcon.glyph(
                    tier.claimed
                        ? GhstActionKind.checkCircle
                        : tier.unlocked
                        ? GhstActionKind.bolt
                        : GhstActionKind.lock,
                    size: 14,
                    color: tier.claimed
                        ? t.emerald.icon
                        : tier.unlocked
                        ? t.amber.icon
                        : t.inkMuted,
                  ),
                  label: Text(
                    tier.claimed
                        ? '${tier.targetTrips} chuyến (Đã nhận)'
                        : 'Mốc ${tier.targetTrips}: +${CurrencyFormatter.formatVnd(tier.rewardVnd)}',
                    style: const TextStyle(fontSize: 11.5),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            'Gợi ý AI khu vực nhiều đơn: ${summary.hotspotHint}',
            style: TextStyle(fontSize: 11.5, color: t.inkSecondary),
          ),
        ],
      ),
    );
  }
}
