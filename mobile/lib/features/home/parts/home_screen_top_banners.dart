part of '../home_screen.dart';

extension _HomeScreenTopBanners on HomeScreen {
  List<Widget> _farmSelectorSection(
    BuildContext context,
    FarmProvider farmProvider,
    ZoneModel zone,
  ) {
    return [
      // Top Farm Selector Banner
      Container(
        width: double.infinity,
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 22),
        decoration: BoxDecoration(
          gradient: const LinearGradient(
            colors: [_homeHeaderBackground, Color(0xFFCFF4E2)],
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
          ),
          image: const DecorationImage(
            image: AssetImage('assets/images/farm-header.jpg'),
            fit: BoxFit.cover,
            alignment: Alignment(0.35, 0.85),
            colorFilter: ColorFilter.mode(Color(0xBDEBFAF2), BlendMode.srcOver),
          ),
          borderRadius: const BorderRadius.only(
            bottomLeft: Radius.circular(24),
            bottomRight: Radius.circular(24),
          ),
          boxShadow: [
            BoxShadow(
              color: const Color(0xFF0B5E56).withValues(alpha: 0.18),
              blurRadius: 14,
              offset: const Offset(0, 6),
            ),
          ],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Farm & Field Collapsible Dropdown Selector
            _FarmFieldDropdownSelector(
              farmProvider: farmProvider,
              onShowFarmModal: () =>
                  _showFarmSelectorModal(context, farmProvider),
              onShowFieldModal: () =>
                  _showFieldSelectorModal(context, farmProvider),
            ),

            // Zone Header with Quick Switcher & LoRa Live
            InkWell(
              onTap: () => _showZoneSelectorModal(context, farmProvider),
              borderRadius: BorderRadius.circular(10),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 13),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Expanded(
                      child: Row(
                        children: [
                          Flexible(
                            child: Text.rich(
                              TextSpan(
                                children: [
                                  const TextSpan(
                                    text: 'KHU VỰC: ',
                                    style: TextStyle(
                                      color: Color(0xFF17483F),
                                      fontSize: 11,
                                      fontWeight: FontWeight.bold,
                                      letterSpacing: 0.5,
                                    ),
                                  ),
                                  TextSpan(
                                    text: farmProvider.currentZone.name,
                                    style: const TextStyle(
                                      color: AppColors.ink,
                                      fontSize: 12,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                ],
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          const Icon(
                            Icons.arrow_drop_down,
                            color: Color(0xFF35675E),
                            size: 18,
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: farmProvider.currentZone.telemetryIsFresh
                            ? const Color(0xFFC7F4DD)
                            : const Color(0xFFFFFBF5),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: farmProvider.currentZone.telemetryIsFresh
                              ? const Color(0xFF88C5AC)
                              : const Color(0xFFEAC99E),
                          width: 0.9,
                        ),
                      ),
                      child: Text(
                        farmProvider.currentZone.telemetryIsFresh
                            ? 'LoRa trực tiếp'
                            : 'Mất tín hiệu',
                        style: TextStyle(
                          color: farmProvider.currentZone.telemetryIsFresh
                              ? AppColors.ink
                              : const Color(0xFF92400E),
                          fontSize: 11,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 10),
            // Horizontal Zone Carousel with smooth touch scrolling
            SizedBox(
              height: 44,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                physics: const BouncingScrollPhysics(),
                // Nút "+ Khu vực mới" chỉ có với chủ trang trại: backend chỉ cho FarmOwner tạo Zone (kỹ thuật viên, nông dân không có quyền).
                itemCount:
                    farmProvider.zones.length +
                    (farmProvider.canManageFarmStructure ? 1 : 0),
                separatorBuilder: (context, index) => const SizedBox(width: 8),
                itemBuilder: (context, index) {
                  if (index == farmProvider.zones.length) {
                    return Material(
                      color: const Color(0xFFCBF3DF),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(22),
                        side: const BorderSide(
                          color: Color(0xFF10B981),
                          width: 1,
                        ),
                      ),
                      clipBehavior: Clip.antiAlias,
                      child: InkWell(
                        onTap: () {
                          AppHaptics.selection();
                          CropProfilesScreen.showCreateZone(
                            context,
                            farmProvider,
                          );
                        },
                        child: const Padding(
                          padding: EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 8,
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                Icons.add,
                                size: 15,
                                color: AppColors.primaryDark,
                              ),
                              SizedBox(width: 4),
                              Text(
                                '+ Khu vực mới',
                                style: TextStyle(
                                  color: AppColors.primaryDark,
                                  fontSize: 12,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    );
                  }

                  final z = farmProvider.zones[index];
                  final isSelected = index == farmProvider.selectedZoneIndex;
                  return Semantics(
                    button: true,
                    selected: isSelected,
                    child: Material(
                      color: isSelected
                          ? AppColors.primaryDark
                          : const Color(0xFFF3FCF7),
                      elevation: isSelected ? 2 : 0,
                      shadowColor: Colors.black.withValues(alpha: 0.15),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(22),
                        side: BorderSide(
                          color: isSelected
                              ? AppColors.primaryDark
                              : const Color(0xFFA5D6C2),
                          width: 1,
                        ),
                      ),
                      clipBehavior: Clip.antiAlias,
                      child: InkWell(
                        onTap: () {
                          AppHaptics.selection();
                          farmProvider.selectZone(index);
                        },
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 8,
                          ),
                          child: Center(
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                if (isSelected) ...[
                                  const Icon(
                                    Icons.check,
                                    size: 14,
                                    color: Colors.white,
                                  ),
                                  const SizedBox(width: 4),
                                ],
                                Text(
                                  z.name,
                                  style: TextStyle(
                                    color: isSelected
                                        ? Colors.white
                                        : AppColors.ink,
                                    fontSize: 12.5,
                                    fontWeight: isSelected
                                        ? FontWeight.bold
                                        : FontWeight.w500,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),

      const SizedBox(height: 14),
    ];
  }

  List<Widget> _heroBannerSection(
    BuildContext context,
    FarmProvider farmProvider,
    ZoneModel zone,
  ) {
    return [
      // ─── FE-ALIGNED HERO SHOWCASE BANNER (banner.jpg) ───
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: Material(
          color: AppColors.primarySoft,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
            side: const BorderSide(color: Color(0xFFA7F3D0), width: 1.2),
          ),
          elevation: 2,
          shadowColor: const Color(0xFF0B5E56).withValues(alpha: 0.12),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: zone.zoneId.isEmpty
                ? null
                : () => Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => ZoneDetailScreen(zone: zone),
                    ),
                  ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Image Banner with Badges & Overlays
                ClipRRect(
                  borderRadius: const BorderRadius.vertical(
                    top: Radius.circular(19),
                  ),
                  child: Stack(
                    children: [
                      Image.asset(
                        'assets/images/banner.jpg',
                        // Giải mã ảnh theo kích thước hiển thị thay vì nguyên bản (nhẹ bộ nhớ, dựng nhanh hơn).
                        cacheWidth: 900,
                        height: 140,
                        width: double.infinity,
                        fit: BoxFit.cover,
                        errorBuilder: (ctx, err, stack) => Container(
                          height: 140,
                          color: const Color(0xFF0B5E56),
                          child: const Center(
                            child: Icon(
                              Icons.eco,
                              color: Color(0xFF10B981),
                              size: 48,
                            ),
                          ),
                        ),
                      ),
                      // Dark gradient overlay
                      Positioned.fill(
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              begin: Alignment.topCenter,
                              end: Alignment.bottomCenter,
                              colors: [
                                Colors.black.withValues(alpha: 0.15),
                                const Color(0xFF0B5E56).withValues(alpha: 0.85),
                              ],
                            ),
                          ),
                        ),
                      ),
                      // Top Badges
                      Positioned(
                        top: 10,
                        left: 10,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color: const Color(
                              0xFF0B5E56,
                            ).withValues(alpha: 0.85),
                            borderRadius: BorderRadius.circular(20),
                            border: Border.all(
                              color: const Color(
                                0xFF10B981,
                              ).withValues(alpha: 0.5),
                            ),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(
                                Icons.crop_square_outlined,
                                color: Color(0xFF34D399),
                                size: 12,
                              ),
                              const SizedBox(width: 4),
                              ConstrainedBox(
                                constraints: BoxConstraints(
                                  maxWidth:
                                      MediaQuery.sizeOf(context).width * 0.4,
                                ),
                                child: Text(
                                  zone.name,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 11,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      Positioned(
                        top: 10,
                        right: 10,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 7,
                            vertical: 2.5,
                          ),
                          decoration: BoxDecoration(
                            color: zone.telemetryIsFresh
                                ? const Color(0xFF047857)
                                : const Color(0xFF64748B),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(
                                Icons.circle,
                                color: Colors.white,
                                size: 6,
                              ),
                              const SizedBox(width: 4),
                              Text(
                                zone.telemetryIsFresh
                                    ? 'Có tín hiệu'
                                    : 'Mất tín hiệu',
                                style: TextStyle(
                                  color: Colors.white,
                                  fontSize: 11,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      // Bottom Info inside image
                      Positioned(
                        bottom: 10,
                        left: 12,
                        right: 12,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              'TRANG TRẠI ĐANG CHỌN',
                              style: TextStyle(
                                color: Color(0xFF6EE7B7),
                                fontSize: 11,
                                fontWeight: FontWeight.bold,
                                letterSpacing: 0.5,
                              ),
                            ),
                            const SizedBox(height: 1),
                            Text(
                              farmProvider.currentFarm.name,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 14,
                                fontWeight: FontWeight.bold,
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
                const Padding(
                  padding: EdgeInsets.fromLTRB(12, 10, 12, 10),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Flexible(
                        child: Text(
                          'Mở chi tiết khu vực',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: Color(0xFF047857),
                            fontSize: 12.5,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                      Icon(
                        Icons.chevron_right,
                        size: 17,
                        color: Color(0xFF047857),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
      const SizedBox(height: 14),
    ];
  }
}

/// Dropdown accordion bộ lọc Trang Trại & Thửa Đất trên Mobile.
/// Mặc định thu gọn (collapsed) để tối ưu diện tích màn hình. Khi cần, người dùng chạm để mở ra (dropdown xuống),
/// và có thể bấm "Thu gọn" để đóng lại.
class _FarmFieldDropdownSelector extends StatefulWidget {
  final FarmProvider farmProvider;
  final VoidCallback onShowFarmModal;
  final VoidCallback onShowFieldModal;

  const _FarmFieldDropdownSelector({
    required this.farmProvider,
    required this.onShowFarmModal,
    required this.onShowFieldModal,
  });

  @override
  State<_FarmFieldDropdownSelector> createState() =>
      _FarmFieldDropdownSelectorState();
}

class _FarmFieldDropdownSelectorState
    extends State<_FarmFieldDropdownSelector> {
  bool _isExpanded = false;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      child: AnimatedCrossFade(
        firstChild: _buildCollapsedView(),
        secondChild: _buildExpandedView(),
        crossFadeState: _isExpanded
            ? CrossFadeState.showSecond
            : CrossFadeState.showFirst,
        duration: AppDurations.of(context, AppDurations.normal),
        sizeCurve: Curves.easeInOut,
      ),
    );
  }

  Widget _buildCollapsedView() {
    final farm = widget.farmProvider.currentFarm;
    final field = widget.farmProvider.currentField;
    final totalFields = widget.farmProvider.fieldsForCurrentFarm.length;

    return InkWell(
      onTap: () => setState(() => _isExpanded = true),
      borderRadius: BorderRadius.circular(14),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: const Color(0xFFAFDBC9)),
        ),
        child: Row(
          children: [
            const Icon(
              Icons.corporate_fare,
              color: AppColors.primaryDark,
              size: 16,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text.rich(
                    TextSpan(
                      text: 'TRANG TRẠI: ',
                      style: const TextStyle(
                        color: Color(0xFF35675E),
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                      ),
                      children: [
                        TextSpan(
                          text: farm.name,
                          style: const TextStyle(
                            color: AppColors.ink,
                            fontSize: 12,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ],
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: 2),
                  Row(
                    children: [
                      const Icon(
                        Icons.layers_outlined,
                        color: Color(0xFF075985),
                        size: 12,
                      ),
                      const SizedBox(width: 4),
                      Expanded(
                        child: Text(
                          field != null
                              ? 'Thửa: ${field.name}'
                              : 'Tất cả thửa ($totalFields lô đất)',
                          style: const TextStyle(
                            color: Color(0xFF075985),
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(width: 6),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              decoration: BoxDecoration(
                color: const Color(0xFFE0F5EA),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: const Color(0xFFAFDBC9), width: 0.8),
              ),
              child: const Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    'Đổi / Lọc',
                    style: TextStyle(
                      color: AppColors.ink,
                      fontSize: 11,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  SizedBox(width: 2),
                  Icon(
                    Icons.keyboard_arrow_down,
                    size: 14,
                    color: Color(0xFF35675E),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildExpandedView() {
    final farm = widget.farmProvider.currentFarm;
    final field = widget.farmProvider.currentField;
    final totalFields = widget.farmProvider.fieldsForCurrentFarm.length;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFFAFDBC9)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Header / Close Row
          InkWell(
            onTap: () => setState(() => _isExpanded = false),
            borderRadius: BorderRadius.circular(8),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Expanded(
                    child: Row(
                      children: [
                        Icon(
                          Icons.tune,
                          size: 14,
                          color: AppColors.primaryDark,
                        ),
                        SizedBox(width: 6),
                        Flexible(
                          child: Text(
                            'BỘ LỌC TRANG TRẠI & THỬA ĐẤT',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: Color(0xFF35675E),
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              letterSpacing: 0.4,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: const Color(0xFFF3FCF7),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(
                        color: const Color(0xFFA5D6C2),
                        width: 0.8,
                      ),
                    ),
                    child: const Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          'Thu gọn',
                          style: TextStyle(
                            color: AppColors.ink,
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        SizedBox(width: 2),
                        Icon(
                          Icons.keyboard_arrow_up,
                          size: 14,
                          color: AppColors.ink,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          Divider(height: 10, color: const Color(0xFFE0F5EA)),
          // Farm Switcher Row
          InkWell(
            onTap: widget.onShowFarmModal,
            borderRadius: BorderRadius.circular(8),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 5),
              child: Row(
                children: [
                  const Icon(
                    Icons.corporate_fare,
                    color: AppColors.primaryDark,
                    size: 16,
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text.rich(
                      TextSpan(
                        children: [
                          const TextSpan(
                            text: 'TRANG TRẠI: ',
                            style: TextStyle(
                              color: Color(0xFF35675E),
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          TextSpan(
                            text: farm.name,
                            style: const TextStyle(
                              color: AppColors.ink,
                              fontSize: 12,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ],
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: const Color(0xFFC7F4DD),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(
                        color: const Color(0xFF88C5AC),
                        width: 0.8,
                      ),
                    ),
                    child: const Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          'Đổi Farm',
                          style: TextStyle(
                            color: AppColors.ink,
                            fontSize: 11,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        SizedBox(width: 2),
                        Icon(
                          Icons.keyboard_arrow_down,
                          size: 13,
                          color: AppColors.ink,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          Divider(height: 10, color: const Color(0xFFE0F5EA)),
          // Field Switcher Row
          InkWell(
            onTap: widget.onShowFieldModal,
            borderRadius: BorderRadius.circular(8),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 5),
              child: Row(
                children: [
                  const Icon(
                    Icons.layers_outlined,
                    color: Color(0xFF075985),
                    size: 16,
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text.rich(
                      TextSpan(
                        children: [
                          const TextSpan(
                            text: 'THỬA ĐẤT: ',
                            style: TextStyle(
                              color: Color(0xFF35675E),
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          TextSpan(
                            text:
                                field?.name ??
                                'Tất cả các thửa ($totalFields lô đất)',
                            style: const TextStyle(
                              color: Color(0xFF075985),
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: const Color(0xFFDDF3FC),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(
                        color: const Color(0xFF98D3EB),
                        width: 0.8,
                      ),
                    ),
                    child: const Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          'Lọc Lô',
                          style: TextStyle(
                            color: Color(0xFF075985),
                            fontSize: 11,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        SizedBox(width: 2),
                        Icon(
                          Icons.keyboard_arrow_down,
                          size: 13,
                          color: Color(0xFF075985),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
