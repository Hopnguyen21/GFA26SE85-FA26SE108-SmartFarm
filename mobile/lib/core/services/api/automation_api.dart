part of '../api_service.dart';

class _ManualCommandAttempt {
  _ManualCommandAttempt(this.action, this.duration, this.overrideSchedules);

  static final _random = Random.secure();
  final String action;
  final int duration;
  final bool overrideSchedules;
  final String key = 'mob_${base64UrlEncode(
    List<int>.generate(16, (_) => _random.nextInt(256)),
  )}';
  Future<ActuatorCommandResult>? inFlight;
  DateTime? retryUntil;
}

/// Điều khiển thiết bị chấp hành, dừng khẩn cấp, luật tự động, lịch tưới.
abstract final class AutomationApi {
  static final _manualAttempts = <(String, String?), _ManualCommandAttempt>{};
  // ─── AutoRule & ngưỡng môi trường ────────
  static Future<List<Map<String, dynamic>>> getAutoRules(String zoneId) async =>
      ApiService._asMapList(
        ApiService._decodeOrThrow(
          await ApiService._getWithAuth(
            '${ApiService.baseUrl}/api/v1/zones/$zoneId/rules',
          ),
        ),
      );

  static Future<void> createAutoRule(
    String zoneId,
    Map<String, dynamic> body,
  ) async {
    ApiService._decodeOrThrow(
      await ApiService._postWithAuth(
        '${ApiService.baseUrl}/api/v1/zones/$zoneId/rules',
        body,
      ),
    );
  }

  static Future<void> updateAutoRule(
    String zoneId,
    String ruleId,
    Map<String, dynamic> body,
  ) async {
    ApiService._decodeOrThrow(
      await ApiService._putWithAuth(
        '${ApiService.baseUrl}/api/v1/zones/$zoneId/rules/$ruleId',
        body,
      ),
    );
  }

  /// DELETE /zones/{zoneId}/rules/{ruleId} (Owner): xóa mềm (lưu trữ) luật tự động hóa (API #79).
  static Future<void> archiveAutoRule(String zoneId, String ruleId) async {
    final resp = await ApiService._deleteWithAuth(
      '${ApiService.baseUrl}/api/v1/zones/$zoneId/rules/$ruleId',
    );
    if (resp == null || (resp.statusCode != 200 && resp.statusCode != 204)) {
      throw Exception(ApiService._apiErrorMessage(resp));
    }
  }

  /// GET /control/environmental-configs?zoneId=: cấu hình ngưỡng điều khiển ĐÃ LƯU của Zone (độ ẩm đất min/max, nhiệt độ tối đa...).
  /// null khi Zone chưa có cấu hình.
  static Future<Map<String, dynamic>?> getEnvironmentalConfig(
    String zoneId,
  ) async {
    final configs = ApiService._asMapList(
      ApiService._decodeOrThrow(
        await ApiService._getWithAuth(
          '${ApiService.baseUrl}/api/v1/control/environmental-configs?zoneId=$zoneId',
        ),
      ),
    );
    if (configs.isEmpty) return null;
    final target = zoneId.toLowerCase();
    return configs
            .where((c) => '${c['zoneId'] ?? ''}'.toLowerCase() == target)
            .firstOrNull ??
        configs.first;
  }

  static Future<void> updateEnvironmentalThresholds(
    String zoneId, {
    required double minSoil,
    required double maxSoil,
    required double maxTemp,
    double? targetHumidity,
    double? targetLux,
  }) async {
    final current =
        await getEnvironmentalConfig(zoneId) ?? const <String, dynamic>{};
    final curHum = (current['targetHumidity'] as num?)?.toDouble();
    final curLux = (current['targetLux'] as num?)?.toDouble();
    final curWatts = (current['powerWatts'] as num?)?.toDouble();
    final effectiveHum =
        targetHumidity ?? ((curHum != null && curHum > 0) ? curHum : 75);
    final effectiveLux =
        targetLux ?? ((curLux != null && curLux > 0) ? curLux : 25000);
    ApiService._decodeOrThrow(
      await ApiService._putWithAuth(
        '${ApiService.baseUrl}/api/v1/control/environmental-configs',
        {
          'zoneId': zoneId,
          'targetSoilMoisture': (minSoil + maxSoil) / 2,
          'minSoilMoisture': minSoil,
          'maxSoilMoisture': maxSoil,
          'maxTemperature': maxTemp,
          'targetHumidity': effectiveHum,
          'targetLux': effectiveLux,
          'powerWatts': (curWatts != null && curWatts > 0) ? curWatts : 750,
        },
      ),
    );
  }

