import 'dart:convert';
import 'dart:math' as math;

import 'package:shared_preferences/shared_preferences.dart';

import '../../domain/entities/geo_point.dart';
import '../utils/geo_math.dart';
import 'stop_order_optimizer.dart';

/// Kết quả bóc tách đơn hàng tự động từ đoạn tin nhắn văn bản.
class SmartParsedOrder {
  const SmartParsedOrder({
    required this.rawText,
    this.recipientName,
    this.recipientPhone,
    this.dropoffAddress,
    this.codAmount,
    this.weightKg,
    this.packageDescription,
    this.note,
    required this.detectedFields,
  });

  final String rawText;
  final String? recipientName;
  final String? recipientPhone;
  final String? dropoffAddress;
  final double? codAmount;
  final double? weightKg;
  final String? packageDescription;
  final String? note;
  final List<String> detectedFields;

  bool get hasAnyField => detectedFields.isNotEmpty;
}

/// Bộ phân tích tin nhắn đặt đơn tiếng Việt (Smart Paste / AI Parse).
class SmartOrderPasteParser {
  const SmartOrderPasteParser._();

  static final _phoneRegex = RegExp(
    r'(?:\+?84|0)[\s.\-]*(?:[35789][\s.\-]*\d{8}|[35789]\d[\s.\-]*\d{3}[\s.\-]*\d{4}|[35789]\d{2}[\s.\-]*\d{3}[\s.\-]*\d{3})\b',
  );
  static final _loosePhoneRegex = RegExp(r'(?:\+?84|0)(?:[\d\s.\-]{8,13}\d)');
  static final _codRegex = RegExp(
    r'(?:thu\s*h[oộ]|cod|nh[aậ]n\s*ti[eề]n|thu\s*kh[aá]ch)\s*[:=\-]?\s*(\d+(?:[.,]\d+)?)\s*(tr|tri[eệ]u|k|ngh[iì]n|ng[aà]n|d|đ|vn[dđ])?',
    caseSensitive: false,
  );
  static final _standaloneMoneyRegex = RegExp(
    r'\b(\d+(?:[.,]\d+)?)\s*(tr|tri[eệ]u|k|vn[dđ]|đ)\b',
    caseSensitive: false,
  );
  static final _weightRegex = RegExp(
    r'(\d+(?:[.,]\d+)?)\s*(kg|k[ýy]|g|gram)\b',
    caseSensitive: false,
  );
  static final _namePrefixRegex = RegExp(
    r'(?:giao(?:\s+cho)?|ng[uư][oờ]i\s*nh[aậ]n|kh[aá]ch|anh|ch[iị]|c[oô]|ch[uú]|b[aạ]n)\s+([^\d,\n;]{2,28})',
    caseSensitive: false,
  );
  static final _streetHintRegex = RegExp(
    r'(?:\d+[A-Za-zÀ-ỹ/\-]*\s+[^\n,;]+|(?:đ[uư][oờ]ng|ph[uư][oờ]ng|qu[aậ]n|tp\.?|h[eẻ]m|s[oố]|t[oò]a\s*nh[aà]|chung\s*c[uư]|khu|l[oô]|q\.?\s*\d+|b[iì]nh\s*th[aạ]nh|th[uủ]\s*đ[uứ]c|g[oò]\s*v[aấ]p|t[aâ]n\s*b[iì]nh|l[eê]\s*l[oợ]i|nguy[eễ]n\s*hu[eệ])[^\n]*)',
    caseSensitive: false,
  );

