import 'dart:convert';
import 'dart:math' as math;

import 'package:shared_preferences/shared_preferences.dart';

import '../../domain/entities/geo_point.dart';
import '../utils/geo_math.dart';
import 'smart_operations_suite_engine.dart';

// ============================================================================
// 1. WEATHER-AWARE ETA & PARCEL PROTECTION ADVISOR (KHÁCH HÀNG #1)
// ============================================================================

class WeatherEtaAssessment {
  const WeatherEtaAssessment({
    required this.severity,
    required this.extraEtaMinutes,
    required this.adjustedEtaMinutes,
    required this.suggestedWeatherFeeVnd,
    required this.needsWaterproofWrap,
    required this.headlineVi,
    required this.advisoryVi,
  });

  /// 'clear' | 'light_rain' | 'storm_or_heavy_rain'
  final String severity;
  final int extraEtaMinutes;
  final int adjustedEtaMinutes;
  final int suggestedWeatherFeeVnd;
  final bool needsWaterproofWrap;
  final String headlineVi;
  final String advisoryVi;

  bool get hasWeatherImpact => extraEtaMinutes > 0 || needsWaterproofWrap;
}

class WeatherEtaAdvisor {
  const WeatherEtaAdvisor._();

  static final _moistureSensitiveRegex = RegExp(
    r'(tài liệu|hồ sơ|giấy|sách|hộp giấy|carton|áo|quần|vải|điện tử|laptop|điện thoại|máy ảnh|bánh|đồ ăn)',
    caseSensitive: false,
  );

  static WeatherEtaAssessment evaluate({
    required double? rainNextHourMm,
    required double windSpeedMps,
    required int baseEtaMinutes,
    String packageDescription = '',
    String vehicleId = 'motorbike',
  }) {
    final rain = (rainNextHourMm ?? 0.0).clamp(0.0, 200.0);
    final windKmh = (windSpeedMps * 3.6).clamp(0.0, 200.0);
    final isCoveredVehicle =
        vehicleId == 'van' ||
        vehicleId == 'van_500' ||
        vehicleId == 'truck' ||
        vehicleId == 'truck_1t';
    final sensitiveItem = _moistureSensitiveRegex.hasMatch(packageDescription);

    if (rain >= 4.0 || windKmh >= 35.0) {
      final extra = isCoveredVehicle ? 9 : 15;
      return WeatherEtaAssessment(
        severity: 'storm_or_heavy_rain',
        extraEtaMinutes: extra,
        adjustedEtaMinutes: math.max(5, baseEtaMinutes) + extra,
        suggestedWeatherFeeVnd: 10000,
        needsWaterproofWrap: !isCoveredVehicle,
        headlineVi:
            'Mưa lớn ${rain.toStringAsFixed(1)} mm · Gió ${windKmh.round()} km/h (+$extra phút)',
        advisoryVi: isCoveredVehicle
            ? 'Thùng xe kín bảo vệ hàng khô ráo; thời gian di chuyển cộng biên độ mưa ngập +$extra phút.'
            : 'Khuyến nghị bọc túi chống nước 2 lớp cho kiện hàng và cộng dự phòng +$extra phút di chuyển an toàn.',
      );
    }

    if (rain >= 0.8 || windKmh >= 24.0) {
      final extra = isCoveredVehicle ? 4 : 7;
      return WeatherEtaAssessment(
        severity: 'light_rain',
        extraEtaMinutes: extra,
        adjustedEtaMinutes: math.max(5, baseEtaMinutes) + extra,
        suggestedWeatherFeeVnd: 5000,
        needsWaterproofWrap: !isCoveredVehicle && (rain >= 1.2 || sensitiveItem),
        headlineVi:
            'Mưa rào nhẹ ${rain.toStringAsFixed(1)} mm (+$extra phút dự phòng)',
        advisoryVi: sensitiveItem && !isCoveredVehicle
            ? 'Kiện hàng dễ thấm ẩm — nên bật ghi chú nhắc tài xế bọc nilon chống ẩm.'
            : 'Tuyến đường có mưa nhẹ, ETA đã cộng thêm +$extra phút sát thực tế.',
      );
    }

    return WeatherEtaAssessment(
      severity: 'clear',
      extraEtaMinutes: 0,
      adjustedEtaMinutes: math.max(5, baseEtaMinutes),
      suggestedWeatherFeeVnd: 0,
      needsWaterproofWrap: false,
      headlineVi: 'Thời tiết thuận lợi · Không phát sinh phụ phí mưa',
      advisoryVi:
          'Đường khô ráo, tốc độ giao hàng dự kiến giữ chuẩn ${math.max(5, baseEtaMinutes)} phút.',
    );
  }
}

// ============================================================================
// 2. LIVE MULTI-ORDER RADAR & EXPIRING PIN SHARE LINKS (KHÁCH HÀNG #2)
// ============================================================================

class LiveTrackedOrderItem {
  const LiveTrackedOrderItem({
    required this.orderId,
    required this.trackingCode,
    required this.status,
    required this.statusLabelVi,
    required this.progressFraction,
    required this.pickupAddress,
    required this.dropoffAddress,
    required this.recipientName,
    this.pickupPoint,
    this.dropoffPoint,
  });

  final String orderId;
  final String trackingCode;
  final String status;
  final String statusLabelVi;
  final double progressFraction;
  final String pickupAddress;
  final String dropoffAddress;
  final String recipientName;
  final GeoPoint? pickupPoint;
  final GeoPoint? dropoffPoint;
}

class ExpiringOrderShareLink {
  const ExpiringOrderShareLink({
    required this.trackingCode,
    required this.pinCode,
    required this.expiresAtIso,
    required this.expireOnPod,
    required this.shareUrl,
  });

  final String trackingCode;
  final String pinCode;
  final String expiresAtIso;
  final bool expireOnPod;
  final String shareUrl;

  bool isActiveAt(DateTime now, {String? currentOrderStatus}) {
    if (expireOnPod &&
        (currentOrderStatus == 'delivered' ||
            currentOrderStatus == 'cancelled' ||
            currentOrderStatus == 'returned')) {
      return false;
    }
    final exp = DateTime.tryParse(expiresAtIso);
    if (exp == null) return false;
    return exp.isAfter(now);
  }

  Map<String, dynamic> toJson() => {
        'tracking_code': trackingCode,
        'pin_code': pinCode,
        'expires_at': expiresAtIso,
        'expire_on_pod': expireOnPod,
        'share_url': shareUrl,
      };

  factory ExpiringOrderShareLink.fromJson(Map<String, dynamic> json) {
    return ExpiringOrderShareLink(
      trackingCode: '${json['tracking_code'] ?? ''}',
      pinCode: '${json['pin_code'] ?? ''}',
      expiresAtIso: '${json['expires_at'] ?? ''}',
      expireOnPod: json['expire_on_pod'] != false,
      shareUrl: '${json['share_url'] ?? ''}',
    );
  }
}

class MultiOrderShareEngine {
  const MultiOrderShareEngine._();

  static const liveStatuses = {
    'searching',
    'accepted',
    'arrivingPickup',
    'inTransit',
    'returning',
  };

