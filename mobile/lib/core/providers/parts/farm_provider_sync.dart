part of '../farm_provider.dart';

extension FarmProviderSync on FarmProvider {
  /// Dữ liệu mẫu không bao giờ được hiển thị như dữ liệu thật của trang trại.
  void _clearSeedData() {
    _farmWeather = null;
    _tenant = null;
    _farms.clear();
    _fields.clear();
    _zones.clear();
    _farmers.clear();
    _actuators.clear();
    _alerts.clear();
    _notifications.clear();
    _tasks.clear();
    _automationRules.clear();
    _inventoryItems.clear();
  }

  Future<void> _loadInventory() async {
    final farmId = _selectedFarmId;
    try {
      final items = await TaskApi.getInventory(farmId);
      if (farmId != _selectedFarmId) return;
      _inventoryItems
        ..clear()
        ..addAll(items);
    } catch (_) {
      if (farmId == _selectedFarmId) _inventoryItems.clear();
    }
  }

  /// Tải luật của mọi Zone song song. Null biểu thị lỗi tải, danh sách rỗng biểu thị không có luật.
  /// Mỗi nhóm luật đi kèm đúng Zone đã hỏi, vì danh sách Zone có thể đổi trong lúc chờ.
  Future<List<(ZoneModel, List<Map<String, dynamic>>?)>> _fetchRulesRaw() =>
      Future.wait(
        List.of(_zones).map(
          (z) async => (
            z,
            await AutomationApi.getAutoRules(z.zoneId)
                .then<List<Map<String, dynamic>>?>((rules) => rules)
                .catchError((_) => null),
          ),
        ),
      );

  /// Dựng luật từ dữ liệu thô; cần danh sách actuator đã có để gắn tên thiết bị.
  void _applyRules(List<(ZoneModel, List<Map<String, dynamic>>?)> zoneRules) {
    final rules = <AutomationRuleModel>[];
    for (final (z, raw) in zoneRules) {
      if (raw == null) {
        rules.addAll(_automationRules.where((rule) => rule.zoneId == z.zoneId));
        continue;
      }
      for (final r in raw) {
        final actuator = _actuators
            .where((a) => a.actuatorId == r['actuatorId']?.toString())
            .firstOrNull;
        rules.add(
          AutomationRuleModel.fromJson(
            r,
            actuatorName: actuator?.name,
            defaultZoneName: z.name,
            defaultZoneId: z.zoneId,
          ),
        );
      }
    }
    _automationRules
      ..clear()
      ..addAll(rules);
  }

  /// Kéo-để-làm-mới ở màn Lịch & Luật: tải lại lịch tưới và luật tự động của mọi Zone song song.
  /// Lỗi mạng giữ nguyên danh sách đang có (không xoá dữ liệu cũ).
  Future<void> refreshSchedulesAndRules() async {
    await Future.wait([
      fetchSchedules(),
      () async {
        if (_zones.isEmpty) return;
        final farmId = _selectedFarmId;
        try {
          final raw = await _fetchRulesRaw();
          if (farmId != _selectedFarmId) return;
          _applyRules(raw);
          _notify();
        } catch (_) {}
      }(),
    ]);
  }

  Future<void> _loadInventoryAndRules() async {
    await _loadInventory();
    if (_zones.isEmpty) {
      _automationRules.clear();
      return;
    }
    final farmId = _selectedFarmId;
    final raw = await _fetchRulesRaw();
    if (farmId == _selectedFarmId) _applyRules(raw);
  }

