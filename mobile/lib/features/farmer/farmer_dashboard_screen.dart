import '../../core/theme/app_theme.dart';
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../core/models/models.dart';
import '../../core/providers/farm_provider.dart';
import '../../core/services/api_service.dart';
import '../../core/utils/debouncer.dart';
import '../../core/utils/due_label.dart';
import '../../core/utils/haptics.dart';
import '../../core/utils/user_error.dart';
import '../../core/widgets/shimmer_loading.dart';
import '../../core/widgets/photo_strip.dart';
import '../../core/widgets/list_pagination_bar.dart';
import '../monitoring/monitoring_history_screen.dart';
import '../tasks/alerts_tasks_screen.dart';
import '../tasks/task_detail_screen.dart';
import '../tasks/widgets/task_result_dialog.dart';
import '../tasks/widgets/task_progress_dialog.dart';
import '../workforce/farm_invitations_screen.dart';
import '../zones/actuator_interlock.dart';
import '../zones/zone_detail_screen.dart';
import '../zones/zone_operations_screens.dart';

part 'parts/farmer_dashboard_widgets.dart';
part 'parts/farmer_dashboard_tasks.dart';
part 'parts/farmer_dashboard_zones.dart';
part 'parts/farmer_dashboard_irrigation.dart';

/// Trang chủ Nông dân: cùng bố cục và thao tác với web (`FarmerHome`):
/// hero + thời tiết + 4 chỉ số, lối tắt, cảnh báo, công việc, khu vực phụ trách, tưới thủ công BR-SAFE-01.
class FarmerDashboardScreen extends StatefulWidget {
  /// Chuyển tab của thanh điều hướng chính (1 = Cây trồng, 2 = Bản đồ GIS, 3 = Cảnh báo & Tác vụ).
  final ValueChanged<int>? onSelectTab;
  const FarmerDashboardScreen({super.key, this.onSelectTab});

  @override
  State<FarmerDashboardScreen> createState() => _FarmerDashboardScreenState();
}

enum _TaskFilter { todo, review, done, all }

const Color _kGreen = Color(0xFF047857);

class _FarmerDashboardScreenState extends State<FarmerDashboardScreen> {
  void _rebuild(VoidCallback fn) => setState(fn);

  _TaskFilter _filter = _TaskFilter.todo;
  int _taskPage = 1;
  static const int _taskPageSize = 8;
  final _zonesKey = GlobalKey();
  final _zoneSearch = TextEditingController();
  final _searchDebouncer = Debouncer(milliseconds: 300);
  String _zoneQuery = '';
  bool _heroZonesOpen = false;
  ({bool ok, String message})? _feedback;
  String? _actingTaskId;
  List<Map<String, dynamic>> _pendingInvitations = [];
  bool _loadingInvitations = false;

  @override
  void initState() {
    super.initState();
    _checkInvitations();
  }

  Future<void> _checkInvitations() async {
    try {
      final items = await AccountApi.getMyInvitations();
      if (!mounted) return;
      final pending = items.where((inv) {
        final s = '${inv['status'] ?? ''}'.toLowerCase();
        final exp = DateTime.tryParse('${inv['expiresAtUtc'] ?? ''}');
        final expired = exp != null && exp.isBefore(DateTime.now().toUtc());
        return (s == 'pending' || s.isEmpty) && !expired;
      }).toList();
      setState(() => _pendingInvitations = pending);
    } catch (_) {}
  }