  static List<LiveTrackedOrderItem> extractLiveOrders(
    List<Map<String, dynamic>> orders,
  ) {
    final result = <LiveTrackedOrderItem>[];
    for (final o in orders) {
      final st = '${o['status'] ?? ''}';
      if (!liveStatuses.contains(st)) continue;
      final details =
          o['details'] is Map ? Map<String, dynamic>.from(o['details'] as Map) : const <String, dynamic>{};
      final progress = switch (st) {
        'searching' => 0.18,
        'accepted' => 0.38,
        'arrivingPickup' => 0.54,
        'inTransit' => 0.80,
        'returning' => 0.65,
        _ => 0.50,
      };
      final label = switch (st) {
        'searching' => 'Đang tìm tài xế',
        'accepted' => 'Đã nhận chuyến',
        'arrivingPickup' => 'Đang đến lấy hàng',
        'inTransit' => 'Đang giao hàng',
        'returning' => 'Đang hoàn hàng',
        _ => st,
      };
      result.add(
        LiveTrackedOrderItem(
          orderId: '${o['id'] ?? o['tracking_code'] ?? ''}',
          trackingCode: '${o['tracking_code'] ?? o['id'] ?? 'CL-ORDER'}',
          status: st,
          statusLabelVi: label,
          progressFraction: progress,
          pickupAddress: '${details['pickup_address'] ?? 'Điểm lấy hàng'}',
          dropoffAddress: '${details['dropoff_address'] ?? 'Điểm giao hàng'}',
          recipientName: '${details['recipient_name'] ?? 'Người nhận'}',
          pickupPoint: _extractPt(details['pickup_lat'], details['pickup_lng']),
          dropoffPoint:
              _extractPt(details['dropoff_lat'], details['dropoff_lng']),
        ),
      );
    }
    return result;
  }

  static ExpiringOrderShareLink createShareLink({
    required String trackingCode,
    DateTime? now,
    Duration ttl = const Duration(hours: 6),
    bool expireOnPod = true,
    String baseOrigin = 'https://ghst.vn/track',
    String? fixedPin,
  }) {
    final ref = (now ?? DateTime.now()).toUtc();
    final exp = ref.add(ttl);
    final seed = trackingCode.codeUnits.fold<int>(17, (a, b) => (a * 31 + b) & 0x7fffffff);
    final pin = fixedPin ?? ((1000 + ((seed + ref.minute * 73) % 9000)).toString());
    final cleanCode = Uri.encodeQueryComponent(trackingCode);
    final expEpoch = (exp.millisecondsSinceEpoch ~/ 1000).toString();
    final url = '$baseOrigin?code=$cleanCode&pin=$pin&exp=$expEpoch';
    return ExpiringOrderShareLink(
      trackingCode: trackingCode,
      pinCode: pin,
      expiresAtIso: exp.toIso8601String(),
      expireOnPod: expireOnPod,
      shareUrl: url,
    );
  }
}

class ExpiringShareStore {
  const ExpiringShareStore._();
  static const _prefsKey = 'ghst_expiring_share_links_v1';

  static Future<List<ExpiringOrderShareLink>> loadActive({
    DateTime? now,
    Map<String, String> orderStatusByCode = const {},
  }) async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_prefsKey);
    if (raw == null || raw.isEmpty) return const [];
    final ref = now ?? DateTime.now();
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return const [];
      return decoded
          .whereType<Map>()
          .map((e) => ExpiringOrderShareLink.fromJson(Map<String, dynamic>.from(e)))
          .where(
            (link) => link.isActiveAt(
              ref,
              currentOrderStatus: orderStatusByCode[link.trackingCode],
            ),
          )
          .toList();
    } catch (_) {
      return const [];
    }
  }

  static Future<ExpiringOrderShareLink> generateAndSave({
    required String trackingCode,
    DateTime? now,
    Duration ttl = const Duration(hours: 6),
    bool expireOnPod = true,
  }) async {
    final existing = await loadActive(now: now);
    final created = MultiOrderShareEngine.createShareLink(
      trackingCode: trackingCode,
      now: now,
      ttl: ttl,
      expireOnPod: expireOnPod,
    );
    final next = [
      created,
      for (final item in existing)
        if (item.trackingCode != trackingCode) item,
    ];
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _prefsKey,
      jsonEncode([for (final item in next.take(25)) item.toJson()]),
    );
    return created;
  }

  static Future<List<ExpiringOrderShareLink>> revoke(String trackingCode) async {
    final existing = await loadActive();
    final next = existing.where((e) => e.trackingCode != trackingCode).toList();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _prefsKey,
      jsonEncode([for (final item in next) item.toJson()]),
    );
    return next;
  }
}

// ============================================================================
// 3. 1-TAP REORDER & RECURRING DELIVERY TEMPLATES (KHÁCH HÀNG #3)
// ============================================================================

class RecurringDeliveryTemplate {
  const RecurringDeliveryTemplate({
    required this.id,
    required this.title,
    required this.weekdays,
    required this.hour,
    required this.minute,
    required this.active,
    required this.initialDetails,
  });

  final String id;
  final String title;
  /// ISO weekdays 1 (Mon) .. 7 (Sun).
  final List<int> weekdays;
  final int hour;
  final int minute;
  final bool active;
  final Map<String, dynamic> initialDetails;

  String get timeLabel =>
      '${hour.toString().padLeft(2, '0')}:${minute.toString().padLeft(2, '0')}';

  String get weekdaysLabel {
    if (weekdays.length >= 7) return 'Mỗi ngày';
    if (weekdays.length == 5 &&
        weekdays.toSet().containsAll(const {1, 2, 3, 4, 5})) {
      return 'Thứ 2 – Thứ 6';
    }
    const map = {
      1: 'T2',
      2: 'T3',
      3: 'T4',
      4: 'T5',
      5: 'T6',
      6: 'T7',
      7: 'CN',
    };
    final sorted = [...weekdays]..sort();
    return sorted.map((d) => map[d] ?? 'T$d').join(', ');
  }

  DateTime nextPickupAt(DateTime from) {
    final validDays = weekdays.isEmpty ? const [1, 2, 3, 4, 5] : weekdays;
    for (var offset = 0; offset <= 7; offset++) {
      final candidateDate = DateTime(
        from.year,
        from.month,
        from.day + offset,
        hour,
        minute,
      );
      if (validDays.contains(candidateDate.weekday) &&
          candidateDate.isAfter(from)) {
        return candidateDate;
      }
    }
    return DateTime(from.year, from.month, from.day + 1, hour, minute);
  }

  RecurringDeliveryTemplate copyWith({bool? active}) =>
      RecurringDeliveryTemplate(
        id: id,
        title: title,
        weekdays: weekdays,
        hour: hour,
        minute: minute,
        active: active ?? this.active,
        initialDetails: initialDetails,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'weekdays': weekdays,
        'hour': hour,
        'minute': minute,
        'active': active,
        'initial_details': initialDetails,
      };

  factory RecurringDeliveryTemplate.fromJson(Map<String, dynamic> json) {
    final rawDays = (json['weekdays'] as List? ?? const [1, 2, 3, 4, 5])
        .map((e) => (e as num?)?.toInt() ?? 1)
        .where((d) => d >= 1 && d <= 7)
        .toSet()
        .toList()
      ..sort();
    return RecurringDeliveryTemplate(
      id: '${json['id'] ?? ''}',
      title: '${json['title'] ?? 'Lịch giao định kỳ'}',
      weekdays: rawDays.isEmpty ? const [1, 2, 3, 4, 5] : rawDays,
      hour: ((json['hour'] as num?)?.toInt() ?? 9).clamp(0, 23),
      minute: ((json['minute'] as num?)?.toInt() ?? 0).clamp(0, 59),
      active: json['active'] != false,
      initialDetails: json['initial_details'] is Map
          ? Map<String, dynamic>.from(json['initial_details'] as Map)
          : const {},
    );
  }
}

