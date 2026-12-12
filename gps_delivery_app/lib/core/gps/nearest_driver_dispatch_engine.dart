import 'dart:math' as math;

import '../../domain/entities/geo_point.dart';
import '../../domain/entities/vehicle_class.dart';
import '../utils/delivery_pricing_and_cod_advisor.dart';
import '../utils/geo_math.dart';

/// Concentric priority rings used when matching nearest online drivers first.
enum DispatchPriorityRing {
  tier1Immediate('Ưu tiên Cấp 1 (≤1,5 km)', 1500, 0),
  tier2Near('Ưu tiên Cấp 2 (1,5–3,5 km)', 3500, 15),
  tier3Suburban('Ưu tiên Cấp 3 (3,5–8 km)', 8000, 30),
  tier4Extended('Mở rộng (>8 km)', 200000, 45);

  const DispatchPriorityRing(
    this.shortLabel,
    this.maxMeters,
    this.unlockAfterSeconds,
  );

  final String shortLabel;
  final int maxMeters;
  final int unlockAfterSeconds;

  static DispatchPriorityRing fromMeters(int meters) {
    if (meters <= tier1Immediate.maxMeters) return tier1Immediate;
    if (meters <= tier2Near.maxMeters) return tier2Near;
    if (meters <= tier3Suburban.maxMeters) return tier3Suburban;
    return tier4Extended;
  }
}

/// How shipping fee and COD are collected and reconciled between sender,
/// recipient, driver, and GHST wallet.
enum FreightChargeMode {
  prepaidOnline(
    label: 'Phí trả trước · Đã thanh toán Online',
    shortLabel: 'Phí trả trước (Online)',
    isPrepaid: true,
  ),
  prepaidSenderCash(
    label: 'Phí trả trước · Thu người gửi [A]',
    shortLabel: 'Phí trả trước ([A])',
    isPrepaid: true,
  ),
  postpaidRecipientCash(
    label: 'Phí trả sau · Thu người nhận [B]',
    shortLabel: 'Phí trả sau ([B])',
    isPrepaid: false,
  );

  const FreightChargeMode({
    required this.label,
    required this.shortLabel,
    required this.isPrepaid,
  });

  final String label;
  final String shortLabel;
  final bool isPrepaid;
}

/// Complete cashflow breakdown for an order covering prepaid/postpaid freight
/// and COD settlement at pickup [A] and dropoff [B].
class DriverOrderFinancialBreakdown {
  const DriverOrderFinancialBreakdown({
    required this.freightMode,
    required this.grossShippingFee,
    required this.coinDiscount,
    required this.payableShippingFee,
    required this.codAmount,
    required this.driverNetEarningVnd,
    required this.platformCommissionVnd,
    required this.collectAtPickupVnd,
    required this.collectAtDropoffVnd,
    required this.totalCashDriverCollectsVnd,
    required this.remitCodVnd,
    required this.walletSettlementDeltaVnd,
  });

  final FreightChargeMode freightMode;
  final int grossShippingFee;
  final int coinDiscount;
  final int payableShippingFee;
  final int codAmount;
  final int driverNetEarningVnd;
  final int platformCommissionVnd;
  final int collectAtPickupVnd;
  final int collectAtDropoffVnd;
  final int totalCashDriverCollectsVnd;
  final int remitCodVnd;
  final int walletSettlementDeltaVnd;
}

