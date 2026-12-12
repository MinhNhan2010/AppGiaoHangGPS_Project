import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../core/gps/smart_operations_suite_engine.dart';
import '../../core/theme/ghst_theme_tokens.dart';
import '../../domain/entities/geo_point.dart';
import 'ghst_button_icon.dart';

/// Biểu ngữ cảnh báo SOS khẩn cấp từ Tài xế & Ghim kẹt xe/ngập cộng đồng trong CMS Admin.
class AdminSosAndHazardsBanner extends StatelessWidget {
  const AdminSosAndHazardsBanner({
    super.key,
    required this.sosAlerts,
    required this.hazards,
    required this.onUpdateSosStatus,
    required this.onDismissHazard,
  });

  final List<DriverSosAlert> sosAlerts;
  final List<CommunityHazardPin> hazards;
  final void Function(String alertId, String status) onUpdateSosStatus;
  final ValueChanged<String> onDismissHazard;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).extension<GhstThemeTokens>() ?? GhstThemeTokens.light;
    final openSos = sosAlerts.where((a) => a.isOpen).toList();
    if (openSos.isEmpty && hazards.isEmpty) {
      return const SizedBox.shrink();
    }
    final now = DateTime.now();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final alert in openSos)
          Container(
            key: Key('admin-sos-banner-${alert.id}'),
            margin: const EdgeInsets.only(bottom: 10),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: const Color(0xFFFEF2F2),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: const Color(0xFFEF4444), width: 1.4),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const GhstButtonIcon.glyph(
                      GhstActionKind.warning,
                      size: 18,
                      color: Color(0xFFDC2626),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'SOS KHẨN CẤP: ${alert.categoryLabel} • ${alert.driverName}',
                        style: const TextStyle(
                          fontWeight: FontWeight.w800,
                          fontSize: 13.5,
                          color: Color(0xFF991B1B),
                        ),
                      ),
                    ),
                    Chip(
                      label: Text(
                        alert.status == 'acknowledged' ? 'Đang xử lý' : 'Mới',
                        style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700),
                      ),
                      visualDensity: VisualDensity.compact,
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  'Đơn: ${alert.orderCode} • GPS: ${alert.latitude.toStringAsFixed(5)}, ${alert.longitude.toStringAsFixed(5)} • ${alert.note}',
                  style: const TextStyle(fontSize: 12, color: Color(0xFF7F1D1D)),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  children: [
                    if (alert.status == 'active')
                      OutlinedButton.icon(
                        key: Key('admin-sos-ack-${alert.id}'),
                        onPressed: () => onUpdateSosStatus(alert.id, 'acknowledged'),
                        icon: const GhstButtonIcon.glyph(
                          GhstActionKind.phone,
                          size: 14,
                          color: Color(0xFF991B1B),
                        ),
                        label: const Text('Tiếp nhận liên hệ'),
                      ),
                    FilledButton.icon(
                      key: Key('admin-sos-resolve-${alert.id}'),
                      onPressed: () => onUpdateSosStatus(alert.id, 'resolved'),
                      icon: const GhstButtonIcon.glyph(
                        GhstActionKind.checkCircle,
                        size: 14,
                        color: Colors.white,
                      ),
                      label: const Text('Đánh dấu đã hỗ trợ'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        if (hazards.isNotEmpty)
          Container(
            key: const Key('admin-hazards-banner'),
            margin: const EdgeInsets.only(bottom: 10),
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: t.amber.fill,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: t.amber.border),
            ),
            child: Wrap(
              spacing: 8,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                GhstButtonIcon.glyph(
                  GhstActionKind.flag,
                  size: 15,
                  color: t.amber.icon,
                ),
                Text(
                  'Cảnh báo đường tài xế ghim (${hazards.length}):',
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 12,
                    color: t.amber.foreground,
                  ),
                ),
                for (final pin in hazards.take(4))
                  Chip(
                    label: Text(
                      '${pin.kindLabel}: ${pin.title} (${pin.remainingMinutesAt(now)}p)',
                      style: const TextStyle(fontSize: 11),
                    ),
                    onDeleted: () => onDismissHazard(pin.id),
                    deleteIcon: GhstButtonIcon.glyph(
                      GhstActionKind.close,
                      size: 13,
                      color: t.amber.foreground,
                    ),
                    visualDensity: VisualDensity.compact,
                  ),
              ],
            ),
          ),
      ],
    );
  }
}

