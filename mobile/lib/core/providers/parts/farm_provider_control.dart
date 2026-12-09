part of '../farm_provider.dart';

/// Nhận diện lỗi 409 từ backend khi có lệnh tự động (lịch/AutoRule) đang chạy và cần `overrideActiveSchedules: true`.
bool isAutomatedConflictError(String raw) {
  final low = raw.toLowerCase();
  return low.contains('automated command is active') ||
      low.contains('đang có lệnh tự động');
}

/// Việt hóa các lý do từ chối ưu tiên/xung đột phổ biến của backend để người dùng biết cần làm gì.
String friendlyActuatorCommandError(String raw) {
  final low = raw.toLowerCase();
  if (low.contains('automated command is active')) {
    return 'Đang có lệnh tự động (lịch/luật) chạy trên thiết bị này. Bạn có thể chọn ghi đè an toàn bằng lệnh thủ công hoặc chờ lệnh kết thúc.';
  }
  if (low.contains('manual command is already active')) {
    return 'Đang có một lệnh thủ công chạy trong Zone này. Hãy tắt lệnh đó trước.';
  }
  if (low.contains('conflicts with this ai-approved action')) {
    return 'Đang có lệnh khác hoạt động trên thiết bị này nên chưa thể thực thi khuyến nghị AI.';
  }
  return raw;
}

extension FarmProviderControl on FarmProvider {
  /// Bật/tắt thiết bị chấp hành. Trả về null khi backend nhận lệnh, hoặc thông báo lỗi để hiển thị.
  /// Giống web: KHÔNG tự đổi sang "đang chạy" trước khi có phản hồi; chỉ báo chạy khi gateway ACK (HTTP 202 chỉ nghĩa là
  /// đã lưu/đã gửi), phần còn lại do bộ hỏi trạng thái thật (2 giây/lần) cập nhật. `lastActuatorNotice` giữ câu thông báo.
  Future<String?> toggleActuator(
    String actuatorId, {
    int? durationMinutes,
    bool? turnOn,
    bool overrideActiveSchedules = false,
  }) async {
    lastActuatorNotice = null;
    final actIndex = _actuators.indexWhere((a) => a.actuatorId == actuatorId);
    if (actIndex == -1) return 'Không tìm thấy thiết bị chấp hành.';
    if (!_isApiConnected) {
      return 'Chưa kết nối máy chủ, không thể gửi lệnh điều khiển.';
    }
    final act = _actuators[actIndex];
    // Chưa xác minh được trạng thái thì mặc định là TẮT (hướng an toàn).
    final targetRunning = turnOn ?? !act.mayBeRunning;
    final maxMins = act.maxDurationMinutes.clamp(1, 30);
    final defaultMins = maxMins < 15 ? maxMins : 15;
    final minutes = (durationMinutes ?? defaultMins).clamp(1, maxMins);
    final action = targetRunning ? 'TurnOn' : 'TurnOff';
    _actuatorWatchers.remove(actuatorId)?.call();
    if (_actuatorProblems.remove(actuatorId) != null) _notify();
    try {
      final result = await AutomationApi.sendActuatorCommand(
        zoneId: act.zoneId,
        actuatorId: act.actuatorId,
        action: action,
        durationSeconds: targetRunning ? minutes * 60 : 1,
        overrideActiveSchedules: overrideActiveSchedules,
      );
      if (result.failed) {
        return result.errorMessage?.isNotEmpty == true
            ? result.errorMessage
            : 'Gateway không thực hiện được lệnh (${result.status}).';
      }
      final verb = targetRunning ? 'BẬT' : 'TẮT';
      if (result.acknowledged) {
        act.isRunning = targetRunning;
        act.statusUnverified = false;
        act.remainingMinutes = targetRunning ? minutes : 0;
        lastActuatorNotice =
            'Đã phát lệnh $verb thiết bị [${act.name}] qua LoRa Gateway và được xác nhận.';
        _notify();
      } else {
        act.awaitingAck = true;
        lastActuatorNotice =
            'Đã gửi lệnh $verb thiết bị [${act.name}], đang chờ gateway xác nhận.';
        _notify();
      }
      watchCommand(
        act,
        expectRunning: targetRunning,
        commandId: result.commandId,
        awaitingFeedback: !result.acknowledged,
      );
      return null;
    } catch (e) {
      return friendlyActuatorCommandError(userFacingError(e));
    }
  }

  /// Theo dõi lệnh mà màn khác tự gửi thẳng qua API, để hết hạn/thất bại vẫn được báo như lệnh gửi từ [toggleActuator].
  void watchSentCommand({
    required String zoneId,
    required String actuatorId,
    required String actuatorName,
    required bool expectRunning,
    required ActuatorCommandResult result,
  }) {
    if (result.failed) return;
    watchCommand(
      _actuators.where((a) => a.actuatorId == actuatorId).firstOrNull ??
          ActuatorModel(
            actuatorId: actuatorId,
            zoneId: zoneId,
            name: actuatorName,
            actuatorType: 'PUMP',
          ),
      expectRunning: expectRunning,
      commandId: result.commandId,
      awaitingFeedback: !result.acknowledged,
    );
  }