  Future<void> _acceptInvitation(
    Map<String, dynamic> inv,
    FarmProvider provider,
  ) async {
    final id = '${inv['id'] ?? ''}';
    if (id.isEmpty || _loadingInvitations) return;
    setState(() => _loadingInvitations = true);
    try {
      await AccountApi.respondInvitation(id, true);
      var synced = false;
      try {
        if (await ApiService.refreshToken() && mounted) {
          await provider.fetchFromApi(force: true);
          synced = provider.syncError == null;
        }
      } catch (_) {
        // Backend đã chấp nhận lời mời; lỗi đồng bộ không đảo kết quả này.
      }
      if (!mounted) return;
      setState(
        () => _pendingInvitations.removeWhere((item) => '${item['id']}' == id),
      );
      await _checkInvitations();
      if (!mounted) return;
      AppHaptics.success();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          backgroundColor: _kGreen,
          content: Row(
            children: [
              const Icon(
                Icons.check_circle_outline_rounded,
                color: Colors.white,
                size: 18,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  synced
                      ? 'Đã tham gia trang trại "${inv['farmName'] ?? 'mới'}" thành công!'
                      : 'Đã tham gia trang trại, nhưng app chưa đồng bộ được phiên. Hãy tải lại hoặc đăng nhập lại.',
                ),
              ),
            ],
          ),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          backgroundColor: const Color(0xFFDC2626),
          content: Text('Không thể tham gia: ${userFacingError(e)}'),
        ),
      );
    } finally {
      if (mounted) setState(() => _loadingInvitations = false);
    }
  }

  Future<void> _confirmEmergencyStop(
    FarmProvider provider, {
    String? zoneId,
  }) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: const Row(
          children: [
            Icon(
              Icons.warning_amber_rounded,
              color: Color(0xFFDC2626),
              size: 26,
            ),
            SizedBox(width: 8),
            Expanded(
              child: Text(
                'Dừng Khẩn Cấp Hệ Thống',
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.bold,
                  color: Color(0xFFDC2626),
                ),
              ),
            ),
          ],
        ),
        content: const Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Lệnh dừng khẩn cấp sẽ ngay lập tức ngắt điện và tắt TOÀN BỘ máy bơm, van tưới và rơ-le trong trang trại để ngăn ngừa sự cố chập điện, vỡ đường ống hoặc ngập úng.',
              style: TextStyle(
                fontSize: 13,
                height: 1.45,
                color: Color(0xFF334155),
              ),
            ),
            SizedBox(height: 12),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(
                  Icons.warning_amber_rounded,
                  size: 17,
                  color: Color(0xFF991B1B),
                ),
                SizedBox(width: 6),
                Expanded(
                  child: Text(
                    'Bạn có chắc chắn muốn phát lệnh dừng khẩn cấp ngay bây giờ?',
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.bold,
                      color: Color(0xFF991B1B),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text(
              'Hủy bỏ',
              style: TextStyle(color: Color(0xFF64748B)),
            ),
          ),
          FilledButton.icon(
            style: FilledButton.styleFrom(
              backgroundColor: const Color(0xFFDC2626),
              foregroundColor: Colors.white,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
            onPressed: () => Navigator.pop(ctx, true),
            icon: const Icon(Icons.emergency, size: 18),
            label: const Text(
              'DỪNG KHẨN CẤP',
              style: TextStyle(fontWeight: FontWeight.bold),
            ),
          ),
        ],
      ),
    );

    if (confirmed == true && mounted) {
      AppHaptics.warning();
      try {
        final res = await provider.emergencyStop(zoneId: zoneId);
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            backgroundColor: res.success
                ? const Color(0xFFDC2626)
                : const Color(0xFF92400E),
            content: Row(
              children: [
                Icon(
                  res.success
                      ? Icons.send_rounded
                      : Icons.warning_amber_rounded,
                  color: Colors.white,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    res.message,
                    style: const TextStyle(
                      fontWeight: FontWeight.bold,
                      color: Colors.white,
                    ),
                  ),
                ),
              ],
            ),
            duration: Duration(seconds: res.success ? 4 : 10),
          ),
        );
      } catch (e) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            backgroundColor: const Color(0xFFB91C1C),
            content: Text('Không thể dừng khẩn cấp: ${userFacingError(e)}'),
          ),
        );
      }
    }
  }

  @override
  void dispose() {
    _searchDebouncer.cancel();
    _zoneSearch.dispose();
    super.dispose();
  }

  Future<void> _sync(FarmProvider provider) async {
    await Future.wait([provider.fetchFromApi(), _checkInvitations()]);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          provider.isApiConnected
              ? 'Đã đồng bộ dữ liệu mới nhất từ SmartFarm API'
              : 'Không kết nối được máy chủ, đang dùng dữ liệu lưu tạm',
        ),
        duration: const Duration(seconds: 2),
      ),
    );
  }

  void _goTab(int index) {
    final cb = widget.onSelectTab;
    if (cb != null) {
      cb(index);
    } else {
      _openAlertsTasks(index == 3 ? 1 : 0);
    }
  }

  void _openAlertsTasks(int tab) => Navigator.push(
    context,
    MaterialPageRoute(builder: (_) => AlertsTasksScreen(initialTab: tab)),
  );

  @override
  Widget build(BuildContext context) {
    final provider = Provider.of<FarmProvider>(context);
    final zones = provider.assignedZonesForCurrentFarmer;
    final tasks = _sortedTasks(provider.tasks);
    final todo = tasks.where((t) => _matches(_TaskFilter.todo, t)).toList();
    final review = tasks.where((t) => _matches(_TaskFilter.review, t)).toList();
    final overdue = todo.where(_isOverdue).length;
    final openAlerts = provider.alerts
        .where((a) => a.isOpen && !a.isAcknowledged)
        .toList();
    final shown = tasks.where((t) => _matches(_filter, t)).toList();
    // Theo phần việc của chính Nông dân, không theo trạng thái gộp của công việc.
    final pendingTasks = tasks.where((t) => _myStatus(t) == 'Pending').toList();

    return Scaffold(
      backgroundColor: AppColors.farmCanvas,
      body: provider.isLoadingApi && zones.isEmpty && tasks.isEmpty
          ? ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: EdgeInsets.fromLTRB(
                14,
                MediaQuery.of(context).padding.top + 12,
                14,
                36,
              ),
              children: const [
                ShimmerCardSkeleton(height: 160),
                SizedBox(height: 14),
                ShimmerCardSkeleton(height: 100),
                SizedBox(height: 14),
                ShimmerCardSkeleton(height: 220),
              ],
            )
          : RefreshIndicator(
              onRefresh: () =>
                  Future.wait([provider.fetchFromApi(), _checkInvitations()]),
              child: ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: EdgeInsets.fromLTRB(
                  14,
                  MediaQuery.of(context).padding.top + 12,
                  14,
                  80,
                ),
                children: [
                  _buildHero(
                    provider,
                    zones,
                    zones.length,
                    todo.length,
                    overdue,
                    review.length,
                    openAlerts.length,
                  ),
                  if (_pendingInvitations.isNotEmpty) ...[
                    const SizedBox(height: 14),
                    _buildInvitationBanner(provider, _pendingInvitations),
                  ],
                  const SizedBox(height: 14),
                  _buildQuickActions(
                    provider,
                    zones,
                    todo.length,
                    openAlerts.length,
                  ),
                  if (openAlerts.isNotEmpty) ...[
                    const SizedBox(height: 14),
                    _buildAlertBanner(openAlerts, {
                      for (final z in zones) z.zoneId.toLowerCase(): z.name,
                    }),
                  ],
                  if (pendingTasks.isNotEmpty) ...[
                    const SizedBox(height: 14),
                    _buildNewTaskAlertBanner(provider, pendingTasks),
                  ],
                  if (_feedback != null) ...[
                    const SizedBox(height: 14),
                    _buildFeedback(),
                  ],
                  const SizedBox(height: 14),
                  _buildTaskManager(
                    provider,
                    tasks,
                    todo.length,
                    review.length,
                    shown,
                  ),
                  const SizedBox(height: 14),
                  _buildZonesSection(provider, zones, openAlerts),
                ],
              ),
            ),
    );
  }
}
