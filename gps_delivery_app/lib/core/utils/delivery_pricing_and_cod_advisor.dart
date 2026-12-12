import 'dart:math' as math;

import '../../domain/entities/geo_point.dart';
import '../../domain/entities/vehicle_class.dart';
import 'geo_math.dart';

/// Maximum COD amount accepted by both client form validation and backend SQL.
const int maxEnterpriseCodVnd = 20000000;

/// Maximum declared insurance value accepted by backend SQL.
const int maxDeclaredValueVnd = 30000000;

final RegExp _plainDigitsPattern = RegExp(r'^\d+$');
final RegExp _groupedVndPattern = RegExp(r'^\d{1,3}([.,]\d{3})+$');

/// Parses Vietnamese đồng integer input (e.g. `500000`, `500.000`, `500,000 đ`).
///
/// Rejects negative values, non-numeric characters, and malformed decimals
/// such as `12.5`.
int? parseVndInput(String raw) {
  var normalized = raw.trim();
  if (normalized.isEmpty) return null;
  normalized = normalized.replaceAll(RegExp(r'[\sđ₫]+$'), '').trim();
  if (normalized.isEmpty) return null;
  if (_plainDigitsPattern.hasMatch(normalized)) {
    return int.tryParse(normalized);
  }
  if (_groupedVndPattern.hasMatch(normalized)) {
    return int.tryParse(normalized.replaceAll(RegExp(r'[.,]'), ''));
  }
  return null;
}

/// Parses decimal input accepting either `.` or `,` as the decimal separator.
double? parseDecimalInput(String raw) {
  final normalized = raw.trim().replaceAll(',', '.');
  if (normalized.isEmpty) return null;
  final parsed = double.tryParse(normalized);
  if (parsed == null || !parsed.isFinite) return null;
  return parsed;
}

const _tierPricingSpec =
    <String, ({int base, int perKm, int freeKm, int freeKg, int extraKg})>{
      'standard': (
        base: 25000,
        perKm: 5000,
        freeKm: 2,
        freeKg: 5,
        extraKg: 3000,
      ),
      'express': (
        base: 35000,
        perKm: 6000,
        freeKm: 2,
        freeKg: 5,
        extraKg: 3500,
      ),
      'saving': (base: 18000, perKm: 4000, freeKm: 2, freeKg: 5, extraKg: 2500),
      'same_day_2h': (
        base: 22000,
        perKm: 4500,
        freeKm: 2,
        freeKg: 5,
        extraKg: 2500,
      ),
      'truck': (
        base: 80000,
        perKm: 15000,
        freeKm: 2,
        freeKg: 20,
        extraKg: 3000,
      ),
    };

const _tierTravelProfile = <String, ({double kmPerHour, int handlingMinutes})>{
  'express': (kmPerHour: 28.0, handlingMinutes: 8),
  'standard': (kmPerHour: 24.0, handlingMinutes: 10),
  'same_day_2h': (kmPerHour: 22.0, handlingMinutes: 12),
  'saving': (kmPerHour: 20.0, handlingMinutes: 15),
  'truck': (kmPerHour: 22.0, handlingMinutes: 15),
};

/// Real-time route distance and transparent fare breakdown matching
/// `delivery_cloud_quote` formulas.
class InstantRouteFareEstimate {
  const InstantRouteFareEstimate({
    required this.distanceMeters,
    required this.distanceKm,
    required this.legCount,
    required this.usesRoadOverride,
    required this.effectiveWeightKg,
    required this.volumetricWeightKg,
    required this.baseFee,
    required this.freeKm,
    required this.perKm,
    required this.billableExtraKm,
    required this.distanceFee,
    required this.freeKg,
    required this.extraKgRate,
    required this.billableExtraKg,
    required this.weightFee,
    required this.vehicleFee,
    required this.stopFee,
    required this.roundTripFee,
    required this.insuranceFee,
    required this.greenFee,
    required this.shippingFee,
    required this.maxCoinDiscount,
    required this.coinDiscount,
    required this.payableFee,
    required this.estimatedMinutes,
    required this.estimatedCo2SavedGrams,
    this.validationWarning,
  });

