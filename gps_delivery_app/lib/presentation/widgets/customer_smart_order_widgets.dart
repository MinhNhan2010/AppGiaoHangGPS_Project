import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/gps/smart_operations_suite_engine.dart';
import '../../core/theme/ghst_theme_tokens.dart';
import '../../core/utils/currency_formatter.dart';
import 'ghst_button_icon.dart';

/// Thanh dán tin nhắn đặt đơn nhanh (Smart Paste / AI Parse) ở biểu mẫu Khách hàng.
class SmartPasteOrderBar extends StatefulWidget {
  const SmartPasteOrderBar({
    super.key,
    required this.onParsed,
  });

  final ValueChanged<SmartParsedOrder> onParsed;

  @override
  State<SmartPasteOrderBar> createState() => _SmartPasteOrderBarState();
}

class _SmartPasteOrderBarState extends State<SmartPasteOrderBar> {
  static const _sampleMessage =
      'Giao cho anh Minh 0909123456; 123 Lê Lợi Quận 1 TP.HCM; hàng áo khoác 1.5kg; thu hộ 250k';

  final _pasteCtrl = TextEditingController();
  bool _expanded = false;
  SmartParsedOrder? _lastParsed;

  @override
  void dispose() {
    _pasteCtrl.dispose();
    super.dispose();
  }

  void _runParse() {
    final res = SmartOrderPasteParser.parse(_pasteCtrl.text);
    setState(() => _lastParsed = res);
    if (res.hasAnyField) {
      widget.onParsed(res);
    }
  }

  Future<void> _pasteFromClipboard() async {
    try {
      final data = await Clipboard.getData(Clipboard.kTextPlain);
      final txt = data?.text?.trim() ?? '';
      if (txt.isNotEmpty && mounted) {
        _pasteCtrl.text = txt;
        _runParse();
        return;
      }
    } catch (_) {}
    if (!mounted) return;
    _pasteCtrl.text = _sampleMessage;
    _runParse();
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).extension<GhstThemeTokens>() ?? GhstThemeTokens.light;
    return Container(
      key: const Key('smart-paste-order-bar'),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: t.sapphire.fill,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: t.sapphire.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              GhstButtonIcon.glyph(
                GhstActionKind.sparkle,
                size: 18,
                color: t.sapphire.icon,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Tạo đơn nhanh từ tin nhắn (Smart Paste)',
                      style: TextStyle(
                        fontWeight: FontWeight.w800,
                        fontSize: 13.5,
                        color: t.ink,
                      ),
                    ),
                    Text(
                      'Dán tin nhắn có tên, SĐT, địa chỉ, COD để điền tự động',
                      style: TextStyle(fontSize: 11.5, color: t.inkSecondary),
                    ),
                  ],
                ),
              ),
              TextButton.icon(
                key: const Key('smart-paste-toggle-btn'),
                onPressed: () => setState(() => _expanded = !_expanded),
                icon: GhstButtonIcon.glyph(
                  _expanded ? GhstActionKind.up : GhstActionKind.down,
                  size: 16,
                  color: t.primary,
                ),
                label: Text(_expanded ? 'Thu gọn' : 'Mở ô dán'),
              ),
            ],
          ),
          if (_expanded) ...[
            const SizedBox(height: 10),
            TextField(
              key: const Key('smart-paste-textfield'),
              controller: _pasteCtrl,
              maxLines: 2,
              decoration: InputDecoration(
                hintText: _sampleMessage,
                filled: true,
                fillColor: t.cardSurface,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(10),
                  borderSide: BorderSide(color: t.border),
                ),
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 10,
                ),
              ),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                OutlinedButton.icon(
                  key: const Key('smart-paste-sample-btn'),
                  onPressed: () {
                    _pasteCtrl.text = _sampleMessage;
                    _runParse();
                  },
                  icon: GhstButtonIcon.glyph(
                    GhstActionKind.copy,
                    size: 15,
                    color: t.ink,
                  ),
                  label: const Text('Dán mẫu thử'),
                ),
                OutlinedButton.icon(
                  onPressed: _pasteFromClipboard,
                  icon: GhstButtonIcon.glyph(
                    GhstActionKind.reply,
                    size: 15,
                    color: t.ink,
                  ),
                  label: const Text('Dán Clipboard'),
                ),
                FilledButton.icon(
                  key: const Key('smart-paste-apply-btn'),
                  onPressed: _runParse,
                  icon: GhstButtonIcon.glyph(
                    GhstActionKind.bolt,
                    size: 15,
                    color: Colors.white,
                  ),
                  label: const Text('Phân tích & điền đơn'),
                ),
              ],
            ),
            if (_lastParsed != null) ...[
              const SizedBox(height: 8),
              if (_lastParsed!.detectedFields.isEmpty)
                Text(
                  'Chưa nhận diện được SĐT, địa chỉ hoặc số tiền. Hãy nhập rõ hơn.',
                  style: TextStyle(fontSize: 12, color: t.rose.foreground),
                )
              else
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final f in _lastParsed!.detectedFields)
                      Chip(
                        avatar: GhstButtonIcon.glyph(
                          GhstActionKind.checkCircle,
                          size: 14,
                          color: t.emerald.icon,
                        ),
                        label: Text(
                          'Đã điền: $f',
                          style: const TextStyle(fontSize: 11.5),
                        ),
                        backgroundColor: t.emerald.fill,
                        side: BorderSide(color: t.emerald.border),
                        visualDensity: VisualDensity.compact,
                      ),
                  ],
                ),
            ],
          ],
        ],
      ),
    );
  }
}