  void _cancelActuatorWatchers() {
    final cancels = _actuatorWatchers.values.toList();
    _actuatorWatchers.clear();
    for (final cancel in cancels) {
      cancel();
    }
  }

  /// Hỏi lại trạng thái thật của rơ-le (lượt đầu sau 400ms, sau đó mỗi 1 giây) tới khi khớp với lệnh vừa gửi.
  /// Theo dõi tối đa ~50 giây vì backend đặt hạn phản hồi 30 giây và quét lệnh quá hạn mỗi 5 giây; hết hạn, thất bại
  /// hay bị hủy đều phải báo cho người dùng. Cũng dùng cho màn tự gửi lệnh (thẻ tưới hôm nay, tab Tưới của Zone).
  void watchCommand(
    ActuatorModel act, {
    required bool expectRunning,
    String commandId = '',
    bool awaitingFeedback = true,
  }) {
    const maxTicks = 100;
    final id = act.actuatorId;
    final verb = expectRunning ? 'BẬT' : 'TẮT';
    _actuatorWatchers.remove(id)?.call();
    if (_actuatorProblems.remove(id) != null) _notify();
    var ticks = 0;
    var busy = false;
    var waiting = awaitingFeedback;

    late final Timer periodic;
    Timer? firstPoll;
    late final VoidCallback cancelBoth;
    void stop() {
      firstPoll?.cancel();
      periodic.cancel();
      if (_actuatorWatchers[id] == cancelBoth) _actuatorWatchers.remove(id);
    }
    cancelBoth = stop;

    Future<void> poll({bool countTick = true}) async {
      if (countTick) ticks++;
      final current =
          _actuators.where((a) => a.actuatorId == id).firstOrNull ?? act;
      if (_isDisposed) return stop();
      if (ticks > maxTicks) {
        stop();
        if (waiting) {
          _reportCommandProblem(
            current,
            'Lệnh $verb thiết bị [${act.name}] chưa nhận được phản hồi từ gateway. '
            'Chưa biết trạng thái thật, hãy kiểm tra thiết bị trước khi gửi lại.',
          );
        }
        return;
      }
      if (busy || !periodic.isActive) return;
      busy = true;
      try {
        final live = await AutomationApi.getActuatorStatus(act.zoneId, id);
        if (_isDisposed || !periodic.isActive || live == null) return;
        if (live.state == 'PENDINGFEEDBACK') {
          waiting = true;
          if (!current.awaitingAck) {
            current.awaitingAck = true;
            _notify();
          }
        } else if (live.isOn || live.isOff) {
          final minutes = live.isOn ? (live.remainingSeconds / 60).ceil() : 0;
          final changed =
              current.awaitingAck ||
              current.statusUnverified ||
              current.isRunning != live.isOn ||
              current.remainingMinutes != minutes;
          current.awaitingAck = false;
          current.statusUnverified = false;
          current.isRunning = live.isOn;
          current.remainingMinutes = minutes;
          final matched = live.isOn == expectRunning;
          if (matched) {
            if (waiting) {
              lastActuatorNotice =
                  'Gateway đã xác nhận lệnh $verb thiết bị [${act.name}].';
            }
            waiting = false;
            stop();
            // Đồng bộ lại các trường động từ danh sách (automationHoldUntilUtc, activeSource, pendingAction).
            unawaited(_refreshActuatorsForZones([act.zoneId]));
          }
          if (changed) _notify();
        } else if (live.state == 'UNKNOWN') {
          // UNKNOWN gồm cả lệnh còn xếp hàng: hỏi nhật ký lệnh để biết chắc đã hỏng hay chưa.
          final reason = await _commandFailure(act.zoneId, commandId);
          if (_isDisposed || !periodic.isActive || reason == null) return;
          waiting = false;
          stop();
          _reportCommandProblem(
            current,
            'Lệnh $verb thiết bị [${act.name}] $reason',
          );
        }
      } catch (_) {
      } finally {
        busy = false;
      }
    }

    periodic = Timer.periodic(
      const Duration(milliseconds: 500),
      (_) => poll(countTick: true),
    );
    _actuatorWatchers[id] = cancelBoth;
    // Lượt hỏi nhanh đầu tiên sau 150ms, sau đó mỗi 500ms để UI bật/tắt cập nhật gần như tức thì khi gateway ACK.
    firstPoll = Timer(const Duration(milliseconds: 150), () {
      if (!_isDisposed && periodic.isActive) poll(countTick: false);
    });
  }