/// Computes prepaid/postpaid freight mode, pickup/dropoff cash collection, and
/// driver wallet net settlement delta for an [order] map.
DriverOrderFinancialBreakdown analyzeDriverOrderFinancials(
  Map<String, dynamic> order,
) {
  final details = order['details'] is Map
      ? Map<String, dynamic>.from(order['details'] as Map)
      : const <String, dynamic>{};

  final paymentStatus = '${order['payment_status'] ?? 'UNPAID'}';
  final cashCollectedFee = (order['cash_collected_fee'] as num? ?? 0).toInt();
  final rawMethod =
      '${details['payment_method'] ?? order['payment_method'] ?? 'sender_cash'}';

  final FreightChargeMode freightMode;
  if ((paymentStatus == 'PAID' && cashCollectedFee <= 0) ||
      rawMethod == 'sender_bank_qr') {
    freightMode = FreightChargeMode.prepaidOnline;
  } else if (rawMethod == 'recipient_cash') {
    freightMode = FreightChargeMode.postpaidRecipientCash;
  } else {
    freightMode = FreightChargeMode.prepaidSenderCash;
  }

  final grossShippingFee = (order['shipping_fee'] as num? ?? 0).round().clamp(
    0,
    100000000,
  );
  final coinDiscount = (order['coin_discount'] as num? ?? 0).round().clamp(
    0,
    grossShippingFee,
  );
  final rawPayable = order['payable_fee'] ?? (grossShippingFee - coinDiscount);
  final payableShippingFee = (rawPayable as num? ?? 0).round().clamp(
    0,
    100000000,
  );
  final codAmount = (order['cod_amount'] as num? ?? 0).round().clamp(
    0,
    maxEnterpriseCodVnd,
  );
  final driverNetEarningVnd =
      (order['estimated_earning'] as num?)?.round() ??
      (grossShippingFee * 0.80).round();
  final platformCommissionVnd = math.max(
    0,
    grossShippingFee - driverNetEarningVnd,
  );

  final collectAtPickupVnd = freightMode == FreightChargeMode.prepaidSenderCash
      ? payableShippingFee
      : 0;
  final collectAtDropoffVnd =
      freightMode == FreightChargeMode.postpaidRecipientCash
      ? (payableShippingFee + codAmount)
      : codAmount;
  final totalCashDriverCollectsVnd = collectAtPickupVnd + collectAtDropoffVnd;
  final remitCodVnd = codAmount;
  final walletSettlementDeltaVnd =
      freightMode == FreightChargeMode.prepaidOnline
      ? driverNetEarningVnd
      : (driverNetEarningVnd - payableShippingFee);

  return DriverOrderFinancialBreakdown(
    freightMode: freightMode,
    grossShippingFee: grossShippingFee,
    coinDiscount: coinDiscount,
    payableShippingFee: payableShippingFee,
    codAmount: codAmount,
    driverNetEarningVnd: driverNetEarningVnd,
    platformCommissionVnd: platformCommissionVnd,
    collectAtPickupVnd: collectAtPickupVnd,
    collectAtDropoffVnd: collectAtDropoffVnd,
    totalCashDriverCollectsVnd: totalCashDriverCollectsVnd,
    remitCodVnd: remitCodVnd,
    walletSettlementDeltaVnd: walletSettlementDeltaVnd,
  );
}

/// Evaluation of a waiting order relative to a specific driver's location,
/// vehicle class, heading, and current workload.
class DriverOrderDispatchEvaluation {
  const DriverOrderDispatchEvaluation({
    required this.order,
    required this.hasPickupCoordinates,
    required this.pickupDistanceMeters,
    required this.pickupEtaMinutes,
    required this.ring,
    required this.priorityScore,
    required this.vehicleCompatible,
    required this.priorityWaitRemainingSeconds,
    required this.financials,
  });

  final Map<String, dynamic> order;
  final bool hasPickupCoordinates;
  final int pickupDistanceMeters;
  final int pickupEtaMinutes;
  final DispatchPriorityRing ring;
  final double priorityScore;
  final bool vehicleCompatible;
  final int priorityWaitRemainingSeconds;
  final DriverOrderFinancialBreakdown financials;
}

GeoPoint? _parseGeo(Object? rawLat, Object? rawLng) {
  final lat = rawLat is num
      ? rawLat.toDouble()
      : double.tryParse('${rawLat ?? ''}');
  final lng = rawLng is num
      ? rawLng.toDouble()
      : double.tryParse('${rawLng ?? ''}');
  if (lat == null ||
      lng == null ||
      !lat.isFinite ||
      !lng.isFinite ||
      lat.abs() > 90 ||
      lng.abs() > 180) {
    return null;
  }
  return GeoPoint(latitude: lat, longitude: lng);
}

GeoPoint? extractOrderPickupPoint(Map<String, dynamic> order) {
  final details = order['details'] is Map
      ? order['details'] as Map
      : const <String, dynamic>{};
  return _parseGeo(details['pickup_lat'], details['pickup_lng']) ??
      _parseGeo(details['approx_pickup_lat'], details['approx_pickup_lng']) ??
      _parseGeo(order['pickup_lat'], order['pickup_lng']);
}