  static SmartParsedOrder parse(String input) {
    final raw = input.trim();
    if (raw.isEmpty) {
      return const SmartParsedOrder(rawText: '', detectedFields: []);
    }

    String? phone;
    String normalizedPhone(String digitsOnly) {
      var d = digitsOnly;
      if (d.startsWith('84') && d.length >= 11) {
        d = '0${d.substring(2)}';
      }
      return d;
    }

    final pm = _phoneRegex.firstMatch(raw) ?? _loosePhoneRegex.firstMatch(raw);
    if (pm != null) {
      final digits = normalizedPhone(pm.group(0)!.replaceAll(RegExp(r'[^0-9]'), ''));
      if (digits.length == 10 && digits.startsWith('0')) {
        phone = digits;
      }
    }

    double? cod;
    final codMatch = _codRegex.firstMatch(raw) ?? _standaloneMoneyRegex.firstMatch(raw);
    if (codMatch != null) {
      final numRaw = (codMatch.group(1) ?? '').replaceAll(',', '.');
      final unit = (codMatch.group(2) ?? '').toLowerCase();
      final dots = RegExp(r'\.').allMatches(numRaw).length;
      final normalizedNum = dots > 1 || (dots == 1 && numRaw.split('.').last.length == 3 && unit != 'tr' && !unit.startsWith('tri'))
          ? numRaw.replaceAll('.', '')
          : numRaw;
      final val = double.tryParse(normalizedNum);
      if (val != null && val > 0) {
        if (unit == 'tr' || unit.startsWith('tri')) {
          cod = val * 1000000;
        } else if (unit == 'k' || unit.startsWith('ngh') || unit.startsWith('ng')) {
          cod = val * 1000;
        } else if (val < 1000) {
          cod = val * 1000;
        } else {
          cod = val;
        }
      }
    }

    double? weightKg;
    final wm = _weightRegex.firstMatch(raw);
    if (wm != null) {
      final numStr = (wm.group(1) ?? '').replaceAll(',', '.');
      final unit = (wm.group(2) ?? '').toLowerCase();
      final val = double.tryParse(numStr);
      if (val != null && val > 0) {
        weightKg = (unit == 'g' || unit == 'gram') ? val / 1000.0 : val;
      }
    }

    String? name;
    final nm = _namePrefixRegex.firstMatch(raw);
    if (nm != null) {
      final prefixWord = raw.substring(nm.start, nm.end).split(RegExp(r'\s+')).first.toLowerCase();
      var candidate = (nm.group(1) ?? '').trim();
      candidate = candidate.replaceAll(RegExp(r'\s+(?:sdt|đt|tel|cod|thu|giao).*$', caseSensitive: false), '').trim();
      if (candidate.isNotEmpty) {
        if (['anh', 'chị', 'chi', 'cô', 'co', 'chú', 'chu', 'bạn', 'ban'].contains(prefixWord)) {
          name = '${raw.substring(nm.start, nm.start + prefixWord.length).trim()} $candidate';
        } else {
          name = candidate;
        }
        if (name.length > 36) name = name.substring(0, 36).trim();
      }
    }

    String? dropoff;
    var addressCandidate = raw;
    if (pm != null) {
      addressCandidate = addressCandidate.replaceAll(pm.group(0)!, ' ');
    }
    if (codMatch != null) {
      addressCandidate = addressCandidate.replaceAll(codMatch.group(0)!, ' ');
    }
    final segments = addressCandidate
        .split(RegExp(r'[;\n]+'))
        .map((s) => s.trim())
        .where((s) => s.isNotEmpty);
    for (final seg in segments) {
      final am = _streetHintRegex.firstMatch(seg);
      if (am != null) {
        var cleaned = am.group(0)!.replaceAll(RegExp(r'\s{2,}'), ' ').replaceAll(RegExp(r'^[,\-\s]+|[,\-\s]+$'), '');
        if (cleaned.length >= 6) {
          dropoff = cleaned;
          break;
        }
      }
    }

    String? pkgDesc;
    final pkgMatch = RegExp(
      r'(?:h[aà]ng|g[oó]i|m[oó]n|s[aả]n\s*ph[aẩ]m|đ[oồ])\s*[:=\-]?\s*([^\n,;]{2,40})',
      caseSensitive: false,
    ).firstMatch(raw);
    if (pkgMatch != null) {
      pkgDesc = pkgMatch.group(1)!.trim();
    }

    final note = raw.length <= 140 ? raw : raw.substring(0, 140);

    final detected = <String>[
      if (name != null) 'Người nhận',
      if (phone != null) 'SĐT',
      if (dropoff != null) 'Địa chỉ giao',
      if (cod != null) 'Tiền thu hộ COD',
      if (weightKg != null) 'Khối lượng',
      if (pkgDesc != null) 'Mô tả hàng',
    ];

    return SmartParsedOrder(
      rawText: raw,
      recipientName: name,
      recipientPhone: phone,
      dropoffAddress: dropoff,
      codAmount: cod,
      weightKg: weightKg,
      packageDescription: pkgDesc,
      note: note,
      detectedFields: detected,
    );
  }
}

/// Chi tiết từng chặng trong đơn giao nhiều điểm dừng (Multi-stop TSP).
class MultiStopLegBreakdown {
  const MultiStopLegBreakdown({
    required this.legIndex,
    required this.address,
    required this.point,
    required this.distanceMeters,
    required this.legFeeVnd,
  });

  final int legIndex;
  final String address;
  final GeoPoint point;
  final int distanceMeters;
  final int legFeeVnd;
}

class MultiStopEvaluation {
  const MultiStopEvaluation({
    required this.legs,
    required this.optimizedOrderIndices,
    required this.inputDistanceMeters,
    required this.optimizedDistanceMeters,
    required this.extraStopFeeTotalVnd,
    required this.perKmVnd,
  });

  final List<MultiStopLegBreakdown> legs;
  final List<int> optimizedOrderIndices;
  final int inputDistanceMeters;
  final int optimizedDistanceMeters;
  final int extraStopFeeTotalVnd;
  final double perKmVnd;

  int get savedMeters => math.max(0, inputDistanceMeters - optimizedDistanceMeters);
}

class MultiStopLegCalculator {
  const MultiStopLegCalculator._();

