import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../../core/models/models.dart';
import '../../../core/providers/farm_provider.dart';
import '../../../core/services/api_service.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/task_types.dart';
import '../../../core/utils/user_error.dart';
import '../../tasks/task_detail_screen.dart';

/// Danh sách công việc thực địa gắn với một mùa vụ (`GET /api/v1/farms/{farmId}/tasks?plantingSeasonId=...`),
/// cho phép Owner xem lịch sử thực thi công việc của vụ và giao việc mới gắn đúng mùa vụ.
Future<void> showSeasonTasksSheet(
  BuildContext context, {
  required String farmId,
  required String zoneId,
  required String zoneName,
  required String seasonId,
  required String seasonName,
  required bool canCreateTask,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (_) => SeasonTasksSheet(
      farmId: farmId,
      zoneId: zoneId,
      zoneName: zoneName,
      seasonId: seasonId,
      seasonName: seasonName,
      canCreateTask: canCreateTask,
    ),
  );
}

class SeasonTasksSheet extends StatefulWidget {
  final String farmId;
  final String zoneId;
  final String zoneName;
  final String seasonId;
  final String seasonName;
  final bool canCreateTask;

  const SeasonTasksSheet({
    super.key,
    required this.farmId,
    required this.zoneId,
    required this.zoneName,
    required this.seasonId,
    required this.seasonName,
    required this.canCreateTask,
  });

  @override
  State<SeasonTasksSheet> createState() => _SeasonTasksSheetState();
}