  /// Gộp các lần gọi chồng nhau: lúc khởi động provider tự đồng bộ, màn hình đầu tiên lại gọi thêm một lần nữa,
  /// khiến toàn bộ ~60 lời gọi API chạy hai lần. Lần gọi đến khi lượt trước CÙNG trang trại mới bắt đầu (< 2 giây)
  /// dùng chung kết quả. Lần gọi muộn hơn (sau khi người dùng vừa sửa dữ liệu) hoặc đã đổi trang trại thì chạy lượt
  /// mới; lượt cũ về sau bị bỏ, và nơi đang chờ lượt cũ được chờ tiếp lượt mới.
  Future<void> fetchFromApi({bool force = false}) {
    final running = _fetchInFlight;
    final started = _fetchStartedAt;
    if (!force &&
        running != null &&
        started != null &&
        _fetchFarmId == _selectedFarmId &&
        DateTime.now().difference(started) < const Duration(seconds: 2)) {
      return running;
    }
    _fetchStartedAt = DateTime.now();
    _fetchFarmId = _selectedFarmId;
    final run = ++_fetchRun;
    late final Future<void> f;
    f = _fetchFromApiImpl(run)
        .then((_) => run == _fetchRun ? null : _fetchInFlight)
        .whenComplete(() {
          if (identical(_fetchInFlight, f)) _fetchInFlight = null;
        });
    _fetchInFlight = f;
    return f;
  }

