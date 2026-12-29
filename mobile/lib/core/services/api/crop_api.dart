part of '../api_service.dart';

/// Cây trồng, hồ sơ sinh trưởng, giai đoạn, mùa vụ và vụ trồng.
abstract final class CropApi {
  static Future<Map<String, dynamic>> getSeasonActivity(
    String zoneId,
    String seasonId, {
    String? category,
    String? taskType,
    List<String>? excludeCategories,
    int offset = 0,
    int limit = 30,
  }) async {
    final excluded = excludeCategories != null && excludeCategories.isNotEmpty
        ? excludeCategories.join(',')
        : null;
    final query = Uri(
      queryParameters: {
        'category': ?category,
        'taskType': ?taskType,
        'excludeCategories': ?excluded,
        'offset': '$offset',
        'limit': '$limit',
      },
    ).query;
    final data = ApiService._decodeOrThrow(
      await ApiService._getWithAuth(
        '${ApiService.baseUrl}/api/v1/zones/$zoneId/planting-seasons/$seasonId/activity?$query',
      ),
    );
    return data is Map ? Map<String, dynamic>.from(data) : <String, dynamic>{};
  }

  /// GET /planting-seasons?farmId=&zoneId=: các vụ trồng của Zone/Farm. Mobile không dùng mùa vụ chung (FarmingSeason).
  static Future<List<Map<String, dynamic>>> getPlantingSeasons({
    String? farmId,
    String? zoneId,
  }) async {
    final q = <String, String>{'farmId': ?farmId, 'zoneId': ?zoneId};
    final query = q.isEmpty ? '' : '?${Uri(queryParameters: q).query}';
    final raw = ApiService._listOf(
      ApiService._decodeOrThrow(
        await ApiService._getWithAuth(
          '${ApiService.baseUrl}/api/v1/planting-seasons$query',
        ),
      ),
    );
    final targetZone = zoneId?.trim().toLowerCase();
    final scoped = (targetZone != null && targetZone.isNotEmpty)
        ? raw.where((s) {
            final sZone = s['zoneId']?.toString().trim().toLowerCase();
            return sZone == null || sZone.isEmpty || sZone == targetZone;
          }).toList()
        : raw;
    return withDisplaySeasonNames(scoped);
  }

  /// PUT /zones/{z}/planting-seasons/{s}/yield (Owner, Farmer): ghi sản lượng thực tế.
  static Future<Map<String, dynamic>> recordSeasonYield(
    String zoneId,
    String seasonId, {
    required double actualYieldKg,
    DateTime? actualEndDate,
    String? notes,
  }) async {
    final data = ApiService._decodeOrThrow(
      await ApiService._putWithAuth(
        '${ApiService.baseUrl}/api/v1/zones/$zoneId/planting-seasons/$seasonId/yield',
        {
          'actualYieldKg': actualYieldKg,
          if (actualEndDate != null)
            'actualEndDate': ApiService._isoDate(actualEndDate),
          if (notes != null && notes.isNotEmpty) 'notes': notes,
        },
      ),
    );
    return data is Map<String, dynamic> ? data : <String, dynamic>{};
  }

  /// PUT /zones/{z}/planting-seasons/{s}/close (Owner): đóng vụ. Không gửi sản lượng thì giữ số đã lưu.
  /// GET .../planting-seasons/{id}/harvests: các đợt thu hoạch, tổng và tổng theo phân loại.
  static Future<Map<String, dynamic>> getSeasonHarvests(
    String zoneId,
    String seasonId,
  ) async {
    final data = ApiService._decodeOrThrow(
      await ApiService._getWithAuth(
        '${ApiService.baseUrl}/api/v1/zones/$zoneId/planting-seasons/$seasonId/harvests',
      ),
    );
    return data is Map<String, dynamic> ? data : <String, dynamic>{};
  }

  static Map<String, dynamic> _harvestBody(
    DateTime harvestDate,
    double quantityKg,
    String? qualityGrade,
    String? notes,
  ) => {
    'harvestDate': ApiService._isoDate(harvestDate),
    'quantityKg': quantityKg,
    if (qualityGrade != null && qualityGrade.isNotEmpty)
      'qualityGrade': qualityGrade,
    if (notes != null && notes.isNotEmpty) 'notes': notes,
  };

