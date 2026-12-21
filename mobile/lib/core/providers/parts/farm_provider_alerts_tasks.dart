part of '../farm_provider.dart';

extension FarmProviderAlertsTasks on FarmProvider {
  /// Xác nhận cảnh báo. Chỉ đánh dấu đã xem khi backend xác nhận; trả về false nếu thất bại.
  Future<bool> acknowledgeAlert(String alertId) async {
    return (await acknowledgeAlertWithError(alertId)) == null;
  }

  /// Xác nhận cảnh báo, trả về thông báo lỗi thân thiện hoặc null khi thành công.
  Future<String?> acknowledgeAlertWithError(String alertId) async {
    final targetId = alertId.toLowerCase();
    final idx = _alerts.indexWhere((a) => a.alertId.toLowerCase() == targetId);
    if (idx == -1) return 'Không tìm thấy cảnh báo cần xác nhận.';
    if (!_isApiConnected && !ApiService.isAuthenticated) {
      return 'Chưa kết nối máy chủ. Kiểm tra kết nối và thử lại.';
    }
    _alertRevision++;
    try {
      await AlertApi.acknowledge(
        alertId,
        notes: 'Đã xác nhận từ ứng dụng di động',
      );
      // Danh sách có thể vừa được tải lại: tìm lại theo mã thay vì dùng vị trí cũ.
      for (final a in _alerts) {
        if (a.alertId.toLowerCase() == targetId) {
          a.isAcknowledged = true;
          if (a.isOpen) a.status = 'Acknowledged';
        }
      }
      _markAlertNotificationsReadLocally(alertId);
      _alertRevision++;
      _notify();
      return null;
    } catch (e) {
      _alertRevision++;
      return userFacingError(e);
    }
  }

  /// Đóng cảnh báo (kèm hành động đã thực hiện). Trả về thông báo lỗi, hoặc null khi thành công.
  Future<String?> resolveAlert(String alertId, String actionTaken) async {
    if (!ApiService.isAuthenticated) return 'Chưa đăng nhập hệ thống.';
    final trimmed = actionTaken.trim();
    if (trimmed.isEmpty) return 'Bắt buộc ghi hành động đã làm.';
    final targetId = alertId.toLowerCase();
    _alertRevision++;
    try {
      await AlertApi.resolve(alertId, actionTaken: trimmed);
      for (final a in _alerts) {
        if (a.alertId.toLowerCase() == targetId) {
          a.isAcknowledged = true;
          a.status = 'Resolved';
          a.lastActionTaken = trimmed;
        }
      }
      _markAlertNotificationsReadLocally(alertId);
      _alertRevision++;
      _notify();
      return null;
    } catch (e) {
      _alertRevision++;
      return userFacingError(e);
    }
  }

  /// Đồng bộ cục bộ: khi người dùng đã xác nhận/đóng cảnh báo, đánh dấu đã đọc các thông báo cảnh báo khớp mã.
  void _markAlertNotificationsReadLocally(String alertId) {
    final target = alertId.toLowerCase();
    for (int i = 0; i < _notifications.length; i++) {
      final n = _notifications[i];
      if (!n.isRead &&
          n.type.toLowerCase() == 'alert' &&
          n.referenceId?.toLowerCase() == target) {
        _notifications[i] = n.copyWith(isRead: true);
      }
    }
  }

  /// Tải lại cảnh báo của trang trại đang chọn (gọi theo chu kỳ để cảnh báo mới tự hiện, không cần mở lại app).
  /// Lỗi thì giữ danh sách đang có.
  Future<void> refreshAlerts() async {
    if (_alertsInFlight || !_isApiConnected || _selectedFarmId.isEmpty) return;
    final farmId = _selectedFarmId;
    final revision = _alertRevision;
    _alertsInFlight = true;
    try {
      final fresh = await TaskApi.getAlerts(farmId);
      if (_isDisposed ||
          !_isApiConnected ||
          farmId != _selectedFarmId ||
          revision != _alertRevision) {
        return;
      }
      unawaited(PushNotificationService.notifyNewAlerts(fresh));
      final changed =
          _alertsError != null ||
          _alertFingerprint(fresh) != _alertFingerprint(_alerts);
      if (!changed) return;
      _alerts
        ..clear()
        ..addAll(fresh);
      _alertsError = null;
      _notify();
    } catch (e) {
      if (_isDisposed || farmId != _selectedFarmId) return;
      final msg = 'Không tải được cảnh báo: ${userFacingError(e)}';
      if (msg != _alertsError) {
        _alertsError = msg;
        _notify();
      }
    } finally {
      _alertsInFlight = false;
    }
  }

