part of '../farm_provider.dart';

extension FarmProviderChatSchedules on FarmProvider {
  /// Đặt lại toàn bộ danh sách tin nhắn (khôi phục từ API)
  void setChatMessages(List<ChatMessageModel> msgs) {
    _chatMessages.clear();
    _chatMessages.addAll(msgs);
    _notify();
  }

  /// Thêm tin nhắn vào chat (dùng bởi AiAssistantScreen sau khi gọi API thực)
  void addChatMessage(ChatMessageModel msg) {
    _chatMessages.add(msg);
    _notify();
  }

  void refreshChatState() {
    _notify();
  }

  Future<void> fetchSchedules({String? zoneId, String? farmId}) async {
    final epoch = _sessionEpoch;
    _schedulesLoading = true;
    _notify();
    try {
      // Lịch tưới lấy theo từng Zone (backend không có API theo Farm); không chỉ định Zone thì gộp các Zone của Farm.
      final targetFarm = farmId ?? _selectedFarmId;
      final zoneIds = zoneId != null
          ? [zoneId]
          : _zones
                .where((z) => z.farmId == targetFarm)
                .map((z) => z.zoneId)
                .toList();
      // fetchZoneSchedules ném lỗi khi không tải được → rơi vào catch và GIỮ danh sách cũ,
      // thay vì hiểu nhầm lỗi mạng là "Zone không có lịch".
      final lists = await Future.wait(
        zoneIds.map((id) => AutomationApi.fetchZoneSchedules(id)),
      );
      if (epoch != _sessionEpoch || _isDisposed) return;
      final list = lists.expand((x) => x).toList();
      if (zoneId == null && targetFarm != _selectedFarmId) {
        // Đã đổi trang trại trong lúc chờ: bỏ kết quả, lượt tải của trang trại mới sẽ cập nhật.
      } else if (zoneId != null) {
        // Chỉ làm mới một Zone: thay lịch của Zone đó, giữ lịch các Zone khác.
        final z = zoneId.toLowerCase();
        _schedules = [
          for (final s in _schedules)
            if (s.zoneId.toLowerCase() != z) s,
          ...list,
        ];
      } else {
        _schedules = list; // gán cả khi rỗng để phản ánh việc đã xóa hết lịch
      }
      BusinessParametersStore.refresh(); // lấy ngưỡng mưa/tỷ lệ cọc Admin vừa đổi
    } catch (_) {
      // Giữ danh sách hiện có khi không tải được.
    }
    _schedulesLoading = false;
    _notify();
  }

  String? get lastScheduleError => _lastScheduleError;

  /// Bật/tắt một lịch tưới. PUT của backend ghi đè toàn bộ lịch, nên luôn đọc lại lịch THẬT từ máy chủ ngay trước khi
  /// gửi (bộ nhớ app có thể chưa có hoặc đã cũ, ví dụ vừa sửa trên web). Không đọc được lịch thì không gửi gì.
  Future<bool> toggleScheduleEnabled(
    String scheduleId,
    bool enable, {
    String? zoneId,
  }) async {
    _lastScheduleError = null;
    final cached = _schedules
        .where((s) => s.scheduleId == scheduleId)
        .firstOrNull;
    final targetZoneId = zoneId?.isNotEmpty == true
        ? zoneId!
        : cached?.zoneId ?? '';
    if (targetZoneId.isEmpty) {
      _lastScheduleError = 'Không xác định được Zone của lịch tưới.';
      return false;
    }
    try {
      final fresh = await AutomationApi.fetchZoneSchedules(targetZoneId);
      final current = fresh
          .where((s) => s.scheduleId == scheduleId)
          .firstOrNull;
      if (current == null) {
        _lastScheduleError = 'Không tìm thấy lịch tưới trên máy chủ.';
        return false;
      }
      final saved = await AutomationApi.updateSchedule(
        targetZoneId,
        scheduleId,
        name: current.name,
        cronExpression: current.cronExpression,
        durationSeconds: current.durationSeconds,
        enableRainDelay: current.enableRainDelay,
        rainThresholdPercent: current.rainThresholdPercent,
        isActive: enable,
      );
      final updated = saved['scheduleId'] != null
          ? ScheduleModel.fromJson(saved)
          : null;
      final zone = targetZoneId.toLowerCase();
      _schedules = [
        for (final s in _schedules)
          if (s.zoneId.toLowerCase() != zone) s,
        for (final s in fresh)
          if (s.scheduleId != scheduleId)
            s
          else
            updated ?? (s..isActive = enable),
      ];
      _notify();
      return true;
    } catch (e) {
      _lastScheduleError = userFacingError(e);
      return false;
    }
  }

  /// Xóa mềm (lưu trữ) một lịch tưới qua DELETE /zones/{zoneId}/schedules/{scheduleId}. Trả về thông báo lỗi, null nếu thành công.
  Future<String?> archiveSchedule(
    String scheduleId, {
    required String zoneId,
  }) async {
    if (zoneId.isEmpty) return 'Không xác định được Zone của lịch tưới.';
    try {
      await AutomationApi.archiveSchedule(zoneId, scheduleId);
      _schedules.removeWhere((s) => s.scheduleId == scheduleId);
      _notify();
      await fetchSchedules(zoneId: zoneId);
      return null;
    } catch (e) {
      return userFacingError(e);
    }
  }

  /// Cập nhật nội dung lịch tưới qua PUT /zones/{zoneId}/schedules/{scheduleId}. Trả về thông báo lỗi, null nếu thành công.
  Future<String?> updateScheduleDetails({
    required String zoneId,
    required String scheduleId,
    required String name,
    required String cronExpression,
    required int durationSeconds,
    required bool enableRainDelay,
    required double rainThresholdPercent,
    required bool isActive,
  }) async {
    if (zoneId.isEmpty) return 'Không xác định được Zone của lịch tưới.';
    try {
      await AutomationApi.updateSchedule(
        zoneId,
        scheduleId,
        name: name,
        cronExpression: cronExpression,
        durationSeconds: durationSeconds,
        enableRainDelay: enableRainDelay,
        rainThresholdPercent: rainThresholdPercent,
        isActive: isActive,
      );
      await fetchSchedules(zoneId: zoneId);
      return null;
    } catch (e) {
      return userFacingError(e);
    }
  }
}
