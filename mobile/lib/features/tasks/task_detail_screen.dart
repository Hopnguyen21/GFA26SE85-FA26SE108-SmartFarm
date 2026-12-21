import '../../core/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/models/models.dart';
import '../../core/providers/farm_provider.dart';
import '../../core/utils/due_label.dart';
import '../../core/utils/task_types.dart';
import 'widgets/task_actions.dart';
import 'widgets/task_auto_refresh.dart';

/// Một công việc cùng kết quả, ảnh minh chứng và thao tác. Mở khi chạm thông báo công việc.
class TaskDetailScreen extends StatefulWidget {
  final String taskId;
  const TaskDetailScreen({super.key, required this.taskId});

  @override
  State<TaskDetailScreen> createState() => _TaskDetailScreenState();
}

class _TaskDetailScreenState extends State<TaskDetailScreen> {
  bool _loading = true;
  String? _error;
  String? _switchedToFarm;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    final result = await context.read<FarmProvider>().openTask(widget.taskId);
    if (!mounted) return;
    setState(() {
      _loading = false;
      _error = result.error;
      _switchedToFarm = result.switchedToFarm ?? _switchedToFarm;
    });
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<FarmProvider>();
    final wanted = widget.taskId.toLowerCase();
    final task = provider.tasks
        .where((t) => t.taskId.toLowerCase() == wanted)
        .firstOrNull;
    return Scaffold(
      backgroundColor: AppColors.farmCanvas,
      appBar: AppBar(
        backgroundColor: AppColors.farmCanvas,
        foregroundColor: AppColors.ink,
        title: const Text(
          'Chi tiết công việc',
          style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
        ),
      ),
      body: TaskAutoRefresh(
        child: RefreshIndicator(
          onRefresh: _load,
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.all(16),
            children: [
              if (_loading) const LinearProgressIndicator(),
              if (_switchedToFarm != null)
                _notice(
                  'Công việc thuộc trang trại "$_switchedToFarm". Ứng dụng đã chuyển sang trang trại này.',
                ),
              if (task != null) ...[
                if (_error != null && !_loading)
                  _notice('Chưa tải được dữ liệu mới: $_error'),
                _card(task, isOwner: provider.currentRole == 'OWNER'),
              ] else if (!_loading) ...[
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 32),
                  child: Text(
                    _error != null
                        ? 'Không tải được công việc: $_error'
                        : 'Không tìm thấy công việc này. Có thể công việc đã bị huỷ hoặc bạn không còn được giao.',
                    textAlign: TextAlign.center,
                  ),
                ),
                Center(
                  child: OutlinedButton.icon(
                    onPressed: _load,
                    icon: const Icon(Icons.refresh),
                    label: const Text('Thử lại'),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _notice(String text) => Container(
    margin: const EdgeInsets.only(bottom: 12),
    padding: const EdgeInsets.all(12),
    decoration: BoxDecoration(
      color: const Color(0xFFFEF3C7),
      borderRadius: BorderRadius.circular(10),
    ),
    child: Text(
      text,
      style: const TextStyle(fontSize: 13, color: Color(0xFF92400E)),
    ),
  );

  Widget _card(TaskModel task, {required bool isOwner}) {
    final titleSameAsZone =
        task.title.trim().toLowerCase() == task.zoneName.trim().toLowerCase();
    final subtitle = titleSameAsZone
        ? dueLabel(task.dueAtUtc).text
        : '${task.zoneName} · ${dueLabel(task.dueAtUtc).text}';
    final req = formatTaskRequirements(
      task.requirements,
      description: task.description,
    );

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            task.title,
            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 4),
          Text(
            subtitle,
            style: const TextStyle(fontSize: 12.5, color: Color(0xFF475569)),
          ),
          if (task.taskType != 'Other') ...[
            const SizedBox(height: 6),
            Text(
              'Loại công việc: ${farmTaskTypeLabels[task.taskType] ?? task.taskType}',
              style: const TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: Color(0xFF047857),
              ),
            ),
          ],
          const SizedBox(height: 6),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
            decoration: BoxDecoration(
              color: (task.plantingSeasonName ?? '').trim().isNotEmpty
                  ? const Color(0xFFECFDF5)
                  : const Color(0xFFF1F5F9),
              borderRadius: BorderRadius.circular(999),
              border: Border.all(
                color: (task.plantingSeasonName ?? '').trim().isNotEmpty
                    ? const Color(0xFFA7F3D0)
                    : const Color(0xFFE2E8F0),
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.eco_outlined,
                  size: 13,
                  color: (task.plantingSeasonName ?? '').trim().isNotEmpty
                      ? const Color(0xFF047857)
                      : const Color(0xFF64748B),
                ),
                const SizedBox(width: 4),
                Flexible(
                  child: Text(
                    (task.plantingSeasonName ?? '').trim().isNotEmpty
                        ? 'Mùa vụ: ${task.plantingSeasonName!.trim()}'
                        : 'Việc chung của Zone',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                      color: (task.plantingSeasonName ?? '').trim().isNotEmpty
                          ? const Color(0xFF047857)
                          : const Color(0xFF64748B),
                    ),
                  ),
                ),
              ],
            ),
          ),
          if ((task.description ?? '').isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(task.description!, style: const TextStyle(fontSize: 13)),
          ],
          if (req != null && req.isNotEmpty) ...[
            const SizedBox(height: 8),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              decoration: BoxDecoration(
                color: const Color(0xFFF8FAFC),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: const Color(0xFFE2E8F0)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Row(
                    children: [
                      Icon(
                        Icons.assignment_outlined,
                        size: 14,
                        color: Color(0xFF64748B),
                      ),
                      SizedBox(width: 5),
                      Text(
                        'Yêu cầu công việc:',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: Color(0xFF334155),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(
                    req,
                    style: const TextStyle(
                      fontSize: 12.5,
                      color: Color(0xFF475569),
                      height: 1.35,
                    ),
                  ),
                ],
              ),
            ),
          ],
          TaskActions(task: task, isOwner: isOwner),
        ],
      ),
    );
  }
}
