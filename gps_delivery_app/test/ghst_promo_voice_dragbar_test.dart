import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gps_delivery_app/core/integrations/cloud_account_session.dart';
import 'package:gps_delivery_app/core/integrations/voice_input_bridge.dart';
import 'package:gps_delivery_app/core/theme/app_theme.dart';
import 'package:gps_delivery_app/presentation/screens/ghst_promo_landing_screen.dart';
import 'package:gps_delivery_app/presentation/widgets/ghst_community_and_order_chat_bubble.dart';
import 'package:gps_delivery_app/presentation/widgets/ghst_horizontal_drag_bar.dart';
import 'package:gps_delivery_app/presentation/widgets/ghst_voice_input_button.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'ghst_home_test.dart' show HomeFixture;

class _FakeVoiceHandle implements GhstVoiceInputHandle {
  bool _listening = false;
  void Function(String text, bool isFinal)? _onResult;
  void Function(bool listening)? _onListeningChanged;
  void Function(String error)? _onError;
  bool shouldFail = false;

  @override
  bool get isListening => _listening;

  @override
  bool get isSupported => true;

  @override
  Future<bool> start({
    String locale = 'vi-VN',
    required void Function(String text, bool isFinal) onResult,
    required void Function(bool listening) onListeningChanged,
    required void Function(String error) onError,
  }) async {
    if (shouldFail) {
      onListeningChanged(false);
      onError('Trình duyệt chưa cấp quyền Micro.');
      return false;
    }
    _onResult = onResult;
    _onListeningChanged = onListeningChanged;
    _onError = onError;
    _listening = true;
    onListeningChanged(true);
    return true;
  }

  void emitSpeech(String text, {bool isFinal = false}) {
    _onResult?.call(text, isFinal);
    if (isFinal) {
      _listening = false;
      _onListeningChanged?.call(false);
    }
  }

  void emitError(String err) {
    _listening = false;
    _onListeningChanged?.call(false);
    _onError?.call(err);
  }

  @override
  void stop() {
    _listening = false;
    _onListeningChanged?.call(false);
  }