class RecurringDeliveryEngine {
  const RecurringDeliveryEngine._();

  static Map<String, dynamic> buildOrderLaunchDetails(
    RecurringDeliveryTemplate tpl, {
    DateTime? now,
  }) {
    final nextSlot = tpl.nextPickupAt(now ?? DateTime.now());
    return {
      ...tpl.initialDetails,
      'scheduled_at': nextSlot.toUtc().toIso8601String(),
      'scheduled_dispatch_lead_minutes': 15,
    };
  }

  static RecurringDeliveryTemplate fromOrder(
    Map<String, dynamic> order, {
    List<int> weekdays = const [1, 2, 3, 4, 5],
    int hour = 9,
    int minute = 0,
    String? customTitle,
  }) {
    final details =
        order['details'] is Map ? Map<String, dynamic>.from(order['details'] as Map) : const <String, dynamic>{};
    final recipient = '${details['recipient_name'] ?? 'Khách nhận'}'.trim();
    final desc = '${details['package_description'] ?? 'Kiện hàng'}'.trim();
    return RecurringDeliveryTemplate(
      id: 'rec-${order['tracking_code'] ?? DateTime.now().millisecondsSinceEpoch}',
      title: customTitle?.trim().isNotEmpty == true
          ? customTitle!.trim()
          : '$desc → $recipient',
      weekdays: weekdays,
      hour: hour,
      minute: minute,
      active: true,
      initialDetails: {
        for (final k in const [
          'pickup_address',
          'pickup_lat',
          'pickup_lng',
          'dropoff_address',
          'dropoff_lat',
          'dropoff_lng',
          'recipient_name',
          'recipient_phone',
          'package_description',
          'weight_kg',
          'service_type',
          'vehicle_type',
          'payment_method',
          'prefer_ev',
          'safe_drop',
          'safe_drop_instruction',
        ])
          if (details[k] != null) k: details[k],
        if (order['cod_amount'] != null) 'cod_amount': order['cod_amount'],
      },
    );
  }
}

class RecurringScheduleStore {
  const RecurringScheduleStore._();
  static const _prefsPrefix = 'ghst_recurring_schedules_v1:';

  static Future<List<RecurringDeliveryTemplate>> load(String userScope) async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString('$_prefsPrefix$userScope');
    if (raw == null || raw.isEmpty) return const [];
    try {
      final list = jsonDecode(raw);
      if (list is! List) return const [];
      return list
          .whereType<Map>()
          .map((e) => RecurringDeliveryTemplate.fromJson(Map<String, dynamic>.from(e)))
          .toList();
    } catch (_) {
      return const [];
    }
  }

  static Future<List<RecurringDeliveryTemplate>> upsert(
    String userScope,
    RecurringDeliveryTemplate item,
  ) async {
    final current = await load(userScope);
    final next = [
      item,
      for (final existing in current)
        if (existing.id != item.id) existing,
    ];
    await _save(userScope, next);
    return next;
  }

  static Future<List<RecurringDeliveryTemplate>> toggleActive(
    String userScope,
    String id,
    bool active,
  ) async {
    final current = await load(userScope);
    final next = [
      for (final item in current)
        item.id == id ? item.copyWith(active: active) : item,
    ];
    await _save(userScope, next);
    return next;
  }

  static Future<List<RecurringDeliveryTemplate>> remove(
    String userScope,
    String id,
  ) async {
    final current = await load(userScope);
    final next = current.where((e) => e.id != id).toList();
    await _save(userScope, next);
    return next;
  }

  static Future<void> _save(
    String userScope,
    List<RecurringDeliveryTemplate> items,
  ) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      '$_prefsPrefix$userScope',
      jsonEncode([for (final item in items.take(20)) item.toJson()]),
    );
  }
}

// ============================================================================
// 4. VIETNAMESE VOICE GUIDANCE & HANDS-FREE DRIVER COPILOT (TÀI XẾ #4)
// ============================================================================

class VoiceGuidanceCue {
  const VoiceGuidanceCue({
    required this.maneuverLabelVi,
    required this.spokenScriptVi,
    required this.distanceMeters,
    required this.nextActionHintVi,
  });

  final String maneuverLabelVi;
  final String spokenScriptVi;
  final int distanceMeters;
  final String nextActionHintVi;
}

class VoiceGuidanceEngine {
  const VoiceGuidanceEngine._();

  static VoiceGuidanceCue buildNavigationCue({
    required GeoPoint driverPoint,
    required Map<String, dynamic>? activeOrder,
    int? incomingQueueCount,
  }) {
    if (activeOrder == null) {
      final count = incomingQueueCount ?? 0;
      return VoiceGuidanceCue(
        maneuverLabelVi: 'Sẵn sàng nhận cuốc rảnh tay',
        spokenScriptVi: count > 0
            ? 'Đang có $count đơn chờ nhận quanh vị trí của bạn. Chạm nút lớn để nhận chuyến gần nhất.'
            : 'Chế độ rảnh tay đang bật. Hệ thống sẽ đọc to ngay khi có cuốc mới trong bán kính.',
        distanceMeters: 0,
        nextActionHintVi: count > 0 ? 'Nhận cuốc gần nhất' : 'Đang quét radar',
      );
    }

    final status = '${activeOrder['status'] ?? 'accepted'}';
    final details = activeOrder['details'] is Map
        ? Map<String, dynamic>.from(activeOrder['details'] as Map)
        : const <String, dynamic>{};
    final goingToPickup =
        status == 'accepted' || status == 'arrivingPickup' || status == 'searching';
    final targetAddress = goingToPickup
        ? '${details['pickup_address'] ?? 'điểm lấy hàng'}'
        : '${details['dropoff_address'] ?? 'điểm giao hàng'}';
    final targetPt = goingToPickup
        ? _extractPt(details['pickup_lat'], details['pickup_lng'])
        : _extractPt(details['dropoff_lat'], details['dropoff_lng']);

    final dist = targetPt == null
        ? 450
        : GeoMath.distanceMeters(driverPoint, targetPt).round();
    final directionVi = targetPt == null
        ? 'đi thẳng theo lộ trình'
        : _bearingDirectionVi(driverPoint, targetPt);

    final distText = dist >= 1000
        ? '${(dist / 1000.0).toStringAsFixed(1)} ki-lô-mét'
        : '$dist mét';
    final phaseVi = goingToPickup ? 'điểm lấy hàng' : 'điểm giao hàng';
    final podHint = !goingToPickup && dist <= 120
        ? ' Đã vào vùng 100 mét, sẵn sàng chụp ảnh bàn giao POD.'
        : '';

    return VoiceGuidanceCue(
      maneuverLabelVi:
          'Còn ${dist >= 1000 ? '${(dist / 1000.0).toStringAsFixed(1)} km' : '$dist m'} · $directionVi',
      spokenScriptVi:
          'Còn $distText, $directionVi tới $phaseVi tại $targetAddress.$podHint',
      distanceMeters: dist,
      nextActionHintVi: switch (status) {
        'accepted' => 'Đã đến lấy hàng',
        'arrivingPickup' => 'Đã lấy hàng',
        'inTransit' => 'Giao thành công (POD)',
        _ => 'Cập nhật tiến độ',
      },
    );
  }

