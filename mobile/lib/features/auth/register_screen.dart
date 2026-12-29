import '../../core/theme/app_theme.dart';
import 'package:flutter/material.dart';
import '../../core/services/api_service.dart';
import '../../core/utils/export_utils.dart';
import '../../core/utils/user_error.dart';

/// Đăng ký tài khoản. Giống web: đăng ký xong KHÔNG tự đăng nhập mà quay về màn đăng nhập; email đã đăng ký được trả về qua
/// `Navigator.pop`, để màn đăng nhập hiện thông báo thành công và điền sẵn email.
class RegisterScreen extends StatefulWidget {
  /// Giữ lại để tương thích; không còn được gọi (không tự đăng nhập sau khi đăng ký).
  final VoidCallback? onRegisterSuccess;
  const RegisterScreen({super.key, this.onRegisterSuccess});

  @override
  State<RegisterScreen> createState() => _RegisterScreenState();
}

class _RegisterScreenState extends State<RegisterScreen> {
  final _emailCtrl = TextEditingController();
  final _nameCtrl = TextEditingController();
  final _phoneCtrl = TextEditingController();
  final _passwordCtrl = TextEditingController();
  final _confirmPasswordCtrl = TextEditingController();
  String _selectedRole = 'Farmer'; // Farmer, FarmOwner
  bool _obscurePassword = true;
  bool _obscureConfirm = true;
  bool _isLoading = false;
  String? _errorMessage;

  @override
  void dispose() {
    _emailCtrl.dispose();
    _nameCtrl.dispose();
    _phoneCtrl.dispose();
    _passwordCtrl.dispose();
    _confirmPasswordCtrl.dispose();
    super.dispose();
  }

