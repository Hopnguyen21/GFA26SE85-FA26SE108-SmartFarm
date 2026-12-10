import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show SystemUiOverlayStyle;
import '../../core/theme/app_theme.dart';
import '../tasks/alerts_tasks_screen.dart';
import 'workforce_screen.dart';

/// Tab "Công việc" của Chủ trang trại: giao/theo dõi nhiệm vụ và quản lý nhân công (mời Farmer, phân quyền Zone) ở một chỗ.
class WorkManagementScreen extends StatelessWidget {
  const WorkManagementScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final tabHeight = 18 + MediaQuery.textScalerOf(context).scale(26);
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        backgroundColor: AppColors.farmCanvas,
        appBar: AppBar(
          backgroundColor: AppColors.farmCanvas,
          foregroundColor: AppColors.ink,
          surfaceTintColor: Colors.transparent,
          systemOverlayStyle: SystemUiOverlayStyle.dark,
          elevation: 0,
          title: const Text(
            'Công Việc & Nhân Công',
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.bold,
              color: AppColors.ink,
            ),
          ),
          bottom: TabBar(
            indicatorColor: AppColors.primaryDark,
            indicatorWeight: 3,
            dividerColor: const Color(0xFFCAE5D6),
            labelColor: AppColors.ink,
            unselectedLabelColor: const Color(0xFF42635A),
            labelStyle: const TextStyle(
              fontWeight: FontWeight.w700,
              fontSize: 13,
            ),
            unselectedLabelStyle: const TextStyle(
              fontWeight: FontWeight.w500,
              fontSize: 13,
            ),
            tabs: [
              _tab(Icons.checklist, 'Công Việc', tabHeight),
              _tab(Icons.groups_2_outlined, 'Nhân Công', tabHeight),
            ],
          ),
        ),
        body: const TabBarView(
          children: [TasksTabView(), WorkforceScreen(embedded: true)],
        ),
      ),
    );
  }

  /// Tab một hàng (biểu tượng cạnh chữ) cho thanh tiêu đề gọn hơn kiểu biểu tượng xếp trên chữ.
  static Widget _tab(IconData icon, String label, double height) => Tab(
    height: height,
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 18),
        const SizedBox(width: 6),
        Flexible(child: Text(label, textAlign: TextAlign.center)),
      ],
    ),
  );
}
