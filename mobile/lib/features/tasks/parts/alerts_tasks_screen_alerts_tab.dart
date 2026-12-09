part of '../alerts_tasks_screen.dart';

extension _AlertsTasksScreenAlertsTab on AlertsTasksScreen {
  List<Widget> _alertsTab(BuildContext context, FarmProvider farmProvider) {
    return [_AlertsTabView(farmProvider: farmProvider)];
  }
}

enum _AlertFilter { all, open, critical, acknowledged, resolved }

class _AlertsTabView extends StatefulWidget {
  final FarmProvider farmProvider;
  const _AlertsTabView({required this.farmProvider});

  @override
  State<_AlertsTabView> createState() => _AlertsTabViewState();
}

class _AlertsTabViewState extends State<_AlertsTabView> {
  _AlertFilter _filter = _AlertFilter.all;
  final Set<String> _busyIds = {};

  List<AlertModel> _applyFilter(List<AlertModel> all) {
    return switch (_filter) {
      _AlertFilter.all => all,
      _AlertFilter.open => all.where((a) => a.isOpen).toList(),
      _AlertFilter.critical =>
        all.where((a) => a.severity == 'CRITICAL').toList(),
      _AlertFilter.acknowledged =>
        all.where((a) => a.status.toLowerCase() == 'acknowledged').toList(),
      _AlertFilter.resolved => all.where((a) => a.isResolved).toList(),
    };
  }

