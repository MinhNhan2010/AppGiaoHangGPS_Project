import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gps_delivery_app/core/gps/smart_operations_suite_engine.dart';
import 'package:gps_delivery_app/core/theme/ghst_theme_tokens.dart';
import 'package:gps_delivery_app/domain/entities/geo_point.dart';
import 'package:gps_delivery_app/presentation/widgets/admin_smart_ops_panels.dart';
import 'package:gps_delivery_app/presentation/widgets/customer_smart_order_widgets.dart';
import 'package:gps_delivery_app/presentation/widgets/driver_smart_ops_panels.dart';
import 'package:shared_preferences/shared_preferences.dart';

Widget _wrap(Widget child) => MaterialApp(
  theme: ThemeData.light().copyWith(
    extensions: const [GhstThemeTokens.light],
  ),
  home: Scaffold(body: SingleChildScrollView(child: child)),
);

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  group('SmartOperationsSuiteEngine unit tests', () {
    test('SmartOrderPasteParser parses name, VN phone, address, COD and kg', () {
      final res = SmartOrderPasteParser.parse(
        'Giao anh Nam 0909123456; 123 Lê Lợi Quận 1; hàng áo thun 2kg; thu hộ 250k',
      );
      expect(res.recipientName, contains('Nam'));
      expect(res.recipientPhone, '0909123456');
      expect(res.dropoffAddress, contains('123 Lê Lợi'));
      expect(res.codAmount, 250000);
      expect(res.weightKg, 2.0);
      expect(res.hasAnyField, isTrue);
    });

    test('MultiStopLegCalculator optimizes stop sequence and reports savings', () {
      const pickup = GeoPoint(latitude: 10.7769, longitude: 106.7009);
      const farNorth = (
        address: 'Thủ Đức',
        point: GeoPoint(latitude: 10.8500, longitude: 106.7700),
      );
      const nearCenter = (
        address: 'Bình Thạnh',
        point: GeoPoint(latitude: 10.8050, longitude: 106.7120),
      );
      const finalDrop = (
        address: 'Quận 9',
        point: GeoPoint(latitude: 10.8400, longitude: 106.7900),
      );

      final eval = MultiStopLegCalculator.evaluate(
        pickup: pickup,
        stops: [farNorth, nearCenter, finalDrop],
      );
      expect(eval.legs.length, 3);
      expect(eval.optimizedDistanceMeters, lessThanOrEqualTo(eval.inputDistanceMeters));
      expect(eval.extraStopFeeTotalVnd, 10000);
    });

    test('DeliverySchedulePlanner schedules 15m auto-dispatch & SafeDrop rules', () {
      final now = DateTime(2026, 12, 7, 10, 0);
      final slots = DeliverySchedulePlanner.quickSlots(now);
      expect(slots.length, greaterThanOrEqualTo(4));
      expect(
        slots.first.autoDispatchAt,
        slots.first.scheduledAt.subtract(const Duration(minutes: 15)),
      );
      final rules = SafeDropPresets.applySafeDropRules(true);
      expect(rules.requirePod, isTrue);
      expect(rules.requireOtp, isFalse);
    });

    test('DriverGoHomeFilter matches aligned order within detour limit', () {
      const driver = GeoPoint(latitude: 10.7769, longitude: 106.7009); // Q1
      const home = GeoPoint(latitude: 10.8494, longitude: 106.7717); // Thu Duc
      const onWayPickup = GeoPoint(latitude: 10.7900, longitude: 106.7150);
      const onWayDrop = GeoPoint(latitude: 10.8200, longitude: 106.7450);

      final good = DriverGoHomeFilter.evaluate(
        driverCurrent: driver,
        homeTarget: home,
        orderPickup: onWayPickup,
        orderDropoff: onWayDrop,
      );
      expect(good.matches, isTrue);

      const oppPickup = GeoPoint(latitude: 10.7200, longitude: 106.6200);
      const oppDrop = GeoPoint(latitude: 10.6900, longitude: 106.5900);
      final bad = DriverGoHomeFilter.evaluate(
        driverCurrent: driver,
        homeTarget: home,
        orderPickup: oppPickup,
        orderDropoff: oppDrop,
      );
      expect(bad.matches, isFalse);
    });

    test('CommunityHazardStore respects 60m TTL expiration', () async {
      final t0 = DateTime(2026, 12, 7, 12, 0);
      await CommunityHazardStore.addPin(
        kind: 'flood',
        title: 'Ngập Nguyễn Hữu Cảnh',
        latitude: 10.79,
        longitude: 106.71,
        reporterName: 'Tài xế A',
        now: t0,
      );
      final activeAt30 = await CommunityHazardStore.loadActive(
        now: t0.add(const Duration(minutes: 30)),
      );
      expect(activeAt30.length, 1);
      final expiredAt61 = await CommunityHazardStore.loadActive(
        now: t0.add(const Duration(minutes: 61)),
      );
      expect(expiredAt61, isEmpty);
    });

    test('DriverDailyQuestEngine & DriverQuestStore unlock & claim tiers', () async {
      final scope = 'driver_q';
      var claimed = await DriverQuestStore.loadClaimedTargets(scope);
      expect(claimed, isEmpty);

      final summary = DriverDailyQuestEngine.evaluate(
        completedToday: 6,
        claimedTargets: claimed,
      );
      expect(summary.totalClaimableVnd, 30000);
      expect(summary.tiers[0].unlocked, isTrue);
      expect(summary.tiers[1].unlocked, isFalse);

      claimed = await DriverQuestStore.claimTarget(scope, 5);
      final after = DriverDailyQuestEngine.evaluate(
        completedToday: 6,
        claimedTargets: claimed,
      );
      expect(after.totalClaimedVnd, 30000);
      expect(after.totalClaimableVnd, 0);
    });

    test('DriverSosStore persists and updates SOS status', () async {
      final created = await DriverSosStore.sendSos(
        driverName: 'Tài xế SOS',
        driverPhone: '0909888777',
        orderCode: 'CL-SOS-01',
        category: 'accident',
        note: 'Cần hỗ trợ gấp',
        latitude: 10.78,
        longitude: 106.70,
      );
      expect(created.first.status, 'active');
      final resolved = await DriverSosStore.updateStatus(
        created.first.id,
        'resolved',
      );
      expect(resolved.first.isOpen, isFalse);
    });

    test('TripReplayEngine, DynamicSurgeEngine and AntiFraudDetector work cleanly', () {
      final frames = TripReplayEngine.buildFrames(
        pickup: const GeoPoint(latitude: 10.77, longitude: 106.70),
        dropoff: const GeoPoint(latitude: 10.81, longitude: 106.73),
      );
      expect(frames.length, greaterThanOrEqualTo(10));
      expect(frames.last.progress, 1.0);

      final orders = [
        {
          'id': 'o1',
          'tracking_code': 'CL-01',
          'status': 'searching',
          'customer_id': 'c1',
          'cod_amount': 6000000,
          'details': {'voucher_code': 'FREE50'},
        },
        {
          'id': 'o2',
          'tracking_code': 'CL-02',
          'status': 'searching',
          'customer_id': 'c2',
          'details': {'voucher_code': 'FREE50'},
        },
        {
          'id': 'o3',
          'tracking_code': 'CL-03',
          'status': 'searching',
          'customer_id': 'c3',
          'details': {'voucher_code': 'FREE50'},
        },
      ];
      final surge = DynamicSurgeEngine.evaluate(
        orders: orders,
        onlineDriversCount: 1,
      );
      expect(surge.recommendedBps, 14000);

      final alerts = AntiFraudDetector.scan(
        orders: orders,
        gpsByOrderId: {
          'o1': {'is_mock_location': true, 'speed_kmh': 150.0},
        },
      );
      expect(alerts.any((a) => a.type == 'gps_spoof_or_stall'), isTrue);
      expect(alerts.any((a) => a.type == 'voucher_abuse'), isTrue);
      expect(alerts.any((a) => a.type == 'cod_mismatch_risk'), isTrue);
    });
  });

  group('Customer, Driver & Admin Smart Ops Widgets', () {
    testWidgets('SmartPasteOrderBar parses sample message & calls onParsed', (tester) async {
      SmartParsedOrder? received;
      await tester.pumpWidget(_wrap(SmartPasteOrderBar(onParsed: (v) => received = v)));
      await tester.tap(find.byKey(const Key('smart-paste-toggle-btn')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('smart-paste-sample-btn')));
      await tester.pumpAndSettle();
      expect(received, isNotNull);
      expect(received!.recipientPhone, '0909123456');
      expect(find.textContaining('Đã điền: SĐT'), findsOneWidget);
    });

    testWidgets('ScheduledAndSafeDropCard toggles SafeDrop and schedule', (tester) async {
      final ctrl = TextEditingController();
      var safeDrop = false;
      var instr = SafeDropPresets.options.first;
      await tester.pumpWidget(
        _wrap(
          StatefulBuilder(
            builder: (ctx, setState) => ScheduledAndSafeDropCard(
              scheduledController: ctrl,
              safeDrop: safeDrop,
              safeDropInstruction: instr,
              onSafeDropChanged: (v) => setState(() => safeDrop = v),
              onSafeDropInstructionChanged: (v) => setState(() => instr = v),
              onScheduleChanged: () => setState(() {}),
            ),
          ),
        ),
      );
      await tester.tap(find.byKey(const Key('sched-slot-30m')));
      await tester.pumpAndSettle();
      expect(ctrl.text, isNotEmpty);

      await tester.tap(find.byKey(const Key('safedrop-switch')));
      await tester.pumpAndSettle();
      expect(safeDrop, isTrue);
      expect(find.text('Gửi lễ tân / bảo vệ'), findsOneWidget);
      ctrl.dispose();
    });

    testWidgets('Driver widgets render GoHome, Hazard/SOS & DailyQuest', (tester) async {
      var goHome = false;
      var claimed = <int>{};
      await tester.pumpWidget(
        _wrap(
          StatefulBuilder(
            builder: (ctx, setState) => Column(
              children: [
                DriverHazardAndSosBar(
                  driverPoint: const GeoPoint(latitude: 10.77, longitude: 106.70),
                  driverName: 'Tài xế B',
                  driverPhone: '0909111222',
                  activeHazards: const [],
                  onPinAdded: (_) {},
                  onPinDismissed: (_) {},
                  onSosSent: (_) {},
                ),
                DriverDestinationFilterCard(
                  enabled: goHome,
                  selectedPreset: DriverGoHomeFilter.presets.first,
                  matchedCount: 2,
                  onToggle: (v) => setState(() => goHome = v),
                  onPresetChanged: (_) {},
                ),
                DriverDailyQuestCard(
                  summary: DriverDailyQuestEngine.evaluate(
                    completedToday: 5,
                    claimedTargets: claimed,
                  ),
                  onClaimTier: (t) => setState(() => claimed = {...claimed, t}),
                ),
              ],
            ),
          ),
        ),
      );
      expect(find.byKey(const Key('driver-hazard-sos-bar')), findsOneWidget);
      await tester.tap(find.byKey(const Key('driver-go-home-switch')));
      await tester.pumpAndSettle();
      expect(goHome, isTrue);
      await tester.tap(find.byKey(const Key('quest-tier-5')));
      await tester.pumpAndSettle();
      expect(claimed.contains(5), isTrue);
    });

    testWidgets('Admin TripReplay, Surge & AntiFraud widgets function cleanly', (tester) async {
      var appliedBps = 0;
      await tester.pumpWidget(
        _wrap(
          Column(
            children: [
              AdminDynamicSurgeCard(
                assessment: DynamicSurgeEngine.evaluate(
                  orders: const [
                    {'status': 'searching'},
                    {'status': 'searching'},
                    {'status': 'searching'},
                  ],
                  onlineDriversCount: 1,
                ),
                onApplyRecommendedBps: (bps) => appliedBps = bps,
              ),
              AdminAntiFraudMonitorCard(
                alerts: const [
                  FraudAnomalyAlert(
                    id: 'a1',
                    type: 'gps_spoof_or_stall',
                    severity: 'high',
                    title: 'Nghi vấn giả mạo GPS',
                    detail: 'Vận tốc 160 km/h',
                  ),
                ],
              ),
              const AdminTripReplayDialog(
                trackingCode: 'CL-REPLAY-01',
                pickup: GeoPoint(latitude: 10.77, longitude: 106.70),
                dropoff: GeoPoint(latitude: 10.81, longitude: 106.73),
              ),
            ],
          ),
        ),
      );
      await tester.tap(find.byKey(const Key('apply-dynamic-surge-btn')));
      await tester.pump();
      expect(appliedBps, 14000);
      expect(find.textContaining('Phát lại hành trình GPS'), findsOneWidget);
      await tester.ensureVisible(find.byKey(const Key('trip-replay-speed-4x')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('trip-replay-speed-4x')));
      await tester.pump();
    });
  });
}
