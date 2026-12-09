import 'package:flutter/foundation.dart' show kReleaseMode;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show SystemUiOverlayStyle;
import '../../core/widgets/state_views.dart';
import 'package:provider/provider.dart';
import 'package:fl_chart/fl_chart.dart';
import 'package:latlong2/latlong.dart';
import '../../core/widgets/mini_gis_map_picker.dart';
import '../farms/farm_create_logic.dart';
import '../../core/models/models.dart';
import '../../core/providers/farm_provider.dart';
import '../../core/services/api_service.dart';
import '../tasks/alerts_tasks_screen.dart';
import '../zones/zone_detail_screen.dart';
import '../zones/widgets/zone_threshold_settings_modal.dart';
import '../crops/crop_profiles_screen.dart';
import '../irrigation/schedules_automation_screen.dart';
import '../support/support_requests_screen.dart';
import '../workforce/workforce_screen.dart';
import '../ai/ai_screen.dart';
import '../contracts/contracts_depreciation_screen.dart';
import '../reports/reports_screen.dart';
import '../farms/farms_management_screen.dart';
import '../../core/widgets/dispose_later.dart';
import '../../core/widgets/shimmer_loading.dart';
import '../../core/utils/haptics.dart';
import '../zones/widgets/emergency_stop_button.dart';
import 'widgets/zone_ai_advice_card.dart';
import 'widgets/zone_stage_progress.dart';
import '../../core/utils/crop_emoji.dart';
import 'widgets/zone_temperature_gauge.dart';
import 'zone_sensor_thresholds.dart';
import 'widgets/owner_pending_actions_card.dart';
import 'widgets/zone_today_irrigation_card.dart';
import '../../core/theme/app_theme.dart';

part 'parts/home_screen_top_banners.dart';
part 'parts/home_screen_owner_actions.dart';
part 'parts/home_screen_ai_crop.dart';
part 'parts/home_screen_climate_control.dart';
part 'parts/home_screen_weather_cards.dart';
part 'parts/home_screen_sensor_cards.dart';
part 'parts/home_screen_selectors.dart';
part 'parts/home_screen_quick_add.dart';
part 'parts/home_screen_thresholds.dart';

const _homeHeaderBackground = AppColors.farmCanvas;

