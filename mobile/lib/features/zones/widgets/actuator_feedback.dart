import 'package:flutter/material.dart';
import '../../../core/providers/farm_provider.dart';
import 'actuator_command_dialog.dart';

/// Bật/tắt thiết bị chấp hành như web: hỏi xác nhận (khóa interlock bơm, hẹn giờ tự ngắt 1–30 phút),
/// gửi lệnh rồi báo kết quả thật — "đã ACK" hay "đã gửi, chờ gateway" — hoặc lý do bị từ chối.
/// Trả về true khi backend nhận lệnh; false khi hủy hoặc bị từ chối.
Future<bool> toggleActuatorWithFeedback(
  BuildContext context,
  FarmProvider provider,
  String actuatorId, {
  int? durationMinutes,
  bool confirm = true,
  bool? forceTurnOn,
  bool overrideActiveSchedules = false,
}) async {
  final messenger = ScaffoldMessenger.of(context);
  final act = provider.actuators
      .where((a) => a.actuatorId == actuatorId)
      .firstOrNull;
  var minutes = durationMinutes;
  bool? confirmedTurnOn = forceTurnOn;
  if (confirm && act != null) {
    final isStarting = act.pendingAction?.toLowerCase() == 'turnon';
    final turnOn = forceTurnOn ?? (isStarting ? false : !act.mayBeRunning);
    final picked = await showActuatorCommandDialog(
      context,
      actuator: act,
      turnOn: turnOn,
      zoneActuators: provider.actuators.where(
        (a) => a.zoneId.toLowerCase() == act.zoneId.toLowerCase(),
      ),
    );
    if (picked == null) return false; // Hủy bỏ
    if (turnOn) minutes = picked;
    confirmedTurnOn = turnOn;
  }
  // Gửi đúng chiều người dùng vừa xác nhận, kể cả khi trạng thái thiết bị đổi trong lúc hộp đang mở.
  var error = await provider.toggleActuator(
    actuatorId,
    durationMinutes: minutes,
    turnOn: confirmedTurnOn,
    overrideActiveSchedules: overrideActiveSchedules,
  );
  // Nếu có lệnh tự động (lịch/AutoRule) đang chạy và người dùng đang BẬT thủ công,
  // hỏi xác nhận để thực hiện Manual Preemption an toàn (overrideActiveSchedules: true).
  if (error != null &&
      isAutomatedConflictError(error) &&
      (confirmedTurnOn ?? true) &&
      context.mounted) {
    final shouldOverride = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text(
          'Đang có lệnh tự động chạy',
          style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
        ),
        content: const Text(
          'Lịch tưới hoặc quy tắc tự động đang chạy trên thiết bị/nhóm bơm này.\n\n'
          'Bạn có muốn dừng an toàn lệnh tự động và ghi đè bằng lệnh thủ công (ưu tiên cao hơn) không?',
          style: TextStyle(fontSize: 13, height: 1.4),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Hủy'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: const Color(0xFFD97706),
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Dừng tự động & Bật thủ công'),
          ),
        ],
      ),
    );
    if (shouldOverride == true) {
      error = await provider.toggleActuator(
        actuatorId,
        durationMinutes: minutes,
        turnOn: confirmedTurnOn,
        overrideActiveSchedules: true,
      );
    } else {
      return false;
    }
  }
  if (error != null) {
    if (messenger.mounted) {
      messenger.showSnackBar(
        SnackBar(
          content: Text('Lệnh điều khiển thất bại: $error'),
          backgroundColor: const Color(0xFFDC2626),
        ),
      );
    }
    return false;
  }
  if (messenger.mounted) {
    messenger.showSnackBar(
      SnackBar(
        content: Text(provider.lastActuatorNotice ?? 'Đã gửi lệnh điều khiển.'),
        backgroundColor: const Color(0xFF047857),
      ),
    );
  }
  return true;
}