  String _alertFingerprint(List<AlertModel> list) => jsonEncode([
    for (final a in list)
      [
        a.alertId,
        a.title,
        a.message,
        a.severity,
        a.isAcknowledged,
        a.time,
        a.status,
        a.lastActionTaken,
      ],
  ]);

  /// Mọi tài khoản đã đăng nhập đều có hộp thông báo riêng trên backend (kể cả Nông dân: được giao việc, bị trả lại kết quả).
  bool get _pollsNotifications => ApiService.isAuthenticated;

  Future<void> fetchNotifications() async {
    final revision = _notificationRevision;
    // Người dùng đã (hoặc đang) đọc/xoá thông báo trong lúc chờ: kết quả này có thể đã cũ.
    bool outdated() =>
        revision != _notificationRevision || _notificationWrites > 0;
    try {
      const pageSize = 100;
      final apiNotifs = <AppNotificationModel>[];
      final seen = <String>{};
      for (var page = 1; ; page++) {
        final batch = await TaskApi.getNotifications(
          page: page,
          pageSize: pageSize,
        );
        if (outdated()) return;
        final previousCount = apiNotifs.length;
        apiNotifs.addAll(
          batch.where((notice) => seen.add(notice.notificationId)),
        );
        if (batch.length < pageSize || apiNotifs.length == previousCount) break;
      }
      if (outdated()) return;
      // Hiện thông báo mới chưa đọc lên thanh trạng thái Android/iOS (bỏ qua các thông báo cũ lúc mới đăng nhập).
      unawaited(
        PushNotificationService.notifyNewServerNotifications(apiNotifs),
      );
      // Được gọi định kỳ: dữ liệu không đổi thì không dựng lại giao diện.
      if (_notificationsError == null &&
          _notificationFingerprint(apiNotifs) ==
              _notificationFingerprint(_notifications)) {
        return;
      }
      // Gán cả khi rỗng: thông báo đã xóa trên máy chủ không được giữ lại trên máy.
      _notifications
        ..clear()
        ..addAll(apiNotifs);
      _notificationsError = null;
      _notify();
    } catch (e) {
      // Giữ danh sách hiện có khi không tải được.
      if (outdated()) return;
      final message = 'Không tải được thông báo: ${userFacingError(e)}';
      if (message == _notificationsError) return;
      _notificationsError = message;
      _notify();
    }
  }

  String _notificationFingerprint(List<AppNotificationModel> list) =>
      jsonEncode([
        for (final n in list)
          [
            n.notificationId,
            n.title,
            n.message,
            n.type,
            n.severity,
            n.isRead,
            n.targetUrl,
            n.referenceId,
            n.createdAt,
          ],
      ]);

  Future<T> _writeNotifications<T>(Future<T> Function() write) async {
    _notificationRevision++;
    _notificationWrites++;
    try {
      return await write();
    } finally {
      _notificationWrites--;
      _notificationRevision++;
    }
  }

  Future<void> markNotificationAsRead(String id) async {
    final idx = _notifications.indexWhere((n) => n.notificationId == id);
    if (idx != -1) {
      _notifications[idx] = _notifications[idx].copyWith(isRead: true);
      _notify();
      // Cập nhật lạc quan; máy chủ từ chối thì tải lại để không lệch trạng thái với backend.
      final ok = await _writeNotifications(
        () => TaskApi.markNotificationAsRead(id),
      );
      if (!ok) await fetchNotifications();
    }
  }

