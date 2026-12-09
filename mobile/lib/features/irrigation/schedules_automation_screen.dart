import '../../core/services/api_service.dart';
import '../../core/utils/cron_utils.dart';
import '../../core/widgets/state_views.dart';
import '../../core/widgets/wheel_time_picker.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../core/providers/farm_provider.dart';
import '../../core/models/models.dart';
import '../../core/utils/user_error.dart';
import '../zones/actuator_labels.dart';
import 'schedule_shift_logic.dart';
import 'season_irrigation_calendar_screen.dart';
import '../zones/zone_irrigation_logic.dart' show irrigationActuators;

part 'parts/schedules_automation_screen_lists.dart';
part 'parts/schedules_automation_screen_helpers.dart';
part 'parts/schedules_automation_screen_create_rule.dart';
part 'parts/schedules_automation_screen_create_schedule.dart';

class SchedulesAutomationScreen extends StatefulWidget {
  const SchedulesAutomationScreen({super.key});

  @override
  State<SchedulesAutomationScreen> createState() =>
      _SchedulesAutomationScreenState();
}

class _SchedulesAutomationScreenState extends State<SchedulesAutomationScreen>
    with SingleTickerProviderStateMixin {
  late TabController _tabController;
  String? _selectedZoneId; // null = tất cả các Zone của trang trại
  bool _emergencyBusy = false;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 2, vsync: this);
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  bool _canConfigSchedule(FarmProvider provider) {
    // Backend API SchedulesController & AutoRulesController chỉ cho phép FarmOwner cấu hình.
    return provider.currentRole == 'OWNER';
  }

  Future<void> _confirmEmergencyStop(FarmProvider provider) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Row(
          children: [
            Icon(Icons.warning_amber_rounded, color: Color(0xFFDC2626)),
            SizedBox(width: 8),
            Expanded(
              child: Text(
                'Dừng khẩn cấp toàn bộ?',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
              ),
            ),
          ],
        ),
        content: Text(
          _selectedZoneId != null
              ? 'Hệ thống sẽ gửi lệnh NGẮT NGAY mọi rơ-le đang chạy trong Zone đang chọn.'
              : 'Hệ thống sẽ gửi lệnh NGẮT NGAY mọi rơ-le đang chạy trong trang trại.',
          style: const TextStyle(fontSize: 13),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Hủy'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: const Color(0xFFDC2626),
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('HỦY KHẨN NGAY'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    setState(() => _emergencyBusy = true);
    try {
      final res = await provider.emergencyStop(zoneId: _selectedZoneId);
      if (!mounted) return;
      showAppSnack(context, res.message, error: !res.success);
    } catch (e) {
      if (!mounted) return;
      showAppSnack(
        context,
        'Dừng khẩn cấp thất bại: ${userFacingError(e)}. Hãy ngắt nguồn thủ công.',
        error: true,
      );
    } finally {
      if (mounted) setState(() => _emergencyBusy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final provider = Provider.of<FarmProvider>(context);
    final canConfig = _canConfigSchedule(provider);
    if (_selectedZoneId != null &&
        !provider.zones.any((z) => z.zoneId == _selectedZoneId)) {
      _selectedZoneId = null;
    }

    return Scaffold(
      backgroundColor: const Color(0xFFF8FAFC),
      appBar: AppBar(
        backgroundColor: const Color(0xFF0B5E56),
        foregroundColor: Colors.white,
        elevation: 0,
        title: const Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Lập lịch & Tự động hóa',
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.bold,
                color: Colors.white,
              ),
            ),
            Text(
              'Lịch tưới định kỳ & luật nếu – thì',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 11,
                color: Color(0xFFD1FAE5),
              ),
            ),
          ],
        ),
        actions: [
          IconButton(
            tooltip: 'Làm mới',
            onPressed: provider.refreshSchedulesAndRules,
            icon: const Icon(Icons.refresh, color: Colors.white, size: 20),
          ),
          if (provider.canEmergencyStop &&
              (_selectedZoneId == null ||
                  provider.canControlZone(_selectedZoneId!)))
            IconButton(
              key: const Key('emergency_stop_btn'),
              tooltip: 'Dừng khẩn cấp',
              onPressed: _emergencyBusy
                  ? null
                  : () => _confirmEmergencyStop(provider),
              icon: _emergencyBusy
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Colors.white,
                      ),
                    )
                  : const Icon(
                      Icons.report_gmailerrorred_rounded,
                      color: Color(0xFFF87171),
                      size: 22,
                    ),
            ),
        ],
        bottom: TabBar(
          controller: _tabController,
          indicatorColor: const Color(0xFF6EE7B7),
          indicatorSize: TabBarIndicatorSize.tab,
          indicatorWeight: 3,
          dividerColor: Colors.white.withValues(alpha: 0.14),
          labelColor: Colors.white,
          unselectedLabelColor: const Color(0xFFD5E5E7),
          tabs: const [
            Tab(
              icon: Icon(Icons.flash_on, size: 18),
              text: 'Luật tự động',
            ),
            Tab(
              icon: Icon(Icons.schedule, size: 18),
              text: 'Lịch định kỳ',
            ),
          ],
        ),
      ),
      body: TabBarView(
        controller: _tabController,
        children: [
          _buildAutoRulesTab(context, provider),
          _buildSchedulesTab(context, provider),
        ],
      ),
      floatingActionButton: canConfig
          ? FloatingActionButton.extended(
              onPressed: () => _showAddDialog(context),
              backgroundColor: const Color(0xFF0B5E56),
              foregroundColor: Colors.white,
              icon: const Icon(Icons.add, size: 20),
              label: const Text(
                'Thêm Mới',
                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
              ),
            )
          : null,
    );
  }
}