  // ─── 10. Actuator Command ─────────────────────────────────────────────
  /// POST /zones/{z}/actuators/{a}/command. Ném Exception kèm lý do của backend khi bị từ chối
  /// (không có quyền, thiết bị offline, vi phạm khóa an toàn...).
  static Future<ActuatorCommandResult> sendActuatorCommand({
    required String zoneId,
    required String actuatorId,
    required String action, // TurnOn, TurnOff
    int durationSeconds = 600,
    // Như web: mặc định KHÔNG tự ngắt lệnh tự động đang chạy; backend trả 409 để người dùng biết.
    bool overrideActiveSchedules = false,
  }) async {
    // Backend validates [Range(1, 1800)] DurationSeconds for both TurnOn and TurnOff
    final safeDuration = durationSeconds <= 0
        ? 1
        : durationSeconds.clamp(1, 1800);
    final url =
        '${ApiService.baseUrl}/api/v1/zones/$zoneId/actuators/$actuatorId/command';
    final scope = (url, ApiService._userEmail);
    final now = DateTime.now();
    _manualAttempts.removeWhere(
      (_, attempt) =>
          attempt.inFlight == null && attempt.retryUntil?.isAfter(now) == false,
    );
    var attempt = _manualAttempts[scope];
    if (attempt == null ||
        attempt.action != action ||
        attempt.duration != safeDuration ||
        attempt.overrideSchedules != overrideActiveSchedules) {
      attempt = _ManualCommandAttempt(
        action,
        safeDuration,
        overrideActiveSchedules,
      );
      _manualAttempts[scope] = attempt;
    }
    return attempt.inFlight ??= _sendManualAttempt(scope, attempt);
  }

  static Future<ActuatorCommandResult> _sendManualAttempt(
    (String, String?) scope,
    _ManualCommandAttempt attempt,
  ) async {
    attempt.retryUntil = null;
    final http.Response? resp;
    try {
      resp = await ApiService._postWithAuth(scope.$1, {
        'action': attempt.action,
        'durationSeconds': attempt.duration,
        'overrideActiveSchedules': attempt.overrideSchedules,
        'idempotencyKey': attempt.key,
        'notes': 'Điều khiển từ SmartFarm Mobile App',
      });
    } on TimeoutException {
      attempt.retryUntil = DateTime.now().add(const Duration(minutes: 1));
      rethrow;
    } on http.ClientException {
      attempt.retryUntil = DateTime.now().add(const Duration(minutes: 1));
      rethrow;
    } finally {
      attempt.inFlight = null;
      if (identical(_manualAttempts[scope], attempt) &&
          attempt.retryUntil == null) {
        _manualAttempts.remove(scope);
      }
    }
    if (resp == null || (resp.statusCode != 200 && resp.statusCode != 202)) {
      throw Exception(ApiService._apiErrorMessage(resp));
    }
    try {
      final body = jsonDecode(utf8.decode(resp.bodyBytes));
      if (body is Map<String, dynamic>)
        return ActuatorCommandResult.fromJson(body);
    } catch (_) {}
    return const ActuatorCommandResult();
  }

  /// GET /zones/{z}/actuators/{a}/status: trạng thái thật do gateway phản hồi (web hỏi lại mỗi 2 giây).
  static Future<ActuatorLiveStatus?> getActuatorStatus(
    String zoneId,
    String actuatorId,
  ) async {
    final resp = await ApiService._getWithAuth(
      '${ApiService.baseUrl}/api/v1/zones/$zoneId/actuators/$actuatorId/status',
    );
    if (resp == null || resp.statusCode != 200) return null;
    try {
      final body = jsonDecode(utf8.decode(resp.bodyBytes));
      if (body is Map<String, dynamic>)
        return ActuatorLiveStatus.fromJson(body);
    } catch (_) {}
    return null;
  }

  // ─── 10b. Emergency Stop (BR-CANCEL-01) ───────────────────────────────
  /// POST /api/v1/control/emergency-stop (FarmOwner, Farmer).
  /// zoneId = null → dừng mọi rơ-le trong tenant; Farmer chỉ dừng được Zone có quyền điều khiển.
  /// Ném Exception kèm thông báo lỗi của backend khi thất bại.
  static Future<EmergencyStopResult> emergencyStop({String? zoneId}) async {
    final data = ApiService._decodeUtf8OrThrow(
      await ApiService._postWithAuth(
        '${ApiService.baseUrl}/api/v1/control/emergency-stop',
        {'zoneId': zoneId, 'notes': 'Dừng khẩn cấp từ SmartFarm Mobile App'},
      ),
    );
    return EmergencyStopResult.fromJson(
      data is Map<String, dynamic> ? data : const <String, dynamic>{},
    );
  }

