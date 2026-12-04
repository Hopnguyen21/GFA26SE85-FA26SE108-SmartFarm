import 'dart:async';

import 'package:flutter/material.dart';

/// Ứng dụng còn hiện trên màn hình. `inactive` (cửa sổ web mất tiêu điểm, đang kéo thanh thông báo) vẫn tính là đang
/// hiện: người dùng còn nhìn thấy số liệu nên vẫn phải cập nhật.
bool isAppOnScreen() {
  final state = WidgetsBinding.instance.lifecycleState;
  return state == null ||
      state == AppLifecycleState.resumed ||
      state == AppLifecycleState.inactive;
}

/// Gọi [onRefresh] khi phần giao diện này hiện ra, khi quay lại ứng dụng và (nếu có [interval]) định kỳ.
/// Tab bị ẩn, màn bị che hoặc ứng dụng ở nền thì không gọi.
class AutoRefresh extends StatefulWidget {
  final Future<void> Function() onRefresh;
  final Duration? interval;
  final Widget child;
  const AutoRefresh({
    super.key,
    required this.onRefresh,
    this.interval,
    required this.child,
  });

  @override
  State<AutoRefresh> createState() => _AutoRefreshState();
}

class _AutoRefreshState extends State<AutoRefresh> with WidgetsBindingObserver {
  Timer? _timer;
  bool _visible = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    final interval = widget.interval;
    if (interval != null) {
      _timer = Timer.periodic(interval, (_) {
        if (isAppOnScreen()) _refresh();
      });
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final visible =
        Visibility.of(context) && (ModalRoute.isCurrentOf(context) ?? true);
    final appeared = visible && !_visible;
    _visible = visible;
    if (appeared) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _refresh());
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _refresh();
  }

  void _refresh() {
    if (!mounted || !_visible) return;
    // Lỗi tải nền được bỏ qua: dữ liệu đang có vẫn giữ, người dùng còn kéo để tải lại.
    widget.onRefresh().ignore();
  }

  @override
  void dispose() {
    _timer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