  final int distanceMeters;
  final double distanceKm;
  final int legCount;
  final bool usesRoadOverride;
  final double effectiveWeightKg;
  final double volumetricWeightKg;
  final int baseFee;
  final int freeKm;
  final int perKm;
  final int billableExtraKm;
  final int distanceFee;
  final int freeKg;
  final int extraKgRate;
  final int billableExtraKg;
  final int weightFee;
  final int vehicleFee;
  final int stopFee;
  final int roundTripFee;
  final int insuranceFee;
  final int greenFee;
  final int shippingFee;
  final int maxCoinDiscount;
  final int coinDiscount;
  final int payableFee;
  final int estimatedMinutes;
  final int estimatedCo2SavedGrams;
  final String? validationWarning;
}

/// Computes instant multi-leg road distance and itemized fare from pinned
/// coordinates, package measurements, vehicle class, and order add-ons.
InstantRouteFareEstimate estimateInstantRouteFare({
  required GeoPoint pickup,
  required GeoPoint dropoff,
  List<GeoPoint> extraStops = const [],
  required VehicleClass vehicle,
  required String serviceType,
  required double weightKg,
  double lengthCm = 0,
  double widthCm = 0,
  double heightCm = 0,
  int declaredValue = 0,
  bool isRoundTrip = false,
  bool preferEv = false,
  bool greenFund = false,
  bool useCoins = false,
  int availableCoins = 0,
  int? roadDistanceMetersOverride,
}) {
  final waypoints = <GeoPoint>[pickup, ...extraStops, dropoff];
  var legMetersSum = 0;
  for (var i = 0; i < waypoints.length - 1; i++) {
    final rawMeters = GeoMath.distanceMeters(waypoints[i], waypoints[i + 1]);
    final legMeters = (rawMeters * 1.3).ceil();
    legMetersSum += legMeters;
  }

  final usesRoadOverride =
      roadDistanceMetersOverride != null && roadDistanceMetersOverride > 0;
  final distanceMeters = usesRoadOverride
      ? roadDistanceMetersOverride
      : math.max(1, legMetersSum);
  final distanceKm = distanceMeters / 1000.0;

  final safeLength = (lengthCm.isFinite && lengthCm > 0) ? lengthCm : 0.0;
  final safeWidth = (widthCm.isFinite && widthCm > 0) ? widthCm : 0.0;
  final safeHeight = (heightCm.isFinite && heightCm > 0) ? heightCm : 0.0;
  final volumetricWeightKg = (safeLength > 0 && safeWidth > 0 && safeHeight > 0)
      ? (((safeLength * safeWidth * safeHeight) / 5000.0) * 100).round() / 100.0
      : 0.0;
  final safeWeightKg = (weightKg.isFinite && weightKg > 0) ? weightKg : 1.0;
  final effectiveWeightKg = math.max(safeWeightKg, volumetricWeightKg);

  final resolvedTier = _tierPricingSpec.containsKey(serviceType)
      ? serviceType
      : (vehicle.heavy ? 'truck' : 'standard');
  final spec = _tierPricingSpec[resolvedTier]!;

  final billableExtraKm = math.max(0, (distanceKm - spec.freeKm).ceil());
  final distanceFee = billableExtraKm * spec.perKm;
  final billableExtraKg = math.max(0, (effectiveWeightKg - spec.freeKg).ceil());
  final weightFee = billableExtraKg * spec.extraKg;
  final vehicleFee = vehicle.estimateFee(distanceKm);
  final stopFee = extraStops.length * 5000;
  final roundTripFee = isRoundTrip
      ? ((spec.base + distanceFee) * 0.60).round()
      : 0;
  final safeDeclared = declaredValue.clamp(0, maxDeclaredValueVnd);
  final insuranceFee = safeDeclared > 0
      ? (safeDeclared * 0.005).round().clamp(2000, 150000)
      : 0;
  final greenFee = greenFund ? 1000 : 0;

  final shippingFee =
      spec.base +
      distanceFee +
      weightFee +
      vehicleFee +
      stopFee +
      roundTripFee +
      insuranceFee +
      greenFee;

  final safeWalletCoins = math.max(0, availableCoins);
  final maxCoinDiscount = math.min(
    safeWalletCoins,
    math.min((shippingFee * 0.20).floor(), math.max(0, shippingFee - 1000)),
  );
  final coinDiscount = useCoins ? maxCoinDiscount : 0;
  final payableFee = math.max(0, shippingFee - coinDiscount);

  final profile = _tierTravelProfile[resolvedTier]!;
  final rawMinutes =
      (distanceKm / profile.kmPerHour) * 60.0 +
      profile.handlingMinutes +
      extraStops.length * 5;
  final estimatedMinutes = (isRoundTrip ? rawMinutes * 1.8 : rawMinutes)
      .round()
      .clamp(10, 600);

  final isEv = preferEv || vehicle == VehicleClass.evScooter;
  final estimatedCo2SavedGrams = isEv ? (distanceKm * 48.0).round() : 0;

  String? warning;
  if (distanceMeters > 200000) {
    warning = 'Quãng đường vượt phạm vi giao hàng tối đa 200 km.';
  } else if (resolvedTier == 'same_day_2h' && distanceMeters > 50000) {
    warning = 'Giao nhanh 2H chỉ áp dụng trong bán kính 50 km nội thành.';
  } else if (effectiveWeightKg > vehicle.maxKg) {
    final formattedKg = effectiveWeightKg.toStringAsFixed(
      effectiveWeightKg % 1 == 0 ? 0 : 1,
    );
    warning =
        'Khối lượng quy đổi $formattedKg kg vượt tải ${vehicle.maxKg} kg của ${vehicle.label}.';
  }

  return InstantRouteFareEstimate(
    distanceMeters: distanceMeters,
    distanceKm: distanceKm,
    legCount: waypoints.length - 1,
    usesRoadOverride: usesRoadOverride,
    effectiveWeightKg: effectiveWeightKg,
    volumetricWeightKg: volumetricWeightKg,
    baseFee: spec.base,
    freeKm: spec.freeKm,
    perKm: spec.perKm,
    billableExtraKm: billableExtraKm,
    distanceFee: distanceFee,
    freeKg: spec.freeKg,
    extraKgRate: spec.extraKg,
    billableExtraKg: billableExtraKg,
    weightFee: weightFee,
    vehicleFee: vehicleFee,
    stopFee: stopFee,
    roundTripFee: roundTripFee,
    insuranceFee: insuranceFee,
    greenFee: greenFee,
    shippingFee: shippingFee,
    maxCoinDiscount: maxCoinDiscount,
    coinDiscount: coinDiscount,
    payableFee: payableFee,
    estimatedMinutes: estimatedMinutes,
    estimatedCo2SavedGrams: estimatedCo2SavedGrams,
    validationWarning: warning,
  );
}