  Future<void> _openResolveDialog(AlertModel alt) async {
    final c = TextEditingController();
    String? err;
    final action = await showDialog<String>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          title: const Text('Đóng cảnh báo', style: TextStyle(fontSize: 16)),
          content: TextField(
            key: const Key('alerts_tab_resolve_action'),
            controller: c,
            maxLength: 500,
            maxLines: 3,
            decoration: InputDecoration(
              labelText: 'Hành động đã thực hiện *',
              hintText: 'VD: Đã bật quạt thông gió và kiểm tra lại cảm biến',
              errorText: err,
              border: const OutlineInputBorder(),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Hủy'),
            ),
            FilledButton(
              onPressed: () {
                final t = c.text.trim();
                if (t.isEmpty) {
                  setLocal(() => err = 'Bắt buộc ghi hành động đã làm.');
                  return;
                }
                Navigator.pop(ctx, t);
              },
              child: const Text('Đóng cảnh báo'),
            ),
          ],
        ),
      ),
    );
    disposeControllersLater([c]);
    if (action == null || !mounted) return;
    setState(() => _busyIds.add(alt.alertId));
    final errMsg = await widget.farmProvider.resolveAlert(alt.alertId, action);
    if (!mounted) return;
    setState(() => _busyIds.remove(alt.alertId));
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          errMsg == null ? 'Đã đóng cảnh báo.' : 'Không đóng được: $errMsg',
        ),
        backgroundColor: errMsg == null
            ? const Color(0xFF047857)
            : const Color(0xFFDC2626),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final farmProvider = widget.farmProvider;
    final all = sortNewestFirst(farmProvider.alerts, (a) => a.createdAtUtc);
    final filtered = _applyFilter(all);
    final openCount = all.where((a) => a.isOpen).length;
    final critCount = all.where((a) => a.severity == 'CRITICAL').length;
    final ackCount =
        all.where((a) => a.status.toLowerCase() == 'acknowledged').length;
    final resCount = all.where((a) => a.isResolved).length;

    return AutoRefresh(
      onRefresh: () async {
        if (ApiService.isAuthenticated) {
          await farmProvider.refreshAlerts();
        }
      },
      child: RefreshIndicator(
        onRefresh: () async {
          await farmProvider.refreshAlerts();
          await farmProvider.fetchNotifications();
        },
        child: PagedList<AlertModel>(
          key: ValueKey(_filter),
          items: filtered,
          header: [
          // Banner Cảnh Báo Tài Sản & Hợp Đồng (Zone & Khấu Hao)
          if (farmProvider.currentRole == 'OWNER') ...[
            Container(
              margin: const EdgeInsets.only(bottom: 12),
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                gradient: const LinearGradient(
                  colors: [Color(0xFFFFFBEB), Color(0xFFFEF3C7)],
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                ),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(
                  color: const Color(0xFFFDE68A),
                  width: 1.2,
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(6),
                        decoration: BoxDecoration(
                          color: const Color(
                            0xFFD97706,
                          ).withValues(alpha: 0.15),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: const Icon(
                          Icons.assignment_late_outlined,
                          color: Color(0xFFD97706),
                          size: 18,
                        ),
                      ),
                      const SizedBox(width: 8),
                      const Expanded(
                        child: Text(
                          'CẢNH BÁO HỢP ĐỒNG & KHẤU HAO THIẾT BỊ',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.bold,
                            color: Color(0xFFB45309),
                            letterSpacing: 0.5,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  const Text(
                    'Hệ thống tự động theo dõi các hợp đồng của Zone sắp đến kỳ gia hạn (< 30 ngày) và thiết bị IoT chuẩn bị hết hạn trích khấu hao để lập kế hoạch thay thế.',
                    style: TextStyle(
                      fontSize: 11.5,
                      color: Color(0xFF78350F),
                      height: 1.4,
                    ),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: ElevatedButton.icon(
                          style: ElevatedButton.styleFrom(
                            backgroundColor: const Color(0xFF0B5E56),
                            foregroundColor: Colors.white,
                            padding: const EdgeInsets.symmetric(vertical: 8),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(10),
                            ),
                            elevation: 0,
                          ),
                          icon: const Icon(
                            Icons.open_in_new,
                            size: 14,
                            color: Color(0xFF10B981),
                          ),
                          label: const Text(
                            'Xem Cảnh Báo Hợp Đồng & Khấu Hao',
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          onPressed: () {
                            Navigator.push(
                              context,
                              MaterialPageRoute(
                                builder: (_) =>
                                    const ContractsDepreciationScreen(
                                      initialTabIndex: 2,
                                    ),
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
          ],
          // Thanh lọc nhanh theo trạng thái & mức độ (giống Web)
          if (all.isNotEmpty) ...[
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  _chip(_AlertFilter.all, 'Tất cả (${all.length})'),
                  _chip(_AlertFilter.open, 'Đang mở ($openCount)'),
                  _chip(_AlertFilter.critical, 'Nguy cấp ($critCount)'),
                  _chip(_AlertFilter.acknowledged, 'Đã xác nhận ($ackCount)'),
                  _chip(_AlertFilter.resolved, 'Đã xử lý ($resCount)'),
                ],
              ),
            ),
            const SizedBox(height: 10),
          ],
          if (filtered.isEmpty)
            SizedBox(
              height: 280,
              child: AppEmptyState(
                icon: farmProvider.alertsError != null && all.isEmpty
                    ? Icons.cloud_off_outlined
                    : all.isEmpty
                    ? Icons.verified_user_outlined
                    : Icons.filter_list_off_outlined,
                message: farmProvider.alertsError != null && all.isEmpty
                    ? farmProvider.alertsError!
                    : all.isEmpty
                    ? 'Không có cảnh báo nào. Hệ thống đang vận hành an toàn.'
                    : 'Không có cảnh báo nào khớp bộ lọc hiện tại.',
              ),
            ),
        ],
        itemBuilder: (context, alt) {
          final isCritical = alt.severity == 'CRITICAL';
          final isInfo = alt.severity == 'INFO';
          final targetZone = resolveZoneForAlert(
            alt: alt,
            provider: farmProvider,
          );
          final busy = _busyIds.contains(alt.alertId);
          final (statusLabel, statusColor) = alt.isResolved
              ? ('Đã xử lý', const Color(0xFF047857))
              : alt.isAcknowledged
              ? ('Đã xác nhận', const Color(0xFFD97706))
              : ('Đang mở', const Color(0xFFDC2626));

          return Container(
            margin: const EdgeInsets.only(bottom: 12),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                color: alt.isResolved
                    ? const Color(0xFFE2E8F0)
                    : isCritical
                    ? const Color(0xFFFCA5A5)
                    : isInfo
                    ? const Color(0xFFBAE6FD)
                    : const Color(0xFFFDE68A),
                width: 1.5,
              ),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.02),
                  blurRadius: 4,
                  offset: const Offset(0, 2),
                ),
              ],
            ),
            child: Material(
              color: Colors.transparent,
              child: InkWell(
                borderRadius: BorderRadius.circular(16),
                onTap: targetZone != null
                    ? () async {
                        await Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (_) => ZoneDetailScreen(zone: targetZone),
                          ),
                        );
                        if (mounted) {
                          farmProvider.refreshAlerts();
                        }
                      }
                    : null,
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Expanded(
                            child: Wrap(
                              spacing: 6,
                              runSpacing: 4,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                    vertical: 3,
                                  ),
                                  decoration: BoxDecoration(
                                    color: isCritical
                                        ? const Color(0xFFFEF2F2)
                                        : isInfo
                                        ? const Color(0xFFF0F9FF)
                                        : const Color(0xFFFFFBEB),
                                    borderRadius: BorderRadius.circular(6),
                                    border: Border.all(
                                      color: isCritical
                                          ? const Color(0xFFF87171)
                                          : isInfo
                                          ? const Color(0xFF38BDF8)
                                          : const Color(0xFFFBBF24),
                                    ),
                                  ),
                                  child: Text(
                                    isCritical
                                        ? 'NGUY CẤP'
                                        : isInfo
                                        ? 'THÔNG TIN'
                                        : 'CẢNH BÁO',
                                    style: TextStyle(
                                      fontSize: 10.5,
                                      fontWeight: FontWeight.bold,
                                      color: isCritical
                                          ? const Color(0xFFDC2626)
                                          : isInfo
                                          ? const Color(0xFF0284C7)
                                          : const Color(0xFFD97706),
                                    ),
                                  ),
                                ),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 7,
                                    vertical: 3,
                                  ),
                                  decoration: BoxDecoration(
                                    color: statusColor.withValues(alpha: 0.1),
                                    borderRadius: BorderRadius.circular(6),
                                  ),
                                  child: Text(
                                    statusLabel,
                                    style: TextStyle(
                                      fontSize: 10.5,
                                      fontWeight: FontWeight.bold,
                                      color: statusColor,
                                    ),
                                  ),
                                ),
                                if (alt.isBoundaryViolation)
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 8,
                                      vertical: 3,
                                    ),
                                    decoration: BoxDecoration(
                                      color: const Color(0xFFEFF6FF),
                                      borderRadius: BorderRadius.circular(6),
                                      border: Border.all(
                                        color: const Color(0xFF60A5FA),
                                      ),
                                    ),
                                    child: const Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Icon(
                                          Icons.location_off,
                                          size: 10,
                                          color: Color(0xFF2563EB),
                                        ),
                                        SizedBox(width: 3),
                                        Text(
                                          'RANH GIỚI GIS',
                                          style: TextStyle(
                                            fontSize: 10.5,
                                            fontWeight: FontWeight.bold,
                                            color: Color(0xFF1D4ED8),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 8),
                          Text(
                            alt.time,
                            style: const TextStyle(
                              fontSize: 11,
                              color: Color(0xFF64748B),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Text(
                        alt.title,
                        style: const TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 14,
                          color: Color(0xFF0F172A),
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        cleanTrailingZeros(alt.message),
                        style: const TextStyle(
                          fontSize: 12,
                          color: Color(0xFF475569),
                          height: 1.4,
                        ),
                      ),
                      if (alt.lastActionTaken != null &&
                          alt.lastActionTaken!.isNotEmpty) ...[
                        const SizedBox(height: 4),
                        Text(
                          'Đã xử lý: ${alt.lastActionTaken}',
                          style: const TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w600,
                            color: Color(0xFF047857),
                          ),
                        ),
                      ],
                      const SizedBox(height: 10),
                      Wrap(
                        spacing: 8,
                        runSpacing: 6,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          if (targetZone != null) ...[
                            OutlinedButton.icon(
                              style: OutlinedButton.styleFrom(
                                foregroundColor: const Color(0xFF047857),
                                side: const BorderSide(
                                  color: Color(0xFFA7F3D0),
                                ),
                                backgroundColor: const Color(0xFFECFDF5),
                                minimumSize: const Size(0, 34),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 5,
                                ),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(10),
                                ),
                              ),
                              icon: const Icon(Icons.place_outlined, size: 14),
                              label: Text(
                                'Tới khu vực: ${alt.zoneName.isNotEmpty ? alt.zoneName : targetZone.name}',
                                style: const TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                              onPressed: () async {
                                await Navigator.push(
                                  context,
                                  MaterialPageRoute(
                                    builder: (_) =>
                                        ZoneDetailScreen(zone: targetZone),
                                  ),
                                );
                                if (mounted) {
                                  farmProvider.refreshAlerts();
                                }
                              },
                            ),
                            if (farmProvider.currentRole != 'TECHNICIAN')
                              OutlinedButton.icon(
                              style: OutlinedButton.styleFrom(
                                foregroundColor: const Color(0xFF0F172A),
                                side: const BorderSide(
                                  color: Color(0xFFCBD5E1),
                                ),
                                minimumSize: const Size(0, 34),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 5,
                                ),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(10),
                                ),
                              ),
                              icon: const Icon(Icons.tune, size: 14),
                              label: const Text(
                                'Quy tắc Zone',
                                style: TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              onPressed: () async {
                                await Navigator.push(
                                  context,
                                  MaterialPageRoute(
                                    builder: (_) =>
                                        ZoneAlertCenterScreen(zone: targetZone),
                                  ),
                                );
                                if (mounted) {
                                  farmProvider.refreshAlerts();
                                }
                              },
                            ),
                            if (farmProvider.currentRole == 'OWNER')
                              OutlinedButton.icon(
                              style: OutlinedButton.styleFrom(
                                foregroundColor: const Color(0xFF047857),
                                side: const BorderSide(
                                  color: Color(0xFFD1FAE5),
                                ),
                                minimumSize: const Size(0, 34),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 5,
                                ),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(10),
                                ),
                              ),
                              icon: const Icon(
                                Icons.smart_toy_outlined,
                                size: 14,
                              ),
                              label: const Text(
                                'Chẩn đoán AI',
                                style: TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              onPressed: () {
                                Navigator.push(
                                  context,
                                  MaterialPageRoute(
                                    builder: (_) => AiAssistantScreen(
                                      initialZoneId: targetZone.zoneId,
                                    ),
                                  ),
                                );
                              },
                            ),
                          ],
                          if (farmProvider.currentRole != 'TECHNICIAN' &&
                              !alt.isAcknowledged &&
                              !alt.isResolved)
                            ElevatedButton.icon(
                              style: ElevatedButton.styleFrom(
                                backgroundColor: const Color(0xFF0B5E56),
                                foregroundColor: Colors.white,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                  vertical: 6,
                                ),
                                minimumSize: const Size(0, 34),
                              ),
                              onPressed: busy
                                  ? null
                                  : () async {
                                      setState(() => _busyIds.add(alt.alertId));
                                      final messenger = ScaffoldMessenger.of(
                                        context,
                                      );
                                      final errMsg = await farmProvider
                                          .acknowledgeAlertWithError(
                                            alt.alertId,
                                          );
                                      if (mounted) {
                                        setState(
                                          () => _busyIds.remove(alt.alertId),
                                        );
                                        messenger.showSnackBar(
                                          SnackBar(
                                            content: Text(
                                              errMsg == null
                                                  ? 'Đã xác nhận cảnh báo.'
                                                  : 'Không xác nhận được: $errMsg',
                                            ),
                                            backgroundColor: errMsg == null
                                                ? const Color(0xFF047857)
                                                : const Color(0xFFDC2626),
                                          ),
                                        );
                                      }
                                    },
                              icon: const Icon(Icons.check, size: 14),
                              label: const Text(
                                'Xác nhận đã xem',
                                style: TextStyle(fontSize: 11.5),
                              ),
                            ),
                          if (farmProvider.currentRole != 'TECHNICIAN' &&
                              !alt.isResolved)
                            FilledButton.tonalIcon(
                              style: FilledButton.styleFrom(
                                minimumSize: const Size(0, 34),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 5,
                                ),
                              ),
                              onPressed: busy
                                  ? null
                                  : () => _openResolveDialog(alt),
                              icon: const Icon(Icons.task_alt, size: 14),
                              label: const Text(
                                'Đóng cảnh báo',
                                style: TextStyle(fontSize: 11.5),
                              ),
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );
        },
      ),
      ),
    );
  }

  Widget _chip(_AlertFilter f, String label) {
    final active = _filter == f;
    return Padding(
      padding: const EdgeInsets.only(right: 6),
      child: ChoiceChip(
        key: Key('alerts_tab_filter_${f.name}'),
        label: Text(
          label,
          style: TextStyle(
            fontSize: 11.5,
            fontWeight: FontWeight.w600,
            color: active ? Colors.white : const Color(0xFF0F172A),
          ),
        ),
        selected: active,
        selectedColor: const Color(0xFF0B5E56),
        checkmarkColor: Colors.white,
        backgroundColor: Colors.white,
        side: BorderSide(
          color: active ? const Color(0xFF0B5E56) : const Color(0xFFE2E8F0),
        ),
        visualDensity: VisualDensity.compact,
        onSelected: (_) => setState(() => _filter = f),
      ),
    );
  }
}
