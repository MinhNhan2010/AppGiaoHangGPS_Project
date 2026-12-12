import 'dart:async';
import 'dart:convert';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/integrations/cloud_account_session.dart';
import '../../core/network/public_json_api.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/ghst_theme_tokens.dart';
import '../customer/ghst_user_shell.dart';
import 'cloud_order_labels.dart';
import 'ghst_button_icon.dart';
import 'ghst_horizontal_drag_bar.dart';
import 'ghst_voice_input_button.dart';

/// Draggable dual floating chat bubble offering:
/// - Tab 0 (`Tài xế ↔ Khách`): 1-on-1 order-scoped chat between driver & customer.
/// - Tab 1 (`Cộng đồng TX`): driver + admin community channel with topic filters.
///
/// Performs ZERO network calls while collapsed so mounting inside shells stays
/// zero-overhead until the user taps the bubble.
class GhstDualChatFloatingBubble extends StatefulWidget {
  const GhstDualChatFloatingBubble({
    super.key,
    required this.session,
    this.roleMode = GhstRoleMode.customer,
    this.isOperatorOverride = false,
    this.initialTabIndex = 0,
  });

  final CloudAccountSession session;
  final GhstRoleMode roleMode;
  final bool isOperatorOverride;
  final int initialTabIndex;

  @override
  State<GhstDualChatFloatingBubble> createState() =>
      _GhstDualChatFloatingBubbleState();
}