/// Enterprise merchant profile used to tailor COD price suggestions.
enum BusinessCodSegment {
  retail('Shop lẻ'),
  fnb('F&B'),
  b2bWholesale('B2B / Sỉ'),
  electronics('Giá trị cao');

  const BusinessCodSegment(this.label);

  final String label;
}

/// Risk tier for an enterprise COD order.
enum CodRiskLevel { low, medium, high }

/// Single 1-tap enterprise COD pricing preset.
class BusinessCodSuggestion {
  const BusinessCodSuggestion({
    required this.amount,
    required this.label,
    required this.subtitle,
    this.recommended = false,
  });

  final int amount;
  final String label;
  final String subtitle;
  final bool recommended;
}

/// Full enterprise COD pricing advice, reconciliation preview, and risk checks.
class BusinessCodAdvice {
  const BusinessCodAdvice({
    required this.segment,
    required this.currentCod,
    required this.estimatedShippingFee,
    required this.recipientPaysTotal,
    required this.businessNetReceive,
    required this.shippingToCodRatioPercent,
    required this.riskLevel,
    required this.advisoryNote,
    required this.shouldSuggestOtp,
    required this.shouldSuggestInsurance,
    required this.suggestions,
  });

  final BusinessCodSegment segment;
  final int currentCod;
  final int estimatedShippingFee;
  final int recipientPaysTotal;
  final int businessNetReceive;
  final double? shippingToCodRatioPercent;
  final CodRiskLevel riskLevel;
  final String advisoryNote;
  final bool shouldSuggestOtp;
  final bool shouldSuggestInsurance;
  final List<BusinessCodSuggestion> suggestions;
}