  static MultiStopEvaluation evaluate({
    required GeoPoint pickup,
    required List<({String address, GeoPoint point})> stops,
    double perKmVnd = 5000,
    double extraStopFeeVnd = 5000,
  }) {
    if (stops.isEmpty) {
      return MultiStopEvaluation(
        legs: const [],
        optimizedOrderIndices: const [],
        inputDistanceMeters: 0,
        optimizedDistanceMeters: 0,
        extraStopFeeTotalVnd: 0,
        perKmVnd: perKmVnd,
      );
    }
    if (stops.length == 1) {
      final d = GeoMath.distanceMeters(pickup, stops.first.point).round();
      return MultiStopEvaluation(
        legs: [
          MultiStopLegBreakdown(
            legIndex: 1,
            address: stops.first.address,
            point: stops.first.point,
            distanceMeters: d,
            legFeeVnd: ((d / 1000.0) * perKmVnd).round(),
          ),
        ],
        optimizedOrderIndices: const [0],
        inputDistanceMeters: d,
        optimizedDistanceMeters: d,
        extraStopFeeTotalVnd: 0,
        perKmVnd: perKmVnd,
      );
    }

    // Ma trận gồm điểm lấy (index 0), tối đa 5 điểm trung gian và điểm cuối cùng (index n-1)
    final nodes = <GeoPoint>[pickup, ...stops.map((s) => s.point)];
    final n = nodes.length;
    final matrix = List.generate(
      n,
      (i) => List.generate(n, (j) => GeoMath.distanceMeters(nodes[i], nodes[j])),
    );
    final plan = bestStopOrder(matrix);
    final orderedStopIndices = [...plan.order, stops.length - 1];

    final legs = <MultiStopLegBreakdown>[];
    var prev = pickup;
    for (var k = 0; k < orderedStopIndices.length; k++) {
      final idx = orderedStopIndices[k];
      final target = stops[idx];
      final legMeters = GeoMath.distanceMeters(prev, target.point).round();
      final kmFee = ((legMeters / 1000.0) * perKmVnd).round();
      final stopSurcharge = k < orderedStopIndices.length - 1 ? extraStopFeeVnd.round() : 0;
      legs.add(
        MultiStopLegBreakdown(
          legIndex: k + 1,
          address: target.address,
          point: target.point,
          distanceMeters: legMeters,
          legFeeVnd: kmFee + stopSurcharge,
        ),
      );
      prev = target.point;
    }

    final extraCount = math.max(0, stops.length - 1);
    return MultiStopEvaluation(
      legs: legs,
      optimizedOrderIndices: orderedStopIndices,
      inputDistanceMeters: plan.currentMeters.round(),
      optimizedDistanceMeters: plan.optimizedMeters.round(),
      extraStopFeeTotalVnd: (extraCount * extraStopFeeVnd).round(),
      perKmVnd: perKmVnd,
    );
  }
}

/// Kế hoạch đặt lịch giao hẹn giờ & giao không tiếp xúc Safe Drop.
class ScheduledSlotOption {
  const ScheduledSlotOption({
    required this.id,
    required this.label,
    required this.scheduledAt,
  });

  final String id;
  final String label;
  final DateTime scheduledAt;

  DateTime get autoDispatchAt => scheduledAt.subtract(const Duration(minutes: 15));
}

class DeliverySchedulePlanner {
  const DeliverySchedulePlanner._();

  static List<ScheduledSlotOption> quickSlots(DateTime now) {
    final s1 = now.add(const Duration(minutes: 30));
    final s2 = now.add(const Duration(minutes: 60));
    final today14 = DateTime(now.year, now.month, now.day, 14, 0);
    final today18 = DateTime(now.year, now.month, now.day, 18, 0);
    final tomorrow9 = DateTime(now.year, now.month, now.day + 1, 9, 0);
    return [
      ScheduledSlotOption(id: '30m', label: 'Sau 30 phút', scheduledAt: s1),
      ScheduledSlotOption(id: '1h', label: 'Sau 1 giờ', scheduledAt: s2),
      if (today14.isAfter(now.add(const Duration(minutes: 20))))
        ScheduledSlotOption(id: 'today_14', label: '14:00 hôm nay', scheduledAt: today14),
      if (today18.isAfter(now.add(const Duration(minutes: 20))))
        ScheduledSlotOption(id: 'today_18', label: '18:00 hôm nay', scheduledAt: today18),
      ScheduledSlotOption(id: 'tomorrow_9', label: '09:00 ngày mai', scheduledAt: tomorrow9),
    ];
  }

  static String formatHm(DateTime dt) {
    final hh = dt.hour.toString().padLeft(2, '0');
    final mm = dt.minute.toString().padLeft(2, '0');
    final dd = dt.day.toString().padLeft(2, '0');
    final mo = dt.month.toString().padLeft(2, '0');
    return '$hh:$mm ($dd/$mo)';
  }

  static String buildScheduleValue(DateTime dt) {
    final dd = dt.day.toString().padLeft(2, '0');
    final mo = dt.month.toString().padLeft(2, '0');
    final hh = dt.hour.toString().padLeft(2, '0');
    final mm = dt.minute.toString().padLeft(2, '0');
    return '$dd/$mo/${dt.year} $hh:$mm';
  }
}

class SafeDropPresets {
  const SafeDropPresets._();

  static const options = <String>[
    'Để trước cửa nhà',
    'Gửi lễ tân / bảo vệ',
    'Đặt vào hộp nhận hàng',
  ];

  static ({bool requirePod, bool requireOtp}) applySafeDropRules(bool enabled) {
    return enabled
        ? (requirePod: true, requireOtp: false)
        : (requirePod: false, requireOtp: false);
  }
}

/// Chế độ nhận cuốc tiện đường cho Tài xế (Destination / Về nhà).
class DriverDestinationPreset {
  const DriverDestinationPreset({
    required this.id,
    required this.label,
    required this.point,
  });

  final String id;
  final String label;
  final GeoPoint point;
}

class DriverGoHomeMatch {
  const DriverGoHomeMatch({
    required this.matches,
    required this.detourMeters,
    required this.headingAlignmentScore,
  });

  final bool matches;
  final double detourMeters;
  final double headingAlignmentScore;
}

class DriverGoHomeFilter {
  const DriverGoHomeFilter._();

