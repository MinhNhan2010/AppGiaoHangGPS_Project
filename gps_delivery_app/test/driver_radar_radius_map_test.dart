import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gps_delivery_app/core/integrations/cloud_account_session.dart';
import 'package:gps_delivery_app/core/integrations/cloud_orders_service.dart';
import 'package:gps_delivery_app/core/theme/app_theme.dart';
import 'package:gps_delivery_app/data/datasources/local/app_state_store.dart';
import 'package:gps_delivery_app/domain/entities/geo_point.dart';
import 'package:gps_delivery_app/presentation/screens/cloud_orders_screen.dart';
import 'package:gps_delivery_app/presentation/widgets/system_state_screens.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _RadarMapDriverFixture extends CloudOrdersService {
  _RadarMapDriverFixture({this.queueOrders = const []});

  final List<Map<String, dynamic>> queueOrders;

  @override
  bool get signedIn => true;
  @override
  String get userId => 'drv-radar-1';
  @override
  String get email => 'drv-radar-1@example.com';
  @override
  String get project => 'driver-radar-fixture';

  @override
  Future<Map<String, dynamic>> request(
    String path, {
    Map<String, dynamic>? body,
    Map<String, String>? query,
  }) async {
    if (path == 'profile') {
      return {
        'schema_version': 3,
        'operator': false,
        'account': {
          'user_id': userId,
          'role': 'driver',
          'full_name': 'Tài xế Minh',
          'phone': '0901234567',
          'blocked': false,
          'approved_roles': const ['driver'],
          'approved_vehicle_type': 'motorbike',
          'memberships': const [
            {'role': 'driver', 'state': 'active', 'version': 1},
          ],
        },
      };
    }
    if (path == 'merchants') return const {'merchants': []};
    if (path == 'orders') {
      return {'orders': query?['queue'] == 'true' ? queueOrders : const []};
    }
    return const {};
  }
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  testWidgets(
    'Driver queue renders driver position map and metric radius zones even when queue is empty',
    (tester) async {
      tester.view.physicalSize = const Size(1100, 900);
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

      final session = CloudAccountSession(
        service: _RadarMapDriverFixture(queueOrders: const []),
      );
      addTearDown(session.dispose);
      await session.refresh();

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: Scaffold(
            body: CloudOrdersScreen(
              session: session,
              embedded: true,
              initialQueue: true,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.byKey(const ValueKey('driver-radar-radius-card')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('driver-queue-radar-map')),
        findsOneWidget,
      );
      expect(find.textContaining('10.77250, 106.69800'), findsOneWidget);
      expect(find.text('Chưa có đơn hàng.'), findsOneWidget);

      final mapWidget = tester.widget<Map3dPerspectiveWidget>(
        find.byKey(const ValueKey('driver-queue-radar-map')),
      );
      expect(mapWidget.mode, MapViewMode.driverRadar);
      expect(mapWidget.showDriverMetricRadius, isTrue);
      expect(mapWidget.driverRadarRadiusMeters, 3500.0);
      expect(
        mapWidget.driverLocation,
        const GeoPoint(latitude: 10.7725, longitude: 106.6980),
      );
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  for (final width in [360.0, 1100.0]) {
    testWidgets(
      'Driver queue radar map switches radius zones, filters nearby orders, and collapses cleanly at $width',
      (tester) async {
        tester.view.physicalSize = Size(width, 800);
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

        final session = CloudAccountSession(
          service: _RadarMapDriverFixture(
            queueOrders: [
              {
                'id': 'ord-near',
                'tracking_code': 'CL-NEAR-RADIUS',
                'status': 'searching',
                'shipping_fee': 32000,
                'payable_fee': 32000,
                'cod_amount': 0,
                'payment_status': 'UNPAID',
                'version': 1,
                'created_at': DateTime.now().toUtc().toIso8601String(),
                'details': const {
                  'weight_kg': 1.2,
                  'service_type': 'express',
                  'vehicle_type': 'motorbike',
                  'payment_method': 'sender_cash',
                  'pickup_lat': 10.7740,
                  'pickup_lng': 106.6990,
                  'pickup_address': 'Quận 1',
                  'dropoff_address': 'Quận 3',
                },
              },
              {
                'id': 'ord-far',
                'tracking_code': 'CL-FAR-RADIUS',
                'status': 'searching',
                'shipping_fee': 48000,
                'payable_fee': 48000,
                'cod_amount': 0,
                'payment_status': 'UNPAID',
                'version': 1,
                'created_at': DateTime.now().toUtc().toIso8601String(),
                'details': const {
                  'weight_kg': 2.0,
                  'service_type': 'standard',
                  'vehicle_type': 'motorbike',
                  'payment_method': 'sender_cash',
                  'pickup_lat': 10.8050,
                  'pickup_lng': 106.7200,
                  'pickup_address': 'Bình Thạnh',
                  'dropoff_address': 'Thủ Đức',
                },
              },
            ],
          ),
        );
        addTearDown(session.dispose);
        await session.refresh();

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.lightTheme,
            home: Scaffold(
              body: CloudOrdersScreen(
                session: session,
                embedded: true,
                initialQueue: true,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.textContaining('CL-NEAR-RADIUS'), findsOneWidget);
        expect(find.textContaining('CL-FAR-RADIUS'), findsOneWidget);
        expect(
          find.textContaining('1/2 đơn trong vùng 3,5 km'),
          findsOneWidget,
        );

        var mapWidget = tester.widget<Map3dPerspectiveWidget>(
          find.byKey(const ValueKey('driver-queue-radar-map')),
        );
        expect(mapWidget.nearbySearchingOrders.length, 2);

        await tester.ensureVisible(
          find.byKey(const ValueKey('driver-radius-1500')),
        );
        await tester.tap(find.byKey(const ValueKey('driver-radius-1500')));
        await tester.pumpAndSettle();
        mapWidget = tester.widget<Map3dPerspectiveWidget>(
          find.byKey(const ValueKey('driver-queue-radar-map')),
        );
        expect(mapWidget.driverRadarRadiusMeters, 1500.0);

        await tester.ensureVisible(
          find.byKey(const ValueKey('driver-radius-filter-only')),
        );
        await tester.tap(
          find.byKey(const ValueKey('driver-radius-filter-only')),
        );
        await tester.pumpAndSettle();
        expect(find.textContaining('CL-NEAR-RADIUS'), findsOneWidget);
        expect(find.textContaining('CL-FAR-RADIUS'), findsNothing);

        await tester.ensureVisible(
          find.byKey(const ValueKey('driver-radius-8000')),
        );
        await tester.tap(find.byKey(const ValueKey('driver-radius-8000')));
        await tester.pumpAndSettle();
        mapWidget = tester.widget<Map3dPerspectiveWidget>(
          find.byKey(const ValueKey('driver-queue-radar-map')),
        );
        expect(mapWidget.driverRadarRadiusMeters, 8000.0);
        expect(find.textContaining('CL-NEAR-RADIUS'), findsOneWidget);
        expect(find.textContaining('CL-FAR-RADIUS'), findsOneWidget);

        await tester.ensureVisible(
          find.byKey(const ValueKey('driver-radar-map-toggle')),
        );
        await tester.tap(find.byKey(const ValueKey('driver-radar-map-toggle')));
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey('driver-queue-radar-map')),
          findsNothing,
        );

        await tester.tap(find.byKey(const ValueKey('driver-radar-map-toggle')));
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey('driver-queue-radar-map')),
          findsOneWidget,
        );

        // Toggle metric radius zone visibility OFF -> ON
        expect(find.text('Vùng bán kính: Bật'), findsOneWidget);
        await tester.ensureVisible(
          find.byKey(const ValueKey('driver-radius-zone-toggle')),
        );
        await tester.tap(
          find.byKey(const ValueKey('driver-radius-zone-toggle')),
        );
        await tester.pumpAndSettle();
        expect(find.text('Vùng bán kính: Tắt'), findsOneWidget);
        mapWidget = tester.widget<Map3dPerspectiveWidget>(
          find.byKey(const ValueKey('driver-queue-radar-map')),
        );
        expect(mapWidget.showDriverMetricRadius, isFalse);

        await tester.ensureVisible(
          find.byKey(const ValueKey('driver-radius-3500')),
        );
        await tester.tap(find.byKey(const ValueKey('driver-radius-3500')));
        await tester.pumpAndSettle();
        expect(find.text('Vùng bán kính: Bật'), findsOneWidget);
        mapWidget = tester.widget<Map3dPerspectiveWidget>(
          find.byKey(const ValueKey('driver-queue-radar-map')),
        );
        expect(mapWidget.showDriverMetricRadius, isTrue);

        // Demo driver location change via preset & custom lat/lng & direct map tap
        await tester.ensureVisible(
          find.byKey(const ValueKey('driver-demo-location-btn')),
        );
        await tester.tap(
          find.byKey(const ValueKey('driver-demo-location-btn')),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('driver-demo-preset-tdmu')));
        await tester.pumpAndSettle();
        expect(find.textContaining('10.98050, 106.67440'), findsWidgets);
        expect(
          AppStateStore.instance.liveDeviceLocation,
          const GeoPoint(latitude: 10.9805, longitude: 106.6744),
        );

        await tester.tap(
          find.byKey(const ValueKey('driver-demo-location-btn')),
        );
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byKey(const ValueKey('driver-demo-lat-input')),
          '10.77555',
        );
        await tester.enterText(
          find.byKey(const ValueKey('driver-demo-lng-input')),
          '106.70111',
        );
        await tester.tap(
          find.byKey(const ValueKey('driver-demo-location-apply')),
        );
        await tester.pumpAndSettle();
        expect(find.textContaining('10.77555, 106.70111'), findsWidgets);

        mapWidget = tester.widget<Map3dPerspectiveWidget>(
          find.byKey(const ValueKey('driver-queue-radar-map')),
        );
        mapWidget.onTapGeoPoint!(
          const GeoPoint(latitude: 10.81234, longitude: 106.71234),
        );
        await tester.pumpAndSettle();
        expect(find.textContaining('10.81234, 106.71234'), findsWidgets);

        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
      },
    );
  }
}
