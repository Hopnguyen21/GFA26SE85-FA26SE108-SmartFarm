import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../core/providers/farm_provider.dart';
import '../../../core/widgets/auto_refresh.dart';

/// Giữ công việc luôn mới khi người dùng đang xem (xem [AutoRefresh]).
class TaskAutoRefresh extends StatelessWidget {
  static const interval = Duration(seconds: 30);

  final Widget child;
  const TaskAutoRefresh({super.key, required this.child});

  @override
  Widget build(BuildContext context) => AutoRefresh(
    interval: interval,
    onRefresh: () => context.read<FarmProvider>().refreshTasks(),
    child: child,
  );
}