  Future<bool> markAllNotificationsAsRead() async {
    for (int i = 0; i < _notifications.length; i++) {
      _notifications[i] = _notifications[i].copyWith(isRead: true);
    }
    _notify();
    final ok = await _writeNotifications(TaskApi.markAllNotificationsAsRead);
    if (!ok) await fetchNotifications();
    return ok;
  }

  Future<bool> deleteNotification(String id) async {
    _notifications.removeWhere((n) => n.notificationId == id);
    _notify();
    final ok = await _writeNotifications(() => TaskApi.deleteNotification(id));
    if (!ok) await fetchNotifications();
    return ok;
  }

  Future<int> deleteAllReadNotifications() async {
    _notifications.removeWhere((n) => n.isRead);
    _notify();
    final deleted = await _writeNotifications(
      TaskApi.deleteAllReadNotifications,
    );
    if (deleted < 0) await fetchNotifications();
    return deleted;
  }

  TaskModel _withZoneName(TaskModel t) {
    final zone = _zones.where((z) => z.zoneId == t.zoneId).firstOrNull;
    return zone == null
        ? t
        : TaskModel(
            taskId: t.taskId,
            title: t.title,
            zoneName: zone.name,
            priority: t.priority,
            dueDate: t.dueDate,
            assignedFarmerName: t.assignedFarmerName,
            assignedFarmerId: t.assignedFarmerId,
            description: t.description,
            requirements: t.requirements,
            isCompleted: t.isCompleted,
            status: t.status,
            zoneId: t.zoneId,
            plantingSeasonId: t.plantingSeasonId,
            plantingSeasonName: t.plantingSeasonName,
            taskType: t.taskType,
            assignments: t.assignments,
            dueAtUtc: t.dueAtUtc,
            createdAtUtc: t.createdAtUtc,
          );
  }

  bool get _canReadTasks {
    final role = ApiService.appRole;
    return ApiService.isAuthenticated &&
        _selectedFarmId.isNotEmpty &&
        (role == AppRole.farmOwner || role == AppRole.farmer);
  }

  /// Tải lại công việc của trang trại đang chọn. Lỗi thì giữ danh sách đang có và trả về thông báo.
  Future<String?> refreshTasks() async {
    if (!_canReadTasks) return null;
    final farmId = _selectedFarmId;
    final revision = _taskRevision;
    try {
      final fresh = await TaskApi.getTasks(farmId);
      // Đã đổi trang trại hoặc vừa thao tác trên công việc trong lúc chờ: bỏ kết quả cũ.
      if (farmId == _selectedFarmId && revision == _taskRevision) {
        _applyTasks(fresh);
      }
      return null;
    } catch (e) {
      return userFacingError(e);
    }
  }

  /// Chỉ dựng lại giao diện khi dữ liệu thật sự đổi (hàm này được gọi định kỳ).
  void _applyTasks(List<TaskModel> fresh) {
    final next = [for (final t in fresh) _withZoneName(t)];
    if (_taskFingerprint(next) == _taskFingerprint(_tasks)) return;
    _tasks
      ..clear()
      ..addAll(next);
    _notify();
  }

  String _taskFingerprint(List<TaskModel> list) => jsonEncode([
    for (final t in list)
      [
        t.taskId,
        t.title,
        t.zoneId,
        t.zoneName,
        t.plantingSeasonId,
        t.plantingSeasonName,
        t.priority,
        t.status,
        t.assignedFarmerId,
        t.assignedFarmerName,
        t.description,
        t.requirements,
        t.dueAtUtc?.toIso8601String(),
        t.createdAtUtc?.toIso8601String(),
        for (final a in t.assignments)
          [
            a.farmerId,
            a.farmerName,
            a.status,
            a.progressPercent,
            a.progressNote,
            a.result,
            a.failureReason,
            a.imageUrls,
          ],
      ],
  ]);

