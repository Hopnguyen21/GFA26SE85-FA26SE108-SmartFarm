import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../../core/services/api_service.dart';
import '../../../core/utils/farm_clock.dart';
import '../../../core/utils/task_types.dart';
import '../../../core/utils/user_error.dart';
import '../../irrigation/season_irrigation_history_sheet.dart';
import 'season_sensor_ranges_view.dart';

String _cleanActivityTitle(String raw) {
  var text = raw.trim();
  if (text.isEmpty) return text;
  final isAutoSync = RegExp(
    r'^\[AutoSync\]\s*',
    caseSensitive: false,
  ).hasMatch(text);
  if (isAutoSync) {
    text = text.replaceFirst(
      RegExp(r'^\[AutoSync\]\s*', caseSensitive: false),
      '',
    );
    final dayMatch = RegExp(r'·\s*(Ngày\s+\d+.*)$').firstMatch(text);
    if (dayMatch != null) {
      return 'Đồng bộ · ${dayMatch.group(1)!.trim()}';
    }
    text = text.replaceAll(RegExp(r'\s*·\s*[0-9a-fA-F]{32}\b'), '');
    return 'Đồng bộ · ${text.trim()}';
  }
  return text.replaceAll(RegExp(r'\s*·\s*[0-9a-fA-F]{32}\b'), '').trim();
}

String? _cleanActivityDetail(Object? raw) {
  final text = '${raw ?? ''}'.trim();
  if (text.isEmpty) return null;
  if (RegExp(r'^deadline elapsed\.?$', caseSensitive: false).hasMatch(text)) {
    return null;
  }
  if (RegExp(
    r'^no authenticated actuator feedback arrived before the deadline\.?$',
    caseSensitive: false,
  ).hasMatch(text)) {
    return 'Thiết bị không phản hồi trước thời hạn.';
  }
  final violationMatch = RegExp(
    r'^created after (\d+) consecutive violating samples\.?$',
    caseSensitive: false,
  ).firstMatch(text);
  if (violationMatch != null) {
    return 'Phát sinh sau ${violationMatch.group(1)} mẫu đo vi phạm liên tiếp.';
  }
  return text;
}

const _categories = {
  'Irrigation': 'Tưới',
  'Task': 'Công việc',
  'Alert': 'Cảnh báo',
  'Harvest': 'Thu hoạch',
  'Growth': 'Sinh trưởng',
};

const _kinds = {
  'Schedule': 'Lịch tưới',
  'Run': 'Lượt tưới',
  'Issued': 'Xuất vật tư',
  'IssuedToZone': 'Xuất vật tư cho Zone',
  'YieldRecorded': 'Cập nhật sản lượng',
  'Created': 'Đã tạo',
  'Accepted': 'Đã nhận',
  'Started': 'Đã bắt đầu',
  'Completed': 'Đã nộp kết quả',
  'Approved': 'Đã duyệt',
  'Failed': 'Thất bại',
  'Overdue': 'Quá hạn',
  'Reassigned': 'Đã giao lại',
  'AssigneeAdded': 'Đã giao việc',
  'AssigneeRemoved': 'Đã gỡ phân công',
  'Declined': 'Đã từ chối',
  'ProgressUpdated': 'Cập nhật tiến độ',
  'Acknowledged': 'Đã tiếp nhận',
  'Resolved': 'Đã xử lý',
  'ActionQueued': 'Đã xếp lệnh xử lý',
  'DeviceOn': 'Lệnh bật',
  'DeviceSchedule': 'Lịch điều khiển thiết bị',
  'ScheduleUpdated': 'Sửa lịch',
  'SchedulePaused': 'Tạm dừng lịch',
  'ScheduleResumed': 'Bật lại lịch',
  'ScheduleArchived': 'Lưu trữ lịch',
  'Stop': 'Lệnh tắt',
  'EmergencyStop': 'Dừng khẩn cấp',
  'StopRequested': 'Yêu cầu dừng lượt đang chạy',
  'SeasonStarted': 'Bắt đầu vụ',
  'SeasonClosed': 'Kết thúc vụ',
  'StageChanged': 'Chuyển giai đoạn',
  'DaysUpdated': 'Sửa lịch tưới theo ngày',
  'DayReset': 'Khôi phục lịch tưới một ngày',
  'PlanReset': 'Khôi phục toàn bộ lịch tưới',
  'AutoSyncStopped': 'Tắt tự đồng bộ lịch tưới hằng ngày',
};

const _actuatorTypes = {
  'IrrigationPump': 'Bơm tưới',
  'WaterPump': 'Bơm nước',
  'Pump': 'Bơm nước',
  'Fan': 'Quạt',
  'Light': 'Đèn',
  'Valve': 'Van',
};

const _triggerSources = {
  'Manual': 'Thủ công',
  'Schedule': 'Theo lịch',
  'AutoRule': 'Tự động theo cảm biến',
  'AI_APPROVED': 'Khuyến nghị AI đã duyệt',
};

class _CatStyle {
  final IconData icon;
  final Color fg;
  final Color bg;
  final Color border;

  const _CatStyle({
    required this.icon,
    required this.fg,
    required this.bg,
    required this.border,
  });
}

