import '../../core/models/models.dart';

/// Ghi chú cảnh báo mưa cạnh dự báo thời tiết của một Zone, theo đúng điều kiện backend (`ControlService.EnsureRainAsync`):
/// gửi thông báo cảnh báo (không chặn lệnh tưới) cho máy bơm khi xác suất mưa **bằng hoặc vượt** ngưỡng.
/// - Lịch tưới / luật tự động: đang hoạt động, có bật cảnh báo mưa, mỗi mục một ngưỡng riêng.
/// - Lệnh bơm bật tay hoặc do AI đề xuất: ngưỡng chung do Admin cấu hình ([platformThreshold]).
///
/// Trả null khi không có mục nào vượt ngưỡng cảnh báo (hoặc chưa biết Zone có máy bơm nào).
String? rainDelayNote({
  required num rainPercent,
  required List<dynamic> actuators,
  required List<ScheduleModel> schedules,
  required List<Map<String, dynamic>> rules,
  required double platformThreshold,
}) {
  final pumpIds = <String>{
    for (final a in actuators)
      if (a is Map && _isPump('${a['actuatorType'] ?? ''}'))
        '${a['actuatorId'] ?? ''}'.toLowerCase(),
  };
  if (pumpIds.isEmpty) return null;
  bool isPumpId(Object? id) => pumpIds.contains('${id ?? ''}'.toLowerCase());

  final delayedSchedules = schedules
      .where(
        (s) =>
            s.isActive &&
            s.enableRainDelay &&
            isPumpId(s.actuatorId) &&
            rainPercent >= s.rainThresholdPercent,
      )
      .length;
  final delayedRules = rules.where((r) {
    final threshold = r['rainThresholdPercent'];
    return r['isActive'] == true &&
        r['enableRainDelay'] == true &&
        r['action']?.toString() == 'TurnOn' &&
        isPumpId(r['actuatorId']) &&
        threshold is num &&
        rainPercent >= threshold;
  }).length;

  final automated = [
    if (delayedSchedules > 0) '$delayedSchedules lịch tưới',
    if (delayedRules > 0) '$delayedRules luật tự động',
  ].join(', ');
  final blocksDirect = rainPercent >= platformThreshold;

  final parts = [
    if (automated.isNotEmpty) 'Cảnh báo mưa: $automated',
    if (blocksDirect)
      automated.isNotEmpty
          ? 'khi bật bơm (từ ${BusinessParameters.fmt(platformThreshold)}%)'
          : 'Cảnh báo mưa khi bật bơm (từ ${BusinessParameters.fmt(platformThreshold)}%)',
  ];
  return parts.isEmpty ? null : parts.join(' · ');
}

bool _isPump(String actuatorType) {
  final type = actuatorType.toLowerCase();
  return type.contains('pump') || type.contains('water');
}