  Future<void> _fetchFromApiImpl(int run) async {
    // null cho tới khi biết lượt này tải trang trại nào.
    String? farmId;
    // Đã có lượt mới hơn, hoặc người dùng đã đổi trang trại: không ghi dữ liệu của lượt này.
    bool stale() =>
        run != _fetchRun || (farmId != null && farmId != _selectedFarmId);
    _isLoadingApi = true;
    _syncError = null;
    _structureError = null;
    _notify();
    try {
      // 1. Tải song song danh tính người dùng và danh sách nông trại
      final initResults = await Future.wait([
        AccountApi.getMe(),
        FarmApi.getFarms(),
        AccountApi.getMyTenant(),
      ]);
      if (stale()) return;
      // Lỗi tạm thời (null) thì giữ hồ sơ đang có của phiên này.
      _me = initResults[0] as Map<String, dynamic>? ?? _me;
      _tenant = initResults[2] as Map<String, dynamic>?;
      unawaited(loadCropProfiles());
      var apiFarms = initResults[1] as List<FarmModel>;
      final isFarmer = parseAppRole(ApiService.userRole) == AppRole.farmer;
      // Chưa biết nông dân được giao Zone nào thì báo lỗi tải, không coi là "chưa được phân công".
      if (isFarmer && _me == null) {
        throw Exception('Không tải được hồ sơ người dùng. Vui lòng tải lại.');
      }
      // Nông dân chỉ làm việc trong trang trại được giao (`me.farmId`); backend vẫn trả mọi trang trại của tổ chức.
      if (isFarmer) {
        final own = _me?['farmId']?.toString().toLowerCase();
        if (own != null && own.isNotEmpty) {
          apiFarms = apiFarms
              .where((f) => f.farmId.toLowerCase() == own)
              .toList();
        }
      }

      if (apiFarms.isEmpty) {
        final savedTenant = _tenant;
        _clearSeedData();
        _tenant = savedTenant;
        _isApiConnected = true;
        unawaited(fetchNotifications().catchError((_) {}));
      } else {
        _isApiConnected = true;
        _farms
          ..clear()
          ..addAll(apiFarms);
        if (!_farms.any((f) => f.farmId == _selectedFarmId)) {
          _selectedFarmId = _farms.first.farmId;
        }
        final syncFarmId = _selectedFarmId;
        final syncFarmName = currentFarm.name;
        farmId = syncFarmId;
        _fetchFarmId = syncFarmId;

        // KTV chỉ làm việc qua API triển khai/kho; dữ liệu vận hành của farm (thời tiết, cảnh báo, actuator, telemetry, luật)
        // thuộc Owner/Farmer nên gọi sẽ nhận 403 hàng loạt.
        final isTech =
            parseAppRole(ApiService.userRole) == AppRole.platformTechnician;

        // 2. Chỉ Thửa đất (để tải Zone) và nhân sự (để gắn người phụ trách vào Zone) chặn việc hiện Zone. Thời tiết (API ngoài,
        // thường chậm nhất), cảnh báo, tác vụ, thông báo chạy song song và được áp sau, không làm trễ Zone.
        final fieldsFuture = FarmApi.getFields(syncFarmId)
            .then<List<FieldModel>?>((v) => v)
            .catchError((Object e) {
              if (!stale()) {
                _structureError =
                    'Không tải được Thửa đất: ${userFacingError(e)}';
              }
              return null;
            });
        final farmersFuture = _currentRole == 'OWNER'
            ? FarmApi.getFarmers()
                  .then<List<FarmerModel>?>((v) => v)
                  .catchError((Object e) {
                    if (!stale()) {
                      _syncError ??=
                          'Không tải được nhân công: ${userFacingError(e)}';
                    }
                    return null;
                  })
            : Future<List<FarmerModel>?>.value(<FarmerModel>[]);
        if (!isTech) {
          _isLoadingWeather = true;
        }
        final extrasFuture = Future.wait([
          isTech
              ? Future<Map<String, dynamic>?>.value(null)
              : FarmApi.getFarmWeather(syncFarmId).catchError((_) => null),
          // Lỗi tải → null: GIỮ danh sách đang có và báo lỗi, không biến thành "không có cảnh báo".
          isTech
              ? Future.value(<AlertModel>[])
              : TaskApi.getAlerts(
                  syncFarmId,
                ).then<List<AlertModel>?>((v) => v).catchError((Object e) {
                  if (!stale()) {
                    final msg =
                        'Không tải được cảnh báo: ${userFacingError(e)}';
                    _alertsError = msg;
                    _syncError ??= msg;
                  }
                  return null;
                }),
          if (parseAppRole(ApiService.userRole) == AppRole.farmOwner ||
              parseAppRole(ApiService.userRole) == AppRole.farmer)
            TaskApi.getTasks(
              syncFarmId,
            ).then<List<TaskModel>?>((v) => v).catchError((Object e) {
              if (!stale()) {
                _syncError ??=
                    'Không tải được công việc: ${userFacingError(e)}';
              }
              return null;
            })
          else
            Future.value(<TaskModel>[]),
          fetchNotifications().catchError((_) {}),
        ]);

        // Tải lỗi → GIỮ danh sách đang có (không biến thành rỗng) và báo lỗi qua structureError.
        // Tải lỗi thì chỉ giữ lại Thửa đất của ĐÚNG trang trại đang tải.
        final apiFields =
            (await fieldsFuture) ??
            _fields.where((f) => f.farmId == syncFarmId).toList();
        final apiFarmers = (await farmersFuture) ?? _farmers.toList();
        if (stale()) return;
        _fields
          ..clear()
          ..addAll(apiFields);
        _farmers
          ..clear()
          ..addAll(apiFarmers);

        // 3. Tải song song các Zones của toàn bộ Fields
        final zonesPerField = await Future.wait(
          apiFields.map(
            (field) =>
                FarmApi.getZones(
                  field.fieldId,
                  farmId: syncFarmId,
                  farmName: syncFarmName,
                  fieldName: field.name,
                ).catchError((Object e) {
                  if (!stale()) {
                    _structureError ??=
                        'Không tải được Zone của lô "${field.name}": ${userFacingError(e)}';
                  }
                  // Giữ Zone đã có của lô này thay vì xoá.
                  return _zones
                      .where((z) => z.fieldId == field.fieldId)
                      .toList();
                }),
          ),
        );
        if (stale()) return;

        _zones
          ..clear()
          ..addAll(zonesPerField.expand((list) => list));

        if (isFarmer) {
          final assignedZones = assignedZonesForCurrentFarmer;
          final assignedIds = assignedZones
              .map((zone) => zone.zoneId.toLowerCase())
              .toSet();
          _zones
            ..clear()
            ..addAll(assignedZones);
          _actuators.removeWhere(
            (actuator) => !assignedIds.contains(actuator.zoneId.toLowerCase()),
          );
          _schedules = [
            for (final schedule in _schedules)
              if (assignedIds.contains(schedule.zoneId.toLowerCase())) schedule,
          ];
          _automationRules.removeWhere(
            (rule) => !assignedIds.contains(rule.zoneId?.toLowerCase()),
          );
        }

        _syncZoneWorkers();

        // Báo cập nhật UI ngay lập tức để người dùng thấy farm, fields, zones mà không cần đợi tải sâu
        _isLoadingApi = false;
        _notify();

        // 4-5. Cảnh báo/tác vụ/thời tiết (đã tải song song từ trên) và dữ liệu vận hành sâu của Zone (thiết bị chấp hành, ngữ cảnh AI,
        // số đo, kho, luật) chạy ĐỒNG THỜI thay vì nối đuôi nhau.
        Future<void> applyFarmExtras() async {
          final r = await extrasFuture;
          if (stale()) return;
          final nextWeather = r[0] as Map<String, dynamic>?;
          if (nextWeather != null &&
              (nextWeather['temperature'] != null || _farmWeather == null)) {
            _farmWeather = nextWeather;
          }
          _isLoadingWeather = false;
          final alerts = r[1] as List<AlertModel>?;
          if (alerts != null) {
            _alerts
              ..clear()
              ..addAll(alerts);
            _alertsError = null;
          }
          final tasks = r[2] as List<TaskModel>?;
          if (tasks != null) {
            _tasks
              ..clear()
              ..addAll(tasks.map(_withZoneName));
          }
          _notify();
        }

        await Future.wait([
          applyFarmExtras(),
          if (!isTech) _syncOperationalData(stale),
        ]);
      }
    } catch (e) {
      // Lỗi mạng/máy chủ: GIỮ dữ liệu đang có, báo lỗi thay vì xoá như thể tài khoản trống.
      if (!stale()) _syncError = userFacingError(e);
    } finally {
      // Lượt cũ không tắt cờ "đang tải" của lượt mới hơn.
      if (run == _fetchRun) {
        _isLoadingApi = false;
        _isLoadingWeather = false;
        _notify();
      }
    }
  }

