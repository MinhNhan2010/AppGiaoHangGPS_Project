import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gps_delivery_app/core/gps/next_gen_logistics_suite_engine.dart';
import 'package:gps_delivery_app/core/gps/smart_operations_suite_engine.dart';
import 'package:gps_delivery_app/core/theme/app_theme.dart';
import 'package:gps_delivery_app/domain/entities/geo_point.dart';
import 'package:gps_delivery_app/presentation/widgets/admin_next_gen_panels.dart';
import 'package:gps_delivery_app/presentation/widgets/customer_next_gen_widgets.dart';
import 'package:gps_delivery_app/presentation/widgets/driver_next_gen_panels.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  group('NextGenLogisticsSuiteEngine unit tests (12 features)', () {
    test('1. WeatherEtaAdvisor adds rain buffer and recommends waterproof wrap', () {
      final storm = WeatherEtaAdvisor.evaluate(
        rainNextHourMm: 6.5,
        windSpeedMps: 9.0,
        baseEtaMinutes: 22,
        packageDescription: 'Tài liệu hợp đồng giấy',
        vehicleId: 'motorbike',
      );
      expect(storm.severity, 'storm_or_heavy_rain');
      expect(storm.extraEtaMinutes, 15);
      expect(storm.adjustedEtaMinutes, 37);
      expect(storm.needsWaterproofWrap, isTrue);
      expect(storm.suggestedWeatherFeeVnd, 10000);

      final clear = WeatherEtaAdvisor.evaluate(
        rainNextHourMm: 0.0,
        windSpeedMps: 2.0,
        baseEtaMinutes: 20,
      );
      expect(clear.hasWeatherImpact, isFalse);
      expect(clear.adjustedEtaMinutes, 20);
    });

    test('2. MultiOrderShareEngine & ExpiringShareStore create PIN link and expire on POD', () async {
      final orders = [
        {
          'id': 'ord-1',
          'tracking_code': 'CL-MULTI-01',
          'status': 'inTransit',
          'details': {
            'pickup_address': 'Quận 1',
            'dropoff_address': 'Bình Thạnh',
            'recipient_name': 'Anh Minh',
          },
        },
        {
          'id': 'ord-2',
          'tracking_code': 'CL-DONE-02',
          'status': 'delivered',
          'details': const {},
        },
      ];
      final live = MultiOrderShareEngine.extractLiveOrders(orders);
      expect(live, hasLength(1));
      expect(live.single.trackingCode, 'CL-MULTI-01');
      expect(live.single.progressFraction, closeTo(0.80, 0.01));

      final link = await ExpiringShareStore.generateAndSave(
        trackingCode: 'CL-MULTI-01',
      );
      expect(link.pinCode, hasLength(4));
      expect(link.shareUrl, contains('code=CL-MULTI-01'));

      final activeBeforePod = await ExpiringShareStore.loadActive(
        orderStatusByCode: const {'CL-MULTI-01': 'inTransit'},
      );
      expect(activeBeforePod, hasLength(1));

      final expiredAfterPod = await ExpiringShareStore.loadActive(
        orderStatusByCode: const {'CL-MULTI-01': 'delivered'},
      );
      expect(expiredAfterPod, isEmpty);
    });

    test('3. RecurringDeliveryEngine & RecurringScheduleStore persist templates and compute next weekday slot', () async {
      final sampleOrder = {
        'id': 'ord-rec',
        'tracking_code': 'CL-REC-99',
        'cod_amount': 150000,
        'details': {
          'pickup_address': '10 Nguyễn Huệ',
          'dropoff_address': '81 Điện Biên Phủ',
          'recipient_name': 'Chị Lan',
          'recipient_phone': '0909111222',
          'package_description': 'Cơm trưa văn phòng',
          'weight_kg': 2.0,
        },
      };
      final tpl = RecurringDeliveryEngine.fromOrder(
        sampleOrder,
        weekdays: const [1, 2, 3, 4, 5],
        hour: 11,
        minute: 0,
      );
      await RecurringScheduleStore.upsert('cust-1', tpl);
      final loaded = await RecurringScheduleStore.load('cust-1');
      expect(loaded, hasLength(1));
      expect(loaded.single.weekdaysLabel, 'Thứ 2 – Thứ 6');

      // Saturday -> next pickup should roll to Monday 11:00
      final saturday = DateTime(2026, 12, 12, 14, 0);
      final nextPickup = loaded.single.nextPickupAt(saturday);
      expect(nextPickup.weekday, DateTime.monday);
      expect(nextPickup.hour, 11);
    });

    test('4. VoiceGuidanceEngine generates Vietnamese turn-by-turn script and POD proximity cue', () {
      const driver = GeoPoint(latitude: 10.7760, longitude: 106.7000);
      final activeOrder = {
        'status': 'inTransit',
        'details': {
          'dropoff_address': '12 Lê Lợi Quận 1',
          'dropoff_lat': 10.7764,
          'dropoff_lng': 106.7003,
        },
      };
      final cue = VoiceGuidanceEngine.buildNavigationCue(
        driverPoint: driver,
        activeOrder: activeOrder,
      );
      expect(cue.distanceMeters, lessThan(100));
      expect(cue.spokenScriptVi, contains('12 Lê Lợi Quận 1'));
      expect(cue.spokenScriptVi, contains('vùng 100 mét'));
    });

    test('5 & 6. DriverDemandHeatmapEngine and DriverNetProfitCalculator compute hotspot surge & net profit', () {
      final orders = [
        {
          'id': 'o1',
          'status': 'searching',
          'details': {'pickup_address': 'Chợ Bến Thành, Quận 1'},
        },
        {
          'id': 'o2',
          'status': 'searching',
          'details': {'pickup_address': 'Lê Lợi, Quận 1'},
        },
        {
          'id': 'o3',
          'driver_id': 'drv-1',
          'status': 'delivered',
          'shipping_fee': 50000,
          'distance_meters': 6000,
        },
      ];
      final heatmap = DriverDemandHeatmapEngine.evaluate(
        orders: orders,
        driverPoint: const GeoPoint(latitude: 10.78, longitude: 106.70),
      );
      expect(heatmap.recommendedZone?.zoneId, 'q1');
      expect(heatmap.recommendedZone?.surgeMultiplier, 1.2);

      final profit = DriverNetProfitCalculator.evaluate(
        orders: orders,
        driverUserId: 'drv-1',
        vehicleId: 'ev_scooter',
        questBonusVnd: 30000,
      );
      expect(profit.grossRevenue80Vnd, 40000);
      expect(profit.netProfitVnd, greaterThan(65000));
      expect(profit.co2SavedGrams, greaterThan(400));
    });

    test('7, 8 & 9. PricingWhatIfSimulator, DriverReliabilityScorer and ThreeWayReconciliationEngine audit accurately', () {
      final orders = [
        {
          'id': '1',
          'tracking_code': 'CL-A1',
          'driver_id': 'drv-gold',
          'driver_profile': {'full_name': 'Tài xế Vàng'},
          'status': 'delivered',
          'shipping_fee': 30000,
          'payable_fee': 30000,
          'payment_status': 'PAID',
          'cod_amount': 200000,
          'cash_collected_cod': 200000,
          'distance_meters': 5000,
        },
        {
          'id': '2',
          'tracking_code': 'CL-MISMATCH',
          'driver_id': 'drv-risk',
          'status': 'delivered',
          'shipping_fee': 25000,
          'payable_fee': 25000,
          'payment_status': 'UNPAID',
          'cash_collected_fee': 0,
          'cod_amount': 100000,
          'cash_collected_cod': 50000,
          'distance_meters': 3500,
        },
      ];

      final sim = PricingWhatIfSimulator.simulate(
        historicalOrders: orders,
        currentBaseFeeVnd: 25000,
        currentPerKmVnd: 5000,
        candidateBaseFeeVnd: 28000,
        candidatePerKmVnd: 6000,
        candidateDriverSharePct: 80,
      );
      expect(sim.simulatedGmvVnd, greaterThan(sim.baselineGmvVnd));

      final reliability = DriverReliabilityScorer.evaluateDrivers(orders: orders);
      expect(reliability.first.driverName, 'Tài xế Vàng');
      expect(reliability.first.score, greaterThanOrEqualTo(85));

      final recon = ThreeWayReconciliationEngine.audit(orders);
      expect(recon.discrepancyCount, 1);
      final csv = ThreeWayReconciliationEngine.buildAuditCsv(recon);
      expect(csv, contains('CL-MISMATCH'));
      expect(csv, contains('discrepancy'));
    });

    test('10, 11 & 12. HazardAwareRoutingEngine, AiParcelAdvisorEngine and GreenCarbonWalletEngine function cleanly', () async {
      const pickup = GeoPoint(latitude: 10.7750, longitude: 106.7000);
      const dropoff = GeoPoint(latitude: 10.8050, longitude: 106.7000);
      final now = DateTime.now();
      final floodPin = CommunityHazardPin(
        id: 'hz-1',
        kind: 'flood',
        title: 'Ngập sâu giữa tuyến',
        latitude: 10.7900,
        longitude: 106.7002,
        reporterName: 'TX Minh',
        createdAt: now,
        expiresAt: now.add(const Duration(minutes: 45)),
      );

      final impact = HazardAwareRoutingEngine.evaluateRoute(
        pickup: pickup,
        dropoff: dropoff,
        activeHazards: [floodPin],
      );
      expect(impact.hasHazard, isTrue);
      expect(impact.extraDelayMinutes, 14);
      expect(impact.detourWaypoint, isNotNull);

      final rec = AiParcelAdvisorEngine.analyzeFromHint('Màn hình laptop dễ vỡ');
      expect(rec.presetId, 'electronics');
      expect(rec.suggestedDeclaredValueVnd, 8000000);

      final greenOrders = [
        {
          'status': 'delivered',
          'distance_meters': 10000,
          'details': {'prefer_ev': true, 'stops_count': 2},
        },
      ];
      final summary = GreenCarbonWalletEngine.evaluate(orders: greenOrders);
      expect(summary.totalCo2SavedGrams, greaterThan(700));
      expect(summary.canRedeem15kVoucher, isTrue);

      final redeemed = await GreenCarbonStore.redeemVoucher('u1');
      expect(redeemed, 50);
    });
  });

  group('Next-Gen UI Widgets (Customer, Driver, Admin)', () {
    testWidgets('CustomerParcelAndWeatherBar applies AI preset and toggles waterproof wrap', (tester) async {
      AiParcelRecommendation? applied;
      bool waterproof = false;
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: Scaffold(
            body: SingleChildScrollView(
              child: StatefulBuilder(
                builder: (ctx, setSt) => CustomerParcelAndWeatherBar(
                  pickupPoint: const GeoPoint(latitude: 10.77, longitude: 106.70),
                  dropoffPoint: const GeoPoint(latitude: 10.80, longitude: 106.71),
                  baseEtaMinutes: 25,
                  vehicleId: 'motorbike',
                  packageDescription: 'Laptop dễ vỡ',
                  activeHazards: const [],
                  waterproofWrap: waterproof,
                  onWaterproofWrapChanged: (v) => setSt(() => waterproof = v),
                  onApplyParcelRecommendation: (rec) => applied = rec,
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.byKey(const Key('parcel-weather-toggle-btn')));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('ai-parcel-analyze-desc-btn')));
      await tester.pumpAndSettle();
      expect(applied?.presetId, 'electronics');

      await tester.tap(find.byKey(const Key('waterproof-wrap-switch')));
      await tester.pumpAndSettle();
      expect(waterproof, isTrue);
    });

    testWidgets('CustomerLogisticsHubDialog switches Multi-Order, Recurring and Green tabs', (tester) async {
      tester.view.physicalSize = const Size(1000, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final sampleOrders = [
        {
          'id': 'o-live',
          'tracking_code': 'CL-HUB-01',
          'status': 'inTransit',
          'distance_meters': 12000,
          'details': {
            'pickup_address': 'Quận 1',
            'dropoff_address': 'Quận 7',
            'recipient_name': 'Khách A',
            'prefer_ev': true,
            'stops_count': 1,
          },
        },
      ];

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: Scaffold(
            body: CustomerLogisticsHubDialog(
              userScope: 'cust-hub',
              orders: sampleOrders,
              onLaunchOrderWithDetails: (_) {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('create-share-CL-HUB-01')));
      await tester.pumpAndSettle();
      expect(find.textContaining('PIN nhận hàng:'), findsOneWidget);

      await tester.tap(find.byKey(const Key('cust-hub-tab-recurring')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('save-latest-as-recurring-btn')));
      await tester.pumpAndSettle();
      expect(find.textContaining('Thứ 2 – Thứ 6'), findsWidgets);

      await tester.tap(find.byKey(const Key('cust-hub-tab-green')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('redeem-green-voucher-btn')));
      await tester.pumpAndSettle();
      expect(
        find.textContaining('Đã đổi 50 Điểm Xanh nhận Voucher GREEN15K'),
        findsOneWidget,
      );
    });

    testWidgets('Driver & Admin Next-Gen Panels render and interact without errors', (tester) async {
      tester.view.physicalSize = const Size(1100, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      const driverPt = GeoPoint(latitude: 10.775, longitude: 106.700);
      final orders = [
        {
          'id': '1',
          'tracking_code': 'CL-ADM-01',
          'driver_id': 'drv-1',
          'driver_profile': {'full_name': 'Minh Tài Xế'},
          'status': 'delivered',
          'shipping_fee': 40000,
          'payable_fee': 40000,
          'payment_status': 'UNPAID',
          'cod_amount': 100000,
          'cash_collected_cod': 50000,
          'distance_meters': 5000,
          'details': {'pickup_address': 'Quận 1'},
        },
      ];

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: Scaffold(
            body: SingleChildScrollView(
              child: Column(
                children: [
                  DriverVoiceAndHandsFreeCard(
                    driverPoint: driverPt,
                    activeOrder: null,
                    queueCount: 3,
                    activeHazards: const [],
                  ),
                  DriverDemandHeatmapCard(
                    summary: DriverDemandHeatmapEngine.evaluate(
                      orders: orders,
                      driverPoint: driverPt,
                    ),
                  ),
                  DriverNetProfitTrackerCard(
                    report: DriverNetProfitCalculator.evaluate(
                      orders: orders,
                      driverUserId: 'drv-1',
                      vehicleId: 'ev_scooter',
                    ),
                    vehicleLabelVi: 'Xe điện EV',
                  ),
                  AdminPricingWhatIfCard(
                    orders: orders,
                    currentBaseFeeVnd: 25000,
                    currentPerKmVnd: 5000,
                  ),
                  AdminDriverReliabilityCard(
                    profiles: DriverReliabilityScorer.evaluateDrivers(
                      orders: orders,
                    ),
                  ),
                  AdminThreeWayReconciliationCard(
                    report: ThreeWayReconciliationEngine.audit(orders),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('driver-open-handsfree-btn')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('driver-handsfree-hud-dialog')), findsOneWidget);
      await tester.tap(find.byKey(const Key('handsfree-speak-now-btn')));
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.byKey(const Key('whatif-base-3000')));
      await tester.tap(find.byKey(const Key('whatif-base-3000')));
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.byKey(const Key('admin-recon-copy-csv-btn')));
      await tester.tap(find.byKey(const Key('admin-recon-copy-csv-btn')));
      await tester.pumpAndSettle();
      expect(find.text('Đã chép CSV Kiểm toán'), findsOneWidget);
    });
  });
}
