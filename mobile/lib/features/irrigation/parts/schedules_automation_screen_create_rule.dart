part of '../schedules_automation_screen.dart';

extension _SchedulesAutomationScreenStateCreateRule
    on _SchedulesAutomationScreenState {
  void _showAddDialog(BuildContext context) {
    showModalBottomSheet(
      context: context,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Tạo Cấu Hình Mới',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 16),
              ListTile(
                leading: Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: const Color(0xFF10B981).withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: const Icon(Icons.flash_on, color: Color(0xFF10B981)),
                ),
                title: const Text(
                  'Thêm luật tự động (Nếu – Thì)',
                  style: TextStyle(fontWeight: FontWeight.bold),
                ),
                subtitle: const Text(
                  'Tự động hóa theo ngưỡng cảm biến không cần xác nhận',
                ),
                onTap: () {
                  Navigator.pop(ctx);
                  _showCreateRuleDialog(context);
                },
              ),
              ListTile(
                leading: Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: const Color(0xFF0B5E56).withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: const Icon(Icons.schedule, color: Color(0xFF0B5E56)),
                ),
                title: const Text(
                  'Thêm lịch tưới định kỳ',
                  style: TextStyle(fontWeight: FontWeight.bold),
                ),
                subtitle: const Text(
                  'Lên lịch tưới tự động theo giờ cố định hàng ngày',
                ),
                onTap: () {
                  Navigator.pop(ctx);
                  _showCreateScheduleDialog(context);
                },
              ),
            ],
          ),
          ),
        );
      },
    );
  }

  void _showCreateRuleDialog(BuildContext context) {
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
    String? selectedZoneId = matchedZone?.zoneId ?? zones.firstOrNull?.zoneId;

    List<ActuatorModel> actuatorsOf(String? zId) {
      if (zId == null || zId.isEmpty) return const [];
      return provider.actuators
          .where(
            (a) =>
                a.zoneId.toLowerCase() == zId.toLowerCase() &&
                a.status.toUpperCase() != 'DECOMMISSIONED',
          )
          .toList();
    }

    String? pickActuatorForParam(String? zId, String param) {
      final list = actuatorsOf(zId);
      if (list.isEmpty) return null;
      final preferredType = param.contains('TEMP') || param.contains('HUMIDITY')
          ? 'FAN'
          : param.contains('LIGHT')
          ? 'GROW_LIGHT'
          : 'PUMP';
      return (list.where((a) => a.actuatorType == preferredType).firstOrNull ??
              list.first)
          .actuatorId;
    }

    String selectedParam = 'Độ ẩm đất (SOIL_MOISTURE)';
    String selectedOp = '<';
    // Chữ đang có trong ô ngưỡng: số được gửi đi đọc từ đúng chuỗi này.
    final thresholdCtrl = TextEditingController(text: '60');
    final nameCtrl = TextEditingController();
    final durationCtrl = TextEditingController(text: '15');
    final conditionDurationCtrl = TextEditingController(text: '5');
    final cooldownCtrl = TextEditingController(text: '60');
    final priorityCtrl = TextEditingController(text: '1');
    String? thresholdError;
    String? selectedActuatorId = pickActuatorForParam(
      selectedZoneId,
      selectedParam,
    );
    String selectedAction = 'BẬT (ON)';
    bool enableRainDelay = true;
    bool saving = false;

    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) {
        return StatefulBuilder(
          builder: (modalCtx, setModalState) {
            final zoneActuators = actuatorsOf(selectedZoneId);
            if (selectedActuatorId != null &&
                !zoneActuators.any((a) => a.actuatorId == selectedActuatorId)) {
              selectedActuatorId = zoneActuators.firstOrNull?.actuatorId;
            }
            return Padding(
              padding: EdgeInsets.fromLTRB(
                20,
                16,
                20,
                MediaQuery.of(modalCtx).viewInsets.bottom + 20,
              ),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Center(
                      child: Container(
                        width: 40,
                        height: 4,
                        decoration: BoxDecoration(
                          color: const Color(0xFFCBD5E1),
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                    ),
                    const SizedBox(height: 14),
                    const Text(
                      'Thiết lập luật tự động mới',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                        color: Color(0xFF0F172A),
                      ),
                    ),
                    const Text(
                      'Hệ thống tự động kích hoạt thiết bị khi cảm biến vi phạm ngưỡng',
                      style: TextStyle(fontSize: 11, color: Color(0xFF64748B)),
                    ),
                    const SizedBox(height: 14),

                    // Tên bộ luật (tùy chọn, giống Web)
                    TextField(
                      key: const Key('auto_rule_name'),
                      controller: nameCtrl,
                      decoration: InputDecoration(
                        labelText: 'Tên bộ luật (để trống sẽ tự đặt)',
                        hintText: 'VD: Cứu hạn độ ẩm đất khi dưới 50%',
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 10,
                        ),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(10),
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),

                    // Chọn Zone
                    const Text(
                      'Khu vực áp dụng:',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 6),
                    if (zones.isEmpty)
                      const Text(
                        'Trang trại chưa có Zone nào để cấu hình luật.',
                        style: TextStyle(
                          fontSize: 12,
                          color: Color(0xFFB45309),
                        ),
                      )
                    else
                      DropdownButtonFormField<String>(
                        key: const Key('auto_rule_zone'),
                        initialValue: selectedZoneId,
                        isExpanded: true,
                        decoration: InputDecoration(
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 8,
                          ),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(10),
                          ),
                        ),
                        items: zones
                            .map(
                              (z) => DropdownMenuItem(
                                value: z.zoneId,
                                child: Text(
                                  z.name,
                                  style: const TextStyle(fontSize: 13),
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                            )
                            .toList(),
                        onChanged: saving
                            ? null
                            : (v) {
                                if (v != null) {
                                  setModalState(() {
                                    selectedZoneId = v;
                                    selectedActuatorId = pickActuatorForParam(
                                      v,
                                      selectedParam,
                                    );
                                  });
                                }
                              },
                      ),
                    const SizedBox(height: 12),

                    // Điều kiện IF
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: const Color(0xFFF1F5F9),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'ĐIỀU KIỆN KÍCH HOẠT (NẾU):',
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.bold,
                              color: Color(0xFF0B5E56),
                            ),
                          ),
                          const SizedBox(height: 8),
                          Row(
                            children: [
                              Expanded(
                                flex: 3,
                                child: DropdownButtonFormField<String>(
                                  initialValue: selectedParam,
                                  isExpanded: true,
                                  decoration: InputDecoration(
                                    contentPadding: const EdgeInsets.symmetric(
                                      horizontal: 8,
                                      vertical: 8,
                                    ),
                                    border: OutlineInputBorder(
                                      borderRadius: BorderRadius.circular(8),
                                    ),
                                    filled: true,
                                    fillColor: Colors.white,
                                  ),
                                  items: const [
                                    DropdownMenuItem(
                                      value: 'Độ ẩm đất (SOIL_MOISTURE)',
                                      child: Text(
                                        'Độ ẩm đất',
                                        style: TextStyle(fontSize: 12),
                                      ),
                                    ),
                                    DropdownMenuItem(
                                      value: 'Nhiệt độ (TEMPERATURE)',
                                      child: Text(
                                        'Nhiệt độ',
                                        style: TextStyle(fontSize: 12),
                                      ),
                                    ),
                                    DropdownMenuItem(
                                      value: 'Độ ẩm KK (AIR_HUMIDITY)',
                                      child: Text(
                                        'Độ ẩm khí',
                                        style: TextStyle(fontSize: 12),
                                      ),
                                    ),
                                    DropdownMenuItem(
                                      value: 'Ánh sáng (LIGHT_INTENSITY)',
                                      child: Text(
                                        'Ánh sáng',
                                        style: TextStyle(fontSize: 12),
                                      ),
                                    ),
                                  ],
                                  onChanged: saving
                                      ? null
                                      : (v) {
                                          if (v == null) return;
                                          setModalState(() {
                                            selectedParam = v;
                                            thresholdError = null;
                                            if (v.contains('TEMP')) {
                                              selectedOp = '>';
                                              thresholdCtrl.text = '30';
                                            } else if (v.contains('HUMIDITY')) {
                                              selectedOp = '>';
                                              thresholdCtrl.text = '75';
                                            } else if (v.contains('LIGHT')) {
                                              selectedOp = '<';
                                              thresholdCtrl.text = '500';
                                            } else {
                                              selectedOp = '<';
                                              thresholdCtrl.text = '60';
                                            }
                                            selectedActuatorId =
                                                pickActuatorForParam(
                                                  selectedZoneId,
                                                  v,
                                                );
                                          });
                                        },
                                ),
                              ),
                              const SizedBox(width: 6),
                              Expanded(
                                flex: 2,
                                child: DropdownButtonFormField<String>(
                                  key: ValueKey('op_$selectedOp'),
                                  initialValue: selectedOp,
                                  isExpanded: true,
                                  decoration: InputDecoration(
                                    contentPadding: const EdgeInsets.symmetric(
                                      horizontal: 8,
                                      vertical: 8,
                                    ),
                                    border: OutlineInputBorder(
                                      borderRadius: BorderRadius.circular(8),
                                    ),
                                    filled: true,
                                    fillColor: Colors.white,
                                  ),
                                  items: const [
                                    DropdownMenuItem(
                                      value: '<',
                                      child: Text(
                                        '<',
                                        style: TextStyle(
                                          fontSize: 13,
                                          fontWeight: FontWeight.bold,
                                        ),
                                      ),
                                    ),
                                    DropdownMenuItem(
                                      value: '<=',
                                      child: Text(
                                        '≤',
                                        style: TextStyle(
                                          fontSize: 13,
                                          fontWeight: FontWeight.bold,
                                        ),
                                      ),
                                    ),
                                    DropdownMenuItem(
                                      value: '>',
                                      child: Text(
                                        '>',
                                        style: TextStyle(
                                          fontSize: 13,
                                          fontWeight: FontWeight.bold,
                                        ),
                                      ),
                                    ),
                                    DropdownMenuItem(
                                      value: '>=',
                                      child: Text(
                                        '≥',
                                        style: TextStyle(
                                          fontSize: 13,
                                          fontWeight: FontWeight.bold,
                                        ),
                                      ),
                                    ),
                                  ],
                                  onChanged: saving
                                      ? null
                                      : (v) {
                                          if (v != null) {
                                            setModalState(() => selectedOp = v);
                                          }
                                        },
                                ),
                              ),
                              const SizedBox(width: 6),
                              Expanded(
                                flex: 2,
                                child: TextFormField(
                                  controller: thresholdCtrl,
                                  keyboardType:
                                      const TextInputType.numberWithOptions(
                                        decimal: true,
                                        signed: true,
                                      ),
                                  decoration: InputDecoration(
                                    contentPadding: const EdgeInsets.symmetric(
                                      horizontal: 8,
                                      vertical: 8,
                                    ),
                                    border: OutlineInputBorder(
                                      borderRadius: BorderRadius.circular(8),
                                    ),
                                    filled: true,
                                    fillColor: Colors.white,
                                    labelText: 'Ngưỡng',
                                    labelStyle: const TextStyle(fontSize: 11),
                                    errorText: thresholdError,
                                    errorMaxLines: 2,
                                  ),
                                  onChanged: (_) {
                                    if (thresholdError != null) {
                                      setModalState(
                                        () => thresholdError = null,
                                      );
                                    }
                                  },
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 12),

                    // Hành động THEN (dùng danh sách Actuator THẬT của Zone — không hardcode)
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: const Color(0xFFECFDF5),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'HÀNH ĐỘNG THỰC THI (THÌ):',
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.bold,
                              color: Color(0xFF065F46),
                            ),
                          ),
                          const SizedBox(height: 8),
                          if (zoneActuators.isEmpty)
                            const Text(
                              'Zone này chưa có thiết bị chấp hành (rơ-le/bơm/quạt) để kích hoạt tự động.',
                              style: TextStyle(
                                fontSize: 12,
                                color: Color(0xFFB45309),
                              ),
                            )
                          else
                            Row(
                              children: [
                                Expanded(
                                  flex: 3,
                                  child: DropdownButtonFormField<String>(
                                    key: ValueKey(
                                      'rule_act_${selectedZoneId}_$selectedActuatorId',
                                    ),
                                    initialValue: selectedActuatorId,
                                    isExpanded: true,
                                    decoration: InputDecoration(
                                      contentPadding:
                                          const EdgeInsets.symmetric(
                                            horizontal: 8,
                                            vertical: 8,
                                          ),
                                      border: OutlineInputBorder(
                                        borderRadius: BorderRadius.circular(8),
                                      ),
                                      filled: true,
                                      fillColor: Colors.white,
                                    ),
                                    items: [
                                      for (final a in zoneActuators)
                                        DropdownMenuItem(
                                          value: a.actuatorId,
                                          child: Text(
                                            a.name.isNotEmpty
                                                ? a.name
                                                : displayDeviceType(
                                                    a.actuatorType,
                                                  ),
                                            overflow: TextOverflow.ellipsis,
                                            style: const TextStyle(
                                              fontSize: 12,
                                            ),
                                          ),
                                        ),
                                    ],
                                    onChanged: saving
                                        ? null
                                        : (v) {
                                            if (v != null) {
                                              setModalState(
                                                () => selectedActuatorId = v,
                                              );
                                            }
                                          },
                                  ),
                                ),
                                const SizedBox(width: 6),
                                Expanded(
                                  flex: 2,
                                  child: DropdownButtonFormField<String>(
                                    initialValue: selectedAction,
                                    isExpanded: true,
                                    iconSize: 16,
                                    decoration: InputDecoration(
                                      contentPadding:
                                          const EdgeInsets.symmetric(
                                            horizontal: 4,
                                            vertical: 8,
                                          ),
                                      border: OutlineInputBorder(
                                        borderRadius: BorderRadius.circular(8),
                                      ),
                                      filled: true,
                                      fillColor: Colors.white,
                                    ),
                                    items: const [
                                      DropdownMenuItem(
                                        value: 'BẬT (ON)',
                                        child: Text(
                                          'BẬT',
                                          style: TextStyle(
                                            fontSize: 12,
                                            fontWeight: FontWeight.bold,
                                            color: Color(0xFF10B981),
                                          ),
                                        ),
                                      ),
                                      DropdownMenuItem(
                                        value: 'TẮT (OFF)',
                                        child: Text(
                                          'TẮT',
                                          style: TextStyle(
                                            fontSize: 12,
                                            fontWeight: FontWeight.bold,
                                            color: Colors.red,
                                          ),
                                        ),
                                      ),
                                    ],
                                    onChanged: saving
                                        ? null
                                        : (v) {
                                            if (v != null) {
                                              setModalState(
                                                () => selectedAction = v,
                                              );
                                            }
                                          },
                                  ),
                                ),
                                const SizedBox(width: 6),
                                Expanded(
                                  flex: 2,
                                  child: TextFormField(
                                    controller: durationCtrl,
                                    keyboardType: TextInputType.number,
                                    decoration: InputDecoration(
                                      contentPadding:
                                          const EdgeInsets.symmetric(
                                            horizontal: 8,
                                            vertical: 8,
                                          ),
                                      border: OutlineInputBorder(
                                        borderRadius: BorderRadius.circular(8),
                                      ),
                                      filled: true,
                                      fillColor: Colors.white,
                                      labelText: 'Phút',
                                      labelStyle: const TextStyle(fontSize: 11),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 10),

                    // Tùy chọn an toàn: Hoãn mưa, Duy trì điều kiện, Cooldown & Ưu tiên
                    CheckboxListTile(
                      contentPadding: EdgeInsets.zero,
                      dense: true,
                      controlAffinity: ListTileControlAffinity.leading,
                      title: const Text(
                        'Hoãn khi mưa',
                        style: TextStyle(fontSize: 12),
                      ),
                      value: enableRainDelay,
                      onChanged: saving
                          ? null
                          : (v) => setModalState(
                              () => enableRainDelay = v ?? true,
                            ),
                    ),
                    const SizedBox(height: 6),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            key: const Key('rule_condition_duration'),
                            controller: conditionDurationCtrl,
                            keyboardType: TextInputType.number,
                            decoration: InputDecoration(
                              isDense: true,
                              labelText: 'Duy trì (p)',
                              hintText: '1–1440',
                              labelStyle: const TextStyle(fontSize: 11),
                              border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(8),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: TextField(
                            controller: cooldownCtrl,
                            keyboardType: TextInputType.number,
                            decoration: InputDecoration(
                              isDense: true,
                              labelText: 'Chờ (p)',
                              labelStyle: const TextStyle(fontSize: 11),
                              border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(8),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: TextField(
                            controller: priorityCtrl,
                            keyboardType: TextInputType.number,
                            decoration: InputDecoration(
                              isDense: true,
                              labelText: 'Ưu tiên',
                              hintText: '1–100',
                              labelStyle: const TextStyle(fontSize: 11),
                              border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(8),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),

                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton(
                            onPressed: saving ? null : () => Navigator.pop(ctx),
                            child: const Text('Huỷ'),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          flex: 2,
                          child: ElevatedButton.icon(
                            style: ElevatedButton.styleFrom(
                              backgroundColor: const Color(0xFF047857),
                              foregroundColor: Colors.white,
                              padding: const EdgeInsets.symmetric(vertical: 12),
                            ),
                            icon: const Icon(Icons.check, size: 18),
                            label: Text(
                              saving ? 'Đang lưu...' : 'Kích hoạt luật tự động',
                              style: const TextStyle(
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            onPressed: saving
                                ? null
                                : () async {
                                    final messenger = ScaffoldMessenger.of(
                                      context,
                                    );
                                    final zone = zones
                                        .where(
                                          (z) => z.zoneId == selectedZoneId,
                                        )
                                        .firstOrNull;
                                    final actuator = zoneActuators
                                        .where(
                                          (a) =>
                                              a.actuatorId ==
                                              selectedActuatorId,
                                        )
                                        .firstOrNull;
                                    if (zone == null || actuator == null) {
                                      messenger.showSnackBar(
                                        const SnackBar(
                                          content: Text(
                                            'Zone này chưa có thiết bị chấp hành phù hợp nên chưa tạo được luật tự động.',
                                          ),
                                        ),
                                      );
                                      return;
                                    }
                                    final threshold = double.tryParse(
                                      thresholdCtrl.text
                                          .trim()
                                          .replaceAll(',', '.'),
                                    );
                                    if (threshold == null ||
                                        !threshold.isFinite) {
                                      setModalState(
                                        () => thresholdError = 'Nhập một số',
                                      );
                                      return;
                                    }
                                    final duration =
                                        (int.tryParse(
                                                  durationCtrl.text.trim(),
                                                ) ??
                                                15)
                                            .clamp(1, 30);
                                    final conditionDuration =
                                        (int.tryParse(
                                                  conditionDurationCtrl.text
                                                      .trim(),
                                                ) ??
                                                5)
                                            .clamp(1, 1440);
                                    final cooldown =
                                        (int.tryParse(
                                                  cooldownCtrl.text.trim(),
                                                ) ??
                                                60)
                                            .clamp(1, 10080);
                                    final priority =
                                        (int.tryParse(
                                                  priorityCtrl.text.trim(),
                                                ) ??
                                                1)
                                            .clamp(1, 100);
                                    final parameter =
                                        selectedParam.contains('SOIL')
                                        ? 'SoilMoisture'
                                        : selectedParam.contains('TEMP')
                                        ? 'Temperature'
                                        : selectedParam.contains('HUMIDITY')
                                        ? 'AirHumidity'
                                        : 'LightIntensity';
                                    final cleanAction = selectedAction
                                        .replaceAll(' (ON)', '')
                                        .replaceAll(' (OFF)', '');
                                    final cleanParam = selectedParam.split(' (').first;
                                    final cleanThreshold =
                                        threshold == threshold.roundToDouble()
                                        ? '${threshold.toInt()}'
                                        : '$threshold';
                                    final ruleName = nameCtrl.text.trim().isNotEmpty
                                        ? nameCtrl.text.trim()
                                        : '$cleanAction ${actuator.name} khi $cleanParam $selectedOp $cleanThreshold';
                                    setModalState(() => saving = true);
                                    final error = await provider
                                        .addAutomationRule(zone.zoneId, {
                                          'name': ruleName,
                                          'parameterCode': parameter,
                                          'operator': switch (selectedOp) {
                                            '<' => 'LessThan',
                                            '<=' => 'LessThanOrEqual',
                                            '>=' => 'GreaterThanOrEqual',
                                            _ => 'GreaterThan',
                                          },
                                          'threshold': threshold,
                                          'conditionDurationMinutes':
                                              conditionDuration,
                                          'actuatorId': actuator.actuatorId,
                                          'action': selectedAction.contains(
                                                'OFF',
                                              )
                                              ? 'TurnOff'
                                              : 'TurnOn',
                                          'durationSeconds': (duration * 60)
                                              .clamp(1, 1800),
                                          'priority': priority,
                                          'cooldownMinutes': cooldown,
                                          'enableRainDelay': enableRainDelay,
                                          'rainThresholdPercent':
                                              BusinessParametersStore
                                                  .current
                                                  .rainGuardThresholdPercent,
                                        });
                                    if (error != null) {
                                      if (modalCtx.mounted) {
                                        setModalState(() => saving = false);
                                      }
                                      messenger.showSnackBar(
                                        SnackBar(
                                          content: Text(error),
                                          backgroundColor: const Color(
                                            0xFFDC2626,
                                          ),
                                        ),
                                      );
                                      return;
                                    }
                                    if (ctx.mounted) Navigator.pop(ctx);
                                    messenger.showSnackBar(
                                      const SnackBar(
                                        content: Text(
                                          'Đã tạo và kích hoạt luật tự động.',
                                        ),
                                        backgroundColor: Color(0xFF047857),
                                      ),
                                    );
                                  },
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    ).whenComplete(() {
      Future.delayed(const Duration(milliseconds: 500), () {
        thresholdCtrl.dispose();
        nameCtrl.dispose();
        durationCtrl.dispose();
        conditionDurationCtrl.dispose();
        cooldownCtrl.dispose();
        priorityCtrl.dispose();
      });
    });
  }

  /// Chỉnh sửa AutoRule đã có qua PUT /zones/{zoneId}/rules/{ruleId}.
  void _showEditRuleDialog(BuildContext context, AutomationRuleModel rule) {
    final provider = Provider.of<FarmProvider>(context, listen: false);
    final raw = rule.raw;
    final zoneId = rule.zoneId;
    if (raw == null || zoneId == null || zoneId.isEmpty) return;

    final nameCtrl = TextEditingController(text: rule.name);
    final thresholdCtrl = TextEditingController(
      text: rule.thresholdValue == rule.thresholdValue.roundToDouble()
          ? '${rule.thresholdValue.toInt()}'
          : '${rule.thresholdValue}',
    );
    final durationCtrl = TextEditingController(
      text: rule.actionDurationMinutes.clamp(1, 30).toString(),
    );
    final conditionDurationCtrl = TextEditingController(
      text: '${(raw['conditionDurationMinutes'] as num?)?.toInt() ?? 5}',
    );
    final cooldownCtrl = TextEditingController(
      text: '${(raw['cooldownMinutes'] as num?)?.toInt() ?? 60}',
    );
    final priorityCtrl = TextEditingController(
      text: '${(raw['priority'] as num?)?.toInt() ?? rule.priority}',
    );
    String action = '${raw['action'] ?? 'TurnOn'}';
    if (action != 'TurnOn' && action != 'TurnOff') action = 'TurnOn';
    bool enableRainDelay = raw['enableRainDelay'] != false;
    bool isActive = rule.isActive;
    String? error;
    bool saving = false;

    showDialog<void>(
      context: context,
      builder: (_) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          title: const Text(
            'Chỉnh sửa luật tự động',
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
          ),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: nameCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Tên bộ luật',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: thresholdCtrl,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                          signed: true,
                        ),
                        decoration: InputDecoration(
                          labelText: 'Ngưỡng (${rule.parameterCode})',
                          border: const OutlineInputBorder(),
                          isDense: true,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: DropdownButtonFormField<String>(
                        initialValue: action,
                        decoration: const InputDecoration(
                          labelText: 'Lệnh',
                          border: OutlineInputBorder(),
                          isDense: true,
                        ),
                        items: const [
                          DropdownMenuItem(value: 'TurnOn', child: Text('Bật')),
                          DropdownMenuItem(
                            value: 'TurnOff',
                            child: Text('Tắt'),
                          ),
                        ],
                        onChanged: saving
                            ? null
                            : (v) {
                                if (v != null) setLocal(() => action = v);
                              },
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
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
                    const SizedBox(width: 8),
                    Expanded(
                      child: TextField(
                        controller: cooldownCtrl,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(
                          labelText: 'Chờ lặp (phút)',
                          border: OutlineInputBorder(),
                          isDense: true,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        key: const Key('edit_rule_condition_duration'),
                        controller: conditionDurationCtrl,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(
                          labelText: 'Duy trì điều kiện (phút)',
                          hintText: '1–1440',
                          border: OutlineInputBorder(),
                          isDense: true,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: TextField(
                        controller: priorityCtrl,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(
                          labelText: 'Độ ưu tiên (1–100)',
                          border: OutlineInputBorder(),
                          isDense: true,
                        ),
                      ),
                    ),
                  ],
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  dense: true,
                  title: const Text(
                    'Hoãn khi có mưa',
                    style: TextStyle(fontSize: 12.5),
                  ),
                  value: enableRainDelay,
                  onChanged: saving
                      ? null
                      : (v) => setLocal(() => enableRainDelay = v),
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  dense: true,
                  title: const Text(
                    'Đang bật tự động',
                    style: TextStyle(fontSize: 12.5),
                  ),
                  value: isActive,
                  onChanged: saving
                      ? null
                      : (v) => setLocal(() => isActive = v),
                ),
                if (error != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Text(
                      error!,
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
              child: const Text('Hủy'),
            ),
            FilledButton(
              onPressed: saving
                  ? null
                  : () async {
                      final messenger = ScaffoldMessenger.of(context);
                      final name = nameCtrl.text.trim();
                      if (name.isEmpty) {
                        setLocal(() => error = 'Vui lòng nhập tên bộ luật.');
                        return;
                      }
                      final threshold = double.tryParse(
                        thresholdCtrl.text.trim().replaceAll(',', '.'),
                      );
                      if (threshold == null || !threshold.isFinite) {
                        setLocal(() => error = 'Ngưỡng phải là số hợp lệ.');
                        return;
                      }
                      final dur = int.tryParse(durationCtrl.text.trim());
                      if (dur == null || dur < 1 || dur > 30) {
                        setLocal(
                          () => error = 'Thời lượng phải từ 1 đến 30 phút.',
                        );
                        return;
                      }
                      final cool = int.tryParse(cooldownCtrl.text.trim());
                      if (cool == null || cool < 1 || cool > 10080) {
                        setLocal(
                          () => error = 'Thời gian chờ phải từ 1 đến 10080 phút.',
                        );
                        return;
                      }
                      final condDur = int.tryParse(
                        conditionDurationCtrl.text.trim(),
                      );
                      if (condDur == null || condDur < 1 || condDur > 1440) {
                        setLocal(
                          () => error =
                              'Thời gian duy trì điều kiện phải từ 1 đến 1440 phút.',
                        );
                        return;
                      }
                      final prio = int.tryParse(priorityCtrl.text.trim());
                      if (prio == null || prio < 1 || prio > 100) {
                        setLocal(
                          () => error = 'Độ ưu tiên phải từ 1 đến 100.',
                        );
                        return;
                      }
                      setLocal(() {
                        saving = true;
                        error = null;
                      });
                      final err = await provider.updateAutomationRule(
                        zoneId,
                        rule.ruleId,
                        {
                          ...raw,
                          'name': name,
                          'threshold': threshold,
                          'conditionDurationMinutes': condDur,
                          'action': action,
                          'durationSeconds': dur * 60,
                          'priority': prio,
                          'cooldownMinutes': cool,
                          'enableRainDelay': enableRainDelay,
                          if (enableRainDelay)
                            'rainThresholdPercent':
                                (raw['rainThresholdPercent'] as num?)?.toInt() ??
                                BusinessParametersStore
                                    .current
                                    .rainGuardThresholdPercent
                                    .round(),
                          'isActive': isActive,
                        },
                      );
                      if (err != null) {
                        if (!ctx.mounted) {
                          messenger.showSnackBar(SnackBar(content: Text(err)));
                          return;
                        }
                        setLocal(() {
                          saving = false;
                          error = err;
                        });
                        return;
                      }
                      if (ctx.mounted) Navigator.pop(ctx);
                      messenger.showSnackBar(
                        SnackBar(
                          content: Text('Đã cập nhật luật "$name".'),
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
        thresholdCtrl.dispose();
        durationCtrl.dispose();
        conditionDurationCtrl.dispose();
        cooldownCtrl.dispose();
        priorityCtrl.dispose();
      });
    });
  }
}