  static const presets = <DriverDestinationPreset>[
    DriverDestinationPreset(
      id: 'thuduc',
      label: 'Thủ Đức',
      point: GeoPoint(latitude: 10.8494, longitude: 106.7717),
    ),
    DriverDestinationPreset(
      id: 'q7',
      label: 'Quận 7',
      point: GeoPoint(latitude: 10.7340, longitude: 106.7218),
    ),
    DriverDestinationPreset(
      id: 'govap',
      label: 'Gò Vấp',
      point: GeoPoint(latitude: 10.8387, longitude: 106.6653),
    ),
    DriverDestinationPreset(
      id: 'tanbinh',
      label: 'Tân Bình',
      point: GeoPoint(latitude: 10.8015, longitude: 106.6528),
    ),
    DriverDestinationPreset(
      id: 'binhthanh',
      label: 'Bình Thạnh',
      point: GeoPoint(latitude: 10.8106, longitude: 106.7091),
    ),
    DriverDestinationPreset(
      id: 'q1',
      label: 'Quận 1',
      point: GeoPoint(latitude: 10.7756, longitude: 106.7019),
    ),
  ];

  static DriverGoHomeMatch evaluate({
    required GeoPoint driverCurrent,
    required GeoPoint homeTarget,
    required GeoPoint orderPickup,
    required GeoPoint orderDropoff,
    double maxDetourMeters = 4500.0,
  }) {
    final direct = GeoMath.distanceMeters(driverCurrent, homeTarget);
    final viaOrder = GeoMath.distanceMeters(driverCurrent, orderPickup) +
        GeoMath.distanceMeters(orderPickup, orderDropoff) +
        GeoMath.distanceMeters(orderDropoff, homeTarget);
    final detour = math.max(0.0, viaOrder - direct);

    final homeBearing = GeoMath.bearingDegrees(driverCurrent, homeTarget);
    final dropBearing = GeoMath.bearingDegrees(driverCurrent, orderDropoff);
    final angleDiff = GeoMath.angularDifferenceDegrees(homeBearing, dropBearing);
    final alignment = math.cos(angleDiff * math.pi / 180.0);

    final ok = detour <= maxDetourMeters && alignment >= 0.0;
    return DriverGoHomeMatch(
      matches: ok,
      detourMeters: detour,
      headingAlignmentScore: alignment,
    );
  }
}

/// Ghim cảnh báo kẹt xe / ngập nước cộng đồng (tự ẩn sau 60 phút).
class CommunityHazardPin {
  const CommunityHazardPin({
    required this.id,
    required this.kind,
    required this.title,
    required this.latitude,
    required this.longitude,
    required this.reporterName,
    required this.createdAt,
    required this.expiresAt,
  });

  final String id;
  final String kind; // traffic_jam, flood, truck_ban, roadwork
  final String title;
  final double latitude;
  final double longitude;
  final String reporterName;
  final DateTime createdAt;
  final DateTime expiresAt;

  bool isActiveAt(DateTime now) => now.isBefore(expiresAt);

  int remainingMinutesAt(DateTime now) =>
      math.max(0, expiresAt.difference(now).inMinutes);

  String get kindLabel => switch (kind) {
    'flood' => 'Ngập nước',
    'truck_ban' => 'Chặn đường / Cấm tải',
    'roadwork' => 'Thi công công trình',
    _ => 'Kẹt xe nặng',
  };

  Map<String, dynamic> toJson() => {
    'id': id,
    'kind': kind,
    'title': title,
    'latitude': latitude,
    'longitude': longitude,
    'reporterName': reporterName,
    'createdAt': createdAt.toIso8601String(),
    'expiresAt': expiresAt.toIso8601String(),
  };

  factory CommunityHazardPin.fromJson(Map<String, dynamic> map) {
    final created = DateTime.tryParse('${map['createdAt'] ?? ''}') ?? DateTime.now();
    final expires = DateTime.tryParse('${map['expiresAt'] ?? ''}') ??
        created.add(const Duration(minutes: 60));
    return CommunityHazardPin(
      id: '${map['id'] ?? ''}',
      kind: '${map['kind'] ?? 'traffic_jam'}',
      title: '${map['title'] ?? ''}',
      latitude: (map['latitude'] as num?)?.toDouble() ?? 10.7776,
      longitude: (map['longitude'] as num?)?.toDouble() ?? 106.6916,
      reporterName: '${map['reporterName'] ?? 'Tài xế GHST'}',
      createdAt: created,
      expiresAt: expires,
    );
  }
}

class CommunityHazardStore {
  const CommunityHazardStore._();

  static const _storageKey = 'ghst_community_hazards_v1';

  static Future<List<CommunityHazardPin>> loadActive({DateTime? now}) async {
    final clock = now ?? DateTime.now();
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_storageKey);
    if (raw == null || raw.isEmpty) return const [];
    try {
      final list = (jsonDecode(raw) as List)
          .whereType<Map>()
          .map((e) => CommunityHazardPin.fromJson(Map<String, dynamic>.from(e)))
          .where((p) => p.isActiveAt(clock))
          .toList();
      return list;
    } catch (_) {
      return const [];
    }
  }

  static Future<List<CommunityHazardPin>> addPin({
    required String kind,
    required String title,
    required double latitude,
    required double longitude,
    required String reporterName,
    Duration ttl = const Duration(minutes: 60),
    DateTime? now,
  }) async {
    final clock = now ?? DateTime.now();
    final current = await loadActive(now: clock);
    final pin = CommunityHazardPin(
      id: 'hz_${clock.microsecondsSinceEpoch}',
      kind: kind,
      title: title.trim().isEmpty ? 'Cảnh báo giao thông khu vực' : title.trim(),
      latitude: latitude,
      longitude: longitude,
      reporterName: reporterName,
      createdAt: clock,
      expiresAt: clock.add(ttl),
    );
    final next = [pin, ...current].take(20).toList();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_storageKey, jsonEncode(next.map((e) => e.toJson()).toList()));
    return next;
  }

  static Future<List<CommunityHazardPin>> dismissPin(String id, {DateTime? now}) async {
    final current = await loadActive(now: now);
    final next = current.where((p) => p.id != id).toList();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_storageKey, jsonEncode(next.map((e) => e.toJson()).toList()));
    return next;
  }
}