  /// Dữ liệu vận hành của Zone (không dành cho KTV). Kho, số đo và luật thô chỉ cần danh sách Zone nên tải CÙNG LÚC với thiết bị
  /// chấp hành/ngữ cảnh AI; luật chỉ được dựng sau khi có actuator (để gắn tên thiết bị).
  Future<void> _syncOperationalData(bool Function() stale) async {
    final inventoryFuture = _loadInventory();
    final rulesFuture = _fetchRulesRaw();
    final telemetryFuture = refreshAllZonesTelemetry();
    final schedulesFuture = fetchSchedules(
      farmId: _selectedFarmId,
    ).catchError((_) {});
    await _syncZoneActuatorsAndContext(stale);
    await Future.wait([inventoryFuture, telemetryFuture, schedulesFuture]);
    final rules = await rulesFuture;
    if (stale()) return;
    if (_zones.isEmpty) {
      _automationRules.clear();
    } else {
      _applyRules(rules);
    }
  }

  /// Thiết bị chấp hành và cây trồng/ngữ cảnh AI của từng Zone (tải song song).
  Future<void> _syncZoneActuatorsAndContext(bool Function() stale) async {
    if (_zones.isNotEmpty) {
      final epoch = _sessionEpoch;
      final zoneDetails = await Future.wait(
        _zones.map((z) async {
          // Lỗi tải thiết bị KHÔNG được coi là "Zone không có thiết bị": trả null để giữ danh sách cũ và ghi nhận lỗi.
          final actsFuture = FarmApi.fetchZoneActuators(z.zoneId)
              .then<List<ActuatorModel>?>((v) => v)
              .catchError((Object e) {
                if (epoch == _sessionEpoch && !stale()) {
                  _actuatorErrors[z.zoneId.toLowerCase()] = userFacingError(e);
                }
                return null;
              });
          final ctxFuture = AiApi.getAiContext(
            z.zoneId,
          ).catchError((_) => null);
          final res = await Future.wait([actsFuture, ctxFuture]);
          return (
            zoneId: z.zoneId,
            acts: res[0] as List<ActuatorModel>?,
            ctx: res[1] as Map<String, dynamic>?,
          );
        }),
      );
      if (epoch != _sessionEpoch || stale()) return;

      for (final d in zoneDetails) {
        final acts = d.acts;
        if (acts != null) {
          final idLower = d.zoneId.toLowerCase();
          _actuators.removeWhere((a) => a.zoneId.toLowerCase() == idLower);
          _actuators.addAll(acts);
          _actuatorErrors.remove(idLower);
        }
        final ctx = d.ctx;
        if (ctx != null && ctx['cropName'] != null) {
          final idx = _zones.indexWhere((z) => z.zoneId == d.zoneId);
          if (idx != -1) {
            final z = _zones[idx];
            // Zone API là nguồn chính của cây/giai đoạn (cây kèm giống, vd "Cà Chua (Beef F1)"); ngữ cảnh AI chỉ bù khi Zone API không có.
            final hasCrop = !z.currentCrop.startsWith('Chưa gán cây');
            final isInProgress = z.seasonStatus == 'InProgress';
            final hasStage =
                isInProgress && !z.currentStage.startsWith('Chưa có vụ');
            final reqs = ctx['requirements'];
            _zones[idx] = z.copyWith(
              currentCrop: hasCrop ? null : ctx['cropName'].toString(),
              currentStage: (!isInProgress || hasStage)
                  ? null
                  : (ctx['growthStageName']?.toString() ?? z.currentStage),
              cropContextIsDbBacked: true,
              appliedRequirements: reqs is List
                  ? [
                      for (final r in reqs)
                        if (r is Map) Map<String, dynamic>.from(r),
                    ]
                  : const [],
            );
          }
        }
      }
    }
  }