  /// POST (thêm) hoặc PUT (sửa, khi có [batchId]) một đợt thu hoạch; trả về danh sách đợt mới.
  static Future<Map<String, dynamic>> saveSeasonHarvest(
    String zoneId,
    String seasonId, {
    String? batchId,
    required DateTime harvestDate,
    required double quantityKg,
    String? qualityGrade,
    String? notes,
  }) async {
    final url =
        '${ApiService.baseUrl}/api/v1/zones/$zoneId/planting-seasons/$seasonId/harvests';
    final body = _harvestBody(harvestDate, quantityKg, qualityGrade, notes);
    final data = ApiService._decodeOrThrow(
      batchId == null
          ? await ApiService._postWithAuth(url, body)
          : await ApiService._putWithAuth('$url/$batchId', body),
    );
    return data is Map<String, dynamic> ? data : <String, dynamic>{};
  }

  /// Xóa (lưu trữ) một đợt thu hoạch; tổng sản lượng của vụ được tính lại.
  static Future<Map<String, dynamic>> deleteSeasonHarvest(
    String zoneId,
    String seasonId,
    String batchId,
  ) async {
    final data = ApiService._decodeOrThrow(
      await ApiService._deleteWithAuth(
        '${ApiService.baseUrl}/api/v1/zones/$zoneId/planting-seasons/$seasonId/harvests/$batchId',
      ),
    );
    return data is Map<String, dynamic> ? data : <String, dynamic>{};
  }

  static Future<Map<String, dynamic>> closeSeason(
    String zoneId,
    String seasonId, {
    required DateTime actualEndDate,
    double? actualYieldKg,
    String? notes,
  }) async {
    final data = ApiService._decodeOrThrow(
      await ApiService._putWithAuth(
        '${ApiService.baseUrl}/api/v1/zones/$zoneId/planting-seasons/$seasonId/close',
        {
          'actualEndDate': ApiService._isoDate(actualEndDate),
          'actualYieldKg': ?actualYieldKg,
          if (notes != null && notes.isNotEmpty) 'notes': notes,
        },
      ),
    );
    return data is Map<String, dynamic> ? data : <String, dynamic>{};
  }

  /// PUT /zones/{z}/planting-seasons/{s}/stage (Owner): chuyển vụ đang canh tác sang một giai đoạn khác của hồ sơ.
  /// Backend không tự chuyển giai đoạn theo ngày; ngưỡng cảnh báo của vụ đổi theo giai đoạn mới.
  static Future<Map<String, dynamic>> transitionSeasonStage(
    String zoneId,
    String seasonId, {
    required String growthStageId,
    String? notes,
  }) async {
    final data = ApiService._decodeOrThrow(
      await ApiService._putWithAuth(
        '${ApiService.baseUrl}/api/v1/zones/$zoneId/planting-seasons/$seasonId/stage',
        {
          'growthStageId': growthStageId,
          if (notes != null && notes.isNotEmpty) 'notes': notes,
        },
      ),
    );
    return data is Map<String, dynamic> ? data : <String, dynamic>{};
  }

  /// GET /api/v1/seasons: mùa vụ chung (FarmingSeason) của trang trại/hệ thống, để gắn vào vụ trồng khi tạo vụ.
  static Future<List<Map<String, dynamic>>> getFarmingSeasons({
    int? year,
    String? status,
  }) async {
    final q = <String, String>{
      if (year != null) 'year': '$year',
      if (status != null && status.isNotEmpty) 'status': status,
    };
    final query = q.isEmpty ? '' : '?${Uri(queryParameters: q).query}';
    return ApiService._listOf(
      ApiService._decodeOrThrow(
        await ApiService._getWithAuth(
          '${ApiService.baseUrl}/api/v1/seasons$query',
        ),
      ),
    );
  }