  @override
  void dispose() {
    _listening = false;
  }
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    GhstVoiceInputHandle.debugFactoryOverride = null;
  });

  tearDown(() {
    GhstVoiceInputHandle.debugFactoryOverride = null;
  });

  testWidgets(
    'GhstHorizontalDragBar renders scrollbar and scrolls with nudge buttons',
    (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: Scaffold(
            body: Center(
              child: SizedBox(
                width: 240,
                child: GhstHorizontalDragBar(
                  listKey: const ValueKey('test-drag-list'),
                  leftButtonKey: const ValueKey('test-drag-left'),
                  rightButtonKey: const ValueKey('test-drag-right'),
                  children: [
                    for (var i = 0; i < 8; i++)
                      ActionChip(
                        label: Text('Kẹt xe tuyến đường dài số $i'),
                        onPressed: () {},
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(Scrollbar), findsOneWidget);
      final scrollView = tester.widget<SingleChildScrollView>(
        find.byKey(const ValueKey('test-drag-list')),
      );
      final ctrl = scrollView.controller!;
      expect(ctrl.offset, 0);

      await tester.tap(find.byKey(const ValueKey('test-drag-right')));
      await tester.pumpAndSettle();
      expect(ctrl.offset, greaterThan(0));

      await tester.tap(find.byKey(const ValueKey('test-drag-left')));
      await tester.pumpAndSettle();
      expect(ctrl.offset, 0);
    },
  );

  testWidgets(
    'GhstVoiceInputButton appends Vietnamese transcript and reports errors',
    (tester) async {
      final fake = _FakeVoiceHandle();
      GhstVoiceInputHandle.debugFactoryOverride = () => fake;
      final ctrl = TextEditingController(text: 'Chào bác tài');
      addTearDown(ctrl.dispose);
      String lastStatus = '';

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: Scaffold(
            body: Row(
              children: [
                Expanded(child: TextField(controller: ctrl)),
                GhstVoiceInputButton(
                  buttonKey: const ValueKey('test-voice-btn'),
                  controller: ctrl,
                  onStatusMessage: (s) => lastStatus = s,
                ),
              ],
            ),
          ),
        ),
      );

      await tester.tap(find.byKey(const ValueKey('test-voice-btn')));
      await tester.pumpAndSettle();
      expect(fake.isListening, isTrue);

      fake.emitSpeech('mưa lớn');
      await tester.pump();
      expect(ctrl.text, 'Chào bác tài mưa lớn');

      fake.emitSpeech('nên đi đường vòng', isFinal: true);
      await tester.pumpAndSettle();
      expect(ctrl.text, 'Chào bác tài nên đi đường vòng');
      expect(fake.isListening, isFalse);
      expect(lastStatus, contains('Đã chép'));

      fake.shouldFail = true;
      await tester.tap(find.byKey(const ValueKey('test-voice-btn')));
      await tester.pumpAndSettle();
      expect(lastStatus, contains('Micro'));
    },
  );

  testWidgets(
    'GhstDualChatFloatingBubble mounts drag bars and voice input buttons cleanly',
    (tester) async {
      tester.view.physicalSize = const Size(800, 700);
      tester.view.devicePixelRatio = 1;
      final api = HomeFixture();
      final session = CloudAccountSession(service: api);
      addTearDown(() async {
        session.dispose();
        await api.changes.close();
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: Scaffold(
            body: Stack(
              children: [GhstDualChatFloatingBubble(session: session)],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(
        find.byKey(const ValueKey('ghst-dual-chat-floating-bubble')),
      );
      await tester.pumpAndSettle();

      expect(
        find.byKey(const ValueKey('dual-chat-orders-bar')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('dual-chat-order-presets-bar')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('dual-chat-order-voice')),
        findsOneWidget,
      );

      await tester.tap(find.byKey(const ValueKey('dual-chat-tab-community')));
      await tester.pumpAndSettle();

      expect(
        find.byKey(const ValueKey('dual-chat-topics-bar')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('dual-chat-community-presets-bar')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('dual-chat-community-voice')),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'GhstHomePromoShowcase & GhstPromoLandingScreen work across mobile and desktop without overflow',
    (tester) async {
      final triggeredPresets = <Map<String, dynamic>>[];

      Future<void> pumpLandingAtWidth(double width) async {
        tester.view.physicalSize = Size(width, 900);
        tester.view.devicePixelRatio = 1;
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.lightTheme,
            home: GhstPromoLandingScreen(
              onStartOrder: () => triggeredPresets.add({'start': true}),
              onQuickOrder: triggeredPresets.add,
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      }

      await pumpLandingAtWidth(360);
      expect(find.byKey(const ValueKey('promo-landing-hero')), findsOneWidget);
      expect(
        find.byKey(const ValueKey('ghst-home-promo-showcase')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('promo-pillars-drag-bar')),
        findsOneWidget,
      );

      final ctaFinder = find.byKey(const ValueKey('promo-cta-express_15m'));
      await tester.ensureVisible(ctaFinder);
      await tester.pumpAndSettle();
      await tester.tap(ctaFinder);
      await tester.pumpAndSettle();
      expect(triggeredPresets.last['service_type'], 'express');

      final nextFinder = find.byKey(const ValueKey('promo-slide-next'));
      await tester.ensureVisible(nextFinder);
      await tester.pumpAndSettle();
      await tester.tap(nextFinder);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('promo-cta-green_ev')), findsOneWidget);

      await pumpLandingAtWidth(1440);
      expect(
        find.text('Đội xe 5 hạng — Từ tài liệu gọn nhẹ đến hàng tải 1,5 tấn'),
        findsOneWidget,
      );
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    },
  );
}