_CatStyle _styleForCategory(Object? category) => switch (category) {
  'Irrigation' => const _CatStyle(
    icon: Icons.water_drop_outlined,
    fg: Color(0xFF0369A1),
    bg: Color(0xFFE0F2FE),
    border: Color(0xFFBAE6FD),
  ),
  'IrrigationPlan' => const _CatStyle(
    icon: Icons.calendar_month_outlined,
    fg: Color(0xFF0284C7),
    bg: Color(0xFFF0F9FF),
    border: Color(0xFFBAE6FD),
  ),
  'Task' => const _CatStyle(
    icon: Icons.assignment_outlined,
    fg: Color(0xFF4338CA),
    bg: Color(0xFFEEF2FF),
    border: Color(0xFFC7D2FE),
  ),
  'Material' => const _CatStyle(
    icon: Icons.inventory_2_outlined,
    fg: Color(0xFF047857),
    bg: Color(0xFFECFDF5),
    border: Color(0xFFA7F3D0),
  ),
  'Alert' => const _CatStyle(
    icon: Icons.warning_amber_rounded,
    fg: Color(0xFFDC2626),
    bg: Color(0xFFFEF2F2),
    border: Color(0xFFFECACA),
  ),
  'Harvest' => const _CatStyle(
    icon: Icons.agriculture_outlined,
    fg: Color(0xFF15803D),
    bg: Color(0xFFDCFCE7),
    border: Color(0xFFBBF7D0),
  ),
  'Control' => const _CatStyle(
    icon: Icons.tune_rounded,
    fg: Color(0xFF0F766E),
    bg: Color(0xFFF0FDFA),
    border: Color(0xFF99F6E4),
  ),
  'Growth' => const _CatStyle(
    icon: Icons.spa_outlined,
    fg: Color(0xFF059669),
    bg: Color(0xFFECFDF5),
    border: Color(0xFFA7F3D0),
  ),
  _ => const _CatStyle(
    icon: Icons.history_rounded,
    fg: Color(0xFF475569),
    bg: Color(0xFFF1F5F9),
    border: Color(0xFFE2E8F0),
  ),
};

String? _duration(num? seconds) {
  if (seconds == null || seconds < 0) return null;
  final total = seconds.round();
  final parts = [
    if (total ~/ 3600 > 0) '${total ~/ 3600} giờ',
    if (total % 3600 ~/ 60 > 0) '${total % 3600 ~/ 60} phút',
    if (total % 60 > 0) '${total % 60} giây',
  ];
  return parts.isEmpty ? '0 giây' : parts.join(' ');
}

num? _asNum(Object? value) =>
    value is num ? value : num.tryParse('${value ?? ''}');

num? _actualSeconds(Map<String, dynamic> entry) {
  final start = DateTime.tryParse('${entry['confirmedStartedAtUtc']}');
  final stop = DateTime.tryParse('${entry['confirmedStoppedAtUtc']}');
  if (start == null || stop == null) return null;
  final seconds = stop.difference(start).inMilliseconds / 1000;
  return seconds < 0 ? null : seconds;
}

String? _irrigationStatus(Map<String, dynamic> entry) {
  return switch (entry['errorCode']) {
    'SCHEDULE_MISSED' => 'Bỏ lỡ',
    'SCHEDULE_SKIPPED' => 'Bỏ qua',
    _ => switch (entry['status']) {
      'Active' => 'Đang bật lịch',
      'Inactive' => 'Đã tạm dừng lịch',
      'Archived' => 'Đã lưu trữ lịch',
      'Pending' => 'Chờ gửi',
      'Sent' => 'Đã gửi, chờ thiết bị',
      'Acknowledged' => 'Thiết bị đã phản hồi',
      'Failed' => 'Thất bại',
      'TimedOut' => 'Hết thời gian chờ',
      'Cancelled' => 'Đã hủy',
      final status => status?.toString(),
    },
  };
}

(Color bg, Color fg) _statusColors(String status) {
  if (status == 'Thiết bị đã phản hồi' || status == 'Đang bật lịch') {
    return (const Color(0xFFECFDF5), const Color(0xFF047857));
  }
  if (status == 'Thất bại' || status == 'Hết thời gian chờ') {
    return (const Color(0xFFFEF2F2), const Color(0xFFDC2626));
  }
  if (status == 'Bỏ lỡ' ||
      status == 'Bỏ qua' ||
      status == 'Chờ gửi' ||
      status == 'Đã gửi, chờ thiết bị') {
    return (const Color(0xFFFFFBEB), const Color(0xFFB45309));
  }
  return (const Color(0xFFF1F5F9), const Color(0xFF475569));
}

Future<void> showSeasonActivitySheet(
  BuildContext context, {
  required String zoneId,
  String? zoneName,
  required String seasonId,
  required String seasonName,
  String? startDate,
  String? endDate,
}) {
  return Navigator.of(context).push<void>(
    MaterialPageRoute<void>(
      builder: (_) => SeasonActivityScreen(
        zoneId: zoneId,
        zoneName: zoneName,
        seasonId: seasonId,
        seasonName: seasonName,
        startDate: startDate,
        endDate: endDate,
      ),
    ),
  );
}

class SeasonActivityScreen extends StatefulWidget {
  const SeasonActivityScreen({
    super.key,
    required this.zoneId,
    this.zoneName,
    required this.seasonId,
    required this.seasonName,
    this.startDate,
    this.endDate,
  });

  final String zoneId;
  final String? zoneName;
  final String seasonId;
  final String seasonName;
  final String? startDate;
  final String? endDate;