  static String _bearingDirectionVi(GeoPoint from, GeoPoint to) {
    final dLat = to.latitude - from.latitude;
    final dLng = to.longitude - from.longitude;
    final angle = (math.atan2(dLng, dLat) * 180.0 / math.pi + 360.0) % 360.0;
    if (angle >= 315 || angle < 45) return 'đi thẳng hướng Bắc';
    if (angle < 135) return 'rẽ hướng Đông';
    if (angle < 225) return 'đi hướng Nam';
    return 'rẽ hướng Tây';
  }
}

// ============================================================================
// 5. DRIVER DEMAND HEATMAP & PEAK-HOUR RADAR (TÀI XẾ #5)
// ============================================================================

class DemandHotspotZone {
  const DemandHotspotZone({
    required this.zoneId,
    required this.zoneName,
    required this.center,
    required this.activeOrders,
    required this.intensity,
    required this.surgeMultiplier,
    required this.distanceFromDriverKm,
  });

  final String zoneId;
  final String zoneName;
  final GeoPoint center;
  final int activeOrders;
  /// Normalized 0.0 .. 1.0
  final double intensity;
  final double surgeMultiplier;
  final double distanceFromDriverKm;
}

class DriverDemandHeatmapSummary {
  const DriverDemandHeatmapSummary({
    required this.zones,
    required this.recommendedZone,
    required this.peakWindowBannerVi,
  });

  final List<DemandHotspotZone> zones;
  final DemandHotspotZone? recommendedZone;
  final String peakWindowBannerVi;
}

class DriverDemandHeatmapEngine {
  const DriverDemandHeatmapEngine._();

  static const _canonicalZones = <({String id, String name, GeoPoint center, List<String> aliases})>[
    (
      id: 'q1',
      name: 'Quận 1 · Trung tâm',
      center: GeoPoint(latitude: 10.7756, longitude: 106.7004),
      aliases: ['quận 1', 'q1', 'bến thành', 'nguyễn huệ', 'lê lợi'],
    ),
    (
      id: 'binh_thanh',
      name: 'Bình Thạnh · Landmark',
      center: GeoPoint(latitude: 10.8015, longitude: 106.7147),
      aliases: ['bình thạnh', 'landmark', 'điện biên phủ', 'hàng xanh'],
    ),
    (
      id: 'thu_duc',
      name: 'TP. Thủ Đức · Thảo Điền',
      center: GeoPoint(latitude: 10.8230, longitude: 106.7580),
      aliases: ['thủ đức', 'thảo điền', 'võ văn ngân', 'quận 2', 'quận 9'],
    ),
    (
      id: 'tan_binh',
      name: 'Tân Bình · Sân bay',
      center: GeoPoint(latitude: 10.8014, longitude: 106.6526),
      aliases: ['tân bình', 'trường sơn', 'cộng hòa', 'tân sơn nhất'],
    ),
    (
      id: 'quan_7',
      name: 'Quận 7 · Phú Mỹ Hưng',
      center: GeoPoint(latitude: 10.7324, longitude: 106.7215),
      aliases: ['quận 7', 'q7', 'phú mỹ hưng', 'nguyễn thị thập'],
    ),
  ];

  static DriverDemandHeatmapSummary evaluate({
    required List<Map<String, dynamic>> orders,
    required GeoPoint driverPoint,
    DateTime? now,
  }) {
    final counts = <String, int>{for (final z in _canonicalZones) z.id: 0};

    for (final order in orders) {
      final st = '${order['status'] ?? ''}';
      if (st != 'searching' && st != 'accepted' && st != 'arrivingPickup') {
        continue;
      }
      final details = order['details'] is Map
          ? Map<String, dynamic>.from(order['details'] as Map)
          : const <String, dynamic>{};
      final pickupPt = _extractPt(details['pickup_lat'], details['pickup_lng']);
      final addr = '${details['pickup_address'] ?? ''}'.toLowerCase();

      String? matchedId;
      for (final z in _canonicalZones) {
        if (z.aliases.any(addr.contains)) {
          matchedId = z.id;
          break;
        }
      }
      if (matchedId == null && pickupPt != null) {
        var bestDist = double.infinity;
        for (final z in _canonicalZones) {
          final d = GeoMath.distanceMeters(pickupPt, z.center);
          if (d < bestDist) {
            bestDist = d;
            matchedId = z.id;
          }
        }
      }
      matchedId ??= 'q1';
      counts[matchedId] = (counts[matchedId] ?? 0) + 1;
    }

    final maxCount = math.max(1, counts.values.fold<int>(0, math.max));
    final zones = <DemandHotspotZone>[];
    for (final z in _canonicalZones) {
      final c = counts[z.id] ?? 0;
      final surge = c >= 4 ? 1.4 : (c >= 2 ? 1.2 : 1.0);
      final distKm = GeoMath.distanceMeters(driverPoint, z.center) / 1000.0;
      zones.add(
        DemandHotspotZone(
          zoneId: z.id,
          zoneName: z.name,
          center: z.center,
          activeOrders: c,
          intensity: (c / maxCount).clamp(0.0, 1.0),
          surgeMultiplier: surge,
          distanceFromDriverKm: distKm,
        ),
      );
    }

    zones.sort((a, b) {
      final cmp = b.activeOrders.compareTo(a.activeOrders);
      if (cmp != 0) return cmp;
      return a.distanceFromDriverKm.compareTo(b.distanceFromDriverKm);
    });

    final ref = now ?? DateTime.now();
    final h = ref.hour;
    final isPeak = (h >= 11 && h <= 13) || (h >= 17 && h <= 20);
    final top = zones.firstWhere(
      (z) => z.activeOrders > 0,
      orElse: () => zones.first,
    );

    return DriverDemandHeatmapSummary(
      zones: zones,
      recommendedZone: top,
      peakWindowBannerVi: isPeak
          ? 'Đang trong Khung Giờ Vàng cao điểm · Ưu tiên bám ${top.zoneName}'
          : 'Mật độ ổn định · Điểm nóng gần nhất: ${top.zoneName} (${top.distanceFromDriverKm.toStringAsFixed(1)} km)',
    );
  }
}

// ============================================================================
// 6. DRIVER NET PROFIT & FUEL / EV OPERATING COST TRACKER (TÀI XẾ #6)
// ============================================================================

class DriverNetProfitReport {
  const DriverNetProfitReport({
    required this.completedTrips,
    required this.totalDistanceKm,
    required this.grossRevenue80Vnd,
    required this.questBonusVnd,
    required this.estimatedEnergyCostVnd,
    required this.netProfitVnd,
    required this.profitMarginPct,
    required this.vehicleCostRatePerKmVnd,
    required this.co2SavedGrams,
  });

  final int completedTrips;
  final double totalDistanceKm;
  final int grossRevenue80Vnd;
  final int questBonusVnd;
  final int estimatedEnergyCostVnd;
  final int netProfitVnd;
  final double profitMarginPct;
  final int vehicleCostRatePerKmVnd;
  final int co2SavedGrams;
}

class DriverNetProfitCalculator {
  const DriverNetProfitCalculator._();

  static int costPerKmForVehicle(String vehicleId) {
    final v = vehicleId.toLowerCase();
    if (v.contains('ev')) return 220;
    if (v.contains('truck')) return 2600;
    if (v.contains('van')) return 1850;
    return 650; // motorbike petrol + maintenance
  }

