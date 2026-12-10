import '../../../core/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../../core/models/models.dart';
import '../../../core/providers/farm_provider.dart';
import 'zone_crop_plan_edit_panel.dart';

/// Màn chọn/sửa HỒ SƠ CANH TÁC của một Zone (gắn trực tiếp Zone.GrowthProfileId). Chọn hoặc đổi hồ sơ ở đây KHÔNG tạo vụ trồng.
/// Luồng: xem chi tiết hồ sơ → áp dụng → xác nhận → lưu → tải lại Zone từ máy chủ. Chỉ chủ trang trại mở được từ Zone Detail.
class ZoneProfilePage extends StatelessWidget {
  final ZoneModel zone;
  const ZoneProfilePage({super.key, required this.zone});

  @override
  Widget build(BuildContext context) {
    // Luôn dùng bản Zone mới nhất theo zoneId (sau khi gắn hồ sơ provider tải lại).
    final live =
        context
            .watch<FarmProvider>()
            .allZones
            .where((z) => z.zoneId.toLowerCase() == zone.zoneId.toLowerCase())
            .firstOrNull ??
        zone;
    return Scaffold(
      backgroundColor: AppColors.farmCanvas,
      appBar: AppBar(
        backgroundColor: AppColors.farmCanvas,
        foregroundColor: AppColors.ink,
        elevation: 0,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Hồ sơ canh tác · ${live.name}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.bold,
                color: AppColors.ink,
              ),
            ),
            const SizedBox(height: 2),
            const Text(
              'Quy trình sinh trưởng & ngưỡng môi trường Zone',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 11.5,
                color: AppColors.textMuted,
                fontWeight: FontWeight.w400,
              ),
            ),
          ],
        ),
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          child: ZoneCropPlanEditPanel(
            key: ValueKey('profile_${live.zoneId}'),
            zone: live,
          ),
        ),
      ),
    );
  }
}
