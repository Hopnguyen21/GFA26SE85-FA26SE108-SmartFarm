part of '../farm_provider.dart';

extension FarmProviderStructure on FarmProvider {
  Future<void> fetchWeatherForCurrentFarm() async {
    if (_selectedFarmId.isEmpty) return;
    final farmId = _selectedFarmId;
    _isLoadingWeather = true;
    _notify();
    try {
      final res = await FarmApi.getFarmWeather(farmId);
      if (res != null &&
          farmId == _selectedFarmId &&
          (res['temperature'] != null || _farmWeather == null)) {
        _farmWeather = res;
      }
    } catch (_) {
      // Giữ nguyên dữ liệu thời tiết trước đó nếu kết nối tạm thời thất bại
    } finally {
      if (farmId == _selectedFarmId) {
        _isLoadingWeather = false;
      }
      _notify();
    }
  }

  void selectFarm(String farmId) {
    if (_selectedFarmId != farmId) {
      _selectedFarmId = farmId;
      _selectedFieldId = null; // reset field filter when changing farm
      _selectedZoneIndex = 0;
      _farmWeather = null;
      _alerts.clear();
      _alertsError = null;
      _tasks.clear();
      _schedules = [];
      _actuators.clear();
      _actuatorErrors.clear();
      _automationRules.clear();
      _notify();
      if (_isApiConnected) {
        fetchFromApi();
      }
    }
  }

  void selectField(String? fieldId) {
    _selectedFieldId = fieldId;
    _selectedZoneIndex = 0;
    _notify();
  }

  void selectZone(int index) {
    final visible = zones;
    if (index >= 0 && index < visible.length) {
      _selectedZoneIndex = index;
      _notify();
      refreshCurrentZoneActuators();
      unawaited(refreshZoneTelemetry(visible[index].zoneId));
    }
  }

  /// Chọn Zone theo mã cho màn mở thẳng vào một Zone, kể cả khi bộ lọc Thửa đất đang ẩn Zone đó (bỏ bộ lọc) hoặc Zone
  /// thuộc trang trại khác. Trả false khi app không có Zone này.
  bool selectZoneById(String zoneId) {
    final id = zoneId.toLowerCase();
    bool matches(ZoneModel z) => z.zoneId.toLowerCase() == id;
    final target = _zones.where(matches).firstOrNull;
    if (target == null) return false;
    if (target.farmId != _selectedFarmId) selectFarm(target.farmId);
    if (!zones.any(matches)) selectField(null);
    final index = zones.indexWhere(matches);
    if (index < 0) return false;
    selectZone(index);
    return true;
  }

  /// Tải lại thiết bị chấp hành của một Zone:[zoneId] nếu có (vd. Zone Detail đang mở), mặc định là Zone đang chọn.
  Future<void> refreshCurrentZoneActuators({String? zoneId}) async {
    if (!_isApiConnected || _zones.isEmpty) return;
    try {
      final curZ = zoneId == null
          ? currentZone
          : _zones.firstWhere(
              (z) => z.zoneId.toLowerCase() == zoneId.toLowerCase(),
              orElse: () => currentZone,
            );
      final zIdLower = curZ.zoneId.toLowerCase();
      final epoch = _sessionEpoch;
      try {
        final zoneActs = await FarmApi.fetchZoneActuators(curZ.zoneId);
        if (epoch != _sessionEpoch) return;
        _actuators.removeWhere((a) => a.zoneId.toLowerCase() == zIdLower);
        _actuators.addAll(zoneActs);
        _actuatorErrors.remove(zIdLower);
      } catch (e) {
        if (epoch != _sessionEpoch) return;
        // Giữ danh sách cũ và ghi nhận lỗi để giao diện báo "không tải được" thay vì "chưa có thiết bị".
        _actuatorErrors[zIdLower] = userFacingError(e);
      }
      _notify();
    } catch (_) {}
  }