  static DriverNetProfitReport evaluate({
    required List<Map<String, dynamic>> orders,
    required String driverUserId,
    String vehicleId = 'motorbike',
    int questBonusVnd = 0,
  }) {
    var trips = 0;
    var totalMeters = 0.0;
    var gross80 = 0;

    for (final o in orders) {
      if ('${o['driver_id'] ?? ''}' != driverUserId) continue;
      if ('${o['status'] ?? ''}' != 'delivered') continue;
      trips++;
      final fee = ((o['shipping_fee'] as num?) ?? (o['payable_fee'] as num?) ?? 0).toDouble();
      final earning = (o['estimated_earning'] as num?)?.toInt() ?? (fee * 0.80).round();
      gross80 += earning;

      final distM = (o['distance_meters'] as num?)?.toDouble();
      if (distM != null && distM > 0) {
        totalMeters += distM;
      } else {
        final details = o['details'] is Map ? o['details'] as Map : const {};
        final p1 = _extractPt(details['pickup_lat'], details['pickup_lng']);
        final p2 = _extractPt(details['dropoff_lat'], details['dropoff_lng']);
        totalMeters += (p1 != null && p2 != null)
            ? GeoMath.distanceMeters(p1, p2) * 1.25
            : 3500.0;
      }
    }

    final totalKm = totalMeters / 1000.0;
    final ratePerKm = costPerKmForVehicle(vehicleId);
    // Include ~18% deadhead / pickup approach distance factor
    final energyCost = (totalKm * 1.18 * ratePerKm).round();
    final totalIncome = gross80 + questBonusVnd;
    final net = totalIncome - energyCost;
    final margin = totalIncome <= 0
        ? 0.0
        : ((net / totalIncome) * 100.0).clamp(-100.0, 100.0);
    final isEv = vehicleId.toLowerCase().contains('ev');
    final co2Saved = isEv ? (totalKm * 72).round() : 0;

    return DriverNetProfitReport(
      completedTrips: trips,
      totalDistanceKm: totalKm,
      grossRevenue80Vnd: gross80,
      questBonusVnd: questBonusVnd,
      estimatedEnergyCostVnd: energyCost,
      netProfitVnd: net,
      profitMarginPct: margin,
      vehicleCostRatePerKmVnd: ratePerKm,
      co2SavedGrams: co2Saved,
    );
  }
}

// ============================================================================
// 7. ADMIN PRICING WHAT-IF SIMULATOR (QUẢN TRỊ VIÊN #7)
// ============================================================================

class PricingWhatIfResult {
  const PricingWhatIfResult({
    required this.sampleOrderCount,
    required this.baselineGmvVnd,
    required this.simulatedGmvVnd,
    required this.baselinePlatformNetVnd,
    required this.simulatedPlatformNetVnd,
    required this.simulatedAvgDriverTripVnd,
    required this.gmvDeltaPct,
    required this.platformNetDeltaPct,
  });

  final int sampleOrderCount;
  final int baselineGmvVnd;
  final int simulatedGmvVnd;
  final int baselinePlatformNetVnd;
  final int simulatedPlatformNetVnd;
  final int simulatedAvgDriverTripVnd;
  final double gmvDeltaPct;
  final double platformNetDeltaPct;
}

class PricingWhatIfSimulator {
  const PricingWhatIfSimulator._();

  static PricingWhatIfResult simulate({
    required List<Map<String, dynamic>> historicalOrders,
    required int currentBaseFeeVnd,
    required int currentPerKmVnd,
    required int candidateBaseFeeVnd,
    required int candidatePerKmVnd,
    int candidateDriverSharePct = 80,
    int candidateGeofenceAddonVnd = 0,
  }) {
    final share = (candidateDriverSharePct.clamp(50, 95)) / 100.0;
    final activeSample = historicalOrders
        .where((o) => '${o['status'] ?? ''}' != 'cancelled')
        .toList();

    // Provide deterministic 10-order benchmark cohort when historical list is empty
    final effectiveCount = activeSample.isEmpty ? 10 : activeSample.length;
    var baseGmv = 0;
    var simGmv = 0;

    if (activeSample.isEmpty) {
      for (var i = 0; i < 10; i++) {
        final km = 2.0 + i * 1.1; // 2.0 km .. 11.9 km
        final extraKm = math.max(0.0, km - 2.0).ceil();
        baseGmv += currentBaseFeeVnd + extraKm * currentPerKmVnd;
        simGmv += candidateBaseFeeVnd +
            extraKm * candidatePerKmVnd +
            candidateGeofenceAddonVnd;
      }
    } else {
      for (final o in activeSample) {
        final recordedFee = ((o['shipping_fee'] as num?) ?? 25000).toInt();
        final distM = ((o['distance_meters'] as num?) ?? 4200).toDouble();
        final extraKm = math.max(0.0, (distM / 1000.0) - 2.0).ceil();
        final baseOrderFee = recordedFee > 0
            ? recordedFee
            : (currentBaseFeeVnd + extraKm * currentPerKmVnd);
        final deltaFromPolicy =
            (candidateBaseFeeVnd - currentBaseFeeVnd) +
            extraKm * (candidatePerKmVnd - currentPerKmVnd) +
            candidateGeofenceAddonVnd;
        baseGmv += baseOrderFee;
        simGmv += math.max(10000, baseOrderFee + deltaFromPolicy);
      }
    }

    final basePlatform = (baseGmv * 0.20).round();
    final simDriverTotal = (simGmv * share).round();
    final simPlatform = simGmv - simDriverTotal;
    final gmvDelta = baseGmv <= 0 ? 0.0 : ((simGmv - baseGmv) / baseGmv) * 100.0;
    final platDelta = basePlatform <= 0
        ? 0.0
        : ((simPlatform - basePlatform) / basePlatform) * 100.0;

    return PricingWhatIfResult(
      sampleOrderCount: effectiveCount,
      baselineGmvVnd: baseGmv,
      simulatedGmvVnd: simGmv,
      baselinePlatformNetVnd: basePlatform,
      simulatedPlatformNetVnd: simPlatform,
      simulatedAvgDriverTripVnd: (simDriverTotal / effectiveCount).round(),
      gmvDeltaPct: gmvDelta,
      platformNetDeltaPct: platDelta,
    );
  }
}

// ============================================================================
// 8. ADMIN DRIVER RELIABILITY SCORE & PRIORITY TIER (QUẢN TRỊ VIÊN #8)
// ============================================================================

class DriverReliabilityProfile {
  const DriverReliabilityProfile({
    required this.driverId,
    required this.driverName,
    required this.completedCount,
    required this.failedOrCancelledCount,
    required this.delayedCount,
    required this.score,
    required this.tierLabelVi,
    required this.needsCoachingAlert,
  });

  final String driverId;
  final String driverName;
  final int completedCount;
  final int failedOrCancelledCount;
  final int delayedCount;
  /// 0 .. 100
  final int score;
  /// 'Hạng Vàng • Ưu tiên vòng 1' | 'Hạng Bạc • Tiêu chuẩn' | 'Hạng Đồng • Cần giám sát'
  final String tierLabelVi;
  final bool needsCoachingAlert;
}

class DriverReliabilityScorer {
  const DriverReliabilityScorer._();

