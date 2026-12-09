part of '../farm_provider.dart';

extension FarmProviderCropsAutomation on FarmProvider {
  /// Gắn hồ sơ canh tác TRỰC TIẾP cho Zone (PUT /zones/{id}); KHÔNG tạo vụ trồng. Trả về lỗi (null nếu thành công).
  /// Tạo vụ là luồng riêng theo Zone (xem create_season_sheet.dart).
  Future<String?> applyCropProfile(
    String profileId, {
    String? targetZoneId,
  }) async {
    final targetPid = profileId.toLowerCase();
    final profile = defaultCropProfiles
        .where((p) => p.cropId.toLowerCase() == targetPid)
        .firstOrNull;
    if (profile == null) return 'Không tìm thấy hồ sơ cây trồng.';
    final zId = targetZoneId ?? (_zones.isEmpty ? '' : currentZone.zoneId);
    if (zId.isEmpty) return 'Chưa chọn Zone.';
    final zone = _zones
        .where((z) => z.zoneId.toLowerCase() == zId.toLowerCase())
        .firstOrNull;
    try {
      await FarmApi.updateZone(
        zId,
        name: zone?.name ?? currentZone.name,
        notes: zone?.notes,
        growthProfileId: profile.profileId,
      );
      _appliedCropId = profileId;
      await fetchFromApi(force: true);
      return null;
    } catch (e) {
      return userFacingError(e);
    }
  }

  Future<void> loadCropProfiles() async {
    final epoch = _sessionEpoch;
    try {
      final r = await Future.wait([
        CropApi.getGrowthProfiles(),
        CropApi.getCropsForProfiles(),
      ]);
      if (epoch != _sessionEpoch || _isDisposed) return;
      final cropsById = {for (final c in r[1]) '${c['cropId']}': c};
      final allParsed = [
        for (final p in r[0])
          defaultCropProfileFromApi(p, cropsById['${p['cropId']}']),
      ].where((p) => p.growthStages.isNotEmpty).toList();
      // Ẩn các bản sao nội bộ tự sinh theo Zone/vụ (isAutoClone) khi đã có hồ sơ gốc/tùy chỉnh cho cây đó,
      // và khử trùng lặp các hồ sơ cùng (cây, giống, tên hồ sơ, nguồn) để Thư viện Cây trồng luôn gọn sạch.
      final cropsWithNonClone = {
        for (final p in allParsed)
          if (!p.isAutoClone) p.realCropId.toLowerCase(),
      };
      allParsed.sort((a, b) {
        if (a.isSystemDefined != b.isSystemDefined) {
          return a.isSystemDefined ? -1 : 1;
        }
        return a.name.toLowerCase().compareTo(b.name.toLowerCase());
      });
      final seenKeys = <String>{};
      final list = <DefaultCropProfile>[];
      for (final p in allParsed) {
        if (p.isAutoClone &&
            cropsWithNonClone.contains(p.realCropId.toLowerCase())) {
          continue;
        }
        final dedupKey =
            '${p.realCropId.toLowerCase()}|${(p.varietyId ?? '').toLowerCase()}|${p.profileName.toLowerCase()}|${p.isSystemDefined}';
        if (seenKeys.add(dedupKey)) {
          list.add(p);
        }
      }
      defaultCropProfiles
        ..clear()
        ..addAll(list);
      _notify();
    } catch (_) {
      // Giữ danh sách hiện có; lỗi mạng chung đã được báo qua syncError.
    }
  }

  /// Bật/tắt rule qua API. Trả về thông báo lỗi, hoặc null khi thành công.
  Future<String?> toggleAutomationRule(String ruleId) async {
    final rule = _automationRules
        .where((r) => r.ruleId == ruleId)
        .firstOrNull;
    if (rule == null) return 'Không tìm thấy quy tắc tự động này.';
    final raw = rule.raw;
    if (raw == null || rule.zoneId == null)
      return 'Rule này chưa có trên hệ thống.';
    try {
      final nextActive = !rule.isActive;
      await AutomationApi.updateAutoRule(rule.zoneId!, ruleId, {
        ...raw,
        'isActive': nextActive,
      });
      rule.isActive = nextActive;
      raw['isActive'] = nextActive;
      _notify();
      return null;
    } catch (e) {
      return userFacingError(e);
    }
  }

  Future<String?> addAutomationRule(
    String zoneId,
    Map<String, dynamic> body,
  ) async {
    try {
      await AutomationApi.createAutoRule(zoneId, body);
      await _loadInventoryAndRules();
      _notify();
      return null;
    } catch (e) {
      return userFacingError(e);
    }
  }

  /// Cập nhật AutoRule qua PUT /zones/{zoneId}/rules/{ruleId}. Trả về thông báo lỗi, null nếu thành công.
  Future<String?> updateAutomationRule(
    String zoneId,
    String ruleId,
    Map<String, dynamic> body,
  ) async {
    try {
      await AutomationApi.updateAutoRule(zoneId, ruleId, body);
      await _loadInventoryAndRules();
      _notify();
      return null;
    } catch (e) {
      return userFacingError(e);
    }
  }

  /// Xóa mềm (lưu trữ) AutoRule qua DELETE /zones/{zoneId}/rules/{ruleId}. Trả về thông báo lỗi, null nếu thành công.
  Future<String?> archiveAutomationRule(String ruleId) async {
    final rule = _automationRules
        .where((r) => r.ruleId == ruleId)
        .firstOrNull;
    final zoneId = rule?.zoneId;
    if (zoneId == null || zoneId.isEmpty) {
      return 'Không xác định được Zone của luật tự động.';
    }
    try {
      await AutomationApi.archiveAutoRule(zoneId, ruleId);
      _automationRules.removeWhere((r) => r.ruleId == ruleId);
      _notify();
      return null;
    } catch (e) {
      return userFacingError(e);
    }
  }

  /// Cập nhật ngưỡng môi trường mục tiêu của Zone (`PUT /control/environmental-configs`),
  /// đồng bộ lại `appliedRequirements` trên `FarmProvider` để đồng hồ đo & cảnh báo cập nhật ngay.
  Future<String?> updateZoneThresholds({
    required String zoneId,
    required double maxTemp,
    required double minSoil,
    required double maxSoil,
    double? targetHumidity,
    double? targetLux,
  }) async {
    try {
      await AutomationApi.updateEnvironmentalThresholds(
        zoneId,
        minSoil: minSoil,
        maxSoil: maxSoil,
        maxTemp: maxTemp,
        targetHumidity: targetHumidity,
        targetLux: targetLux,
      );
      await fetchFromApi(force: true);
      unawaited(refreshSchedulesAndRules());
      return null;
    } catch (e) {
      return userFacingError(e);
    }
  }
}
