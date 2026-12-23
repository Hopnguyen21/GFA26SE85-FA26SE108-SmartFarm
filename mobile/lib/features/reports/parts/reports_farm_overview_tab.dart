import 'dart:async';
import 'package:flutter/material.dart';
import '../../../core/providers/farm_provider.dart';

/// Tab 0: Tổng quan Trang trại (KPIs vận hành, Tiến độ công việc).
class ReportsFarmOverviewTab extends StatefulWidget {
  final FarmProvider farmProvider;
  final Map<String, dynamic>? overview;
  final Map<String, dynamic>? water;
  final Map<String, dynamic>? power;
  final Map<String, dynamic>? tasks;
  final Map<String, dynamic>? inventory;
  final int days;
  final ValueChanged<int> onDaysChanged;
  final ValueChanged<String> onFarmSelected;
  final FutureOr<void> Function() onRefresh;

  const ReportsFarmOverviewTab({
    super.key,
    required this.farmProvider,
    required this.overview,
    required this.water,
    required this.power,
    required this.tasks,
    this.inventory,
    required this.days,
    required this.onDaysChanged,
    required this.onFarmSelected,
    required this.onRefresh,
  });

  @override
  State<ReportsFarmOverviewTab> createState() => _ReportsFarmOverviewTabState();
}

class _ReportsFarmOverviewTabState extends State<ReportsFarmOverviewTab> {
  @override
  Widget build(BuildContext context) {
    final o = widget.overview;

    final taskTotal = (widget.tasks?['total'] as num?)?.toInt() ?? 0;
    final taskApproved = (widget.tasks?['approved'] as num?)?.toInt() ?? 0;
    final taskOverdue = (widget.tasks?['overdue'] as num?)?.toInt() ?? 0;
    final taskCompletion =
        (widget.tasks?['completionRatePercent'] as num?)?.toDouble() ?? 0.0;
    final assignees = (widget.tasks?['byAssignee'] as List?) ?? const [];

    final selectedFarmValue = widget.farmProvider.farms
            .any((f) => f.farmId == widget.farmProvider.selectedFarmId)
        ? widget.farmProvider.selectedFarmId
        : null;

    return RefreshIndicator(
      onRefresh: () async => await widget.onRefresh(),
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        children: [
          // ─── Farm Selector (nếu Owner có nhiều hơn 1 trang trại) ──────
          if (widget.farmProvider.farms.length > 1) ...[
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: const Color(0xFFE2E8F0)),
                boxShadow: const [
                  BoxShadow(
                    color: Color(0x04000000),
                    blurRadius: 6,
                    offset: Offset(0, 2),
                  ),
                ],
              ),
              child: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(6),
                    decoration: BoxDecoration(
                      color: const Color(0xFF047857).withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: const Icon(
                      Icons.corporate_fare_rounded,
                      color: Color(0xFF047857),
                      size: 18,
                    ),
                  ),
                  const SizedBox(width: 10),
                  const Text(
                    'Trang trại:',
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: Color(0xFF475569),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: DropdownButtonHideUnderline(
                      child: DropdownButton<String>(
                        value: selectedFarmValue,
                        isExpanded: true,
                        icon: const Icon(
                          Icons.arrow_drop_down_rounded,
                          color: Color(0xFF64748B),
                        ),
                        items: widget.farmProvider.farms.map((f) {
                          return DropdownMenuItem<String>(
                            value: f.farmId,
                            child: Text(
                              f.name,
                              style: const TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.bold,
                                color: Color(0xFF0F172A),
                              ),
                              overflow: TextOverflow.ellipsis,
                            ),
                          );
                        }).toList(),
                        onChanged: (id) {
                          if (id != null &&
                              id != widget.farmProvider.selectedFarmId) {
                            widget.onFarmSelected(id);
                          }
                        },
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
          ],

          // ─── Time Range Selector ──────────────────────────────────────
          Container(
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(20),
              boxShadow: const [
                BoxShadow(
                  color: Color(0x04000000),
                  blurRadius: 4,
                  offset: Offset(0, 1),
                ),
              ],
            ),
            child: SegmentedButton<int>(
              style: ButtonStyle(
                backgroundColor: WidgetStateProperty.resolveWith<Color>((
                  states,
                ) {
                  if (states.contains(WidgetState.selected)) {
                    return const Color(0xFF047857);
                  }
                  return Colors.transparent;
                }),
                foregroundColor: WidgetStateProperty.resolveWith<Color>((
                  states,
                ) {
                  if (states.contains(WidgetState.selected)) {
                    return Colors.white;
                  }
                  return const Color(0xFF475569);
                }),
                textStyle: WidgetStateProperty.all(
                  const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
                ),
                side: WidgetStateProperty.all(
                  const BorderSide(color: Color(0xFFE2E8F0)),
                ),
                shape: WidgetStateProperty.all(
                  RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16),
                  ),
                ),
              ),
              segments: const [
                ButtonSegment(value: 7, label: Text('7 ngày qua')),
                ButtonSegment(value: 30, label: Text('30 ngày qua')),
                ButtonSegment(value: 90, label: Text('90 ngày qua')),
              ],
              selected: {widget.days},
              onSelectionChanged: (s) => widget.onDaysChanged(s.first),
            ),
          ),
          const SizedBox(height: 16),

