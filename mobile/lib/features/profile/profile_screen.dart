import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../core/providers/farm_provider.dart';
import '../../core/services/api_service.dart';
import '../../main.dart';
import '../farms/farms_management_screen.dart';
import '../devices/device_health_screen.dart';
import '../monitoring/monitoring_history_screen.dart';
import '../irrigation/schedules_automation_screen.dart';
import '../tasks/alerts_tasks_screen.dart';
import 'connection_notification_screens.dart';
import '../auth/password_screens.dart';
import '../workforce/farm_invitations_screen.dart';
import '../support/support_requests_screen.dart';
import '../inventory/inventory_screen.dart';
import '../contracts/contracts_depreciation_screen.dart';
import '../bills/bills_screen.dart';
import '../support/field_survey_reports_screen.dart';
import '../../core/widgets/dispose_later.dart';
import '../devices/technician_gateway_tools_screen.dart';
import '../inventory/stock_out_screen.dart';
import 'package:image_picker/image_picker.dart';
import '../../core/services/recoverable_photo_picker.dart';
import '../../core/utils/image_compress.dart';
import '../../core/utils/user_error.dart';
import '../../core/utils/haptics.dart';
import '../reports/reports_screen.dart';
import '../contracts/contract_packages_sheet.dart';

part 'parts/profile_screen_widgets.dart';
part 'parts/profile_screen_avatar.dart';
part 'parts/profile_screen_menu.dart';
part 'parts/profile_screen_dialogs.dart';

class ProfileScreen extends StatelessWidget {
  const ProfileScreen({super.key});

  static const _avatarPhotoOwner = 'avatar';

  static String _formatJoined(String? iso) {
    final d = iso == null ? null : DateTime.tryParse(iso);
    return d == null
        ? '—'
        : '${d.toLocal().day.toString().padLeft(2, '0')}/${d.toLocal().month.toString().padLeft(2, '0')}/${d.toLocal().year}';
  }

