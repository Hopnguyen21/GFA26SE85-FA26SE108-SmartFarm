import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_map/flutter_map.dart' show LatLngBounds;
import 'package:latlong2/latlong.dart';
import 'package:provider/provider.dart';
import '../../core/providers/farm_provider.dart';
import '../../core/models/models.dart';
import '../../core/widgets/mini_gis_map_picker.dart';
import '../../core/widgets/auto_refresh.dart';
import '../../core/widgets/zone_default_box.dart' show polygonAreaM2;
import '../../core/services/api_service.dart';
import '../../core/theme/app_theme.dart' show AppColors;
import '../ai/ai_screen.dart';
import '../support/support_requests_screen.dart';
import '../workforce/workforce_screen.dart';
// ZonePendingActionsBanner (thông báo việc đang chờ Owner) nằm trong cùng tệp trên.
import '../crops/crop_profiles_screen.dart';
import '../contracts/contracts_depreciation_screen.dart';
import '../home/widgets/zone_ai_advice_card.dart';
import 'widgets/emergency_stop_button.dart';
import 'zone_operations_screens.dart';
import 'widgets/zone_node_summary_card.dart';
import 'widgets/zone_cultivation_info_card.dart';
import 'widgets/zone_climate_panel.dart';
import 'widgets/zone_threshold_settings_modal.dart';
import 'widgets/zone_seasons_section.dart';
import 'widgets/zone_yield_card.dart';
import 'actuator_labels.dart';
import '../alerts/zone_alert_center_screen.dart';
import 'widgets/zone_workers_section.dart';
import 'widgets/zone_contracts_section.dart';
import 'widgets/zone_depreciation_section.dart';
import 'widgets/zone_support_section.dart';
import 'widgets/zone_replacement_history_section.dart';
import 'widgets/zone_profile_page.dart';
import 'widgets/zone_irrigation_page.dart';
import 'widgets/actuator_feedback.dart';
import 'honeycomb_estimate.dart';
import 'widgets/zone_iot_plan_tab.dart';
import '../reports/parts/reports_season_summary_sheet.dart';
import '../../core/utils/user_error.dart';

part 'parts/zone_detail_screen_climate.dart';
part 'parts/zone_detail_screen_devices.dart';
part 'parts/zone_detail_screen_cultivation.dart';

class ZoneDetailScreen extends StatefulWidget {
  /// Zone được mở. Màn hình LUÔN tra lại Zone theo `zoneId` trong provider (không dùng chỉ số danh sách vì provider có
  /// danh sách đầy đủ và danh sách đã lọc theo Farm/Field). [zone] chỉ dùng để biết ID và hiển thị tạm khi dữ liệu đang tải.
  final ZoneModel zone;

  const ZoneDetailScreen({super.key, required this.zone});

  @override
  State<ZoneDetailScreen> createState() => _ZoneDetailScreenState();
}

