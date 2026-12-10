import '../../core/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:fl_chart/fl_chart.dart';
import '../../core/models/models.dart';
import '../../core/providers/farm_provider.dart';
import '../irrigation/irrigation_calendar_screen.dart';
import '../zones/widgets/zone_profile_detail_page.dart'
    show confirmApplyProfile;

part 'parts/crop_detail_screen_apply_zone.dart';
part 'parts/crop_detail_screen_overview.dart';
part 'parts/crop_detail_screen_stages.dart';
part 'parts/crop_detail_screen_auto_rules.dart';

class CropDetailScreen extends StatefulWidget {
  final DefaultCropProfile profile;

  const CropDetailScreen({super.key, required this.profile});

  @override
  State<CropDetailScreen> createState() => _CropDetailScreenState();
}

class _CropDetailScreenState extends State<CropDetailScreen>
    with SingleTickerProviderStateMixin {
  /// Cho phép code trong các file part (extension) cập nhật state.
  void _rebuild(VoidCallback fn) => setState(fn);

  late TabController _tabController;
  int _selectedStageIndex = 0;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 3, vsync: this);
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final profile = widget.profile;
    final selectedStage = profile.growthStages.isEmpty
        ? null
        : profile.growthStages[_selectedStageIndex.clamp(
            0,
            profile.growthStages.length - 1,
          )];
    final canApply = context.watch<FarmProvider>().canManageFarmStructure;

    return Scaffold(
      backgroundColor: AppColors.farmCanvas,
      body: NestedScrollView(
        headerSliverBuilder: (context, innerBoxIsScrolled) => [
          SliverAppBar(
            expandedHeight: 210,
            pinned: true,
            backgroundColor: AppColors.farmCanvas,
            foregroundColor: AppColors.ink,
            actions: [
              IconButton(
                icon: const Icon(Icons.calendar_month, color: AppColors.ink),
                tooltip: 'Cuốn lịch tưới cả tháng',
                onPressed: () {
                  Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) =>
                          IrrigationCalendarScreen(profile: profile),
                    ),
                  );
                },
              ),
            ],
            flexibleSpace: FlexibleSpaceBar(
              background: Container(
                decoration: const BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [AppColors.farmCanvas, Color(0xFFCFF4E2)],
                  ),
                ),
                child: SafeArea(
                  child: Padding(
                    padding: const EdgeInsets.only(bottom: 48),
                    child: Center(
                      child: SingleChildScrollView(
                        physics: const NeverScrollableScrollPhysics(),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Text(
                              profile.emoji,
                              style: const TextStyle(fontSize: 44),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              profile.name,
                              style: const TextStyle(
                                fontSize: 20,
                                fontWeight: FontWeight.bold,
                                color: AppColors.ink,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            const SizedBox(height: 2),
                            Text(
                              profile.variety,
                              style: const TextStyle(
                                fontSize: 12,
                                color: Color(0xFF315951),
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
            bottom: TabBar(
              controller: _tabController,
              indicatorColor: AppColors.primaryDark,
              indicatorWeight: 3,
              dividerColor: const Color(0xFFD7EFE3),
              labelColor: AppColors.ink,
              unselectedLabelColor: AppColors.textMuted,
              labelStyle: const TextStyle(
                fontWeight: FontWeight.bold,
                fontSize: 12,
              ),
              tabs: const [
                Tab(text: 'Tổng quan'),
                Tab(text: 'Giai đoạn'),
                Tab(text: 'Luật tự động'),
              ],
            ),
          ),
        ],
        body: TabBarView(
          controller: _tabController,
          children: [
            // Tab 1: Overview
            _buildOverviewTab(profile),
            // Tab 2: Growth Stages
            selectedStage == null
                ? const Center(
                    child: Text(
                      'Hồ sơ này chưa có giai đoạn sinh trưởng nào.',
                      style: TextStyle(color: Color(0xFF64748B)),
                    ),
                  )
                : _buildStagesTab(profile, selectedStage),
            // Tab 3: AutoRule Preview
            _buildAutoRuleTab(profile),
          ],
        ),
      ),
      bottomNavigationBar: SafeArea(
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          decoration: BoxDecoration(
            color: Colors.white,
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.05),
                blurRadius: 10,
                offset: const Offset(0, -4),
              ),
            ],
          ),
          child: Wrap(
            spacing: 12,
            runSpacing: 8,
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '${profile.emoji} ${profile.name}',
                    style: const TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 14,
                      color: Color(0xFF0F172A),
                    ),
                  ),
                  Text(
                    'Chuẩn ${profile.standardType} • ${profile.totalCycleDays} ngày',
                    style: const TextStyle(
                      fontSize: 11,
                      color: Color(0xFF64748B),
                    ),
                  ),
                ],
              ),
              if (canApply)
                ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF047857),
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 18,
                      vertical: 12,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                    elevation: 0,
                  ),
                  icon: const Icon(Icons.check_circle_outline, size: 18),
                  label: const Text(
                    'Áp Dụng Cho Zone',
                    style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                  ),
                  onPressed: () => _showApplyToZoneModal(context, profile),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