class _SeasonTasksSheetState extends State<SeasonTasksSheet> {
  bool _loading = true;
  String? _error;
  List<TaskModel> _tasks = const [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final list = await TaskApi.getTasks(
        widget.farmId,
        plantingSeasonId: widget.seasonId,
      );
      if (!mounted) return;
      setState(() {
        _tasks = list;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = userFacingError(e);
        _loading = false;
      });
    }
  }

  Future<void> _openCreateTaskDialog() async {
    final provider = context.read<FarmProvider?>();
    final farmers =
        provider?.farmersForFarm(widget.farmId) ?? const <FarmerModel>[];
    final titleCtrl = TextEditingController();
    final descCtrl = TextEditingController();
    var due = DateTime.now().add(const Duration(days: 1));
    var taskType = 'Other';
    String? selectedFarmerId = farmers.isNotEmpty
        ? farmers.first.farmerId
        : null;
    String? formError;
    var saving = false;

    final created = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
          title: const Text(
            'Giao việc cho mùa vụ',
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
          ),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${widget.zoneName} · ${widget.seasonName}',
                  style: const TextStyle(
                    fontSize: 12,
                    color: AppColors.primaryDark,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: titleCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Tên công việc *',
                    hintText: 'Vd: Bón phân đợt 2, Làm cỏ luống 1...',
                  ),
                ),
                const SizedBox(height: 10),
                DropdownButtonFormField<String>(
                  initialValue: taskType,
                  decoration: const InputDecoration(
                    labelText: 'Loại công việc',
                  ),
                  items: [
                    for (final e in farmTaskTypeLabels.entries)
                      DropdownMenuItem(value: e.key, child: Text(e.value)),
                  ],
                  onChanged: saving
                      ? null
                      : (v) => setDialogState(() => taskType = v ?? 'Other'),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: descCtrl,
                  maxLines: 2,
                  decoration: const InputDecoration(
                    labelText: 'Mô tả chi tiết',
                  ),
                ),
                if (farmers.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  DropdownButtonFormField<String>(
                    initialValue: selectedFarmerId,
                    decoration: const InputDecoration(labelText: 'Giao cho *'),
                    items: [
                      for (final f in farmers)
                        DropdownMenuItem(
                          value: f.farmerId,
                          child: Text(f.name, overflow: TextOverflow.ellipsis),
                        ),
                    ],
                    onChanged: saving
                        ? null
                        : (v) => setDialogState(() {
                            selectedFarmerId = v;
                            formError = null;
                          }),
                  ),
                ] else ...[
                  const SizedBox(height: 10),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: AppColors.warningSoft,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: const Text(
                      'Trang trại chưa có nhân công nào để giao việc.',
                      style: TextStyle(
                        fontSize: 12,
                        color: Color(0xFF92400E),
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
                if (formError != null) ...[
                  const SizedBox(height: 10),
                  Text(
                    formError!,
                    style: const TextStyle(
                      fontSize: 12,
                      color: AppColors.danger,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
                const SizedBox(height: 10),
                OutlinedButton.icon(
                  onPressed: saving
                      ? null
                      : () async {
                          final picked = await showDatePicker(
                            context: ctx,
                            initialDate: due,
                            firstDate: DateTime.now(),
                            lastDate: DateTime.now().add(
                              const Duration(days: 365),
                            ),
                          );
                          if (picked != null) {
                            setDialogState(() {
                              due = DateTime(
                                picked.year,
                                picked.month,
                                picked.day,
                                17,
                                0,
                              );
                            });
                          }
                        },
                  icon: const Icon(Icons.event_outlined, size: 16),
                  label: Text(
                    'Hạn: ${due.day.toString().padLeft(2, '0')}/${due.month.toString().padLeft(2, '0')}/${due.year}',
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: saving ? null : () => Navigator.pop(ctx, false),
              child: const Text('Hủy'),
            ),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: AppColors.ink,
                minimumSize: const Size(0, 44),
              ),
              onPressed: saving || farmers.isEmpty
                  ? null
                  : () async {
                      final title = titleCtrl.text.trim();
                      if (title.isEmpty) {
                        setDialogState(
                          () => formError = 'Vui lòng nhập tên công việc.',
                        );
                        return;
                      }
                      if (selectedFarmerId == null ||
                          selectedFarmerId!.isEmpty) {
                        setDialogState(
                          () =>
                              formError = 'Vui lòng chọn nhân công nhận việc.',
                        );
                        return;
                      }
                      setDialogState(() {
                        saving = true;
                        formError = null;
                      });
                      try {
                        await TaskApi.createTask(widget.farmId, {
                          'zoneId': widget.zoneId,
                          'plantingSeasonId': widget.seasonId,
                          'title': title,
                          'taskType': taskType,
                          if (descCtrl.text.trim().isNotEmpty)
                            'description': descCtrl.text.trim(),
                          'dueAtUtc': due.toUtc().toIso8601String(),
                          'farmerIds': [selectedFarmerId],
                        });
                        if (ctx.mounted) Navigator.pop(ctx, true);
                      } catch (e) {
                        if (ctx.mounted) {
                          setDialogState(() {
                            saving = false;
                            formError = userFacingError(e);
                          });
                        }
                      }
                    },
              child: Text(saving ? 'Đang lưu...' : 'Giao việc'),
            ),
          ],
        ),
      ),
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      titleCtrl.dispose();
      descCtrl.dispose();
    });
    if (created == true && mounted) {
      await _load();
      provider?.fetchFromApi();
    }
  }

  ({String label, Color bg, Color fg}) _statusBadge(String status) =>
      switch (status) {
        'Approved' => (
          label: 'Đã duyệt',
          bg: AppColors.primarySoft,
          fg: AppColors.primaryDark,
        ),
        'CompletedPendingReview' => (
          label: 'Chờ duyệt',
          bg: AppColors.warningSoft,
          fg: const Color(0xFF92400E),
        ),
        'InProgress' || 'Accepted' => (
          label: 'Đang làm',
          bg: AppColors.infoSoft,
          fg: AppColors.info,
        ),
        'Overdue' => (
          label: 'Quá hạn',
          bg: AppColors.dangerSoft,
          fg: AppColors.danger,
        ),
        'Declined' => (
          label: 'Từ chối',
          bg: AppColors.dangerSoft,
          fg: AppColors.danger,
        ),
        'Cancelled' || 'Failed' => (
          label: status == 'Cancelled' ? 'Đã hủy' : 'Thất bại',
          bg: AppColors.dangerSoft,
          fg: AppColors.danger,
        ),
        _ => (
          label: 'Chờ nhận',
          bg: AppColors.surfaceAlt,
          fg: AppColors.textMuted,
        ),
      };

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: const BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      child: SafeArea(
        top: false,
        child: SizedBox(
          height: MediaQuery.sizeOf(context).height * 0.76,
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.only(top: 10, bottom: 6),
                child: Container(
                  width: 38,
                  height: 4,
                  decoration: BoxDecoration(
                    color: AppColors.borderStrong,
                    borderRadius: BorderRadius.circular(999),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 12, 10),
                child: Row(
                  children: [
                    Container(
                      width: 40,
                      height: 40,
                      decoration: BoxDecoration(
                        color: AppColors.infoSoft,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: const Icon(
                        Icons.assignment_outlined,
                        color: AppColors.info,
                        size: 20,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Công việc · ${widget.seasonName}',
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 15.5,
                              fontWeight: FontWeight.w800,
                              color: AppColors.text,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            widget.zoneName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 12,
                              color: AppColors.textMuted,
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (widget.canCreateTask)
                      FilledButton.icon(
                        onPressed: _openCreateTaskDialog,
                        icon: const Icon(Icons.add_rounded, size: 18),
                        label: const Text('Giao việc'),
                        style: FilledButton.styleFrom(
                          backgroundColor: AppColors.ink,
                          minimumSize: const Size(0, 44),
                          padding: const EdgeInsets.symmetric(horizontal: 12),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              const Divider(height: 1, color: AppColors.border),
              Expanded(
                child: _loading
                    ? const Center(
                        child: CircularProgressIndicator(
                          color: AppColors.primaryDark,
                        ),
                      )
                    : _error != null
                    ? Padding(
                        padding: const EdgeInsets.all(20),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              _error!,
                              textAlign: TextAlign.center,
                              style: const TextStyle(color: AppColors.danger),
                            ),
                            const SizedBox(height: 10),
                            OutlinedButton(
                              onPressed: _load,
                              child: const Text('Thử lại'),
                            ),
                          ],
                        ),
                      )
                    : _tasks.isEmpty
                    ? const Padding(
                        padding: EdgeInsets.fromLTRB(24, 32, 24, 28),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.assignment_turned_in_outlined,
                              size: 36,
                              color: AppColors.textFaint,
                            ),
                            SizedBox(height: 10),
                            Text(
                              'Mùa vụ này chưa có công việc thực địa nào.',
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w700,
                                color: AppColors.text,
                              ),
                            ),
                          ],
                        ),
                      )
                    : ListView.separated(
                        padding: const EdgeInsets.fromLTRB(16, 12, 16, 18),
                        itemCount: _tasks.length,
                        separatorBuilder: (_, _) => const SizedBox(height: 10),
                        itemBuilder: (_, index) {
                          final t = _tasks[index];
                          final badge = _statusBadge(t.status);
                          return Material(
                            color: AppColors.surfaceMuted,
                            borderRadius: BorderRadius.circular(12),
                            child: InkWell(
                              borderRadius: BorderRadius.circular(12),
                              onTap: t.taskId.isEmpty
                                  ? null
                                  : () async {
                                      await Navigator.of(context).push(
                                        MaterialPageRoute(
                                          builder: (_) => TaskDetailScreen(
                                            taskId: t.taskId,
                                          ),
                                        ),
                                      );
                                      if (mounted) await _load();
                                    },
                              child: Container(
                                padding: const EdgeInsets.all(12),
                                decoration: BoxDecoration(
                                  borderRadius: BorderRadius.circular(12),
                                  border: Border.all(color: AppColors.border),
                                ),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Expanded(
                                          child: Text(
                                            t.title,
                                            style: const TextStyle(
                                              fontSize: 13.5,
                                              fontWeight: FontWeight.w700,
                                              color: AppColors.text,
                                            ),
                                          ),
                                        ),
                                        const SizedBox(width: 8),
                                        Container(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 8,
                                            vertical: 3,
                                          ),
                                          decoration: BoxDecoration(
                                            color: badge.bg,
                                            borderRadius: BorderRadius.circular(
                                              999,
                                            ),
                                          ),
                                          child: Text(
                                            badge.label,
                                            style: TextStyle(
                                              fontSize: 11,
                                              fontWeight: FontWeight.w700,
                                              color: badge.fg,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: 6),
                                    if (t.taskType != 'Other') ...[
                                      Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 7,
                                          vertical: 2,
                                        ),
                                        decoration: BoxDecoration(
                                          color: AppColors.primarySoft,
                                          borderRadius: BorderRadius.circular(
                                            999,
                                          ),
                                        ),
                                        child: Text(
                                          farmTaskTypeLabels[t.taskType] ??
                                              t.taskType,
                                          style: const TextStyle(
                                            fontSize: 11,
                                            fontWeight: FontWeight.w600,
                                            color: AppColors.primaryDark,
                                          ),
                                        ),
                                      ),
                                      const SizedBox(height: 6),
                                    ],
                                    Row(
                                      children: [
                                        Expanded(
                                          child: Wrap(
                                            spacing: 12,
                                            runSpacing: 4,
                                            children: [
                                              if (t.assignedFarmerName !=
                                                      null &&
                                                  t
                                                      .assignedFarmerName!
                                                      .isNotEmpty)
                                                Text(
                                                  'Người nhận: ${t.assignedFarmerName}',
                                                  style: const TextStyle(
                                                    fontSize: 12,
                                                    color: AppColors.textMuted,
                                                  ),
                                                ),
                                              Text(
                                                'Hạn: ${t.dueDate}',
                                                style: const TextStyle(
                                                  fontSize: 12,
                                                  color: AppColors.textMuted,
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                        const Icon(
                                          Icons.chevron_right_rounded,
                                          size: 18,
                                          color: AppColors.textFaint,
                                        ),
                                      ],
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          );
                        },
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