class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final farmProvider = Provider.of<FarmProvider>(context);
    final zone = farmProvider.currentZone;
    final unreadTotal = farmProvider.unreadBellCount;

    return Scaffold(
      backgroundColor: _homeHeaderBackground,
      appBar: AppBar(
        backgroundColor: _homeHeaderBackground,
        foregroundColor: AppColors.ink,
        surfaceTintColor: Colors.transparent,
        systemOverlayStyle: SystemUiOverlayStyle.dark,
        elevation: 0,
        titleSpacing: 12,
        title: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(6),
              decoration: BoxDecoration(
                color: const Color(0xFFC7F4DD),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: const Color(0xFFAFDBC9), width: 0.8),
              ),
              child: const Icon(
                Icons.eco,
                color: AppColors.primaryDark,
                size: 18,
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'SmartFarm Mobile',
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.bold,
                      color: AppColors.ink,
                    ),
                    overflow: TextOverflow.ellipsis,
                  ),
                  Text(
                    farmProvider.currentRole == 'OWNER'
                        ? 'Chủ Trang Trại (Owner)'
                        : farmProvider.currentRole == 'TECHNICIAN'
                        ? 'Kỹ Thuật Viên (Technician)'
                        : 'Nông Dân Thực Địa (Worker)',
                    style: const TextStyle(
                      fontSize: 11.5,
                      color: Color(0xFF35675E),
                    ),
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
          ],
        ),
        actions: [
          // Nút đổi vai trò – chỉ hiện trong chế độ DEMO (khi chưa đăng nhập bằng JWT)
          if (!kReleaseMode && !ApiService.isAuthenticated)
            PopupMenuButton<String>(
              icon: const Icon(Icons.swap_horiz),
              tooltip: 'Đổi Vai trò',
              onSelected: (role) {
                AppHaptics.selection();
                farmProvider.switchRole(role);
              },
              itemBuilder: (context) => [
                const PopupMenuItem(
                  value: 'OWNER',
                  child: Row(
                    children: [
                      Icon(
                        Icons.workspace_premium_outlined,
                        color: Color(0xFF10B981),
                        size: 18,
                      ),
                      SizedBox(width: 8),
                      Text('Chủ trang trại'),
                    ],
                  ),
                ),
                const PopupMenuItem(
                  value: 'FARMER',
                  child: Row(
                    children: [
                      Icon(
                        Icons.agriculture_outlined,
                        color: Color(0xFF0284C7),
                        size: 18,
                      ),
                      SizedBox(width: 8),
                      Text('Nông dân'),
                    ],
                  ),
                ),
                const PopupMenuItem(
                  value: 'TECHNICIAN',
                  child: Row(
                    children: [
                      Icon(
                        Icons.engineering_outlined,
                        color: Color(0xFFEA580C),
                        size: 18,
                      ),
                      SizedBox(width: 8),
                      Text('Kỹ thuật viên'),
                    ],
                  ),
                ),
              ],
            ),
          IconButton(
            icon: farmProvider.isLoadingApi
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: AppColors.primaryDark,
                    ),
                  )
                : Icon(
                    Icons.sync,
                    color: farmProvider.isApiConnected
                        ? AppColors.primaryDark
                        : AppColors.textMuted,
                  ),
            tooltip: farmProvider.isApiConnected
                ? 'API Đã kết nối (Chạm để đồng bộ)'
                : 'API Ngoại tuyến (Chạm để kết nối lại)',
            onPressed: () async {
              await farmProvider.fetchFromApi();
              if (context.mounted) {
                final ok = farmProvider.syncError == null;
                showAppSnack(
                  context,
                  ok
                      ? 'Đã đồng bộ dữ liệu mới nhất từ SmartFarm API'
                      : 'Không đồng bộ được: ${farmProvider.syncError}',
                  error: !ok,
                );
              }
            },
          ),
          IconButton(
            icon: Badge(
              isLabelVisible: unreadTotal > 0,
              label: Text(unreadTotal > 99 ? '99+' : '$unreadTotal'),
              backgroundColor: AppColors.danger,
              child: const Icon(Icons.notifications_none),
            ),
            tooltip: 'Thông báo & Cảnh báo',
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => const AlertsTasksScreen()),
            ),
          ),
          const SizedBox(width: 4),
        ],
      ),
      body: farmProvider.isLoadingApi && farmProvider.zones.isEmpty
          ? ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.all(16),
              children: const [
                ShimmerCardSkeleton(height: 140),
                SizedBox(height: 12),
                ShimmerCardSkeleton(height: 180),
                SizedBox(height: 12),
                ShimmerCardSkeleton(height: 200),
              ],
            )
          : RefreshIndicator(
              onRefresh: farmProvider.fetchFromApi,
              child: SingleChildScrollView(
                physics: const AlwaysScrollableScrollPhysics(),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    ..._farmSelectorSection(context, farmProvider, zone),
                    DecoratedBox(
                      decoration: const BoxDecoration(
                        image: DecorationImage(
                          image: AssetImage('assets/images/farm-header.jpg'),
                          fit: BoxFit.cover,
                          alignment: Alignment(0.25, 0.8),
                          colorFilter: ColorFilter.mode(
                            Color(0xCDEBFAF2),
                            BlendMode.srcOver,
                          ),
                        ),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          ..._heroBannerSection(context, farmProvider, zone),
                          ..._ownerQuickActionsSection(
                            context,
                            farmProvider,
                            zone,
                          ),
                        ],
                      ),
                    ),
                    if (zone.zoneId.isNotEmpty) ...[
                      ..._aiRecommendationSection(context, farmProvider, zone),
                      ..._activeCropSection(context, farmProvider, zone),
                    ],
                    ..._climateSection(context, farmProvider, zone),
                    if (zone.zoneId.isNotEmpty)
                      ..._quickControlSection(context, farmProvider, zone),
                    const SizedBox(height: 80),
                  ],
                ),
              ),
            ),
    );
  }
}