  @override
  State<SeasonActivityScreen> createState() => _SeasonActivityScreenState();
}

class _SeasonActivityScreenState extends State<SeasonActivityScreen> {
  static const _primary = Color(0xFF047857);
  static const _ink = Color(0xFF0F172A);
  static const _muted = Color(0xFF64748B);
  static const _border = Color(0xFFE2E8F0);

  String? _category;
  String? _taskType;
  DateTime? _fromDate;
  DateTime? _toDate;
  String? _resolvedStartDate;
  String? _resolvedEndDate;
  int _offset = 0;
  int _sensorRevision = 0;
  Map<String, dynamic>? _lastData;
  final ScrollController _scrollController = ScrollController();
  late Future<Map<String, dynamic>> _activity = _fetch();

  @override
  void initState() {
    super.initState();
    _resolvedStartDate = _cleanDateText(widget.startDate);
    _resolvedEndDate = _cleanDateText(widget.endDate);
    if (_resolvedStartDate == null || _resolvedEndDate == null) {
      _loadSeasonBounds();
    }
  }

  String? _cleanDateText(String? raw) {
    final v = (raw ?? '').trim();
    return v.isEmpty || v.toLowerCase() == 'null' ? null : v;
  }

  Future<void> _loadSeasonBounds() async {
    try {
      final seasons = await CropApi.getPlantingSeasons(zoneId: widget.zoneId);
      if (!mounted) return;
      for (final s in seasons) {
        final sid = '${s['seasonId'] ?? s['plantingSeasonId'] ?? ''}'.trim();
        if (sid.toLowerCase() == widget.seasonId.toLowerCase()) {
          final status = '${s['status'] ?? ''}'.trim();
          final fetchedStart = _cleanDateText(s['startDate']?.toString());
          final fetchedEnd = _cleanDateText(
            (s['actualEndDate'] ??
                    (status == 'InProgress' ? null : s['expectedEndDate']))
                ?.toString(),
          );
          if (fetchedStart != null || fetchedEnd != null) {
            setState(() {
              _resolvedStartDate ??= fetchedStart;
              _resolvedEndDate ??= fetchedEnd;
              _clampSelectedDatesToSeason();
            });
          }
          break;
        }
      }
    } catch (_) {
      // Giữ nguyên dữ liệu hiện có nếu không tải thêm được thông tin mùa vụ.
    }
  }

  DateTime? _parseSeasonDate(String? raw) {
    final text = _cleanDateText(raw);
    if (text == null) return null;
    final parsed = DateTime.tryParse(text);
    if (parsed == null) return null;
    final local = parsed.isUtc
        ? (farmLocalTime(parsed, _lastData?['timeZone']?.toString()) ??
              parsed.toLocal())
        : parsed;
    return DateUtils.dateOnly(local);
  }

  void _clampSelectedDatesToSeason() {
    final min = _minSelectableDate;
    final max = _maxSelectableDate;
    if (_fromDate != null) {
      if (_fromDate!.isBefore(min)) _fromDate = min;
      if (_fromDate!.isAfter(max)) _fromDate = max;
    }
    if (_toDate != null) {
      if (_toDate!.isBefore(min)) _toDate = min;
      if (_toDate!.isAfter(max)) _toDate = max;
    }
    if (_fromDate != null && _toDate != null && _toDate!.isBefore(_fromDate!)) {
      _toDate = _fromDate;
    }
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  bool get _hasDateFilter => _fromDate != null || _toDate != null;

  int get _pageSize => _hasDateFilter ? 100 : 30;

  Future<Map<String, dynamic>> _fetch() async {
    final data = await CropApi.getSeasonActivity(
      widget.zoneId,
      widget.seasonId,
      category: _category,
      taskType: _taskType,
      excludeCategories: _category == null
          ? const ['Control', 'IrrigationPlan', 'Material']
          : null,
      offset: _offset,
      limit: _pageSize,
    );
    if (mounted) _lastData = data;
    return data;
  }

  String _fmtShortDay(DateTime d) =>
      '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year}';

  bool _matchesDateFilter(Map<String, dynamic> entry, String? timeZone) {
    if (!_hasDateFilter) return true;
    final raw = '${entry['occurredAtUtc'] ?? ''}'.trim();
    final parsed = DateTime.tryParse(raw);
    if (parsed == null) return false;
    final local = farmLocalTime(parsed, timeZone) ?? parsed.toLocal();
    final day = DateTime(local.year, local.month, local.day);
    if (_fromDate != null && day.isBefore(_fromDate!)) return false;
    if (_toDate != null && day.isAfter(_toDate!)) return false;
    return true;
  }

  bool get _hasSeasonBounds => _parseSeasonDate(_resolvedStartDate) != null;

  DateTime get _minSelectableDate =>
      _parseSeasonDate(_resolvedStartDate) ?? DateTime(2020);

  DateTime get _maxSelectableDate {
    final today = DateUtils.dateOnly(DateTime.now());
    final min = _minSelectableDate;
    final seasonEnd = _parseSeasonDate(_resolvedEndDate);
    DateTime maxDate;
    if (seasonEnd == null) {
      maxDate = today;
    } else if (min.isAfter(today)) {
      maxDate = seasonEnd;
    } else {
      maxDate = seasonEnd.isBefore(today) ? seasonEnd : today;
    }
    return maxDate.isBefore(min) ? min : maxDate;
  }

  bool get _todayInSeason {
    final today = DateUtils.dateOnly(DateTime.now());
    return !today.isBefore(_minSelectableDate) &&
        !today.isAfter(_maxSelectableDate);
  }

  Future<void> _pickDate({required bool isFrom}) async {
    final min = _minSelectableDate;
    final max = _maxSelectableDate;
    var initial = (isFrom ? _fromDate : _toDate) ?? max;
    if (initial.isBefore(min)) initial = min;
    if (initial.isAfter(max)) initial = max;
    final rangeLabel = '${_fmtShortDay(min)} – ${_fmtShortDay(max)}';
    final picked = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: min,
      lastDate: max,
      helpText: '${isFrom ? 'Chọn từ ngày' : 'Chọn đến ngày'} ($rangeLabel)',
      errorFormatText: 'Định dạng ngày không hợp lệ',
      errorInvalidText: 'Ngày phải nằm trong mùa vụ ($rangeLabel)',
    );
    if (picked == null || !mounted) return;
    var day = DateUtils.dateOnly(picked);
    if (day.isBefore(min)) day = min;
    if (day.isAfter(max)) day = max;
    if (isFrom) {
      _fromDate = day;
      if (_toDate != null && _toDate!.isBefore(day)) _toDate = day;
    } else {
      _toDate = day;
      if (_fromDate != null && _fromDate!.isAfter(day)) _fromDate = day;
    }
    _load(0);
  }

