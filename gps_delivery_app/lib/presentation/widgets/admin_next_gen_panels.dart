import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/gps/next_gen_logistics_suite_engine.dart';
import '../../core/theme/ghst_theme_tokens.dart';
import '../../core/utils/currency_formatter.dart';
import 'ghst_button_icon.dart';

/// Mô phỏng Chính sách Giá & Dự báo Doanh thu What-If cho Quản trị viên CMS (#7).
class AdminPricingWhatIfCard extends StatefulWidget {
  const AdminPricingWhatIfCard({
    super.key,
    required this.orders,
    required this.currentBaseFeeVnd,
    required this.currentPerKmVnd,
  });

  final List<Map<String, dynamic>> orders;
  final int currentBaseFeeVnd;
  final int currentPerKmVnd;

  @override
  State<AdminPricingWhatIfCard> createState() => _AdminPricingWhatIfCardState();
}

class _AdminPricingWhatIfCardState extends State<AdminPricingWhatIfCard> {
  int _baseDeltaVnd = 0;
  int _perKmDeltaVnd = 0;
  int _driverSharePct = 80;
  int _geofenceAddonVnd = 0;

  @override
  Widget build(BuildContext context) {
    final t =
        Theme.of(context).extension<GhstThemeTokens>() ?? GhstThemeTokens.light;
    final candidateBase = (widget.currentBaseFeeVnd + _baseDeltaVnd).clamp(
      10000,
      200000,
    );
    final candidateKm = (widget.currentPerKmVnd + _perKmDeltaVnd).clamp(
      2000,
      50000,
    );
    final sim = PricingWhatIfSimulator.simulate(
      historicalOrders: widget.orders,
      currentBaseFeeVnd: widget.currentBaseFeeVnd,
      currentPerKmVnd: widget.currentPerKmVnd,
      candidateBaseFeeVnd: candidateBase,
      candidatePerKmVnd: candidateKm,
      candidateDriverSharePct: _driverSharePct,
      candidateGeofenceAddonVnd: _geofenceAddonVnd,
    );

    String signedPct(double v) =>
        '${v >= 0 ? '+' : ''}${v.toStringAsFixed(1)}%';

    return Container(
      key: const Key('admin-pricing-whatif-card'),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: t.cardSurface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: t.violet.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              GhstButtonIcon.glyph(
                GhstActionKind.tune,
                size: 18,
                color: t.violet.icon,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Mô phỏng Chính sách Giá (Pricing What-If • ${sim.sampleOrderCount} đơn mẫu)',
                  style: TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: 13.5,
                    color: t.ink,
                  ),
                ),
              ),
              if (_baseDeltaVnd != 0 ||
                  _perKmDeltaVnd != 0 ||
                  _driverSharePct != 80 ||
                  _geofenceAddonVnd != 0)
                TextButton(
                  onPressed: () => setState(() {
                    _baseDeltaVnd = 0;
                    _perKmDeltaVnd = 0;
                    _driverSharePct = 80;
                    _geofenceAddonVnd = 0;
                  }),
                  child: const Text('Đặt lại gốc'),
                ),
            ],
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final d in const [
                (-3000, 'Giá mở cửa -3k'),
                (0, 'Giá mở cửa giữ nguyên'),
                (3000, 'Giá mở cửa +3k'),
              ])
                ChoiceChip(
                  key: Key('whatif-base-${d.$1}'),
                  label: Text(d.$2, style: const TextStyle(fontSize: 11.5)),
                  selected: _baseDeltaVnd == d.$1,
                  onSelected: (_) => setState(() => _baseDeltaVnd = d.$1),
                ),
              for (final k in const [
                (0, 'Km chuẩn'),
                (1000, '+1.000đ/km'),
              ])
                ChoiceChip(
                  key: Key('whatif-km-${k.$1}'),
                  label: Text(k.$2, style: const TextStyle(fontSize: 11.5)),
                  selected: _perKmDeltaVnd == k.$1,
                  onSelected: (_) => setState(() => _perKmDeltaVnd = k.$1),
                ),
              for (final sh in const [75, 80, 85])
                ChoiceChip(
                  key: Key('whatif-share-$sh'),
                  label: Text(
                    'Chia TX $sh/${100 - sh}',
                    style: const TextStyle(fontSize: 11.5),
                  ),
                  selected: _driverSharePct == sh,
                  onSelected: (_) => setState(() => _driverSharePct = sh),
                ),
            ],
          ),
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: t.cardSubtle,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: t.border),
            ),
            child: Wrap(
              spacing: 16,
              runSpacing: 6,
              children: [
                Text(
                  'GMV dự báo: ${CurrencyFormatter.formatVnd(sim.simulatedGmvVnd)} (${signedPct(sim.gmvDeltaPct)})',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w800,
                    color: t.ink,
                  ),
                ),
                Text(
                  'Thu ròng nền tảng: ${CurrencyFormatter.formatVnd(sim.simulatedPlatformNetVnd)} (${signedPct(sim.platformNetDeltaPct)})',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w800,
                    color: sim.platformNetDeltaPct >= 0
                        ? t.emerald.foreground
                        : t.rose.foreground,
                  ),
                ),
                Text(
                  'TB thu nhập Tài xế/chuyến: ${CurrencyFormatter.formatVnd(sim.simulatedAvgDriverTripVnd)}',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: t.sapphire.foreground,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Bảng Chấm điểm Tín nhiệm Tài xế & Hạng Ưu tiên Nhận đơn (#8).
class AdminDriverReliabilityCard extends StatelessWidget {
  const AdminDriverReliabilityCard({
    super.key,
    required this.profiles,
  });

  final List<DriverReliabilityProfile> profiles;

  @override
  Widget build(BuildContext context) {
    final t =
        Theme.of(context).extension<GhstThemeTokens>() ?? GhstThemeTokens.light;
    return Container(
      key: const Key('admin-driver-reliability-card'),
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
                GhstActionKind.star,
                size: 18,
                color: t.amber.icon,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Chấm điểm Tín nhiệm Tài xế & Phân hạng Ưu tiên (${profiles.length} TX)',
                  style: TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: 13.5,
                    color: t.ink,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          if (profiles.isEmpty)
            Text(
              'Chưa có dữ liệu chuyến hoàn tất theo tài xế để chấm điểm tín nhiệm.',
              style: TextStyle(fontSize: 12, color: t.inkSecondary),
            )
          else
            for (final p in profiles.take(5))
              Container(
                margin: const EdgeInsets.only(bottom: 8),
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 8,
                ),
                decoration: BoxDecoration(
                  color: p.needsCoachingAlert ? t.rose.fill : t.cardSubtle,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                    color: p.needsCoachingAlert ? t.rose.border : t.border,
                  ),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '${p.driverName} • ${p.tierLabelVi}',
                            style: TextStyle(
                              fontWeight: FontWeight.w800,
                              fontSize: 12.5,
                              color: t.ink,
                            ),
                          ),
                          Text(
                            'Hoàn tất: ${p.completedCount} · Lỗi/Hủy: ${p.failedOrCancelledCount} · Trễ SLA: ${p.delayedCount}'
                            '${p.needsCoachingAlert ? ' · Cần nhắc nhở hiệu suất' : ''}',
                            style: TextStyle(
                              fontSize: 11.5,
                              color: p.needsCoachingAlert
                                  ? t.rose.foreground
                                  : t.inkSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: p.score >= 85
                            ? t.emerald.fill
                            : p.score >= 68
                            ? t.sapphire.fill
                            : t.rose.fill,
                        borderRadius: BorderRadius.circular(99),
                      ),
                      child: Text(
                        '${p.score}/100',
                        style: TextStyle(
                          fontWeight: FontWeight.w900,
                          fontSize: 12,
                          color: p.score >= 85
                              ? t.emerald.foreground
                              : p.score >= 68
                              ? t.sapphire.foreground
                              : t.rose.foreground,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
        ],
      ),
    );
  }
}

/// Trung tâm Đối soát Tài chính 3 Chiều & Xuất Báo cáo Kế toán CSV (#9).
class AdminThreeWayReconciliationCard extends StatefulWidget {
  const AdminThreeWayReconciliationCard({
    super.key,
    required this.report,
  });

  final ThreeWayReconciliationReport report;

  @override
  State<AdminThreeWayReconciliationCard> createState() =>
      _AdminThreeWayReconciliationCardState();
}

class _AdminThreeWayReconciliationCardState
    extends State<AdminThreeWayReconciliationCard> {
  String _filter = 'all';
  bool _copiedCsv = false;

  @override
  Widget build(BuildContext context) {
    final t =
        Theme.of(context).extension<GhstThemeTokens>() ?? GhstThemeTokens.light;
    final r = widget.report;
    final filtered = r.rows.where((row) {
      if (_filter == 'discrepancy') return row.auditState == 'discrepancy';
      if (_filter == 'pending') return row.auditState == 'pending_settlement';
      return true;
    }).toList();

    return Container(
      key: const Key('admin-three-way-recon-card'),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: t.cardSurface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: r.discrepancyCount > 0 ? t.rose.border : t.emerald.border,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 6,
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  GhstButtonIcon.glyph(
                    GhstActionKind.receipt,
                    size: 18,
                    color: t.primary,
                  ),
                  const SizedBox(width: 8),
                  Text(
                    'Đối soát Tài chính 3 Chiều (Cước · COD · Sổ cái 80/20)',
                    style: TextStyle(
                      fontWeight: FontWeight.w800,
                      fontSize: 13.5,
                      color: t.ink,
                    ),
                  ),
                ],
              ),
              OutlinedButton.icon(
                key: const Key('admin-recon-copy-csv-btn'),
                onPressed: () {
                  final csv = ThreeWayReconciliationEngine.buildAuditCsv(r);
                  Clipboard.setData(ClipboardData(text: csv));
                  setState(() => _copiedCsv = true);
                },
                icon: GhstButtonIcon.glyph(
                  GhstActionKind.download,
                  size: 14,
                  color: t.primary,
                ),
                label: Text(_copiedCsv ? 'Đã chép CSV Kiểm toán' : 'Xuất CSV Đối soát'),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 12,
            runSpacing: 4,
            children: [
              Text(
                'Cước đã thu/phải thu: ${CurrencyFormatter.formatVnd(r.totalCollectedFeeVnd)} / ${CurrencyFormatter.formatVnd(r.totalExpectedFeeVnd)}',
                style: TextStyle(fontSize: 11.5, color: t.ink),
              ),
              Text(
                'COD đã thu/phải thu: ${CurrencyFormatter.formatVnd(r.totalCollectedCodVnd)} / ${CurrencyFormatter.formatVnd(r.totalExpectedCodVnd)}',
                style: TextStyle(fontSize: 11.5, color: t.ink),
              ),
              Text(
                'Ví TX 80%: ${CurrencyFormatter.formatVnd(r.totalDriver80Vnd)} • Phí sàn 20%: ${CurrencyFormatter.formatVnd(r.totalPlatform20Vnd)}',
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w700,
                  color: t.sapphire.foreground,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            children: [
              ChoiceChip(
                label: Text('Tất cả (${r.rows.length})'),
                selected: _filter == 'all',
                onSelected: (_) => setState(() => _filter = 'all'),
              ),
              ChoiceChip(
                key: const Key('recon-filter-discrepancy'),
                label: Text('Lệch đối soát (${r.discrepancyCount})'),
                selected: _filter == 'discrepancy',
                onSelected: (_) => setState(() => _filter = 'discrepancy'),
              ),
              ChoiceChip(
                label: Text('Chờ tất toán (${r.pendingCount})'),
                selected: _filter == 'pending',
                onSelected: (_) => setState(() => _filter = 'pending'),
              ),
            ],
          ),
          if (filtered.isNotEmpty) ...[
            const SizedBox(height: 8),
            for (final item in filtered.take(4))
              Padding(
                padding: const EdgeInsets.only(bottom: 5),
                child: Row(
                  children: [
                    GhstButtonIcon.glyph(
                      item.auditState == 'discrepancy'
                          ? GhstActionKind.warning
                          : item.auditState == 'matched'
                          ? GhstActionKind.checkCircle
                          : GhstActionKind.clock,
                      size: 14,
                      color: item.auditState == 'discrepancy'
                          ? t.rose.icon
                          : item.auditState == 'matched'
                          ? t.emerald.icon
                          : t.amber.icon,
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        '${item.trackingCode}: ${item.auditNoteVi}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 11.5, color: t.ink),
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ],
      ),
    );
  }
}