/// Hộp thoại Tua lại lịch sử hành trình GPS (Trip Replay) trong CMS Quản trị viên.
class AdminTripReplayDialog extends StatefulWidget {
  const AdminTripReplayDialog({
    super.key,
    required this.trackingCode,
    required this.pickup,
    required this.dropoff,
    this.currentDriver,
    this.rawTrackingLogs = const [],
  });

  final String trackingCode;
  final GeoPoint pickup;
  final GeoPoint dropoff;
  final GeoPoint? currentDriver;
  final List<Map<String, dynamic>> rawTrackingLogs;

  @override
  State<AdminTripReplayDialog> createState() => _AdminTripReplayDialogState();
}

class _AdminTripReplayDialogState extends State<AdminTripReplayDialog> {
  late final List<TripReplayFrame> _frames = TripReplayEngine.buildFrames(
    pickup: widget.pickup,
    dropoff: widget.dropoff,
    currentDriver: widget.currentDriver,
    rawTrackingLogs: widget.rawTrackingLogs,
  );
  int _index = 0;
  bool _playing = false;
  int _speedMultiplier = 1;
  Timer? _timer;

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  void _togglePlay() {
    if (_playing) {
      _timer?.cancel();
      setState(() => _playing = false);
      return;
    }
    if (_index >= _frames.length - 1) {
      _index = 0;
    }
    setState(() => _playing = true);
    _restartTimer();
  }

  void _restartTimer() {
    _timer?.cancel();
    final ms = (560 / _speedMultiplier).round().clamp(120, 600);
    _timer = Timer.periodic(Duration(milliseconds: ms), (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }
      if (_index >= _frames.length - 1) {
        timer.cancel();
        setState(() => _playing = false);
      } else {
        setState(() => _index++);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).extension<GhstThemeTokens>() ?? GhstThemeTokens.light;
    final frame = _frames[_index];
    final timeStr =
        '${frame.recordedAt.hour.toString().padLeft(2, '0')}:${frame.recordedAt.minute.toString().padLeft(2, '0')}:${frame.recordedAt.second.toString().padLeft(2, '0')}';

    return AlertDialog(
      key: const Key('admin-trip-replay-dialog'),
      title: Row(
        children: [
          GhstButtonIcon.glyph(
            GhstActionKind.route,
            size: 18,
            color: t.primary,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              'Phát lại hành trình GPS • ${widget.trackingCode}',
              style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
            ),
          ),
        ],
      ),
      content: SizedBox(
        width: 520,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: SizedBox(
                  width: double.infinity,
                  height: 155,
                  child: CustomPaint(
                    painter: _TripReplayPainter(
                      frames: _frames,
                      currentIndex: _index,
                      accentColor: t.primary,
                      bgColor: t.canvasElevated,
                      gridColor: t.border,
                    ),
                  ),
                ),
              ),
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: t.cardSubtle,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: t.border),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      'Mốc ${_index + 1}/${_frames.length}: ${frame.label}\nGPS: ${frame.latitude.toStringAsFixed(5)}, ${frame.longitude.toStringAsFixed(5)}',
                      style: TextStyle(fontSize: 12, color: t.ink),
                    ),
                  ),
                  Text(
                    '${frame.speedKmh.toStringAsFixed(1)} km/h\n$timeStr',
                    textAlign: TextAlign.right,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: t.primary,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 6),
            Slider(
              key: const Key('trip-replay-slider'),
              min: 0,
              max: math.max(1, _frames.length - 1).toDouble(),
              divisions: math.max(1, _frames.length - 1),
              value: _index.toDouble(),
              onChanged: (v) {
                setState(() => _index = v.round().clamp(0, _frames.length - 1));
              },
            ),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                FilledButton.icon(
                  key: const Key('trip-replay-play-btn'),
                  onPressed: _togglePlay,
                  icon: GhstButtonIcon.glyph(
                    _playing ? GhstActionKind.pause : GhstActionKind.play,
                    size: 15,
                    color: Colors.white,
                  ),
                  label: Text(_playing ? 'Tạm dừng' : 'Phát lại'),
                ),
                for (final spd in const [1, 2, 4])
                  ChoiceChip(
                    key: Key('trip-replay-speed-${spd}x'),
                    label: Text('${spd}x'),
                    selected: _speedMultiplier == spd,
                    onSelected: (_) {
                      setState(() => _speedMultiplier = spd);
                      if (_playing) _restartTimer();
                    },
                  ),
              ],
            ),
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
}

