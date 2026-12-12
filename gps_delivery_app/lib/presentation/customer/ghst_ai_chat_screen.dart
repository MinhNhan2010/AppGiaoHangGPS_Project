import 'dart:async';
import 'dart:convert';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/integrations/cloud_account_session.dart';
import '../../core/integrations/cloud_session_lease.dart';
import '../../core/network/public_json_api.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/ghst_theme_tokens.dart';
import '../widgets/animated_3d_ui_icons.dart';
import '../widgets/motion_3d_effects.dart';
import '../widgets/ghst_button_icon.dart';
import '../widgets/ghst_voice_input_button.dart';

class GhstAiChatController extends ChangeNotifier {
  GhstAiChatController({required this.session})
    : _lease = CloudSessionLease(session: session) {
    _lease.addListener(_onLeaseChanged);
  }

  static const suggestions = [
    'Đơn hàng gần nhất của tôi đang ở trạng thái nào?',
    'So sánh 5 gói giao hàng của GHST',
    'Cách tính phí quy đổi và bảo hiểm hàng hóa?',
    'Theo dõi vị trí tài xế và mã OTP nhận hàng',
  ];

  static List<String> suggestionsForRole(CloudAccountSession session) {
    if (session.isOperator) {
      return const [
        'Hôm nay có bao nhiêu đơn trễ SLA, khu nào nhiều nhất?',
        'Đối soát cước và COD hiện có đơn nào chưa tất toán không?',
        'Tổng lượng CO2 tiết kiệm từ các chuyến giao xanh là bao nhiêu?',
        'Đơn hàng gần nhất đang ở trạng thái nào?',
      ];
    }
    if (session.hasRole('driver')) {
      return const [
        'Khu vực nào đang có nhiều đơn chờ giao gần đây nhất?',
        'Đơn hàng gần nhất của tôi đang ở trạng thái nào?',
        'Cách tính lãi ròng sau xăng/điện và đối soát ví 80/20',
        'Tổng lượng CO2 tiết kiệm được khi chạy xe điện EV?',
      ];
    }
    return suggestions;
  }

  final CloudAccountSession session;
  final CloudSessionLease _lease;
  final List<({String role, String content})> _messages = [];

  String? _error;
  String? _retryPrompt;
  bool _busy = false;
  bool _historyLoaded = false;
  bool _loadingHistory = false;
  bool _disposed = false;
  int _generation = 0;

  List<({String role, String content})> get messages =>
      List.unmodifiable(_messages);
  String? get error => _error;
  String? get retryPrompt => _retryPrompt;
  bool get busy => _busy;
  bool get valid => !_disposed && _lease.valid;

  void _onLeaseChanged() {
    if (_disposed || _lease.valid) return;
    _generation++;
    _messages.clear();
    _error = null;
    _retryPrompt = null;
    _busy = false;
    _historyLoaded = false;
    _loadingHistory = false;
    notifyListeners();
  }

  Future<void> ensureHistoryLoaded() async {
    if (!valid || _historyLoaded || _loadingHistory) return;
    _loadingHistory = true;
    final generation = _generation;
    try {
      final response = await session.service.aiHistory('list');
      if (!valid || generation != _generation) return;
      _historyLoaded = true;
      if (_messages.isEmpty) {
        final raw = response['messages'];
        if (raw is List) {
          final loaded = <({String role, String content})>[];
          for (final item in raw) {
            if (item is Map) {
              final role = '${item['role'] ?? ''}'.trim();
              final content = '${item['content'] ?? ''}'.trim();
              if ((role == 'user' || role == 'assistant') &&
                  content.isNotEmpty) {
                loaded.add((role: role, content: content));
              }
            }
          }
          if (loaded.isNotEmpty) {
            final bounded = loaded.length > 16
                ? loaded.sublist(loaded.length - 16)
                : loaded;
            _messages
              ..clear()
              ..addAll(bounded);
            notifyListeners();
          }
        }
      }
    } catch (_) {
      _historyLoaded = true;
    } finally {
      _loadingHistory = false;
    }
  }

  void reset() {
    if (_disposed || _busy) return;
    _generation++;
    _messages.clear();
    _error = null;
    _retryPrompt = null;
    notifyListeners();
    if (valid) {
      unawaited(
        session.service
            .aiHistory('clear')
            .catchError((Object _) => <String, dynamic>{}),
      );
    }
  }

