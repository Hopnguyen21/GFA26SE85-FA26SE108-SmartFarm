import '../../core/theme/app_theme.dart';
import 'package:flutter/material.dart';
import '../devices/deployment_request_send_screen.dart';
import '../support/support_requests_screen.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import '../../core/models/models.dart';
import '../../core/providers/farm_provider.dart';
import '../../core/services/api_service.dart';
import 'contract_packages_sheet.dart';

import 'zone_contract_forms.dart';
import 'zone_contract_actions.dart';
import 'zone_contract_logic.dart';
import '../../core/utils/user_error.dart';

part 'parts/contracts_depreciation_screen_contracts_tab.dart';
part 'parts/contracts_depreciation_screen_depreciations_tab.dart';
part 'parts/contracts_depreciation_screen_alerts_tab.dart';
part 'parts/contracts_depreciation_screen_actions.dart';
part 'parts/contracts_depreciation_screen_common.dart';

class ContractsDepreciationScreen extends StatefulWidget {
  final String? initialZoneId;
  final String? initialFarmId;
  final int initialTabIndex;

  /// Mở từ Zone Detail: MỌI tab (hợp đồng, khấu hao, cảnh báo hết hạn) và mọi form tạo mới chỉ dùng Zone này và không đổi sang Zone
  /// khác. Không truyền = quản lý cấp Farm (nhiều Zone).
  final ZoneModel? lockedZone;

  const ContractsDepreciationScreen({
    super.key,
    this.initialZoneId,
    this.initialFarmId,
    this.initialTabIndex = 0,
    this.lockedZone,
  });

  @override
  State<ContractsDepreciationScreen> createState() =>
      _ContractsDepreciationScreenState();
}

