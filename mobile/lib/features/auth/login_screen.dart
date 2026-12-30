import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../core/services/api_service.dart';
import 'register_screen.dart';
import 'password_screens.dart';
import '../../core/utils/user_error.dart';

const _green = Color(0xFF047857);
const _rememberedEmailKey = 'login_remembered_email';

/// Màn đăng nhập, bố cục và hành vi theo trang `LoginPage` của web: khối thương hiệu xanh, form "Đăng nhập Hệ thống",
/// ghi nhớ email, Quên mật khẩu / Đăng ký, thông báo thành công sau khi đăng ký hoặc đặt lại mật khẩu (kèm điền sẵn email),
/// và thông báo lỗi lấy từ backend.
class LoginScreen extends StatefulWidget {
  final VoidCallback onLoginSuccess;

  /// Điền sẵn email và hiện thông báo thành công (sau khi đăng ký) như `location.state` của web.
  final String? initialEmail;
  final String? initialMessage;
  final bool showServerPicker;
  const LoginScreen({
    super.key,
    required this.onLoginSuccess,
    this.initialEmail,
    this.initialMessage,
    this.showServerPicker = ApiService.debugServerPickerEnabled,
  });

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  late final TextEditingController _emailCtrl;
  late final TextEditingController _passwordCtrl;
  bool _obscurePassword = true;
  bool _remember = true;
  bool _isLoading = false;
  String? _errorMessage;
  String? _successMessage;

  @override
  void initState() {
    super.initState();
    final fromRegister = widget.initialEmail != null;
    _emailCtrl = TextEditingController(text: widget.initialEmail ?? '');
    _passwordCtrl = TextEditingController();
    _successMessage = widget.initialMessage;
    if (!fromRegister) _loadRememberedEmail();
  }

  @override
  void dispose() {
    _emailCtrl.dispose();
    _passwordCtrl.dispose();
    super.dispose();
  }

