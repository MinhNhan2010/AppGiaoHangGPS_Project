import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/integrations/voice_input_bridge.dart';
import '../../core/theme/ghst_theme_tokens.dart';

/// Compact microphone dictation button that captures spoken Vietnamese text
/// via the browser Web Speech API and streams it into [controller].
class GhstVoiceInputButton extends StatefulWidget {
  const GhstVoiceInputButton({
    super.key,
    required this.controller,
    this.buttonKey,
    this.enabled = true,
    this.locale = 'vi-VN',
    this.onStatusMessage,
    this.onFinalTranscript,
  });

  final TextEditingController controller;
  final Key? buttonKey;
  final bool enabled;
  final String locale;
  final ValueChanged<String>? onStatusMessage;
  final VoidCallback? onFinalTranscript;

  @override
  State<GhstVoiceInputButton> createState() => _GhstVoiceInputButtonState();
}

class _GhstVoiceInputButtonState extends State<GhstVoiceInputButton> {
  late final GhstVoiceInputHandle _handle = createGhstVoiceInputHandle();
  bool _listening = false;
  String _baseText = '';

  @override
  void dispose() {
    _handle.dispose();
    super.dispose();
  }

  void _emitStatus(String msg) {
    if (!mounted) return;
    if (widget.onStatusMessage != null) {
      widget.onStatusMessage!(msg);
      return;
    }
    if (msg.isNotEmpty) {
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        SnackBar(content: Text(msg), duration: const Duration(seconds: 3)),
      );
    }
  }

  Future<void> _toggle() async {
    if (!widget.enabled) return;
    if (_listening) {
      _handle.stop();
      if (mounted) {
        setState(() => _listening = false);
      }
      _emitStatus('');
      return;
    }

    _baseText = widget.controller.text.trimRight();
    final started = await _handle.start(
      locale: widget.locale,
      onResult: (spoken, isFinal) {
        if (!mounted) return;
        final combined = _baseText.isEmpty
            ? spoken
            : '$_baseText ${spoken.trim()}'.trim();
        widget.controller.value = TextEditingValue(
          text: combined,
          selection: TextSelection.collapsed(offset: combined.length),
        );
        if (isFinal) {
          widget.onFinalTranscript?.call();
          _emitStatus('Đã chép giọng nói vào ô nhập.');
        } else {
          _emitStatus('Đang nghe giọng nói...');
        }
      },
      onListeningChanged: (active) {
        if (!mounted) return;
        setState(() => _listening = active);
        if (active) {
          _emitStatus('Đang nghe (tiếng Việt)... Nhấn lại để dừng.');
        }
      },
      onError: (err) {
        if (!mounted) return;
        setState(() => _listening = false);
        _emitStatus(err);
      },
    );
    if (!started && mounted) {
      setState(() => _listening = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = GhstThemeTokens.of(context);
    final activeColor = tokens.rose.icon;
    final idleColor = widget.enabled ? tokens.sapphire.icon : tokens.inkMuted;
    return Tooltip(
      message: _listening
          ? 'Dừng nhập giọng nói'
          : 'Nhập văn bản bằng giọng nói (Micro)',
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        curve: Curves.easeOut,
        decoration: BoxDecoration(
          color: _listening ? tokens.rose.fill : tokens.cardSubtle,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: _listening ? tokens.rose.border : tokens.borderStrong,
          ),
        ),
        child: InkWell(
          key: widget.buttonKey,
          borderRadius: BorderRadius.circular(10),
          onTap: widget.enabled ? () => unawaited(_toggle()) : null,
          child: SizedBox(
            width: 38,
            height: 38,
            child: Center(
              child: CustomPaint(
                size: const Size(18, 18),
                painter: _MicOrStopPainter(
                  listening: _listening,
                  color: _listening ? activeColor : idleColor,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _MicOrStopPainter extends CustomPainter {
  const _MicOrStopPainter({required this.listening, required this.color});

  final bool listening;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.shortestSide;
    final stroke = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.9
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final fill = Paint()
      ..color = color
      ..style = PaintingStyle.fill;

    if (listening) {
      // Stop square inside ring
      canvas.drawCircle(Offset(s * 0.5, s * 0.5), s * 0.42, stroke);
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromCenter(
            center: Offset(s * 0.5, s * 0.5),
            width: s * 0.34,
            height: s * 0.34,
          ),
          Radius.circular(s * 0.07),
        ),
        fill,
      );
      return;
    }

    // Microphone capsule
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(s * 0.34, s * 0.11, s * 0.32, s * 0.48),
        Radius.circular(s * 0.16),
      ),
      fill,
    );
    // Cradle arc
    final cradle = Rect.fromLTWH(s * 0.21, s * 0.27, s * 0.58, s * 0.44);
    canvas.drawArc(cradle, 0.15, 2.84, false, stroke);
    // Stand stem & base
    canvas.drawLine(
      Offset(s * 0.5, s * 0.71),
      Offset(s * 0.5, s * 0.88),
      stroke,
    );
    canvas.drawLine(
      Offset(s * 0.31, s * 0.88),
      Offset(s * 0.69, s * 0.88),
      stroke,
    );
  }

  @override
  bool shouldRepaint(covariant _MicOrStopPainter oldDelegate) =>
      oldDelegate.listening != listening || oldDelegate.color != color;
}
