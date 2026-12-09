part of '../profile_screen.dart';

extension _ProfileScreenDialogs on ProfileScreen {
  void _showLogoutDialog(BuildContext context) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: const Row(
          children: [
            Icon(Icons.logout, color: Color(0xFFDC2626)),
            SizedBox(width: 8),
            Text('Đăng xuất', style: TextStyle(fontWeight: FontWeight.bold)),
          ],
        ),
        content: const Text(
          'Bạn có chắc muốn đăng xuất khỏi SmartFarm?',
          style: TextStyle(fontSize: 14),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text(
              'Hủy',
              style: TextStyle(color: Color(0xFF64748B)),
            ),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFFDC2626),
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
              ),
            ),
            onPressed: () async {
              final messenger = ScaffoldMessenger.of(context);
              Navigator.pop(ctx);
              try {
                await ApiService.logout();
              } catch (_) {
                try {
                  await ApiService.clearTokens();
                } catch (e) {
                  if (context.mounted) {
                    messenger.showSnackBar(
                      SnackBar(
                        content: Text(
                          'Không thể xóa phiên đăng nhập: ${userFacingError(e)}',
                        ),
                        backgroundColor: const Color(0xFFDC2626),
                      ),
                    );
                  }
                  return;
                }
              }
              if (context.mounted) {
                Provider.of<FarmProvider>(context, listen: false).resetState();
                Navigator.of(context).pushAndRemoveUntil(
                  MaterialPageRoute(builder: (_) => const AppEntryPoint()),
                  (route) => false,
                );
                messenger.showSnackBar(
                  const SnackBar(
                    content: Text('Đã đăng xuất khỏi tài khoản thành công'),
                    backgroundColor: Color(0xFF0B5E56),
                  ),
                );
              }
            },
            child: const Text('Đăng xuất'),
          ),
        ],
      ),
    );
  }

  void _showEditProfileDialog(
    BuildContext context,
    FarmProvider provider,
    String currentName,
    String currentPhone,
  ) {
    final nameCtrl = TextEditingController(text: currentName);
    final phoneCtrl = TextEditingController(text: currentPhone);
    bool isSaving = false;

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (dialogCtx, setState) => AlertDialog(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
          title: const Row(
            children: [
              Icon(Icons.manage_accounts, color: Color(0xFF10B981)),
              SizedBox(width: 8),
              Text(
                'Cập Nhật Hồ Sơ',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
              ),
            ],
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Họ và tên:',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.bold,
                  color: Color(0xFF334155),
                ),
              ),
              const SizedBox(height: 4),
              TextField(
                controller: nameCtrl,
                decoration: InputDecoration(
                  hintText: 'Nhập họ và tên đầy đủ...',
                  isDense: true,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                  prefixIcon: const Icon(Icons.person, size: 18),
                ),
                style: const TextStyle(fontSize: 13),
              ),
              const SizedBox(height: 12),
              const Text(
                'Số điện thoại:',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.bold,
                  color: Color(0xFF334155),
                ),
              ),
              const SizedBox(height: 4),
              TextField(
                controller: phoneCtrl,
                keyboardType: TextInputType.phone,
                decoration: InputDecoration(
                  hintText: 'Ví dụ: 0912345678',
                  isDense: true,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                  prefixIcon: const Icon(Icons.phone, size: 18),
                ),
                style: const TextStyle(fontSize: 13),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: isSaving ? null : () => Navigator.pop(ctx),
              child: const Text('Hủy'),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF047857),
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(8),
                ),
              ),
              onPressed: isSaving
                  ? null
                  : () async {
                      final name = nameCtrl.text.trim();
                      if (name.length < 2 || name.length > 100) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(
                            content: Text('Họ và tên phải từ 2 đến 100 ký tự'),
                          ),
                        );
                        return;
                      }
                      final phone = phoneCtrl.text.trim();
                      if (phone.isNotEmpty) {
                        final digits = phone.replaceAll(RegExp(r'\D'), '');
                        if (phone.length > 20 ||
                            !RegExp(r'^[0-9+() -]+$').hasMatch(phone) ||
                            digits.length < 9 ||
                            digits.length > 15) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(
                              content: Text(
                                'Số điện thoại không hợp lệ (9-15 chữ số)',
                              ),
                            ),
                          );
                          return;
                        }
                      }
                      setState(() => isSaving = true);
                      final bool ok;
                      try {
                        ok = await provider.updateProfile(
                          fullName: name,
                          phone: phone.isEmpty ? null : phone,
                        );
                      } catch (e) {
                        // Giữ hộp thoại và nội dung đã nhập để thử lại.
                        if (ctx.mounted) setState(() => isSaving = false);
                        if (context.mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content: Text(
                                'Không thể cập nhật hồ sơ: ${userFacingError(e)}',
                              ),
                              backgroundColor: Colors.red,
                            ),
                          );
                        }
                        return;
                      }
                      if (context.mounted) {
                        if (ctx.mounted) Navigator.pop(ctx);
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text(
                              ok
                                  ? 'Cập nhật hồ sơ thành công!'
                                  : 'Không thể cập nhật hồ sơ, vui lòng thử lại',
                            ),
                            backgroundColor: ok
                                ? const Color(0xFF047857)
                                : Colors.red,
                          ),
                        );
                      }
                    },
              child: isSaving
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Colors.white,
                      ),
                    )
                  : const Text('Lưu Thay Đổi'),
            ),
          ],
        ),
      ),
    ).then((_) => disposeControllersLater([nameCtrl, phoneCtrl]));
  }
}