  static const _telemetryKeys = {
    'Temperature': ['TEMPERATURE'],
    'SoilMoisture': ['SOILMOISTURE'],
    'AirHumidity': ['AIRHUMIDITY'],
    'LightIntensity': ['LIGHTINTENSITY', 'LIGHT'],
  };

  /// Áp số đo mới nhất (từ FarmApi.getLatestTelemetry) lên một Zone; null khi không có gì thay đổi.
  /// Mỗi số đo có hiệu lực riêng: thiếu một cảm biến không làm mất các số đo còn lại.
  ZoneModel? _zoneWithTelemetry(ZoneModel z, Map<String, double> t) {
    double? read(String code) =>
        _telemetryKeys[code]!.map((k) => t[k]).whereType<double>().firstOrNull;
    final fresh = <String>{
      if (t['__hasFreshTelemetry'] == 1.0)
        for (final code in _telemetryKeys.keys)
          if (read(code) != null) code,
    };
    final hasAnyFresh =
        t['__hasFreshTelemetry'] == 1.0 &&
        (fresh.isNotEmpty || t.keys.any((k) => k != '__hasFreshTelemetry'));
    final temp = read('Temperature') ?? z.currentTemp;
    final moist = read('SoilMoisture') ?? z.currentSoilMoisture;
    final humid = read('AirHumidity') ?? z.currentHumidity;
    final lux = read('LightIntensity') ?? z.currentLux;
    final changed =
        temp != z.currentTemp ||
        moist != z.currentSoilMoisture ||
        humid != z.currentHumidity ||
        lux != z.currentLux ||
        hasAnyFresh != z.telemetryIsFresh ||
        !setEquals(fresh, z.freshMetrics);
    if (!changed) return null;
    return z.copyWith(
      currentTemp: temp,
      currentSoilMoisture: moist,
      currentHumidity: humid,
      currentLux: lux,
      telemetryIsFresh: hasAnyFresh,
      freshMetrics: fresh,
    );
  }

  /// Ghi nhận kết quả một lượt hỏi số đo của Zone ([t] null = không lấy được). Trả true khi Zone thay đổi.
  /// Hỏi hỏng 3 lần liên tiếp, hoặc đã hơn 1 phút không lấy được gì, thì số đo đang giữ bị coi là cũ.
  bool _applyTelemetry(String zoneId, Map<String, double>? t) {
    final targetId = zoneId.toLowerCase();
    final idx = _zones.indexWhere((z) => z.zoneId.toLowerCase() == targetId);
    if (idx == -1) return false;
    final zone = _zones[idx];
    final ZoneModel? updated;
    if (t != null) {
      _telemetryMisses.remove(targetId);
      _telemetryOkAt[targetId] = DateTime.now();
      updated = _zoneWithTelemetry(zone, t);
    } else {
      final misses = (_telemetryMisses[targetId] ?? 0) + 1;
      _telemetryMisses[targetId] = misses;
      final okAt = _telemetryOkAt[targetId];
      final stale =
          misses >= 3 ||
          (okAt != null &&
              DateTime.now().difference(okAt) > const Duration(minutes: 1));
      updated = stale && zone.telemetryIsFresh
          ? zone.copyWith(telemetryIsFresh: false, freshMetrics: const {})
          : null;
    }
    if (updated == null) return false;
    _zones[idx] = updated;
    return true;
  }