  /// POST /api/v1/control/resume (FarmOwner): gỡ khóa Dừng khẩn cấp để vận hành lại.
  static Future<EmergencyStopResult> resumeOperations({String? zoneId}) async {
    final data = ApiService._decodeUtf8OrThrow(
      await ApiService._postWithAuth(
        '${ApiService.baseUrl}/api/v1/control/resume',
        {'zoneId': zoneId},
      ),
    );
    return EmergencyStopResult.fromJson(
      data is Map<String, dynamic> ? data : const <String, dynamic>{},
    );
  }

  /// POST /api/v1/zones/{zoneId}/actuators/{actuatorId}/resume-automation:
  /// Hủy thời gian tạm giữ tự động (15 phút sau tắt thủ công) để lịch & luật chạy lại ngay.
  static Future<void> resumeAutomation(
    String zoneId,
    String actuatorId,
  ) async {
    ApiService._decodeOrThrow(
      await ApiService._postWithAuth(
        '${ApiService.baseUrl}/api/v1/zones/$zoneId/actuators/$actuatorId/resume-automation',
        const <String, dynamic>{},
      ),
      ok: const {200, 204},
    );
  }

  /// GET /zones/{zoneId}/planting-seasons/{seasonId}/irrigation-history:
  /// Lịch sử các lượt tưới thực tế gắn với một mùa vụ.
  static Future<SeasonIrrigationHistoryModel> getSeasonIrrigationHistory(
    String zoneId,
    String seasonId, {
    DateTime? fromUtc,
    DateTime? toUtc,
    int limit = 50,
  }) async {
    final now = DateTime.now().toUtc();
    final f = (fromUtc ?? now.subtract(const Duration(days: 7)))
        .toUtc()
        .toIso8601String();
    final t = (toUtc ?? now).toUtc().toIso8601String();
    final data = ApiService._decodeUtf8OrThrow(
      await ApiService._getWithAuth(
        '${ApiService.baseUrl}/api/v1/zones/$zoneId/planting-seasons/$seasonId/irrigation-history'
        '?fromUtc=${Uri.encodeQueryComponent(f)}&toUtc=${Uri.encodeQueryComponent(t)}&limit=$limit',
      ),
    );
    return SeasonIrrigationHistoryModel.fromJson(
      data is Map<String, dynamic> ? data : const <String, dynamic>{},
    );
  }

  /// GET /zones/{id}/actuators/history: nhật ký lệnh điều khiển (mặc định 7 ngày gần nhất).
  static Future<List<Map<String, dynamic>>> getActuatorHistory(
    String zoneId, {
    DateTime? from,
    DateTime? to,
    int limit = 50,
  }) async {
    final now = DateTime.now().toUtc();
    final f = (from ?? now.subtract(const Duration(days: 7)))
        .toUtc()
        .toIso8601String();
    final t = (to ?? now).toUtc().toIso8601String();
    final data = ApiService._decodeOrThrow(
      await ApiService._getWithAuth(
        '${ApiService.baseUrl}/api/v1/zones/$zoneId/actuators/history'
        '?fromUtc=${Uri.encodeQueryComponent(f)}&toUtc=${Uri.encodeQueryComponent(t)}&limit=$limit',
      ),
    );
    if (data is Map && data['commands'] is List)
      return ApiService._asMapList(data['commands']);
    return ApiService._listOf(data);
  }

  /// POST /zones/{id}/schedules/sync-from-crop: sinh lịch tưới từ hồ sơ sinh trưởng của cây.
  static Future<List<Map<String, dynamic>>> syncScheduleFromCrop(
    String zoneId, {
    required String cropId,
    required String actuatorId,
  }) async => ApiService._listOf(
    ApiService._decodeOrThrow(
      await ApiService._postWithAuth(
        '${ApiService.baseUrl}/api/v1/zones/$zoneId/schedules/sync-from-crop',
        {'cropId': cropId, 'actuatorId': actuatorId},
      ),
    ),
  );

  /// POST /zones/{id}/schedules/sync-from-profile (Owner): sinh ControlSchedule từ lịch của HỒ SƠ đang gắn trên Zone
  /// (không nhận cây tùy ý). Trả {profileId, profileName, stageId, stageName, source, actuatorId, schedules[]}.
  static Future<Map<String, dynamic>> syncScheduleFromProfile(
    String zoneId, {
    required String actuatorId,
    String? stageId,
  }) async {
    final data = ApiService._decodeOrThrow(
      await ApiService._postWithAuth(
        '${ApiService.baseUrl}/api/v1/zones/$zoneId/schedules/sync-from-profile',
        {'actuatorId': actuatorId, 'growthStageId': ?stageId},
      ),
    );
    return data is Map<String, dynamic> ? data : <String, dynamic>{};
  }