  Future<void> send(String rawText) async {
    if (!valid || _busy) return;
    final text = rawText.trim();
    if (text.isEmpty) return;

    final generation = ++_generation;
    final nextHistory = <({String role, String content})>[
      ..._messages,
      (role: 'user', content: text),
    ];
    final bounded = nextHistory.length > 16
        ? nextHistory.sublist(nextHistory.length - 16)
        : nextHistory;

    _busy = true;
    _error = null;
    _retryPrompt = null;
    _messages
      ..clear()
      ..addAll(bounded);
    notifyListeners();

    try {
      final response = await session.service.aiChat([
        for (final turn in bounded)
          {'role': turn.role, 'content': turn.content},
      ]);
      if (!valid || generation != _generation) return;
      final reply = response['reply'];
      if (reply is! String || reply.trim().isEmpty) {
        throw const PublicApiException(
          'Trợ lý AI chưa trả về nội dung phản hồi.',
        );
      }
      _busy = false;
      final updated = <({String role, String content})>[
        ..._messages,
        (role: 'assistant', content: reply.trim()),
      ];
      if (updated.length > 16) {
        updated.removeRange(0, updated.length - 16);
      }
      _messages
        ..clear()
        ..addAll(updated);
      notifyListeners();
      unawaited(
        session.service
            .aiHistory('append_exchange', {
              'user_text': text,
              'assistant_text': reply.trim(),
            })
            .catchError((Object _) => <String, dynamic>{}),
      );
    } catch (err) {
      if (!valid ||
          generation != _generation ||
          _lease.handleAccessFailure(err)) {
        return;
      }
      _busy = false;
      if (_messages.isNotEmpty && _messages.last.role == 'user') {
        _messages.removeLast();
      }
      _error = err is PublicApiException
          ? err.message
          : 'Không thể kết nối Trợ lý AI trên máy chủ.';
      _retryPrompt = text;
      notifyListeners();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _generation++;
    _lease.removeListener(_onLeaseChanged);
    _lease.dispose();
    super.dispose();
  }
}

class GhstAiChatScreen extends StatefulWidget {
  const GhstAiChatScreen({super.key, required this.session, this.controller});

  final CloudAccountSession session;
  final GhstAiChatController? controller;

  @override
  State<GhstAiChatScreen> createState() => _GhstAiChatScreenState();
}

class _GhstAiChatScreenState extends State<GhstAiChatScreen> {
  GhstAiChatController? _ownedController;
  GhstAiChatController get _controller =>
      widget.controller ??
      (_ownedController ??= GhstAiChatController(session: widget.session));

  @override
  void dispose() {
    _ownedController?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tokens = GhstThemeTokens.of(context);
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, _) => Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 920),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _buildBanner(tokens),
                const SizedBox(height: 12),
                Expanded(
                  child: Container(
                    clipBehavior: Clip.antiAlias,
                    decoration: BoxDecoration(
                      color: tokens.cardSurface,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: tokens.border),
                      boxShadow: tokens.cardShadow,
                    ),
                    child: GhstAiChatBody(
                      controller: _controller,
                      inputKey: const ValueKey('ghst-ai-input'),
                      sendKey: const ValueKey('ghst-ai-send'),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildBanner(GhstThemeTokens tokens) => GhstAuroraBanner(
    gradient: tokens.aiGradient,
    accentOrbColor: const Color(0x5522D3EE),
    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
    borderRadius: 16,
    child: Row(
      children: [
        const Animated3dIconBadge(
          style: Icon3dStyle.aiAssistant,
          size: 44,
          showRadarPulse: false,
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'TRỢ LÝ AI GHST EXPRESS',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 13.5,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 0.1,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                'Đã kết nối dữ liệu đơn hàng, GPS & Ví Xu trực tiếp • Đồng bộ hội thoại',
                style: TextStyle(
                  color: Colors.white.withValues(alpha: 0.85),
                  fontSize: 12,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ],
          ),
        ),
        if (_controller.messages.isNotEmpty || _controller.error != null)
          IconButton(
            tooltip: 'Làm mới hội thoại',
            onPressed: _controller.busy ? null : _controller.reset,
            icon: const GhstButtonIcon(
              Icons.refresh_rounded,
              color: Colors.white,
              size: 20,
            ),
          ),
      ],
    ),
  );
}

class GhstAiFloatingBubble extends StatefulWidget {
  const GhstAiFloatingBubble({
    super.key,
    required this.controller,
    this.onExpandFullScreen,
  });