  /// Lý do lệnh không thành theo nhật ký của backend; null khi lệnh còn đang xử lý hoặc không tra được.
  Future<String?> _commandFailure(String zoneId, String commandId) async {
    if (commandId.isEmpty) return null;
    final now = DateTime.now().toUtc();
    // Nới hai đầu để đồng hồ máy lệch với máy chủ vẫn thấy lệnh vừa gửi.
    final logs = await AutomationApi.getActuatorHistory(
      zoneId,
      from: now.subtract(const Duration(days: 1)),
      to: now.add(const Duration(days: 1)),
    );
    final cmd = logs
        .where((c) => '${c['commandId'] ?? c['id']}' == commandId)
        .firstOrNull;
    return switch ('${cmd?['status']}') {
      'TimedOut' =>
        'không được gateway xác nhận trong thời hạn. Chưa biết trạng thái thật, hãy kiểm tra thiết bị trước khi gửi lại.',
      'Failed' =>
        'thất bại: ${cmd?['errorMessage'] ?? 'gateway không thực hiện được'}.',
      'Cancelled' => 'đã bị hủy.',
      _ => null,
    };
  }

  void _reportCommandProblem(ActuatorModel act, String message) {
    act.awaitingAck = false;
    _actuatorProblems[act.actuatorId] = message;
    lastActuatorNotice = message;
    commandAlert.value = null; // cùng một câu lặp lại vẫn phải báo
    commandAlert.value = message;
    _notify();
  }

  /// Dừng khẩn cấp mọi rơ-le (zoneId = null) hoặc chỉ trong một Zone.
  /// Không giả lập: chỉ báo thành công khi backend xác nhận, sau đó tải lại trạng thái thật từ server.
  Future<EmergencyStopResult> emergencyStop({String? zoneId}) async {
    if (!_isApiConnected) {
      throw Exception(
        'Chưa kết nối máy chủ, không thể phát lệnh dừng khẩn cấp.',
      );
    }
    if (_isEmergencyStopping) {
      throw Exception('Lệnh dừng khẩn cấp đang được xử lý.');
    }
    _isEmergencyStopping = true;
    _notify();
    try {
      final result = await AutomationApi.emergencyStop(zoneId: zoneId);
      // Lệnh bị chính người dùng dừng khẩn cấp thì không cần báo "đã bị hủy" thêm lần nữa.
      if (result.success) {
        for (final a in _actuators) {
          if (zoneId == null || a.zoneId == zoneId) {
            _actuatorWatchers.remove(a.actuatorId)?.call();
            _actuatorProblems.remove(a.actuatorId);
          }
        }
      }
      final targetZoneIds = zoneId != null
          ? [zoneId]
          : _zones.map((z) => z.zoneId).toList();
      await _refreshActuatorsForZones(targetZoneIds);
      // Theo dõi xác nhận dừng của mọi rơ-le vẫn đang chờ gateway phản hồi sau E-Stop (kể cả Zone khác).
      for (final a in _actuators) {
        if (zoneId != null &&
            a.zoneId.toLowerCase() != zoneId.toLowerCase()) {
          continue;
        }
        final stopPending =
            a.emergencyStopStatus == 'Sent' ||
            a.emergencyStopStatus == 'Pending';
        if (a.awaitingAck || a.mayBeRunning || stopPending) {
          watchCommand(a, expectRunning: false, awaitingFeedback: true);
        }
      }
      return result;
    } finally {
      _isEmergencyStopping = false;
      _notify();
    }
  }

  /// Gỡ khóa Dừng khẩn cấp (chỉ FarmOwner) và làm mới lại danh sách thiết bị.
  Future<EmergencyStopResult> resumeOperations({String? zoneId}) async {
    if (!_isApiConnected) {
      throw Exception('Chưa kết nối máy chủ, không thể mở khóa vận hành.');
    }
    final result = await AutomationApi.resumeOperations(zoneId: zoneId);
    await _refreshActuatorsForZones(
      zoneId != null ? [zoneId] : _zones.map((z) => z.zoneId).toList(),
    );
    return result;
  }

  /// Hủy thời gian tạm giữ tự động (15 phút sau tắt thủ công) để lịch & luật tự động chạy lại ngay.
  Future<String?> resumeAutomation(String zoneId, String actuatorId) async {
    if (!_isApiConnected) {
      return 'Chưa kết nối máy chủ, không thể khôi phục tự động.';
    }
    try {
      await AutomationApi.resumeAutomation(zoneId, actuatorId);
      await _refreshActuatorsForZones([zoneId]);
      return null;
    } catch (e) {
      return userFacingError(e);
    }
  }

  Future<void> _refreshActuatorsForZones(List<String> zoneIds) async {
    final epoch = _sessionEpoch;
    for (final id in zoneIds) {
      try {
        final fresh = await FarmApi.fetchZoneActuators(id);
        if (epoch != _sessionEpoch) return;
        final idLower = id.toLowerCase();
        _actuators.removeWhere((a) => a.zoneId.toLowerCase() == idLower);
        _actuators.addAll(fresh);
        _actuatorErrors.remove(idLower);
      } catch (e) {
        if (epoch != _sessionEpoch) return;
        // Giữ trạng thái cũ của Zone này nếu không tải lại được, nhưng ghi nhận lỗi.
        _actuatorErrors[id.toLowerCase()] = userFacingError(e);
      }
    }
    _notify();
  }
}