class _ContractsDepreciationScreenState
    extends State<ContractsDepreciationScreen>
    with SingleTickerProviderStateMixin {
  /// Cho phép code trong các file part (extension) cập nhật state.
  void _rebuild(VoidCallback fn) => setState(fn);

  late TabController _tabController;
  final currencyFormat = NumberFormat.currency(
    locale: 'vi_VN',
    symbol: '₫',
    decimalDigits: 0,
  );

  bool _isLoading = false;
  List<ZoneContractModel> _contracts = [];
  List<DeviceDepreciationModel> _depreciations = [];
  List<ExpiringContractAlertModel> _expiringAlerts = [];

  String? _selectedFarmId;
  String? _selectedZoneId;
  String _contractStatusFilter = 'ALL';
  String _depreciationStatusFilter = 'ALL';

  @override
  void initState() {
    super.initState();
    _tabController = TabController(
      length: 3,
      vsync: this,
      initialIndex: widget.initialTabIndex.clamp(0, 2),
    );
    _tabController.addListener(() {
      if (mounted) setState(() {});
    });
    _selectedFarmId = widget.lockedZone?.farmId ?? widget.initialFarmId;
    _selectedZoneId = widget.lockedZone?.zoneId ?? widget.initialZoneId;
    // Hợp đồng luôn xem THEO ZONE: không chỉ định Zone thì chọn Zone đầu tiên, đổi Zone bằng ô chọn phía trên.
    if (_selectedZoneId == null) {
      try {
        final first = context.read<FarmProvider>().allZones.firstOrNull;
        if (first != null) {
          _selectedZoneId = first.zoneId;
          _selectedFarmId ??= first.farmId;
        }
      } catch (_) {}
    }
    _loadData();
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  /// Số thứ tự lượt tải: kết quả đến muộn của Farm/Zone đã đổi thì bỏ.
  int _loadSeq = 0;

  Future<void> _loadData() async {
    final seq = ++_loadSeq;
    final farmId = _selectedFarmId;
    final zoneId = _selectedZoneId;
    setState(() => _isLoading = true);
    try {
      final contracts = await ContractApi.getZoneContracts(
        farmId: farmId,
        zoneId: zoneId,
      );
      final depreciations = await ContractApi.getDeviceDepreciations(
        farmId: farmId,
        zoneId: zoneId,
      );
      final alerts = await ContractApi.getExpiringContracts(
        farmId: farmId,
        zoneId: widget.lockedZone?.zoneId ?? zoneId,
      );
      // Ngữ cảnh Zone: lọc lại phía app theo zoneId để chắc chắn không lộ dữ liệu Zone khác (kể cả khi API cũ chưa hỗ trợ lọc).
      final zid = (widget.lockedZone?.zoneId ?? zoneId)?.toLowerCase();
      bool inZone(String id) => zid == null || id.toLowerCase() == zid;

      if (mounted && seq == _loadSeq) {
        setState(() {
          _contracts = [
            for (final c in contracts)
              if (inZone(c.zoneId)) c,
          ];
          _depreciations = [
            for (final d in depreciations)
              if (inZone(d.zoneId)) d,
          ];
          _expiringAlerts = [
            for (final a in alerts)
              if (inZone(a.zoneId)) a,
          ];
          _isLoading = false;
        });
      }
    } catch (e) {
      if (mounted && seq == _loadSeq) {
        setState(() => _isLoading = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Không tải được hợp đồng/khấu hao: ${userFacingError(e)}',
            ),
            backgroundColor: const Color(0xFFDC2626),
            action: SnackBarAction(
              label: 'Thử lại',
              textColor: Colors.white,
              onPressed: _loadData,
            ),
          ),
        );
      }
    }
  }

  // ─────────────────────────────────────────
  // UI Build
  // ─────────────────────────────────────────
  @override
  Widget build(BuildContext context) {
    final provider = Provider.of<FarmProvider>(context);
    final isOwner = provider.currentRole == 'OWNER';

    return Scaffold(
      backgroundColor: AppColors.farmCanvas,
      appBar: AppBar(
        backgroundColor: AppColors.farmCanvas,
        elevation: 0,
        title: const Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Hợp Đồng Zone & Khấu Hao',
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.bold,
                color: AppColors.ink,
              ),
            ),
            Text(
              'Hợp đồng Zone & khấu hao thiết bị',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 11.5, color: Color(0xFF42635A)),
            ),
          ],
        ),
        actions: [
          // Backend cho phép FarmOwner, PlatformTechnician, PlatformAdmin xem danh mục gói.
          if (isOwner || provider.currentRole == 'TECHNICIAN')
            IconButton(
              icon: const Icon(
                Icons.card_membership_outlined,
                color: AppColors.ink,
              ),
              tooltip: 'Gói Dịch Vụ Mẫu',
              onPressed: () {
                showModalBottomSheet<void>(
                  context: context,
                  isScrollControlled: true,
                  backgroundColor: Colors.transparent,
                  builder: (_) => const ContractPackagesSheet(),
                );
              },
            ),
          IconButton(
            icon: const Icon(Icons.refresh, color: AppColors.ink),
            tooltip: 'Làm mới',
            onPressed: _loadData,
          ),
        ],
        bottom: TabBar(
          controller: _tabController,
          isScrollable: true,
          tabAlignment: TabAlignment.start,
          indicatorColor: AppColors.primaryDark,
          indicatorWeight: 3,
          dividerColor: const Color(0xFFD7EFE3),
          labelColor: AppColors.ink,
          unselectedLabelColor: AppColors.textMuted,
          labelStyle: const TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.bold,
          ),
          tabs: [
            Tab(
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  const Icon(Icons.assignment_outlined, size: 16),
                  const SizedBox(width: 6),
                  Text('Hợp Đồng (${_contracts.length})'),
                ],
              ),
            ),
            Tab(
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  const Icon(Icons.trending_down, size: 16),
                  const SizedBox(width: 6),
                  Text('Khấu Hao (${_depreciations.length})'),
                ],
              ),
            ),
            Tab(
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Badge(
                    isLabelVisible: _expiringAlerts.isNotEmpty,
                    label: Text('${_expiringAlerts.length}'),
                    backgroundColor: const Color(0xFFEF4444),
                    child: const Icon(Icons.alarm, size: 16),
                  ),
                  const SizedBox(width: 6),
                  const Text('Sắp Hết Hạn'),
                ],
              ),
            ),
          ],
        ),
      ),
      body: Column(
        children: [
          if (widget.lockedZone == null) _zonePicker(provider),
          Expanded(
            child: _isLoading
                ? const Center(
                    child: CircularProgressIndicator(color: Color(0xFF10B981)),
                  )
                : TabBarView(
                    controller: _tabController,
                    children: [
                      _buildContractsTab(provider, isOwner),
                      _buildDepreciationsTab(provider, isOwner),
                      _buildExpiringAlertsTab(provider),
                    ],
                  ),
          ),
        ],
      ),
      bottomNavigationBar: switch (_buildFloatingActionButton(
        provider,
        isOwner,
      )) {
        final Widget action => SafeArea(
          minimum: const EdgeInsets.fromLTRB(16, 8, 16, 12),
          child: Align(
            heightFactor: 1,
            alignment: Alignment.centerRight,
            child: action,
          ),
        ),
        null => null,
      },
    );
  }

  static const _allZonesValue = '__ALL__';

  /// Ô chọn Zone: cho phép xem từng Zone hoặc toàn bộ trang trại (Tất cả Zone).
  Widget _zonePicker(FarmProvider provider) {
    final zones = provider.allZones;
    final hasAllOption = zones.length > 1;
    final value = _selectedZoneId == null && hasAllOption
        ? _allZonesValue
        : (zones.any((z) => z.zoneId == _selectedZoneId)
              ? _selectedZoneId
              : null);
    return Container(
      color: Colors.white,
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
      child: DropdownButtonFormField<String>(
        key: ValueKey('zone-$value'),
        initialValue: value,
        isExpanded: true,
        decoration: const InputDecoration(
          labelText: 'Khu vực (Zone)',
          prefixIcon: Icon(Icons.grid_view_outlined, size: 18),
          isDense: true,
        ),
        hint: const Text('Chưa có Zone nào'),
        items: [
          if (hasAllOption)
            DropdownMenuItem(
              value: _allZonesValue,
              child: Text(
                'Tất cả Zone (${zones.length})',
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
            ),
          for (final z in zones)
            DropdownMenuItem(
              value: z.zoneId,
              child: Text(
                z.farmName.isEmpty ? z.name : '${z.name} · ${z.farmName}',
                overflow: TextOverflow.ellipsis,
              ),
            ),
        ],
        onChanged: (id) {
          if (id == null) return;
          if (id == _allZonesValue) {
            if (_selectedZoneId == null) return;
            setState(() {
              _selectedZoneId = null;
              _selectedFarmId = provider.selectedFarmId.isNotEmpty
                  ? provider.selectedFarmId
                  : null;
            });
            _loadData();
            return;
          }
          if (id == _selectedZoneId) return;
          final z = zones.where((z) => z.zoneId == id).firstOrNull;
          if (z == null) return;
          setState(() {
            _selectedZoneId = id;
            _selectedFarmId = z.farmId;
          });
          _loadData();
        },
      ),
    );
  }

  Widget? _buildFloatingActionButton(FarmProvider provider, bool isOwner) {
    final currentTab = _tabController.index;
    final isTech = provider.currentRole == 'TECHNICIAN';
    if (currentTab == 0 && isOwner) {
      return FloatingActionButton.extended(
        backgroundColor: const Color(0xFF0B5E56),
        foregroundColor: Colors.white,
        icon: const Icon(Icons.sensors, color: Color(0xFF10B981)),
        label: const Text(
          'Triển khai thiết bị IoT',
          style: TextStyle(fontWeight: FontWeight.bold),
        ),
        onPressed: () => _showCreateContractDialog(provider),
      );
    } else if (currentTab == 1 && (isOwner || isTech)) {
      return FloatingActionButton.extended(
        backgroundColor: const Color(0xFF0B5E56),
        foregroundColor: Colors.white,
        icon: const Icon(Icons.post_add, color: Color(0xFF10B981)),
        label: const Text(
          'Thêm Hồ Sơ Khấu Hao',
          style: TextStyle(fontWeight: FontWeight.bold),
        ),
        onPressed: () => _showCreateDepreciationDialog(provider),
      );
    }
    return null;
  }

  // ─────────────────────────────────────────
  // Modals & Dialogs
  // ─────────────────────────────────────────
}