  final GhstAiChatController controller;
  final VoidCallback? onExpandFullScreen;

  @override
  State<GhstAiFloatingBubble> createState() => _GhstAiFloatingBubbleState();
}

class _GhstAiFloatingBubbleState extends State<GhstAiFloatingBubble> {
  static const _posPrefsKey = 'ghst_ai_bubble_pos_v1';

  bool _open = false;
  bool _draggingBubble = false;
  bool _draggingPanel = false;
  Offset? _dragOffset;
  Offset? _panelOffset;
  (double, double)? _savedNormalizedBubble;

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_onControllerChanged);
    unawaited(_restoreSavedPosition());
  }

  Future<void> _restoreSavedPosition() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_posPrefsKey);
      if (raw == null || raw.isEmpty) return;
      final map = jsonDecode(raw);
      if (map is! Map) return;
      final fx = (map['fx'] as num?)?.toDouble();
      final fy = (map['fy'] as num?)?.toDouble();
      if (fx != null && fy != null && fx.isFinite && fy.isFinite && mounted) {
        setState(() {
          _savedNormalizedBubble = (fx.clamp(0.0, 1.0), fy.clamp(0.0, 1.0));
        });
      }
    } catch (_) {}
  }

  Future<void> _persistPosition(
    Offset current,
    double maxLeft,
    double maxTop,
  ) async {
    try {
      final spanX = (maxLeft - 8.0) <= 0 ? 1.0 : (maxLeft - 8.0);
      final spanY = (maxTop - 8.0) <= 0 ? 1.0 : (maxTop - 8.0);
      final fx = ((current.dx - 8.0) / spanX).clamp(0.0, 1.0);
      final fy = ((current.dy - 8.0) / spanY).clamp(0.0, 1.0);
      _savedNormalizedBubble = (fx, fy);
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_posPrefsKey, jsonEncode({'fx': fx, 'fy': fy}));
    } catch (_) {}
  }

  @override
  void didUpdateWidget(covariant GhstAiFloatingBubble oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.removeListener(_onControllerChanged);
      widget.controller.addListener(_onControllerChanged);
    }
  }

  void _onControllerChanged() {
    if (!mounted) return;
    if (!widget.controller.valid && _open) {
      setState(() => _open = false);
      return;
    }
    setState(() {});
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onControllerChanged);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final wide = constraints.maxWidth >= 860;
      final bottomInset = MediaQuery.viewInsetsOf(context).bottom;
      final baseBottom = (wide ? 20.0 : 76.0) + bottomInset;
      const bubbleWidth = 52.0;
      const bubbleHeight = 52.0;

      final defaultLeft = (constraints.maxWidth - bubbleWidth - 16).clamp(
        8.0,
        constraints.maxWidth,
      );
      final defaultTop = (constraints.maxHeight - bubbleHeight - baseBottom)
          .clamp(8.0, constraints.maxHeight);
      final maxLeft = (constraints.maxWidth - bubbleWidth - 8).clamp(
        8.0,
        constraints.maxWidth,
      );
      final maxTop =
          (constraints.maxHeight - bubbleHeight - (wide ? 12.0 : 70.0)).clamp(
            8.0,
            constraints.maxHeight,
          );

      final pos = _dragOffset != null
          ? Offset(
              _dragOffset!.dx.clamp(8.0, maxLeft),
              _dragOffset!.dy.clamp(8.0, maxTop),
            )
          : _savedNormalizedBubble != null
          ? Offset(
              (8.0 + _savedNormalizedBubble!.$1 * (maxLeft - 8.0)).clamp(
                8.0,
                maxLeft,
              ),
              (8.0 + _savedNormalizedBubble!.$2 * (maxTop - 8.0)).clamp(
                8.0,
                maxTop,
              ),
            )
          : Offset(defaultLeft, defaultTop);

      final tokens = GhstThemeTokens.of(context);
      if (!_open) {
        final hasMessages = widget.controller.messages.isNotEmpty;
        return Stack(
          fit: StackFit.expand,
          children: [
            Positioned(
              left: pos.dx,
              top: pos.dy,
              child: MouseRegion(
                cursor: _draggingBubble
                    ? SystemMouseCursors.grabbing
                    : SystemMouseCursors.grab,
                child: GestureDetector(
                  key: const ValueKey('ghst-ai-floating-bubble'),
                  behavior: HitTestBehavior.opaque,
                  dragStartBehavior: DragStartBehavior.down,
                  excludeFromSemantics: true,
                  onTap: () => setState(() => _open = true),
                  onPanStart: (_) => setState(() => _draggingBubble = true),
                  onPanUpdate: (details) => setState(() {
                    final base = _dragOffset ?? pos;
                    _dragOffset = Offset(
                      (base.dx + details.delta.dx).clamp(8.0, maxLeft),
                      (base.dy + details.delta.dy).clamp(8.0, maxTop),
                    );
                  }),
                  onPanEnd: (_) {
                    setState(() => _draggingBubble = false);
                    if (_dragOffset != null) {
                      unawaited(_persistPosition(_dragOffset!, maxLeft, maxTop));
                    }
                  },
                  onPanCancel: () => setState(() => _draggingBubble = false),
                  child: Semantics(
                    button: true,
                    label: 'Mở bong bóng Trợ lý AI (Giữ và kéo để di chuyển)',
                    child: AnimatedScale(
                      scale: _draggingBubble ? 1.08 : 1.0,
                      duration: const Duration(milliseconds: 120),
                      child: Motion3dFloatingLayer(
                        floatAmplitude: _draggingBubble ? 0.0 : 2.2,
                        tiltAmplitude: _draggingBubble ? 0.0 : 0.020,
                        child: Container(
                          width: bubbleWidth,
                          height: bubbleHeight,
                          decoration: BoxDecoration(
                            gradient: tokens.aiGradient,
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(
                              color: Colors.white.withValues(
                                alpha: _draggingBubble ? 0.75 : 0.28,
                              ),
                              width: _draggingBubble ? 1.8 : 1.0,
                            ),
                            boxShadow: tokens.elevatedShadow,
                          ),
                          child: Stack(
                            alignment: Alignment.center,
                            children: [
                              const GhstAiIcon(
                                style: Icon3dStyle.aiAssistant,
                                size: 40,
                                borderRadius: 12,
                                selected: true,
                              ),
                              if (hasMessages)
                                Positioned(
                                  top: 8,
                                  right: 8,
                                  child: Container(
                                    width: 9,
                                    height: 9,
                                    decoration: BoxDecoration(
                                      color: AppColors.acid,
                                      shape: BoxShape.circle,
                                      border: Border.all(
                                        color: tokens.shellBg,
                                        width: 1.5,
                                      ),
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
            ),
          ],
        );
      }

      final availableHeight = (constraints.maxHeight - baseBottom - 16).clamp(
        220.0,
        520.0,
      );
      final panelWidth = (constraints.maxWidth - 24).clamp(260.0, 380.0);
      final panelHeight = (constraints.maxHeight * 0.58).clamp(
        220.0,
        availableHeight,
      );
      final maxPanelLeft = (constraints.maxWidth - panelWidth - 8).clamp(
        8.0,
        constraints.maxWidth,
      );
      final maxPanelTop =
          (constraints.maxHeight - panelHeight - (wide ? 12.0 : 70.0)).clamp(
            8.0,
            constraints.maxHeight,
          );
      final defaultPanelLeft = (pos.dx + bubbleWidth - panelWidth).clamp(
        8.0,
        maxPanelLeft,
      );
      final defaultPanelTop = (pos.dy + bubbleHeight - panelHeight).clamp(
        8.0,
        maxPanelTop,
      );
      final panelPos = _panelOffset == null
          ? Offset(defaultPanelLeft, defaultPanelTop)
          : Offset(
              _panelOffset!.dx.clamp(8.0, maxPanelLeft),
              _panelOffset!.dy.clamp(8.0, maxPanelTop),
            );

      return Stack(
        fit: StackFit.expand,
        children: [
          Positioned(
            left: panelPos.dx,
            top: panelPos.dy,
            width: panelWidth,
            height: panelHeight,
            child: Motion3dSectionTransition(
              transitionKey: _open,
              originAlignment: Alignment.bottomRight,
              child: Material(
                color: Colors.transparent,
                child: Container(
                  key: const ValueKey('ghst-ai-floating-panel'),
                  clipBehavior: Clip.antiAlias,
                  decoration: BoxDecoration(
                    color: tokens.cardSurface,
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(color: tokens.borderStrong),
                    boxShadow: tokens.elevatedShadow,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      MouseRegion(
                        cursor: _draggingPanel
                            ? SystemMouseCursors.grabbing
                            : SystemMouseCursors.grab,
                        child: GestureDetector(
                          key: const ValueKey('ghst-ai-panel-drag-handle'),
                          behavior: HitTestBehavior.opaque,
                          dragStartBehavior: DragStartBehavior.down,
                          onPanStart: (_) =>
                              setState(() => _draggingPanel = true),
                          onPanUpdate: (details) => setState(() {
                            final base = _panelOffset ?? panelPos;
                            final nextPanel = Offset(
                              (base.dx + details.delta.dx).clamp(
                                8.0,
                                maxPanelLeft,
                              ),
                              (base.dy + details.delta.dy).clamp(
                                8.0,
                                maxPanelTop,
                              ),
                            );
                            _panelOffset = nextPanel;
                            _dragOffset = Offset(
                              (nextPanel.dx + panelWidth - bubbleWidth).clamp(
                                8.0,
                                maxLeft,
                              ),
                              (nextPanel.dy + panelHeight - bubbleHeight).clamp(
                                8.0,
                                maxTop,
                              ),
                            );
                          }),
                          onPanEnd: (_) {
                            setState(() => _draggingPanel = false);
                            if (_dragOffset != null) {
                              unawaited(
                                _persistPosition(_dragOffset!, maxLeft, maxTop),
                              );
                            }
                          },
                          onPanCancel: () =>
                              setState(() => _draggingPanel = false),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 9,
                            ),
                            decoration: BoxDecoration(
                              gradient: tokens.aiGradient,
                              border: Border(
                                bottom: BorderSide(color: tokens.shellBorder),
                              ),
                            ),
                            child: Row(
                              children: [
                                const Tooltip(
                                  message: 'Kéo để di chuyển khung chat',
                                  child: GhstButtonIcon.glyph(
                                    GhstActionKind.grid,
                                    size: 14,
                                    color: Colors.white70,
                                  ),
                                ),
                                const SizedBox(width: 6),
                                const GhstAiIcon(
                                  style: Icon3dStyle.aiAssistant,
                                  size: 30,
                                  borderRadius: 9,
                                  selected: true,
                                ),
                                const SizedBox(width: 9),
                                const Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        'CHAT AI GHST',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          color: Colors.white,
                                          fontSize: 12.5,
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                      Text(
                                        'Trợ lý trực tuyến',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          color: AppColors.techMuted,
                                          fontSize: 10.5,
                                          fontWeight: FontWeight.w500,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                            if (widget.controller.messages.isNotEmpty ||
                                widget.controller.error != null)
                              IconButton(
                                visualDensity: VisualDensity.compact,
                                tooltip: 'Làm mới hội thoại',
                                onPressed: widget.controller.busy
                                    ? null
                                    : widget.controller.reset,
                                icon: const GhstButtonIcon(
                                  Icons.refresh_rounded,
                                  color: Colors.white,
                                  size: 18,
                                ),
                              ),
                            if (widget.onExpandFullScreen != null)
                              IconButton(
                                key: const ValueKey('ghst-ai-bubble-expand'),
                                visualDensity: VisualDensity.compact,
                                tooltip: 'Mở toàn màn hình',
                                onPressed: () {
                                  setState(() => _open = false);
                                  widget.onExpandFullScreen!();
                                },
                                icon: const GhstButtonIcon(
                                  Icons.open_in_full_rounded,
                                  color: Colors.white,
                                  size: 17,
                                ),
                              ),
                            IconButton(
                              key: const ValueKey('ghst-ai-bubble-close'),
                              visualDensity: VisualDensity.compact,
                              tooltip: 'Thu gọn bong bóng chat',
                              onPressed: () => setState(() => _open = false),
                              icon: const GhstButtonIcon(
                                Icons.keyboard_arrow_down_rounded,
                                color: Colors.white,
                                size: 22,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                      Expanded(
                        child: GhstAiChatBody(
                          controller: widget.controller,
                          compact: true,
                          inputKey: const ValueKey('ghst-ai-bubble-input'),
                          sendKey: const ValueKey('ghst-ai-bubble-send'),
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
  );
}

class GhstAiChatBody extends StatefulWidget {
  const GhstAiChatBody({
    super.key,
    required this.controller,
    required this.inputKey,
    required this.sendKey,
    this.compact = false,
  });

  final GhstAiChatController controller;
  final Key inputKey;
  final Key sendKey;
  final bool compact;

  @override
  State<GhstAiChatBody> createState() => _GhstAiChatBodyState();
}

class _GhstAiChatBodyState extends State<GhstAiChatBody> {
  final _input = TextEditingController();
  final _scroll = ScrollController();
  int _lastCount = 0;
  String _voiceStatus = '';

  @override
  void initState() {
    super.initState();
    _lastCount = widget.controller.messages.length;
    widget.controller.addListener(_onChanged);
    unawaited(widget.controller.ensureHistoryLoaded());
  }

  @override
  void didUpdateWidget(covariant GhstAiChatBody oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.removeListener(_onChanged);
      _lastCount = widget.controller.messages.length;
      widget.controller.addListener(_onChanged);
      unawaited(widget.controller.ensureHistoryLoaded());
    }
  }

  void _onChanged() {
    if (!mounted) return;
    if (!widget.controller.valid) _input.clear();
    final count = widget.controller.messages.length;
    if (count != _lastCount) {
      _lastCount = count;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || !_scroll.hasClients) return;
        _scroll.animateTo(
          _scroll.position.maxScrollExtent,
          duration: const Duration(milliseconds: 200),
          curve: Curves.easeOut,
        );
      });
    }
    setState(() {});
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onChanged);
    _input.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _submit() {
    if (widget.controller.busy) return;
    final text = _input.text.trim();
    if (text.isEmpty) return;
    _input.clear();
    unawaited(widget.controller.send(text));
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    final tokens = GhstThemeTokens.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (c.error != null) _buildErrorStrip(c, tokens),
        Expanded(
          child: c.messages.isEmpty && !c.busy
              ? _buildEmptyState(c, tokens)
              : _buildMessageList(c, tokens),
        ),
        Divider(color: tokens.border, height: 1),
        _buildComposer(c),
      ],
    );
  }

  Widget _buildErrorStrip(GhstAiChatController c, GhstThemeTokens tokens) =>
      Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        decoration: BoxDecoration(
          color: tokens.rose.fill,
          border: Border(bottom: BorderSide(color: tokens.rose.border)),
        ),
        child: Row(
          children: [
            GhstButtonIcon(
              Icons.error_outline_rounded,
              color: tokens.rose.icon,
              size: 17,
            ),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                c.error!,
                style: TextStyle(
                  color: tokens.rose.foreground,
                  fontSize: 11.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            if (c.retryPrompt != null && !c.busy)
              TextButton.icon(
                onPressed: () => unawaited(c.send(c.retryPrompt!)),
                icon: const GhstButtonIcon.glyph(
                  GhstActionKind.refresh,
                  size: 16,
                ),

                label: const Text('Gửi lại'),
              ),
          ],
        ),
      );

  Widget _buildEmptyState(GhstAiChatController c, GhstThemeTokens tokens) =>
      SingleChildScrollView(
        padding: EdgeInsets.all(widget.compact ? 12 : 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Animated3dIconBadge(
                  style: Icon3dStyle.aiAssistant,
                  size: widget.compact ? 42 : 52,
                  showRadarPulse: false,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    'Xin chào! Tôi có thể hỗ trợ bạn kiểm tra trạng thái đơn hàng, tính cước vận chuyển 5 chế độ, chính sách bảo hiểm, Voucher & Xu hoặc hậu mãi.',
                    style: TextStyle(
                      color: tokens.ink,
                      fontSize: widget.compact ? 12.5 : 13.5,
                      fontWeight: FontWeight.w500,
                      height: 1.45,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            Text(
              'Gợi ý câu hỏi nhanh',
              style: TextStyle(
                color: tokens.inkSecondary,
                fontSize: 11.5,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final suggestion
                    in GhstAiChatController.suggestionsForRole(c.session))
                  OutlinedButton.icon(
                    onPressed: c.busy
                        ? null
                        : () => unawaited(c.send(suggestion)),
                    style: OutlinedButton.styleFrom(
                      backgroundColor: tokens.cardSubtle,
                      foregroundColor: tokens.ink,
                      side: BorderSide(color: tokens.border),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                      padding: EdgeInsets.symmetric(
                        horizontal: widget.compact ? 10 : 12,
                        vertical: widget.compact ? 7 : 9,
                      ),
                    ),
                    icon: GhstButtonIcon.forLabel(suggestion, size: 16),

                    label: Text(
                      suggestion,
                      style: TextStyle(
                        color: tokens.ink,
                        fontSize: widget.compact ? 11.5 : 12.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
              ],
            ),
          ],
        ),
      );

  Widget _buildMessageList(
    GhstAiChatController c,
    GhstThemeTokens tokens,
  ) => SelectionArea(
    child: ListView.separated(
      controller: _scroll,
      padding: EdgeInsets.all(widget.compact ? 10 : 14),
      itemCount: c.messages.length + (c.busy ? 1 : 0),
      separatorBuilder: (_, _) => const SizedBox(height: 10),
      itemBuilder: (context, index) {
        if (index == c.messages.length) {
          return Align(
            alignment: Alignment.centerLeft,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(
                color: tokens.cardSubtle,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: tokens.border),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const SizedBox(
                    width: 14,
                    height: 14,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    'Trợ lý AI đang phản hồi...',
                    style: TextStyle(
                      color: tokens.ink,
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
          );
        }
        final turn = c.messages[index];
        final isUser = turn.role == 'user';
        return Align(
          alignment: isUser ? Alignment.centerRight : Alignment.centerLeft,
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: widget.compact ? 290 : 680),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 10),
              decoration: BoxDecoration(
                color: isUser ? null : tokens.cardSubtle,
                gradient: isUser ? tokens.aiGradient : null,
                borderRadius: BorderRadius.circular(14),
                border: isUser ? null : Border.all(color: tokens.border),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    isUser ? 'BẠN' : 'TRỢ LÝ AI',
                    style: TextStyle(
                      color: isUser
                          ? Colors.white.withValues(alpha: 0.85)
                          : tokens.sapphire.foreground,
                      fontSize: 10.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    turn.content,
                    style: TextStyle(
                      color: isUser ? Colors.white : tokens.ink,
                      fontSize: widget.compact ? 12.5 : 13.5,
                      fontWeight: FontWeight.w500,
                      height: 1.45,
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    ),
  );

  Widget _buildComposer(GhstAiChatController c) => Padding(
    padding: EdgeInsets.all(widget.compact ? 8 : 10),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (_voiceStatus.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Text(
              _voiceStatus,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 11,
                color: GhstThemeTokens.of(context).sapphire.foreground,
              ),
            ),
          ),
        Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Expanded(
              child: TextField(
                key: widget.inputKey,
                controller: _input,
                enabled: !c.busy,
                minLines: 1,
                maxLines: widget.compact ? 3 : 4,
                maxLength: 2000,
                textInputAction: TextInputAction.send,
                onSubmitted: (_) => _submit(),
                decoration: InputDecoration(
                  labelText: 'Nhập hoặc nói câu hỏi cho Trợ lý AI',
                  counterText: '',
                  isDense: true,
                  contentPadding: EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: widget.compact ? 9 : 11,
                  ),
                  border: const OutlineInputBorder(),
                ),
              ),
            ),
            const SizedBox(width: 6),
            GhstVoiceInputButton(
              buttonKey: const ValueKey('ghst-ai-voice-input'),
              controller: _input,
              enabled: !c.busy,
              onStatusMessage: (msg) {
                if (mounted) setState(() => _voiceStatus = msg);
              },
            ),
            const SizedBox(width: 6),
            FilledButton.icon(
              key: widget.sendKey,
              onPressed: c.busy ? null : _submit,
              icon: const GhstButtonIcon(Icons.send_rounded, size: 16),
              label: const Text('Gửi'),
            ),
          ],
        ),
      ],
    ),
  );
}
