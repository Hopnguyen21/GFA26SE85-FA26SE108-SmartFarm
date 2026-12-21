part of '../schedules_automation_screen.dart';

extension _SchedulesAutomationScreenStateLists
    on _SchedulesAutomationScreenState {
  Widget _buildAutoRulesTab(BuildContext context, FarmProvider provider) {
    final rawRules = _selectedZoneId == null
        ? provider.automationRules
        : provider.automationRules
              .where(
                (r) =>
                    (r.zoneId ?? '').toLowerCase() ==
                    _selectedZoneId!.toLowerCase(),
              )
              .toList();
    final rules = sortedRules(rawRules);
    final rows = _zoneRows<AutomationRuleModel>(rules, (r) => r.zoneName);
    final banner = Column(
      children: [
        _zoneFilterBar(provider),
        // Issue 2 Explanation Banner
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: const Color(0xFF0B5E56).withValues(alpha: 0.1),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: const Color(0xFF10B981).withValues(alpha: 0.3),
            ),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Icon(Icons.verified, color: Color(0xFF10B981), size: 22),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Tự động hóa khép kín',
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        color: Color(0xFF0B5E56),
                        fontSize: 13,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Các luật bên dưới tự động bật/tắt thiết bị ngay khi cảm biến vượt ngưỡng, không cần xác nhận thủ công. Chỉ khuyến nghị AI phức tạp mới yêu cầu duyệt.',
                      style: TextStyle(
                        fontSize: 11.5,
                        color: Colors.blueGrey[700],
                        height: 1.4,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
      ],
    );
    return RefreshIndicator(
      onRefresh: provider.refreshSchedulesAndRules,
      child: ListView.builder(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(16),
        itemCount: (rows.isEmpty ? 1 : rows.length) + 2,
        itemBuilder: (context, i) {
          if (i == 0) return banner;
          if (i == (rows.isEmpty ? 1 : rows.length) + 1) {
            return const SizedBox(height: 96);
          }
          if (rows.isEmpty) {
            return _emptyCard(
              Icons.flash_on,
              'Chưa có luật tự động nào',
              _canConfigSchedule(provider)
                  ? 'Bấm "Thêm Mới" để tạo luật NẾU – THÌ (ví dụ: độ ẩm đất dưới 50% thì bật bơm 10 phút).'
                  : 'Chủ trang trại chưa thiết lập luật tự động cho các Zone.',
            );
          }
          final row = rows[i - 1];
          if (row is _ZoneHeader) return _zoneHeader(row);
          return _buildRuleCard(context, provider, row as AutomationRuleModel);
        },
      ),
    );
  }

  Future<void> _confirmDeleteRule(
    BuildContext context,
    FarmProvider provider,
    AutomationRuleModel rule,
  ) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Xóa luật tự động?', style: TextStyle(fontSize: 16)),
        content: Text(
          'Luật "${rule.name}" sẽ ngừng kích hoạt tự động và bị lưu trữ.',
          style: const TextStyle(fontSize: 13),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Giữ lại'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: const Color(0xFFDC2626),
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Xóa'),
          ),
        ],
      ),
    );
    if (ok != true || !context.mounted) return;
    final err = await provider.archiveAutomationRule(rule.ruleId);
    if (!context.mounted) return;
    showAppSnack(
      context,
      err ?? 'Đã xóa luật "${rule.name}".',
      error: err != null,
    );
  }

  Future<void> _confirmDeleteSchedule(
    BuildContext context,
    FarmProvider provider,
    ScheduleModel sch,
  ) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Xóa lịch tưới?', style: TextStyle(fontSize: 16)),
        content: Text(
          'Lịch "${sch.name}" (${sch.startTime} · ${sch.durationMinutes} phút) sẽ bị gỡ bỏ khỏi Zone.',
          style: const TextStyle(fontSize: 13),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Giữ lại'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: const Color(0xFFDC2626),
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Xóa'),
          ),
        ],
      ),
    );
    if (ok != true || !context.mounted) return;
    final err = await provider.archiveSchedule(
      sch.scheduleId,
      zoneId: sch.zoneId,
    );
    if (!context.mounted) return;
    showAppSnack(
      context,
      err ?? 'Đã gỡ bỏ lịch "${sch.name}".',
      error: err != null,
    );
  }

  Future<void> _triggerScheduleNow(
    BuildContext context,
    FarmProvider provider,
    ScheduleModel sch,
  ) async {
    if (sch.zoneId.isEmpty || sch.actuatorId.isEmpty) {
      showAppSnack(
        context,
        'Lịch chưa gán thiết bị rơ-le bơm/van.',
        error: true,
      );
      return;
    }
    final mins = sch.durationMinutes.clamp(1, 15);
    try {
      final result = await AutomationApi.sendActuatorCommand(
        zoneId: sch.zoneId,
        actuatorId: sch.actuatorId,
        action: 'TurnOn',
        durationSeconds: mins * 60,
      );
      if (!context.mounted) return;
      provider.watchSentCommand(
        zoneId: sch.zoneId,
        actuatorId: sch.actuatorId,
        actuatorName:
            sch.actuatorName.isNotEmpty ? sch.actuatorName : sch.name,
        expectRunning: true,
        result: result,
      );
      final msg = result.failed
          ? 'Gateway không thực hiện được lệnh (${result.status}).'
          : result.acknowledged
          ? 'Gateway đã xác nhận BẬT rơ-le cho "${sch.name}" ($mins phút).'
          : 'Đã gửi lệnh BẬT rơ-le cho "${sch.name}" ($mins phút), đang chờ gateway xác nhận.';
      showAppSnack(context, msg, error: result.failed);
    } catch (e) {
      if (!context.mounted) return;
      showAppSnack(
        context,
        'Không kích hoạt được rơ-le: ${friendlyActuatorCommandError(userFacingError(e))}',
        error: true,
      );
    }
  }

  Widget _sessionLeadingIcon(ScheduleModel sch) {
    final shift = shiftOfTime(sch.startTime);
    final (icon, color) = switch (shift) {
      'Ca sáng' => (Icons.wb_twilight_rounded, const Color(0xFFD97706)),
      'Ca trưa' => (Icons.wb_sunny_rounded, const Color(0xFFE11D48)),
      'Ca chiều' => (Icons.nights_stay_outlined, const Color(0xFF4F46E5)),
      _ => (Icons.schedule_rounded, const Color(0xFF047857)),
    };
    return Container(
      padding: const EdgeInsets.all(7),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Icon(icon, size: 17, color: color),
    );
  }

  Widget _buildRuleCard(
    BuildContext context,
    FarmProvider provider,
    AutomationRuleModel rule,
  ) {
    final canConfig = _canConfigSchedule(provider);
    final raw = rule.raw;
    final rainDelay = raw?['enableRainDelay'] == true;
    final conditionDuration = (raw?['conditionDurationMinutes'] as num?)?.toInt();
    final cooldown = (raw?['cooldownMinutes'] as num?)?.toInt();

    return Container(
      key: Key('auto_rule_${rule.ruleId}'),
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: rule.isActive
              ? const Color(0xFF10B981).withValues(alpha: 0.5)
              : const Color(0xFFE2E8F0),
          width: rule.isActive ? 1.5 : 1,
        ),
        boxShadow: [
          BoxShadow(
            color: rule.isActive
                ? const Color(0xFF10B981).withValues(alpha: 0.1)
                : Colors.black.withValues(alpha: 0.03),
            blurRadius: rule.isActive ? 8 : 4,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Text(
                  rule.name,
                  style: const TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 14,
                    color: Color(0xFF0F172A),
                  ),
                ),
              ),
              Switch(
                value: rule.isActive,
                activeThumbColor: const Color(0xFF10B981),
                activeTrackColor: const Color(
                  0xFF10B981,
                ).withValues(alpha: 0.3),
                onChanged: (val) async {
                  if (!canConfig) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                        content: Text(
                          'Chỉ chủ trang trại được cấu hình quy tắc tự động hóa.',
                        ),
                        backgroundColor: Color(0xFFE11D48),
                      ),
                    );
                    return;
                  }
                  final messenger = ScaffoldMessenger.of(context);
                  final error = await provider.toggleAutomationRule(
                    rule.ruleId,
                  );
                  if (error != null) {
                    messenger.showSnackBar(SnackBar(content: Text(error)));
                  }
                },
              ),
            ],
          ),
          Text(
            rule.zoneName,
            style: const TextStyle(
              fontSize: 11,
              color: Color(0xFF64748B),
              fontWeight: FontWeight.w500,
            ),
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 6,
            runSpacing: 4,
            children: [
              _miniChip(
                'Ưu tiên #${rule.priority}',
                rule.priority == 1
                    ? const Color(0xFFD97706)
                    : const Color(0xFF0F766E),
              ),
              if (rainDelay)
                _miniChip(
                  'Hoãn mưa ≥ ${(raw?['rainThresholdPercent'] as num?)?.toInt() ?? 70}%',
                  const Color(0xFF0284C7),
                ),
              if (conditionDuration != null)
                _miniChip(
                  'Duy trì $conditionDuration phút',
                  const Color(0xFF0F766E),
                ),
              if (cooldown != null)
                _miniChip('Chờ $cooldown phút', const Color(0xFF475569)),
            ],
          ),
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: const Color(0xFFF1F5F9),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0xFF0B5E56),
                        borderRadius: BorderRadius.circular(4),
                      ),
                      child: const Text(
                        'NẾU',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 11,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        '${rule.parameterCode} ${rule.operator} ${rule.thresholdValue == rule.thresholdValue.roundToDouble() ? rule.thresholdValue.toInt() : rule.thresholdValue}',
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: Color(0xFF334155),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0xFF10B981),
                        borderRadius: BorderRadius.circular(4),
                      ),
                      child: const Text(
                        'THÌ',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 11,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        '${rule.actionType.replaceAll(' (ON)', '').replaceAll(' (OFF)', '')} ${rule.actuatorName}${rule.actionDurationMinutes > 0 ? " trong ${rule.actionDurationMinutes} phút" : ""}',
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: Color(0xFF0B5E56),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Row(
                  children: [
                    Icon(
                      rule.isActive
                          ? Icons.check_circle
                          : Icons.pause_circle_outline,
                      size: 14,
                      color: rule.isActive
                          ? const Color(0xFF10B981)
                          : Colors.grey,
                    ),
                    const SizedBox(width: 4),
                    Flexible(
                      child: Text(
                        rule.isActive ? 'Đang chạy tự động' : 'Tạm dừng',
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.bold,
                          color: rule.isActive
                              ? const Color(0xFF10B981)
                              : Colors.grey,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              if (canConfig && rule.raw != null && rule.zoneId != null)
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconButton(
                      key: Key('edit_rule_${rule.ruleId}'),
                      tooltip: 'Sửa luật',
                      visualDensity: VisualDensity.compact,
                      onPressed: () => _showEditRuleDialog(context, rule),
                      icon: const Icon(
                        Icons.edit_outlined,
                        size: 18,
                        color: Color(0xFF475569),
                      ),
                    ),
                    IconButton(
                      key: Key('delete_rule_${rule.ruleId}'),
                      tooltip: 'Xóa luật',
                      visualDensity: VisualDensity.compact,
                      onPressed: () =>
                          _confirmDeleteRule(context, provider, rule),
                      icon: const Icon(
                        Icons.delete_outline,
                        size: 18,
                        color: Color(0xFFDC2626),
                      ),
                    ),
                  ],
                )
              else
                Text(
                  'Tự động theo cảm biến',
                  style: TextStyle(fontSize: 11, color: Colors.grey[500]),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildScheduleCard(
    BuildContext context,
    FarmProvider provider,
    ScheduleModel sch, {
    bool conflict = false,
  }) {
    final canConfig = _canConfigSchedule(provider);
    return Container(
      key: Key('schedule_card_${sch.scheduleId}'),
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: sch.isActive
              ? const Color(0xFF10B981).withValues(alpha: 0.5)
              : const Color(0xFFE2E8F0),
          width: sch.isActive ? 1.5 : 1,
        ),
        boxShadow: [
          BoxShadow(
            color: sch.isActive
                ? const Color(0xFF10B981).withValues(alpha: 0.08)
                : Colors.black.withValues(alpha: 0.03),
            blurRadius: sch.isActive ? 8 : 4,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              _sessionLeadingIcon(sch),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      sch.name,
                      style: const TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 14,
                        color: Color(0xFF0F172A),
                      ),
                    ),
                    Text(
                      [
                        sch.zoneName,
                        sch.actuatorName,
                      ].where((x) => x.isNotEmpty).join(' • '),
                      style: const TextStyle(
                        fontSize: 11,
                        color: Color(0xFF64748B),
                      ),
                    ),
                  ],
                ),
              ),
              Switch(
                value: sch.isActive,
                activeThumbColor: const Color(0xFF10B981),
                activeTrackColor: const Color(
                  0xFF10B981,
                ).withValues(alpha: 0.3),
                onChanged: (val) async {
                  if (!canConfig) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                        content: Text(
                          'Chỉ chủ trang trại được cấu hình lịch tưới tự động.',
                        ),
                        backgroundColor: Color(0xFFE11D48),
                      ),
                    );
                    return;
                  }
                  final messenger = ScaffoldMessenger.of(context);
                  final ok = await provider.toggleScheduleEnabled(
                    sch.scheduleId,
                    val,
                    zoneId: sch.zoneId,
                  );
                  if (!ok && messenger.mounted) {
                    messenger.showSnackBar(
                      SnackBar(
                        content: Text(
                          provider.lastScheduleError ??
                              'Không cập nhật được lịch tưới. Kiểm tra kết nối và quyền rồi thử lại.',
                        ),
                        backgroundColor: const Color(0xFFDC2626),
                      ),
                    );
                  }
                },
              ),
            ],
          ),
          _scheduleChips(sch, conflict),
          const SizedBox(height: 12),
          Row(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 6,
                ),
                decoration: BoxDecoration(
                  color: const Color(0xFF0B5E56).withValues(alpha: 0.06),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Row(
                  children: [
                    const Icon(
                      Icons.access_time,
                      size: 14,
                      color: Color(0xFF0B5E56),
                    ),
                    const SizedBox(width: 6),
                    Text(
                      '${sch.startTime} (${sch.durationMinutes} phút)',
                      style: const TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 12,
                        color: Color(0xFF0B5E56),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: const Color(0xFF10B981).withValues(alpha: 0.08),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Row(
                    children: [
                      const Icon(
                        Icons.repeat,
                        size: 14,
                        color: Color(0xFF10B981),
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          sch.daysOfWeek.isNotEmpty
                              ? sch.daysOfWeek.join(', ')
                              : 'Hằng ngày',
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 11,
                            color: Color(0xFF0B5E56),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
          if (sch.nextRunFormatted != null &&
              sch.nextRunFormatted!.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(
              'Lần chạy tới: ${sch.nextRunFormatted}',
              style: const TextStyle(
                fontSize: 11,
                color: Color(0xFF475569),
              ),
            ),
          ],
          if (canConfig) ...[
            const SizedBox(height: 8),
            const Divider(height: 1, color: Color(0xFFF1F5F9)),
            const SizedBox(height: 4),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                if (sch.actuatorId.isNotEmpty)
                  TextButton.icon(
                    key: Key('run_schedule_${sch.scheduleId}'),
                    style: TextButton.styleFrom(
                      foregroundColor: const Color(0xFF047857),
                      visualDensity: VisualDensity.compact,
                    ),
                    onPressed: () => _triggerScheduleNow(context, provider, sch),
                    icon: const Icon(Icons.play_circle_outline, size: 16),
                    label: const Text(
                      'Tưới ngay',
                      style: TextStyle(fontSize: 11.5),
                    ),
                  ),
                TextButton.icon(
                  key: Key('edit_schedule_${sch.scheduleId}'),
                  style: TextButton.styleFrom(
                    foregroundColor: const Color(0xFF334155),
                    visualDensity: VisualDensity.compact,
                  ),
                  onPressed: () => _showEditScheduleDialog(context, sch),
                  icon: const Icon(Icons.edit_outlined, size: 15),
                  label: const Text('Sửa', style: TextStyle(fontSize: 11.5)),
                ),
                TextButton.icon(
                  key: Key('delete_schedule_${sch.scheduleId}'),
                  style: TextButton.styleFrom(
                    foregroundColor: const Color(0xFFDC2626),
                    visualDensity: VisualDensity.compact,
                  ),
                  onPressed: () =>
                      _confirmDeleteSchedule(context, provider, sch),
                  icon: const Icon(Icons.delete_outline, size: 15),
                  label: const Text('Xóa', style: TextStyle(fontSize: 11.5)),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}