  static List<DriverReliabilityProfile> evaluateDrivers({
    required List<Map<String, dynamic>> orders,
    Map<String, Map<String, dynamic>> driverByOrderId = const {},
    DateTime? now,
  }) {
    final refNow = now ?? DateTime.now();
    final grouped = <String, List<Map<String, dynamic>>>{};
    final names = <String, String>{};

    for (final o in orders) {
      final dId = '${o['driver_id'] ?? ''}'.trim();
      if (dId.isEmpty) continue;
      grouped.putIfAbsent(dId, () => <Map<String, dynamic>>[]).add(o);
      final orderId = '${o['id'] ?? ''}';
      final profile = o['driver_profile'] is Map
          ? o['driver_profile'] as Map
          : driverByOrderId[orderId];
      final fullName = '${profile?['full_name'] ?? ''}'.trim();
      if (fullName.isNotEmpty) {
        names[dId] = fullName;
      }
    }

    final profiles = <DriverReliabilityProfile>[];
    for (final entry in grouped.entries) {
      final dId = entry.key;
      final list = entry.value;
      var delivered = 0;
      var failed = 0;
      var delayed = 0;

      for (final o in list) {
        final st = '${o['status'] ?? ''}';
        if (st == 'delivered') delivered++;
        if (st == 'failed' || st == 'cancelled' || st == 'returning') failed++;
        final ts = DateTime.tryParse('${o['updated_at'] ?? o['created_at'] ?? ''}');
        if ((st == 'accepted' || st == 'arrivingPickup' || st == 'inTransit') &&
            ts != null &&
            refNow.difference(ts).inMinutes > 25) {
          delayed++;
        }
      }

      final rawScore = 82 + (delivered * 4) - (failed * 14) - (delayed * 9);
      final score = rawScore.clamp(25, 100);
      final tier = score >= 85
          ? 'Hạng Vàng • Ưu tiên vòng 1'
          : score >= 68
          ? 'Hạng Bạc • Tiêu chuẩn'
          : 'Hạng Đồng • Cần giám sát';

      profiles.add(
        DriverReliabilityProfile(
          driverId: dId,
          driverName:
              names[dId] ?? 'Tài xế #${dId.substring(0, math.min(6, dId.length))}',
          completedCount: delivered,
          failedOrCancelledCount: failed,
          delayedCount: delayed,
          score: score,
          tierLabelVi: tier,
          needsCoachingAlert: score < 68 || failed >= 2,
        ),
      );
    }

    profiles.sort((a, b) => b.score.compareTo(a.score));
    return profiles;
  }
}

// ============================================================================
// 9. ADMIN 3-WAY FINANCIAL RECONCILIATION & AUDIT CSV (QUẢN TRỊ VIÊN #9)
// ============================================================================

class ReconciliationRow {
  const ReconciliationRow({
    required this.trackingCode,
    required this.orderStatus,
    required this.expectedShippingFeeVnd,
    required this.collectedShippingFeeVnd,
    required this.expectedCodVnd,
    required this.collectedCodVnd,
    required this.driverWallet80Vnd,
    required this.platformShare20Vnd,
    required this.auditState,
    required this.auditNoteVi,
  });

  final String trackingCode;
  final String orderStatus;
  final int expectedShippingFeeVnd;
  final int collectedShippingFeeVnd;
  final int expectedCodVnd;
  final int collectedCodVnd;
  final int driverWallet80Vnd;
  final int platformShare20Vnd;
  /// 'matched' | 'pending_settlement' | 'discrepancy'
  final String auditState;
  final String auditNoteVi;
}

class ThreeWayReconciliationReport {
  const ThreeWayReconciliationReport({
    required this.rows,
    required this.totalExpectedFeeVnd,
    required this.totalCollectedFeeVnd,
    required this.totalExpectedCodVnd,
    required this.totalCollectedCodVnd,
    required this.totalDriver80Vnd,
    required this.totalPlatform20Vnd,
    required this.discrepancyCount,
    required this.pendingCount,
  });

  final List<ReconciliationRow> rows;
  final int totalExpectedFeeVnd;
  final int totalCollectedFeeVnd;
  final int totalExpectedCodVnd;
  final int totalCollectedCodVnd;
  final int totalDriver80Vnd;
  final int totalPlatform20Vnd;
  final int discrepancyCount;
  final int pendingCount;
}

class ThreeWayReconciliationEngine {
  const ThreeWayReconciliationEngine._();

  static ThreeWayReconciliationReport audit(List<Map<String, dynamic>> orders) {
    final rows = <ReconciliationRow>[];
    var expFeeTotal = 0;
    var colFeeTotal = 0;
    var expCodTotal = 0;
    var colCodTotal = 0;
    var drv80Total = 0;
    var plat20Total = 0;
    var discrepancies = 0;
    var pendings = 0;

    for (final o in orders) {
      final st = '${o['status'] ?? ''}';
      if (st == 'cancelled') continue;
      final code = '${o['tracking_code'] ?? o['id'] ?? 'CL-NA'}';
      final shippingGross = ((o['shipping_fee'] as num?) ?? 0).toInt();
      final payableFee =
          ((o['payable_fee'] as num?) ?? (o['shipping_fee'] as num?) ?? 0).toInt();
      final payStatus = '${o['payment_status'] ?? 'UNPAID'}'.toUpperCase();
      final cashColFee = ((o['cash_collected_fee'] as num?) ?? 0).toInt();
      final collectedFee = payStatus == 'PAID'
          ? math.max(payableFee, cashColFee)
          : cashColFee;

      final expCod = ((o['cod_amount'] as num?) ?? 0).toInt();
      final colCod = ((o['cash_collected_cod'] as num?) ?? 0).toInt();

      final drv80 = (shippingGross * 0.80).round();
      final plat20 = shippingGross - drv80;

      String state = 'matched';
      String note = 'Khớp 3 chiều (Cước · COD · Ví 80/20)';

      if (st == 'delivered') {
        final feeShort = collectedFee < payableFee;
        final codShort = colCod < expCod;
        if (feeShort || codShort) {
          state = 'discrepancy';
          discrepancies++;
          note = [
            if (feeShort) 'Chưa thu đủ cước (${payableFee - collectedFee}đ)',
            if (codShort) 'Lệch thu hộ COD (${expCod - colCod}đ)',
          ].join(' · ');
        }
      } else {
        if (collectedFee < payableFee || colCod < expCod) {
          state = 'pending_settlement';
          pendings++;
          note = 'Đơn đang vận hành · Chờ hoàn tất đối soát';
        }
      }

      expFeeTotal += payableFee;
      colFeeTotal += collectedFee;
      expCodTotal += expCod;
      colCodTotal += colCod;
      drv80Total += drv80;
      plat20Total += plat20;

      rows.add(
        ReconciliationRow(
          trackingCode: code,
          orderStatus: st,
          expectedShippingFeeVnd: payableFee,
          collectedShippingFeeVnd: collectedFee,
          expectedCodVnd: expCod,
          collectedCodVnd: colCod,
          driverWallet80Vnd: drv80,
          platformShare20Vnd: plat20,
          auditState: state,
          auditNoteVi: note,
        ),
      );
    }

    return ThreeWayReconciliationReport(
      rows: rows,
      totalExpectedFeeVnd: expFeeTotal,
      totalCollectedFeeVnd: colFeeTotal,
      totalExpectedCodVnd: expCodTotal,
      totalCollectedCodVnd: colCodTotal,
      totalDriver80Vnd: drv80Total,
      totalPlatform20Vnd: plat20Total,
      discrepancyCount: discrepancies,
      pendingCount: pendings,
    );
  }