/// Evaluates how well a queued [order] matches a nearby driver.
DriverOrderDispatchEvaluation evaluateDriverOrderDispatch({
  required Map<String, dynamic> order,
  required GeoPoint driverLocation,
  required VehicleClass driverVehicle,
  double? driverHeadingDegrees,
  int activeTripsCount = 0,
  DateTime? now,
}) {
  final details = order['details'] is Map
      ? order['details'] as Map
      : const <String, dynamic>{};
  final orderVehicle = VehicleClass.resolve(
    vehicleType: details['vehicle_type'],
    serviceType: details['service_type'] ?? order['service_type'],
    preferEv: (details['prefer_ev'] ?? order['prefer_ev']) == true,
  );
  final vehicleCompatible = driverVehicle.canServe(orderVehicle);
  final preferEv = (details['prefer_ev'] ?? order['prefer_ev']) == true;

  final pickup = extractOrderPickupPoint(order);
  final explicitMeters = (order['distance_to_pickup_meters'] as num?)?.round();
  final hasPickupCoordinates =
      pickup != null || (explicitMeters != null && explicitMeters > 0);

  final int pickupDistanceMeters;
  if (pickup != null) {
    pickupDistanceMeters = math.max(
      50,
      (GeoMath.distanceMeters(driverLocation, pickup) * 1.3).round(),
    );
  } else if (explicitMeters != null && explicitMeters > 0) {
    pickupDistanceMeters = math.max(50, explicitMeters);
  } else {
    pickupDistanceMeters = 999999;
  }

  final pickupEtaMinutes = hasPickupCoordinates
      ? math.max(2, ((pickupDistanceMeters / 1000.0) / 24.0 * 60.0).round())
      : 0;
  final ring = DispatchPriorityRing.fromMeters(pickupDistanceMeters);

  final refNow = (now ?? DateTime.now()).toUtc();
  final createdAt = DateTime.tryParse('${order['created_at'] ?? ''}')?.toUtc();
  final waitSeconds = createdAt != null
      ? math.max(0, refNow.difference(createdAt).inSeconds)
      : 60;

  final distanceScore = hasPickupCoordinates
      ? (100.0 - pickupDistanceMeters / 80.0).clamp(0.0, 100.0)
      : 0.0;
  final slaBonus = (waitSeconds / 30.0).clamp(0.0, 20.0);
  final evBonus = (preferEv && driverVehicle == VehicleClass.evScooter)
      ? 12.0
      : 0.0;
  var headingBonus = 0.0;
  if (driverHeadingDegrees != null &&
      driverHeadingDegrees.isFinite &&
      pickup != null) {
    final bearing = GeoMath.bearingDegrees(driverLocation, pickup);
    if (GeoMath.angularDifferenceDegrees(driverHeadingDegrees, bearing) <=
        45.0) {
      headingBonus = 8.0;
    }
  }
  final loadPenalty = math.max(0, activeTripsCount) * 15.0;
  final priorityScore =
      (distanceScore + slaBonus + evBonus + headingBonus - loadPenalty).clamp(
        0.0,
        140.0,
      );

  final priorityWaitRemainingSeconds = hasPickupCoordinates
      ? math.max(0, ring.unlockAfterSeconds - waitSeconds)
      : 0;

  return DriverOrderDispatchEvaluation(
    order: order,
    hasPickupCoordinates: hasPickupCoordinates,
    pickupDistanceMeters: pickupDistanceMeters,
    pickupEtaMinutes: pickupEtaMinutes,
    ring: ring,
    priorityScore: priorityScore,
    vehicleCompatible: vehicleCompatible,
    priorityWaitRemainingSeconds: priorityWaitRemainingSeconds,
    financials: analyzeDriverOrderFinancials(order),
  );
}

