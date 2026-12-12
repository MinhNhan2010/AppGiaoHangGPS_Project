import 'package:flutter/material.dart';

import '../../core/gps/next_gen_logistics_suite_engine.dart';
import '../../core/gps/smart_operations_suite_engine.dart';
import '../../core/theme/ghst_theme_tokens.dart';
import '../../core/utils/currency_formatter.dart';
import '../../domain/entities/geo_point.dart';
import 'ghst_button_icon.dart';

/// Bảng Dẫn đường Giọng nói Tiếng Việt & Chế độ Rảnh tay (#4) + Cảnh báo Tuyến Ngập/Kẹt (#10).
class DriverVoiceAndHandsFreeCard extends StatefulWidget {
  const DriverVoiceAndHandsFreeCard({
    super.key,
    required this.driverPoint,
    required this.activeOrder,
    required this.queueCount,
    required this.activeHazards,
    this.onTriggerPrimaryAction,
  });

  final GeoPoint driverPoint;
  final Map<String, dynamic>? activeOrder;
  final int queueCount;
  final List<CommunityHazardPin> activeHazards;
  final VoidCallback? onTriggerPrimaryAction;

  @override
  State<DriverVoiceAndHandsFreeCard> createState() =>
      _DriverVoiceAndHandsFreeCardState();
}

