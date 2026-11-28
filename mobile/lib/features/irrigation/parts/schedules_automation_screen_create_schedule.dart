part of '../schedules_automation_screen.dart';

extension _SchedulesAutomationScreenStateCreateSchedule
    on _SchedulesAutomationScreenState {
  void _showCreateScheduleDialog(BuildContext context) {
    final provider = Provider.of<FarmProvider>(context, listen: false);
    final zones = provider.zones;
    final currentId = provider.currentZone.zoneId;
    String? zoneId = zones.any((z) => z.zoneId == currentId)
        ? currentId
        : zones.firstOrNull?.zoneId;
    // Lịch tưới chỉ gắn với bơm/van của chính Zone được chọn.
    List<ActuatorModel> devicesOf(String? id) => irrigationActuators(
      provider.actuators
          .where((a) => a.zoneId.toLowerCase() == id?.toLowerCase())
          .toList(),
    );
    String? defaultDevice(String? id) {
      final list = devicesOf(id);
      return (list.where((a) => a.actuatorType == 'PUMP').firstOrNull ??
              list.firstOrNull)
          ?.actuatorId;
    }

    String? actuatorId = defaultDevice(zoneId);
    String name = 'Lịch tưới định kỳ hàng ngày';
    String startTime = '06:00';
    int duration = 15;

    showDialog(
      context: context,
      builder: (_) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: const Text(
            'Tạo Lịch Tưới Định Kỳ (Cron)',
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
          ),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                DropdownButtonFormField<String>(
                  key: const Key('schedule_zone'),
                  initialValue: zoneId,
                  isExpanded: true,
                  decoration: const InputDecoration(
                    labelText: 'Khu vực (Zone)',
                    border: OutlineInputBorder(),
                  ),
                  items: [
                    for (final z in zones)
                      DropdownMenuItem(
                        value: z.zoneId,
                        child: Text(z.name, overflow: TextOverflow.ellipsis),
                      ),
                  ],
                  onChanged: (v) => setDialogState(() {
                    zoneId = v;
                    actuatorId = defaultDevice(v);
                  }),
                ),
                const SizedBox(height: 10),
                if (devicesOf(zoneId).isEmpty)
                  const Text(
                    'Zone này chưa có bơm hoặc van tưới để đặt lịch.',
                    style: TextStyle(fontSize: 12, color: Color(0xFFB45309)),
                  )
                else
                  DropdownButtonFormField<String>(
                    // Đổi Zone thì dựng lại ô chọn thiết bị theo danh sách của Zone mới.
                    key: ValueKey('schedule_actuator_$zoneId'),
                    initialValue: actuatorId,
                    isExpanded: true,
                    decoration: const InputDecoration(
                      labelText: 'Bơm / van tưới',
                      border: OutlineInputBorder(),
                    ),
                    items: [
                      for (final a in devicesOf(zoneId))
                        DropdownMenuItem(
                          value: a.actuatorId,
                          child: Text(a.name, overflow: TextOverflow.ellipsis),
                        ),
                    ],
                    onChanged: (v) => actuatorId = v,
                  ),
                const SizedBox(height: 10),
                TextFormField(
                  initialValue: name,
                  decoration: const InputDecoration(
                    labelText: 'Tên lịch',
                    border: OutlineInputBorder(),
                  ),
                  onChanged: (v) => name = v,
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: TextFormField(
                        initialValue: startTime,
                        decoration: const InputDecoration(
                          labelText: 'Giờ bắt đầu (HH:mm)',
                          border: OutlineInputBorder(),
                        ),
                        onChanged: (v) => startTime = v,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: TextFormField(
                        initialValue: duration.toString(),
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(
                          labelText: 'Thời lượng (phút)',
                          border: OutlineInputBorder(),
                        ),
                        onChanged: (v) {
                          final p = int.tryParse(v);
                          if (p != null) duration = p;
                        },
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Huỷ'),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF062326),
                foregroundColor: Colors.white,
              ),
              onPressed: () async {
                final messenger = ScaffoldMessenger.of(context);
                final zone = zones.where((z) => z.zoneId == zoneId).firstOrNull;
                final actuator = devicesOf(
                  zoneId,
                ).where((a) => a.actuatorId == actuatorId).firstOrNull;
                if (zone == null || actuator == null) {
                  messenger.showSnackBar(
                    const SnackBar(
                      content: Text(
                        'Zone này chưa có thiết bị chấp hành phù hợp.',
                      ),
                    ),
                  );
                  return;
                }
                if (name.trim().isEmpty) {
                  messenger.showSnackBar(
                    const SnackBar(content: Text('Vui lòng nhập tên lịch.')),
                  );
                  return;
                }
                try {
                  await AutomationApi.createSchedule(
                    zoneId: zone.zoneId,
                    actuatorId: actuator.actuatorId,
                    name: name.trim(),
                    startTime: startTime.trim(),
                    durationMinutes: duration,
                  );
                  await provider.fetchSchedules(zoneId: zone.zoneId);
                } catch (e) {
                  messenger.showSnackBar(
                    SnackBar(
                      content: Text(userFacingError(e)),
                      backgroundColor: const Color(0xFFEF4444),
                    ),
                  );
                  return;
                }
                if (ctx.mounted) Navigator.pop(ctx);
                messenger.showSnackBar(
                  const SnackBar(
                    content: Text('✅ Đã tạo lịch tưới trên máy chủ.'),
                    backgroundColor: Color(0xFF062326),
                  ),
                );
              },
              child: const Text('Lưu Lịch'),
            ),
          ],
        ),
      ),
    );
  }
}