  /// Đồng bộ ngay số đo & trạng thái tín hiệu vừa nhận ở `ZoneClimatePanel` về `FarmProvider`
  /// để Trang chủ (Dashboard) và Chi tiết Zone luôn hiển thị thống nhất 100%.
  void syncZoneTelemetryFromRaw(String zoneId, Map<String, dynamic> rawJson) {
    final parsed = FarmApi.parseLatestTelemetryMap(rawJson);
    if (parsed == null) return;
    if (_applyTelemetry(zoneId, parsed)) _notify();
  }

  /// Làm mới ngay số đo & trạng thái tín hiệu của một Zone (gọi tức thì khi đổi Zone trên Trang chủ).
  Future<void> refreshZoneTelemetry(String zoneId) async {
    if (!_isApiConnected || zoneId.isEmpty) return;
    final epoch = _sessionEpoch;
    try {
      final telemetry = await FarmApi.getLatestTelemetry(zoneId);
      if (epoch != _sessionEpoch) return;
      if (telemetry != null) _lastTelemetryReceivedAt = DateTime.now();
      if (_applyTelemetry(zoneId, telemetry)) _notify();
    } catch (_) {}
  }

  /// Tải số đo mới nhất cho các Zone (trừ [exceptZoneId], thường là Zone đang chọn được hỏi riêng trong cùng vòng).
  Future<void> refreshAllZonesTelemetry({String? exceptZoneId}) async {
    final epoch = _sessionEpoch;
    final ids = [
      for (final z in _zones)
        if (z.zoneId != exceptZoneId) z.zoneId,
    ];
    if (ids.isEmpty) return;
    final results = await Future.wait(
      ids.map((id) => FarmApi.getLatestTelemetry(id).catchError((_) => null)),
    );
    if (epoch != _sessionEpoch || _isDisposed) return;
    var any = false;
    for (var i = 0; i < ids.length; i++) {
      if (_applyTelemetry(ids[i], results[i])) any = true;
    }
    if (any) _notify();
  }

