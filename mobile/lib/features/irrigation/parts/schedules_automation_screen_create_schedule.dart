part of '../schedules_automation_screen.dart';

extension _SchedulesAutomationScreenStateCreateSchedule
    on _SchedulesAutomationScreenState {
  void _showCreateScheduleDialog(BuildContext context) {
    final provider = Provider.of<FarmProvider>(context, listen: false);
    final zones = provider.allZones
        .where(
          (z) =>
              provider.selectedFarmId.isEmpty ||
              z.farmId.toLowerCase() == provider.selectedFarmId.toLowerCase(),
        )
        .toList();
    final preferredZoneId = _selectedZoneId ?? provider.currentZone.zoneId;
    final matchedZone = zones
        .where((z) => z.zoneId.toLowerCase() == preferredZoneId.toLowerCase())
        .firstOrNull;
    String? zoneId = matchedZone?.zoneId ?? zones.firstOrNull?.zoneId;
    // Lịch tưới chỉ gắn với bơm/van của chính Zone được chọn.
    List<ActuatorModel> devicesOf(String? id) => irrigationActuators(
      provider.actuators
          .where((a) => a.zoneId.toLowerCase() == id?.toLowerCase())
          .toList(),
    );
    String? defaultDevice(String? id) {
      final list = devicesOf(id);
      return (list
                  .where((a) => a.actuatorType.toLowerCase().contains('pump'))
                  .firstOrNull ??
              list.firstOrNull)
          ?.actuatorId;
    }

    String? actuatorId = defaultDevice(zoneId);
    final nameCtrl = TextEditingController(text: 'Lịch tưới định kỳ hàng ngày');
    final timeCtrl = TextEditingController(text: '06:00');
    final durationCtrl = TextEditingController(text: '15');
    final rainCtrl = TextEditingController(
      text: BusinessParametersStore.current.rainGuardThresholdPercent
          .toStringAsFixed(0),
    );
    bool enableRainDelay = false;
    String? formError;
    bool saving = false;

    showDialog<void>(
      context: context,
      builder: (_) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: const Text(
            'Tạo lịch tưới định kỳ',
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
          ),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                DropdownButtonFormField<String>(
                  key: const Key('schedule_zone'),
                  initialValue: zoneId,
                  isExpanded: true,
                  decoration: const InputDecoration(
                    labelText: 'Khu vực (Zone)',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                  items: [
                    for (final z in zones)
                      DropdownMenuItem(
                        value: z.zoneId,
                        child: Text(z.name, overflow: TextOverflow.ellipsis),
                      ),
                  ],
                  onChanged: saving
                      ? null
                      : (v) => setDialogState(() {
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
                      isDense: true,
                    ),
                    items: [
                      for (final a in devicesOf(zoneId))
                        DropdownMenuItem(
                          value: a.actuatorId,
                          child: Text(
                            [
                              a.name,
                              ?actuatorPlaceLabel(a, devicesOf(zoneId)),
                            ].join(' · '),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                    ],
                    onChanged: saving
                        ? null
                        : (v) => setDialogState(() => actuatorId = v),
                  ),
                const SizedBox(height: 10),
                TextField(
                  controller: nameCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Tên lịch',
                    hintText: 'VD: Tưới sáng khu vực 01',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: timeCtrl,
                        decoration: InputDecoration(
                          labelText: 'Giờ bắt đầu (HH:mm)',
                          border: const OutlineInputBorder(),
                          isDense: true,
                          suffixIcon: IconButton(
                            tooltip: 'Chọn giờ',
                            icon: const Icon(Icons.access_time, size: 18),
                            onPressed: saving
                                ? null
                                : () async {
                                    final parts = timeCtrl.text.split(':');
                                    final initH =
                                        int.tryParse(parts.first) ?? 6;
                                    final initM = parts.length > 1
                                        ? (int.tryParse(parts[1]) ?? 0)
                                        : 0;
                                    final picked = await showWheelTimePicker(
                                      ctx,
                                      initialTime: TimeOfDay(
                                        hour: initH.clamp(0, 23),
                                        minute: initM.clamp(0, 59),
                                      ),
                                      title: 'Chọn giờ bắt đầu',
                                    );
                                    if (picked != null && ctx.mounted) {
                                      setDialogState(() {
                                        timeCtrl.text =
                                            '${picked.hour.toString().padLeft(2, '0')}:${picked.minute.toString().padLeft(2, '0')}';
                                      });
                                    }
                                  },
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: TextField(
                        controller: durationCtrl,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(
                          labelText: 'Thời lượng (1–30p)',
                          border: OutlineInputBorder(),
                          isDense: true,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                const Text('Lặp hằng ngày theo giờ trang trại.'),
                const SizedBox(height: 6),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  dense: true,
                  title: const Text(
                    'Hoãn khi có dự báo mưa',
                    style: TextStyle(fontSize: 12.5),
                  ),
                  value: enableRainDelay,
                  onChanged: saving
                      ? null
                      : (v) => setDialogState(() => enableRainDelay = v),
                ),
                if (enableRainDelay)
                  TextField(
                    controller: rainCtrl,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                      labelText: 'Ngưỡng xác suất mưa hoãn tưới (%)',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                  ),
                if (formError != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(
                      formError!,
                      style: const TextStyle(
                        fontSize: 12,
                        color: Color(0xFFDC2626),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: saving ? null : () => Navigator.pop(ctx),
              child: const Text('Huỷ'),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF0B5E56),
                foregroundColor: Colors.white,
              ),
              onPressed: saving
                  ? null
                  : () async {
                      final messenger = ScaffoldMessenger.of(context);
                      final zone = zones
                          .where(
                            (z) =>
                                z.zoneId.toLowerCase() == zoneId?.toLowerCase(),
                          )
                          .firstOrNull;
                      final actuator = devicesOf(zoneId)
                          .where(
                            (a) =>
                                a.actuatorId.toLowerCase() ==
                                actuatorId?.toLowerCase(),
                          )
                          .firstOrNull;
                      if (zone == null || actuator == null) {
                        setDialogState(
                          () => formError =
                              'Zone này chưa có thiết bị chấp hành phù hợp.',
                        );
                        return;
                      }
                      final name = nameCtrl.text.trim();
                      if (name.isEmpty) {
                        setDialogState(
                          () => formError = 'Vui lòng nhập tên lịch.',
                        );
                        return;
                      }
                      if (parseHhmm(timeCtrl.text.trim()) == null) {
                        setDialogState(
                          () => formError =
                              'Giờ bắt đầu phải có dạng HH:mm (vd 06:30).',
                        );
                        return;
                      }
                      final dur = int.tryParse(durationCtrl.text.trim());
                      if (dur == null || dur < 1 || dur > 30) {
                        setDialogState(
                          () => formError =
                              'Thời lượng tưới phải là số từ 1 đến 30 phút.',
                        );
                        return;
                      }
                      final rain = double.tryParse(
                        rainCtrl.text.trim().replaceAll(',', '.'),
                      );
                      if (enableRainDelay &&
                          (rain == null || rain < 0 || rain > 100)) {
                        setDialogState(
                          () => formError =
                              'Ngưỡng xác suất mưa phải từ 0 đến 100%.',
                        );
                        return;
                      }
                      setDialogState(() {
                        saving = true;
                        formError = null;
                      });
                      try {
                        final seasons = await CropApi.getPlantingSeasons(
                          zoneId: zone.zoneId,
                        );
                        final running = seasons
                            .where((s) => s['status'] == 'InProgress')
                            .firstOrNull;
                        final activeSeasonId =
                            (running?['plantingSeasonId'] as String?) ??
                            (running?['seasonId'] as String?);
                        if (running != null &&
                            (activeSeasonId == null ||
                                activeSeasonId.isEmpty)) {
                          throw StateError(
                            'Không xác định được vụ đang canh tác.',
                          );
                        }
                        await AutomationApi.createSchedule(
                          zoneId: zone.zoneId,
                          actuatorId: actuator.actuatorId,
                          name: name,
                          startTime: timeCtrl.text.trim(),
                          durationMinutes: dur,
                          enableRainDelay: enableRainDelay,
                          rainThresholdPercent: rain,
                          plantingSeasonId: activeSeasonId,
                        );
                        await provider.fetchSchedules(zoneId: zone.zoneId);
                      } catch (e) {
                        if (!ctx.mounted) {
                          // Hộp thoại đã đóng: vẫn phải báo lỗi.
                          messenger.showSnackBar(
                            SnackBar(content: Text(userFacingError(e))),
                          );
                          return;
                        }
                        setDialogState(() {
                          saving = false;
                          formError = userFacingError(e);
                        });
                        return;
                      }
                      if (ctx.mounted) Navigator.pop(ctx);
                      messenger.showSnackBar(
                        const SnackBar(
                          content: Text('Đã tạo lịch tưới trên máy chủ.'),
                          backgroundColor: Color(0xFF0B5E56),
                        ),
                      );
                    },
              child: Text(saving ? 'Đang lưu...' : 'Lưu Lịch'),
            ),
          ],
        ),
      ),
    ).whenComplete(() {
      Future.delayed(const Duration(milliseconds: 500), () {
        nameCtrl.dispose();
        timeCtrl.dispose();
        durationCtrl.dispose();
        rainCtrl.dispose();
      });
    });
  }

  /// Sửa lịch tưới đã có (tên, giờ, thời lượng, ngày lặp lại, hoãn mưa) qua PUT /zones/{zoneId}/schedules/{id}.
  void _showEditScheduleDialog(BuildContext context, ScheduleModel sch) {
    final provider = Provider.of<FarmProvider>(context, listen: false);
    final nameCtrl = TextEditingController(text: sch.name);
    final timeCtrl = TextEditingController(
      text: cronToHhmm(sch.cronExpression) ?? sch.startTime,
    );
    final durationCtrl = TextEditingController(
      text: sch.durationMinutes.toString(),
    );
    final rainCtrl = TextEditingController(
      text: sch.rainThresholdPercent.toStringAsFixed(0),
    );
    bool enableRainDelay = sch.enableRainDelay;
    String? formError;
    bool saving = false;

    showDialog<void>(
      context: context,
      builder: (_) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: const Text(
            'Chỉnh sửa Lịch Tưới Định Kỳ',
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
          ),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (sch.actuatorName.isNotEmpty || sch.zoneName.isNotEmpty) ...[
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 7,
                    ),
                    decoration: BoxDecoration(
                      color: const Color(0xFFF1F5F9),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      'Thiết bị: ${[sch.actuatorName, sch.zoneName].where((x) => x.isNotEmpty).join(' · ')}',
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: Color(0xFF334155),
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                ],
                TextField(
                  controller: nameCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Tên lịch',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: timeCtrl,
                        decoration: InputDecoration(
                          labelText: 'Giờ (HH:mm)',
                          border: const OutlineInputBorder(),
                          isDense: true,
                          suffixIcon: IconButton(
                            tooltip: 'Chọn giờ',
                            icon: const Icon(Icons.access_time, size: 18),
                            onPressed: saving
                                ? null
                                : () async {
                                    final parts = timeCtrl.text.split(':');
                                    final initH =
                                        int.tryParse(parts.first) ?? 6;
                                    final initM = parts.length > 1
                                        ? (int.tryParse(parts[1]) ?? 0)
                                        : 0;
                                    final picked = await showWheelTimePicker(
                                      ctx,
                                      initialTime: TimeOfDay(
                                        hour: initH.clamp(0, 23),
                                        minute: initM.clamp(0, 59),
                                      ),
                                      title: 'Chọn giờ bắt đầu',
                                    );
                                    if (picked != null && ctx.mounted) {
                                      setDialogState(() {
                                        timeCtrl.text =
                                            '${picked.hour.toString().padLeft(2, '0')}:${picked.minute.toString().padLeft(2, '0')}';
                                      });
                                    }
                                  },
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: TextField(
                        controller: durationCtrl,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(
                          labelText: 'Thời lượng (1–30p)',
                          border: OutlineInputBorder(),
                          isDense: true,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                const Text('Lặp hằng ngày theo giờ trang trại.'),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  dense: true,
                  title: const Text(
                    'Hoãn khi có dự báo mưa',
                    style: TextStyle(fontSize: 12.5),
                  ),
                  value: enableRainDelay,
                  onChanged: saving
                      ? null
                      : (v) => setDialogState(() => enableRainDelay = v),
                ),
                if (enableRainDelay)
                  TextField(
                    controller: rainCtrl,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                      labelText: 'Ngưỡng xác suất mưa (%)',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                  ),
                if (formError != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(
                      formError!,
                      style: const TextStyle(
                        fontSize: 12,
                        color: Color(0xFFDC2626),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: saving ? null : () => Navigator.pop(ctx),
              child: const Text('Huỷ'),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF0B5E56),
                foregroundColor: Colors.white,
              ),
              onPressed: saving
                  ? null
                  : () async {
                      final messenger = ScaffoldMessenger.of(context);
                      final name = nameCtrl.text.trim();
                      if (name.isEmpty) {
                        setDialogState(
                          () => formError = 'Vui lòng nhập tên lịch.',
                        );
                        return;
                      }
                      final parts = timeCtrl.text.trim().split(':');
                      final h = int.tryParse(parts.first);
                      final mi = parts.length > 1
                          ? int.tryParse(parts[1])
                          : null;
                      if (parts.length != 2 ||
                          h == null ||
                          mi == null ||
                          h < 0 ||
                          h > 23 ||
                          mi < 0 ||
                          mi > 59) {
                        setDialogState(
                          () =>
                              formError = 'Giờ phải có dạng HH:mm (vd 06:30).',
                        );
                        return;
                      }
                      final dur = int.tryParse(durationCtrl.text.trim());
                      if (dur == null || dur < 1 || dur > 30) {
                        setDialogState(
                          () => formError =
                              'Thời lượng tưới phải từ 1 đến 30 phút.',
                        );
                        return;
                      }
                      final rain = double.tryParse(
                        rainCtrl.text.trim().replaceAll(',', '.'),
                      );
                      if (enableRainDelay &&
                          (rain == null || rain < 0 || rain > 100)) {
                        setDialogState(
                          () => formError =
                              'Ngưỡng xác suất mưa phải từ 0 đến 100%.',
                        );
                        return;
                      }
                      setDialogState(() {
                        saving = true;
                        formError = null;
                      });
                      final err = await provider.updateScheduleDetails(
                        zoneId: sch.zoneId,
                        scheduleId: sch.scheduleId,
                        name: name,
                        cronExpression: '$mi $h * * *',
                        durationSeconds: dur * 60,
                        enableRainDelay: enableRainDelay,
                        rainThresholdPercent: rain ?? sch.rainThresholdPercent,
                        isActive: sch.isActive,
                      );
                      if (err != null) {
                        if (ctx.mounted) {
                          setDialogState(() {
                            saving = false;
                            formError = err;
                          });
                        } else {
                          messenger.showSnackBar(
                            SnackBar(
                              content: Text(err),
                              backgroundColor: const Color(0xFFDC2626),
                            ),
                          );
                        }
                        return;
                      }
                      if (ctx.mounted) Navigator.pop(ctx);
                      messenger.showSnackBar(
                        SnackBar(
                          content: Text('Đã cập nhật lịch "$name".'),
                          backgroundColor: const Color(0xFF047857),
                        ),
                      );
                    },
              child: Text(saving ? 'Đang lưu...' : 'Lưu thay đổi'),
            ),
          ],
        ),
      ),
    ).whenComplete(() {
      Future.delayed(const Duration(milliseconds: 500), () {
        nameCtrl.dispose();
        timeCtrl.dispose();
        durationCtrl.dispose();
        rainCtrl.dispose();
      });
    });
  }
}