  /// POST /api/v1/seasons (Owner): tạo mùa vụ chung mới (vd. Đông Xuân 2027) để ghi chép thời vụ.
  /// Mã mùa vụ nếu không truyền thì sinh mã hợp lệ `VU-<năm>-<mã>`.
  static Future<Map<String, dynamic>> createFarmingSeason({
    required String name,
    required int year,
    required DateTime startDate,
    required DateTime endDate,
    String? description,
    String? code,
    String? status,
  }) async {
    final effectiveCode = (code != null && code.trim().isNotEmpty)
        ? code.trim().toUpperCase()
        : 'VU-$year-${DateTime.now().millisecondsSinceEpoch.toRadixString(36).toUpperCase()}';
    final data = ApiService._decodeOrThrow(
      await ApiService._postWithAuth('${ApiService.baseUrl}/api/v1/seasons', {
        'code': effectiveCode,
        'name': name,
        'year': year,
        'startDate': ApiService._isoDate(startDate),
        'endDate': ApiService._isoDate(endDate),
        'description': ?description,
        if (status != null && status.isNotEmpty) 'status': status,
      }),
    );
    return data is Map<String, dynamic> ? data : <String, dynamic>{};
  }

  /// PUT /api/v1/seasons/{id} (Owner): cập nhật thông tin và ghi chép mùa vụ chung.
  static Future<Map<String, dynamic>> updateFarmingSeason(
    String id, {
    required String name,
    required int year,
    required DateTime startDate,
    required DateTime endDate,
    String? description,
    String? code,
    String? status,
  }) async {
    final data = ApiService._decodeOrThrow(
      await ApiService._putWithAuth(
        '${ApiService.baseUrl}/api/v1/seasons/$id',
        {
          if (code != null && code.trim().isNotEmpty)
            'code': code.trim().toUpperCase(),
          'name': name,
          'year': year,
          'startDate': ApiService._isoDate(startDate),
          'endDate': ApiService._isoDate(endDate),
          'description': ?description,
          if (status != null && status.isNotEmpty) 'status': status,
        },
      ),
    );
    return data is Map<String, dynamic> ? data : <String, dynamic>{};
  }

  /// DELETE /api/v1/seasons/{id} (Owner): lưu trữ mùa vụ chung.
  static Future<void> deleteFarmingSeason(String id) async {
    ApiService._decodeOrThrow(
      await ApiService._deleteWithAuth(
        '${ApiService.baseUrl}/api/v1/seasons/$id',
      ),
      ok: const {200, 204},
    );
  }

  /// GET /varieties?cropId=: giống cây.
  static Future<List<Map<String, dynamic>>> getVarieties({
    String? cropId,
  }) async => ApiService._listOf(
    ApiService._decodeOrThrow(
      await ApiService._getWithAuth(
        '${ApiService.baseUrl}/api/v1/varieties${cropId == null ? '' : '?cropId=$cropId'}',
      ),
    ),
  );

  /// GET /crops/{id}/growth-profiles: hồ sơ sinh trưởng của một cây.
  static Future<List<Map<String, dynamic>>> getCropGrowthProfiles(
    String cropId,
  ) async => withDisplayProfileNames(
    ApiService._listOf(
      ApiService._decodeOrThrow(
        await ApiService._getWithAuth(
          '${ApiService.baseUrl}/api/v1/crops/$cropId/growth-profiles',
        ),
      ),
    ),
  );

  /// GET /growth-profiles/{id}/stages: các giai đoạn sinh trưởng và yêu cầu môi trường.
  static Future<List<Map<String, dynamic>>> getGrowthStages(
    String profileId,
  ) async => ApiService._listOf(
    ApiService._decodeOrThrow(
      await ApiService._getWithAuth(
        '${ApiService.baseUrl}/api/v1/growth-profiles/$profileId/stages',
      ),
    ),
  );

  /// GET /zones/{id}/report/season-summary/excel: tổng kết vụ dạng Excel.
  static Future<Uint8List> downloadSeasonSummaryExcel(String zoneId) async {
    final resp = await ApiService._getWithAuth(
      '${ApiService.baseUrl}/api/v1/zones/$zoneId/report/season-summary/excel',
      timeout: const Duration(seconds: 60),
    );
    if (resp == null || resp.statusCode != 200)
      throw Exception(ApiService._apiErrorMessage(resp));
    return resp.bodyBytes;
  }

  /// PUT /growth-stages/{id} (Owner: chỉ bản sao của trang trại; Admin: hồ sơ hệ thống).
  static Future<void> updateStageDuration(
    String stageId,
    int durationDays,
  ) async {
    ApiService._decodeOrThrow(
      await ApiService._putWithAuth(
        '${ApiService.baseUrl}/api/v1/growth-stages/$stageId',
        {'durationDays': durationDays},
      ),
    );
  }