int _roundUpTo50k(int amount) {
  if (amount <= 0) return 0;
  return ((amount + 49999) ~/ 50000) * 50000;
}

/// Computes enterprise COD quick suggestions, net settlement cashflow, and risk
/// guidance for the given route fee, payment method, and segment.
BusinessCodAdvice buildBusinessCodAdvice({
  required BusinessCodSegment segment,
  required int currentCod,
  required int estimatedShippingFee,
  required String paymentMethod,
  int declaredValue = 0,
  double weightKg = 1.0,
  VehicleClass vehicle = VehicleClass.motorbike,
  bool requireOtp = false,
}) {
  final safeCod = currentCod.clamp(0, maxEnterpriseCodVnd);
  final safeFee = math.max(0, estimatedShippingFee);
  final safeDeclared = declaredValue.clamp(0, maxDeclaredValueVnd);

  final suggestions = <BusinessCodSuggestion>[];
  final seenAmounts = <int>{};

  void addSuggestion(BusinessCodSuggestion item) {
    final clampedAmount = item.amount.clamp(0, maxEnterpriseCodVnd);
    if (!seenAmounts.add(clampedAmount)) return;
    suggestions.add(
      BusinessCodSuggestion(
        amount: clampedAmount,
        label: item.label,
        subtitle: item.subtitle,
        recommended: item.recommended,
      ),
    );
  }

  addSuggestion(
    const BusinessCodSuggestion(
      amount: 0,
      label: 'Không COD',
      subtitle: 'Khách đã chuyển khoản',
    ),
  );

  if (safeDeclared > 0) {
    final cappedDeclared = math.min(maxEnterpriseCodVnd, safeDeclared);
    addSuggestion(
      BusinessCodSuggestion(
        amount: cappedDeclared,
        label: 'Bằng khai giá',
        subtitle: 'Thu đúng tiền hàng',
        recommended: paymentMethod == 'recipient_cash',
      ),
    );
    if (paymentMethod != 'recipient_cash' &&
        safeFee > 0 &&
        safeDeclared + safeFee <= maxEnterpriseCodVnd) {
      addSuggestion(
        BusinessCodSuggestion(
          amount: safeDeclared + safeFee,
          label: 'Hàng + ship',
          subtitle: 'Gộp phí ship vào COD',
          recommended: true,
        ),
      );
    }
  } else if (safeFee > 0) {
    final segmentFloor = switch (segment) {
      BusinessCodSegment.fnb => 100000,
      BusinessCodSegment.retail => 200000,
      BusinessCodSegment.b2bWholesale => 1000000,
      BusinessCodSegment.electronics => 1500000,
    };
    final weightFloor = (weightKg.isFinite && weightKg > 20) || vehicle.heavy
        ? 500000
        : 0;
    final optimalCod = math
        .max(math.max(segmentFloor, weightFloor), _roundUpTo50k(safeFee * 10))
        .clamp(0, maxEnterpriseCodVnd);
    addSuggestion(
      BusinessCodSuggestion(
        amount: optimalCod,
        label: 'Tối ưu cước ≤10%',
        subtitle: 'Cân bằng cước/đơn',
        recommended: true,
      ),
    );
  }

  final segmentPresets = switch (segment) {
    BusinessCodSegment.retail => const [150000, 300000, 500000, 1000000],
    BusinessCodSegment.fnb => const [80000, 150000, 250000, 500000],
    BusinessCodSegment.b2bWholesale => const [
      1000000,
      2000000,
      5000000,
      10000000,
    ],
    BusinessCodSegment.electronics => const [
      1500000,
      3000000,
      5000000,
      10000000,
    ],
  };

  for (final preset in segmentPresets) {
    addSuggestion(
      BusinessCodSuggestion(
        amount: preset,
        label: segment.label,
        subtitle: 'Mức ${segment.label} phổ biến',
      ),
    );
  }

  final recipientPaysTotal = paymentMethod == 'recipient_cash'
      ? safeCod + safeFee
      : safeCod;
  final businessNetReceive = paymentMethod == 'recipient_cash'
      ? safeCod
      : safeCod - safeFee;
  final double? shippingToCodRatioPercent = (safeCod > 0 && safeFee > 0)
      ? (safeFee / safeCod) * 100.0
      : null;

  final riskLevel = safeCod >= 5000000
      ? CodRiskLevel.high
      : safeCod >= 2000000
      ? CodRiskLevel.medium
      : CodRiskLevel.low;

  final shouldSuggestOtp = safeCod >= 2000000 && !requireOtp;
  final shouldSuggestInsurance = safeCod >= 2000000 && safeDeclared <= 0;

  String advisoryNote;
  if (safeCod > 0 &&
      paymentMethod != 'recipient_cash' &&
      businessNetReceive < 0) {
    advisoryNote = 'Tiền thu hộ thấp hơn cước vận chuyển — doanh nghiệp đang bù lỗ cước, nên tăng COD gồm phí ship hoặc chuyển người nhận trả phí.';
  } else if (shippingToCodRatioPercent != null &&
      shippingToCodRatioPercent > 25.0) {
    advisoryNote =
        'Cước ship chiếm ${shippingToCodRatioPercent.toStringAsFixed(0)}% tiền thu hộ — doanh nghiệp nên gộp đơn hoặc chuyển người nhận trả cước.';
  } else if (riskLevel == CodRiskLevel.high) {
    advisoryNote = 'Đơn COD giá trị cao (≥ 5 triệu) — khuyến nghị bật OTP 6 số và khai giá bảo hiểm để bảo vệ dòng tiền doanh nghiệp.';
  } else if (riskLevel == CodRiskLevel.medium) {
    advisoryNote = 'Đơn COD trung bình-cao (≥ 2 triệu) — nên bật OTP 6 số hoặc khai giá bảo hiểm trước khi điều phối.';
  } else if (safeCod == 0) {
    advisoryNote = 'Đơn không thu hộ (0 đ) giúp giao nhanh và đối soát dòng tiền tức thì cho doanh nghiệp.';
  } else {
    advisoryNote =
        'Tỷ lệ cước trên COD hợp lý cho ${segment.label} (${vehicle.shortLabel}).';
  }

  return BusinessCodAdvice(
    segment: segment,
    currentCod: safeCod,
    estimatedShippingFee: safeFee,
    recipientPaysTotal: recipientPaysTotal,
    businessNetReceive: businessNetReceive,
    shippingToCodRatioPercent: shippingToCodRatioPercent,
    riskLevel: riskLevel,
    advisoryNote: advisoryNote,
    shouldSuggestOtp: shouldSuggestOtp,
    shouldSuggestInsurance: shouldSuggestInsurance,
    suggestions: suggestions,
  );
}
