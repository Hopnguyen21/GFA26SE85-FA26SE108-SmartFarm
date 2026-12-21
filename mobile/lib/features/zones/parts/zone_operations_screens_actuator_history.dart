part of '../zone_operations_screens.dart';

// ═══════════════════════════════════════════════════════════════════════════
// 1. Lịch sử điều khiển thiết bị chấp hành
// ═══════════════════════════════════════════════════════════════════════════
class ActuatorHistoryScreen extends StatelessWidget {
  final ZoneModel zone;
  const ActuatorHistoryScreen({super.key, required this.zone});

  static const _statusVi = {
    'Pending': ('Chờ gửi', Color(0xFFD97706)),
    'Sent': ('Đã gửi', Color(0xFF0284C7)),
    'Acknowledged': ('Thiết bị đã nhận', _green),
    'Failed': ('Thất bại', _red),
    'TimedOut': ('Quá thời gian', _red),
    'Cancelled': ('Đã hủy', _muted),
  };
  static const _sourceVi = {
    'Manual': 'Thủ công',
    'Schedule': 'Lịch',
    'AutoRule': 'Luật tự động',
    'AI_APPROVED': 'AI (đã duyệt)',
  };

  @override
  Widget build(BuildContext context) {
    final provider = context.read<FarmProvider>();
    final names = {
      for (final a in provider.actuators.where(
        (a) => a.zoneId.toLowerCase() == zone.zoneId.toLowerCase(),
      ))
        a.actuatorId.toLowerCase(): a.name,
    };
    return Scaffold(
      backgroundColor: AppColors.farmCanvas,
      appBar: AppBar(
        title: Text(
          'Lịch sử điều khiển · ${zone.name}',
          style: const TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.bold,
            color: AppColors.ink,
          ),
        ),
        backgroundColor: AppColors.farmCanvas,
        foregroundColor: AppColors.ink,
        elevation: 0,
      ),
      body: _AsyncList<List<Map<String, dynamic>>>(
        load: () => AutomationApi.getActuatorHistory(zone.zoneId),
        refreshInterval: const Duration(seconds: 10),
        builder: (context, items, _) {
          if (items.isEmpty)
            return _empty(
              'Chưa có lệnh điều khiển nào trong 7 ngày qua.',
              Icons.history,
            );
          return PagedList<Map<String, dynamic>>(
            items: sortNewestFirst(items, (c) => parseTime(c['queuedAtUtc'])),
            itemGap: 8,
            itemBuilder: (context, c) {
              final skipped =
                  c['status'] == 'Cancelled' &&
                  c['triggerSource'] == 'Schedule' &&
                  c['errorCode'] == 'SCHEDULE_SKIPPED';
              final status = skipped
                  ? ('Bỏ qua ca tưới', _muted)
                  : _statusVi['${c['status']}'] ?? ('Không xác định', _muted);
              final on = '${c['action']}' == 'TurnOn';
              final name =
                  names['${c['actuatorId']}'.toLowerCase()] ??
                  'Thiết bị chấp hành';
              final secs = (c['durationSeconds'] as num?)?.toInt() ?? 0;
              final observed = switch ('${c['observedState'] ?? ''}'
                  .trim()
                  .toLowerCase()) {
                'running' || 'on' => 'Đang chạy',
                'off' => 'Đã tắt',
                _ => null,
              };
              final rawError = '${c['errorMessage'] ?? ''}'.trim();
              final error = rawError.isNotEmpty
                  ? rawError
                  : (c['errorCode'] != null &&
                            '${c['errorCode']}'.trim().isNotEmpty
                        ? (skipped
                              ? 'Ca tưới đã bị bỏ qua trước khi gửi lệnh.'
                              : 'Thiết bị không thực thi được lệnh')
                        : null);
              return Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: const Color(0xFFE2E8F0)),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(
                      on
                          ? Icons.play_circle_outline
                          : Icons.stop_circle_outlined,
                      color: on ? _green : _red,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '${on ? 'BẬT' : 'TẮT'} · $name',
                            style: const TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: 13,
                              color: _ink,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            '${_fmtTime(c['queuedAtUtc'])} · ${_sourceVi['${c['triggerSource']}'] ?? c['triggerSource']}'
                            '${on && secs > 0 ? ' · ${(secs / 60).ceil()} phút' : ''}',
                            style: const TextStyle(fontSize: 11, color: _muted),
                          ),
                          Padding(
                            padding: const EdgeInsets.only(top: 4),
                            child: ConstrainedBox(
                              constraints: const BoxConstraints(maxWidth: 210),
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 7,
                                  vertical: 2,
                                ),
                                decoration: BoxDecoration(
                                  color:
                                      '${c['plantingSeasonName'] ?? ''}'
                                          .trim()
                                          .isNotEmpty
                                      ? const Color(0xFFECFDF5)
                                      : const Color(0xFFF1F5F9),
                                  borderRadius: BorderRadius.circular(999),
                                  border: Border.all(
                                    color:
                                        '${c['plantingSeasonName'] ?? ''}'
                                            .trim()
                                            .isNotEmpty
                                        ? const Color(0xFFA7F3D0)
                                        : const Color(0xFFE2E8F0),
                                  ),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(
                                      Icons.eco_outlined,
                                      size: 11,
                                      color:
                                          '${c['plantingSeasonName'] ?? ''}'
                                              .trim()
                                              .isNotEmpty
                                          ? const Color(0xFF047857)
                                          : const Color(0xFF64748B),
                                    ),
                                    const SizedBox(width: 3),
                                    Flexible(
                                      child: Text(
                                        '${c['plantingSeasonName'] ?? ''}'
                                                .trim()
                                                .isNotEmpty
                                            ? 'Vụ: ${'${c['plantingSeasonName'] ?? ''}'.trim()}'
                                            : 'Lệnh chung của Zone',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontSize: 10.5,
                                          fontWeight: FontWeight.w600,
                                          color:
                                              '${c['plantingSeasonName'] ?? ''}'
                                                  .trim()
                                                  .isNotEmpty
                                              ? const Color(0xFF047857)
                                              : const Color(0xFF64748B),
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                          if (observed != null)
                            Text(
                              'Phản hồi cuối: $observed',
                              style: const TextStyle(fontSize: 11, color: _ink),
                            ),
                          if (error != null)
                            Padding(
                              padding: const EdgeInsets.only(top: 4),
                              child: Text(
                                error,
                                style: TextStyle(
                                  fontSize: 11,
                                  color: skipped ? _ink : _red,
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: status.$2.withValues(alpha: 0.1),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(
                        status.$1,
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.bold,
                          color: status.$2,
                        ),
                      ),
                    ),
                  ],
                ),
              );
            },
          );
        },
      ),
    );
  }
}