  /// PUT /growth-stages/{id}/requirements. Nếu là hồ sơ hệ thống, backend tạo bản sao cho trang trại
  /// và trả về effectiveProfileId/effectiveStageId mới (clonedFromSystem = true).
  static Future<Map<String, dynamic>> updateStageRequirements(
    String stageId,
    List<Map<String, dynamic>> requirements,
  ) async {
    final data = ApiService._decodeOrThrow(
      await ApiService._putWithAuth(
        '${ApiService.baseUrl}/api/v1/growth-stages/$stageId/requirements',
        {'requirements': requirements},
      ),
    );
    return data is Map<String, dynamic> ? data : <String, dynamic>{};
  }

  static Future<List<Map<String, dynamic>>> getCropsForProfiles() async {
    final response = await ApiService._getWithAuth(
      '${ApiService.baseUrl}/api/v1/crops',
    );
    if (response == null || response.statusCode != 200) {
      throw Exception(ApiService._apiErrorMessage(response));
    }
    final decoded = jsonDecode(utf8.decode(response.bodyBytes));
    final rawList = decoded is List
        ? decoded
        : (decoded is Map ? decoded['value'] : null);
    if (rawList is! List)
      throw const FormatException(
        'Danh sách cây trồng/hồ sơ từ máy chủ không hợp lệ.',
      );
    return rawList
        .whereType<Map>()
        .map((item) => Map<String, dynamic>.from(item))
        .toList();
  }

  static Future<List<Map<String, dynamic>>> getGrowthProfiles() async {
    final response = await ApiService._getWithAuth(
      '${ApiService.baseUrl}/api/v1/growth-profiles',
    );
    if (response == null || response.statusCode != 200) {
      throw Exception(ApiService._apiErrorMessage(response));
    }
    final decoded = jsonDecode(utf8.decode(response.bodyBytes));
    final rawList = decoded is List
        ? decoded
        : (decoded is Map ? decoded['value'] : null);
    if (rawList is! List)
      throw const FormatException(
        'Danh sách cây trồng/hồ sơ từ máy chủ không hợp lệ.',
      );
    return withDisplayProfileNames(
      rawList
          .whereType<Map>()
          .map((item) => Map<String, dynamic>.from(item))
          .toList(),
    );
  }

  /// POST /api/v1/zones/{zoneId}/planting-seasons (Owner). Tạo vụ là cách duy nhất gán cây cho Zone.
  static Future<Map<String, dynamic>> createPlantingSeason(
    String zoneId,
    Map<String, dynamic> payload,
  ) async {
    final response = await ApiService._postWithAuth(
      '${ApiService.baseUrl}/api/v1/zones/$zoneId/planting-seasons',
      payload,
    );
    if (response == null ||
        (response.statusCode != 201 && response.statusCode != 200)) {
      throw Exception(ApiService._apiErrorMessage(response));
    }
    return jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>;
  }

  /// POST /api/v1/zones/{zoneId}/planting-seasons/{seasonId}/start (Owner): bắt đầu một vụ DỰ KIẾN. Vụ vừa tạo ở trạng thái dự kiến;
  /// bắt đầu vụ mới chuyển sang đang canh tác và áp dụng cây/hồ sơ của vụ cho Zone. Backend từ chối khi chưa đến ngày bắt đầu,
  /// vụ đã quá hạn, hoặc Zone đang có vụ khác đang canh tác (thông báo lỗi nêu rõ lý do).
  static Future<Map<String, dynamic>> startPlantingSeason(
    String zoneId,
    String seasonId,
  ) async {
    final data = ApiService._decodeOrThrow(
      await ApiService._postWithAuth(
        '${ApiService.baseUrl}/api/v1/zones/$zoneId/planting-seasons/$seasonId/start',
        {},
      ),
    );
    return data is Map<String, dynamic> ? data : <String, dynamic>{};
  }