  Future<void> _handleRegister() async {
    if (_isLoading) return;
    final email = _emailCtrl.text.trim();
    final name = _nameCtrl.text.trim();
    final phone = _phoneCtrl.text.trim();
    final password = _passwordCtrl.text;
    final confirm = _confirmPasswordCtrl.text;

    if (email.isEmpty || name.isEmpty || password.isEmpty) {
      setState(
        () =>
            _errorMessage = 'Vui lòng điền đầy đủ các thông tin bắt buộc (*).',
      );
      return;
    }

    if (name.length < 2 || name.length > 150) {
      setState(() => _errorMessage = 'Họ và tên phải có từ 2 đến 150 ký tự.');
      return;
    }

    final emailRegex = RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$');
    if (!emailRegex.hasMatch(email)) {
      setState(
        () => _errorMessage =
            'Email không hợp lệ. Vui lòng nhập đúng định dạng (VD: ten@trangtrai.vn).',
      );
      return;
    }

    if (phone.isNotEmpty) {
      final digits = phone.replaceAll(RegExp(r'\D'), '');
      if (phone.length > 20 ||
          !RegExp(r'^[0-9+() -]+$').hasMatch(phone) ||
          digits.length < 9 ||
          digits.length > 15) {
        setState(
          () => _errorMessage = 'Số điện thoại không hợp lệ (9-15 chữ số).',
        );
        return;
      }
    }

    final passErr = validateStrongPassword(password);
    if (passErr != null) {
      setState(() => _errorMessage = passErr);
      return;
    }

    if (password != confirm) {
      setState(() => _errorMessage = 'Mật khẩu xác nhận không khớp.');
      return;
    }

    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    try {
      final res = await ApiService.register(
        email: email,
        fullName: name,
        phone: phone.isNotEmpty ? phone : null,
        password: password,
        role: _selectedRole,
      );

      if (!mounted) return;

      if (res != null && !res.containsKey('error')) {
        // Như web: về màn đăng nhập với email đã đăng ký, người dùng tự nhập mật khẩu.
        Navigator.pop(context, email);
      } else {
        final err = userFacingError(res?['message'] ?? 'Đăng ký thất bại');
        setState(() => _errorMessage = 'Lỗi đăng ký: $err');
      }
    } catch (e) {
      if (mounted)
        setState(() => _errorMessage = 'Lỗi hệ thống: ${userFacingError(e)}');
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.farmCanvas,
      appBar: AppBar(
        backgroundColor: AppColors.farmCanvas,
        elevation: 0,
        foregroundColor: AppColors.ink,
        title: const Text(
          'Đăng Ký Tài Khoản',
          style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
        ),
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
          child: Container(
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: const Color(0xFFDCECE6)),
              boxShadow: [
                BoxShadow(
                  color: const Color(0xFF0F172A).withValues(alpha: 0.04),
                  blurRadius: 12,
                  offset: const Offset(0, 4),
                ),
              ],
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Header title
                const Text(
                  'Tham gia Mạng lưới SmartFarm IoT',
                  style: TextStyle(
                    color: Color(0xFF0F172A),
                    fontSize: 19,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 6),
                const Text(
                  'Quản lý vi khí hậu, trạm cảm biến LoRa và trợ lý AI nông học chuyên sâu',
                  style: TextStyle(
                    color: Color(0xFF475569),
                    fontSize: 12.5,
                    height: 1.4,
                  ),
                ),
                const SizedBox(height: 20),

                // Error Message
                if (_errorMessage != null)
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(12),
                    margin: const EdgeInsets.only(bottom: 16),
                    decoration: BoxDecoration(
                      color: const Color(0xFFFEF2F2),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: const Color(0xFFFECACA)),
                    ),
                    child: Row(
                      children: [
                        const Icon(
                          Icons.error_outline,
                          color: Color(0xFFDC2626),
                          size: 18,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            _errorMessage!,
                            style: const TextStyle(
                              color: Color(0xFFB91C1C),
                              fontSize: 12,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),

                // Role Selector
                _buildLabel('Vai trò trong hệ thống (*)'),
                const SizedBox(height: 6),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  decoration: BoxDecoration(
                    color: const Color(0xFFF6FBF9),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: const Color(0xFFC5DDD4)),
                  ),
                  child: DropdownButtonHideUnderline(
                    child: DropdownButton<String>(
                      value: _selectedRole,
                      isExpanded: true,
                      dropdownColor: Colors.white,
                      icon: const Icon(
                        Icons.keyboard_arrow_down,
                        color: Color(0xFF0B5E56),
                      ),
                      items: const [
                        DropdownMenuItem(
                          value: 'Farmer',
                          child: Text(
                            '👤 Nông dân',
                            style: TextStyle(
                              color: Color(0xFF0F172A),
                              fontSize: 13.5,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ),
                        DropdownMenuItem(
                          value: 'FarmOwner',
                          child: Text(
                            '👑 Chủ trang trại',
                            style: TextStyle(
                              color: Color(0xFF0F172A),
                              fontSize: 13.5,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ),
                      ],
                      onChanged: (val) {
                        if (val != null) setState(() => _selectedRole = val);
                      },
                    ),
                  ),
                ),
                const SizedBox(height: 6),
                const Text(
                  'Lưu ý: Tài khoản Kỹ thuật viên do quản trị hệ thống cấp, không áp dụng đăng ký công khai.',
                  style: TextStyle(color: Color(0xFF64748B), fontSize: 11.5),
                ),

                const SizedBox(height: 14),
                _buildLabel('Họ và tên (*)'),
                const SizedBox(height: 6),
                _buildTextField(
                  controller: _nameCtrl,
                  hint: 'VD: Nguyễn Văn Bình',
                  icon: Icons.person_outline,
                ),

                const SizedBox(height: 14),
                _buildLabel('Email đăng nhập (*)'),
                const SizedBox(height: 6),
                _buildTextField(
                  controller: _emailCtrl,
                  hint: 'VD: ten@trangtrai.vn',
                  icon: Icons.email_outlined,
                  keyboardType: TextInputType.emailAddress,
                ),

                const SizedBox(height: 14),
                _buildLabel('Số điện thoại liên hệ'),
                const SizedBox(height: 6),
                _buildTextField(
                  controller: _phoneCtrl,
                  hint: 'VD: 0988 123 456',
                  icon: Icons.phone_outlined,
                  keyboardType: TextInputType.phone,
                ),

                const SizedBox(height: 14),
                _buildLabel('Mật khẩu (*)'),
                const SizedBox(height: 6),
                _buildTextField(
                  controller: _passwordCtrl,
                  hint: 'VD: MatKhau#123',
                  icon: Icons.lock_outline,
                  obscureText: _obscurePassword,
                  onChanged: (_) => setState(() {}),
                  suffixIcon: IconButton(
                    tooltip: 'Hiện hoặc ẩn mật khẩu',
                    icon: Icon(
                      _obscurePassword
                          ? Icons.visibility_off
                          : Icons.visibility,
                      color: const Color(0xFF64748B),
                      size: 18,
                    ),
                    onPressed: () =>
                        setState(() => _obscurePassword = !_obscurePassword),
                  ),
                ),
                const SizedBox(height: 8),
                _buildPasswordChecklist(_passwordCtrl.text),

                const SizedBox(height: 14),
                _buildLabel('Xác nhận mật khẩu (*)'),
                const SizedBox(height: 6),
                _buildTextField(
                  controller: _confirmPasswordCtrl,
                  hint: '••••••••',
                  icon: Icons.lock_reset_outlined,
                  obscureText: _obscureConfirm,
                  suffixIcon: IconButton(
                    tooltip: 'Hiện hoặc ẩn mật khẩu',
                    icon: Icon(
                      _obscureConfirm ? Icons.visibility_off : Icons.visibility,
                      color: const Color(0xFF64748B),
                      size: 18,
                    ),
                    onPressed: () =>
                        setState(() => _obscureConfirm = !_obscureConfirm),
                  ),
                ),

                const SizedBox(height: 24),

                // Submit Button
                SizedBox(
                  width: double.infinity,
                  height: 48,
                  child: ElevatedButton(
                    onPressed: _isLoading ? null : _handleRegister,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF0B5E56),
                      foregroundColor: Colors.white,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                      elevation: 0,
                    ),
                    child: _isLoading
                        ? const SizedBox(
                            width: 20,
                            height: 20,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Colors.white,
                            ),
                          )
                        : const Text(
                            'Đăng Ký Tài Khoản',
                            style: TextStyle(
                              fontSize: 14.5,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                  ),
                ),

                const SizedBox(height: 12),
                Center(
                  child: TextButton(
                    onPressed: () => Navigator.pop(context),
                    child: const Text(
                      'Đã có tài khoản? Đăng nhập ngay',
                      style: TextStyle(
                        color: Color(0xFF047857),
                        fontSize: 13,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildLabel(String text) {
    return Text(
      text,
      style: const TextStyle(
        fontSize: 12.5,
        fontWeight: FontWeight.w600,
        color: Color(0xFF334155),
        letterSpacing: 0.1,
      ),
    );
  }

  Widget _buildPasswordChecklist(String password) {
    final rules = <(String, bool)>[
      ('Ít nhất 8 ký tự', password.length >= 8),
      ('Chữ hoa (A–Z)', RegExp(r'[A-Z]').hasMatch(password)),
      ('Chữ thường (a–z)', RegExp(r'[a-z]').hasMatch(password)),
      ('Chữ số (0–9)', RegExp(r'[0-9]').hasMatch(password)),
      ('Ký tự đặc biệt (@#\$!...)', RegExp(r'[^A-Za-z0-9]').hasMatch(password)),
    ];
    return Wrap(
      spacing: 8,
      runSpacing: 4,
      children: [
        for (final (label, met) in rules)
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                met ? Icons.check_circle : Icons.radio_button_unchecked,
                size: 14,
                color: met ? const Color(0xFF047857) : const Color(0xFF94A3B8),
              ),
              const SizedBox(width: 4),
              Text(
                label,
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: met ? FontWeight.w600 : FontWeight.normal,
                  color: met
                      ? const Color(0xFF047857)
                      : const Color(0xFF64748B),
                ),
              ),
            ],
          ),
      ],
    );
  }

  Widget _buildTextField({
    required TextEditingController controller,
    required String hint,
    required IconData icon,
    bool obscureText = false,
    TextInputType? keyboardType,
    Widget? suffixIcon,
    ValueChanged<String>? onChanged,
  }) {
    return TextField(
      controller: controller,
      obscureText: obscureText,
      keyboardType: keyboardType,
      onChanged: onChanged,
      style: const TextStyle(fontSize: 14, color: Color(0xFF0F172A)),
      decoration: InputDecoration(
        hintText: hint,
        hintStyle: const TextStyle(color: Color(0xFF64748B), fontSize: 13),
        prefixIcon: Icon(icon, size: 18, color: const Color(0xFF0B5E56)),
        suffixIcon: suffixIcon,
        filled: true,
        fillColor: const Color(0xFFF6FBF9),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: Color(0xFFC5DDD4)),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: Color(0xFFC5DDD4)),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: Color(0xFF0B5E56), width: 1.6),
        ),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 14,
          vertical: 14,
        ),
      ),
    );
  }
}