/// Bảng tóm tắt bóc tách cước & thứ tự TSP tối ưu cho đơn nhiều điểm dừng.
class MultiStopBreakdownCard extends StatelessWidget {
  const MultiStopBreakdownCard({
    super.key,
    required this.evaluation,
  });

  final MultiStopEvaluation evaluation;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).extension<GhstThemeTokens>() ?? GhstThemeTokens.light;
    if (evaluation.legs.isEmpty) return const SizedBox.shrink();
    return Container(
      key: const Key('multi-stop-breakdown-card'),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: t.cardSubtle,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: t.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              GhstButtonIcon.glyph(
                GhstActionKind.route,
                size: 17,
                color: t.sapphire.icon,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Lộ trình tối ưu TSP nhiều điểm dừng (${evaluation.legs.length} chặng)',
                  style: TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: 13,
                    color: t.ink,
                  ),
                ),
              ),
              if (evaluation.savedMeters > 0)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: t.emerald.fill,
                    borderRadius: BorderRadius.circular(99),
                    border: Border.all(color: t.emerald.border),
                  ),
                  child: Text(
                    'Tiết kiệm ${CurrencyFormatter.formatDistanceKm(evaluation.savedMeters)}',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: t.emerald.foreground,
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 8),
          for (final leg in evaluation.legs)
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Row(
                children: [
                  Text(
                    'Chặng ${leg.legIndex}:',
                    style: TextStyle(
                      fontWeight: FontWeight.w700,
                      fontSize: 12,
                      color: t.primary,
                    ),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      leg.address,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 12, color: t.inkSecondary),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    '${CurrencyFormatter.formatDistanceKm(leg.distanceMeters)} • ${CurrencyFormatter.formatVnd(leg.legFeeVnd)}',
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                      color: t.ink,
                    ),
                  ),
                ],
              ),
            ),
          if (evaluation.extraStopFeeTotalVnd > 0) ...[
            const SizedBox(height: 4),
            Text(
              'Phụ phí thêm điểm dừng: ${CurrencyFormatter.formatVnd(evaluation.extraStopFeeTotalVnd)} • Tổng tối ưu ${CurrencyFormatter.formatDistanceKm(evaluation.optimizedDistanceMeters)}',
              style: TextStyle(fontSize: 11.5, color: t.inkMuted),
            ),
          ],
        ],
      ),
    );
  }
}

/// Thẻ chọn lịch giao hẹn giờ (đẩy trước 15 phút) & Giao không tiếp xúc (Safe Drop).
class ScheduledAndSafeDropCard extends StatelessWidget {
  const ScheduledAndSafeDropCard({
    super.key,
    required this.scheduledController,
    required this.safeDrop,
    required this.safeDropInstruction,
    required this.onSafeDropChanged,
    required this.onSafeDropInstructionChanged,
    required this.onScheduleChanged,
  });

  final TextEditingController scheduledController;
  final bool safeDrop;
  final String safeDropInstruction;
  final ValueChanged<bool> onSafeDropChanged;
  final ValueChanged<String> onSafeDropInstructionChanged;
  final VoidCallback onScheduleChanged;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).extension<GhstThemeTokens>() ?? GhstThemeTokens.light;
    final slots = DeliverySchedulePlanner.quickSlots(DateTime.now());
    final currentSched = scheduledController.text.trim();

    return Container(
      key: const Key('scheduled-and-safedrop-card'),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: t.cardSubtle,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: t.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              GhstButtonIcon.glyph(
                GhstActionKind.calendar,
                size: 16,
                color: t.amber.icon,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Đặt lịch lấy hàng hẹn giờ (tự đẩy đơn trước 15 phút)',
                  style: TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: 13,
                    color: t.ink,
                  ),
                ),
              ),
              if (currentSched.isNotEmpty)
                TextButton(
                  onPressed: () {
                    scheduledController.clear();
                    onScheduleChanged();
                  },
                  child: const Text('Giao ngay'),
                ),
            ],
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final slot in slots)
                ChoiceChip(
                  key: Key('sched-slot-${slot.id}'),
                  label: Text(slot.label, style: const TextStyle(fontSize: 12)),
                  selected: currentSched == DeliverySchedulePlanner.buildScheduleValue(slot.scheduledAt),
                  onSelected: (_) {
                    scheduledController.text =
                        DeliverySchedulePlanner.buildScheduleValue(slot.scheduledAt);
                    onScheduleChanged();
                  },
                ),
            ],
          ),
          if (currentSched.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(
              'Hẹn lúc $currentSched • Hàng đợi điều phối kích hoạt tự động trước 15 phút.',
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w600,
                color: t.amber.foreground,
              ),
            ),
          ],
          const Divider(height: 18),
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              GhstButtonIcon.glyph(
                GhstActionKind.shield,
                size: 18,
                color: safeDrop ? t.emerald.icon : t.inkMuted,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Nhận hàng không tiếp xúc (Safe Drop)',
                      style: TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 13,
                        color: t.ink,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Chuyển sang chụp ảnh bàn giao POD tại cửa trong vùng 100m, bỏ bước OTP',
                      style: TextStyle(fontSize: 11.5, color: t.inkSecondary),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Switch.adaptive(
                key: const Key('safedrop-switch'),
                value: safeDrop,
                onChanged: onSafeDropChanged,
              ),
            ],
          ),
          if (safeDrop) ...[
            const SizedBox(height: 6),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final opt in SafeDropPresets.options)
                  ChoiceChip(
                    key: Key('safedrop-opt-${opt.hashCode}'),
                    label: Text(opt, style: const TextStyle(fontSize: 11.5)),
                    selected: safeDropInstruction == opt,
                    onSelected: (_) => onSafeDropInstructionChanged(opt),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}