  static String buildAuditCsv(
    ThreeWayReconciliationReport report, {
    DateTime? generatedAt,
  }) {
    final ts = (generatedAt ?? DateTime.now()).toIso8601String();
    final buf = StringBuffer()
      ..writeln(
        'tracking_code,status,expected_fee_vnd,collected_fee_vnd,expected_cod_vnd,collected_cod_vnd,driver_80_vnd,platform_20_vnd,audit_state,audit_note,generated_at',
      );
    for (final r in report.rows) {
      final safeNote = r.auditNoteVi.replaceAll(',', ';');
      buf.writeln(
        '${r.trackingCode},${r.orderStatus},${r.expectedShippingFeeVnd},${r.collectedShippingFeeVnd},${r.expectedCodVnd},${r.collectedCodVnd},${r.driverWallet80Vnd},${r.platformShare20Vnd},${r.auditState},$safeNote,$ts',
      );
    }
    return buf.toString();
  }
}

// ============================================================================
// 10. HAZARD-AWARE SMART ROUTING & ETA PENALTY (NỀN TẢNG GPS #10)
// ============================================================================

class RouteHazardImpact {
  const RouteHazardImpact({
    required this.intersectingHazards,
    required this.extraDelayMinutes,
    required this.hasTruckBanConflict,
    required this.detourWaypoint,
    required this.advisoryVi,
  });

  final List<CommunityHazardPin> intersectingHazards;
  final int extraDelayMinutes;
  final bool hasTruckBanConflict;
  final GeoPoint? detourWaypoint;
  final String advisoryVi;

  bool get hasHazard => intersectingHazards.isNotEmpty;
}

class HazardAwareRoutingEngine {
  const HazardAwareRoutingEngine._();

  /// Corridor half-width around the A -> B segment (meters).
  static const double corridorThresholdMeters = 650.0;

  static RouteHazardImpact evaluateRoute({
    required GeoPoint pickup,
    required GeoPoint dropoff,
    required List<CommunityHazardPin> activeHazards,
    String vehicleId = 'motorbike',
  }) {
    if (activeHazards.isEmpty) {
      return const RouteHazardImpact(
        intersectingHazards: [],
        extraDelayMinutes: 0,
        hasTruckBanConflict: false,
        detourWaypoint: null,
        advisoryVi: 'Hành lang tuyến A → B thông thoáng, không có ghim kẹt xe/ngập.',
      );
    }

    final hits = <CommunityHazardPin>[];
    var delay = 0;
    var truckConflict = false;
    final isHeavy =
        vehicleId.contains('truck') || vehicleId.contains('van');

    for (final pin in activeHazards) {
      final pinPt = GeoPoint(latitude: pin.latitude, longitude: pin.longitude);
      final distToCorridor = _pointToSegmentMeters(pinPt, pickup, dropoff);
      if (distToCorridor <= corridorThresholdMeters) {
        hits.add(pin);
        delay += switch (pin.kind) {
          'flood' => 14,
          'traffic_jam' => 8,
          'truck_ban' => isHeavy ? 18 : 4,
          _ => 6,
        };
        if (pin.kind == 'truck_ban' && isHeavy) {
          truckConflict = true;
        }
      }
    }

    if (hits.isEmpty) {
      return const RouteHazardImpact(
        intersectingHazards: [],
        extraDelayMinutes: 0,
        hasTruckBanConflict: false,
        detourWaypoint: null,
        advisoryVi: 'Tuyến đường không đi qua các điểm cảnh báo giao thông hiện tại.',
      );
    }

    // Compute a lateral ~0.0065 deg (~720 m) bypass waypoint perpendicular to A->B
    final midLat = (pickup.latitude + dropoff.latitude) / 2.0;
    final midLng = (pickup.longitude + dropoff.longitude) / 2.0;
    final dLat = dropoff.latitude - pickup.latitude;
    final dLng = dropoff.longitude - pickup.longitude;
    final norm = math.sqrt(dLat * dLat + dLng * dLng);
    final detour = norm < 1e-6
        ? GeoPoint(latitude: midLat + 0.006, longitude: midLng + 0.006)
        : GeoPoint(
            latitude: midLat + (-dLng / norm) * 0.0065,
            longitude: midLng + (dLat / norm) * 0.0065,
          );

    final labels = hits.map((h) => h.kindLabel).toSet().join(', ');
    return RouteHazardImpact(
      intersectingHazards: hits,
      extraDelayMinutes: delay,
      hasTruckBanConflict: truckConflict,
      detourWaypoint: detour,
      advisoryVi: truckConflict
          ? 'Cảnh báo CẤM TẢI trên tuyến ($labels) — khuyến nghị vòng qua mốc tránh (${detour.latitude.toStringAsFixed(4)}, ${detour.longitude.toStringAsFixed(4)}), +$delay phút.'
          : 'Phát hiện ${hits.length} điểm cảnh báo trên tuyến ($labels) · Dự phòng +$delay phút & gợi ý hướng vòng né điểm nghẽn.',
    );
  }

  static double _pointToSegmentMeters(GeoPoint p, GeoPoint a, GeoPoint b) {
    final ax = a.longitude;
    final ay = a.latitude;
    final bx = b.longitude;
    final by = b.latitude;
    final px = p.longitude;
    final py = p.latitude;

    final dx = bx - ax;
    final dy = by - ay;
    final lenSq = dx * dx + dy * dy;
    if (lenSq <= 1e-12) return GeoMath.distanceMeters(p, a);
    final t = (((px - ax) * dx + (py - ay) * dy) / lenSq).clamp(0.0, 1.0);
    final proj = GeoPoint(latitude: ay + t * dy, longitude: ax + t * dx);
    return GeoMath.distanceMeters(p, proj);
  }
}

// ============================================================================
// 11. AI PARCEL VISION & VEHICLE / INSURANCE ADVISOR (AI #11)
// ============================================================================

class AiParcelRecommendation {
  const AiParcelRecommendation({
    required this.presetId,
    required this.categoryLabelVi,
    required this.recommendedVehicleId,
    required this.recommendedVehicleLabelVi,
    required this.estimatedWeightKg,
    required this.lengthCm,
    required this.widthCm,
    required this.heightCm,
    required this.suggestedDeclaredValueVnd,
    required this.preferEv,
    required this.handlingNoteVi,
  });

  final String presetId;
  final String categoryLabelVi;
  final String recommendedVehicleId;
  final String recommendedVehicleLabelVi;
  final double estimatedWeightKg;
  final int lengthCm;
  final int widthCm;
  final int heightCm;
  final int suggestedDeclaredValueVnd;
  final bool preferEv;
  final String handlingNoteVi;
}

class AiParcelAdvisorEngine {
  const AiParcelAdvisorEngine._();