  /// PUT /growth-profiles/{id} (Owner: chỉ bản sao của trang trại; profile hệ thống bị backend từ chối): đổi tên/mô tả.
  static Future<Map<String, dynamic>> updateGrowthProfile(
    String profileId, {
    required String name,
    String? description,
    bool isDefault = false,
  }) async {
    final data = ApiService._decodeOrThrow(
      await ApiService._putWithAuth(
        '${ApiService.baseUrl}/api/v1/growth-profiles/$profileId',
        {'name': name, 'description': ?description, 'isDefault': isDefault},
      ),
    );
    return data is Map<String, dynamic> ? data : <String, dynamic>{};
  }

  /// GET /growth-profiles/{id}/irrigation-schedule: lịch tưới theo giai đoạn của profile (Source: Profile | Crop | None).
  static Future<Map<String, dynamic>> getProfileIrrigation(
    String profileId,
  ) async {
    final data = ApiService._decodeOrThrow(
      await ApiService._getWithAuth(
        '${ApiService.baseUrl}/api/v1/growth-profiles/$profileId/irrigation-schedule',
      ),
    );
    return data is Map<String, dynamic> ? data : <String, dynamic>{};
  }

  /// PUT /growth-profiles/{id}/irrigation-schedule (Owner, chỉ bản sao của trang trại): thay các ca tưới của những giai đoạn gửi lên.
  /// stages: [{stageId, sessions: [{title, startTime HH:mm, durationSeconds, enabled, method?, waterPerPlantMl?}]}]
  static Future<Map<String, dynamic>> updateProfileIrrigation(
    String profileId,
    List<Map<String, dynamic>> stages,
  ) async {
    final data = ApiService._decodeOrThrow(
      await ApiService._putWithAuth(
        '${ApiService.baseUrl}/api/v1/growth-profiles/$profileId/irrigation-schedule',
        {'stages': stages},
      ),
    );
    return data is Map<String, dynamic> ? data : <String, dynamic>{};
  }

  // ─── Lịch tưới tùy chỉnh THEO NGÀY của vụ trồng (Zone + mùa vụ) ───
  static String _seasonIrrigationUrl(String zoneId, String seasonId) =>
      '${ApiService.baseUrl}/api/v1/zones/$zoneId/planting-seasons/$seasonId/irrigation-calendar';

  /// GET: toàn bộ ngày của vụ (kèm nguồn: Override/Profile/Crop/None), trạng thái Current/Stale/NoOverrides.
  static Future<Map<String, dynamic>> getSeasonIrrigation(
    String zoneId,
    String seasonId,
  ) async {
    final data = ApiService._decodeUtf8OrThrow(
      await ApiService._getWithAuth(_seasonIrrigationUrl(zoneId, seasonId)),
    );
    return data is Map<String, dynamic> ? data : <String, dynamic>{};
  }

  /// PUT (Owner): ghi đè các ngày [days] = [{dayNumber, sessions:[...]}]; trả lịch đã lưu để hiển thị lại.
  static Future<Map<String, dynamic>> updateSeasonIrrigation(
    String zoneId,
    String seasonId,
    List<Map<String, dynamic>> days,
  ) async {
    final data = ApiService._decodeUtf8OrThrow(
      await ApiService._putWithAuth(_seasonIrrigationUrl(zoneId, seasonId), {
        'days': days,
      }),
    );
    return data is Map<String, dynamic> ? data : <String, dynamic>{};
  }

  /// DELETE (Owner): khôi phục một ngày ([dayNumber]) hoặc cả mùa vụ ([dayNumber] == null) về lịch mẫu của hồ sơ.
  static Future<Map<String, dynamic>> resetSeasonIrrigation(
    String zoneId,
    String seasonId, {
    int? dayNumber,
  }) async {
    final base = _seasonIrrigationUrl(zoneId, seasonId);
    final data = ApiService._decodeUtf8OrThrow(
      await ApiService._deleteWithAuth(
        dayNumber == null ? base : '$base/days/$dayNumber',
      ),
    );
    return data is Map<String, dynamic> ? data : <String, dynamic>{};
  }

  static Future<Map<String, dynamic>> createGrowthProfile(
    Map<String, dynamic> payload,
  ) async {
    final response = await ApiService._postWithAuth(
      '${ApiService.baseUrl}/api/v1/growth-profiles',
      payload,
    );
    if (response == null ||
        (response.statusCode != 201 && response.statusCode != 200)) {
      throw Exception(ApiService._apiErrorMessage(response));
    }
    return jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>;
  }
}
