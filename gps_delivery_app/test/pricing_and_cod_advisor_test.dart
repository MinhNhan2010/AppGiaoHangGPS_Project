import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gps_delivery_app/core/theme/app_theme.dart';
import 'package:gps_delivery_app/core/utils/currency_formatter.dart';
import 'package:gps_delivery_app/core/utils/delivery_pricing_and_cod_advisor.dart';
import 'package:gps_delivery_app/core/utils/geo_math.dart';
import 'package:gps_delivery_app/domain/entities/geo_point.dart';
import 'package:gps_delivery_app/domain/entities/vehicle_class.dart';
import 'package:gps_delivery_app/presentation/widgets/cloud_order_form.dart';
import 'package:gps_delivery_app/presentation/widgets/system_state_screens.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'cloud_orders_test.dart' show CloudFixture;

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('VND & decimal input parsers', () {
    test('parseVndInput handles plain and thousand-grouped VND values', () {
      expect(parseVndInput('0'), 0);
      expect(parseVndInput('500000'), 500000);
      expect(parseVndInput('500.000'), 500000);
      expect(parseVndInput('500,000 đ'), 500000);
      expect(parseVndInput('20.000.000₫'), 20000000);

      expect(parseVndInput(''), isNull);
      expect(parseVndInput('   '), isNull);
      expect(parseVndInput('-100000'), isNull);
      expect(parseVndInput('12.5'), isNull);
      expect(parseVndInput('abc'), isNull);
    });

    test('parseDecimalInput handles dot and comma separators safely', () {
      expect(parseDecimalInput('2.5'), 2.5);
      expect(parseDecimalInput('2,5'), 2.5);
      expect(parseDecimalInput(' 10 '), 10.0);
      expect(parseDecimalInput(''), isNull);
      expect(parseDecimalInput('NaN'), isNull);
      expect(parseDecimalInput('abc'), isNull);
    });
  });

  group('estimateInstantRouteFare (distance-to-price)', () {
    const pickup = GeoPoint(latitude: 10.7725, longitude: 106.6980);
    const stop = GeoPoint(latitude: 10.7850, longitude: 106.7100);
    const dropoff = GeoPoint(latitude: 10.7950, longitude: 106.7218);

    test(
      'matches SQL geodesic * 1.3 multi-leg formula & volumetric weight',
      () {
        final expectedMeters =
            (GeoMath.distanceMeters(pickup, stop) * 1.3).ceil() +
            (GeoMath.distanceMeters(stop, dropoff) * 1.3).ceil();

        final est = estimateInstantRouteFare(
          pickup: pickup,
          dropoff: dropoff,
          extraStops: const [stop],
          vehicle: VehicleClass.van,
          serviceType: 'truck',
          weightKg: 4.0,
          lengthCm: 50,
          widthCm: 40,
          heightCm: 30,
          declaredValue: 1000000,
          isRoundTrip: true,
          preferEv: true,
          greenFund: true,
          useCoins: true,
          availableCoins: 100000,
        );

        expect(est.distanceMeters, expectedMeters);
        expect(est.legCount, 2);
        expect(est.usesRoadOverride, isFalse);
        expect(est.volumetricWeightKg, 12.0);
        expect(est.effectiveWeightKg, 12.0);

        final km = expectedMeters / 1000.0;
        final extraKm = (km - 2).ceil();
        final expectedDistFee = (extraKm > 0 ? extraKm : 0) * 15000;
        final expectedVehicleFee = 60000 + (extraKm > 0 ? extraKm : 0) * 3000;
        final expectedRoundTrip = ((80000 + expectedDistFee) * 0.60).round();

        expect(est.baseFee, 80000);
        expect(est.distanceFee, expectedDistFee);
        expect(est.weightFee, 0);
        expect(est.vehicleFee, expectedVehicleFee);
        expect(est.stopFee, 5000);
        expect(est.roundTripFee, expectedRoundTrip);
        expect(est.insuranceFee, 5000);
        expect(est.greenFee, 1000);

        final expectedTotal =
            80000 +
            expectedDistFee +
            expectedVehicleFee +
            5000 +
            expectedRoundTrip +
            5000 +
            1000;
        expect(est.shippingFee, expectedTotal);
        expect(est.maxCoinDiscount, (expectedTotal * 0.20).floor());
        expect(est.coinDiscount, est.maxCoinDiscount);
        expect(est.payableFee, expectedTotal - est.coinDiscount);
        expect(est.estimatedCo2SavedGrams, (km * 48.0).round());
        expect(est.validationWarning, isNull);
      },
    );

    test('supports road override and reports range/weight warnings', () {
      final roadEst = estimateInstantRouteFare(
        pickup: pickup,
        dropoff: dropoff,
        vehicle: VehicleClass.evScooter,
        serviceType: 'standard',
        weightKg: 35,
        roadDistanceMetersOverride: 6200,
      );
      expect(roadEst.distanceMeters, 6200);
      expect(roadEst.usesRoadOverride, isTrue);
      expect(roadEst.billableExtraKm, 5);
      expect(roadEst.distanceFee, 25000);
      expect(roadEst.billableExtraKg, 30);
      expect(roadEst.weightFee, 90000);
      expect(roadEst.estimatedCo2SavedGrams, (6.2 * 48.0).round());
      expect(roadEst.validationWarning, contains('vượt tải 30 kg'));

      final farEst = estimateInstantRouteFare(
        pickup: pickup,
        dropoff: dropoff,
        vehicle: VehicleClass.motorbike,
        serviceType: 'same_day_2h',
        weightKg: 2,
        roadDistanceMetersOverride: 55000,
      );
      expect(farEst.validationWarning, contains('bán kính 50 km'));
    });
  });

  group('buildBusinessCodAdvice', () {
    test('suggests product+ship when declared value & sender_cash are set', () {
      final advice = buildBusinessCodAdvice(
        segment: BusinessCodSegment.retail,
        currentCod: 535000,
        estimatedShippingFee: 35000,
        paymentMethod: 'sender_cash',
        declaredValue: 500000,
      );

      expect(advice.recipientPaysTotal, 535000);
      expect(advice.businessNetReceive, 500000);
      expect(advice.riskLevel, CodRiskLevel.low);
      expect(
        advice.suggestions.map((s) => s.amount),
        containsAll([0, 500000, 535000]),
      );
      expect(
        advice.suggestions.firstWhere((s) => s.amount == 535000).recommended,
        isTrue,
      );
    });

    test('calculates recipient_cash settlement and flags high-COD risk', () {
      final advice = buildBusinessCodAdvice(
        segment: BusinessCodSegment.b2bWholesale,
        currentCod: 6000000,
        estimatedShippingFee: 80000,
        paymentMethod: 'recipient_cash',
        declaredValue: 0,
        requireOtp: false,
      );

      expect(advice.recipientPaysTotal, 6080000);
      expect(advice.businessNetReceive, 6000000);
      expect(advice.riskLevel, CodRiskLevel.high);
      expect(advice.shouldSuggestOtp, isTrue);
      expect(advice.shouldSuggestInsurance, isTrue);
      expect(advice.advisoryNote, contains('OTP 6 số'));
    });

    test('warns when sender pays freight higher than COD amount', () {
      final advice = buildBusinessCodAdvice(
        segment: BusinessCodSegment.fnb,
        currentCod: 20000,
        estimatedShippingFee: 30000,
        paymentMethod: 'sender_cash',
      );
      expect(advice.businessNetReceive, -10000);
      expect(advice.advisoryNote, contains('thấp hơn cước vận chuyển'));
    });
  });

  for (final width in [360.0, 1440.0]) {
    testWidgets(
      'CloudOrderForm computes live fare from map route and applies enterprise COD advisor at $width',
      (tester) async {
        tester.view.physicalSize = Size(width, 2200);
        tester.view.devicePixelRatio = 1;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final api = CloudFixture();
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.lightTheme,
            home: CloudOrderForm(service: api, merchants: const []),
          ),
        );
        await tester.pumpAndSettle();

        expect(
          find.byKey(const ValueKey('order-form-instant-fare-hint')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey('order-form-instant-fare-card')),
          findsNothing,
        );
        expect(
          find.byKey(const ValueKey('order-form-business-cod-advisor')),
          findsOneWidget,
        );

        // Pin [A] and [B] directly on the map -> instant fare appears live.
        final map = tester.widget<Map3dPerspectiveWidget>(
          find.byKey(const ValueKey('cloud-order-google-map')),
        );
        map.onTapGeoPoint!(
          const GeoPoint(latitude: 10.7725, longitude: 106.698),
        );
        await tester.pumpAndSettle();
        tester
            .widget<Map3dPerspectiveWidget>(
              find.byKey(const ValueKey('cloud-order-google-map')),
            )
            .onTapGeoPoint!(
          const GeoPoint(latitude: 10.795, longitude: 106.7218),
        );
        await tester.pumpAndSettle();

        expect(
          find.byKey(const ValueKey('order-form-instant-fare-card')),
          findsOneWidget,
        );
        expect(find.textContaining('km'), findsWidgets);

        final expectedMotorbike = estimateInstantRouteFare(
          pickup: const GeoPoint(latitude: 10.7725, longitude: 106.698),
          dropoff: const GeoPoint(latitude: 10.795, longitude: 106.7218),
          vehicle: VehicleClass.motorbike,
          serviceType: 'standard',
          weightKg: 1.0,
        );
        expect(
          find.text(CurrencyFormatter.formatVnd(expectedMotorbike.payableFee)),
          findsWidgets,
        );

        // Switch to Van -> instant fare updates live.
        await tester.ensureVisible(find.byKey(const ValueKey('vehicle-van')));
        await tester.tap(find.byKey(const ValueKey('vehicle-van')));
        await tester.pumpAndSettle();
        expect(find.textContaining('Phụ phí Van'), findsOneWidget);

        // Switch back to Motorbike so default weight 1 kg fits motorbike.
        await tester.ensureVisible(
          find.byKey(const ValueKey('vehicle-motorbike')),
        );
        await tester.tap(find.byKey(const ValueKey('vehicle-motorbike')));
        await tester.pumpAndSettle();

        // Switch business COD segment -> tap 2.000.000 chip -> triggers OTP & insurance helpers.
        await tester.ensureVisible(
          find.byKey(const ValueKey('cod-segment-b2bWholesale')),
        );
        await tester.tap(
          find.byKey(const ValueKey('cod-segment-b2bWholesale')),
        );
        await tester.pumpAndSettle();

        await tester.ensureVisible(
          find.byKey(const ValueKey('cod-suggest-2000000')),
        );
        await tester.tap(find.byKey(const ValueKey('cod-suggest-2000000')));
        await tester.pumpAndSettle();

        final codField = tester.widget<TextFormField>(
          find.widgetWithText(TextFormField, 'Tiền thu hộ'),
        );
        expect(codField.controller!.text, '2000000');

        await tester.ensureVisible(
          find.byKey(const ValueKey('cod-advisor-enable-otp')),
        );
        await tester.tap(find.byKey(const ValueKey('cod-advisor-enable-otp')));
        await tester.pumpAndSettle();

        await tester.ensureVisible(
          find.byKey(const ValueKey('cod-advisor-sync-declared')),
        );
        await tester.tap(
          find.byKey(const ValueKey('cod-advisor-sync-declared')),
        );
        await tester.pumpAndSettle();

        // Verify formatted VND COD input ('500.000') validates and parses cleanly.
        for (final entry in {
          'Địa chỉ lấy hàng': 'Chợ Bến Thành',
          'Địa chỉ giao hàng': 'Landmark 81',
          'Tên người nhận': 'Công ty ABC',
          'Số điện thoại người nhận': '0912345678',
          'Hàng hóa': 'Hộp linh kiện',
          'Khối lượng': '2,5',
          'Tiền thu hộ': '500.000',
        }.entries) {
          final f = find.widgetWithText(TextFormField, entry.key);
          await tester.ensureVisible(f);
          await tester.enterText(f, entry.value);
        }
        await tester.testTextInput.receiveAction(TextInputAction.done);
        await tester.pumpAndSettle();

        await tester.ensureVisible(
          find.widgetWithText(FilledButton, 'Lấy báo giá'),
        );
        await tester.tap(find.widgetWithText(FilledButton, 'Lấy báo giá'));
        await tester.pumpAndSettle();

        final quoteBody =
            api.calls.lastWhere((c) => c['path'] == 'quote')['body']
                as Map<String, dynamic>;
        expect(quoteBody['cod_amount'], 500000);
        expect(quoteBody['weight_kg'], 2.5);
        expect(quoteBody['require_otp'], isTrue);
        expect(quoteBody['declared_value'], 2000000);

        // Over-limit COD still fails validation cleanly.
        final codFinder = find.widgetWithText(TextFormField, 'Tiền thu hộ');
        await tester.ensureVisible(codFinder);
        await tester.enterText(codFinder, '25000000');
        await tester.pumpAndSettle();
        await tester.ensureVisible(
          find.widgetWithText(FilledButton, 'Lấy báo giá'),
        );
        await tester.tap(find.widgetWithText(FilledButton, 'Lấy báo giá'));
        await tester.pumpAndSettle();
        expect(find.text('COD từ 0 đến 20.000.000 đồng'), findsOneWidget);

        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
        await api.changes.close();
      },
    );
  }
}