  Future<void> _uploadAvatar(BuildContext context) async {
    final source = await showModalBottomSheet<ImageSource>(
      context: context,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const ListTile(
                title: Text(
                  'Chọn ảnh đại diện',
                  style: TextStyle(fontWeight: FontWeight.bold),
                ),
              ),
              ListTile(
                leading: const Icon(
                  Icons.photo_camera_rounded,
                  color: Color(0xFF047857),
                ),
                title: const Text('Chụp ảnh mới'),
                onTap: () => Navigator.pop(ctx, ImageSource.camera),
              ),
              ListTile(
                leading: const Icon(
                  Icons.photo_library_rounded,
                  color: Color(0xFF047857),
                ),
                title: const Text('Chọn từ thư viện'),
                onTap: () => Navigator.pop(ctx, ImageSource.gallery),
              ),
            ],
          ),
        ),
      ),
    );
    if (source == null || !context.mounted) return;

    await _saveAvatar(
      context,
      () => RecoverablePhotoPicker.pick(
        owner: _avatarPhotoOwner,
        source: source,
        maxDimension: 1024,
      ),
    );
  }

  /// Lấy ảnh từ [pickPhoto], tải lên rồi lưu vào hồ sơ.
  Future<void> _saveAvatar(
    BuildContext context,
    Future<XFile?> Function() pickPhoto,
  ) async {
    final provider = context.read<FarmProvider>();
    try {
      final photo = await pickPhoto();
      if (photo == null || !context.mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Row(
            children: [
              SizedBox(
                width: 16,
                height: 16,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: Colors.white,
                ),
              ),
              SizedBox(width: 12),
              Text('Đang tải ảnh đại diện...'),
            ],
          ),
          duration: Duration(seconds: 4),
        ),
      );

      final bytes = await photo.readAsBytes();
      if (bytes.isEmpty) {
        if (!context.mounted) return;
        ScaffoldMessenger.of(context).hideCurrentSnackBar();
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Không đọc được tệp ảnh hoặc tệp rỗng.'),
          ),
        );
        return;
      }

      final optimizedBytes = await ImageCompressUtil.optimizeForUpload(
        bytes,
        maxDimension: 1024,
      );
      final result = await MediaApi.uploadFile(
        fileName: ImageCompressUtil.uploadFileName(
          photo.name,
          bytes,
          optimizedBytes,
        ),
        bytes: optimizedBytes,
        folder: 'avatars',
      );
      final saved = await provider.updateAvatar(result.secureUrl);
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).hideCurrentSnackBar();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            saved
                ? 'Đã cập nhật ảnh đại diện.'
                : 'Ảnh đã tải lên nhưng chưa lưu được vào hồ sơ. Vui lòng thử lại.',
          ),
          backgroundColor: saved
              ? const Color(0xFF047857)
              : const Color(0xFFDC2626),
        ),
      );
    } catch (e) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).hideCurrentSnackBar();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Tải ảnh thất bại: ${userFacingError(e)}'),
          backgroundColor: const Color(0xFFDC2626),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final provider = Provider.of<FarmProvider>(context);

    final roleLabel = provider.currentRole == 'OWNER'
        ? 'Chủ Trang Trại (Farm Owner)'
        : provider.currentRole == 'TECHNICIAN'
        ? 'Kỹ Thuật Viên IoT (Technician)'
        : 'Nông Dân Thực Địa (Field Worker)';

    final roleColor = provider.currentRole == 'OWNER'
        ? const Color(0xFF047857)
        : provider.currentRole == 'TECHNICIAN'
        ? const Color(0xFF0284C7)
        : const Color(0xFFD97706);

    final me = provider.me;
    final rawName = me?['fullName']?.toString().trim() ?? '';
    final userName = rawName.isNotEmpty
        ? rawName
        : (ApiService.userEmail ?? 'Tài khoản');

    final userEmail = me?['email']?.toString() ?? ApiService.userEmail ?? '—';

    final rawInitials = userName
        .trim()
        .split(RegExp(r'\s+'))
        .where((w) => w.isNotEmpty)
        .take(3)
        .map((w) => w[0].toUpperCase())
        .join();
    final userInitials = rawInitials.isNotEmpty ? rawInitials : '?';
    final userPhoneRaw = me?['phone']?.toString() ?? '';
    final userPhone = userPhoneRaw.isEmpty ? 'Chưa cập nhật' : userPhoneRaw;

    return Scaffold(
      backgroundColor: const Color(0xFFF8FAFC),
      body: CustomScrollView(
        slivers: [
          // ─── Profile Hero Header ───
          SliverToBoxAdapter(
            child: Container(
              width: double.infinity,
              decoration: BoxDecoration(
                gradient: const LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [Color(0xFF0B5E56), Color(0xFF117A6B)],
                ),
                borderRadius: const BorderRadius.only(
                  bottomLeft: Radius.circular(24),
                  bottomRight: Radius.circular(24),
                ),
                boxShadow: [
                  BoxShadow(
                    color: const Color(0xFF0B5E56).withValues(alpha: 0.16),
                    blurRadius: 14,
                    offset: const Offset(0, 6),
                  ),
                ],
              ),
              child: SafeArea(
                bottom: false,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(20, 18, 20, 22),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      // Ảnh đại diện: chạm để đổi
                      _AvatarRecovery(
                        onRecover: () => _saveAvatar(
                          context,
                          () => RecoverablePhotoPicker.recover(
                            _avatarPhotoOwner,
                          ),
                        ),
                        child: Tooltip(
                          message: 'Chạm để đổi ảnh đại diện',
                          child: InkWell(
                            onTap: () => _uploadAvatar(context),
                            borderRadius: BorderRadius.circular(40),
                            child: Stack(
                              children: [
                                Container(
                                  width: 78,
                                  height: 78,
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    gradient: LinearGradient(
                                      begin: Alignment.topLeft,
                                      end: Alignment.bottomRight,
                                      colors: [
                                        roleColor,
                                        roleColor.withValues(alpha: 0.72),
                                      ],
                                    ),
                                    border: Border.all(
                                      color: Colors.white,
                                      width: 3,
                                    ),
                                    boxShadow: [
                                      BoxShadow(
                                        color: Colors.black.withValues(
                                          alpha: 0.18,
                                        ),
                                        blurRadius: 10,
                                        offset: const Offset(0, 4),
                                      ),
                                    ],
                                  ),
                                  child: _AvatarContent(
                                    url: me?['avatarUrl']?.toString(),
                                    initials: userInitials,
                                  ),
                                ),
                                Positioned(
                                  bottom: 0,
                                  right: 0,
                                  child: Container(
                                    width: 26,
                                    height: 26,
                                    decoration: BoxDecoration(
                                      color: const Color(0xFF10B981),
                                      shape: BoxShape.circle,
                                      border: Border.all(
                                        color: Colors.white,
                                        width: 2,
                                      ),
                                    ),
                                    child: const Icon(
                                      Icons.camera_alt_rounded,
                                      size: 13,
                                      color: Colors.white,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 12),
                      Text(
                        userName,
                        textAlign: TextAlign.center,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.w800,
                          fontSize: 18.5,
                          height: 1.25,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: 0.2),
                          borderRadius: BorderRadius.circular(20),
                          border: Border.all(
                            color: Colors.white.withValues(alpha: 0.28),
                          ),
                        ),
                        child: Text(
                          roleLabel,
                          style: const TextStyle(
                            color: Color(0xFFECFDF5),
                            fontSize: 11.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),

          // ─── Content ───
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Stats row - chỉ hiển thị cho Chủ trang trại và Nông dân, không hiển thị cho Kỹ thuật viên
                  if (provider.currentRole != 'TECHNICIAN') ...[
                    Row(
                      children: [
                        _buildStatCard(
                          'Trang Trại',
                          '${provider.farms.length}',
                          Icons.corporate_fare,
                          const Color(0xFF0B5E56),
                        ),
                        const SizedBox(width: 10),
                        _buildStatCard(
                          'Zone Canh Tác',
                          '${provider.zones.length}',
                          Icons.grid_view_rounded,
                          const Color(0xFF10B981),
                        ),
                        const SizedBox(width: 10),
                        _buildStatCard(
                          'Cảnh Báo',
                          '${provider.alerts.where((a) => !a.isAcknowledged).length}',
                          Icons.notifications_active,
                          const Color(0xFFDC2626),
                        ),
                      ],
                    ),
                    const SizedBox(height: 20),
                  ],

                  // Account Info
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Expanded(
                        child: _buildSectionHeader('THÔNG TIN TÀI KHOẢN'),
                      ),
                      const SizedBox(width: 8),
                      OutlinedButton.icon(
                        onPressed: () => _showEditProfileDialog(
                          context,
                          provider,
                          userName,
                          userPhoneRaw,
                        ),
                        icon: const Icon(
                          Icons.edit_outlined,
                          size: 14,
                          color: Color(0xFF047857),
                        ),
                        label: const Text(
                          'Chỉnh sửa',
                          style: TextStyle(
                            color: Color(0xFF047857),
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        style: OutlinedButton.styleFrom(
                          backgroundColor: const Color(0xFFECFDF5),
                          side: const BorderSide(color: Color(0xFFA7F3D0)),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 5,
                          ),
                          minimumSize: const Size(0, 32),
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(8),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  _buildInfoCard([
                    _infoItem(Icons.person_outline, 'Họ và tên', userName),
                    _infoItem(Icons.email_outlined, 'Email', userEmail),
                    _infoItem(Icons.phone_outlined, 'Điện thoại', userPhone),
                  ]),

                  const SizedBox(height: 16),

                  // Organization (ẩn với Kỹ thuật viên nền tảng vì không thuộc Tenant/Farm cố định)
                  if (provider.currentRole != 'TECHNICIAN') ...[
                    _buildSectionHeader('TỔ CHỨC / NÔNG TRẠI'),
                    const SizedBox(height: 10),
                    _buildInfoCard([
                      if (provider.tenantName != null)
                        _infoItem(
                          Icons.business_outlined,
                          'Tổ chức',
                          provider.tenantName!,
                        ),
                      _infoItem(
                        Icons.agriculture_outlined,
                        'Trang trại hiện tại',
                        provider.currentFarm.name,
                      ),
                      // Backend không trả ngày tạo tài khoản thì không hiện dòng trống "—".
                      if (me?['createdAtUtc'] != null)
                        _infoItem(
                          Icons.calendar_today_outlined,
                          'Tham gia từ',
                          _formatJoined(me?['createdAtUtc']?.toString()),
                        ),
                    ]),

                    const SizedBox(height: 16),
                  ],

                  // Role & Permissions – chỉ hiện switcher trong chế độ DEMO (khi chưa đăng nhập bằng tài khoản thật)
                  // Khi đăng nhập bằng JWT token thật thì role được xác thực bởi server và không cho đổi
                  if (!ApiService.isAuthenticated) ...[
                    _buildSectionHeader('VAI TRÒ & PHÂN QUYỀN'),
                    const SizedBox(height: 10),
                    Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(color: const Color(0xFFE2E8F0)),
                      ),
                      child: Column(
                        children: [
                          _roleOption(
                            context,
                            provider,
                            'OWNER',
                            'Chủ Trang Trại (Owner)',
                            'Toàn quyền: xem, điều khiển, quản lý tổ chức',
                            const Color(0xFF047857),
                            Icons.admin_panel_settings_outlined,
                          ),
                          const Divider(height: 16),
                          _roleOption(
                            context,
                            provider,
                            'FARMER',
                            'Nông Dân Thực Địa (Worker)',
                            'Giám sát, nhận thông báo và xem lịch tưới',
                            const Color(0xFFD97706),
                            Icons.agriculture_outlined,
                          ),
                          const Divider(height: 16),
                          _roleOption(
                            context,
                            provider,
                            'TECHNICIAN',
                            'Kỹ Thuật Viên IoT (Technician)',
                            'Cấp phát thiết bị, quét QR, gán node vào zone',
                            const Color(0xFF0284C7),
                            Icons.engineering_outlined,
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 16),
                  ] else ...[
                    _buildSectionHeader('VAI TRÒ & PHÂN QUYỀN'),
                    const SizedBox(height: 10),
                    Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(color: const Color(0xFFE2E8F0)),
                      ),
                      child: Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.all(10),
                            decoration: BoxDecoration(
                              color: roleColor.withValues(alpha: 0.12),
                              shape: BoxShape.circle,
                            ),
                            child: Icon(
                              Icons.verified_user,
                              color: roleColor,
                              size: 22,
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  roleLabel,
                                  style: TextStyle(
                                    fontWeight: FontWeight.w700,
                                    fontSize: 13.5,
                                    color: roleColor,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                const Text(
                                  'Vai trò được xác thực bởi hệ thống',
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    color: Color(0xFF64748B),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 10),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 9,
                              vertical: 4,
                            ),
                            decoration: BoxDecoration(
                              color: roleColor.withValues(alpha: 0.1),
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(
                                color: roleColor.withValues(alpha: 0.3),
                              ),
                            ),
                            child: Text(
                              'Đang dùng',
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                                color: roleColor,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 16),
                  ],

                  // Quick Actions
                  _buildSectionHeader('CÀI ĐẶT & TIỆN ÍCH'),
                  const SizedBox(height: 10),
                  _buildMenuItems(context, provider),

                  const SizedBox(height: 16),

                  // App version
                  Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: const Color(0xFFE2E8F0)),
                    ),
                    child: Column(
                      children: [
                        Row(
                          children: [
                            Container(
                              padding: const EdgeInsets.all(8),
                              decoration: BoxDecoration(
                                color: const Color(0xFFECFDF5),
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: const Icon(
                                Icons.eco,
                                color: Color(0xFF10B981),
                                size: 22,
                              ),
                            ),
                            const SizedBox(width: 12),
                            const Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'SmartFarm Mobile',
                                    style: TextStyle(
                                      fontWeight: FontWeight.bold,
                                      fontSize: 14,
                                    ),
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                  Text(
                                    'FA26SE108 • Capstone 2026',
                                    style: TextStyle(
                                      fontSize: 11,
                                      color: Color(0xFF64748B),
                                    ),
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 8),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 4,
                              ),
                              decoration: BoxDecoration(
                                color: const Color(0xFFF0F9FF),
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: const Text(
                                'v1.0.0',
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.bold,
                                  color: Color(0xFF0284C7),
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        const Divider(height: 1),
                        const SizedBox(height: 12),
                        const Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          children: [
                            _TechChip('Flutter 3.x'),
                            _TechChip('Provider'),
                            _TechChip('LoRa SX1278'),
                            _TechChip('MQTT Broker'),
                            _TechChip('TimescaleDB'),
                            _TechChip('Gemini AI'),
                            _TechChip('VietGAP'),
                          ],
                        ),
                      ],
                    ),
                  ),

                  const SizedBox(height: 20),

                  // Logout
                  SizedBox(
                    width: double.infinity,
                    child: OutlinedButton.icon(
                      onPressed: () => _showLogoutDialog(context),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: const Color(0xFFDC2626),
                        side: const BorderSide(color: Color(0xFFFCA5A5)),
                        padding: const EdgeInsets.symmetric(vertical: 14),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                      ),
                      icon: const Icon(Icons.logout, size: 18),
                      label: const Text(
                        'Đăng xuất',
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 14,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 30),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _TechChip extends StatelessWidget {
  final String label;
  const _TechChip(this.label);

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: const Color(0xFF0B5E56).withValues(alpha: 0.06),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(
          color: const Color(0xFF0B5E56).withValues(alpha: 0.12),
        ),
      ),
      child: Text(
        label,
        style: const TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w600,
          color: Color(0xFF0B5E56),
        ),
      ),
    );
  }
}
