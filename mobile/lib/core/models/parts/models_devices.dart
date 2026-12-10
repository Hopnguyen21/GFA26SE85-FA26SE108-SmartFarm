part of '../models.dart';

class ActuatorModel {
  final String actuatorId;
  final String zoneId;
  final String name;
  final String actuatorType; // PUMP, FAN, VALVE, GROW_LIGHT
  bool isRunning;
  int remainingMinutes;

  /// Lệnh đã gửi tới gateway nhưng chưa có phản hồi xác thực (backend báo PendingFeedback): chưa được coi là đang chạy.
  bool awaitingAck = false;

  /// Danh sách báo đang bật nhưng không hỏi được trạng thái thật: không khẳng định đang chạy, cũng không khẳng định đã tắt.
  bool statusUnverified = false;

  /// Dùng cho khóa an toàn và chọn hướng lệnh: coi thiết bị chưa xác minh là có thể đang chạy.
  bool get mayBeRunning => isRunning || statusUnverified;

  /// Node (thiết bị) chứa actuator này và cổng relay trên node đó; một node van nhiều cổng sinh nhiều actuator cùng tên.
  final String deviceId;
  final String nodeCode;
  final int? relayChannel;

  /// Trạng thái thô backend trả (ON/OFF/MAINTENANCE/...).
  final String status;

  /// Thiết bị đang bị khóa do Dừng khẩn cấp (cần Owner bấm Cho phép vận hành lại).
  final bool emergencyLocked;

  /// Thời điểm giữ tạm tự động hóa (UTC) sau khi tắt thủ công (15 phút).
  final DateTime? automationHoldUntilUtc;

  /// Nguồn lệnh đang chạy hiện tại (Manual / Schedule / AutoRule / AiRecommendation).
  final String? activeSource;

  /// Trạng thái xác nhận dừng khẩn cấp (Sent / Pending / Acknowledged / Cancelled / Failed...).
  final String? emergencyStopStatus;

  /// Hành động đang chờ gateway xác nhận (TurnOn / TurnOff), lấy từ GET /actuators.
  final String? pendingAction;

  /// Thời lượng chạy tối đa của thiết bị (phút, mặc định 30).
  final int maxDurationMinutes;

  bool get hasActiveAutomationHold =>
      automationHoldUntilUtc != null &&
      automationHoldUntilUtc!.isAfter(DateTime.now().toUtc());

  ActuatorModel({
    required this.actuatorId,
    required this.zoneId,
    required this.name,
    required this.actuatorType,
    this.isRunning = false,
    this.remainingMinutes = 0,
    this.deviceId = '',
    this.nodeCode = '',
    this.relayChannel,
    this.status = '',
    this.emergencyLocked = false,
    this.automationHoldUntilUtc,
    this.activeSource,
    this.emergencyStopStatus,
    this.pendingAction,
    this.maxDurationMinutes = 30,
    bool? awaitingAck,
  }) {
    if (awaitingAck != null) {
      this.awaitingAck = awaitingAck;
    } else if (pendingAction != null && pendingAction!.isNotEmpty) {
      this.awaitingAck = true;
    }
  }

  factory ActuatorModel.fromJson(
    Map<String, dynamic> json, {
    String defaultZoneId = '',
  }) {
    final rawType =
        (json['actuatorType'] ?? json['type'])?.toString().toUpperCase() ??
        'PUMP';
    final type = switch (rawType) {
      'IRRIGATIONPUMP' || 'PUMP' => 'PUMP',
      'VENTILATIONFAN' || 'FAN' => 'FAN',
      'MISTSPRAYER' || 'VALVE' => 'VALVE',
      'GROWLIGHT' || 'GROW_LIGHT' => 'GROW_LIGHT',
      _ => rawType,
    };
    final state =
        (json['status'] ?? json['currentState'] ?? '')
            ?.toString()
            .toUpperCase() ??
        '';
    final isRunning = state == 'ON' || state == 'ACTIVE' || state == 'RUNNING';
    final remainingSec = (json['remainingSeconds'] as num?)?.toInt() ?? 0;
    final rawHold = json['automationHoldUntilUtc']?.toString().trim();
    final holdUtc = (rawHold != null && rawHold.isNotEmpty)
        ? DateTime.tryParse(rawHold)?.toUtc()
        : null;
    final rawSource = json['activeSource']?.toString().trim();
    final rawStopStatus = json['emergencyStopStatus']?.toString().trim();
    final rawPending = json['pendingAction']?.toString().trim();
    final maxDur = ((json['maxDurationMinutes'] as num?)?.toInt() ?? 30)
        .clamp(1, 30);

    return ActuatorModel(
      actuatorId:
          json['actuatorId']?.toString() ?? json['id']?.toString() ?? '',
      zoneId: json['zoneId']?.toString() ?? defaultZoneId,
      name: json['name']?.toString() ?? 'Thiết bị chấp hành',
      actuatorType: type,
      isRunning: isRunning,
      remainingMinutes: (remainingSec / 60).ceil(),
      deviceId: json['deviceId']?.toString() ?? '',
      nodeCode: (json['nodeCode'] ?? json['NodeCode'])?.toString().trim() ?? '',
      relayChannel: (json['relayChannel'] as num?)?.toInt(),
      status: state,
      emergencyLocked: json['emergencyLocked'] == true,
      automationHoldUntilUtc: holdUtc,
      activeSource: (rawSource != null && rawSource.isNotEmpty)
          ? rawSource
          : null,
      emergencyStopStatus: (rawStopStatus != null && rawStopStatus.isNotEmpty)
          ? rawStopStatus
          : null,
      pendingAction: (rawPending != null && rawPending.isNotEmpty)
          ? rawPending
          : null,
      maxDurationMinutes: maxDur,
    );
  }
}

