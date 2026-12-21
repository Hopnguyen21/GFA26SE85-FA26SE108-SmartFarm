import '../../core/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'widgets/task_actions.dart';
import 'widgets/task_auto_refresh.dart';
import '../../core/services/api_service.dart';
import '../../core/widgets/auto_refresh.dart';
import 'notification_navigation.dart';
import '../../core/models/models.dart';
import '../../core/widgets/paged_list.dart';
import 'package:provider/provider.dart';
import '../../core/widgets/state_views.dart';
import '../../core/providers/farm_provider.dart';
import '../ai/ai_screen.dart';
import '../alerts/zone_alert_center_screen.dart';
import '../contracts/contracts_depreciation_screen.dart';
import '../zones/zone_detail_screen.dart';
import '../../core/widgets/dispose_later.dart';
import '../../core/utils/due_label.dart';
import '../../core/utils/haptics.dart';
import '../../core/utils/task_types.dart';

part 'parts/alerts_tasks_screen_notifications_tab.dart';
part 'parts/alerts_tasks_screen_alerts_tab.dart';
part 'parts/alerts_tasks_screen_tasks_tab.dart';
part 'parts/alerts_tasks_screen_quick_assign.dart';

/// Danh sách Nhiệm vụ (giao việc nhanh, trạng thái, phân trang) dùng riêng, không kèm AppBar/TabBar của màn Thông báo.
class TasksTabView extends StatelessWidget {
  const TasksTabView({super.key});

  @override
  Widget build(BuildContext context) {
    final provider = Provider.of<FarmProvider>(context);
    return const AlertsTasksScreen()._tasksTab(context, provider).first;
  }
}

class AlertsTasksScreen extends StatelessWidget {
  /// 0 = Thông báo, 1 = Cảnh báo, 2 = Nhiệm vụ.
  final int initialTab;
  const AlertsTasksScreen({super.key, this.initialTab = 0});

  @override
  Widget build(BuildContext context) {
    final farmProvider = Provider.of<FarmProvider>(context);
    final unreadNotifs = farmProvider.unreadNotificationCount;
    final readNotifs = farmProvider.notifications.where((n) => n.isRead).length;
    final openAlerts = farmProvider.openAlertCount;

    return DefaultTabController(
      length: 3,
      initialIndex: initialTab.clamp(0, 2),
      child: Scaffold(
        backgroundColor: AppColors.farmCanvas,
        appBar: AppBar(
          backgroundColor: AppColors.farmCanvas,
          foregroundColor: AppColors.ink,
          elevation: 0,
          leading: Navigator.canPop(context)
              ? IconButton(
                  tooltip: 'Quay lại',
                  icon: const Icon(Icons.arrow_back, color: AppColors.ink),
                  onPressed: () => Navigator.pop(context),
                )
              : null,
          title: const Text(
            'Thông Báo, Cảnh Báo & Tác Vụ',
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.bold,
              color: AppColors.ink,
            ),
          ),
          actions: [
            IconButton(
              icon: Icon(
                Icons.done_all,
                color: unreadNotifs > 0
                    ? AppColors.ink
                    : AppColors.textMuted.withValues(alpha: 0.45),
              ),
              tooltip: 'Đánh dấu đọc tất cả',
              onPressed: unreadNotifs == 0
                  ? null
                  : () async {
                      final ok = await farmProvider
                          .markAllNotificationsAsRead();
                      if (context.mounted) {
                        showAppSnack(
                          context,
                          ok
                              ? 'Đã đánh dấu tất cả thông báo là đã đọc.'
                              : 'Không thể cập nhật trạng thái thông báo. Vui lòng thử lại.',
                          error: !ok,
                        );
                      }
                    },
            ),
            IconButton(
              icon: Icon(
                Icons.delete_sweep_outlined,
                color: readNotifs > 0
                    ? AppColors.ink
                    : AppColors.textMuted.withValues(alpha: 0.45),
              ),
              tooltip: 'Xóa thông báo đã đọc',
              onPressed: readNotifs == 0
                  ? null
                  : () async {
                      final confirm = await showDialog<bool>(
                        context: context,
                        builder: (ctx) => AlertDialog(
                          title: const Text(
                            'Xác nhận dọn dẹp',
                            style: TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: 16,
                            ),
                          ),
                          content: const Text(
                            'Bạn có chắc muốn xóa tất cả thông báo đã đọc không?',
                          ),
                          actions: [
                            TextButton(
                              onPressed: () => Navigator.pop(ctx, false),
                              child: const Text('Hủy'),
                            ),
                            ElevatedButton(
                              style: ElevatedButton.styleFrom(
                                backgroundColor: const Color(0xFFDC2626),
                                foregroundColor: Colors.white,
                              ),
                              onPressed: () => Navigator.pop(ctx, true),
                              child: const Text(
                                'Xóa',
                                style: TextStyle(
                                  color: Colors.white,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          ],
                        ),
                      );
                      if (confirm == true) {
                        final deleted = await farmProvider
                            .deleteAllReadNotifications();
                        if (context.mounted) {
                          showAppSnack(
                            context,
                            deleted >= 0
                                ? 'Đã dọn dẹp các thông báo đã đọc.'
                                : 'Không thể xóa thông báo đã đọc. Vui lòng thử lại.',
                            error: deleted < 0,
                          );
                        }
                      }
                    },
            ),
          ],
          bottom: TabBar(
            indicatorColor: AppColors.primaryDark,
            indicatorWeight: 3,
            dividerColor: const Color(0xFFD7EFE3),
            labelColor: AppColors.ink,
            unselectedLabelColor: AppColors.textMuted,
            labelStyle: const TextStyle(
              fontWeight: FontWeight.bold,
              fontSize: 12,
            ),
            tabs: [
              Tab(
                icon: Badge(
                  isLabelVisible: unreadNotifs > 0,
                  label: Text(
                    unreadNotifs > 99 ? '99+' : '$unreadNotifs',
                    style: const TextStyle(
                      fontSize: 11,
                      color: Colors.white,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  backgroundColor: const Color(0xFFDC2626),
                  child: const Icon(Icons.notifications_outlined, size: 18),
                ),
                text: 'Thông Báo',
              ),
              Tab(
                icon: Badge(
                  isLabelVisible: openAlerts > 0,
                  label: Text(
                    openAlerts > 99 ? '99+' : '$openAlerts',
                    style: const TextStyle(
                      fontSize: 11,
                      color: Colors.white,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  backgroundColor: const Color(0xFFDC2626),
                  child: const Icon(Icons.warning_amber_rounded, size: 18),
                ),
                text: 'Cảnh Báo',
              ),
              const Tab(
                icon: Icon(Icons.checklist, size: 18),
                text: 'Nhiệm Vụ',
              ),
            ],
          ),
        ),
        body: TabBarView(
          children: [
            ..._notificationsTab(context, farmProvider),
            ..._alertsTab(context, farmProvider),
            ..._tasksTab(context, farmProvider),
          ],
        ),
      ),
    );
  }
}