/// Nhiệm vụ thưởng theo mốc chuyến trong ngày cho Tài xế (Daily Quest).
class QuestTierProgress {
  const QuestTierProgress({
    required this.targetTrips,
    required this.rewardVnd,
    required this.unlocked,
    required this.claimed,
  });

  final int targetTrips;
  final int rewardVnd;
  final bool unlocked;
  final bool claimed;
}

class DriverQuestSummary {
  const DriverQuestSummary({
    required this.completedToday,
    required this.tiers,
    required this.totalClaimableVnd,
    required this.totalClaimedVnd,
    required this.hotspotHint,
  });

  final int completedToday;
  final List<QuestTierProgress> tiers;
  final int totalClaimableVnd;
  final int totalClaimedVnd;
  final String hotspotHint;
}

class DriverDailyQuestEngine {
  const DriverDailyQuestEngine._();

  static const _tiersSpec = <(int, int)>[
    (5, 30000),
    (10, 80000),
    (15, 150000),
  ];

  static DriverQuestSummary evaluate({
    required int completedToday,
    required Set<int> claimedTargets,
    String hotspotHint = 'Quận 1 và Bình Thạnh đang có nhu cầu giao nhanh cao',
  }) {
    final tiers = <QuestTierProgress>[];
    var claimable = 0;
    var claimed = 0;
    for (final (target, reward) in _tiersSpec) {
      final unlocked = completedToday >= target;
      final isClaimed = claimedTargets.contains(target);
      if (isClaimed) claimed += reward;
      if (unlocked && !isClaimed) claimable += reward;
      tiers.add(
        QuestTierProgress(
          targetTrips: target,
          rewardVnd: reward,
          unlocked: unlocked,
          claimed: isClaimed,
        ),
      );
    }
    return DriverQuestSummary(
      completedToday: completedToday,
      tiers: tiers,
      totalClaimableVnd: claimable,
      totalClaimedVnd: claimed,
      hotspotHint: hotspotHint,
    );
  }
}

class DriverQuestStore {
  const DriverQuestStore._();

  static const _storageKey = 'ghst_daily_quest_claims_v1';

  static String _dayKey(DateTime dt) =>
      '${dt.year}-${dt.month.toString().padLeft(2, '0')}-${dt.day.toString().padLeft(2, '0')}';

  static Future<Set<int>> loadClaimedTargets(String scope, {DateTime? now}) async {
    final prefs = await SharedPreferences.getInstance();
    final key = '${_storageKey}_${scope}_${_dayKey(now ?? DateTime.now())}';
    final raw = prefs.getStringList(key) ?? const [];
    return raw.map((e) => int.tryParse(e)).whereType<int>().toSet();
  }

  static Future<Set<int>> claimTarget(String scope, int targetTrips, {DateTime? now}) async {
    final clock = now ?? DateTime.now();
    final prefs = await SharedPreferences.getInstance();
    final key = '${_storageKey}_${scope}_${_dayKey(clock)}';
    final next = {...await loadClaimedTargets(scope, now: clock), targetTrips};
    await prefs.setStringList(key, next.map((e) => '$e').toList());
    return next;
  }
}

/// Cảnh báo SOS 1 chạm từ Tài xế gửi trực tiếp lên Radar Quản trị viên.
class DriverSosAlert {
  const DriverSosAlert({
    required this.id,
    required this.driverName,
    required this.driverPhone,
    required this.orderCode,
    required this.category,
    required this.note,
    required this.latitude,
    required this.longitude,
    required this.createdAt,
    required this.status,
  });

  final String id;
  final String driverName;
  final String driverPhone;
  final String orderCode;
  final String category; // accident, breakdown, security, medical
  final String note;
  final double latitude;
  final double longitude;
  final DateTime createdAt;
  final String status; // active, acknowledged, resolved

  bool get isOpen => status != 'resolved';

  String get categoryLabel => switch (category) {
    'breakdown' => 'Hỏng xe giữa đường',
    'security' => 'Sự cố an ninh / Tranh chấp',
    'medical' => 'Cần hỗ trợ y tế',
    _ => 'Va chạm / Tai nạn giao thông',
  };

  DriverSosAlert copyWith({String? status}) => DriverSosAlert(
    id: id,
    driverName: driverName,
    driverPhone: driverPhone,
    orderCode: orderCode,
    category: category,
    note: note,
    latitude: latitude,
    longitude: longitude,
    createdAt: createdAt,
    status: status ?? this.status,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'driverName': driverName,
    'driverPhone': driverPhone,
    'orderCode': orderCode,
    'category': category,
    'note': note,
    'latitude': latitude,
    'longitude': longitude,
    'createdAt': createdAt.toIso8601String(),
    'status': status,
  };