class _TripReplayPainter extends CustomPainter {
  _TripReplayPainter({
    required this.frames,
    required this.currentIndex,
    required this.accentColor,
    required this.bgColor,
    required this.gridColor,
  });

  final List<TripReplayFrame> frames;
  final int currentIndex;
  final Color accentColor;
  final Color bgColor;
  final Color gridColor;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(Offset.zero & size, Paint()..color = bgColor);
    final gridPaint = Paint()
      ..color = gridColor.withValues(alpha: 0.55)
      ..strokeWidth = 1;
    for (var i = 1; i < 6; i++) {
      final y = size.height * (i / 6);
      canvas.drawLine(Offset(0, y), Offset(size.width, y), gridPaint);
      final x = size.width * (i / 6);
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), gridPaint);
    }
    if (frames.isEmpty) return;

    var minLat = frames.first.latitude;
    var maxLat = frames.first.latitude;
    var minLng = frames.first.longitude;
    var maxLng = frames.first.longitude;
    for (final f in frames) {
      minLat = math.min(minLat, f.latitude);
      maxLat = math.max(maxLat, f.latitude);
      minLng = math.min(minLng, f.longitude);
      maxLng = math.max(maxLng, f.longitude);
    }
    final latSpan = math.max(0.002, maxLat - minLat);
    final lngSpan = math.max(0.002, maxLng - minLng);
    const pad = 26.0;

    Offset toOffset(TripReplayFrame f) {
      final nx = (f.longitude - minLng) / lngSpan;
      final ny = 1.0 - ((f.latitude - minLat) / latSpan);
      return Offset(
        pad + nx * (size.width - pad * 2),
        pad + ny * (size.height - pad * 2),
      );
    }

    final pts = frames.map(toOffset).toList();
    final fullPath = Path()..moveTo(pts.first.dx, pts.first.dy);
    for (final p in pts.skip(1)) {
      fullPath.lineTo(p.dx, p.dy);
    }
    canvas.drawPath(
      fullPath,
      Paint()
        ..color = gridColor
        ..strokeWidth = 4
        ..style = PaintingStyle.stroke,
    );

    final activePath = Path()..moveTo(pts.first.dx, pts.first.dy);
    for (var i = 1; i <= currentIndex && i < pts.length; i++) {
      activePath.lineTo(pts[i].dx, pts[i].dy);
    }
    canvas.drawPath(
      activePath,
      Paint()
        ..color = accentColor
        ..strokeWidth = 4.5
        ..strokeCap = StrokeCap.round
        ..style = PaintingStyle.stroke,
    );

    // Pickup point (emerald), Dropoff point (rose), Moving Vehicle (accent)
    canvas.drawCircle(pts.first, 6.5, Paint()..color = const Color(0xFF059669));
    canvas.drawCircle(pts.last, 6.5, Paint()..color = const Color(0xFFE11D48));
    final cur = pts[currentIndex.clamp(0, pts.length - 1)];
    canvas.drawCircle(cur, 11, Paint()..color = accentColor.withValues(alpha: 0.25));
    canvas.drawCircle(cur, 6.5, Paint()..color = accentColor);
    canvas.drawCircle(
      cur,
      6.5,
      Paint()
        ..color = Colors.white
        ..strokeWidth = 2
        ..style = PaintingStyle.stroke,
    );
  }

  @override
  bool shouldRepaint(covariant _TripReplayPainter oldDelegate) =>
      oldDelegate.currentIndex != currentIndex || oldDelegate.frames != frames;
}

/// Thẻ tự động đánh giá cung - cầu theo vùng Geofence và đề xuất bật phụ phí cao điểm.
class AdminDynamicSurgeCard extends StatelessWidget {
  const AdminDynamicSurgeCard({
    super.key,
    required this.assessment,
    required this.onApplyRecommendedBps,
  });