  static const presets = <AiParcelRecommendation>[
    AiParcelRecommendation(
      presetId: 'docs',
      categoryLabelVi: 'Hồ sơ / Tài liệu mỏng',
      recommendedVehicleId: 'ev_scooter',
      recommendedVehicleLabelVi: 'Xe máy điện EV',
      estimatedWeightKg: 0.8,
      lengthCm: 32,
      widthCm: 24,
      heightCm: 5,
      suggestedDeclaredValueVnd: 500000,
      preferEv: true,
      handlingNoteVi: 'Bọc bìa chống ẩm, không gập gãy hồ sơ.',
    ),
    AiParcelRecommendation(
      presetId: 'food_box',
      categoryLabelVi: 'Thực phẩm / Quà biếu',
      recommendedVehicleId: 'ev_scooter',
      recommendedVehicleLabelVi: 'Xe máy điện EV (Túi giữ nhiệt)',
      estimatedWeightKg: 3.5,
      lengthCm: 35,
      widthCm: 30,
      heightCm: 25,
      suggestedDeclaredValueVnd: 800000,
      preferEv: true,
      handlingNoteVi: 'Giữ thẳng đứng trong thùng giữ nhiệt, giao nhanh.',
    ),
    AiParcelRecommendation(
      presetId: 'electronics',
      categoryLabelVi: 'Điện tử / Hàng dễ vỡ',
      recommendedVehicleId: 'motorbike',
      recommendedVehicleLabelVi: 'Xe máy tiêu chuẩn (Chằng chống sốc)',
      estimatedWeightKg: 4.5,
      lengthCm: 42,
      widthCm: 32,
      heightCm: 22,
      suggestedDeclaredValueVnd: 8000000,
      preferEv: false,
      handlingNoteVi: 'Hàng dễ vỡ giá trị cao — bật khai giá bảo hiểm & POD.',
    ),
    AiParcelRecommendation(
      presetId: 'carton_batch',
      categoryLabelVi: 'Thùng Carton lớn (30–120 kg)',
      recommendedVehicleId: 'van',
      recommendedVehicleLabelVi: 'Xe Van 500 kg',
      estimatedWeightKg: 45.0,
      lengthCm: 80,
      widthCm: 60,
      heightCm: 55,
      suggestedDeclaredValueVnd: 5000000,
      preferEv: false,
      handlingNoteVi: 'Xếp sàn phẳng xe Van kín mưa, cần hỗ trợ bốc xếp.',
    ),
    AiParcelRecommendation(
      presetId: 'bulky_furniture',
      categoryLabelVi: 'Nội thất / Máy móc cồng kềnh',
      recommendedVehicleId: 'truck',
      recommendedVehicleLabelVi: 'Xe tải nhẹ 1 tấn',
      estimatedWeightKg: 180.0,
      lengthCm: 160,
      widthCm: 100,
      heightCm: 110,
      suggestedDeclaredValueVnd: 15000000,
      preferEv: false,
      handlingNoteVi: 'Chằng dây tăng đơ thùng tải, kiểm tra khung giờ cấm tải.',
    ),
  ];

  static AiParcelRecommendation analyzeFromHint(String rawHintOrFilename) {
    final s = rawHintOrFilename.toLowerCase();
    if (RegExp(r'(tủ|bàn|ghế|sofa|máy giặt|tủ lạnh|nội thất|pallet|tải)').hasMatch(s)) {
      return presets[4];
    }
    if (RegExp(r'(thùng lớn|nhiều thùng|carton lớn|bao hàng|50kg|van)').hasMatch(s)) {
      return presets[3];
    }
    if (RegExp(r'(laptop|màn hình|điện thoại|máy ảnh|kính|gốm|dễ vỡ|tv)').hasMatch(s)) {
      return presets[2];
    }
    if (RegExp(r'(bánh|trái cây|đồ ăn|cà phê|trà|hải sản|đông lạnh|quà)').hasMatch(s)) {
      return presets[1];
    }
    return presets[0];
  }
}

// ============================================================================
// 12. GREEN DELIVERY SCORE & CARBON WALLET (ESG #12)
// ============================================================================

class GreenCarbonSummary {
  const GreenCarbonSummary({
    required this.evOrderCount,
    required this.multiStopOrderCount,
    required this.totalCo2SavedGrams,
    required this.earnedGreenPoints,
    required this.redeemedGreenPoints,
    required this.availableGreenPoints,
    required this.badgeTitleVi,
    required this.equivalentTreesTextVi,
  });

  final int evOrderCount;
  final int multiStopOrderCount;
  final int totalCo2SavedGrams;
  final int earnedGreenPoints;
  final int redeemedGreenPoints;
  final int availableGreenPoints;
  final String badgeTitleVi;
  final String equivalentTreesTextVi;

  bool get canRedeem15kVoucher => availableGreenPoints >= 50;
}

class GreenCarbonWalletEngine {
  const GreenCarbonWalletEngine._();

  static const int voucherCostPoints = 50;
  static const int voucherDiscountVnd = 15000;

  static GreenCarbonSummary evaluate({
    required List<Map<String, dynamic>> orders,
    int redeemedPoints = 0,
  }) {
    var evCount = 0;
    var multiStopCount = 0;
    var co2Grams = 0;

    for (final o in orders) {
      if ('${o['status'] ?? ''}' == 'cancelled') continue;
      final details = o['details'] is Map ? o['details'] as Map : const {};
      final isEv = details['prefer_ev'] == true ||
          '${details['vehicle_type'] ?? ''}'.toLowerCase().contains('ev');
      final stops = ((details['stops_count'] as num?) ?? 0).toInt();
      final distKm = (((o['distance_meters'] as num?) ?? 4000).toDouble()) / 1000.0;

      if (isEv) {
        evCount++;
        co2Grams += (distKm * 72).round();
      }
      if (stops > 0) {
        multiStopCount++;
        co2Grams += (stops * 1.4 * 45).round();
      }
    }

    // 10 Green Points per 100g CO2 saved + base participation bonus for green choices
    final earned = (co2Grams ~/ 10) + (evCount * 15) + (multiStopCount * 10);
    final available = math.max(0, earned - redeemedPoints);
    final badge = earned >= 200
        ? 'Chiến Binh Net-Zero'
        : earned >= 60
        ? 'Đại Sứ Giao Xanh'
        : 'Mầm Xanh Đô Thị';
    final treeHours = (co2Grams / 2.5).round();

    return GreenCarbonSummary(
      evOrderCount: evCount,
      multiStopOrderCount: multiStopCount,
      totalCo2SavedGrams: co2Grams,
      earnedGreenPoints: earned,
      redeemedGreenPoints: redeemedPoints,
      availableGreenPoints: available,
      badgeTitleVi: badge,
      equivalentTreesTextVi:
          'Tương đương ~${math.max(1, treeHours)} giờ hấp thụ CO₂ của cây xanh trưởng thành',
    );
  }
}

class GreenCarbonStore {
  const GreenCarbonStore._();
  static const _prefsPrefix = 'ghst_green_wallet_redeemed_v1:';

  static Future<int> loadRedeemedPoints(String userScope) async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getInt('$_prefsPrefix$userScope') ?? 0;
  }

  static Future<int> redeemVoucher(String userScope, {int cost = 50}) async {
    final prefs = await SharedPreferences.getInstance();
    final cur = prefs.getInt('$_prefsPrefix$userScope') ?? 0;
    final next = cur + cost;
    await prefs.setInt('$_prefsPrefix$userScope', next);
    return next;
  }
}

GeoPoint? _extractPt(Object? rawLat, Object? rawLng) {
  final lat = rawLat is num
      ? rawLat.toDouble()
      : double.tryParse('${rawLat ?? ''}'.trim());
  final lng = rawLng is num
      ? rawLng.toDouble()
      : double.tryParse('${rawLng ?? ''}'.trim());
  if (lat == null ||
      lng == null ||
      !lat.isFinite ||
      !lng.isFinite ||
      (lat == 0 && lng == 0) ||
      lat.abs() > 90 ||
      lng.abs() > 180) {
    return null;
  }
  return GeoPoint(latitude: lat, longitude: lng);
}