/// Ranks driver queue orders by compatible vehicle, pickup coordinates presence,
/// concentric priority ring, composite priority score, and shortest distance.
List<DriverOrderDispatchEvaluation> rankOrdersForDriverQueue({
  required Iterable<Map<String, dynamic>> orders,
  required GeoPoint driverLocation,
  required VehicleClass driverVehicle,
  double? driverHeadingDegrees,
  int activeTripsCount = 0,
  DateTime? now,
}) {
  final list = [
    for (final order in orders)
      evaluateDriverOrderDispatch(
        order: order,
        driverLocation: driverLocation,
        driverVehicle: driverVehicle,
        driverHeadingDegrees: driverHeadingDegrees,
        activeTripsCount: activeTripsCount,
        now: now,
      ),
  ];
  list.sort((a, b) {
    if (a.vehicleCompatible != b.vehicleCompatible) {
      return a.vehicleCompatible ? -1 : 1;
    }
    if (a.hasPickupCoordinates != b.hasPickupCoordinates) {
      return a.hasPickupCoordinates ? -1 : 1;
    }
    final ringCmp = a.ring.index.compareTo(b.ring.index);
    if (ringCmp != 0) return ringCmp;
    final scoreCmp = b.priorityScore.compareTo(a.priorityScore);
    if (scoreCmp != 0) return scoreCmp;
    return a.pickupDistanceMeters.compareTo(b.pickupDistanceMeters);
  });
  return list;
}

/// Candidate online driver profile input for dispatch ranking.
class DriverCandidateInput {
  const DriverCandidateInput({
    required this.driverId,
    required this.location,
    required this.vehicle,
    this.headingDegrees,
    this.rating = 4.8,
    this.activeTripsCount = 0,
    this.walletBalanceVnd = 0,
  });

  final String driverId;
  final GeoPoint location;
  final VehicleClass vehicle;
  final double? headingDegrees;
  final double rating;
  final int activeTripsCount;
  final int walletBalanceVnd;
}

/// Ranked candidate driver for a given order pickup point.
class RankedDriverCandidate {
  const RankedDriverCandidate({
    required this.candidate,
    required this.ring,
    required this.distanceToPickupMeters,
    required this.etaMinutes,
    required this.matchScore,
  });

  final DriverCandidateInput candidate;
  final DispatchPriorityRing ring;
  final int distanceToPickupMeters;
  final int etaMinutes;
  final double matchScore;
}

/// Ranks eligible candidate drivers for an order, prioritizing nearest ring,
/// EV/heading alignment, rating, and wallet standing.
List<RankedDriverCandidate> rankCandidateDriversForOrder({
  required Iterable<DriverCandidateInput> candidates,
  required GeoPoint pickupPoint,
  required VehicleClass orderVehicle,
  bool preferEv = false,
  int maxDistanceMeters = 8000,
}) {
  final ranked = <RankedDriverCandidate>[];
  for (final cand in candidates) {
    if (!cand.vehicle.canServe(orderVehicle)) continue;
    final distMeters = math.max(
      50,
      (GeoMath.distanceMeters(cand.location, pickupPoint) * 1.3).round(),
    );
    if (distMeters > maxDistanceMeters) continue;

    final ring = DispatchPriorityRing.fromMeters(distMeters);
    final distanceScore = (100.0 - distMeters / 80.0).clamp(0.0, 100.0);
    final ratingScore = cand.rating.clamp(0.0, 5.0) * 6.0;
    final evBonus = (preferEv && cand.vehicle == VehicleClass.evScooter)
        ? 12.0
        : 0.0;
    var headingBonus = 0.0;
    if (cand.headingDegrees != null && cand.headingDegrees!.isFinite) {
      final bearing = GeoMath.bearingDegrees(cand.location, pickupPoint);
      if (GeoMath.angularDifferenceDegrees(cand.headingDegrees!, bearing) <=
          45.0) {
        headingBonus = 8.0;
      }
    }
    final walletBonus = cand.walletBalanceVnd >= 0 ? 5.0 : -15.0;
    final loadPenalty = math.max(0, cand.activeTripsCount) * 15.0;
    final score =
        distanceScore +
        ratingScore +
        evBonus +
        headingBonus +
        walletBonus -
        loadPenalty;

    ranked.add(
      RankedDriverCandidate(
        candidate: cand,
        ring: ring,
        distanceToPickupMeters: distMeters,
        etaMinutes: math.max(2, ((distMeters / 1000.0) / 24.0 * 60.0).round()),
        matchScore: (score * 100).round() / 100.0,
      ),
    );
  }

  ranked.sort((a, b) {
    final ringCmp = a.ring.index.compareTo(b.ring.index);
    if (ringCmp != 0) return ringCmp;
    final scoreCmp = b.matchScore.compareTo(a.matchScore);
    if (scoreCmp != 0) return scoreCmp;
    return a.distanceToPickupMeters.compareTo(b.distanceToPickupMeters);
  });
  return ranked;
}