  factory DriverSosAlert.fromJson(Map<String, dynamic> map) => DriverSosAlert(
    id: '${map['id'] ?? ''}',
    driverName: '${map['driverName'] ?? 'Tài xế GHST'}',
    driverPhone: '${map['driverPhone'] ?? ''}',
    orderCode: '${map['orderCode'] ?? 'Không gắn đơn'}',
    category: '${map['category'] ?? 'accident'}',
    note: '${map['note'] ?? ''}',
    latitude: (map['latitude'] as num?)?.toDouble() ?? 10.7776,
    longitude: (map['longitude'] as num?)?.toDouble() ?? 106.6916,
    createdAt: DateTime.tryParse('${map['createdAt'] ?? ''}') ?? DateTime.now(),
    status: '${map['status'] ?? 'active'}',
  );
}

class DriverSosStore {
  const DriverSosStore._();

  static const _storageKey = 'ghst_driver_sos_alerts_v1';

  static Future<List<DriverSosAlert>> loadAlerts() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_storageKey);
    if (raw == null || raw.isEmpty) return const [];
    try {
      return (jsonDecode(raw) as List)
          .whereType<Map>()
          .map((e) => DriverSosAlert.fromJson(Map<String, dynamic>.from(e)))
          .toList();
    } catch (_) {
      return const [];
    }
  }

  static Future<List<DriverSosAlert>> sendSos({
    required String driverName,
    required String driverPhone,
    required String orderCode,
    required String category,
    required String note,
    required double latitude,
    required double longitude,
    DateTime? now,
  }) async {
    final clock = now ?? DateTime.now();
    final current = await loadAlerts();
    final alert = DriverSosAlert(
      id: 'sos_${clock.microsecondsSinceEpoch}',
      driverName: driverName,
      driverPhone: driverPhone,
      orderCode: orderCode,
      category: category,
      note: note,
      latitude: latitude,
      longitude: longitude,
      createdAt: clock,
      status: 'active',
    );
    final next = [alert, ...current].take(20).toList();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_storageKey, jsonEncode(next.map((e) => e.toJson()).toList()));
    return next;
  }

  static Future<List<DriverSosAlert>> updateStatus(String id, String status) async {
    final current = await loadAlerts();
    final next = [
      for (final a in current) a.id == id ? a.copyWith(status: status) : a,
    ];
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_storageKey, jsonEncode(next.map((e) => e.toJson()).toList()));
    return next;
  }
}

/// Khung dữ liệu tua lại hành trình GPS (Trip Replay) trong CMS Quản trị viên.
class TripReplayFrame {
  const TripReplayFrame({
    required this.latitude,
    required this.longitude,
    required this.speedKmh,
    required this.recordedAt,
    required this.progress,
    required this.label,
  });

  final double latitude;
  final double longitude;
  final double speedKmh;
  final DateTime recordedAt;
  final double progress;
  final String label;
}

class TripReplayEngine {
  const TripReplayEngine._();

  static List<TripReplayFrame> buildFrames({
    required GeoPoint pickup,
    required GeoPoint dropoff,
    List<Map<String, dynamic>> rawTrackingLogs = const [],
    GeoPoint? currentDriver,
    DateTime? startTime,
  }) {
    final parsed = <TripReplayFrame>[];
    final logs = List<Map<String, dynamic>>.from(rawTrackingLogs);
    if (logs.length >= 2) {
      logs.sort((a, b) => '${a['recorded_at'] ?? ''}'.compareTo('${b['recorded_at'] ?? ''}'));
      for (var i = 0; i < logs.length; i++) {
        final row = logs[i];
        final lat = (row['lat'] as num?)?.toDouble();
        final lng = (row['lng'] as num?)?.toDouble();
        if (lat == null || lng == null) continue;
        parsed.add(
          TripReplayFrame(
            latitude: lat,
            longitude: lng,
            speedKmh: (row['speed_kmh'] as num?)?.toDouble() ?? 28.0,
            recordedAt: DateTime.tryParse('${row['recorded_at'] ?? ''}') ?? DateTime.now(),
            progress: logs.length <= 1 ? 1.0 : i / (logs.length - 1),
            label: 'Điểm GPS #${i + 1}',
          ),
        );
      }
      if (parsed.length >= 2) return parsed;
    }

    // Nội suy đường đi mượt từ lấy hàng -> vị trí hiện tại (nếu có) -> giao hàng để phát lại trực quan
    final baseTime = startTime ?? DateTime.now().subtract(const Duration(minutes: 18));
    final anchors = <GeoPoint>[
      pickup,
      ?currentDriver,
      dropoff,
    ];
    const totalFrames = 15;
    final frames = <TripReplayFrame>[];
    for (var i = 0; i <= totalFrames; i++) {
      final t = i / totalFrames;
      final pos = _interpolateChain(anchors, t);
      final speed = (i == 0 || i == totalFrames) ? 0.0 : (24.0 + ((i % 4) * 4.5));
      final label = i == 0
          ? 'Xuất phát tại điểm lấy'
          : i == totalFrames
          ? 'Tới điểm giao hàng'
          : 'Đang di chuyển (${(t * 100).round()}%)';
      frames.add(
        TripReplayFrame(
          latitude: pos.latitude,
          longitude: pos.longitude,
          speedKmh: speed,
          recordedAt: baseTime.add(Duration(seconds: i * 70)),
          progress: t,
          label: label,
        ),
      );
    }
    return frames;
  }

