import '../../core/theme/app_theme.dart';
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:latlong2/latlong.dart' show LatLng;
import 'widgets/zone_crop_plan_edit_panel.dart';
import 'widgets/record_yield_dialog.dart';
import 'widgets/season_activity_sheet.dart';
import '../../core/widgets/mini_gis_map_picker.dart' show pointInPolygon;
import 'widgets/zone_seasons_section.dart' show compareSeasonsForDisplay;
import 'zone_auto_season.dart' show hasRunningSeason, seasonCropLabel;
import '../crops/widgets/create_season_sheet.dart';
import '../irrigation/season_irrigation_calendar_screen.dart';
import '../irrigation/schedule_shift_logic.dart' show nameSchedules;
import 'widgets/stage_draft_tile.dart'
    show describeRequirementDraft, thresholdNotice;
import 'zone_crop_plan_logic.dart' show StageDraft;
import 'widgets/zone_irrigation_panel.dart';
import '../../core/widgets/state_views.dart';
import '../../core/widgets/auto_refresh.dart';
import 'package:provider/provider.dart';
import '../../core/models/models.dart';
import '../../core/providers/farm_provider.dart';
import '../../core/services/api_service.dart';
import '../../core/utils/export_utils.dart';
import '../../core/widgets/paged_list.dart';
import '../../core/widgets/list_pagination_bar.dart';
import '../../core/utils/user_error.dart';
part 'parts/zone_operations_screens_actuator_history.dart';
part 'parts/zone_operations_screens_nodes.dart';
part 'parts/zone_operations_screens_planting_seasons.dart';
part 'parts/zone_operations_screens_growth_stages.dart';
part 'parts/zone_operations_screens_zone_edit.dart';
part 'parts/zone_operations_screens_cultivation_live.dart';

/// Các luồng cấp Zone trước đây chỉ có trên Web: lịch sử điều khiển, số đo theo node + vị trí GIS,
/// vụ trồng (sản lượng, giai đoạn, xuất Excel), sửa/lưu trữ Zone và đồng bộ lịch tưới từ cây trồng.

const _ink = Color(0xFF0F172A);
const _muted = Color(0xFF64748B);
const _green = Color(0xFF047857);
const _red = Color(0xFFDC2626);

String _err(Object e) => userFacingError(e);

void _toast(BuildContext context, String msg, {bool error = false}) {
  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(content: Text(msg), backgroundColor: error ? _red : _green),
  );
}

String _fmtTime(dynamic raw) {
  final d = DateTime.tryParse('${raw ?? ''}')?.toLocal();
  if (d == null) return '—';
  String two(int v) => v.toString().padLeft(2, '0');
  return '${two(d.day)}/${two(d.month)} ${two(d.hour)}:${two(d.minute)}';
}

/// Khung chung: tải dữ liệu, hiện lỗi + nút thử lại, kéo để làm mới.
class _AsyncList<T> extends StatefulWidget {
  final Future<T> Function() load;
  final Duration? refreshInterval;
  final Widget Function(
    BuildContext context,
    T data,
    Future<void> Function() reload,
  )
  builder;
  const _AsyncList({
    super.key,
    required this.load,
    required this.builder,
    this.refreshInterval,
  });
  @override
  State<_AsyncList<T>> createState() => _AsyncListState<T>();
}

class _AsyncListState<T> extends State<_AsyncList<T>> {
  late Future<T> _future;
  Future<T>? _inFlight;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _future = _loadOnce();
    final interval = widget.refreshInterval;
    if (interval != null)
      _timer = Timer.periodic(interval, (_) => _refreshInBackground());
  }

  Future<T> _loadOnce() => _inFlight ??= Future.sync(
    widget.load,
  ).whenComplete(() => _inFlight = null);

  Future<void> _refreshInBackground() async {
    if (_inFlight != null ||
        !isAppOnScreen() ||
        ModalRoute.isCurrentOf(context) == false)
      return;
    final previous = _future;
    try {
      final data = await _loadOnce();
      if (mounted && identical(previous, _future)) {
        setState(() {
          _future = Future.value(data);
        });
      }
    } catch (_) {
      // Keep the last visible data during a temporary connection failure.
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _reload() async {
    final f = _loadOnce();
    setState(() {
      _future = f;
    });
    // Lỗi đã được FutureBuilder hiển thị; ở đây chỉ chờ tải xong.
    await f.then<void>((_) {}, onError: (Object _) {});
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<T>(
    future: _future,
    builder: (context, snap) {
      if (snap.connectionState != ConnectionState.done &&
          (widget.refreshInterval == null || !snap.hasData))
        return const AppLoading();
      if (snap.hasError)
        return AppErrorState(
          message: friendlyError(snap.error!),
          onRetry: _reload,
        );
      return RefreshIndicator(
        onRefresh: _reload,
        child: widget.builder(context, snap.data as T, _reload),
      );
    },
  );
}

/// Trạng thái rỗng nằm trong ListView để vẫn kéo xuống làm mới được.
Widget _empty(String text, IconData icon) => ListView(
  physics: const AlwaysScrollableScrollPhysics(),
  children: [
    SizedBox(
      height: 360,
      child: AppEmptyState(message: text, icon: icon),
    ),
  ],
);
