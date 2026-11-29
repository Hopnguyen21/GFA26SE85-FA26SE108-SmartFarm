part of '../profile_screen.dart';

/// Ảnh đại diện trong vòng tròn; chưa có ảnh hoặc tải lỗi thì hiện chữ cái đầu tên.
class _AvatarContent extends StatelessWidget {
  final String? url;
  final String initials;
  const _AvatarContent({required this.url, required this.initials});

  @override
  Widget build(BuildContext context) {
    final fallback = Center(
      child: Text(
        initials,
        style: const TextStyle(
          color: Colors.white,
          fontWeight: FontWeight.bold,
          fontSize: 22,
        ),
      ),
    );
    final source = url;
    if (source == null || source.isEmpty) return fallback;
    return ClipOval(
      child: Image.network(
        source,
        width: double.infinity,
        height: double.infinity,
        // Chỉ giới hạn một chiều khi giải mã để ảnh không bị méo.
        cacheWidth: 320,
        fit: BoxFit.cover,
        errorBuilder: (_, _, _) => fallback,
      ),
    );
  }
}

/// Khi màn Hồ sơ được mở: gắn lại ảnh đại diện nếu app bị đóng trong lúc đang chụp/chọn ảnh.
class _AvatarRecovery extends StatefulWidget {
  final Future<void> Function() onRecover;
  final Widget child;
  const _AvatarRecovery({required this.onRecover, required this.child});

  @override
  State<_AvatarRecovery> createState() => _AvatarRecoveryState();
}

class _AvatarRecoveryState extends State<_AvatarRecovery> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) widget.onRecover();
    });
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