class DeviceHealthModel {
  final String nodeId;
  final String name;
  final String type; // GATEWAY, SENSOR_NODE, ACTUATOR_NODE
  final DateTime? lastSeenAt; // null: chưa từng nhận dữ liệu
  final int expectedIntervalSeconds;
  final double? signalRssi; // null: backend chưa có số đo
  final int? batteryPercent; // null: backend chưa có số đo
  final String?
  deviceId; // id thiết bị thật (null với gateway); dùng cho thao tác kỹ thuật
  final String? zoneId; // Zone đang gán, null nếu chưa gán
  final int? loraAddress; // Địa chỉ vật lý LoRa (1-254)

  DeviceHealthModel({
    required this.nodeId,
    required this.name,
    required this.type,
    required this.lastSeenAt,
    required this.expectedIntervalSeconds,
    this.signalRssi,
    this.batteryPercent,
    this.deviceId,
    this.zoneId,
    this.loraAddress,
  });

  /// Phát hiện theo thời gian im lặng (timeout), không đếm gói rớt: ≤ 3× chu kỳ → ONLINE,
  /// ≤ 12× chu kỳ → WARNING, lâu hơn hoặc chưa từng thấy → OFFLINE.
  String get healthStatus {
    final seen = lastSeenAt;
    if (seen == null) return 'OFFLINE';
    final interval = expectedIntervalSeconds > 0 ? expectedIntervalSeconds : 60;
    final diffSec = DateTime.now().difference(seen).inSeconds;
    if (diffSec <= interval * 3) return 'ONLINE';
    if (diffSec <= interval * 12) return 'WARNING';
    return 'OFFLINE';
  }

  String get lastSeenText {
    final seen = lastSeenAt;
    if (seen == null) return 'Chưa có dữ liệu';
    final diff = DateTime.now().difference(seen);
    if (diff.inSeconds < 60) return '${diff.inSeconds}s trước';
    if (diff.inMinutes < 60) return '${diff.inMinutes}p trước';
    if (diff.inHours < 48) return '${diff.inHours}h trước';
    return '${diff.inDays} ngày trước';
  }
}

/// Kết quả của POST /api/v1/control/emergency-stop.
class EmergencyStopResult {
  final bool success;
  final int stoppedCount;
  final String message;

  const EmergencyStopResult({
    required this.success,
    required this.stoppedCount,
    required this.message,
  });

  factory EmergencyStopResult.fromJson(Map<String, dynamic> json) {
    final count = (json['stoppedCount'] as num?)?.toInt() ?? 0;
    final msg = json['message']?.toString();
    final success = json['success'] == true;
    return EmergencyStopResult(
      success: success,
      stoppedCount: count,
      message: (msg != null && msg.isNotEmpty)
          ? msg
          : success
          ? 'Đã phát lệnh dừng khẩn cấp $count rơ-le.'
          : 'Dừng khẩn cấp KHÔNG thành công. Hãy ngắt nguồn thủ công rồi thử lại.',
    );
  }
}

/// Kết quả backend trả khi nhận lệnh bật/tắt (HTTP 202 = đã lưu/đã gửi, CHƯA phải thiết bị đã chạy).
/// Chỉ khi status là Acknowledged (gateway ACK có xác thực) hoặc observedState là RUNNING mới được báo thiết bị đang chạy.
class ActuatorCommandResult {
  final String
  status; // Pending, Sent, Acknowledged, Failed, TimedOut, Cancelled
  final String action; // TurnOn, TurnOff
  final String observedState;
  final String? errorMessage;
  final String commandId;
  const ActuatorCommandResult({
    this.status = '',
    this.action = '',
    this.observedState = '',
    this.errorMessage,
    this.commandId = '',
  });

  factory ActuatorCommandResult.fromJson(Map<String, dynamic> j) =>
      ActuatorCommandResult(
        status: (j['status'] ?? '').toString(),
        action: (j['action'] ?? '').toString(),
        observedState: (j['observedState'] ?? '').toString(),
        errorMessage: j['errorMessage']?.toString(),
        commandId: (j['commandId'] ?? '').toString(),
      );

  bool get _isTurnOffCancelled =>
      action.toLowerCase() == 'turnoff' &&
      status.toLowerCase() == 'cancelled';

  /// Chỉ coi là đã xác nhận khi backend báo lệnh đã được gateway ACK
  /// (riêng lệnh TurnOff, backend trả `Cancelled` cũng là đã xác nhận dừng).
  bool get acknowledged =>
      status.toLowerCase() == 'acknowledged' || _isTurnOffCancelled;

  bool get failed =>
      !_isTurnOffCancelled &&
      const {'failed', 'timedout', 'cancelled'}.contains(status.toLowerCase());
}

/// Trạng thái thực tế của một rơ-le (GET .../actuators/{id}/status).
class ActuatorLiveStatus {
  final String state; // RUNNING / ON / OFF / ...
  final int remainingSeconds;
  const ActuatorLiveStatus(this.state, this.remainingSeconds);

  factory ActuatorLiveStatus.fromJson(Map<String, dynamic> j) =>
      ActuatorLiveStatus(
        (j['currentState'] ?? j['status'] ?? '').toString().toUpperCase(),
        (j['remainingSeconds'] as num?)?.toInt() ?? 0,
      );

  bool get isOn => state == 'RUNNING' || state == 'ON';
  bool get isOff => state == 'OFF';
}