  /// "Ghi nhớ": chỉ nhớ email (không bao giờ lưu mật khẩu) để lần sau điền sẵn.
  Future<void> _loadRememberedEmail() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final saved = prefs.getString(_rememberedEmailKey);
      if (!mounted) return;
      if (saved != null && saved.isNotEmpty) {
        setState(() {
          _emailCtrl.text = saved;
          _passwordCtrl.text = '';
          _remember = true;
        });
      }
    } catch (_) {}
  }

  Future<void> _saveRememberedEmail(String email) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (_remember) {
        await prefs.setString(_rememberedEmailKey, email);
      } else {
        await prefs.remove(_rememberedEmailKey);
      }
    } catch (_) {}
  }

  Future<void> _selectBackend(String url) async {
    if (_isLoading || url == ApiService.baseUrl) return;
    setState(() => _isLoading = true);
    try {
      await ApiService.saveDebugBaseUrl(url);
      if (!mounted) return;
      _passwordCtrl.clear();
      setState(() {
        _errorMessage = null;
        _successMessage = null;
      });
    } catch (_) {
      if (mounted)
        setState(() => _errorMessage = 'Không lưu được địa chỉ máy chủ.');
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Future<void> _login() async {
    if (_isLoading) return;
    final email = _emailCtrl.text.trim();
    final password = _passwordCtrl.text;
    if (email.isEmpty || password.isEmpty) {
      setState(() {
        _successMessage = null;
        _errorMessage = email.isEmpty
            ? 'Vui lòng nhập email và mật khẩu.'
            : 'Vui lòng nhập mật khẩu.';
      });
      return;
    }
    setState(() {
      _isLoading = true;
      _errorMessage = null;
      _successMessage = null;
    });
    try {
      final result = await ApiService.login(email, password);
      if (!mounted) return;
      if (result != null && !result.containsKey('error')) {
        await _saveRememberedEmail(email);
        if (!mounted) return;
        widget.onLoginSuccess();
        if (Navigator.canPop(context)) {
          Navigator.pop(context);
        }
      } else if (result != null && result['error'] == 'unsupported_role') {
        setState(
          () => _errorMessage =
              result['message']?.toString() ?? 'Vai trò không được hỗ trợ.',
        );
      } else if (result != null && result['error'] == 'network') {
        final netMsg = result['message']?.toString() ?? '';
        final friendly = userFacingError(netMsg);
        setState(() {
          _errorMessage = friendly;
        });
      } else {
        final statusCode = result?['error'];
        // Như web: ưu tiên lý do cụ thể của backend (vd. tài khoản bị khóa tạm thời); không có thì dùng câu mặc định.
        final detail = result?['detail']?.toString();
        if (detail != null && detail.isNotEmpty) {
          setState(() => _errorMessage = detail);
        } else if (statusCode == 401 || statusCode == 400) {
          setState(
            () => _errorMessage =
                'Đăng nhập thất bại. Vui lòng kiểm tra email và mật khẩu.',
          );
        } else {
          setState(
            () => _errorMessage =
                'Đăng nhập thất bại (mã lỗi: $statusCode). Vui lòng thử lại.',
          );
        }
      }
    } catch (e) {
      if (mounted) {
        setState(() => _errorMessage = 'Lỗi hệ thống: ${userFacingError(e)}');
      }
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  static const _demoAccounts = [
    (
      label: 'Chủ trang trại',
      email: 'owner@smartfarm.demo',
      icon: Icons.agriculture_outlined,
    ),
    (
      label: 'Nông dân',
      email: 'farmer@smartfarm.demo',
      icon: Icons.person_outline_rounded,
    ),
    (
      label: 'Kỹ thuật viên',
      email: 'technician@smartfarm.demo',
      icon: Icons.engineering_outlined,
    ),
  ];

  Future<void> _quickLogin(String email) async {
    if (_isLoading) return;
    _emailCtrl.text = email;
    _passwordCtrl.text = 'Demo@12345';
    await _login();
  }

  /// Quên mật khẩu: đặt lại xong thì điền sẵn email, xóa mật khẩu và báo thành công (như `onSuccessReset` của web).
  Future<void> _openForgotPassword() async {
    final resetEmail = await Navigator.push<String>(
      context,
      MaterialPageRoute(builder: (_) => const ForgotPasswordScreen()),
    );
    if (!mounted || resetEmail == null) return;
    setState(() {
      if (resetEmail.isNotEmpty) _emailCtrl.text = resetEmail;
      _passwordCtrl.text = '';
      _errorMessage = null;
      _successMessage =
          'Đặt lại mật khẩu thành công! Hãy nhập mật khẩu mới để đăng nhập.';
    });
  }

  /// Đăng ký: xong thì điền sẵn email, xóa mật khẩu và báo thành công (như `registeredEmail` của web).
  Future<void> _openRegister() async {
    final email = await Navigator.push<String>(
      context,
      MaterialPageRoute(builder: (_) => const RegisterScreen()),
    );
    if (!mounted || email == null) return;
    setState(() {
      _emailCtrl.text = email;
      _passwordCtrl.text = '';
      _errorMessage = null;
      _successMessage =
          'Đăng ký tài khoản thành công! Hãy nhập mật khẩu của bạn để đăng nhập.';
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: LayoutBuilder(
            builder: (context, constraints) {
              final isWide = constraints.maxWidth >= 768;
              if (isWide) {
                return SingleChildScrollView(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 24,
                    vertical: 24,
                  ),
                  child: Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 880),
                      child: Container(
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(24),
                          border: Border.all(color: const Color(0xFFE2E8F0)),
                          boxShadow: [
                            BoxShadow(
                              color: Colors.black.withValues(alpha: 0.08),
                              blurRadius: 24,
                              offset: const Offset(0, 8),
                            ),
                          ],
                        ),
                        clipBehavior: Clip.antiAlias,
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(flex: 5, child: _brandCardDesktop()),
                            Expanded(
                              flex: 6,
                              child: Padding(
                                padding: const EdgeInsets.all(28),
                                child: _formContent(isWide: true),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                );
              }

              // Giao diện Mobile / Màn hình hẹp (< 768px): Header gọn gàng + Card đăng nhập
              return SingleChildScrollView(
                keyboardDismissBehavior:
                    ScrollViewKeyboardDismissBehavior.onDrag,
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 16,
                ),
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 440),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        _brandCardMobile(),
                        const SizedBox(height: 12),
                        _formCardMobile(),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }

  /// Banner thương hiệu tinh gọn cho mobile: vừa vặn khung nhìn, không chiếm quá nhiều diện tích.
  Widget _brandCardMobile() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [Color(0xFF0A634C), _green, Color(0xFF059669)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(20),
        boxShadow: [
          BoxShadow(
            color: _green.withValues(alpha: 0.25),
            blurRadius: 14,
            offset: const Offset(0, 5),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.2),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: Colors.white.withValues(alpha: 0.35),
                  ),
                ),
                child: const Icon(Icons.eco, color: Colors.white, size: 22),
              ),
              const SizedBox(width: 10),
              const Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'SmartFarm',
                      style: TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w800,
                        color: Colors.white,
                        letterSpacing: -0.2,
                      ),
                    ),
                    SizedBox(height: 2),
                    Text(
                      'Nền tảng Quản lý Nông nghiệp Thông minh Tích hợp AI',
                      style: TextStyle(
                        fontSize: 11.5,
                        color: Color(0xFFD1FAE5),
                        fontWeight: FontWeight.w600,
                      ),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 6,
            runSpacing: 4,
            children: [
              _chipBadge(Icons.shield_outlined, 'Bảo mật dữ liệu'),
              _chipBadge(Icons.sensors, 'Cảm biến không dây'),
              _chipBadge(Icons.auto_awesome, 'AI Nông học Gemini'),
            ],
          ),
        ],
      ),
    );
  }

  Widget _chipBadge(IconData icon, String text) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3.5),
    decoration: BoxDecoration(
      color: Colors.white.withValues(alpha: 0.16),
      borderRadius: BorderRadius.circular(20),
      border: Border.all(color: Colors.white.withValues(alpha: 0.25)),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 12, color: const Color(0xFF6EE7B7)),
        const SizedBox(width: 4),
        Text(
          text,
          style: const TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w600,
            color: Color(0xFFECFDF5),
          ),
        ),
      ],
    ),
  );

  /// Cột thương hiệu của web (Desktop / Màn hình rộng): logo, tiêu đề, mô tả và ba điểm nổi bật.
  Widget _brandCardDesktop() {
    Widget bullet(String text) => Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(Icons.verified_user, size: 16, color: Color(0xFF6EE7B7)),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              text,
              style: const TextStyle(
                fontSize: 12.5,
                color: Color(0xFFD1FAE5),
                height: 1.35,
              ),
            ),
          ),
        ],
      ),
    );
    return Container(
      padding: const EdgeInsets.all(28),
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          colors: [_green, Color(0xFF059669), Color(0xFF0A634C)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(9),
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.2),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: Colors.white.withValues(alpha: 0.3),
                      ),
                    ),
                    child: const Icon(Icons.eco, color: Colors.white, size: 24),
                  ),
                  const SizedBox(width: 10),
                  const Flexible(
                    child: Text(
                      'SmartFarm',
                      style: TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.w800,
                        color: Colors.white,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 20),
              const Text(
                'Nền tảng Quản lý Nông nghiệp Thông minh Tích hợp AI',
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w800,
                  color: Colors.white,
                  height: 1.3,
                ),
              ),
              const SizedBox(height: 10),
              const Text(
                'Kết nối cảm biến ngoài vườn qua sóng LoRa tầm xa, tự động điều khiển tưới và vi khí hậu theo từng giai đoạn cây trồng cùng Trợ lý AI Nông học.',
                style: TextStyle(
                  fontSize: 12.5,
                  color: Color(0xFFD1FAE5),
                  height: 1.5,
                ),
              ),
              const SizedBox(height: 12),
              bullet('Dữ liệu từng trang trại tách biệt và bảo mật tuyệt đối'),
              bullet(
                'Điều khiển tưới và vi khí hậu tự động theo giai đoạn cây trồng',
              ),
              bullet('Tư vấn Nông học AI theo tiêu chuẩn VietGAP/GlobalGAP'),
            ],
          ),
          Container(
            padding: const EdgeInsets.only(top: 14),
            decoration: BoxDecoration(
              border: Border(
                top: BorderSide(color: Colors.white.withValues(alpha: 0.2)),
              ),
            ),
            width: double.infinity,
            child: const Text(
              'SmartFarm Enterprise Platform © 2026. All rights reserved.',
              style: TextStyle(fontSize: 12, color: Color(0xFFA7F3D0)),
            ),
          ),
        ],
      ),
    );
  }

  Widget _banner({
    required String text,
    required IconData icon,
    required Color bg,
    required Color border,
    required Color fg,
  }) => Semantics(
    liveRegion: true,
    child: Container(
      width: double.infinity,
      margin: const EdgeInsets.only(top: 14),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: border),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 16, color: fg),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              text,
              style: TextStyle(fontSize: 12.5, color: fg, height: 1.4),
            ),
          ),
        ],
      ),
    ),
  );

  Widget _formCardMobile() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 22),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: const Color(0xFFE2E8F0)),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF0F172A).withValues(alpha: 0.06),
            blurRadius: 20,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: _formContent(isWide: false),
    );
  }

  Widget _formContent({required bool isWide}) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Đăng nhập Hệ thống',
                    style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w800,
                      color: Color(0xFF0F172A),
                    ),
                  ),
                  SizedBox(height: 2),
                  Text(
                    'Nhập tài khoản của bạn để truy cập không gian làm việc',
                    style: TextStyle(fontSize: 12.5, color: Color(0xFF64748B)),
                  ),
                ],
              ),
            ),
            TextButton(
              onPressed: _isLoading ? null : _openRegister,
              style: TextButton.styleFrom(
                foregroundColor: _green,
                minimumSize: const Size(44, 44),
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 8,
                ),
              ),
              child: const Text(
                'Đăng ký ngay',
                style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700),
              ),
            ),
          ],
        ),
        if (_successMessage != null)
          _banner(
            text: _successMessage!,
            icon: Icons.check_circle,
            bg: const Color(0xFFECFDF5),
            border: const Color(0xFFA7F3D0),
            fg: const Color(0xFF065F46),
          ),
        if (_errorMessage != null)
          _banner(
            text: _errorMessage!,
            icon: Icons.error_outline,
            bg: const Color(0xFFFFF1F2),
            border: const Color(0xFFFECDD3),
            fg: const Color(0xFFBE123C),
          ),
        const SizedBox(height: 18),
        AutofillGroup(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _label('Email / Tên đăng nhập'),
              const SizedBox(height: 6),
              _field(
                controller: _emailCtrl,
                hint: 'tenban@example.com',
                icon: Icons.mail_outline,
                keyboardType: TextInputType.emailAddress,
                textInputAction: TextInputAction.next,
                autofillHints: const [
                  AutofillHints.email,
                  AutofillHints.username,
                ],
              ),
              const SizedBox(height: 14),
              _label('Mật khẩu'),
              const SizedBox(height: 6),
              _field(
                controller: _passwordCtrl,
                hint: 'Nhập mật khẩu',
                icon: Icons.vpn_key_outlined,
                obscureText: _obscurePassword,
                textInputAction: TextInputAction.done,
                autofillHints: const [AutofillHints.password],
                onSubmitted: (_) => _login(),
                suffixIcon: IconButton(
                  tooltip: _obscurePassword ? 'Hiện mật khẩu' : 'Ẩn mật khẩu',
                  icon: Icon(
                    _obscurePassword
                        ? Icons.visibility_outlined
                        : Icons.visibility_off_outlined,
                    color: const Color(0xFF64748B),
                    size: 20,
                  ),
                  onPressed: () =>
                      setState(() => _obscurePassword = !_obscurePassword),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        SizedBox(
          width: double.infinity,
          child: Wrap(
            spacing: 12,
            runSpacing: 6,
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Semantics(
                checked: _remember,
                child: InkWell(
                  onTap: _isLoading
                      ? null
                      : () => setState(() => _remember = !_remember),
                  borderRadius: BorderRadius.circular(8),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      vertical: 13,
                      horizontal: 4,
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        SizedBox(
                          width: 22,
                          height: 22,
                          child: ExcludeSemantics(
                            child: IgnorePointer(
                              child: Checkbox(
                                value: _remember,
                                activeColor: _green,
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(4),
                                ),
                                materialTapTargetSize:
                                    MaterialTapTargetSize.shrinkWrap,
                                visualDensity: VisualDensity.compact,
                                onChanged: _isLoading
                                    ? null
                                    : (v) => setState(
                                        () => _remember = v ?? false,
                                      ),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                        const Text(
                          'Ghi nhớ',
                          style: TextStyle(
                            fontSize: 12.5,
                            color: Color(0xFF475569),
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.only(left: 4),
                child: Wrap(
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Material(
                      type: MaterialType.transparency,
                      child: InkWell(
                        borderRadius: BorderRadius.circular(8),
                        onTap: _isLoading ? null : _openForgotPassword,
                        child: const Padding(
                          padding: EdgeInsets.symmetric(
                            horizontal: 4,
                            vertical: 15,
                          ),
                          child: Text(
                            'Quên mật khẩu?',
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w700,
                              color: Color(0xFFB45309),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        if (kDebugMode && widget.showServerPicker) ...[
          _label('Máy chủ đăng nhập'),
          Wrap(
            spacing: 8,
            children: [
              for (final (label, url) in [
                ('Local', ApiService.debugLocalBaseUrl),
                ('Deployment', ApiService.defaultBaseUrl),
              ])
                ChoiceChip(
                  label: Text(
                    label,
                    style: const TextStyle(
                      fontFamily: 'sans-serif',
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 0,
                    ),
                  ),
                  materialTapTargetSize: MaterialTapTargetSize.padded,
                  selected: ApiService.baseUrl == url,
                  onSelected: _isLoading ? null : (_) => _selectBackend(url),
                ),
            ],
          ),
          Text(ApiService.baseUrl, style: const TextStyle(fontSize: 12)),
          const SizedBox(height: 12),
        ],
        SizedBox(
          width: double.infinity,
          child: ElevatedButton(
            onPressed: _isLoading ? null : _login,
            style: ElevatedButton.styleFrom(
              minimumSize: const Size.fromHeight(50),
              backgroundColor: _green,
              foregroundColor: Colors.white,
              disabledBackgroundColor: _green.withValues(alpha: 0.6),
              disabledForegroundColor: Colors.white,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
              ),
              elevation: 2,
              shadowColor: _green.withValues(alpha: 0.35),
            ),
            child: _isLoading
                ? const Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(
                          color: Colors.white,
                          strokeWidth: 2.4,
                        ),
                      ),
                      SizedBox(width: 10),
                      Flexible(
                        child: Text(
                          'Đang xác thực...',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 14.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ],
                  )
                : const Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Flexible(
                        child: Text(
                          'Đăng nhập ngay',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 14.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      SizedBox(width: 6),
                      Icon(Icons.arrow_forward, size: 17),
                    ],
                  ),
          ),
        ),
        if (kDebugMode && widget.showServerPicker) ...[
          const SizedBox(height: 16),
          const Divider(height: 1, color: Color(0xFFE2E8F0)),
          const SizedBox(height: 12),
          const Text(
            'Tài khoản mẫu (đăng nhập nhanh)',
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: Color(0xFF64748B),
            ),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final acc in _demoAccounts)
                OutlinedButton.icon(
                  onPressed: _isLoading ? null : () => _quickLogin(acc.email),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: const Color(0xFF0F172A),
                    backgroundColor: const Color(0xFFF8FAFC),
                    side: const BorderSide(color: Color(0xFFCBD5E1)),
                    minimumSize: const Size(0, 44),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 10,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  icon: Icon(acc.icon, size: 15, color: _green),
                  label: Text(
                    acc.label,
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
            ],
          ),
        ],
      ],
    );
  }

  Widget _label(String text) => Text(
    text,
    style: const TextStyle(
      fontSize: 12.5,
      fontWeight: FontWeight.w600,
      color: Color(0xFF334155),
    ),
  );

  Widget _field({
    required TextEditingController controller,
    required String hint,
    required IconData icon,
    bool obscureText = false,
    TextInputType? keyboardType,
    TextInputAction? textInputAction,
    Iterable<String>? autofillHints,
    Widget? suffixIcon,
    ValueChanged<String>? onSubmitted,
  }) {
    OutlineInputBorder border(Color c, [double w = 1]) => OutlineInputBorder(
      borderRadius: BorderRadius.circular(12),
      borderSide: BorderSide(color: c, width: w),
    );
    return TextField(
      controller: controller,
      enabled: !_isLoading,
      obscureText: obscureText,
      keyboardType: keyboardType,
      textInputAction: textInputAction,
      autofillHints: autofillHints,
      onSubmitted: onSubmitted,
      enableSuggestions: !obscureText,
      autocorrect: false,
      style: const TextStyle(
        fontSize: 14,
        fontWeight: FontWeight.w500,
        color: Color(0xFF0F172A),
      ),
      decoration: InputDecoration(
        hintText: hint,
        hintStyle: const TextStyle(color: Color(0xFF64748B), fontSize: 13),
        prefixIcon: Icon(icon, size: 19, color: const Color(0xFF64748B)),
        suffixIcon: suffixIcon,
        filled: true,
        fillColor: const Color(0xFFF8FAFC),
        border: border(const Color(0xFFE2E8F0)),
        enabledBorder: border(const Color(0xFFE2E8F0)),
        focusedBorder: border(_green, 1.8),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 14,
          vertical: 14,
        ),
      ),
    );
  }
}