class _DriverVoiceAndHandsFreeCardState
    extends State<DriverVoiceAndHandsFreeCard> {
  bool _voiceEnabled = true;
  int _spokenCount = 0;

  RouteHazardImpact? _evaluateActiveOrderHazards() {
    final ord = widget.activeOrder;
    if (ord == null) return null;
    final details = ord['details'] is Map ? ord['details'] as Map : const {};
    final pLat = (details['pickup_lat'] as num?)?.toDouble();
    final pLng = (details['pickup_lng'] as num?)?.toDouble();
    final dLat = (details['dropoff_lat'] as num?)?.toDouble();
    final dLng = (details['dropoff_lng'] as num?)?.toDouble();
    if (pLat == null || pLng == null || dLat == null || dLng == null) {
      return null;
    }
    return HazardAwareRoutingEngine.evaluateRoute(
      pickup: GeoPoint(latitude: pLat, longitude: pLng),
      dropoff: GeoPoint(latitude: dLat, longitude: dLng),
      activeHazards: widget.activeHazards,
      vehicleId: '${details['vehicle_type'] ?? 'motorbike'}',
    );
  }

  Future<void> _openHandsFreeHud(
    BuildContext context,
    VoiceGuidanceCue cue,
  ) async {
    await showDialog<void>(
      context: context,
      builder: (ctx) {
        final t =
            Theme.of(ctx).extension<GhstThemeTokens>() ?? GhstThemeTokens.light;
        return AlertDialog(
          key: const Key('driver-handsfree-hud-dialog'),
          title: Row(
            children: [
              GhstButtonIcon.glyph(
                GhstActionKind.directions,
                size: 20,
                color: t.primary,
              ),
              const SizedBox(width: 8),
              const Expanded(
                child: Text(
                  'Chế độ Lái xe Rảnh tay (Hands-Free)',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
                ),
              ),
            ],
          ),
          content: SizedBox(
            width: 440,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: t.sapphire.fill,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: t.sapphire.border),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        cue.maneuverLabelVi,
                        style: TextStyle(
                          fontWeight: FontWeight.w900,
                          fontSize: 18,
                          color: t.sapphire.foreground,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        cue.spokenScriptVi,
                        style: TextStyle(fontSize: 13.5, color: t.ink),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                SizedBox(
                  height: 52,
                  child: FilledButton.icon(
                    key: const Key('handsfree-speak-now-btn'),
                    onPressed: () {
                      setState(() => _spokenCount++);
                      Navigator.of(ctx).pop();
                    },
                    icon: const GhstButtonIcon.glyph(
                      GhstActionKind.play,
                      size: 18,
                      color: Colors.white,
                    ),
                    label: const Text(
                      'ĐỌC TO CHỈ DẪN NGÃ RẼ',
                      style: TextStyle(fontWeight: FontWeight.w800),
                    ),
                  ),
                ),
                if (widget.onTriggerPrimaryAction != null) ...[
                  const SizedBox(height: 8),
                  SizedBox(
                    height: 52,
                    child: OutlinedButton.icon(
                      onPressed: () {
                        Navigator.of(ctx).pop();
                        widget.onTriggerPrimaryAction!();
                      },
                      icon: GhstButtonIcon.glyph(
                        GhstActionKind.checkCircle,
                        size: 18,
                        color: t.emerald.icon,
                      ),
                      label: Text(
                        cue.nextActionHintVi.toUpperCase(),
                        style: const TextStyle(fontWeight: FontWeight.w800),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('Thu nhỏ'),
            ),
          ],
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final t =
        Theme.of(context).extension<GhstThemeTokens>() ?? GhstThemeTokens.light;
    final cue = VoiceGuidanceEngine.buildNavigationCue(
      driverPoint: widget.driverPoint,
      activeOrder: widget.activeOrder,
      incomingQueueCount: widget.queueCount,
    );
    final hazardImpact = _evaluateActiveOrderHazards();

    return Container(
      key: const Key('driver-voice-handsfree-card'),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: t.cardSurface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: t.sapphire.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              GhstButtonIcon.glyph(
                GhstActionKind.directions,
                size: 18,
                color: t.sapphire.icon,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Dẫn đường Giọng nói Tiếng Việt & Rảnh tay',
                  style: TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: 13,
                    color: t.ink,
                  ),
                ),
              ),
              Switch.adaptive(
                key: const Key('driver-voice-toggle'),
                value: _voiceEnabled,
                onChanged: (v) => setState(() => _voiceEnabled = v),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            _voiceEnabled
                ? '🔊 "${cue.spokenScriptVi}"${_spokenCount > 0 ? ' (Đã phát $_spokenCount lần)' : ''}'
                : 'Đang tắt đọc tự động · Bật công tắc để nghe chỉ dẫn ngã rẽ OSRM.',
            style: TextStyle(fontSize: 11.5, color: t.inkSecondary),
          ),
          if (hazardImpact != null && hazardImpact.hasHazard) ...[
            const SizedBox(height: 8),
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: t.amber.fill,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: t.amber.border),
              ),
              child: Text(
                hazardImpact.advisoryVi,
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w700,
                  color: t.amber.foreground,
                ),
              ),
            ),
          ],
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              OutlinedButton.icon(
                key: const Key('driver-speak-cue-btn'),
                onPressed: _voiceEnabled
                    ? () => setState(() => _spokenCount++)
                    : null,
                icon: GhstButtonIcon.glyph(
                  GhstActionKind.play,
                  size: 14,
                  color: t.primary,
                ),
                label: const Text('Phát giọng đọc'),
              ),
              FilledButton.tonalIcon(
                key: const Key('driver-open-handsfree-btn'),
                onPressed: () => _openHandsFreeHud(context, cue),
                icon: GhstButtonIcon.glyph(
                  GhstActionKind.fullscreen,
                  size: 14,
                  color: t.primary,
                ),
                label: const Text('Mở HUD Nút lớn'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Bản đồ nhiệt nhu cầu đơn hàng & Khung giờ Vàng cho Tài xế (#5).
class DriverDemandHeatmapCard extends StatelessWidget {
  const DriverDemandHeatmapCard({
    super.key,
    required this.summary,
    this.onNavigateToZone,
  });

  final DriverDemandHeatmapSummary summary;
  final ValueChanged<DemandHotspotZone>? onNavigateToZone;

  @override
  Widget build(BuildContext context) {
    final t =
        Theme.of(context).extension<GhstThemeTokens>() ?? GhstThemeTokens.light;
    return Container(
      key: const Key('driver-demand-heatmap-card'),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: t.cardSurface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: t.amber.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              GhstButtonIcon.glyph(
                GhstActionKind.bolt,
                size: 18,
                color: t.amber.icon,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Bản đồ Nhiệt Nhu cầu & Khung Giờ Vàng',
                  style: TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: 13,
                    color: t.ink,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            summary.peakWindowBannerVi,
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w600,
              color: t.amber.foreground,
            ),
          ),
          const SizedBox(height: 8),
          for (final z in summary.zones.take(4))
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Row(
                children: [
                  Expanded(
                    flex: 4,
                    child: Text(
                      '${z.zoneName} (${z.distanceFromDriverKm.toStringAsFixed(1)} km)',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 11.5, color: t.ink),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    flex: 3,
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(99),
                      child: LinearProgressIndicator(
                        value: z.activeOrders == 0 ? 0.08 : z.intensity,
                        minHeight: 7,
                        backgroundColor: t.cardMuted,
                        color: z.surgeMultiplier >= 1.4
                            ? t.rose.icon
                            : z.surgeMultiplier >= 1.2
                            ? t.amber.icon
                            : t.emerald.icon,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    '${z.activeOrders} đơn · ${z.surgeMultiplier.toStringAsFixed(1)}x',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w800,
                      color: t.ink,
                    ),
                  ),
                  if (onNavigateToZone != null) ...[
                    const SizedBox(width: 4),
                    InkWell(
                      key: Key('heatmap-goto-${z.zoneId}'),
                      onTap: () => onNavigateToZone!(z),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 4,
                          vertical: 2,
                        ),
                        child: GhstButtonIcon.glyph(
                          GhstActionKind.gps,
                          size: 14,
                          color: t.primary,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
        ],
      ),
    );
  }
}

/// Sổ Chi phí Xăng/Sạc Điện & Lãi ròng Thực nhận cho Tài xế (#6).
class DriverNetProfitTrackerCard extends StatelessWidget {
  const DriverNetProfitTrackerCard({
    super.key,
    required this.report,
    required this.vehicleLabelVi,
  });

  final DriverNetProfitReport report;
  final String vehicleLabelVi;

  @override
  Widget build(BuildContext context) {
    final t =
        Theme.of(context).extension<GhstThemeTokens>() ?? GhstThemeTokens.light;
    return Container(
      key: const Key('driver-net-profit-card'),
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
                GhstActionKind.wallet,
                size: 18,
                color: t.emerald.icon,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Sổ Chi phí Vận hành & Lãi ròng ($vehicleLabelVi)',
                  style: TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: 13,
                    color: t.ink,
                  ),
                ),
              ),
              Text(
                CurrencyFormatter.formatVnd(report.netProfitVnd),
                style: TextStyle(
                  fontWeight: FontWeight.w900,
                  fontSize: 14.5,
                  color: t.emerald.foreground,
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 12,
            runSpacing: 4,
            children: [
              Text(
                'Doanh thu 80%: ${CurrencyFormatter.formatVnd(report.grossRevenue80Vnd)}',
                style: TextStyle(fontSize: 11.5, color: t.inkSecondary),
              ),
              if (report.questBonusVnd > 0)
                Text(
                  'Thưởng mốc: +${CurrencyFormatter.formatVnd(report.questBonusVnd)}',
                  style: TextStyle(fontSize: 11.5, color: t.emerald.foreground),
                ),
              Text(
                'Xăng/điện (${report.totalDistanceKm.toStringAsFixed(1)} km · ${report.vehicleCostRatePerKmVnd}đ/km): -${CurrencyFormatter.formatVnd(report.estimatedEnergyCostVnd)}',
                style: TextStyle(fontSize: 11.5, color: t.rose.foreground),
              ),
              Text(
                'Biên lãi ròng: ${report.profitMarginPct.toStringAsFixed(1)}%',
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w700,
                  color: t.ink,
                ),
              ),
              if (report.co2SavedGrams > 0)
                Text(
                  'Giảm phát thải EV: -${report.co2SavedGrams} g CO₂',
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                    color: t.emerald.foreground,
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}