  static GeoPoint _interpolateChain(List<GeoPoint> pts, double t) {
    if (pts.length == 1 || t <= 0) return pts.first;
    if (t >= 1) return pts.last;
    final scaled = t * (pts.length - 1);
    final idx = scaled.floor().clamp(0, pts.length - 2);
    final localT = scaled - idx;
    final a = pts[idx];
    final b = pts[idx + 1];
    return GeoPoint(
      latitude: a.latitude + (b.latitude - a.latitude) * localT,
      longitude: a.longitude + (b.longitude - a.longitude) * localT,
    );
  }
}

/// Động cơ tính hệ số phụ phí cao điểm theo cung - cầu thực tế (Dynamic Surge).
class ZoneSurgeStatus {
  const ZoneSurgeStatus({
    required this.zoneName,
    required this.pendingOrders,
    required this.onlineDrivers,
    required this.demandRatio,
    required this.recommendedBps,
    required this.levelLabel,
  });

  final String zoneName;
  final int pendingOrders;
  final int onlineDrivers;
  final double demandRatio;
  final int recommendedBps;
  final String levelLabel;
}

class DynamicSurgeAssessment {
  const DynamicSurgeAssessment({
    required this.overallRatio,
    required this.recommendedBps,
    required this.recommendationText,
    required this.zones,
  });

  final double overallRatio;
  final int recommendedBps;
  final String recommendationText;
  final List<ZoneSurgeStatus> zones;
}

class DynamicSurgeEngine {
  const DynamicSurgeEngine._();

  static DynamicSurgeAssessment evaluate({
    required List<Map<String, dynamic>> orders,
    required int onlineDriversCount,
    List<Map<String, dynamic>> geofences = const [],
  }) {
    final pendingOrders = orders.where((o) {
      final st = '${o['status'] ?? ''}';
      return st == 'searching' || st == 'accepted';
    }).toList();

    final safeDrivers = math.max(1, onlineDriversCount);
    final ratio = pendingOrders.length / safeDrivers;
    final bps = _ratioToBps(ratio);
    final text = bps >= 14000
        ? 'Quá tải cao điểm (Đơn/TX = ${ratio.toStringAsFixed(1)}): Khuyến nghị bật phụ phí 1.4x'
        : bps >= 12000
        ? 'Nhu cầu tăng (Đơn/TX = ${ratio.toStringAsFixed(1)}): Khuyến nghị bật phụ phí 1.2x'
        : 'Cung cầu cân bằng (Đơn/TX = ${ratio.toStringAsFixed(1)}): Giữ nguyên giá chuẩn 1.0x';

    final zoneStatuses = <ZoneSurgeStatus>[];
    if (geofences.isNotEmpty) {
      for (final z in geofences.take(4)) {
        final name = '${z['name'] ?? 'Vùng Geofence'}';
        final poly = _parsePoly(z['polygon']);
        var countInZone = 0;
        for (final o in pendingOrders) {
          final d = o['details'] is Map ? o['details'] as Map : const {};
          final lat = (d['pickup_lat'] as num?)?.toDouble();
          final lng = (d['pickup_lng'] as num?)?.toDouble();
          if (lat != null && lng != null && poly.length >= 3) {
            if (GeoMath.isPointInPolygon(GeoPoint(latitude: lat, longitude: lng), poly)) {
              countInZone++;
            }
          }
        }
        final zDrivers = math.max(1, (safeDrivers / math.max(1, geofences.length)).round());
        final zRatio = countInZone / zDrivers;
        final zBps = _ratioToBps(zRatio);
        zoneStatuses.add(
          ZoneSurgeStatus(
            zoneName: name,
            pendingOrders: countInZone,
            onlineDrivers: zDrivers,
            demandRatio: zRatio,
            recommendedBps: zBps,
            levelLabel: zBps >= 14000 ? 'Cao 1.4x' : zBps >= 12000 ? 'Tăng 1.2x' : 'Ổn định 1.0x',
          ),
        );
      }
    } else {
      zoneStatuses.add(
        ZoneSurgeStatus(
          zoneName: 'Toàn thành phố',
          pendingOrders: pendingOrders.length,
          onlineDrivers: safeDrivers,
          demandRatio: ratio,
          recommendedBps: bps,
          levelLabel: bps >= 14000 ? 'Cao 1.4x' : bps >= 12000 ? 'Tăng 1.2x' : 'Ổn định 1.0x',
        ),
      );
    }

    return DynamicSurgeAssessment(
      overallRatio: ratio,
      recommendedBps: bps,
      recommendationText: text,
      zones: zoneStatuses,
    );
  }

  static int _ratioToBps(double ratio) {
    if (ratio >= 2.5) return 14000;
    if (ratio >= 1.5) return 12000;
    return 10000;
  }

  static List<GeoPoint> _parsePoly(dynamic raw) {
    if (raw is! List) return const [];
    final pts = <GeoPoint>[];
    for (final p in raw) {
      if (p is Map) {
        final lat = (p['lat'] as num?)?.toDouble();
        final lng = (p['lng'] as num?)?.toDouble();
        if (lat != null && lng != null) pts.add(GeoPoint(latitude: lat, longitude: lng));
      }
    }
    return pts;
  }
}

/// Bộ phát hiện bất thường và chống gian lận (Anti-Fraud Monitor).
class FraudAnomalyAlert {
  const FraudAnomalyAlert({
    required this.id,
    required this.type,
    required this.severity,
    required this.title,
    required this.detail,
    this.orderId,
    this.trackingCode,
  });