  // ─── 14. Schedules ─────────────────────────────────────────────────────
  /// Lịch tưới của một Zone (GET /zones/{zoneId}/schedules). NÉM lỗi (mạng/403/5xx), không trả danh sách rỗng giả.
  /// Backend không có API lịch theo Farm: muốn lịch cả Farm, gọi lần lượt từng Zone (xem FarmProvider.fetchSchedules).
  static Future<List<ScheduleModel>> fetchZoneSchedules(String zoneId) async {
    final data = ApiService._decodeUtf8OrThrow(
      await ApiService._getWithAuth(
        '${ApiService.baseUrl}/api/v1/zones/$zoneId/schedules',
      ),
    );
    return ApiService._asMapList(
      data,
    ).map((m) => ScheduleModel.fromJson(m)).toList();
  }

  /// PUT /zones/{zoneId}/schedules/{id} (Owner). Gửi đủ các trường backend yêu cầu; ném lỗi thật của backend.
  static Future<Map<String, dynamic>> updateSchedule(
    String zoneId,
    String scheduleId, {
    required String name,
    required String cronExpression,
    required int durationSeconds,
    required bool enableRainDelay,
    required double rainThresholdPercent,
    required bool isActive,
  }) async {
    final data = ApiService._decodeOrThrow(
      await ApiService._putWithAuth(
        '${ApiService.baseUrl}/api/v1/zones/$zoneId/schedules/$scheduleId',
        {
          'name': name,
          'cronExpression': cronExpression,
          'durationSeconds': durationSeconds,
          'enableRainDelay': enableRainDelay,
          'rainThresholdPercent': rainThresholdPercent,
          'isActive': isActive,
        },
      ),
    );
    return data is Map<String, dynamic> ? data : <String, dynamic>{};
  }

  /// DELETE /zones/{zoneId}/schedules/{scheduleId} (Owner): xóa mềm (lưu trữ) lịch tưới (API #53).
  static Future<void> archiveSchedule(String zoneId, String scheduleId) async {
    final resp = await ApiService._deleteWithAuth(
      '${ApiService.baseUrl}/api/v1/zones/$zoneId/schedules/$scheduleId',
    );
    if (resp == null || (resp.statusCode != 200 && resp.statusCode != 204)) {
      throw Exception(ApiService._apiErrorMessage(resp));
    }
  }

  /// Tạo lịch tưới thật: POST /zones/{zoneId}/schedules (cron hằng ngày và hoãn mưa).
  static Future<Map<String, dynamic>> createSchedule({
    required String zoneId,
    required String actuatorId,
    required String name,
    required String startTime, // HH:mm
    required int durationMinutes,
    bool enableRainDelay = true,
    double? rainThresholdPercent,
    String? plantingSeasonId,
  }) async {
    final parts = startTime.split(':');
    final h = int.tryParse(parts.first);
    final mi = parts.length > 1 ? int.tryParse(parts[1]) : null;
    if (parts.length != 2 ||
        h == null ||
        mi == null ||
        h < 0 ||
        h > 23 ||
        mi < 0 ||
        mi > 59) {
      throw Exception('Giờ bắt đầu phải có dạng HH:mm (vd 06:30).');
    }
    if (durationMinutes < 1 || durationMinutes > 30) {
      throw Exception(
        'Thời lượng tưới phải từ 1 đến 30 phút (giới hạn an toàn phần cứng).',
      );
    }
    final rainPct =
        (rainThresholdPercent ??
                BusinessParametersStore.current.rainGuardThresholdPercent)
            .clamp(0, 100);

    final resp = await ApiService._postWithAuth(
      '${ApiService.baseUrl}/api/v1/zones/$zoneId/schedules',
      {
        'name': name,
        'actuatorId': actuatorId,
        'cronExpression': '$mi $h * * *',
        'durationSeconds': (durationMinutes * 60).clamp(1, 1800),
        'enableRainDelay': enableRainDelay,
        'rainThresholdPercent': rainPct,
        'isActive': true,
        if (plantingSeasonId != null && plantingSeasonId.isNotEmpty)
          'plantingSeasonId': plantingSeasonId,
      },
    );
    if (resp == null || (resp.statusCode != 200 && resp.statusCode != 201)) {
      throw Exception(ApiService._apiErrorMessage(resp));
    }
    return jsonDecode(utf8.decode(resp.bodyBytes)) as Map<String, dynamic>;
  }
}