  /// Tạo trang trại thật qua API rồi đồng bộ lại; trả về thông báo lỗi (null nếu thành công).
  /// Giữ cho nơi gọi cũ; luồng mới dùng [createFarm] để phân biệt "đã tạo" với "tải lại lỗi".
  Future<String?> addFarm({
    required String name,
    required String address,
    required double totalAreaM2,
    double? latitude,
    double? longitude,
  }) async {
    final r = await createFarm(
      name: name,
      address: address,
      totalAreaM2: totalAreaM2,
      latitude: latitude,
      longitude: longitude,
    );
    return r.error;
  }

  /// Tạo Farm trên server. Thành công chỉ khi server trả mã Farm hợp lệ. Sau khi tạo, chọn đúng Farm mới rồi tải lại;
  /// nếu tải lại lỗi thì Farm vẫn là "đã tạo" ([FarmCreateResult.refreshFailed]) và giữ mã Farm vừa tạo.
  Future<FarmCreateResult> createFarm({
    required String name,
    required String address,
    required double totalAreaM2,
    double? latitude,
    double? longitude,
  }) async {
    if (_creatingFarm)
      return const FarmCreateResult(
        error: 'Đang tạo trang trại, vui lòng chờ.',
      );
    final addr = address.trim();
    if (addr.isEmpty)
      return const FarmCreateResult(
        error: 'Cần có địa chỉ thực địa của trang trại.',
      );
    _creatingFarm = true;
    try {
      Map<String, dynamic> created;
      try {
        created = await FarmApi.createFarm(
          name: name,
          locationText: addr,
          latitude: latitude,
          longitude: longitude,
          totalAreaM2: totalAreaM2,
        );
      } catch (e) {
        return FarmCreateResult(error: userFacingError(e));
      }
      final id = parseCreatedFarmId(created);
      if (id == null) {
        return const FarmCreateResult(
          error:
              'Máy chủ không trả mã trang trại hợp lệ. Hãy tải lại danh sách để kiểm tra trước khi tạo lại, tránh tạo trùng.',
        );
      }
      _selectedFarmId = id;
      _selectedFieldId = null;
      _selectedZoneIndex = 0;
      await fetchFromApi(); // fetchFromApi không ném lỗi: kết quả nằm ở syncError
      String? refreshError = _syncError;
      if (refreshError == null &&
          !_farms.any((f) => f.farmId.toLowerCase() == id.toLowerCase())) {
        refreshError = 'Trang trại vừa tạo chưa xuất hiện trong danh sách.';
      }
      // Người dùng đã chọn trang trại khác trong lúc tải thì giữ lựa chọn của họ.
      if (refreshError == null &&
          _selectedFarmId.toLowerCase() == id.toLowerCase())
        _selectedFarmId = _farms
            .firstWhere((f) => f.farmId.toLowerCase() == id.toLowerCase())
            .farmId;
      return FarmCreateResult(farmId: id, refreshError: refreshError);
    } finally {
      _creatingFarm = false;
    }
  }

  /// Tạo thửa đất thật qua API (bắt buộc có ranh giới); trả về thông báo lỗi (null nếu thành công).
  Future<String?> addField({
    required String farmId,
    required String name,
    required String description,
    required double areaM2,
    List<LatLng>? polygon,
  }) async {
    if (polygon == null || polygon.length < 3)
      return 'Cần vẽ ranh giới thửa đất trên bản đồ (tối thiểu 3 điểm).';
    // Chặn thửa đè lên thửa đã có của cùng trang trại ở mọi đường tạo (backend không kiểm tra việc này).
    final overlapError = MiniGISMapPicker.validateBoundary(
      polygon,
      existingPolygons: [
        for (final f in _fields)
          if (f.farmId == farmId && f.polygon != null)
            {'name': f.name, 'polygon': f.polygon},
      ],
      level: 'FIELD',
    );
    if (overlapError != null) return overlapError;
    try {
      // KHÔNG tự sửa diện tích trang trại: nếu thửa đất vượt diện tích còn lại,
      // backend từ chối và người dùng thấy lỗi để tự quyết định.
      final trimmedSoil = description.trim();
      final created = await FarmApi.createField(
        farmId: farmId,
        name: name,
        areaM2: areaM2,
        soilType: trimmedSoil.isEmpty ? null : trimmedSoil,
        boundaryGeoJson: FarmApi.polygonGeoJson([
          for (final p in polygon) [p.latitude, p.longitude],
        ]),
      );
      final id = '${created['fieldId'] ?? created['id'] ?? ''}';
      if (id.isNotEmpty) _selectedFieldId = id;
      await fetchFromApi();
      return null;
    } catch (e) {
      return userFacingError(e);
    }
  }