  final String id;
  final String type; // high_cancel_rate, gps_spoof_or_stall, voucher_abuse, cod_mismatch_risk
  final String severity; // high, medium
  final String title;
  final String detail;
  final String? orderId;
  final String? trackingCode;
}

class AntiFraudDetector {
  const AntiFraudDetector._();

  static List<FraudAnomalyAlert> scan({
    required List<Map<String, dynamic>> orders,
    Map<String, Map<String, dynamic>> gpsByOrderId = const {},
    DateTime? now,
  }) {
    final clock = now ?? DateTime.now();
    final alerts = <FraudAnomalyAlert>[];

    // 1. Tỷ lệ hủy đơn cao đột biến theo người dùng / SĐT
    final cancelsByCustomer = <String, int>{};
    final totalByCustomer = <String, int>{};
    final voucherUsers = <String, Set<String>>{};

    for (final o in orders) {
      final orderId = '${o['id'] ?? ''}';
      final code = '${o['tracking_code'] ?? orderId}';
      final details = o['details'] is Map ? o['details'] as Map : const {};
      final custId = '${o['customer_id'] ?? o['user_id'] ?? details['recipient_phone'] ?? 'unknown'}';
      final st = '${o['status'] ?? ''}';

      totalByCustomer[custId] = (totalByCustomer[custId] ?? 0) + 1;
      if (st == 'cancelled' || st == 'failed') {
        cancelsByCustomer[custId] = (cancelsByCustomer[custId] ?? 0) + 1;
      }

      // 2. Nghi vấn lạm dụng mã khuyến mãi (nhiều tài khoản dùng cùng mã trong mẫu đơn)
      final voucher = '${details['voucher_code'] ?? o['voucher_code'] ?? ''}'.trim();
      if (voucher.isNotEmpty) {
        voucherUsers.putIfAbsent(voucher, () => <String>{}).add(custId);
      }

      // 3. Nghi vấn giả mạo GPS hoặc đứng yên bất thường quá 20 phút khi đang giao
      final gps = gpsByOrderId[orderId];
      if (gps != null) {
        final mock = gps['is_mock_location'] == true;
        final speed = (gps['speed_kmh'] as num?)?.toDouble() ?? 0.0;
        final updatedAt = DateTime.tryParse('${gps['updated_at'] ?? gps['recorded_at'] ?? ''}');
        final staleMin = updatedAt == null ? 0 : clock.difference(updatedAt).inMinutes;
        if (mock || speed > 120.0) {
          alerts.add(
            FraudAnomalyAlert(
              id: 'gps_spoof_$orderId',
              type: 'gps_spoof_or_stall',
              severity: 'high',
              title: 'Nghi vấn giả mạo vị trí GPS ($code)',
              detail: mock
                  ? 'Thiết bị bật cờ vị trí giả lập (Mock Location).'
                  : 'Tốc độ di chuyển bất thường ${speed.toStringAsFixed(0)} km/h (>120 km/h).',
              orderId: orderId,
              trackingCode: code,
            ),
          );
        } else if (st == 'inTransit' && staleMin >= 20) {
          alerts.add(
            FraudAnomalyAlert(
              id: 'gps_stall_$orderId',
              type: 'gps_spoof_or_stall',
              severity: 'medium',
              title: 'Mất tín hiệu / Đứng yên >20 phút ($code)',
              detail: 'Chuyến đang giao nhưng vị trí GPS đã ngừng cập nhật $staleMin phút.',
              orderId: orderId,
              trackingCode: code,
            ),
          );
        }
      }

      // 4. Rủi ro COD quá cao chưa kích hoạt bảo hiểm / OTP
      final cod = (o['cod_amount'] as num?)?.toDouble() ?? 0.0;
      if (cod >= 5000000 && details['require_otp'] != true && details['safe_drop'] != true) {
        alerts.add(
          FraudAnomalyAlert(
            id: 'cod_risk_$orderId',
            type: 'cod_mismatch_risk',
            severity: 'medium',
            title: 'Đơn thu hộ COD cao thiếu khóa OTP ($code)',
            detail: 'Thu hộ ${cod.round()}đ nhưng chưa bật xác nhận OTP 4 số.',
            orderId: orderId,
            trackingCode: code,
          ),
        );
      }
    }

    for (final entry in cancelsByCustomer.entries) {
      final total = totalByCustomer[entry.key] ?? 1;
      if (entry.value >= 3 && (entry.value / total) >= 0.5) {
        alerts.add(
          FraudAnomalyAlert(
            id: 'cancel_spike_${entry.key}',
            type: 'high_cancel_rate',
            severity: 'high',
            title: 'Tỷ lệ hủy đơn cao bất thường',
            detail: 'Tài khoản ${entry.key} có ${entry.value}/$total đơn hủy hoặc thất bại.',
          ),
        );
      }
    }

    for (final entry in voucherUsers.entries) {
      if (entry.value.length >= 3) {
        alerts.add(
          FraudAnomalyAlert(
            id: 'voucher_abuse_${entry.key}',
            type: 'voucher_abuse',
            severity: 'medium',
            title: 'Nhiều tài khoản dùng chung mã ${entry.key}',
            detail: 'Phát hiện ${entry.value.length} tài khoản khác nhau sử dụng cùng mã khuyến mãi.',
          ),
        );
      }
    }

    return alerts;
  }
}
