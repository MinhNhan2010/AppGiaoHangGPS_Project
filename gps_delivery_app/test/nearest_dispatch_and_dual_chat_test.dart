import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gps_delivery_app/core/gps/nearest_driver_dispatch_engine.dart';
import 'package:gps_delivery_app/core/integrations/cloud_account_session.dart';
import 'package:gps_delivery_app/core/integrations/cloud_orders_service.dart';
import 'package:gps_delivery_app/core/theme/app_theme.dart';
import 'package:gps_delivery_app/core/utils/security_and_barcode_utils.dart';
import 'package:gps_delivery_app/data/datasources/local/app_state_store.dart';
import 'package:gps_delivery_app/domain/entities/geo_point.dart';
import 'package:gps_delivery_app/domain/entities/vehicle_class.dart';
import 'package:gps_delivery_app/presentation/customer/ghst_user_shell.dart';
import 'package:gps_delivery_app/presentation/screens/cloud_orders_screen.dart';
import 'package:gps_delivery_app/presentation/widgets/ghst_community_and_order_chat_bubble.dart';
import 'package:gps_delivery_app/presentation/widgets/order_simulated_qr_payment_dialog.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _DispatchAndChatFixture extends CloudOrdersService {
  _DispatchAndChatFixture({
    required this.actorId,
    this.orders = const [],
    this.queueOrders = const [],
  });

  final String actorId;
  final String role = 'driver';
  final List<String> approvedRoles = const ['driver'];
  final List<Map<String, dynamic>> orders;
  final List<Map<String, dynamic>> queueOrders;
  final List<Map<String, dynamic>> calls = [];
  final Map<String, List<Map<String, dynamic>>> liveChats = {};
  final List<Map<String, dynamic>> communityMessages = [];
  final Map<String, List<Map<String, dynamic>>> simQrReceipts = {};

  @override
  bool get signedIn => true;
  @override
  String get userId => actorId;
  @override
  String get email => '$actorId@example.com';
  @override
  String get project => 'dispatch-chat-fixture';

  @override
  Future<Map<String, dynamic>> request(
    String path, {
    Map<String, dynamic>? body,
    Map<String, String>? query,
  }) async {
    calls.add({'path': path, 'body': body, 'query': query});
    if (path == 'profile') {
      return {
        'schema_version': 3,
        'operator': role == 'operator',
        'account': {
          'user_id': actorId,
          'role': role,
          'full_name': role == 'operator' ? 'Admin GHST' : 'Tài xế Minh',
          'phone': '0901234567',
          'blocked': false,
          'approved_roles': approvedRoles,
          'approved_vehicle_type': 'motorbike',
          'memberships': [
            {'role': 'driver', 'state': 'active', 'version': 1},
          ],
        },
      };
    }
    if (path == 'merchants') return {'merchants': const []};
    if (path == 'orders') {
      final raw = query?['queue'] == 'true' ? queueOrders : orders;
      return {
        'orders': [
          for (final item in raw)
            {
              ...item,
              if ((simQrReceipts['${item['id']}'] ?? const []).isNotEmpty) ...{
                'simulated_qr_receipts': simQrReceipts['${item['id']}'],
                'payment_status': 'PAID',
              },
            },
        ],
      };
    }
    if (path == 'order-live/snapshot') {
      final orderId = '${body?['order_id'] ?? ''}';
      return {'messages': liveChats[orderId] ?? const []};
    }
    if (path == 'order-live/send_chat') {
      final orderId = '${body?['order_id'] ?? ''}';
      final msg = <String, dynamic>{
        'id': 'm-${(liveChats[orderId]?.length ?? 0) + 1}',
        'sender_name': 'Tài xế Minh',
        'sender_role': role,
        'message': '${body?['text'] ?? ''}',
        'created_at': '2026-11-26T04:00:00Z',
      };
      liveChats.putIfAbsent(orderId, () => []).add(msg);
      return {'message': msg};
    }
    if (path == 'community/list') {
      final topic = '${body?['topic'] ?? ''}';
      final list = topic.isEmpty || topic == 'all'
          ? communityMessages
          : communityMessages.where((m) => m['topic'] == topic).toList();
      return {'messages': list};
    }
    if (path == 'community/send') {
      final msg = <String, dynamic>{
        'id': 'c-${communityMessages.length + 1}',
        'author_name': role == 'operator' ? 'Admin GHST' : 'Tài xế Minh',
        'author_role': role,
        'topic': '${body?['topic'] ?? 'general'}',
        'body': '${body?['body'] ?? ''}',
        'pinned': body?['pinned'] == true,
        'created_at': '2026-11-26T04:00:00Z',
      };
      communityMessages.add(msg);
      return {'message': msg};
    }
    if (path == 'simulated-qr-pay/status') {
      final orderId = '${body?['order_id'] ?? ''}';
      return {'ok': true, 'receipts': simQrReceipts[orderId] ?? const []};
    }
    if (path == 'simulated-qr-pay/confirm') {
      final orderId = '${body?['order_id'] ?? ''}';
      final receipt = <String, dynamic>{
        'id': 'sq-${(simQrReceipts[orderId]?.length ?? 0) + 1}',
        'order_id': orderId,
        'scope': '${body?['scope'] ?? 'bundle'}',
        'amount': body?['amount'] ?? 0,
        'tx_reference': '${body?['tx_reference'] ?? 'SIM-QR-TEST'}',
        'created_at': '2026-11-26T04:05:00Z',
      };
      simQrReceipts.putIfAbsent(orderId, () => []).add(receipt);
      return {
        'ok': true,
        'payment_status': 'PAID',
        'cash_collected_cod': 120000,
        'receipt': receipt,
      };
    }
    return {};
  }
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    SimulatedOrderQrLocalStore.clearForTesting();
  });

  group('analyzeDriverOrderFinancials (prepaid, postpaid, & COD)', () {
    test(
      'handles prepaidOnline, prepaidSenderCash, and postpaidRecipientCash',
      () {
        final prepaidOnline = analyzeDriverOrderFinancials({
          'shipping_fee': 50000,
          'coin_discount': 5000,
          'payable_fee': 45000,
          'cod_amount': 300000,
          'payment_status': 'PAID',
          'cash_collected_fee': 0,
          'details': {'payment_method': 'sender_bank_qr'},
        });
        expect(prepaidOnline.freightMode, FreightChargeMode.prepaidOnline);
        expect(prepaidOnline.collectAtPickupVnd, 0);
        expect(prepaidOnline.collectAtDropoffVnd, 300000);
        expect(prepaidOnline.driverNetEarningVnd, 40000);
        expect(prepaidOnline.walletSettlementDeltaVnd, 40000);

        final prepaidSenderCash = analyzeDriverOrderFinancials({
          'shipping_fee': 50000,
          'payable_fee': 50000,
          'cod_amount': 300000,
          'payment_status': 'UNPAID',
          'details': {'payment_method': 'sender_cash'},
        });
        expect(
          prepaidSenderCash.freightMode,
          FreightChargeMode.prepaidSenderCash,
        );
        expect(prepaidSenderCash.collectAtPickupVnd, 50000);
        expect(prepaidSenderCash.collectAtDropoffVnd, 300000);
        expect(prepaidSenderCash.walletSettlementDeltaVnd, -10000);

        final postpaid = analyzeDriverOrderFinancials({
          'shipping_fee': 50000,
          'payable_fee': 50000,
          'cod_amount': 300000,
          'payment_status': 'UNPAID',
          'details': {'payment_method': 'recipient_cash'},
        });
        expect(postpaid.freightMode, FreightChargeMode.postpaidRecipientCash);
        expect(postpaid.collectAtPickupVnd, 0);
        expect(postpaid.collectAtDropoffVnd, 350000);
        expect(postpaid.remitCodVnd, 300000);
        expect(postpaid.walletSettlementDeltaVnd, -10000);
      },
    );
  });

  group('nearest-driver dispatch rings & candidate matching', () {
    const driverLoc = GeoPoint(latitude: 10.7725, longitude: 106.6980);

    test(
      'ranks orders by concentric rings, compatibility, & EV/SLA bonuses',
      () {
        final now = DateTime.utc(2026, 11, 26, 4, 0, 0);
        final nearOrder = {
          'id': 'o-near',
          'tracking_code': 'CL-NEAR',
          'shipping_fee': 30000,
          'cod_amount': 0,
          'created_at': now.toIso8601String(),
          'details': {
            'pickup_lat': 10.7740,
            'pickup_lng': 106.6990,
            'vehicle_type': 'motorbike',
            'prefer_ev': true,
          },
        };
        final farOrder = {
          'id': 'o-far',
          'tracking_code': 'CL-FAR',
          'shipping_fee': 80000,
          'cod_amount': 0,
          'created_at': now
              .subtract(const Duration(minutes: 5))
              .toIso8601String(),
          'details': {
            'pickup_lat': 10.8050,
            'pickup_lng': 106.7300,
            'vehicle_type': 'motorbike',
          },
        };
        final incompatibleTruck = {
          'id': 'o-truck',
          'tracking_code': 'CL-TRUCK',
          'shipping_fee': 250000,
          'created_at': now.toIso8601String(),
          'details': {
            'pickup_lat': 10.7726,
            'pickup_lng': 106.6981,
            'vehicle_type': 'truck',
            'service_type': 'truck',
          },
        };

        final ranked = rankOrdersForDriverQueue(
          orders: [farOrder, incompatibleTruck, nearOrder],
          driverLocation: driverLoc,
          driverVehicle: VehicleClass.evScooter,
          now: now,
        );

        expect(ranked.map((e) => e.order['id']).toList(), [
          'o-near',
          'o-far',
          'o-truck',
        ]);
        expect(ranked.first.ring, DispatchPriorityRing.tier1Immediate);
        expect(ranked.first.priorityWaitRemainingSeconds, 0);
        expect(ranked[1].ring, DispatchPriorityRing.tier3Suburban);
        expect(ranked.last.vehicleCompatible, isFalse);
      },
    );

    test(
      'rankCandidateDriversForOrder picks closest eligible driver in ring 1',
      () {
        const pickup = GeoPoint(latitude: 10.7725, longitude: 106.6980);
        final candidates = [
          const DriverCandidateInput(
            driverId: 'd-far',
            location: GeoPoint(latitude: 10.7980, longitude: 106.7200),
            vehicle: VehicleClass.motorbike,
            rating: 5.0,
          ),
          const DriverCandidateInput(
            driverId: 'd-near-ev',
            location: GeoPoint(latitude: 10.7740, longitude: 106.6990),
            vehicle: VehicleClass.evScooter,
            rating: 4.9,
          ),
          const DriverCandidateInput(
            driverId: 'd-heavy-wrong',
            location: GeoPoint(latitude: 10.7726, longitude: 106.6981),
            vehicle: VehicleClass.motorbike,
          ),
        ];

        final ranked = rankCandidateDriversForOrder(
          candidates: candidates,
          pickupPoint: pickup,
          orderVehicle: VehicleClass.evScooter,
          preferEv: true,
        );

        expect(ranked.map((r) => r.candidate.driverId).toList(), ['d-near-ev']);
        expect(ranked.first.ring, DispatchPriorityRing.tier1Immediate);
      },
    );
  });

  for (final width in [360.0, 1440.0]) {
    testWidgets(
      'Driver queue prioritizes nearest orders, filters prepaid/postpaid, and Dual Chat handles order + community chat at $width',
      (tester) async {
        tester.view.physicalSize = Size(width, 1100);
        tester.view.devicePixelRatio = 1;
        final prevLiveLoc = AppStateStore.instance.liveDeviceLocation;
        AppStateStore.instance.liveDeviceLocation = const GeoPoint(
          latitude: 10.7725,
          longitude: 106.6980,
        );
        addTearDown(() {
          AppStateStore.instance.liveDeviceLocation = prevLiveLoc;
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final api = _DispatchAndChatFixture(
          actorId: 'drv-near-1',
          queueOrders: [
            {
              'id': 'ord-postpaid',
              'tracking_code': 'CL-POSTPAID-FAR',
              'status': 'searching',
              'shipping_fee': 40000,
              'payable_fee': 40000,
              'cod_amount': 200000,
              'estimated_earning': 32000,
              'payment_status': 'UNPAID',
              'version': 1,
              'created_at': DateTime.now().toUtc().toIso8601String(),
              'details': {
                'weight_kg': 2,
                'service_type': 'standard',
                'vehicle_type': 'motorbike',
                'payment_method': 'recipient_cash',
                'pickup_lat': 10.8050,
                'pickup_lng': 106.7300,
                'pickup_area': 'Bình Thạnh',
                'dropoff_area': 'Thủ Đức',
              },
            },
            {
              'id': 'ord-prepaid',
              'tracking_code': 'CL-PREPAID-NEAR',
              'status': 'searching',
              'shipping_fee': 35000,
              'payable_fee': 35000,
              'cod_amount': 0,
              'estimated_earning': 28000,
              'payment_status': 'UNPAID',
              'version': 1,
              'created_at': DateTime.now().toUtc().toIso8601String(),
              'details': {
                'weight_kg': 1.5,
                'service_type': 'express',
                'vehicle_type': 'motorbike',
                'payment_method': 'sender_cash',
                'pickup_lat': 10.7735,
                'pickup_lng': 106.6988,
                'pickup_area': 'Quận 1',
                'dropoff_area': 'Quận 3',
              },
            },
          ],
          orders: [
            {
              'id': 'ord-active-1',
              'tracking_code': 'CL-ACTIVE-CHAT',
              'status': 'inTransit',
              'shipping_fee': 35000,
              'cod_amount': 120000,
              'driver_id': 'drv-near-1',
              'details': {
                'pickup_address': '12 Nguyễn Huệ',
                'dropoff_address': '20 Lê Lợi',
                'payment_method': 'sender_cash',
              },
            },
          ],
        );
        final session = CloudAccountSession(service: api);
        addTearDown(session.dispose);
        await session.refresh();

        // 1. Verify queue prioritizes nearest order & filters prepaid vs postpaid
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.lightTheme,
            home: Scaffold(
              body: Stack(
                fit: StackFit.expand,
                children: [
                  CloudOrdersScreen(
                    session: session,
                    embedded: true,
                    initialQueue: true,
                  ),
                  GhstDualChatFloatingBubble(
                    session: session,
                    roleMode: GhstRoleMode.driver,
                  ),
                ],
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // No chat calls while dual bubble is collapsed
        expect(api.calls.any((c) => c['path'] == 'community/list'), isFalse);

        expect(
          find.byKey(const ValueKey('driver-sort-nearest_priority')),
          findsOneWidget,
        );
        expect(find.textContaining('CL-PREPAID-NEAR'), findsOneWidget);
        expect(
          find.byKey(const ValueKey('driver-dispatch-cashflow-ord-prepaid')),
          findsOneWidget,
        );

        await tester.ensureVisible(
          find.byKey(const ValueKey('driver-queue-postpaid')),
        );
        await tester.tap(find.byKey(const ValueKey('driver-queue-postpaid')));
        await tester.pumpAndSettle();
        expect(find.textContaining('CL-PREPAID-NEAR'), findsNothing);
        expect(find.textContaining('CL-POSTPAID-FAR'), findsOneWidget);

        await tester.ensureVisible(
          find.byKey(const ValueKey('driver-queue-prepaid')),
        );
        await tester.tap(find.byKey(const ValueKey('driver-queue-prepaid')));
        await tester.pumpAndSettle();
        expect(find.textContaining('CL-PREPAID-NEAR'), findsOneWidget);
        expect(find.textContaining('CL-POSTPAID-FAR'), findsNothing);

        // Reset prepaid filter
        await tester.ensureVisible(
          find.byKey(const ValueKey('driver-queue-prepaid')),
        );
        await tester.tap(find.byKey(const ValueKey('driver-queue-prepaid')));
        await tester.pumpAndSettle();

        // 2. Open Dual Floating Chat Bubble -> send Driver-Customer message
        await tester.tap(
          find.byKey(const ValueKey('ghst-dual-chat-floating-bubble')),
        );
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey('ghst-dual-chat-panel')),
          findsOneWidget,
        );

        await tester.enterText(
          find.byKey(const ValueKey('dual-chat-order-input')),
          'Tôi đang ở cổng tòa nhà nhé',
        );
        await tester.tap(find.byKey(const ValueKey('dual-chat-order-send')));
        await tester.pumpAndSettle();
        expect(find.text('Tôi đang ở cổng tòa nhà nhé'), findsOneWidget);

        // 3. Switch to Cộng đồng TX tab -> send community message
        await tester.tap(find.byKey(const ValueKey('dual-chat-tab-community')));
        await tester.pumpAndSettle();

        await tester.enterText(
          find.byKey(const ValueKey('dual-chat-community-input')),
          'Ngã tư Hàng Xanh đang kẹt xe',
        );
        await tester.tap(
          find.byKey(const ValueKey('dual-chat-community-send')),
        );
        await tester.pumpAndSettle();
        expect(find.text('Ngã tư Hàng Xanh đang kẹt xe'), findsOneWidget);
        expect(find.text('Tài xế'), findsWidgets);

        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
      },
    );
  }

  group('SimulatedOrderQrSpec', () {
    test('computes EMVCo NAPAS 247 payloads and scopes for prepaid & postpaid orders', () {
      final prepaidWithCod = SimulatedOrderQrSpec.fromOrder({
        'id': 'ord-qr-1',
        'tracking_code': 'CL-QR-9001',
        'shipping_fee': 40000,
        'payable_fee': 35000,
        'cod_amount': 250000,
        'payment_status': 'UNPAID',
        'details': {'payment_method': 'sender_cash'},
      });
      expect(prepaidWithCod.defaultScope, SimulatedQrScope.bundle);
      expect(prepaidWithCod.amountForScope(SimulatedQrScope.bundle), 285000);
      expect(prepaidWithCod.amountForScope(SimulatedQrScope.freight), 35000);
      expect(prepaidWithCod.amountForScope(SimulatedQrScope.cod), 250000);
      expect(
        prepaidWithCod.payerGuidanceForScope(SimulatedQrScope.freight),
        contains('Người gửi quét trả trước'),
      );

      final payload = prepaidWithCod.buildEmvQrPayload(
        scope: SimulatedQrScope.bundle,
        bankBin: '970422',
      );
      expect(payload, startsWith('000201010212'));
      expect(payload, contains('970422'));
      expect(payload, contains('285000'));
      expect(RegExp(r'6304[0-9A-F]{4}$').hasMatch(payload), isTrue);

      final paidFreightPostpaidCod = SimulatedOrderQrSpec.fromOrder({
        'id': 'ord-qr-2',
        'tracking_code': 'CL-QR-9002',
        'shipping_fee': 30000,
        'payable_fee': 30000,
        'cod_amount': 120000,
        'payment_status': 'PAID',
        'details': {'payment_method': 'sender_cash'},
      });
      expect(paidFreightPostpaidCod.freightSettled, isTrue);
      expect(paidFreightPostpaidCod.codSettled, isFalse);
      expect(paidFreightPostpaidCod.defaultScope, SimulatedQrScope.cod);
      expect(
        paidFreightPostpaidCod.amountForScope(SimulatedQrScope.bundle),
        120000,
      );
    });
  });

  for (final width in [360.0, 1440.0]) {
    testWidgets(
      'Simulated Order QR payment dialog renders QR matrix, switches scope, and confirms payment at $width',
      (tester) async {
        tester.view.physicalSize = Size(width, 1100);
        tester.view.devicePixelRatio = 1;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final api = _DispatchAndChatFixture(
          actorId: 'drv-near-1',
          orders: [
            {
              'id': 'ord-sim-1',
              'tracking_code': 'CL-SIM-2026',
              'status': 'inTransit',
              'shipping_fee': 35000,
              'payable_fee': 35000,
              'cod_amount': 120000,
              'payment_status': 'UNPAID',
              'driver_id': 'drv-near-1',
              'details': {
                'pickup_address': '12 Nguyễn Huệ',
                'dropoff_address': '20 Lê Lợi',
                'recipient_name': 'Anh Tuấn',
                'recipient_phone': '0909888777',
                'package_description': 'Tài liệu',
                'weight_kg': 1.2,
                'payment_method': 'recipient_cash',
              },
            },
          ],
        );
        final session = CloudAccountSession(service: api);
        addTearDown(session.dispose);
        await session.refresh();

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.lightTheme,
            home: Scaffold(
              body: CloudOrdersScreen(
                session: session,
                embedded: true,
                initialQueue: false,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final openQrBtn = find.byKey(const ValueKey('order-sim-qr-ord-sim-1'));
        expect(openQrBtn, findsOneWidget);
        await tester.ensureVisible(openQrBtn);
        await tester.tap(openQrBtn);
        await tester.pumpAndSettle();

        expect(find.byType(QrMatrixPainterWidget), findsOneWidget);
        expect(
          find.byKey(const ValueKey('order-sim-qr-matrix-ord-sim-1')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey('sim-qr-scope-bundle')),
          findsOneWidget,
        );
        expect(find.textContaining('155.000'), findsWidgets);

        final confirmBtn = find.byKey(const ValueKey('sim-qr-confirm-pay-btn'));
        await tester.ensureVisible(confirmBtn);
        await tester.tap(confirmBtn);
        await tester.pumpAndSettle();

        expect(
          api.calls.any((c) => c['path'] == 'simulated-qr-pay/confirm'),
          isTrue,
        );
        expect(
          find.byKey(const ValueKey('sim-qr-paid-receipt-banner')),
          findsOneWidget,
        );

        await tester.tap(find.text('Đóng'));
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
      },
    );
  }
}