  void _startRealtimeSensorTimer() {
    _realtimeTimer?.cancel();
    if (!_lifecycleObserverAdded) {
      WidgetsBinding.instance.addObserver(this);
      _lifecycleObserverAdded = true;
    }
    // Cập nhật vi khí hậu thực tế từ trạm cảm biến LoRa mỗi 5 giây
    _realtimeTimer = Timer.periodic(const Duration(seconds: 5), (_) async {
      // THÔNG BÁO mới (việc được giao, kết quả đã nộp, cọc, nghiệm thu...) phải tự hiện trong khoảng 10 giây (F-15) cho
      // mọi vai trò dùng app, không cần mở lại.
      if (_pollsNotifications && !_notificationsInFlight) {
        _notificationsInFlight = true;
        unawaited(
          fetchNotifications().whenComplete(
            () => _notificationsInFlight = false,
          ),
        );
      }
      // KTV không có quyền đọc telemetry của farm (403): không hỏi.
      if (parseAppRole(ApiService.userRole) == AppRole.platformTechnician) {
        return;
      }
      // Cảnh báo mới phải tự hiện trong khoảng 10 giây (F-15). Chạy riêng, không chờ số đo.
      unawaited(refreshAlerts());
      // Lần hỏi trước chưa xong (mạng chậm) thì bỏ lượt này, tránh dồn nhiều yêu cầu chồng nhau.
      if (_pollInFlight) return;
      // Zone không được chọn cũng hiện số đo trên danh sách và bản đồ nên cùng nhịp (F-15: số đo mới trong 10 giây).
      if (_isApiConnected && _zones.length > 1 && !_otherZonesInFlight) {
        _otherZonesInFlight = true;
        unawaited(
          refreshAllZonesTelemetry(
            exceptZoneId: currentZone.zoneId,
          ).whenComplete(() => _otherZonesInFlight = false),
        );
      }
      // Nếu đang kết nối API, thử lấy số liệu đo từ API cho Zone hiện tại
      if (_isApiConnected &&
          zones.isNotEmpty &&
          currentZone.zoneId.isNotEmpty) {
        _pollInFlight = true;
        try {
          final curZ = currentZone;
          final telemetry = await FarmApi.getLatestTelemetry(curZ.zoneId);
          if (telemetry != null) _lastTelemetryReceivedAt = DateTime.now();
          // Số đo không đổi thì không dựng lại giao diện; không lấy được nhiều lần thì chuyển sang "cũ".
          if (_applyTelemetry(curZ.zoneId, telemetry)) _notify();
          // Đồng bộ trạng thái rơ-le chấp hành của zone hiện tại mỗi 5 giây (kể cả zone chưa có cảm biến).
          try {
            final epoch = _sessionEpoch;
            final freshActs = await FarmApi.getZoneActuators(curZ.zoneId);
            if (epoch != _sessionEpoch) return;
            final zIdLower = curZ.zoneId.toLowerCase();
            final mergedActs = [
              for (final fresh in freshActs)
                if (_actuatorWatchers.containsKey(fresh.actuatorId))
                  (_actuators
                          .where((a) => a.actuatorId == fresh.actuatorId)
                          .firstOrNull ??
                      fresh)
                else
                  fresh,
            ];
            final oldActs = _actuators
                .where((a) => a.zoneId.toLowerCase() == zIdLower)
                .toList();
            bool actsChanged = oldActs.length != mergedActs.length;
            if (!actsChanged) {
              for (int j = 0; j < oldActs.length; j++) {
                if (oldActs[j].actuatorId != mergedActs[j].actuatorId ||
                    oldActs[j].isRunning != mergedActs[j].isRunning ||
                    oldActs[j].awaitingAck != mergedActs[j].awaitingAck ||
                    oldActs[j].statusUnverified !=
                        mergedActs[j].statusUnverified ||
                    oldActs[j].remainingMinutes !=
                        mergedActs[j].remainingMinutes ||
                    oldActs[j].name != mergedActs[j].name ||
                    oldActs[j].emergencyLocked !=
                        mergedActs[j].emergencyLocked ||
                    oldActs[j].automationHoldUntilUtc !=
                        mergedActs[j].automationHoldUntilUtc ||
                    oldActs[j].activeSource != mergedActs[j].activeSource ||
                    oldActs[j].emergencyStopStatus !=
                        mergedActs[j].emergencyStopStatus ||
                    oldActs[j].pendingAction != mergedActs[j].pendingAction) {
                  actsChanged = true;
                  break;
                }
              }
            }
            if (actsChanged) {
              _actuators.removeWhere((a) => a.zoneId.toLowerCase() == zIdLower);
              _actuators.addAll(mergedActs);
              _notify();
            }
          } catch (_) {}
        } catch (_) {
        } finally {
          _pollInFlight = false;
        }
        // API connected: stale or missing readings must not be replaced by generated values.
        return;
      }
    });
  }

  /// Khớp danh sách nhân công với từng Zone dựa trên quyền Zone (UserZoneAccess).
  void _syncZoneWorkers() {
    for (int i = 0; i < _zones.length; i++) {
      final z = _zones[i];
      final workers = getWorkersForZone(z.zoneId);
      if (workers.isNotEmpty) {
        final names = workers.map((w) => w.name).join(', ');
        final role = workers.length == 1
            ? (workers.first.role.isNotEmpty ? workers.first.role : 'Nông dân')
            : '${workers.length} nhân công phụ trách';
        _zones[i] = z.copyWith(assignedWorkerName: names, workerRole: role);
      } else {
        _zones[i] = z.copyWith(clearAssignedWorker: true);
      }
    }
  }
}
