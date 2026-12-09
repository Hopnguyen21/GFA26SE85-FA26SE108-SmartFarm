import '../../core/models/models.dart';

/// Logic thuần (không phụ thuộc giao diện) cho màn Lịch & Luật tự động: xác định ca tưới theo giờ, gộp theo Zone,
/// sắp xếp và phát hiện lịch trùng giờ trên cùng thiết bị.

/// Ca tưới theo giờ bắt đầu "HH:mm": sáng 05:00–10:59, trưa 11:00–14:59, chiều 15:00–19:59, còn lại là đêm.
/// Giờ sai định dạng trả về null (không đoán ca).
String? shiftOfTime(String startTime) {
  final m = RegExp(r'^(\d{1,2}):(\d{2})').firstMatch(startTime.trim());
  if (m == null) return null;
  final h = int.parse(m.group(1)!);
  final min = int.parse(m.group(2)!);
  if (h > 23 || min > 59) return null;
  if (h >= 5 && h < 11) return 'Ca sáng';
  if (h >= 11 && h < 15) return 'Ca trưa';
  if (h >= 15 && h < 20) return 'Ca chiều';
  return 'Ca đêm';
}

/// Số phút từ 00:00 của giờ "HH:mm"; null khi sai định dạng.
int? minutesOfDay(String startTime) {
  final m = RegExp(r'^(\d{1,2}):(\d{2})').firstMatch(startTime.trim());
  if (m == null) return null;
  final h = int.parse(m.group(1)!);
  final min = int.parse(m.group(2)!);
  if (h > 23 || min > 59) return null;
  return h * 60 + min;
}

/// Điền tên Zone và tên thiết bị cho lịch từ dữ liệu đã tải (API lịch chỉ trả mã). Không tìm thấy thì để trống.
List<ScheduleModel> nameSchedules(
  Iterable<ScheduleModel> list,
  Iterable<ZoneModel> zones,
  Iterable<ActuatorModel> actuators,
) {
  final zoneNames = {for (final z in zones) z.zoneId.toLowerCase(): z.name};
  final actuatorNames = {
    for (final a in actuators) a.actuatorId.toLowerCase(): a.name,
  };
  return [
    for (final s in list)
      s.copyWith(
        zoneName: s.zoneName.isNotEmpty
            ? s.zoneName
            : zoneNames[s.zoneId.toLowerCase()],
        actuatorName: s.actuatorName.isNotEmpty
            ? s.actuatorName
            : actuatorNames[s.actuatorId.toLowerCase()],
      ),
  ];
}

/// Sắp xếp theo tên Zone rồi theo giờ bắt đầu (lịch sai giờ xếp cuối); không đổi danh sách gốc.
List<ScheduleModel> sortedSchedules(Iterable<ScheduleModel> list) {
  final out = list.toList();
  out.sort((a, b) {
    final z = a.zoneName.compareTo(b.zoneName);
    if (z != 0) return z;
    final ta = minutesOfDay(a.startTime) ?? 1 << 20;
    final tb = minutesOfDay(b.startTime) ?? 1 << 20;
    return ta.compareTo(tb);
  });
  return out;
}

/// Luật: đang bật lên trước, rồi theo Zone, rồi theo tên.
List<AutomationRuleModel> sortedRules(Iterable<AutomationRuleModel> list) {
  final out = list.toList();
  out.sort((a, b) {
    if (a.isActive != b.isActive) return a.isActive ? -1 : 1;
    final z = a.zoneName.compareTo(b.zoneName);
    if (z != 0) return z;
    return a.name.compareTo(b.name);
  });
  return out;
}

/// Gộp theo Zone giữ thứ tự xuất hiện (danh sách đã sắp xếp thì các nhóm theo thứ tự tên Zone).
Map<String, List<T>> groupByZone<T>(
  Iterable<T> items,
  String Function(T) zoneOf,
) {
  final out = <String, List<T>>{};
  for (final it in items) {
    out.putIfAbsent(zoneOf(it), () => []).add(it);
  }
  return out;
}

/// Cảnh báo lịch tuần bị chồng giờ trong cùng Zone, kể cả ca qua nửa đêm.
/// Hai khoảng liền kề không trùng. Backend kiểm tra lại khi lưu lịch.
Set<String> conflictingScheduleIds(Iterable<ScheduleModel> list) {
  const minutesPerDay = 24 * 60;
  const minutesPerWeek = 7 * minutesPerDay;
  const days = ['T2', 'T3', 'T4', 'T5', 'T6', 'T7', 'CN'];

  final active = [
    for (final schedule in list)
      if (schedule.isActive && schedule.durationMinutes > 0)
        (
          schedule: schedule,
          starts: [
            if (minutesOfDay(schedule.startTime) case final minute?)
              for (final day in schedule.daysOfWeek)
                if (days.indexOf(day) case final index when index >= 0)
                  index * minutesPerDay + minute,
          ],
        ),
  ];

  final conflicts = <String>{};
  for (var i = 0; i < active.length; i++) {
    final a = active[i];
    for (var j = i + 1; j < active.length; j++) {
      final b = active[j];
      if (a.schedule.zoneId.toLowerCase() != b.schedule.zoneId.toLowerCase()) {
        continue;
      }
      final overlaps = a.starts.any(
        (aStart) => b.starts.any(
          (bStart) =>
              (bStart - aStart) % minutesPerWeek < a.schedule.durationMinutes ||
              (aStart - bStart) % minutesPerWeek < b.schedule.durationMinutes,
        ),
      );
      if (overlaps) {
        conflicts
          ..add(a.schedule.scheduleId)
          ..add(b.schedule.scheduleId);
      }
    }
  }
  return conflicts;
}