class _GhstDualChatFloatingBubbleState
    extends State<GhstDualChatFloatingBubble> {
  static const _fallbackStorageKey = 'ghst_community_chat_fallback_v1';
  static const _posPrefsKey = 'ghst_dual_chat_bubble_pos_v1';

  static const _topicLabels = <String, String>{
    'all': 'Tất cả',
    'general': 'Chung',
    'traffic': 'Giao thông',
    'support': 'Hỗ trợ đơn',
    'dispatch': 'Điều phối',
  };

  static const _orderPresets = <String>[
    'Tôi đang tới điểm lấy',
    'Vui lòng giữ máy nhận hàng',
    'Kiểm tra lộ trình giúp tôi',
  ];

  static const _communityPresets = <String>[
    'Kẹt xe — nên đổi hướng',
    'Mưa lớn khu vực này',
    'Cần hỗ trợ giao nhận',
  ];

  bool _open = false;
  bool _draggingBubble = false;
  bool _draggingPanel = false;
  Offset? _dragOffset;
  Offset? _panelOffset;
  (double, double)? _savedNormalizedBubble;
  late int _tabIndex = widget.initialTabIndex.clamp(0, 1);

  final TextEditingController _orderMsgCtrl = TextEditingController();
  final TextEditingController _communityMsgCtrl = TextEditingController();

  bool _loadingOrders = false;
  bool _loadingOrderChat = false;
  bool _sendingOrderChat = false;
  String? _orderChatError;
  String _orderVoiceStatus = '';
  List<Map<String, dynamic>> _orders = const [];
  String? _selectedOrderId;
  List<Map<String, dynamic>> _orderMessages = const [];

  bool _loadingCommunity = false;
  bool _sendingCommunity = false;
  bool _communityLocalFallback = false;
  String? _communityError;
  String _communityVoiceStatus = '';
  String _topicFilter = 'all';
  String _postTopic = 'general';
  bool _pinNext = false;
  List<Map<String, dynamic>> _communityMessages = const [];

  bool get _isOperator =>
      widget.isOperatorOverride || widget.session.isOperator;

  String get _currentIdentity => widget.session.service.identityScope;
  String? _loadedForIdentity;

  @override
  void initState() {
    super.initState();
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
  void didUpdateWidget(covariant GhstDualChatFloatingBubble oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_loadedForIdentity != null && _loadedForIdentity != _currentIdentity) {
      _orders = const [];
      _selectedOrderId = null;
      _orderMessages = const [];
      _communityMessages = const [];
      _loadedForIdentity = null;
      if (_open) unawaited(_loadActiveTab());
    }
  }

  @override
  void dispose() {
    _orderMsgCtrl.dispose();
    _communityMsgCtrl.dispose();
    super.dispose();
  }

  Future<void> _openAndLoad() async {
    setState(() => _open = true);
    await _loadActiveTab();
  }

  Future<void> _loadActiveTab() async {
    if (!_open || !widget.session.service.signedIn) return;
    _loadedForIdentity = _currentIdentity;
    if (_tabIndex == 0) {
      await _loadOrdersAndChat();
    } else {
      await _loadCommunityMessages();
    }
  }

  Future<void> _loadOrdersAndChat() async {
    if (_loadingOrders) return;
    final identity = _currentIdentity;
    setState(() {
      _loadingOrders = true;
      _orderChatError = null;
    });
    try {
      final res = await widget.session.service.request('orders');
      if (!mounted || identity != _currentIdentity) return;
      final raw = (res['orders'] as List? ?? const [])
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList();
      raw.sort((a, b) {
        const active = {
          'searching',
          'accepted',
          'arrivingPickup',
          'inTransit',
          'returning',
        };
        final aActive = active.contains(a['status']) ? 0 : 1;
        final bActive = active.contains(b['status']) ? 0 : 1;
        return aActive.compareTo(bActive);
      });
      final bounded = raw.take(10).toList();
      final nextSelected =
          (_selectedOrderId != null &&
              bounded.any((o) => '${o['id']}' == _selectedOrderId))
          ? _selectedOrderId
          : (bounded.isNotEmpty ? '${bounded.first['id']}' : null);
      setState(() {
        _orders = bounded;
        _selectedOrderId = nextSelected;
        _loadingOrders = false;
      });
      if (nextSelected != null) {
        await _loadOrderChatMessages(nextSelected);
      }
    } catch (e) {
      if (!mounted || identity != _currentIdentity) return;
      setState(() {
        _loadingOrders = false;
        _orderChatError = e is PublicApiException
            ? e.message
            : 'Chưa tải được danh sách đơn để nhắn tin.';
      });
    }
  }

  Future<void> _loadOrderChatMessages(String orderId) async {
    if (_loadingOrderChat) return;
    final identity = _currentIdentity;
    setState(() {
      _loadingOrderChat = true;
      _orderChatError = null;
    });
    try {
      final snap = await widget.session.service.orderLive('snapshot', {
        'order_id': orderId,
      });
      if (!mounted || identity != _currentIdentity) return;
      final raw = snap['messages'] ?? snap['chat_messages'];
      final parsed = (raw is List ? raw : const [])
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList();
      setState(() {
        _orderMessages = parsed;
        _loadingOrderChat = false;
      });
    } catch (e) {
      if (!mounted || identity != _currentIdentity) return;
      setState(() {
        _loadingOrderChat = false;
        _orderChatError = e is PublicApiException
            ? e.message
            : 'Chưa tải được hội thoại của đơn.';
      });
    }
  }

  Future<void> _sendOrderMessage([String? preset]) async {
    final text = (preset ?? _orderMsgCtrl.text).trim();
    final orderId = _selectedOrderId;
    if (text.isEmpty || orderId == null || _sendingOrderChat) return;
    final identity = _currentIdentity;
    setState(() {
      _sendingOrderChat = true;
      _orderChatError = null;
    });
    try {
      final res = await widget.session.service.orderLive('send_chat', {
        'order_id': orderId,
        'text': text,
      });
      if (!mounted || identity != _currentIdentity) return;
      if (preset == null) _orderMsgCtrl.clear();
      final msg = res['message'];
      setState(() {
        _sendingOrderChat = false;
        if (msg is Map) {
          _orderMessages = [..._orderMessages, Map<String, dynamic>.from(msg)];
        } else {
          _orderMessages = [
            ..._orderMessages,
            {
              'sender_name': '${widget.session.account?['full_name'] ?? 'Bạn'}',
              'sender_role': _isOperator
                  ? 'operator'
                  : widget.roleMode == GhstRoleMode.driver
                  ? 'driver'
                  : 'customer',
              'message': text,
              'created_at': DateTime.now().toIso8601String(),
            },
          ];
        }
      });
    } catch (e) {
      if (!mounted || identity != _currentIdentity) return;
      setState(() {
        _sendingOrderChat = false;
        _orderChatError = e is PublicApiException
            ? e.message
            : 'Không gửi được tin nhắn đơn hàng.';
      });
    }
  }

  Future<List<Map<String, dynamic>>> _readFallbackCommunity() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_fallbackStorageKey);
      if (raw == null || raw.isEmpty) return const [];
      final decoded = jsonDecode(raw);
      if (decoded is List) {
        return decoded
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList();
      }
    } catch (_) {}
    return const [];
  }

  Future<void> _writeFallbackCommunity(List<Map<String, dynamic>> list) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final bounded = list.length > 60 ? list.sublist(list.length - 60) : list;
      await prefs.setString(_fallbackStorageKey, jsonEncode(bounded));
    } catch (_) {}
  }

  Future<void> _loadCommunityMessages() async {
    if (_loadingCommunity) return;
    final identity = _currentIdentity;
    setState(() {
      _loadingCommunity = true;
      _communityError = null;
    });
    try {
      final res = await widget.session.service.communityChat('list', {
        if (_topicFilter != 'all') 'topic': _topicFilter,
      });
      if (!mounted || identity != _currentIdentity) return;
      final list = (res['messages'] as List? ?? const [])
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList();
      setState(() {
        _communityMessages = list;
        _communityLocalFallback = false;
        _loadingCommunity = false;
      });
    } catch (e) {
      if (!mounted || identity != _currentIdentity) return;
      if (e is PublicApiException &&
          (e.statusCode == 404 || e.statusCode == 503)) {
        final local = await _readFallbackCommunity();
        if (!mounted || identity != _currentIdentity) return;
        final filtered = _topicFilter == 'all'
            ? local
            : local.where((m) => m['topic'] == _topicFilter).toList();
        setState(() {
          _communityMessages = filtered;
          _communityLocalFallback = true;
          _loadingCommunity = false;
        });
        return;
      }
      setState(() {
        _loadingCommunity = false;
        _communityError = e is PublicApiException
            ? e.message
            : 'Chưa tải được kênh cộng đồng Tài xế & Admin.';
      });
    }
  }

  Future<void> _sendCommunityMessage([String? preset]) async {
    final text = (preset ?? _communityMsgCtrl.text).trim();
    if (text.isEmpty || _sendingCommunity) return;
    final identity = _currentIdentity;
    final topic = _postTopic == 'all' ? 'general' : _postTopic;
    setState(() {
      _sendingCommunity = true;
      _communityError = null;
    });
    try {
      final res = await widget.session.service.communityChat('send', {
        'topic': topic,
        'body': text,
        if (_isOperator && _pinNext) 'pinned': true,
      });
      if (!mounted || identity != _currentIdentity) return;
      if (preset == null) _communityMsgCtrl.clear();
      final msg = res['message'];
      setState(() {
        _sendingCommunity = false;
        _pinNext = false;
        _communityLocalFallback = false;
        if (msg is Map) {
          _communityMessages = [
            ..._communityMessages,
            Map<String, dynamic>.from(msg),
          ];
        }
      });
    } catch (e) {
      if (!mounted || identity != _currentIdentity) return;
      if (e is PublicApiException &&
          (e.statusCode == 404 || e.statusCode == 503)) {
        if (preset == null) _communityMsgCtrl.clear();
        final existing = await _readFallbackCommunity();
        final entry = <String, dynamic>{
          'id': 'local-${DateTime.now().millisecondsSinceEpoch}',
          'author_name':
              '${widget.session.account?['full_name'] ?? (_isOperator ? 'Quản trị viên' : 'Tài xế GHST')}',
          'author_role': _isOperator
              ? 'operator'
              : widget.roleMode == GhstRoleMode.driver
              ? 'driver'
              : 'customer',
          'topic': topic,
          'body': text,
          'pinned': _isOperator && _pinNext,
          'created_at': DateTime.now().toIso8601String(),
        };
        final next = [...existing, entry];
        await _writeFallbackCommunity(next);
        if (!mounted || identity != _currentIdentity) return;
        setState(() {
          _sendingCommunity = false;
          _pinNext = false;
          _communityLocalFallback = true;
          _communityMessages = _topicFilter == 'all' || _topicFilter == topic
              ? [..._communityMessages, entry]
              : _communityMessages;
        });
        return;
      }
      setState(() {
        _sendingCommunity = false;
        _communityError = e is PublicApiException
            ? e.message
            : 'Không gửi được tin nhắn cộng đồng.';
      });
    }
  }

  String _roleBadgeLabel(Object? rawRole) => switch ('$rawRole') {
    'operator' || 'admin' => 'Admin',
    'driver' => 'Tài xế',
    'merchant' => 'Cửa hàng',
    _ => 'Khách hàng',
  };

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final wide = constraints.maxWidth >= 860;
      final bottomInset = MediaQuery.viewInsetsOf(context).bottom;
      final baseBottom = (wide ? 20.0 : 76.0) + bottomInset;
      const bubbleSize = 52.0;

      final defaultLeft = (constraints.maxWidth - bubbleSize - 16).clamp(
        8.0,
        constraints.maxWidth,
      );
      final defaultTop =
          (constraints.maxHeight - bubbleSize - baseBottom - 68.0).clamp(
            8.0,
            constraints.maxHeight,
          );
      final maxLeft = (constraints.maxWidth - bubbleSize - 8).clamp(
        8.0,
        constraints.maxWidth,
      );
      final maxTop = (constraints.maxHeight - bubbleSize - (wide ? 12.0 : 70.0))
          .clamp(8.0, constraints.maxHeight);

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
                  key: const ValueKey('ghst-dual-chat-floating-bubble'),
                  behavior: HitTestBehavior.opaque,
                  dragStartBehavior: DragStartBehavior.down,
                  excludeFromSemantics: true,
                  onTap: () => unawaited(_openAndLoad()),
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
                    label:
                        'Mở Chat Khách & Cộng đồng Tài xế (Giữ và kéo để di chuyển)',
                    child: AnimatedScale(
                      scale: _draggingBubble ? 1.08 : 1.0,
                      duration: const Duration(milliseconds: 120),
                      child: Container(
                        width: bubbleSize,
                        height: bubbleSize,
                        decoration: BoxDecoration(
                          gradient: const LinearGradient(
                            colors: [Color(0xFF047857), Color(0xFF0284C7)],
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                          ),
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(
                            color: Colors.white.withValues(
                              alpha: _draggingBubble ? 0.78 : 0.30,
                            ),
                            width: _draggingBubble ? 1.8 : 1.0,
                          ),
                          boxShadow: tokens.elevatedShadow,
                        ),
                        child: const Center(
                          child: GhstButtonIcon(
                            Icons.forum_outlined,
                            color: Colors.white,
                            size: 24,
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
        250.0,
        560.0,
      );
      final panelWidth = (constraints.maxWidth - 24).clamp(260.0, 390.0);
      final panelHeight = (constraints.maxHeight * 0.62).clamp(
        250.0,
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
      final defaultPanelLeft = (pos.dx + bubbleSize - panelWidth).clamp(
        8.0,
        maxPanelLeft,
      );
      final defaultPanelTop = (pos.dy + bubbleSize - panelHeight).clamp(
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
            child: Material(
              color: Colors.transparent,
              child: Container(
                key: const ValueKey('ghst-dual-chat-panel'),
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
                        key: const ValueKey('ghst-dual-chat-panel-drag-handle'),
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
                            (nextPanel.dx + panelWidth - bubbleSize).clamp(
                              8.0,
                              maxLeft,
                            ),
                            (nextPanel.dy + panelHeight - bubbleSize).clamp(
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
                          decoration: const BoxDecoration(
                            gradient: LinearGradient(
                              colors: [Color(0xFF047857), Color(0xFF0284C7)],
                              begin: Alignment.topLeft,
                              end: Alignment.bottomRight,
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
                              const GhstButtonIcon(
                                Icons.forum_rounded,
                                color: Colors.white,
                                size: 20,
                              ),
                              const SizedBox(width: 8),
                              const Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      'CHAT KẾT NỐI GHST',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        color: Colors.white,
                                        fontSize: 12.5,
                                        fontWeight: FontWeight.w800,
                                      ),
                                    ),
                                    Text(
                                      'Nhắn Khách hàng & Cộng đồng Tài xế - Admin',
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
                          IconButton(
                            visualDensity: VisualDensity.compact,
                            tooltip: 'Tải lại tin nhắn',
                            onPressed: () => unawaited(_loadActiveTab()),
                            icon: const GhstButtonIcon(
                              Icons.refresh_rounded,
                              color: Colors.white,
                              size: 18,
                            ),
                          ),
                          IconButton(
                            key: const ValueKey('ghst-dual-chat-close'),
                            visualDensity: VisualDensity.compact,
                            tooltip: 'Thu gọn chat',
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
                    Padding(
                      padding: const EdgeInsets.fromLTRB(10, 8, 10, 6),
                      child: Row(
                        children: [
                          Expanded(
                            child: ChoiceChip(
                              key: const ValueKey('dual-chat-tab-order'),
                              showCheckmark: false,
                              label: const Text(
                                'Tài xế ↔ Khách',
                                overflow: TextOverflow.ellipsis,
                              ),
                              selected: _tabIndex == 0,
                              onSelected: (_) {
                                setState(() => _tabIndex = 0);
                                unawaited(_loadActiveTab());
                              },
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: ChoiceChip(
                              key: const ValueKey('dual-chat-tab-community'),
                              showCheckmark: false,
                              label: const Text(
                                'Cộng đồng TX',
                                overflow: TextOverflow.ellipsis,
                              ),
                              selected: _tabIndex == 1,
                              onSelected: (_) {
                                setState(() => _tabIndex = 1);
                                unawaited(_loadActiveTab());
                              },
                            ),
                          ),
                        ],
                      ),
                    ),
                    const Divider(height: 1),
                    Expanded(
                      child: _tabIndex == 0
                          ? _buildOrderChatBody(context, tokens)
                          : _buildCommunityBody(context, tokens),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      );
    },
  );

  Widget _buildOrderChatBody(BuildContext context, GhstThemeTokens tokens) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_orders.isNotEmpty)
          GhstHorizontalDragBar(
            listKey: const ValueKey('dual-chat-orders-bar'),
            height: 52,
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
            children: [
              for (final o in _orders)
                ChoiceChip(
                  key: ValueKey('dual-chat-order-${o['id']}'),
                  visualDensity: VisualDensity.compact,
                  showCheckmark: false,
                  label: Text(
                    '${o['tracking_code'] ?? o['id']}',
                    style: const TextStyle(fontSize: 11.5),
                  ),
                  selected: '${o['id']}' == _selectedOrderId,
                  onSelected: (_) {
                    final id = '${o['id']}';
                    setState(() {
                      _selectedOrderId = id;
                      _orderMessages = const [];
                    });
                    unawaited(_loadOrderChatMessages(id));
                  },
                ),
            ],
          ),
        if (_loadingOrders || _loadingOrderChat)
          const LinearProgressIndicator(minHeight: 2),
        if (_orderChatError != null)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            child: Text(
              _orderChatError!,
              style: TextStyle(
                fontSize: 12,
                color: Theme.of(context).colorScheme.error,
              ),
            ),
          ),
        Expanded(
          child: _selectedOrderId == null
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: Text(
                      'Chưa có đơn hàng nào để trò chuyện trực tiếp giữa Tài xế và Khách hàng.',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 12.5,
                        color: tokens.inkSecondary,
                      ),
                    ),
                  ),
                )
              : _orderMessages.isEmpty
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: Text(
                      'Chưa có tin nhắn trong đơn này. Hãy nhắn cho đối tác hoặc chọn câu nhanh bên dưới.',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 12,
                        color: tokens.inkSecondary,
                      ),
                    ),
                  ),
                )
              : ListView.builder(
                  padding: const EdgeInsets.all(10),
                  itemCount: _orderMessages.length,
                  itemBuilder: (_, i) {
                    final m = _orderMessages[i];
                    final text =
                        '${m['message'] ?? (m['payload'] is Map ? (m['payload'] as Map)['text'] : null) ?? m['body'] ?? ''}';
                    final sender =
                        '${m['sender_name'] ?? _roleBadgeLabel(m['sender_role'])}';
                    final time = cloudDate(m['created_at']);
                    return Container(
                      margin: const EdgeInsets.only(bottom: 8),
                      padding: const EdgeInsets.all(9),
                      decoration: BoxDecoration(
                        color: tokens.cardSubtle,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: tokens.border),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  sender,
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w800,
                                    color: tokens.sapphire.foreground,
                                  ),
                                ),
                              ),
                              if (time.isNotEmpty)
                                Text(
                                  time,
                                  style: TextStyle(
                                    fontSize: 10,
                                    color: tokens.inkSecondary,
                                  ),
                                ),
                            ],
                          ),
                          const SizedBox(height: 3),
                          Text(
                            text,
                            style: TextStyle(fontSize: 12.5, color: tokens.ink),
                          ),
                        ],
                      ),
                    );
                  },
                ),
        ),
        if (_selectedOrderId != null)
          GhstHorizontalDragBar(
            listKey: const ValueKey('dual-chat-order-presets-bar'),
            height: 44,
            padding: const EdgeInsets.symmetric(horizontal: 6),
            children: [
              for (final preset in _orderPresets)
                ActionChip(
                  visualDensity: VisualDensity.compact,
                  label: Text(preset, style: const TextStyle(fontSize: 11)),
                  onPressed: _sendingOrderChat
                      ? null
                      : () => unawaited(_sendOrderMessage(preset)),
                ),
            ],
          ),
        if (_orderVoiceStatus.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(10, 2, 10, 0),
            child: Text(
              _orderVoiceStatus,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 11, color: tokens.sapphire.foreground),
            ),
          ),
        Padding(
          padding: const EdgeInsets.all(8),
          child: Row(
            children: [
              Expanded(
                child: TextField(
                  key: const ValueKey('dual-chat-order-input'),
                  controller: _orderMsgCtrl,
                  enabled: _selectedOrderId != null && !_sendingOrderChat,
                  maxLength: 500,
                  decoration: const InputDecoration(
                    isDense: true,
                    counterText: '',
                    hintText: 'Nhắn hoặc nói với tài xế / khách...',
                    border: OutlineInputBorder(),
                  ),
                  onSubmitted: (_) => unawaited(_sendOrderMessage()),
                ),
              ),
              const SizedBox(width: 6),
              GhstVoiceInputButton(
                buttonKey: const ValueKey('dual-chat-order-voice'),
                controller: _orderMsgCtrl,
                enabled: _selectedOrderId != null && !_sendingOrderChat,
                onStatusMessage: (msg) {
                  if (mounted) setState(() => _orderVoiceStatus = msg);
                },
              ),
              const SizedBox(width: 6),
              IconButton.filled(
                key: const ValueKey('dual-chat-order-send'),
                tooltip: 'Gửi tin nhắn đơn',
                onPressed: _selectedOrderId == null || _sendingOrderChat
                    ? null
                    : () => unawaited(_sendOrderMessage()),
                icon: const GhstButtonIcon(Icons.send_rounded, size: 18),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildCommunityBody(BuildContext context, GhstThemeTokens tokens) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        GhstHorizontalDragBar(
          listKey: const ValueKey('dual-chat-topics-bar'),
          height: 52,
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
          children: [
            for (final entry in _topicLabels.entries)
              ChoiceChip(
                key: ValueKey('dual-chat-topic-${entry.key}'),
                visualDensity: VisualDensity.compact,
                showCheckmark: false,
                label: Text(
                  entry.value,
                  style: const TextStyle(fontSize: 11.5),
                ),
                selected: _topicFilter == entry.key,
                onSelected: (_) {
                  setState(() {
                    _topicFilter = entry.key;
                    if (entry.key != 'all') _postTopic = entry.key;
                  });
                  unawaited(_loadCommunityMessages());
                },
              ),
          ],
        ),
        if (_loadingCommunity) const LinearProgressIndicator(minHeight: 2),
        if (_communityLocalFallback)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            child: Text(
              'Đang lưu tạm trên thiết bị (máy chủ cộng đồng đang đồng bộ).',
              style: TextStyle(fontSize: 11, color: tokens.amber.foreground),
            ),
          ),
        if (_communityError != null)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            child: Text(
              _communityError!,
              style: TextStyle(
                fontSize: 12,
                color: Theme.of(context).colorScheme.error,
              ),
            ),
          ),
        Expanded(
          child: _communityMessages.isEmpty
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: Text(
                      'Kênh cộng đồng Tài xế ↔ Admin sẵn sàng. Chia sẻ tình hình kẹt xe, thời tiết hoặc cần hỗ trợ điều phối.',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 12,
                        color: tokens.inkSecondary,
                      ),
                    ),
                  ),
                )
              : ListView.builder(
                  padding: const EdgeInsets.all(10),
                  itemCount: _communityMessages.length,
                  itemBuilder: (_, i) {
                    final m = _communityMessages[i];
                    final role = '${m['author_role'] ?? 'driver'}';
                    final isOpMsg = role == 'operator' || role == 'admin';
                    final pinned = m['pinned'] == true;
                    final topicText = _topicLabels['${m['topic']}'] ?? 'Chung';
                    return Container(
                      margin: const EdgeInsets.only(bottom: 8),
                      padding: const EdgeInsets.all(9),
                      decoration: BoxDecoration(
                        color: pinned ? tokens.amber.fill : tokens.cardSubtle,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                          color: pinned
                              ? tokens.amber.border
                              : isOpMsg
                              ? tokens.emerald.border
                              : tokens.border,
                        ),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Wrap(
                            spacing: 6,
                            runSpacing: 4,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              Text(
                                '${m['author_name'] ?? 'Thành viên GHST'}',
                                style: TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w800,
                                  color: tokens.ink,
                                ),
                              ),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 6,
                                  vertical: 1.5,
                                ),
                                decoration: BoxDecoration(
                                  color: isOpMsg
                                      ? tokens.emerald.fill
                                      : tokens.sapphire.fill,
                                  borderRadius: BorderRadius.circular(999),
                                ),
                                child: Text(
                                  _roleBadgeLabel(role),
                                  style: TextStyle(
                                    fontSize: 10,
                                    fontWeight: FontWeight.w800,
                                    color: isOpMsg
                                        ? tokens.emerald.foreground
                                        : tokens.sapphire.foreground,
                                  ),
                                ),
                              ),
                              Text(
                                '· $topicText${pinned ? ' · Ghim' : ''}',
                                style: TextStyle(
                                  fontSize: 10.5,
                                  color: tokens.inkSecondary,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 4),
                          Text(
                            '${m['body'] ?? ''}',
                            style: TextStyle(fontSize: 12.5, color: tokens.ink),
                          ),
                        ],
                      ),
                    );
                  },
                ),
        ),
        GhstHorizontalDragBar(
          listKey: const ValueKey('dual-chat-community-presets-bar'),
          height: 44,
          padding: const EdgeInsets.symmetric(horizontal: 6),
          children: [
            for (final preset in _communityPresets)
              ActionChip(
                visualDensity: VisualDensity.compact,
                label: Text(preset, style: const TextStyle(fontSize: 11)),
                onPressed: _sendingCommunity
                    ? null
                    : () => unawaited(_sendCommunityMessage(preset)),
              ),
          ],
        ),
        if (_isOperator)
          Padding(
            padding: const EdgeInsets.fromLTRB(10, 4, 10, 0),
            child: InkWell(
              onTap: () => setState(() => _pinNext = !_pinNext),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Checkbox(
                    visualDensity: VisualDensity.compact,
                    value: _pinNext,
                    onChanged: (v) => setState(() => _pinNext = v == true),
                  ),
                  const Text(
                    'Ghim thông báo Admin',
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
          ),
        if (_communityVoiceStatus.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(10, 2, 10, 0),
            child: Text(
              _communityVoiceStatus,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 11, color: tokens.sapphire.foreground),
            ),
          ),
        Padding(
          padding: const EdgeInsets.all(8),
          child: Row(
            children: [
              Expanded(
                child: TextField(
                  key: const ValueKey('dual-chat-community-input'),
                  controller: _communityMsgCtrl,
                  enabled: !_sendingCommunity,
                  maxLength: 1000,
                  decoration: const InputDecoration(
                    isDense: true,
                    counterText: '',
                    hintText: 'Nhắn hoặc nói với cộng đồng Tài xế & Admin...',
                    border: OutlineInputBorder(),
                  ),
                  onSubmitted: (_) => unawaited(_sendCommunityMessage()),
                ),
              ),
              const SizedBox(width: 6),
              GhstVoiceInputButton(
                buttonKey: const ValueKey('dual-chat-community-voice'),
                controller: _communityMsgCtrl,
                enabled: !_sendingCommunity,
                onStatusMessage: (msg) {
                  if (mounted) setState(() => _communityVoiceStatus = msg);
                },
              ),
              const SizedBox(width: 6),
              IconButton.filled(
                key: const ValueKey('dual-chat-community-send'),
                tooltip: 'Gửi vào cộng đồng',
                onPressed: _sendingCommunity
                    ? null
                    : () => unawaited(_sendCommunityMessage()),
                icon: const GhstButtonIcon(Icons.send_rounded, size: 18),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
