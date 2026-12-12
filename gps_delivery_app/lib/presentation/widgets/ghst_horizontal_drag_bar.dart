import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

import '../../core/theme/ghst_theme_tokens.dart';
import 'ghst_button_icon.dart';

/// Horizontal strip with a visible interactive drag scrollbar, left/right
/// nudge buttons, and mouse-wheel horizontal panning so chip/order strips
/// stay effortless to slide on desktop web and mobile touchscreens.
class GhstHorizontalDragBar extends StatefulWidget {
  const GhstHorizontalDragBar({
    super.key,
    required this.children,
    this.height = 46,
    this.padding = const EdgeInsets.symmetric(horizontal: 6),
    this.spacing = 6,
    this.listKey,
    this.leftButtonKey,
    this.rightButtonKey,
  });

  final List<Widget> children;
  final double height;
  final EdgeInsetsGeometry padding;
  final double spacing;
  final Key? listKey;
  final Key? leftButtonKey;
  final Key? rightButtonKey;

  @override
  State<GhstHorizontalDragBar> createState() => _GhstHorizontalDragBarState();
}

class _GhstHorizontalDragBarState extends State<GhstHorizontalDragBar> {
  final ScrollController _controller = ScrollController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _nudgeBy(double delta) {
    if (!_controller.hasClients) return;
    final position = _controller.position;
    final target = (position.pixels + delta).clamp(
      position.minScrollExtent,
      position.maxScrollExtent,
    );
    _controller.animateTo(
      target,
      duration: const Duration(milliseconds: 200),
      curve: Curves.easeOutCubic,
    );
  }

  void _handlePointerSignal(PointerSignalEvent event) {
    if (event is! PointerScrollEvent || !_controller.hasClients) return;
    final delta = event.scrollDelta.dx.abs() > event.scrollDelta.dy.abs()
        ? event.scrollDelta.dx
        : event.scrollDelta.dy;
    if (delta == 0) return;
    final position = _controller.position;
    final next = (position.pixels + delta).clamp(
      position.minScrollExtent,
      position.maxScrollExtent,
    );
    _controller.jumpTo(next);
  }

  @override
  Widget build(BuildContext context) {
    final tokens = GhstThemeTokens.of(context);
    return SizedBox(
      height: widget.height,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          _NudgeButton(
            key: widget.leftButtonKey,
            tooltip: 'Kéo sang trái',
            actionKind: GhstActionKind.back,
            tokens: tokens,
            onTap: () => _nudgeBy(-160),
          ),
          Expanded(
            child: Listener(
              onPointerSignal: _handlePointerSignal,
              child: Scrollbar(
                controller: _controller,
                thumbVisibility: true,
                trackVisibility: true,
                interactive: true,
                thickness: 5,
                radius: const Radius.circular(999),
                scrollbarOrientation: ScrollbarOrientation.bottom,
                child: Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: SingleChildScrollView(
                    key: widget.listKey,
                    controller: _controller,
                    scrollDirection: Axis.horizontal,
                    physics: const BouncingScrollPhysics(),
                    padding: widget.padding,
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        for (var i = 0; i < widget.children.length; i++) ...[
                          widget.children[i],
                          if (i != widget.children.length - 1)
                            SizedBox(width: widget.spacing),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
          _NudgeButton(
            key: widget.rightButtonKey,
            tooltip: 'Kéo sang phải',
            actionKind: GhstActionKind.forward,
            tokens: tokens,
            onTap: () => _nudgeBy(160),
          ),
        ],
      ),
    );
  }
}

class _NudgeButton extends StatelessWidget {
  const _NudgeButton({
    super.key,
    required this.tooltip,
    required this.actionKind,
    required this.tokens,
    required this.onTap,
  });

  final String tooltip;
  final GhstActionKind actionKind;
  final GhstThemeTokens tokens;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(8),
        child: Container(
          width: 24,
          height: 28,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: tokens.cardSubtle,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: tokens.border),
          ),
          child: GhstButtonIcon.glyph(
            actionKind,
            size: 13,
            color: tokens.inkSecondary,
          ),
        ),
      ),
    );
  }
}