  final DynamicSurgeAssessment assessment;
  final ValueChanged<int> onApplyRecommendedBps;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).extension<GhstThemeTokens>() ?? GhstThemeTokens.light;
    final highDemand = assessment.recommendedBps > 10000;
    return Container(
      key: const Key('admin-dynamic-surge-card'),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: highDemand ? t.amber.fill : t.cardSubtle,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: highDemand ? t.amber.border : t.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              GhstButtonIcon.glyph(
                GhstActionKind.bolt,
                size: 18,
                color: highDemand ? t.amber.icon : t.emerald.icon,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Điều chỉnh phụ phí cao điểm theo Cung - Cầu (Dynamic Surge)',
                      style: TextStyle(
                        fontWeight: FontWeight.w800,
                        fontSize: 13.5,
                        color: t.ink,
                      ),
                    ),
                    Text(
                      assessment.recommendationText,
                      style: TextStyle(fontSize: 12, color: t.inkSecondary),
                    ),
                  ],
                ),
              ),
              FilledButton.icon(
                key: const Key('apply-dynamic-surge-btn'),
                onPressed: () => onApplyRecommendedBps(assessment.recommendedBps),
                icon: const GhstButtonIcon.glyph(
                  GhstActionKind.check,
                  size: 14,
                  color: Colors.white,
                ),
                label: Text(
                  assessment.recommendedBps > 10000
                      ? 'Áp dụng ${(assessment.recommendedBps / 10000).toStringAsFixed(1)}x'
                      : 'Giữ chuẩn 1.0x',
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              for (final z in assessment.zones)
                Chip(
                  label: Text(
                    '${z.zoneName}: ${z.pendingOrders} đơn / ${z.onlineDrivers} TX (${z.levelLabel})',
                    style: const TextStyle(fontSize: 11.5),
                  ),
                  visualDensity: VisualDensity.compact,
                ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Bảng giám sát và phát hiện bất thường chống gian lận (Anti-Fraud Monitor).
class AdminAntiFraudMonitorCard extends StatefulWidget {
  const AdminAntiFraudMonitorCard({
    super.key,
    required this.alerts,
    this.onOpenOrder,
  });

  final List<FraudAnomalyAlert> alerts;
  final ValueChanged<String>? onOpenOrder;

  @override
  State<AdminAntiFraudMonitorCard> createState() =>
      _AdminAntiFraudMonitorCardState();
}

class _AdminAntiFraudMonitorCardState extends State<AdminAntiFraudMonitorCard> {
  String _severityFilter = 'all';

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).extension<GhstThemeTokens>() ?? GhstThemeTokens.light;
    final filtered = widget.alerts
        .where((a) => _severityFilter == 'all' || a.severity == _severityFilter)
        .toList();

    return Container(
      key: const Key('admin-antifraud-card'),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: t.cardSurface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: t.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              GhstButtonIcon.glyph(
                GhstActionKind.shield,
                size: 18,
                color: t.rose.icon,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Bảng phát hiện bất thường Anti-Fraud (${widget.alerts.length} cảnh báo)',
                  style: TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: 14,
                    color: t.ink,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            children: [
              for (final opt in const [
                ('all', 'Tất cả'),
                ('high', 'Nghiêm trọng'),
                ('medium', 'Trung bình'),
              ])
                ChoiceChip(
                  key: Key('antifraud-filter-${opt.$1}'),
                  label: Text(opt.$2, style: const TextStyle(fontSize: 11.5)),
                  selected: _severityFilter == opt.$1,
                  onSelected: (_) => setState(() => _severityFilter = opt.$1),
                ),
            ],
          ),
          const SizedBox(height: 8),
          if (filtered.isEmpty)
            Text(
              'Chưa phát hiện hành vi bất thường nào trong tập vận đơn hiện tại.',
              style: TextStyle(fontSize: 12.5, color: t.emerald.foreground),
            )
          else
            for (final alert in filtered.take(6))
              Container(
                margin: const EdgeInsets.only(bottom: 6),
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: alert.severity == 'high' ? t.rose.fill : t.amber.fill,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                    color: alert.severity == 'high' ? t.rose.border : t.amber.border,
                  ),
                ),
                child: Row(
                  children: [
                    GhstButtonIcon.glyph(
                      GhstActionKind.warning,
                      size: 16,
                      color: alert.severity == 'high' ? t.rose.icon : t.amber.icon,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            alert.title,
                            style: TextStyle(
                              fontWeight: FontWeight.w700,
                              fontSize: 12.5,
                              color: t.ink,
                            ),
                          ),
                          Text(
                            alert.detail,
                            style: TextStyle(fontSize: 11.5, color: t.inkSecondary),
                          ),
                        ],
                      ),
                    ),
                    if (alert.orderId != null && widget.onOpenOrder != null)
                      TextButton(
                        onPressed: () => widget.onOpenOrder!(alert.orderId!),
                        child: const Text('Xem đơn'),
                      ),
                  ],
                ),
              ),
        ],
      ),
    );
  }
}
