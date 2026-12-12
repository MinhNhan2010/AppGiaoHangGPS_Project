import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gps_delivery_app/core/integrations/cloud_account_session.dart';
import 'package:gps_delivery_app/core/theme/app_theme.dart';
import 'package:gps_delivery_app/presentation/customer/ghst_ai_chat_screen.dart';
import 'package:gps_delivery_app/presentation/widgets/ghst_community_and_order_chat_bubble.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'unified_user_interface_test.dart' show UnifiedUserFixture;

class _ChatBubbleTestService extends UnifiedUserFixture {}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  testWidgets(
    'AI chat bubble and Dual chat bubble both drag freely when collapsed and when expanded',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 820);
      tester.view.devicePixelRatio = 1;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final session = CloudAccountSession(service: _ChatBubbleTestService());
      addTearDown(session.dispose);
      await session.refresh();
      final aiCtrl = GhstAiChatController(session: session);
      addTearDown(aiCtrl.dispose);

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: Scaffold(
            body: Stack(
              fit: StackFit.expand,
              children: [
                GhstDualChatFloatingBubble(session: session),
                GhstAiFloatingBubble(controller: aiCtrl),
              ],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // 1. Drag collapsed Dual Chat bubble
      final dualBubble = find.byKey(
        const ValueKey('ghst-dual-chat-floating-bubble'),
      );
      final dualStart = tester.getTopLeft(dualBubble);
      await tester.drag(dualBubble, const Offset(-220, -140));
      await tester.pumpAndSettle();
      final dualMoved = tester.getTopLeft(dualBubble);
      expect(dualMoved.dx, closeTo(dualStart.dx - 220, 2.0));
      expect(dualMoved.dy, closeTo(dualStart.dy - 140, 2.0));

      // Open Dual Chat panel and drag the open panel by its header bar
      await tester.tap(dualBubble);
      await tester.pumpAndSettle();
      final dualPanel = find.byKey(const ValueKey('ghst-dual-chat-panel'));
      expect(dualPanel, findsOneWidget);
      final dualPanelStart = tester.getTopLeft(dualPanel);
      await tester.drag(
        find.byKey(const ValueKey('ghst-dual-chat-panel-drag-handle')),
        const Offset(-160, -80),
      );
      await tester.pumpAndSettle();
      final dualPanelMoved = tester.getTopLeft(dualPanel);
      expect(dualPanelMoved.dx, lessThan(dualPanelStart.dx - 100));
      expect(dualPanelMoved.dy, lessThan(dualPanelStart.dy - 50));

      // Minimize Dual Chat
      await tester.tap(find.byKey(const ValueKey('ghst-dual-chat-close')));
      await tester.pumpAndSettle();

      // 2. Drag collapsed AI Chat bubble
      final aiBubble = find.byKey(const ValueKey('ghst-ai-floating-bubble'));
      final aiStart = tester.getTopLeft(aiBubble);
      await tester.drag(aiBubble, const Offset(-300, -180));
      await tester.pumpAndSettle();
      final aiMoved = tester.getTopLeft(aiBubble);
      expect(aiMoved.dx, closeTo(aiStart.dx - 300, 2.0));
      expect(aiMoved.dy, closeTo(aiStart.dy - 180, 2.0));

      // Open AI panel and drag the open panel by its header bar
      await tester.tap(aiBubble);
      await tester.pumpAndSettle();
      final aiPanel = find.byKey(const ValueKey('ghst-ai-floating-panel'));
      expect(aiPanel, findsOneWidget);
      final aiPanelStart = tester.getTopLeft(aiPanel);
      await tester.drag(
        find.byKey(const ValueKey('ghst-ai-panel-drag-handle')),
        const Offset(-120, -60),
      );
      await tester.pumpAndSettle();
      final aiPanelMoved = tester.getTopLeft(aiPanel);
      expect(aiPanelMoved.dx, lessThan(aiPanelStart.dx - 80));
      expect(aiPanelMoved.dy, lessThan(aiPanelStart.dy - 30));

      // Verify both positions were persisted in SharedPreferences
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('ghst_dual_chat_bubble_pos_v1'), isNotNull);
      expect(prefs.getString('ghst_ai_bubble_pos_v1'), isNotNull);
    },
  );
}