          // ─── KPI Vận hành cốt lõi ──────────────────────────────────────
          if (o != null) ...[
            Row(
              children: [
                Expanded(
                  child: _kpiCard(
                    title: 'Phân khu canh tác',
                    value: '${o['zoneCount'] ?? 0} Zone',
                    subtitle: 'Trong ${o['fieldCount'] ?? 0} Khu đất',
                    icon: Icons.grid_view_rounded,
                    color: const Color(0xFF047857),
                    bgTint: const Color(0xFFECFDF5),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: _kpiCard(
                    title: 'Vụ đang hoạt động',
                    value: '${o['activeSeasonCount'] ?? 0} Vụ',
                    subtitle: 'Đang theo dõi vi khí hậu',
                    icon: Icons.eco_rounded,
                    color: const Color(0xFF15803D),
                    bgTint: const Color(0xFFF0FDF4),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: _kpiCard(
                    title: 'Thiết bị trực tuyến',
                    value: '${o['onlineDeviceCount'] ?? 0} Node/GW',
                    subtitle: 'Hoạt động bình thường',
                    icon: Icons.router_rounded,
                    color: const Color(0xFF0284C7),
                    bgTint: const Color(0xFFF0F9FF),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: _kpiCard(
                    title: 'Cảnh báo 7 ngày',
                    value: '${o['alertsLast7Days'] ?? 0}',
                    subtitle: '${o['openAlertCount'] ?? 0} cảnh báo đang mở',
                    icon: Icons.warning_amber_rounded,
                    color: ((o['openAlertCount'] as num?) ?? 0) > 0
                        ? const Color(0xFFDC2626)
                        : const Color(0xFF64748B),
                    bgTint: ((o['openAlertCount'] as num?) ?? 0) > 0
                        ? const Color(0xFFFEF2F2)
                        : const Color(0xFFF8FAFC),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            _kpiCard(
              title: 'Công việc mở',
              value: '${o['openTaskCount'] ?? 0} việc',
              subtitle: 'Cần nhân công thực hiện',
              icon: Icons.assignment_outlined,
              color: const Color(0xFFD97706),
              bgTint: const Color(0xFFFFFBEB),
            ),
            const SizedBox(height: 16),
          ],

          // ─── Tiến độ Công việc & Nhân công thực địa ────────────────────
          _sectionCard(
            title: 'Tiến độ Công việc & Nhân công (${widget.days} ngày qua)',
            icon: Icons.assignment_turned_in_rounded,
            iconColor: const Color(0xFF2563EB),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Expanded(
                      child: Text(
                        'Tỷ lệ hoàn thành: ${taskCompletion.toStringAsFixed(0)}%',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.bold,
                          color: Color(0xFF0F172A),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      '$taskApproved / $taskTotal công việc',
                      style: const TextStyle(
                        fontSize: 12,
                        color: Color(0xFF64748B),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: LinearProgressIndicator(
                    // Cùng số với nhãn % (backend không tính việc đã hủy).
                    value: (taskCompletion / 100).clamp(0, 1).toDouble(),
                    minHeight: 10,
                    backgroundColor: const Color(0xFFE2E8F0),
                    valueColor: const AlwaysStoppedAnimation<Color>(
                      Color(0xFF2563EB),
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    _taskBadge(
                      'Đã duyệt: $taskApproved',
                      const Color(0xFF047857),
                    ),
                    _taskBadge(
                      'Quá hạn: $taskOverdue',
                      const Color(0xFFDC2626),
                    ),
                    _taskBadge(
                      'Thất bại: ${(widget.tasks?['failed'] as num?) ?? 0}',
                      const Color(0xFF64748B),
                    ),
                  ],
                ),
                if (assignees.isNotEmpty) ...[
                  const SizedBox(height: 14),
                  const Divider(height: 1, color: Color(0xFFF1F5F9)),
                  const SizedBox(height: 10),
                  const Text(
                    'Phân công theo nông dân:',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.bold,
                      color: Color(0xFF475569),
                    ),
                  ),
                  const SizedBox(height: 8),
                  for (final a in assignees) ...[
                    if (a is Map)
                      Container(
                        margin: const EdgeInsets.symmetric(vertical: 4),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 8,
                        ),
                        decoration: BoxDecoration(
                          color: const Color(0xFFF8FAFC),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: const Color(0xFFF1F5F9)),
                        ),
                        child: Row(
                          children: [
                            CircleAvatar(
                              radius: 14,
                              backgroundColor: const Color(
                                0xFF047857,
                              ).withValues(alpha: 0.12),
                              child: Text(
                                _farmerInitials('${a['farmerName'] ?? 'ND'}'),
                                style: const TextStyle(
                                  fontSize: 10,
                                  fontWeight: FontWeight.bold,
                                  color: Color(0xFF047857),
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                '${a['farmerName'] ?? 'Nông dân'}',
                                style: const TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w600,
                                  color: Color(0xFF1E293B),
                                ),
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            const SizedBox(width: 8),
                            Flexible(
                              child: Text(
                                'Xong: ${a['approved'] ?? 0} · Làm: ${a['inProgress'] ?? 0} · Trễ: ${a['overdue'] ?? 0}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w500,
                                  color: Color(0xFF64748B),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                  ],
                ],
              ],
            ),
          ),
          const SizedBox(height: 24),
        ],
      ),
    );
  }

  String _farmerInitials(String name) {
    final parts = name.trim().split(RegExp(r'\s+'));
    if (parts.isEmpty || parts[0].isEmpty) return 'ND';
    if (parts.length == 1) return parts[0].substring(0, 1).toUpperCase();
    return '${parts[0].substring(0, 1)}${parts.last.substring(0, 1)}'
        .toUpperCase();
  }

  Widget _kpiCard({
    required String title,
    required String value,
    required String subtitle,
    required IconData icon,
    required Color color,
    required Color bgTint,
  }) {
    return Container(
      padding: const EdgeInsets.all(13),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: color.withValues(alpha: 0.2)),
        boxShadow: [
          BoxShadow(
            color: color.withValues(alpha: 0.05),
            blurRadius: 8,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(6),
                decoration: BoxDecoration(
                  color: bgTint,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Icon(icon, size: 16, color: color),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  title,
                  style: const TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: Color(0xFF64748B),
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            value,
            style: TextStyle(
              fontWeight: FontWeight.w900,
              fontSize: 16.5,
              color: color,
              letterSpacing: -0.2,
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          const SizedBox(height: 2),
          Text(
            subtitle,
            style: const TextStyle(fontSize: 10.5, color: Color(0xFF64748B)),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ],
      ),
    );
  }

  Widget _sectionCard({
    required String title,
    required IconData icon,
    required Color iconColor,
    required Widget child,
  }) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: const Color(0xFFE2E8F0)),
        boxShadow: const [
          BoxShadow(
            color: Color(0x04000000),
            blurRadius: 8,
            offset: Offset(0, 2),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(6),
                decoration: BoxDecoration(
                  color: iconColor.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Icon(icon, size: 18, color: iconColor),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  title,
                  style: const TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 13.5,
                    color: Color(0xFF0F172A),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          child,
        ],
      ),
    );
  }

  Widget _taskBadge(String text, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: color.withValues(alpha: 0.2)),
      ),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w700,
          color: color,
        ),
      ),
    );
  }
}