  /// Tạo Zone thật qua API (bắt buộc có thửa đất và ranh giới); trả về thông báo lỗi (null nếu thành công).
  /// Cây trồng không gắn khi tạo Zone: backend gán cây thông qua Vụ mùa (Farming Season).
  /// Tạo Zone trên máy chủ. Nếu chọn nhân công thì cấp quyền xem/nhận việc Zone mới cho họ (PUT /users/{id}/zone-access,
  /// giữ nguyên các Zone họ đã có). Trả về error khi tạo thất bại, warning khi Zone đã tạo nhưng chưa gán được nhân công.
  Future<({String? error, String? warning, String? zoneId})> addNewZone({
    required String name,
    required double areaM2,
    String? assignFarmerId,
    String? customFieldId,
    List<LatLng>? polygon,
    String? growthProfileId,
  }) async {
    final fieldId =
        customFieldId ??
        _selectedFieldId ??
        fieldsForCurrentFarm.firstOrNull?.fieldId;
    if (fieldId == null || fieldId.isEmpty) {
      return (
        error: 'Chưa có thửa đất để tạo Zone.',
        warning: null,
        zoneId: null,
      );
    }
    if (polygon == null || polygon.length < 3) {
      return (
        error: 'Cần vẽ ranh giới Zone trên bản đồ (tối thiểu 3 điểm).',
        warning: null,
        zoneId: null,
      );
    }
    final String? zoneId;
    try {
      final created = await FarmApi.createZone(
        fieldId: fieldId,
        name: name,
        areaM2: areaM2,
        polygonGeoJson: FarmApi.polygonGeoJson([
          for (final p in polygon) [p.latitude, p.longitude],
        ]),
        growthProfileId: growthProfileId,
      );
      zoneId = created['zoneId']?.toString();
    } catch (e) {
      return (error: userFacingError(e), warning: null, zoneId: null);
    }

    String? warning;
    if (assignFarmerId != null && zoneId != null) {
      final farmer = _farmers
          .where((f) => f.farmerId == assignFarmerId)
          .firstOrNull;
      try {
        await AccountApi.updateFarmerZoneAccess(assignFarmerId, [
          for (final z in farmer?.zoneAccess ?? const <ZoneAccessItem>[])
            {'zoneId': z.zoneId, 'canControl': z.canControl},
          {'zoneId': zoneId, 'canControl': false},
        ]);
      } catch (e) {
        warning = 'Chưa gán được nhân công: ${userFacingError(e)}';
      }
    }
    await fetchFromApi();
    return (error: null, warning: warning, zoneId: zoneId);
  }
}

/// Kết quả tạo Farm. `error != null` = chưa tạo được. `refreshError != null` = ĐÃ tạo nhưng tải lại danh sách lỗi.
class FarmCreateResult {
  final String? farmId;
  final String? error;
  final String? refreshError;
  const FarmCreateResult({this.farmId, this.error, this.refreshError});

  bool get created => error == null && farmId != null;
  bool get refreshFailed => created && refreshError != null;
}

/// Lấy mã Farm từ phản hồi tạo Farm; null nếu thiếu, rỗng hoặc là GUID rỗng.
String? parseCreatedFarmId(Map<String, dynamic> created) {
  final raw =
      (created['farmId'] ?? created['FarmId'] ?? created['id'] ?? created['Id'])
          ?.toString()
          .trim();
  if (raw == null ||
      raw.isEmpty ||
      raw == 'null' ||
      raw == '00000000-0000-0000-0000-000000000000')
    return null;
  return raw;
}
