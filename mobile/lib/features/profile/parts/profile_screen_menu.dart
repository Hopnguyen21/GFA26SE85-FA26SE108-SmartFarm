part of '../profile_screen.dart';

typedef _ProfileMenuEntry = ({
  IconData icon,
  String label,
  Color color,
  VoidCallback onTap,
});

typedef _ProfileMenuGroup = ({String title, List<_ProfileMenuEntry> items});

extension _ProfileScreenMenu on ProfileScreen {
  Widget _buildMenuItems(BuildContext context, FarmProvider provider) {
    final isOwner = provider.currentRole == 'OWNER';
    final isTech = provider.currentRole == 'TECHNICIAN';
    final isFarmer = provider.currentRole == 'FARMER';

    final groups = <_ProfileMenuGroup>[
      if (!isTech)
        (
          title: 'Vận hành & Giám sát',
          items: [
            (
              icon: Icons.warning_amber_rounded,
              label: 'Cảnh báo & Tác vụ thực địa',
              color: const Color(0xFFE11D48),
              onTap: () => Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => const AlertsTasksScreen()),
              ),
            ),
            if (isFarmer)
              (
                icon: Icons.mail_outline,
                label: 'Lời mời tham gia trang trại',
                color: const Color(0xFF0284C7),
                onTap: () => Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (_) => const FarmInvitationsScreen(),
                  ),
                ),
              ),
            (
              icon: Icons.history,
              label: 'Lịch sử Cảm biến & Biểu đồ',
              color: const Color(0xFF7C3AED),
              onTap: () => Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => const MonitoringHistoryScreen(),
                ),
              ),
            ),
            (
              icon: Icons.schedule,
              label: 'Lịch tưới & Tự động hóa',
              color: const Color(0xFFD97706),
              onTap: () => Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => const SchedulesAutomationScreen(),
                ),
              ),
            ),
            if (isOwner)
              (
                icon: Icons.corporate_fare,
                label: 'Quản lý Trang trại & Zone',
                color: const Color(0xFF047857),
                onTap: () => Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (_) => const FarmsManagementScreen(),
                  ),
                ),
              ),
          ],
        ),
      if (isOwner)
        (
          title: 'Báo cáo, Hợp đồng & Hóa đơn',
          items: [
            (
              icon: Icons.insights_rounded,
              label: 'Báo cáo & Thống kê Trang trại',
              color: const Color(0xFF047857),
              onTap: () => Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => const ReportsScreen()),
              ),
            ),
            (
              icon: Icons.assignment_outlined,
              label: 'Hợp đồng Zone & Khấu hao Thiết bị',
              color: const Color(0xFF047857),
              onTap: () => Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => const ContractsDepreciationScreen(),
                ),
              ),
            ),
            (
              icon: Icons.card_membership_outlined,
              label: 'Gói Dịch Vụ Mẫu & Bảng Giá',
              color: const Color(0xFF0D9488),
              onTap: () => showModalBottomSheet<void>(
                context: context,
                isScrollControlled: true,
                backgroundColor: Colors.transparent,
                builder: (_) => const ContractPackagesSheet(),
              ),
            ),
            (
              icon: Icons.receipt_long_outlined,
              label: 'Lịch sử Giao dịch & Hóa đơn',
              color: const Color(0xFF0369A1),
              onTap: () => Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => const BillsScreen()),
              ),
            ),
          ],
        ),
      if (isOwner || isTech)
        (
          title: isTech ? 'Thiết bị & Nghiệp vụ Kỹ thuật' : 'Thiết bị & Hỗ trợ',
          items: [
            if (isOwner) ...[
              (
                icon: Icons.router,
                label: 'Sức khỏe & Quản lý Thiết bị',
                color: const Color(0xFF0284C7),
                onTap: () => Navigator.push(
                  context,
                  MaterialPageRoute(builder: (_) => const DeviceHealthScreen()),
                ),
              ),
              (
                icon: Icons.support_agent,
                label: 'Hỗ trợ kỹ thuật & Yêu cầu bảo trì',
                color: const Color(0xFF7C3AED),
                onTap: () => Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (_) => const SupportRequestsScreen(),
                  ),
                ),
              ),
            ],
            if (isTech) ...[
              (
                icon: Icons.receipt_long_outlined,
                label: 'Hóa đơn thu phí',
                color: const Color(0xFF0369A1),
                onTap: () => Navigator.push(
                  context,
                  MaterialPageRoute(builder: (_) => const BillsScreen()),
                ),
              ),
              (
                icon: Icons.settings_input_antenna,
                label: 'Cấu hình Gateway / Node & Kho linh kiện',
                color: const Color(0xFF0284C7),
                onTap: () => Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (_) => const TechnicianGatewayToolsScreen(),
                  ),
                ),
              ),
              (
                icon: Icons.outbox_outlined,
                label: 'Phiếu xuất kho thiết bị IoT',
                color: const Color(0xFF0F766E),
                onTap: () => Navigator.push(
                  context,
                  MaterialPageRoute(builder: (_) => const StockOutScreen()),
                ),
              ),
            ],
            (
              icon: Icons.fact_check_outlined,
              label: 'Báo cáo khảo sát thực địa',
              color: const Color(0xFF0F766E),
              onTap: () => Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => const FieldSurveyReportsScreen(),
                ),
              ),
            ),
            (
              icon: Icons.wifi_outlined,
              label: isTech
                  ? 'Trạng thái kết nối MQTT'
                  : 'Trạng thái kết nối thiết bị',
              color: const Color(0xFF047857),
              onTap: () => Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => const MqttStatusScreen()),
              ),
            ),
          ],
        ),
      (
        title: 'Tài khoản & Cài đặt',
        items: [
          (
            icon: Icons.notifications_outlined,
            label: 'Cài đặt thông báo cảnh báo',
            color: const Color(0xFFDC2626),
            onTap: () => Navigator.push(
              context,
              MaterialPageRoute(
                builder: (_) => const NotificationSettingsScreen(),
              ),
            ),
          ),
          (
            icon: Icons.lock_reset,
            label: 'Đổi mật khẩu',
            color: const Color(0xFF475569),
            onTap: () => Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => const ChangePasswordScreen()),
            ),
          ),
          (
            icon: Icons.help_outline,
            label: 'Trợ giúp & Hướng dẫn sử dụng',
            color: const Color(0xFF64748B),
            onTap: () => _showHelpGuideSheet(context, provider.currentRole),
          ),
        ],
      ),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (var g = 0; g < groups.length; g++) ...[
          if (g > 0) const SizedBox(height: 14),
          Padding(
            padding: const EdgeInsets.only(left: 4, bottom: 6),
            child: Text(
              groups[g].title.toUpperCase(),
              style: const TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w700,
                color: Color(0xFF64748B),
                letterSpacing: 0.5,
              ),
            ),
          ),
          Material(
            color: Colors.white,
            borderRadius: BorderRadius.circular(16),
            clipBehavior: Clip.antiAlias,
            child: Container(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: const Color(0xFFE2E8F0)),
              ),
              child: Column(
                children: groups[g].items.asMap().entries.map((e) {
                  final i = e.key;
                  final item = e.value;
                  return Column(
                    children: [
                      ListTile(
                        leading: Container(
                          padding: const EdgeInsets.all(6),
                          decoration: BoxDecoration(
                            color: item.color.withValues(alpha: 0.1),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Icon(item.icon, size: 18, color: item.color),
                        ),
                        title: Text(
                          item.label,
                          style: const TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                        trailing: const Icon(
                          Icons.chevron_right,
                          size: 18,
                          color: Color(0xFFCBD5E1),
                        ),
                        onTap: item.onTap,
                        // Không dùng dense: vùng chạm tối thiểu 56 px để bấm chắc tay.
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 2,
                        ),
                      ),
                      if (i < groups[g].items.length - 1)
                        const Divider(height: 1, indent: 56),
                    ],
                  );
                }).toList(),
              ),
            ),
          ),
        ],
      ],
    );
  }

  void _showHelpGuideSheet(BuildContext context, String role) {
    final tips = switch (role) {
      'FARMER' => const [
        'Xem công việc được giao và chụp ảnh báo cáo ngay trong tab Tác Vụ.',
        'Nếu mất sóng ngoài vườn, báo cáo và ảnh sẽ tự lưu nháp để gửi lại khi có mạng.',
        'Khi bật tưới thủ công, hệ thống tự ngắt tối đa sau 15 phút để bảo vệ bơm.',
      ],
      'TECHNICIAN' => const [
        'Theo dõi toàn bộ tiến độ phiếu lắp đặt/bảo trì trong tab Công Việc.',
        'Luôn bấm Lưu sau khi chấm tọa độ GPS cho các thiết bị trên bản đồ.',
        'Kiểm tra tình trạng Gateway và xuất kho linh kiện trong tab Thiết Bị.',
      ],
      _ => const [
        'Theo dõi vi khí hậu, cảnh báo và điều khiển thiết bị nhanh tại tab Trang Trại.',
        'Dùng Trợ lý AI để hỏi lịch tưới, hoãn tưới khi mưa và tư vấn chăm sóc theo VietGAP.',
        'Khi thiết bị gặp sự cố, gửi yêu cầu bảo trì tại mục Hỗ trợ kỹ thuật.',
      ],
    };

    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Icon(
                    Icons.support_agent_rounded,
                    color: Color(0xFF047857),
                    size: 22,
                  ),
                  const SizedBox(width: 8),
                  const Expanded(
                    child: Text(
                      'Trợ giúp & Hướng dẫn nhanh',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                        color: Color(0xFF0F172A),
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Đóng',
                    icon: const Icon(Icons.close, size: 20),
                    onPressed: () => Navigator.pop(ctx),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: const Color(0xFFECFDF5),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: const Color(0xFFA7F3D0)),
                ),
                child: const Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Tổng đài hỗ trợ kỹ thuật: 1900 6899',
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.bold,
                        color: Color(0xFF065F46),
                      ),
                    ),
                    SizedBox(height: 4),
                    Text(
                      'Email: support@smartfarm.vn · Hỗ trợ 07:00 – 21:00 hằng ngày',
                      style: TextStyle(fontSize: 12, color: Color(0xFF047857)),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),
              const Text(
                'Mẹo sử dụng nhanh',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.bold,
                  color: Color(0xFF0F172A),
                ),
              ),
              const SizedBox(height: 8),
              for (final tip in tips)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Padding(
                        padding: EdgeInsets.only(top: 2),
                        child: Icon(
                          Icons.check_circle_outline,
                          size: 16,
                          color: Color(0xFF047857),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          tip,
                          style: const TextStyle(
                            fontSize: 12.5,
                            color: Color(0xFF334155),
                            height: 1.4,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