  void _applyQuickDateRange(int daysBack) {
    final min = _minSelectableDate;
    final max = _maxSelectableDate;
    if (daysBack <= 0) {
      final today = DateUtils.dateOnly(DateTime.now());
      final clamped = today.isBefore(min)
          ? min
          : (today.isAfter(max) ? max : today);
      _fromDate = clamped;
      _toDate = clamped;
    } else {
      final start = max.subtract(Duration(days: daysBack - 1));
      _fromDate = start.isBefore(min) ? min : start;
      _toDate = max;
    }
    _load(0);
  }

  void _clearDateFilter() {
    if (!_hasDateFilter) return;
    _fromDate = null;
    _toDate = null;
    _load(0);
  }

  bool get _taskTypeApplies => _category == null || _category == 'Task';

  void _load(int offset) {
    if (_scrollController.hasClients) {
      _scrollController.jumpTo(0);
    }
    setState(() {
      _offset = offset;
      _activity = _fetch();
    });
  }

  void _selectCategory(String? value) {
    if (value == 'Sensor') {
      setState(() {
        _category = 'Sensor';
        _taskType = null;
      });
      return;
    }
    _category = value;
    if (!_taskTypeApplies) _taskType = null;
    _load(0);
  }

  Future<void> _refresh() async {
    _offset = 0;
    final future = _fetch();
    setState(() {
      _activity = future;
    });
    await future.catchError((_) => <String, dynamic>{});
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF8FAFC),
      appBar: AppBar(
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.white,
        elevation: 0,
        titleSpacing: 0,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Nhật ký hoạt động',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w700,
                color: _ink,
              ),
            ),
            const SizedBox(height: 2),
            Row(
              children: [
                const Icon(Icons.eco_outlined, size: 13, color: _primary),
                const SizedBox(width: 4),
                Expanded(
                  child: Text(
                    widget.seasonName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: _primary,
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
        actions: [
          IconButton(
            tooltip: 'Lịch sử tưới chi tiết (7/30/90 ngày)',
            onPressed: () => showSeasonIrrigationHistorySheet(
              context,
              zoneId: widget.zoneId,
              zoneName: widget.zoneName ?? '',
              seasonId: widget.seasonId,
              seasonName: widget.seasonName,
            ),
            icon: const Icon(Icons.water_drop_outlined, color: _primary),
          ),
          IconButton(
            tooltip: 'Làm mới',
            onPressed: () {
              if (_category == 'Sensor') {
                setState(() => _sensorRevision++);
              } else {
                _load(0);
              }
            },
            icon: const Icon(Icons.refresh_rounded, color: Color(0xFF334155)),
          ),
        ],
      ),
      body: SafeArea(
        top: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Sticky filter bar
            Container(
              decoration: const BoxDecoration(
                color: Colors.white,
                border: Border(
                  top: BorderSide(color: Color(0xFFF1F5F9)),
                  bottom: BorderSide(color: _border),
                ),
              ),
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        _categoryChip(
                          label: 'Tất cả',
                          icon: Icons.apps_rounded,
                          selected: _category == null,
                          onTap: () => _selectCategory(null),
                        ),
                        for (final entry in _categories.entries) ...[
                          const SizedBox(width: 8),
                          _categoryChip(
                            label: entry.value,
                            icon: _styleForCategory(entry.key).icon,
                            selected: _category == entry.key,
                            onTap: () => _selectCategory(entry.key),
                          ),
                        ],
                        const SizedBox(width: 8),
                        _categoryChip(
                          label: 'Cảm biến',
                          icon: Icons.thermostat_rounded,
                          selected: _category == 'Sensor',
                          onTap: () => _selectCategory('Sensor'),
                        ),
                      ],
                    ),
                  ),
                  if (_category != 'Sensor') ...[
                    const SizedBox(height: 10),
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: [
                          OutlinedButton.icon(
                            key: const Key('activity_from_date'),
                            style: OutlinedButton.styleFrom(
                              minimumSize: const Size(0, 44),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                              ),
                              foregroundColor: _fromDate != null
                                  ? _primary
                                  : _ink,
                              side: BorderSide(
                                color: _fromDate != null ? _primary : _border,
                              ),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(10),
                              ),
                            ),
                            icon: const Icon(
                              Icons.calendar_today_outlined,
                              size: 14,
                            ),
                            label: Text(
                              _fromDate == null
                                  ? 'Từ ngày'
                                  : 'Từ: ${_fmtShortDay(_fromDate!)}',
                              style: const TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            onPressed: () => _pickDate(isFrom: true),
                          ),
                          const SizedBox(width: 6),
                          OutlinedButton.icon(
                            key: const Key('activity_to_date'),
                            style: OutlinedButton.styleFrom(
                              minimumSize: const Size(0, 44),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                              ),
                              foregroundColor: _toDate != null
                                  ? _primary
                                  : _ink,
                              side: BorderSide(
                                color: _toDate != null ? _primary : _border,
                              ),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(10),
                              ),
                            ),
                            icon: const Icon(Icons.event_outlined, size: 14),
                            label: Text(
                              _toDate == null
                                  ? 'Đến ngày'
                                  : 'Đến: ${_fmtShortDay(_toDate!)}',
                              style: const TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            onPressed: () => _pickDate(isFrom: false),
                          ),
                          if (_hasDateFilter)
                            IconButton(
                              key: const Key('activity_clear_date'),
                              tooltip: 'Xóa lọc ngày',
                              onPressed: _clearDateFilter,
                              icon: const Icon(
                                Icons.close_rounded,
                                size: 18,
                                color: Color(0xFFDC2626),
                              ),
                            ),
                          const SizedBox(width: 6),
                          if (_todayInSeason)
                            TextButton(
                              key: const Key('activity_today_filter'),
                              style: TextButton.styleFrom(
                                minimumSize: const Size(0, 44),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                ),
                                foregroundColor: _primary,
                              ),
                              onPressed: () => _applyQuickDateRange(0),
                              child: const Text(
                                'Hôm nay',
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          TextButton(
                            key: const Key('activity_7d_filter'),
                            style: TextButton.styleFrom(
                              minimumSize: const Size(0, 44),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                              ),
                              foregroundColor: _primary,
                            ),
                            onPressed: () => _applyQuickDateRange(7),
                            child: const Text(
                              '7 ngày',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (_hasSeasonBounds) ...[
                      const SizedBox(height: 6),
                      Text(
                        'Trong mùa vụ: ${_fmtShortDay(_minSelectableDate)} – ${_fmtShortDay(_maxSelectableDate)}',
                        key: const Key('activity_season_range_hint'),
                        style: const TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w500,
                          color: _muted,
                        ),
                      ),
                    ],
                  ],
                  if (_taskTypeApplies) ...[
                    const SizedBox(height: 10),
                    ConstrainedBox(
                      constraints: const BoxConstraints(minHeight: 44),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: const Color(0xFFF8FAFC),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: _border),
                        ),
                        child: Row(
                          children: [
                            const Icon(
                              Icons.filter_list_rounded,
                              size: 16,
                              color: _muted,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: DropdownButtonHideUnderline(
                                child: DropdownButton<String>(
                                  isExpanded: true,
                                  value: _taskType ?? '',
                                  icon: const Icon(
                                    Icons.keyboard_arrow_down_rounded,
                                    color: _muted,
                                  ),
                                  style: const TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w500,
                                    color: _ink,
                                  ),
                                  items: [
                                    const DropdownMenuItem(
                                      value: '',
                                      child: Text(
                                        'Loại công việc: Tất cả',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ),
                                    for (final e in farmTaskTypeLabels.entries)
                                      DropdownMenuItem(
                                        value: e.key,
                                        child: Text(
                                          'Loại công việc: ${e.value}',
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                      ),
                                  ],
                                  onChanged: (value) {
                                    _taskType = value == '' ? null : value;
                                    _load(0);
                                  },
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
            // Body
            Expanded(
              child: _category == 'Sensor'
                  ? SeasonSensorRangesView(
                      zoneId: widget.zoneId,
                      seasonId: widget.seasonId,
                      revision: _sensorRevision,
                    )
                  : FutureBuilder<Map<String, dynamic>>(
                      future: _activity,
                      builder: (context, snapshot) {
                        final isLoading =
                            snapshot.connectionState != ConnectionState.done;
                        if (snapshot.hasError && !isLoading) {
                          return _buildErrorState(
                            userFacingError(snapshot.error!),
                          );
                        }
                        final data = snapshot.data ?? _lastData;
                        if (data == null) {
                          return Semantics(
                            label: 'Đang tải nhật ký hoạt động',
                            child: const Center(
                              child: Padding(
                                padding: EdgeInsets.all(24),
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    CircularProgressIndicator(
                                      strokeWidth: 2.5,
                                      color: _primary,
                                    ),
                                    SizedBox(height: 12),
                                    Text(
                                      'Đang tải nhật ký hoạt động…',
                                      style: TextStyle(
                                        fontSize: 13,
                                        color: _muted,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          );
                        }
                        final timeZone = data['timeZone'] as String?;
                        final rawEntries = data['entries'];
                        final entries = rawEntries is List
                            ? rawEntries
                                  .whereType<Map>()
                                  .map((e) => Map<String, dynamic>.from(e))
                                  .where(
                                    (e) =>
                                        e['category'] != 'Control' &&
                                        e['category'] != 'IrrigationPlan' &&
                                        e['category'] != 'Material' &&
                                        _matchesDateFilter(e, timeZone),
                                  )
                                  .toList()
                            : const <Map<String, dynamic>>[];
                        final legacyYield = _asNum(data['legacyYieldKg']);
                        final hasMore = data['hasMore'] == true;

                        return Column(
                          children: [
                            if (isLoading)
                              const LinearProgressIndicator(
                                minHeight: 2.5,
                                color: _primary,
                                backgroundColor: Color(0xFFE2E8F0),
                              ),
                            Expanded(
                              child: AnimatedOpacity(
                                duration: const Duration(milliseconds: 160),
                                opacity: isLoading ? 0.55 : 1.0,
                                child: IgnorePointer(
                                  ignoring: isLoading,
                                  child: RefreshIndicator(
                                    color: _primary,
                                    onRefresh: _refresh,
                                    child: ListView(
                                      controller: _scrollController,
                                      physics:
                                          const AlwaysScrollableScrollPhysics(),
                                      padding: const EdgeInsets.fromLTRB(
                                        16,
                                        12,
                                        16,
                                        24,
                                      ),
                                      children: [
                                        if (timeZone != null)
                                          Padding(
                                            padding: const EdgeInsets.only(
                                              bottom: 10,
                                            ),
                                            child: Row(
                                              children: [
                                                const Icon(
                                                  Icons.schedule_outlined,
                                                  size: 14,
                                                  color: _muted,
                                                ),
                                                const SizedBox(width: 5),
                                                Expanded(
                                                  child: Text(
                                                    'Múi giờ: $timeZone',
                                                    maxLines: 1,
                                                    overflow:
                                                        TextOverflow.ellipsis,
                                                    style: const TextStyle(
                                                      fontSize: 12,
                                                      color: _muted,
                                                    ),
                                                  ),
                                                ),
                                                if (entries.isNotEmpty)
                                                  Text(
                                                    '${entries.length} mục',
                                                    style: const TextStyle(
                                                      fontSize: 12,
                                                      fontWeight:
                                                          FontWeight.w600,
                                                      color: _muted,
                                                      fontFeatures: [
                                                        FontFeature.tabularFigures(),
                                                      ],
                                                    ),
                                                  ),
                                              ],
                                            ),
                                          ),
                                        if (_category == 'Irrigation')
                                          Padding(
                                            padding: const EdgeInsets.only(
                                              bottom: 10,
                                            ),
                                            child: OutlinedButton.icon(
                                              onPressed: () =>
                                                  showSeasonIrrigationHistorySheet(
                                                    context,
                                                    zoneId: widget.zoneId,
                                                    zoneName:
                                                        widget.zoneName ?? '',
                                                    seasonId: widget.seasonId,
                                                    seasonName:
                                                        widget.seasonName,
                                                  ),
                                              style: OutlinedButton.styleFrom(
                                                foregroundColor: const Color(
                                                  0xFF0369A1,
                                                ),
                                                backgroundColor: const Color(
                                                  0xFFF0F9FF,
                                                ),
                                                side: const BorderSide(
                                                  color: Color(0xFFBAE6FD),
                                                ),
                                                padding:
                                                    const EdgeInsets.symmetric(
                                                      horizontal: 12,
                                                      vertical: 10,
                                                    ),
                                                shape: RoundedRectangleBorder(
                                                  borderRadius:
                                                      BorderRadius.circular(12),
                                                ),
                                              ),
                                              icon: const Icon(
                                                Icons.history_rounded,
                                                size: 17,
                                              ),
                                              label: const Text(
                                                'Xem chi tiết Lịch sử tưới (7 / 30 / 90 ngày)',
                                                style: TextStyle(
                                                  fontSize: 12.5,
                                                  fontWeight: FontWeight.w700,
                                                ),
                                              ),
                                            ),
                                          ),
                                        if (_offset == 0 && legacyYield != null)
                                          _buildLegacyYieldCard(legacyYield),
                                        if (entries.isEmpty &&
                                            legacyYield == null)
                                          _buildEmptyState(hasMore: hasMore),
                                        for (final entry in entries)
                                          _entry(entry, timeZone),
                                        if (_offset > 0 || hasMore)
                                          _buildPagination(hasMore),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ],
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _categoryChip({
    required String label,
    required IconData icon,
    required bool selected,
    required VoidCallback onTap,
  }) {
    return Semantics(
      button: true,
      selected: selected,
      label: label,
      child: Material(
        color: selected ? _primary : Colors.white,
        borderRadius: BorderRadius.circular(999),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(999),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 44),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(999),
                border: Border.all(color: selected ? _primary : _border),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    icon,
                    size: 14,
                    color: selected ? Colors.white : const Color(0xFF475569),
                  ),
                  const SizedBox(width: 5),
                  Text(
                    label,
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: selected ? Colors.white : const Color(0xFF334155),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildLegacyYieldCard(num legacyYield) {
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: _border),
      ),
      child: Row(
        children: [
          Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              color: const Color(0xFFDCFCE7),
              borderRadius: BorderRadius.circular(10),
            ),
            child: const Icon(
              Icons.agriculture_outlined,
              size: 18,
              color: Color(0xFF15803D),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Tổng sản lượng đã lưu ${_quantity(legacyYield)} kg',
                  style: const TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                    color: _ink,
                  ),
                ),
                const SizedBox(height: 2),
                const Text(
                  'Chưa có mốc ghi nhận chi tiết theo đợt',
                  style: TextStyle(fontSize: 12, color: _muted),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildEmptyState({bool hasMore = false}) {
    final style = _styleForCategory(_category);
    final label = _category == null
        ? 'mùa vụ này'
        : 'mục "${_categories[_category] ?? _category}"';
    return Container(
      margin: const EdgeInsets.only(top: 24),
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 32),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: _border),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 56,
            height: 56,
            decoration: BoxDecoration(
              color: style.bg,
              shape: BoxShape.circle,
              border: Border.all(color: style.border),
            ),
            child: Icon(style.icon, size: 26, color: style.fg),
          ),
          const SizedBox(height: 14),
          Text(
            hasMore
                ? 'Trang này không có hoạt động hiển thị'
                : 'Chưa có hoạt động trong mục này',
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontSize: 14.5,
              fontWeight: FontWeight.w700,
              color: _ink,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            hasMore
                ? 'Vẫn còn dữ liệu hoạt động ở trang tiếp theo.'
                : 'Chưa ghi nhận sự kiện nào cho $label. Bạn có thể chuyển bộ lọc khác hoặc làm mới dữ liệu.',
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 12.5, color: _muted, height: 1.4),
          ),
          if (hasMore) ...[
            const SizedBox(height: 16),
            OutlinedButton.icon(
              onPressed: () => _load(_offset + _pageSize),
              style: OutlinedButton.styleFrom(
                foregroundColor: _primary,
                side: const BorderSide(color: Color(0xFFA7F3D0)),
                backgroundColor: const Color(0xFFECFDF5),
                minimumSize: const Size(0, 44),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(999),
                ),
              ),
              icon: const Icon(Icons.chevron_right_rounded, size: 18),
              label: const Text(
                'Xem trang sau',
                style: TextStyle(fontWeight: FontWeight.w600),
              ),
            ),
          ] else if (_category != null ||
              _taskType != null ||
              _hasDateFilter) ...[
            const SizedBox(height: 16),
            OutlinedButton.icon(
              onPressed: () {
                _category = null;
                _taskType = null;
                _fromDate = null;
                _toDate = null;
                _load(0);
              },
              style: OutlinedButton.styleFrom(
                foregroundColor: _primary,
                side: const BorderSide(color: Color(0xFFA7F3D0)),
                backgroundColor: const Color(0xFFECFDF5),
                minimumSize: const Size(0, 44),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(999),
                ),
              ),
              icon: const Icon(Icons.apps_rounded, size: 16),
              label: const Text(
                'Xem tất cả hoạt động',
                style: TextStyle(fontWeight: FontWeight.w600),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildErrorState(String message) {
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Container(
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: const Color(0xFFFECACA)),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(
                Icons.error_outline_rounded,
                size: 36,
                color: Color(0xFFDC2626),
              ),
              const SizedBox(height: 10),
              Text(
                message,
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 13, color: _ink),
              ),
              const SizedBox(height: 14),
              FilledButton.icon(
                onPressed: () => _load(_offset),
                style: FilledButton.styleFrom(
                  backgroundColor: _primary,
                  minimumSize: const Size(0, 44),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
                icon: const Icon(Icons.refresh_rounded, size: 18),
                label: const Text('Thử lại'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildPagination(bool hasMore) {
    final page = (_offset ~/ _pageSize) + 1;
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Wrap(
        alignment: WrapAlignment.center,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 12,
        runSpacing: 8,
        children: [
          OutlinedButton.icon(
            onPressed: _offset == 0
                ? null
                : () => _load(_offset > _pageSize ? _offset - _pageSize : 0),
            style: OutlinedButton.styleFrom(
              foregroundColor: _ink,
              side: const BorderSide(color: _border),
              minimumSize: const Size(0, 44),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
              ),
            ),
            icon: const Icon(Icons.chevron_left_rounded, size: 18),
            label: const Text('Trước'),
          ),
          Text(
            'Trang $page',
            style: const TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w600,
              color: _muted,
              fontFeatures: [FontFeature.tabularFigures()],
            ),
          ),
          OutlinedButton.icon(
            onPressed: hasMore ? () => _load(_offset + _pageSize) : null,
            style: OutlinedButton.styleFrom(
              foregroundColor: _ink,
              side: const BorderSide(color: _border),
              minimumSize: const Size(0, 44),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
              ),
            ),
            icon: const Icon(Icons.chevron_right_rounded, size: 18),
            label: const Text('Sau'),
          ),
        ],
      ),
    );
  }

  static String _quantity(num value) =>
      NumberFormat.decimalPattern('vi').format(value);

  String _time(Object? value, String? timeZone) {
    final timestamp = value is String ? DateTime.tryParse(value) : null;
    if (timestamp == null) return '—';
    final local = farmLocalTime(timestamp, timeZone) ?? timestamp.toLocal();
    return DateFormat('dd/MM/yyyy HH:mm:ss').format(local);
  }

  Widget _entry(Map<String, dynamic> entry, String? timeZone) {
    final kind = entry['kind'];
    final category = entry['category'];
    final style = _styleForCategory(category);
    final status =
        (category == 'Irrigation' || category == 'Control') &&
            entry['status'] != null
        ? _irrigationStatus(entry)
        : null;
    final title = category == 'Control'
        ? _actuatorTypes[entry['title']] ?? entry['title']
        : entry['title'];
    final quantity = _asNum(entry['quantity']);
    final plannedDur = _duration(_asNum(entry['durationSeconds']));
    final actualDur = _duration(_actualSeconds(entry));

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: _border),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              color: style.bg,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: style.border),
            ),
            child: Icon(style.icon, size: 18, color: style.fg),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 7,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: style.bg,
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        '${_categories[category] ?? category ?? ''} · ${_kinds[kind] ?? kind ?? ''}',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          color: style.fg,
                        ),
                      ),
                    ),
                    if (status != null)
                      Builder(
                        builder: (_) {
                          final (bg, fg) = _statusColors(status);
                          return Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 7,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: bg,
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Text(
                              status,
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                                color: fg,
                              ),
                            ),
                          );
                        },
                      ),
                  ],
                ),
                const SizedBox(height: 5),
                if (title != null && '$title'.trim().isNotEmpty) ...[
                  Text(
                    _cleanActivityTitle('$title'),
                    style: const TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w700,
                      color: _ink,
                    ),
                  ),
                  const SizedBox(height: 3),
                ],
                Row(
                  children: [
                    const Icon(
                      Icons.access_time_rounded,
                      size: 12,
                      color: _muted,
                    ),
                    const SizedBox(width: 4),
                    Expanded(
                      child: Text(
                        _time(entry['occurredAtUtc'], timeZone),
                        style: const TextStyle(
                          fontSize: 11.5,
                          fontFeatures: [FontFeature.tabularFigures()],
                          color: _muted,
                        ),
                      ),
                    ),
                  ],
                ),
                if (entry['taskType'] != null && entry['taskType'] != 'Other')
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(
                      'Loại việc: ${farmTaskTypeLabels[entry['taskType']] ?? '${entry['taskType']}'}',
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: Color(0xFF334155),
                      ),
                    ),
                  ),
                if (entry['assigneeName'] != null &&
                    '${entry['assigneeName']}'.trim().isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Row(
                      children: [
                        const Icon(
                          Icons.person_outline_rounded,
                          size: 13,
                          color: Color(0xFF4338CA),
                        ),
                        const SizedBox(width: 4),
                        Expanded(
                          child: Text(
                            'Người nhận: ${entry['assigneeName']}',
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: Color(0xFF312E81),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                if (entry['actorName'] != null &&
                    '${entry['actorName']}'.trim().isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Row(
                      children: [
                        const Icon(
                          Icons.person_outline_rounded,
                          size: 13,
                          color: _primary,
                        ),
                        const SizedBox(width: 4),
                        Expanded(
                          child: Text(
                            '${category == 'Harvest'
                                ? 'Người ghi nhận'
                                : category == 'Alert'
                                ? 'Người xử lý'
                                : 'Người thực hiện'}: ${entry['actorName']}',
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: Color(0xFF065F46),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                if ((kind == 'Run' || kind == 'DeviceOn') &&
                    entry['triggerSource'] != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 3),
                    child: Text(
                      'Nguồn: ${_triggerSources[entry['triggerSource']] ?? entry['triggerSource']}',
                      style: const TextStyle(
                        fontSize: 12,
                        color: Color(0xFF475569),
                      ),
                    ),
                  ),
                if (const [
                      'Run',
                      'Schedule',
                      'DeviceOn',
                      'DeviceSchedule',
                    ].contains(kind) &&
                    (plannedDur != null || actualDur != null))
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(
                      [
                        if (plannedDur != null) 'Thời lượng đặt $plannedDur',
                        if ((kind == 'Run' || kind == 'DeviceOn') &&
                            actualDur != null)
                          'Chạy thực tế $actualDur',
                      ].join(' · '),
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: _ink,
                      ),
                    ),
                  ),
                if ((kind == 'Run' || kind == 'DeviceOn') &&
                    (entry['confirmedStartedAtUtc'] != null ||
                        entry['confirmedStoppedAtUtc'] != null))
                  Container(
                    margin: const EdgeInsets.only(top: 6),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 5,
                    ),
                    decoration: BoxDecoration(
                      color: const Color(0xFFF8FAFC),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: _border),
                    ),
                    child: Text(
                      '${kind == 'Run' ? 'Bơm' : 'Thiết bị'} bật lúc ${_time(entry['confirmedStartedAtUtc'], timeZone)} · tắt lúc ${_time(entry['confirmedStoppedAtUtc'], timeZone)}',
                      style: const TextStyle(
                        fontSize: 11.5,
                        fontFeatures: [FontFeature.tabularFigures()],
                        color: Color(0xFF334155),
                      ),
                    ),
                  ),
                if (quantity != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(
                      '${category == 'Harvest' ? 'Tổng sản lượng' : 'Số lượng'}: ${_quantity(quantity)} ${entry['unit'] ?? ''}',
                      style: const TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        color: _primary,
                      ),
                    ),
                  ),
                if (_cleanActivityDetail(entry['detail']) case final detail?)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(
                      detail,
                      style: const TextStyle(
                        fontSize: 12,
                        color: Color(0xFF475569),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
