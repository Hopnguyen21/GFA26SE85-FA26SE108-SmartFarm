part of '../alerts_tasks_screen.dart';

enum _NotifListFilter { all, unread, alerts, tasks, other }

/// Tab Thông báo (có bộ lọc nhanh, cập nhật tự động, gạt để xoá, nút điều hướng chuyên biệt).
class NotificationsTabView extends StatefulWidget {
  const NotificationsTabView({super.key});

  @override
  State<NotificationsTabView> createState() => _NotificationsTabViewState();
}

class _NotificationsTabViewState extends State<NotificationsTabView> {
  _NotifListFilter _filter = _NotifListFilter.all;

  List<AppNotificationModel> _filterList(List<AppNotificationModel> all) {
    return switch (_filter) {
      _NotifListFilter.all => all,
      _NotifListFilter.unread => all.where((n) => !n.isRead).toList(),
      _NotifListFilter.alerts => all.where((n) => n.type == 'Alert').toList(),
      _NotifListFilter.tasks => all.where((n) => n.type == 'Task').toList(),
      _NotifListFilter.other =>
        all.where((n) => n.type != 'Alert' && n.type != 'Task').toList(),
    };
  }

  Widget _filterChip(_NotifListFilter f, String label, int count) {
    final active = _filter == f;
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(20),
        onTap: () => setState(() => _filter = f),
        child: AnimatedContainer(
          duration: reduceMotion
              ? Duration.zero
              : const Duration(milliseconds: 180),
          constraints: const BoxConstraints(minHeight: 48),
          alignment: Alignment.center,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          decoration: BoxDecoration(
            color: active ? const Color(0xFF047857) : Colors.white,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(
              color: active ? const Color(0xFF047857) : const Color(0xFFE2E8F0),
            ),
            boxShadow: active
                ? [
                    BoxShadow(
                      color: const Color(0xFF10B981).withValues(alpha: 0.25),
                      blurRadius: 4,
                      offset: const Offset(0, 2),
                    ),
                  ]
                : null,
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                label,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: active ? FontWeight.bold : FontWeight.w600,
                  color: active ? Colors.white : const Color(0xFF475569),
                ),
              ),
              if (count > 0) ...[
                const SizedBox(width: 5),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 5,
                    vertical: 1,
                  ),
                  decoration: BoxDecoration(
                    color: active
                        ? Colors.white.withValues(alpha: 0.25)
                        : const Color(0xFFF1F5F9),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    '$count',
                    style: TextStyle(
                      fontSize: 10.5,
                      fontWeight: FontWeight.bold,
                      color: active ? Colors.white : const Color(0xFF475569),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildActionPill(
    BuildContext context,
    AppNotificationModel notif,
    FarmProvider farmProvider,
  ) {
    final targetZone = resolveZoneForNotification(
      notif: notif,
      provider: farmProvider,
    );

    final dest = notificationDestination(
      type: notif.type,
      referenceId: notif.referenceId,
      role: farmProvider.currentRole,
    );

    String label;
    IconData icon;
    VoidCallback? onTap;

    if (dest == NotificationDestination.zoneDetail && targetZone != null) {
      label = 'Tới khu vực: ${targetZone.name}';
      icon = Icons.place_outlined;
      onTap = () {
        farmProvider.markNotificationAsRead(notif.notificationId);
        Navigator.push(
          context,
          MaterialPageRoute(builder: (_) => ZoneDetailScreen(zone: targetZone)),
        );
      };
    } else if (dest != NotificationDestination.none) {
      (label, icon) = switch (dest) {
        NotificationDestination.zoneDetail => (
          notif.type == 'Alert' ? 'Xem danh sách cảnh báo' : 'Xem khu vực',
          notif.type == 'Alert'
              ? Icons.warning_amber_rounded
              : Icons.place_outlined,
        ),
        NotificationDestination.task => (
          'Xem chi tiết công việc',
          Icons.assignment_outlined,
        ),
        NotificationDestination.serviceRequest ||
        NotificationDestination.ownerRequests => (
          'Xem yêu cầu dịch vụ',
          Icons.build_outlined,
        ),
        NotificationDestination.stockOut => (
          'Xem phiếu xuất kho',
          Icons.inventory_2_outlined,
        ),
        NotificationDestination.contracts => (
          'Xem hợp đồng',
          Icons.description_outlined,
        ),
        NotificationDestination.aiAssistant => (
          'Xem tư vấn AI',
          Icons.auto_awesome_outlined,
        ),
        NotificationDestination.inventory => (
          'Xem kho vật tư',
          Icons.warehouse_outlined,
        ),
        NotificationDestination.devices => (
          'Xem thiết bị IoT',
          Icons.sensors_outlined,
        ),
        NotificationDestination.none => ('', Icons.notifications_none),
      };
      onTap = () {
        farmProvider.markNotificationAsRead(notif.notificationId);
        openNotificationTarget(
          context,
          type: notif.type,
          referenceId: notif.referenceId,
          role: farmProvider.currentRole,
          zone: targetZone,
          targetUrl: notif.targetUrl,
        );
      };
    } else if (targetZone != null) {
      label = 'Tới khu vực: ${targetZone.name}';
      icon = Icons.place_outlined;
      onTap = () {
        farmProvider.markNotificationAsRead(notif.notificationId);
        Navigator.push(
          context,
          MaterialPageRoute(builder: (_) => ZoneDetailScreen(zone: targetZone)),
        );
      };
    } else {
      return const SizedBox.shrink();
    }

    return Padding(
      padding: const EdgeInsets.only(top: 6, bottom: 2),
      child: Align(
        alignment: Alignment.centerLeft,
        child: OutlinedButton.icon(
          style: OutlinedButton.styleFrom(
            foregroundColor: const Color(0xFF047857),
            side: const BorderSide(color: Color(0xFFA7F3D0)),
            backgroundColor: const Color(0xFFECFDF5),
            minimumSize: const Size(0, 32),
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(8),
            ),
          ),
          icon: Icon(icon, size: 13),
          label: Text(
            label,
            style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold),
          ),
          onPressed: onTap,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final farmProvider = context.watch<FarmProvider>();
    final allNotifs = sortNewestFirst(
      farmProvider.notifications,
      (n) => parseTime(n.createdAt),
    );
    final filtered = _filterList(allNotifs);

    final unreadCount = allNotifs.where((n) => !n.isRead).length;
    final alertCount = allNotifs.where((n) => n.type == 'Alert').length;
    final taskCount = allNotifs.where((n) => n.type == 'Task').length;
    final otherCount = allNotifs
        .where((n) => n.type != 'Alert' && n.type != 'Task')
        .length;

    return AutoRefresh(
      onRefresh: () async {
        if (ApiService.isAuthenticated) {
          await farmProvider.fetchNotifications();
        }
      },
      child: Column(
        children: [
          // Thanh bộ lọc nhanh
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            color: const Color(0xFFF8FAFC),
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  _filterChip(_NotifListFilter.all, 'Tất cả', allNotifs.length),
                  const SizedBox(width: 8),
                  _filterChip(_NotifListFilter.unread, 'Chưa đọc', unreadCount),
                  const SizedBox(width: 8),
                  _filterChip(_NotifListFilter.alerts, 'Cảnh báo', alertCount),
                  const SizedBox(width: 8),
                  _filterChip(_NotifListFilter.tasks, 'Công việc', taskCount),
                  if (otherCount > 0) ...[
                    const SizedBox(width: 8),
                    _filterChip(_NotifListFilter.other, 'Khác', otherCount),
                  ],
                ],
              ),
            ),
          ),
          const Divider(height: 1, thickness: 1, color: Color(0xFFE2E8F0)),

          // Nội dung danh sách
          Expanded(
            child: filtered.isEmpty
                ? RefreshIndicator(
                    onRefresh: farmProvider.fetchNotifications,
                    child: ListView(
                      physics: const AlwaysScrollableScrollPhysics(),
                      children: [
                        SizedBox(
                          height: 340,
                          child: AppEmptyState(
                            icon: farmProvider.notificationsError == null
                                ? Icons.notifications_off_outlined
                                : Icons.cloud_off_outlined,
                            message:
                                farmProvider.notificationsError ??
                                (_filter == _NotifListFilter.all
                                    ? 'Không có thông báo nào'
                                    : 'Không có thông báo trong mục này'),
                          ),
                        ),
                      ],
                    ),
                  )
                : RefreshIndicator(
                    onRefresh: farmProvider.fetchNotifications,
                    child: PagedList<AppNotificationModel>(
                      key: ValueKey(_filter),
                      items: filtered,
                      itemGap: 10,
                      itemBuilder: (context, notif) {
                        final sevLow = notif.severity.toLowerCase();
                        final isCritical = sevLow == 'critical';
                        final isWarning = sevLow == 'warning';
                        final isPersistentAlert =
                            notif.type == 'Alert' &&
                            (notif.referenceId?.startsWith(
                                  'auto-rule-limit:',
                                ) ??
                                false);

                        Color badgeColor = const Color(0xFF047857);
                        if (isPersistentAlert) {
                          badgeColor = const Color(0xFFB91C1C);
                        } else if (isCritical) {
                          badgeColor = const Color(0xFFB91C1C);
                        } else if (isWarning) {
                          badgeColor = const Color(0xFF92400E);
                        }

                        return Dismissible(
                          key: ValueKey(notif.notificationId),
                          direction: DismissDirection.endToStart,
                          background: Container(
                            alignment: Alignment.centerRight,
                            padding: const EdgeInsets.only(right: 20),
                            decoration: BoxDecoration(
                              color: const Color(0xFFEF4444),
                              borderRadius: BorderRadius.circular(16),
                            ),
                            child: const Row(
                              mainAxisAlignment: MainAxisAlignment.end,
                              children: [
                                Icon(
                                  Icons.delete_outline,
                                  color: Colors.white,
                                  size: 24,
                                ),
                                SizedBox(width: 6),
                                Text(
                                  'Xóa',
                                  style: TextStyle(
                                    color: Colors.white,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          onDismissed: (_) {
                            farmProvider.deleteNotification(
                              notif.notificationId,
                            );
                          },
                          child: InkWell(
                            onTap: () {
                              farmProvider.markNotificationAsRead(
                                notif.notificationId,
                              );
                              final targetZone = resolveZoneForNotification(
                                notif: notif,
                                provider: farmProvider,
                              );
                              openNotificationTarget(
                                context,
                                type: notif.type,
                                referenceId: notif.referenceId,
                                role: farmProvider.currentRole,
                                zone: targetZone,
                                targetUrl: notif.targetUrl,
                              );
                            },
                            borderRadius: BorderRadius.circular(16),
                            child: Container(
                              padding: const EdgeInsets.all(14),
                              decoration: BoxDecoration(
                                color: isPersistentAlert
                                    ? const Color(0xFFFEF2F2)
                                    : notif.isRead
                                    ? Colors.white
                                    : const Color(0xFFF0FDF4),
                                borderRadius: BorderRadius.circular(16),
                                border: Border.all(
                                  color: isPersistentAlert
                                      ? const Color(0xFFFCA5A5)
                                      : notif.isRead
                                      ? const Color(0xFFE2E8F0)
                                      : const Color(0xFF86EFAC),
                                  width: notif.isRead ? 1 : 1.5,
                                ),
                                boxShadow: [
                                  BoxShadow(
                                    color: Colors.black.withValues(alpha: 0.02),
                                    blurRadius: 4,
                                    offset: const Offset(0, 2),
                                  ),
                                ],
                              ),
                              child: Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Container(
                                    padding: const EdgeInsets.all(8),
                                    decoration: BoxDecoration(
                                      color: badgeColor.withValues(alpha: 0.12),
                                      shape: BoxShape.circle,
                                    ),
                                    child: Icon(
                                      isCritical
                                          ? Icons.error_outline
                                          : (isWarning
                                                ? Icons.warning_amber_rounded
                                                : Icons.info_outline),
                                      color: badgeColor,
                                      size: 20,
                                    ),
                                  ),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Row(
                                          mainAxisAlignment:
                                              MainAxisAlignment.spaceBetween,
                                          children: [
                                            Expanded(
                                              child: Text(
                                                notif.title,
                                                style: TextStyle(
                                                  fontWeight: notif.isRead
                                                      ? FontWeight.bold
                                                      : FontWeight.w900,
                                                  fontSize: 13,
                                                  color: const Color(
                                                    0xFF0F172A,
                                                  ),
                                                ),
                                              ),
                                            ),
                                            if (!notif.isRead)
                                              Container(
                                                width: 8,
                                                height: 8,
                                                decoration: const BoxDecoration(
                                                  color: Color(0xFF10B981),
                                                  shape: BoxShape.circle,
                                                ),
                                              ),
                                          ],
                                        ),
                                        const SizedBox(height: 4),
                                        Text(
                                          cleanTrailingZeros(notif.message),
                                          style: const TextStyle(
                                            fontSize: 12,
                                            color: Color(0xFF475569),
                                            height: 1.35,
                                          ),
                                        ),
                                        _buildActionPill(
                                          context,
                                          notif,
                                          farmProvider,
                                        ),
                                        const SizedBox(height: 6),
                                        // Wrap tránh tràn pixel trên màn hình hẹp 320/360px
                                        Wrap(
                                          alignment: WrapAlignment.spaceBetween,
                                          crossAxisAlignment:
                                              WrapCrossAlignment.center,
                                          spacing: 8,
                                          runSpacing: 4,
                                          children: [
                                            Container(
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                    horizontal: 7,
                                                    vertical: 2,
                                                  ),
                                              decoration: BoxDecoration(
                                                color: badgeColor.withValues(
                                                  alpha: 0.1,
                                                ),
                                                borderRadius:
                                                    BorderRadius.circular(5),
                                                border: Border.all(
                                                  color: badgeColor.withValues(
                                                    alpha: 0.25,
                                                  ),
                                                ),
                                              ),
                                              child: Text(
                                                isPersistentAlert
                                                    ? 'Bất thường kéo dài'
                                                    : notificationTypeLabel(
                                                        notif.type,
                                                      ),
                                                style: TextStyle(
                                                  fontSize: 10.5,
                                                  fontWeight: FontWeight.bold,
                                                  color: badgeColor,
                                                ),
                                              ),
                                            ),
                                            Text(
                                              notificationTimeLabel(
                                                notif.createdAt,
                                              ),
                                              style: const TextStyle(
                                                fontSize: 11,
                                                color: Color(0xFF64748B),
                                              ),
                                            ),
                                          ],
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}

extension _AlertsTasksScreenNotificationsTab on AlertsTasksScreen {
  List<Widget> _notificationsTab(
    BuildContext context,
    FarmProvider farmProvider,
  ) {
    return const [NotificationsTabView()];
  }
}