class _ZoneDetailScreenState extends State<ZoneDetailScreen>
    with SingleTickerProviderStateMixin {
  /// Cho phép code trong các file part (extension) cập nhật state.
  void _rebuild(VoidCallback fn) => setState(fn);

  late TabController _tabController;
  late final bool _showAdminTab;
  int _supportRefreshVersion = 0;

  void _refreshZoneSupport() {
    if (mounted) setState(() => _supportRefreshVersion++);
  }

  late final bool _isFarmer;
  Timer? _actuatorRefreshTimer;
  Timer? _nodeRefreshTimer;
  bool _loadingNodeMarkers = false;
  // Custom simulation items edited by owner
  List<LatLng>? _editedPolygon;
  bool _isEditingGis = false;
  bool _isSavingGis = false;
  // Node đã chấm toạ độ GIS của Zone (GET /zones/{id}/devices/map-locations), vẽ trên bản đồ vị trí.
  List<MapNodeMarker> _nodeMarkers = const [];
  int _cultivationVersion =
      0; // tăng để tải lại thẻ canh tác sau khi gắn hồ sơ/tạo vụ

  @override
  void initState() {
    super.initState();
    // Hợp đồng/Hỗ trợ kỹ thuật: backend chỉ cho Owner và Technician; Farmer không có tab này.
    // Farmer chỉ xem 3 tab: Vi khí hậu, Thiết bị, Canh tác (ẩn Triển khai IoT và Hợp đồng/Hỗ trợ).
    final role = context.read<FarmProvider>().currentRole;
    _isFarmer = role == 'FARMER';
    _showAdminTab = role == 'OWNER' || role == 'TECHNICIAN';
    // Màn hình chi tiết Khu vực luôn gọn với 3 tab vận hành hằng ngày: Vi khí hậu, Thiết bị, Canh tác.
    // Các mục hành chính ít dùng (Triển khai IoT, Hợp đồng & Hỗ trợ) đặt gọn trong menu Quản trị (⋮) trên AppBar.
    _tabController = TabController(length: 3, vsync: this);
    // Thiết bị của CHÍNH Zone đang mở (chỉ FarmOwner/Farmer có quyền đọc ControlController).
    if (role != 'TECHNICIAN') {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted)
          context.read<FarmProvider>().refreshCurrentZoneActuators(
            zoneId: widget.zone.zoneId,
          );
      });
    }
    _loadNodeMarkers();
    _nodeRefreshTimer = Timer.periodic(const Duration(seconds: 5), (_) {
      if (_tabController.index == 0 &&
          !_isEditingGis &&
          isAppOnScreen() &&
          ModalRoute.isCurrentOf(context) != false) {
        _loadNodeMarkers();
      }
    });
    // Quay lại tab Vi khí hậu thì tải lại toạ độ; sang tab Thiết bị thì đồng bộ trạng thái rơ-le tức thì & định kỳ 3s;
    // sang tab Canh tác thì đồng bộ lại thông tin Zone (giai đoạn/vụ trồng có thể vừa đổi từ Web).
    _tabController.addListener(() {
      if (_tabController.indexIsChanging) return;
      if (_tabController.index == 0) {
        _loadNodeMarkers();
      } else if (_tabController.index == 2 && mounted) {
        final p = context.read<FarmProvider>();
        if (p.isApiConnected) {
          p.fetchFromApi(force: true);
        }
        setState(() => _cultivationVersion++);
      }
      _syncDevicesTabPolling(role);
    });
  }

  void _syncDevicesTabPolling(String role) {
    _actuatorRefreshTimer?.cancel();
    _actuatorRefreshTimer = null;
    if (role == 'TECHNICIAN' || _tabController.index != 1) return;
    if (mounted) {
      context.read<FarmProvider>().refreshCurrentZoneActuators(
        zoneId: widget.zone.zoneId,
      );
    }
    _actuatorRefreshTimer = Timer.periodic(const Duration(seconds: 3), (_) {
      if (!mounted || _tabController.index != 1) return;
      context.read<FarmProvider>().refreshCurrentZoneActuators(
        zoneId: widget.zone.zoneId,
      );
    });
  }

  Future<void> _loadNodeMarkers() async {
    if (_loadingNodeMarkers) return;
    _loadingNodeMarkers = true;
    try {
      final rows = await FarmApi.getDeviceMapLocations(widget.zone.zoneId);
      final markers = [for (final r in rows) ?MapNodeMarker.fromJson(r)];
      if (mounted) setState(() => _nodeMarkers = markers);
    } catch (_) {
      // Không có quyền/không tải được: bản đồ vẫn hiện ranh giới, chỉ không có chấm node.
    } finally {
      _loadingNodeMarkers = false;
    }
  }

  @override
  void dispose() {
    _actuatorRefreshTimer?.cancel();
    _nodeRefreshTimer?.cancel();
    _tabController.dispose();
    super.dispose();
  }

  /// Tên người phụ trách theo quyền truy cập Zone (cùng nguồn với khu vực Nhân công); rỗng thì "Chưa phân công".
  String _workerNames(FarmProvider provider, ZoneModel zone) {
    final names = [
      for (final w in provider.getWorkersForZone(zone.zoneId))
        if (w.isActive) w.name,
    ];
    if (names.isNotEmpty) return names.join(', ');
    return zone.assignedWorkerName ?? 'Chưa phân công';
  }

  /// Trạng thái "không tìm thấy Zone" kèm thử tải lại (không lấy Zone khác thay thế).
  Widget _missingZoneScaffold(FarmProvider provider) {
    final err = provider.syncError;
    return Scaffold(
      backgroundColor: AppColors.farmCanvas,
      appBar: AppBar(
        backgroundColor: AppColors.farmCanvas,
        foregroundColor: AppColors.ink,
        title: Text(
          widget.zone.name,
          style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
        ),
      ),
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.search_off, size: 40, color: Color(0xFF94A3B8)),
              const SizedBox(height: 12),
              Text(
                'Không tìm thấy Zone "${widget.zone.name}" trong dữ liệu hiện tại. Zone có thể đã được lưu trữ, '
                'bạn không còn quyền truy cập, hoặc dữ liệu chưa tải được${err == null ? '' : ' ($err)'}.',
                textAlign: TextAlign.center,
                style: const TextStyle(color: Color(0xFF475569), height: 1.4),
              ),
              const SizedBox(height: 16),
              FilledButton(
                onPressed: provider.fetchFromApi,
                child: const Text('Tải lại'),
              ),
              TextButton(
                onPressed: () => Navigator.of(context).maybePop(),
                child: const Text('Quay lại'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final provider = Provider.of<FarmProvider>(context);
    // ID là định danh ổn định; không dùng index để tránh mở nhầm Zone sau khi lọc/tải lại.
    final live = provider.allZones
        .where(
          (z) => z.zoneId.toLowerCase() == widget.zone.zoneId.toLowerCase(),
        )
        .firstOrNull;
    if (live == null) {
      // Zone không còn trong dữ liệu vừa tải (bị lưu trữ/xóa, mất quyền, hoặc tải lỗi): không hiển thị Zone khác, không crash.
      if (provider.isLoadingApi) {
        return Scaffold(
          backgroundColor: AppColors.farmCanvas,
          appBar: AppBar(
            backgroundColor: AppColors.farmCanvas,
            foregroundColor: AppColors.ink,
            title: Text(
              widget.zone.name,
              style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
            ),
          ),
          body: const Center(child: CircularProgressIndicator()),
        );
      }
      return _missingZoneScaffold(provider);
    }
    final zone = live;
    final zoneActuators = provider.actuators
        .where(
          (a) =>
              a.zoneId.toLowerCase() == zone.zoneId.toLowerCase() &&
              a.status.toUpperCase() != 'DECOMMISSIONED',
        )
        .toList();
    final isOwner = provider.currentRole == 'OWNER';

    return Scaffold(
      backgroundColor: AppColors.farmCanvas,
      body: CustomScrollView(
        slivers: [
          // ─── Hero AppBar ───
          SliverAppBar(
            expandedHeight: 180,
            pinned: true,
            backgroundColor: AppColors.farmCanvas,
            foregroundColor: AppColors.ink,
            surfaceTintColor: Colors.transparent,
            systemOverlayStyle: SystemUiOverlayStyle.dark,
            title: Text(
              zone.name.split(' - ')[0],
              style: const TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.bold,
                color: AppColors.ink,
              ),
            ),
            flexibleSpace: FlexibleSpaceBar(
              background: Container(
                decoration: const BoxDecoration(
                  color: AppColors.farmCanvas,
                  image: DecorationImage(
                    image: AssetImage('assets/images/farm-header.jpg'),
                    fit: BoxFit.cover,
                    alignment: Alignment.bottomCenter,
                    colorFilter: ColorFilter.mode(
                      Color(0xDEEBFAF2),
                      BlendMode.srcOver,
                    ),
                  ),
                ),
                child: SafeArea(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 24, 16, 16),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        Container(
                          width: 48,
                          height: 48,
                          decoration: BoxDecoration(
                            color: const Color(0xFFC7F4DD),
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(color: const Color(0xFFAFDBC9)),
                            boxShadow: [
                              BoxShadow(
                                color: const Color(
                                  0xFF10B981,
                                ).withValues(alpha: 0.15),
                                blurRadius: 8,
                                offset: const Offset(0, 2),
                              ),
                            ],
                          ),
                          child: const Center(
                            child: Icon(
                              Icons.eco_rounded,
                              color: AppColors.primaryDark,
                              size: 26,
                            ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisAlignment: MainAxisAlignment.center,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                zone.name,
                                style: const TextStyle(
                                  color: AppColors.ink,
                                  fontWeight: FontWeight.w900,
                                  fontSize: 15.5,
                                  letterSpacing: -0.3,
                                ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                              const SizedBox(height: 2),
                              Row(
                                children: [
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 6,
                                      vertical: 2,
                                    ),
                                    decoration: BoxDecoration(
                                      color: const Color(0xFFDCF8E9),
                                      borderRadius: BorderRadius.circular(6),
                                      border: Border.all(
                                        color: const Color(0xFFAFDBC9),
                                        width: 0.8,
                                      ),
                                    ),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Container(
                                          width: 4.5,
                                          height: 4.5,
                                          decoration: const BoxDecoration(
                                            color: AppColors.primaryDark,
                                            shape: BoxShape.circle,
                                          ),
                                        ),
                                        const SizedBox(width: 3.5),
                                        Text(
                                          displayStageName(zone.currentStage),
                                          style: const TextStyle(
                                            color: AppColors.ink,
                                            fontSize: 11,
                                            fontWeight: FontWeight.w700,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  const SizedBox(width: 6),
                                  Expanded(
                                    child: Text(
                                      '${zone.farmName} › ${zone.fieldName} › Zone Chi tiết',
                                      style: const TextStyle(
                                        color: Color(0xFF315951),
                                        fontSize: 11,
                                        fontWeight: FontWeight.w600,
                                      ),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 2),
                              Text(
                                '${zone.areaM2.toInt()} m² • Phụ trách: ${_workerNames(provider, zone)}',
                                style: const TextStyle(
                                  color: Color(0xFF315951),
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w500,
                                ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            actions: [
              if (isOwner)
                IconButton(
                  icon: const Icon(Icons.edit_outlined),
                  tooltip: 'Sửa / lưu trữ Khu vực',
                  onPressed: () async {
                    final result = await showEditZoneSheet(context, zone);
                    if (result == null || !context.mounted) return;
                    await provider.fetchFromApi();
                    if (!context.mounted) return;
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text(
                          result == 'archived'
                              ? 'Đã lưu trữ Khu vực.'
                              : 'Đã cập nhật Khu vực.',
                        ),
                        backgroundColor: const Color(0xFF047857),
                      ),
                    );
                    if (result == 'archived') Navigator.of(context).pop();
                  },
                ),
              // Mục quản trị ít dùng (Triển khai IoT, Hợp đồng & Hỗ trợ, AI) gom gọn vào menu phụ để 3 tab chính thật thoáng.
              if (!_isFarmer)
                PopupMenuButton<String>(
                  tooltip: 'Quản trị & Tiện ích',
                  icon: const Icon(Icons.more_vert),
                  onSelected: (v) {
                    final Widget page = switch (v) {
                      'iot_plan' => Scaffold(
                        backgroundColor: AppColors.farmCanvas,
                        appBar: AppBar(
                          backgroundColor: AppColors.farmCanvas,
                          foregroundColor: AppColors.ink,
                          title: Text(
                            'Triển khai IoT · ${zone.name.split(' - ')[0]}',
                            style: const TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                        body: ZoneIotPlanTab(
                          zoneId: zone.zoneId,
                          farmId: zone.farmId,
                          zoneName: zone.name,
                          areaM2: zone.areaM2,
                          cropName: zone.currentCrop,
                          perimeterM: zone.polygon == null
                              ? null
                              : convexHullPerimeterM([
                                  for (final p in zone.polygon!)
                                    (lat: p.latitude, lng: p.longitude),
                                ]),
                        ),
                      ),
                      'contracts_support' => Scaffold(
                        backgroundColor: AppColors.farmCanvas,
                        appBar: AppBar(
                          backgroundColor: AppColors.farmCanvas,
                          foregroundColor: AppColors.ink,
                          title: Text(
                            'Hợp đồng & Hỗ trợ · ${zone.name.split(' - ')[0]}',
                            style: const TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                        body: _buildContractsSupportTab(zone, provider),
                      ),
                      'contracts' => ContractsDepreciationScreen(
                        lockedZone: zone,
                      ),
                      'support' => SupportRequestsScreen(zone: zone),
                      _ => AiAssistantScreen(initialZoneId: zone.zoneId),
                    };
                    Navigator.push(
                      context,
                      MaterialPageRoute(builder: (_) => page),
                    );
                  },
                  itemBuilder: (_) => [
                    const PopupMenuItem(
                      value: 'iot_plan',
                      child: Row(
                        children: [
                          Icon(
                            Icons.router_outlined,
                            size: 18,
                            color: Color(0xFF047857),
                          ),
                          SizedBox(width: 10),
                          Flexible(
                            child: Text(
                              'Triển khai & Lắp đặt IoT',
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (_showAdminTab)
                      const PopupMenuItem(
                        value: 'contracts_support',
                        child: Row(
                          children: [
                            Icon(
                              Icons.description_outlined,
                              size: 18,
                              color: Color(0xFF0284C7),
                            ),
                            SizedBox(width: 10),
                            Flexible(
                              child: Text(
                                'Hợp đồng & Hỗ trợ Khu vực',
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    if (isOwner) ...const [
                      PopupMenuDivider(),
                      PopupMenuItem(
                        value: 'support',
                        child: Row(
                          children: [
                            Icon(
                              Icons.support_agent,
                              size: 18,
                              color: Color(0xFF0284C7),
                            ),
                            SizedBox(width: 10),
                            Flexible(
                              child: Text(
                                'Yêu cầu hỗ trợ kỹ thuật',
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      PopupMenuItem(
                        value: 'contracts',
                        child: Row(
                          children: [
                            Icon(
                              Icons.assignment_outlined,
                              size: 18,
                              color: Color(0xFF047857),
                            ),
                            SizedBox(width: 10),
                            Flexible(
                              child: Text(
                                'Hợp đồng & Khấu hao',
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      PopupMenuItem(
                        value: 'ai',
                        child: Row(
                          children: [
                            Icon(
                              Icons.psychology_outlined,
                              size: 18,
                              color: Color(0xFF10B981),
                            ),
                            SizedBox(width: 10),
                            Flexible(
                              child: Text(
                                'Hỏi AI về Khu vực này',
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ],
                ),
            ],
            bottom: TabBar(
              controller: _tabController,
              indicatorColor: AppColors.primaryDark,
              indicatorWeight: 3,
              dividerColor: const Color(0xFFAFDBC9),
              indicatorSize: TabBarIndicatorSize.tab,
              labelColor: AppColors.ink,
              unselectedLabelColor: const Color(0xFF315951),
              labelStyle: const TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.bold,
              ),
              unselectedLabelStyle: const TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
              tabs: const [
                Tab(text: 'Vi khí hậu'),
                Tab(text: 'Thiết bị'),
                Tab(text: 'Canh tác'),
              ],
            ),
          ),

          // ─── Tab Content ───
          SliverFillRemaining(
            child: Column(
              children: [
                if (isOwner) ZonePendingActionsBanner(zone: zone),
                Expanded(
                  child: TabBarView(
                    controller: _tabController,
                    children: [
                      _buildClimateTab(zone, provider),
                      _buildDevicesTab(context, provider, zoneActuators),
                      _buildCultivationTab(context, provider, zone),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