  /// Tìm công việc theo mã (mở từ thông báo) với dữ liệu mới nhất.
  ///
  /// Công việc thuộc trang trại khác thì chuyển sang trang trại đó, vì mọi thao tác (duyệt, nộp...) đi theo
  /// trang trại đang chọn; `switchedToFarm` là tên trang trại vừa chuyển sang.
  Future<({bool found, String? switchedToFarm, String? error})> openTask(
    String taskId,
  ) async {
    final wanted = taskId.toLowerCase();
    bool has(List<TaskModel> list) =>
        list.any((t) => t.taskId.toLowerCase() == wanted);

    var error = await refreshTasks();
    if (has(_tasks) || !_canReadTasks) {
      return (found: has(_tasks), switchedToFarm: null, error: error);
    }
    final current = _selectedFarmId;
    for (final farm in List.of(_farms)) {
      if (farm.farmId == current) continue;
      try {
        final list = await TaskApi.getTasks(farm.farmId);
        if (!has(list)) continue;
        _fetchStartedAt =
            null; // đồng bộ lại cho trang trại mới, kể cả khi vừa đồng bộ xong
        selectFarm(farm.farmId);
        _applyTasks(list);
        return (found: true, switchedToFarm: farm.name, error: null);
      } catch (e) {
        error ??= userFacingError(e);
      }
    }
    return (found: false, switchedToFarm: null, error: error);
  }

  /// Thao tác thật trên công việc. Trả về thông báo lỗi, hoặc null khi thành công.
  Future<String?> performTaskAction(
    String taskId,
    String action, {
    String? result,
    String? failureReason,
    int? progressPercent,
    String? farmerId,
    String? notes,
    List<String>? imageUrls,
    double? harvestedKg,
    String? harvestQualityGrade,
  }) async {
    try {
      final updated = await TaskApi.updateTaskAction(_selectedFarmId, taskId, {
        'harvestedKg': ?harvestedKg,
        'harvestQualityGrade': ?harvestQualityGrade,
        'action': action,
        'result': ?result,
        'failureReason': ?failureReason,
        'progressPercent': ?progressPercent,
        'farmerId': ?farmerId,
        'notes': ?notes,
        if (imageUrls != null && imageUrls.isNotEmpty) 'imageUrls': imageUrls,
      });
      final idx = _tasks.indexWhere((t) => t.taskId == taskId);
      if (idx != -1) _tasks[idx] = _withZoneName(updated);
      _taskRevision++;
      _notify();
      return null;
    } catch (e) {
      return userFacingError(e);
    }
  }

  Future<String?> _replaceTask(
    String taskId,
    Future<TaskModel> Function() call,
  ) async {
    try {
      final updated = await call();
      final idx = _tasks.indexWhere((t) => t.taskId == taskId);
      if (idx != -1) _tasks[idx] = _withZoneName(updated);
      _taskRevision++;
      _notify();
      return null;
    } catch (e) {
      return userFacingError(e);
    }
  }

  /// Giao việc qua API. Trả về thông báo lỗi, hoặc null khi thành công; không tạo công việc cục bộ.
  Future<String?> addTask({
    required String title,
    required String zoneName,
    required String priority,
    required String dueDate,
    String? assignedFarmerId,
    String? assignedFarmerName,
    String? description,
    String? zoneId,
    String? plantingSeasonId,
    String? taskType,
    DateTime? dueAt,
  }) async {
    if (assignedFarmerId == null || zoneId == null)
      return 'Hãy chọn Zone và nhân công.';
    try {
      final created = await TaskApi.createTask(_selectedFarmId, {
        'zoneId': zoneId,
        if (plantingSeasonId != null && plantingSeasonId.isNotEmpty)
          'plantingSeasonId': plantingSeasonId,
        'title': title,
        'taskType': ?taskType,
        'description': description ?? '',
        'dueAtUtc': (dueAt ?? DateTime.now().add(const Duration(days: 1)))
            .toUtc()
            .toIso8601String(),
        'farmerIds': [assignedFarmerId],
      });
      _tasks.insert(0, _withZoneName(created));
      _taskRevision++;
      _notify();
      return null;
    } catch (e) {
      return userFacingError(e);
    }
  }
}
