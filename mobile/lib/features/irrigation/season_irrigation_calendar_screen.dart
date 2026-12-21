import '../../core/theme/app_theme.dart';
import 'package:flutter/material.dart';
import '../../core/models/models.dart';
import '../../core/services/api_service.dart';
import '../../core/widgets/wheel_time_picker.dart';
import '../zones/profile_irrigation_logic.dart';
import 'season_irrigation_logic.dart';
import 'season_irrigation_history_sheet.dart';
import '../../core/utils/user_error.dart';

const _ink = Color(0xFF0F172A);
const _muted = Color(0xFF64748B);
const _green = Color(0xFF047857);
const _amber = Color(0xFFD97706);

class StageInfo {
  final String id;
  final String name;
  final String shortName;
  final Color color;
  final Color bgColor;
  final Color borderColor;
  final String rangeText;

  const StageInfo({
    required this.id,
    required this.name,
    required this.shortName,
    required this.color,
    required this.bgColor,
    required this.borderColor,
    required this.rangeText,
  });
}

const _stagePalette = [
  (Color(0xFF047857), Color(0xFFECFDF5), Color(0xFFA7F3D0)),
  (Color(0xFF0284C7), Color(0xFFF0F9FF), Color(0xFFBAE6FD)),
  (Color(0xFFD97706), Color(0xFFFFFBEB), Color(0xFFFDE68A)),
  (Color(0xFFE11D48), Color(0xFFFFF1F2), Color(0xFFFECDD3)),
];

/// Giai đoạn THẬT của vụ: gom các ngày theo stageId mà backend trả về cho từng ngày.
List<StageInfo> seasonStages(SeasonIrrigationCalendar c) {
  final groups = <String, List<SeasonDay>>{};
  for (final d in c.inRangeDays) {
    (groups[d.stageId ?? ''] ??= []).add(d);
  }
  final result = <StageInfo>[];
  const unlinkedColors = (
    Color(0xFF475569),
    Color(0xFFF8FAFC),
    Color(0xFFCBD5E1),
  );
  for (final entry in groups.entries) {
    final days = entry.value;
    final named = entry.key.isNotEmpty;
    final colors = named
        ? _stagePalette[result.length % _stagePalette.length]
        : unlinkedColors;
    final name = named && days.first.stageName != null
        ? displayStageName(days.first.stageName)
        : 'Chưa gắn giai đoạn';
    final firstDay = days.first.dayNumber;
    final lastDay = days.last.dayNumber;
    result.add(
      StageInfo(
        id: entry.key,
        name: name,
        shortName: named ? 'Giai đoạn ${result.length + 1}' : 'Khác',
        color: colors.$1,
        bgColor: colors.$2,
        borderColor: colors.$3,
        rangeText: firstDay == lastDay
            ? 'Ngày $firstDay'
            : 'Ngày $firstDay–$lastDay',
      ),
    );
  }
  return result;
}

/// Giai đoạn chứa ngày [dayNum].
StageInfo getStageInfo(SeasonIrrigationCalendar c, int dayNum) {
  final id = c.day(dayNum)?.stageId ?? '';
  final stages = seasonStages(c);
  return stages.where((s) => s.id == id).firstOrNull ??
      const StageInfo(
        id: '',
        name: 'Chưa gắn giai đoạn',
        shortName: 'Khác',
        color: _muted,
        bgColor: Color(0xFFF8FAFC),
        borderColor: Color(0xFFE2E8F0),
        rangeText: '',
      );
}

DateTime? getDayDate(String startDateStr, int dayNumber) {
  try {
    final start = DateTime.parse(startDateStr);
    return start.add(Duration(days: dayNumber - 1));
  } catch (_) {
    return null;
  }
}

String getDayOfWeekName(DateTime date) {
  const days = ['T2', 'T3', 'T4', 'T5', 'T6', 'T7', 'CN'];
  return days[(date.weekday - 1) % 7];
}

String formatDisplayDate(DateTime date) {
  return '${date.day.toString().padLeft(2, '0')}/${date.month.toString().padLeft(2, '0')}';
}

String formatFullDate(DateTime date) {
  return '${date.day.toString().padLeft(2, '0')}/${date.month.toString().padLeft(2, '0')}/${date.year}';
}

// Ô trống của ca Sáng/Trưa/Chiều khi ngày đó KHÔNG có ca thật. Luôn TẮT để không bịa lịch tưới;
// chưa được người dùng chỉnh thì không gửi lên máy chủ (xem [sessionsToSave]).
const _placeholderMorning = ProfileSession(
  title: 'Tưới Sáng',
  startTime: '07:30',
  durationSeconds: 20 * 60,
  enabled: false,
  method: 'Tưới nhỏ giọt bù áp',
  waterPerPlantMl: 500,
);
const _placeholderNoon = ProfileSession(
  title: 'Tưới Trưa',
  startTime: '12:00',
  durationSeconds: 10 * 60,
  enabled: false,
  method: 'Tưới nhỏ giọt bù áp',
  waterPerPlantMl: 300,
);
const _placeholderAfternoon = ProfileSession(
  title: 'Tưới Chiều',
  startTime: '16:30',
  durationSeconds: 15 * 60,
  enabled: false,
  method: 'Tưới nhỏ giọt bù áp',
  waterPerPlantMl: 400,
);

bool isPlaceholderSession(ProfileSession s) =>
    identical(s, _placeholderMorning) ||
    identical(s, _placeholderNoon) ||
    identical(s, _placeholderAfternoon);

/// Chia ca thật của ngày vào 3 ô Sáng/Trưa/Chiều; ô không có ca thật dùng ô trống (đang tắt).
List<ProfileSession> extractDaySessions(SeasonDay? day) {
  final slots = _slotDaySessions(day);
  return [
    slots.morning ?? _placeholderMorning,
    slots.noon ?? _placeholderNoon,
    slots.afternoon ?? _placeholderAfternoon,
  ];
}

/// Ca thật của ngày KHÔNG nằm trong 3 ô (vd. ca thứ 2 buổi sáng): giữ lại để lưu không làm mất ca.
List<ProfileSession> extraDaySessions(SeasonDay? day) {
  final slots = _slotDaySessions(day);
  return [
    for (final s in day?.sessions ?? const <ProfileSession>[])
      if (!identical(s, slots.morning) &&
          !identical(s, slots.noon) &&
          !identical(s, slots.afternoon))
        s,
  ];
}

/// Danh sách ca sẽ gửi lên máy chủ: bỏ ô trống chưa chỉnh, giữ ca phụ.
List<ProfileSession> sessionsToSave(
  List<ProfileSession> slots,
  List<ProfileSession> extras,
) => [
  for (final s in slots)
    if (!isPlaceholderSession(s)) s,
  ...extras,
];

({ProfileSession? morning, ProfileSession? noon, ProfileSession? afternoon})
_slotDaySessions(SeasonDay? day) {
  ProfileSession? morning;
  ProfileSession? noon;
  ProfileSession? afternoon;
  for (final s in day?.sessions ?? const <ProfileSession>[]) {
    final l = s.title.toLowerCase();
    final h = int.tryParse(s.startTime.split(':').firstOrNull ?? '') ?? 0;
    if (morning == null && (l.contains('sáng') || h < 11)) {
      morning = s;
    } else if (noon == null && (l.contains('trưa') || (h >= 11 && h < 14))) {
      noon = s;
    } else if (afternoon == null && (l.contains('chiều') || h >= 14)) {
      afternoon = s;
    }
  }
  return (morning: morning, noon: noon, afternoon: afternoon);
}

/// Màn hình Cuốn Lịch Tưới 3 Ca Vụ Mùa Chuẩn VietGAP trên Mobile
/// Thiết kế đồng bộ 100% với phiên bản Web:
/// 1. Banner tiến trình vụ mùa, tên giống, khoảng ngày canh tác
/// 2. Thanh 4 Giai đoạn sinh trưởng (Cây con, Thân lá, Ra hoa, Thu hoạch)
/// 3. Lưới lịch tưới ngày với 3 chấm biểu thị ca tưới (Sáng, Trưa, Chiều)
/// 4. Bảng điều khiển chi tiết 3 Ca tưới tích hợp thao tác sao chép hàng loạt
class SeasonIrrigationCalendarScreen extends StatefulWidget {
  final ZoneModel zone;
  final String? seasonId;

  const SeasonIrrigationCalendarScreen({
    super.key,
    required this.zone,
    this.seasonId,
  });

  @override
  State<SeasonIrrigationCalendarScreen> createState() =>
      _SeasonIrrigationCalendarScreenState();
}

class _SeasonIrrigationCalendarScreenState
    extends State<SeasonIrrigationCalendarScreen> {
  bool _loading = true;
  String? _error;
  List<Map<String, dynamic>> _seasons = [];
  String? _seasonId;
  SeasonIrrigationCalendar? _cal;
  int _selected = 1;
  String _stageFilter = 'ALL';
  bool _busy = false;

  List<ProfileSession> _activeDaySessions = [];
  // Ca thật ngoài 3 ô Sáng/Trưa/Chiều của ngày đang chọn (giữ lại khi lưu).
  List<ProfileSession> _extraSessions = [];
  // Lịch tưới thật đang chạy hôm nay trên Zone (ControlSchedules): ưu tiên hiển thị cho ngày hôm nay thay vì lịch mẫu mặc định.
  List<ProfileSession> _todayLiveSessions = const [];
  bool _hasUnsavedChanges = false;
  final ScrollController _gridScrollController = ScrollController();

  String _err(Object e) => userFacingError(e);

  @override
  void initState() {
    super.initState();
    _load(seasonId: widget.seasonId);
  }

  @override
  void dispose() {
    _gridScrollController.dispose();
    super.dispose();
  }

  int _loadSeq = 0;

  bool _isScheduleForToday(ScheduleModel s, DateTime now) {
    final cron = s.cronExpression.trim();
    if (cron.isEmpty) {
      return s.daysOfWeek.isEmpty || s.daysOfWeek.contains('${now.weekday}');
    }
    if (RegExp(r'\*\s+\*\s+\*').hasMatch(cron)) return true;
    final parts = cron.split(RegExp(r'\s+'));
    if (parts.length >= 5) {
      final dow = parts[4].toUpperCase();
      if (dow == '*' || dow == '?') return true;
      final rangeMatch = RegExp(r'^(\d)-(\d)$').firstMatch(dow);
      if (rangeMatch != null) {
        final start = int.parse(rangeMatch.group(1)!);
        final end = int.parse(rangeMatch.group(2)!);
        if (now.weekday >= start && now.weekday <= end) return true;
      }
      for (final it in dow.split(',')) {
        final d = int.tryParse(it.trim());
        if (d != null && (d == now.weekday || (d == 0 && now.weekday == 7))) {
          return true;
        }
      }
    }
    return s.daysOfWeek.isEmpty;
  }

  SeasonDay? _effectiveDay(SeasonIrrigationCalendar? cal, int dayNumber) {
    final d = cal?.day(dayNumber);
    if (d == null) return null;
    if (cal?.todayDayNumber == dayNumber &&
        !d.isOverride &&
        _todayLiveSessions.isNotEmpty) {
      return SeasonDay(
        dayNumber: d.dayNumber,
        date: d.date,
        stageId: d.stageId,
        stageName: d.stageName,
        source: d.source,
        outOfRange: d.outOfRange,
        sessions: _todayLiveSessions,
      );
    }
    return d;
  }

  Future<void> _load({String? seasonId}) async {
    final seq = ++_loadSeq;
    final zoneId = widget.zone.zoneId;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final all = await CropApi.getPlantingSeasons(zoneId: zoneId);
      if (!mounted || seq != _loadSeq || widget.zone.zoneId != zoneId) return;
      final usable = [
        for (final s in all)
          if ('${s['status']}' == 'InProgress' || '${s['status']}' == 'Planned')
            s,
      ];
      _seasons = usable;
      final wantedId = (seasonId ?? _seasonId)?.toLowerCase();
      Map<String, dynamic>? pick = wantedId == null
          ? null
          : usable
                .where((s) => '${s['seasonId']}'.toLowerCase() == wantedId)
                .firstOrNull;
      pick ??=
          usable.where((s) => '${s['status']}' == 'InProgress').firstOrNull ??
          usable.firstOrNull;
      if (pick == null) {
        if (!mounted || seq != _loadSeq) return;
        setState(() {
          _seasonId = null;
          _cal = null;
          _todayLiveSessions = const [];
          _loading = false;
        });
        return;
      }
      final id = '${pick['seasonId']}';
      final results = await Future.wait<Object?>([
        CropApi.getSeasonIrrigation(zoneId, id),
        AutomationApi.fetchZoneSchedules(
          zoneId,
        ).then<Object?>((v) => v).catchError((Object _) => <ScheduleModel>[]),
      ]);
      if (!mounted || seq != _loadSeq || widget.zone.zoneId != zoneId) return;
      final json = results[0]! as Map<String, dynamic>;
      final schedules = results[1] as List<ScheduleModel>? ?? const [];
      final now = DateTime.now();
      final targetSeasonLower = id.toLowerCase();
      final todayLive = [
        for (final s in schedules)
          if (_isScheduleForToday(s, now) &&
              (s.plantingSeasonId == null ||
                  s.plantingSeasonId!.isEmpty ||
                  s.plantingSeasonId!.toLowerCase() == targetSeasonLower))
            ProfileSession(
              title: s.name.isNotEmpty ? s.name : 'Tưới định kỳ',
              startTime: s.startTime,
              durationSeconds: s.durationMinutes * 60,
              enabled: s.isEnabled,
              method: s.actuatorName.isNotEmpty ? s.actuatorName : null,
            ),
      ]..sort((a, b) => a.startTime.compareTo(b.startTime));
      final cal = SeasonIrrigationCalendar.fromJson(json);
      final initialDay = cal.todayDayNumber ?? 1;
      setState(() {
        _seasonId = id;
        _cal = cal;
        _todayLiveSessions = todayLive;
        _selected = initialDay;
        _stageFilter = 'ALL';
        final eff = _effectiveDay(cal, initialDay);
        _activeDaySessions = extractDaySessions(eff);
        _extraSessions = extraDaySessions(eff);
        _hasUnsavedChanges = false;
        _loading = false;
      });
    } catch (e) {
      if (mounted && seq == _loadSeq) {
        setState(() {
          _error = _err(e);
          _loading = false;
        });
      }
    }
  }

  void _toast(String text, {bool error = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(text),
        backgroundColor: error ? const Color(0xFFDC2626) : _green,
        behavior: SnackBarBehavior.floating,
        duration: const Duration(seconds: 3),
      ),
    );
  }

  void _onSelectDay(int dayNumber) {
    if (_selected == dayNumber) return;
    setState(() {
      _selected = dayNumber;
      final d = _effectiveDay(_cal, dayNumber);
      _activeDaySessions = extractDaySessions(d);
      _extraSessions = extraDaySessions(d);
      _hasUnsavedChanges = false;
    });
  }

  Future<void> _write(
    Future<Map<String, dynamic>> Function() call,
    String success,
  ) async {
    setState(() => _busy = true);
    try {
      final json = await call();
      if (!mounted) return;
      final updated = SeasonIrrigationCalendar.fromJson(json);
      setState(() {
        _cal = updated;
        final d = _effectiveDay(updated, _selected);
        _activeDaySessions = extractDaySessions(d);
        _extraSessions = extraDaySessions(d);
        _hasUnsavedChanges = false;
      });
      _toast(success);
    } catch (e) {
      if (mounted) _toast('Không lưu được: ${_err(e)}', error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _saveDays(
    List<int> days,
    List<ProfileSession> sessions,
    String success,
  ) {
    final c = _cal!;
    return _write(
      () => CropApi.updateSeasonIrrigation(c.zoneId, c.seasonId, [
        for (final d in days) dayIrrigationPayload(d, sessions),
      ]),
      success,
    );
  }

  Future<bool> _confirm(String title, String body, String action) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: Text(
          title,
          style: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
        ),
        content: Text(body, style: const TextStyle(fontSize: 13, height: 1.4)),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Hủy'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: _green),
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(action),
          ),
        ],
      ),
    );
    return ok == true;
  }

  Future<void> _saveCurrentDay() async {
    await _saveDays(
      [_selected],
      sessionsToSave(_activeDaySessions, _extraSessions),
      'Đã lưu cấu hình tưới ngày $_selected.',
    );
  }

  Future<void> _applyToStage() async {
    final c = _cal!;
    final selectedDay = c.day(_selected);
    // Dùng giai đoạn THẬT của hồ sơ (stageId backend trả theo từng ngày).
    // Không có stageId thì không đoán theo tỷ lệ ngày, để tránh ghi nhầm sang giai đoạn khác.
    if (selectedDay == null || selectedDay.stageId == null) {
      _toast(
        'Ngày này chưa gắn giai đoạn của hồ sơ nên không áp dụng theo giai đoạn được.',
        error: true,
      );
      return;
    }
    final stageName = selectedDay.stageName != null
        ? displayStageName(selectedDay.stageName)
        : 'giai đoạn này';
    final days = targetDays(c, selectedDay, wholeSeason: false);
    final currentStage = (name: stageName);
    final ok = await _confirm(
      'Áp dụng cho toàn bộ ${currentStage.name}?',
      'Cấu hình tưới của Ngày $_selected sẽ được sao chép cho toàn bộ ${days.length} ngày trong giai đoạn này.',
      'Áp dụng ngay',
    );
    if (!ok || !mounted) return;
    await _saveDays(
      days,
      sessionsToSave(_activeDaySessions, _extraSessions),
      'Đã sao chép cấu hình Ngày $_selected cho toàn bộ ${currentStage.name}!',
    );
  }

  Future<void> _applyToAllDays() async {
    final c = _cal!;
    final days = [for (final d in c.inRangeDays) d.dayNumber];
    final ok = await _confirm(
      'Áp dụng cho cả vụ (${c.totalDays} ngày)?',
      'Cấu hình tưới của Ngày $_selected sẽ được áp dụng cho tất cả ${days.length} ngày trong toàn bộ mùa vụ canh tác.',
      'Áp dụng cả vụ',
    );
    if (!ok || !mounted) return;
    await _saveDays(
      days,
      sessionsToSave(_activeDaySessions, _extraSessions),
      'Đã áp dụng lịch tưới Ngày $_selected cho tất cả ${days.length} ngày của mùa vụ!',
    );
  }

  Future<void> _resetSelectedDay() async {
    final c = _cal!;
    final ok = await _confirm(
      'Khôi phục Ngày $_selected về chuẩn gốc?',
      'Ngày $_selected sẽ quay về cấu hình lịch mẫu VietGAP mặc định của Thư viện Cây trồng.',
      'Khôi phục ngày này',
    );
    if (!ok || !mounted) return;
    await _write(
      () => CropApi.resetSeasonIrrigation(
        c.zoneId,
        c.seasonId,
        dayNumber: _selected,
      ),
      'Đã khôi phục Ngày $_selected về lịch mẫu chuẩn!',
    );
  }

  Future<void> _resetAllToTemplate() async {
    final c = _cal!;
    final ok = await _confirm(
      'Khôi phục toàn bộ mùa vụ về chuẩn gốc?',
      'Mọi tùy chỉnh riêng của bạn cho ${c.overrideDayCount} ngày sẽ bị xóa và quay về lịch chuẩn VietGAP mặc định.',
      'Khôi phục tất cả',
    );
    if (!ok || !mounted) return;
    await _write(
      () => CropApi.resetSeasonIrrigation(c.zoneId, c.seasonId),
      'Đã khôi phục toàn bộ mùa vụ về chuẩn VietGAP gốc!',
    );
  }

  static const int _kMaxSessionsPerDay = 8;

  ProfileSession _sessionAt(int index) => index < _activeDaySessions.length
      ? _activeDaySessions[index]
      : _extraSessions[index - _activeDaySessions.length];

  void _setSessionAt(int index, ProfileSession updated) {
    if (index < _activeDaySessions.length) {
      _activeDaySessions[index] = updated;
    } else {
      _extraSessions[index - _activeDaySessions.length] = updated;
    }
  }

  int get _savedSessionCount =>
      sessionsToSave(_activeDaySessions, _extraSessions).length;

  void _addExtraSession() {
    if (_busy || !(_cal?.isEditable ?? false)) return;
    if (_savedSessionCount >= _kMaxSessionsPerDay) return;
    final usedTimes = {
      for (final s in _activeDaySessions)
        if (!isPlaceholderSession(s)) s.startTime,
      for (final s in _extraSessions) s.startTime,
    };
    const candidates = [
      '09:00',
      '14:30',
      '18:00',
      '05:30',
      '10:30',
      '15:00',
      '19:30',
      '20:30',
    ];
    final nextTime = candidates.firstWhere(
      (t) => !usedTimes.contains(t),
      orElse: () => '09:00',
    );
    setState(() {
      _extraSessions.add(
        ProfileSession(
          title: 'Ca bổ sung ${_extraSessions.length + 1}',
          startTime: nextTime,
          durationSeconds: 10 * 60,
          enabled: true,
          method: 'Tưới nhỏ giọt bù áp',
        ),
      );
      _hasUnsavedChanges = true;
    });
  }

  void _removeExtraSession(int extraIndex) {
    if (_busy || !(_cal?.isEditable ?? false)) return;
    if (extraIndex < 0 || extraIndex >= _extraSessions.length) return;
    setState(() {
      _extraSessions.removeAt(extraIndex);
      _hasUnsavedChanges = true;
    });
  }

  void _toggleSession(int index, bool val) {
    if (_busy || !(_cal?.isEditable ?? false)) return;
    setState(() {
      _setSessionAt(index, _sessionAt(index).copyWith(enabled: val));
      _hasUnsavedChanges = true;
    });
  }

  Future<void> _pickTime(int index) async {
    if (_busy || !(_cal?.isEditable ?? false)) return;
    final current = _sessionAt(index).startTime;
    final parts = current.split(':');
    final initial = TimeOfDay(
      hour: int.tryParse(parts.firstOrNull ?? '7') ?? 7,
      minute: int.tryParse(parts.elementAtOrNull(1) ?? '30') ?? 30,
    );
    final picked = await showWheelTimePicker(
      context,
      initialTime: initial,
      title: 'Chọn giờ bắt đầu',
    );
    if (picked != null && mounted && !_busy) {
      final hh = picked.hour.toString().padLeft(2, '0');
      final mm = picked.minute.toString().padLeft(2, '0');
      setState(() {
        _setSessionAt(index, _sessionAt(index).copyWith(startTime: '$hh:$mm'));
        _hasUnsavedChanges = true;
      });
    }
  }

  void _adjustDuration(int index, int deltaMinutes) {
    if (_busy || !(_cal?.isEditable ?? false)) return;
    final currentMin = (_sessionAt(index).durationSeconds / 60).round();
    final newMin = (currentMin + deltaMinutes).clamp(1, 30);
    setState(() {
      _setSessionAt(
        index,
        _sessionAt(index).copyWith(durationSeconds: newMin * 60),
      );
      _hasUnsavedChanges = true;
    });
  }

  @override
  Widget build(BuildContext context) {
    final textScaler = MediaQuery.textScalerOf(context);
    final titleHeight =
        textScaler.scale(16) * 2.4 + textScaler.scale(11) * 1.2 + 12;
    return Scaffold(
      backgroundColor: AppColors.farmCanvas,
      appBar: AppBar(
        toolbarHeight: titleHeight.clamp(kToolbarHeight, double.infinity),
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Lịch tưới vụ mùa',
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 16,
                height: 1.2,
                fontWeight: FontWeight.bold,
                color: AppColors.ink,
              ),
            ),
            Text(
              'Zone: ${widget.zone.name}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 11,
                height: 1.2,
                color: AppColors.ink,
              ),
            ),
          ],
        ),
        backgroundColor: AppColors.farmCanvas,
        foregroundColor: AppColors.ink,
        elevation: 0,
        actions: [
          if (_cal != null)
            IconButton(
              icon: const Icon(Icons.history_rounded, color: AppColors.ink),
              tooltip: 'Lịch sử tưới của vụ',
              onPressed: _busy
                  ? null
                  : () => showSeasonIrrigationHistorySheet(
                      context,
                      zoneId: _cal!.zoneId,
                      zoneName: widget.zone.name,
                      seasonId: _cal!.seasonId,
                      seasonName: _cal!.seasonName,
                    ),
            ),
          IconButton(
            icon: const Icon(Icons.refresh, color: AppColors.ink),
            tooltip: 'Tải lại',
            onPressed: _busy ? null : () => _load(seasonId: _seasonId),
          ),
          if (_cal != null && _cal!.isEditable && _cal!.hasOverrides)
            IconButton(
              icon: const Icon(Icons.restart_alt_rounded, color: AppColors.ink),
              tooltip: 'Khôi phục chuẩn gốc',
              onPressed: _busy ? null : _resetAllToTemplate,
            ),
        ],
        bottom: _busy
            ? const PreferredSize(
                preferredSize: Size.fromHeight(3),
                child: LinearProgressIndicator(
                  minHeight: 3,
                  backgroundColor: Color(0xFFCAE5D6),
                  color: AppColors.primaryDark,
                ),
              )
            : null,
      ),
      body: _buildBody(),
    );
  }

  Widget _buildBody() {
    if (_loading) {
      return const Center(child: CircularProgressIndicator(color: _green));
    }
    if (_error != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(
                Icons.error_outline,
                size: 48,
                color: Color(0xFFDC2626),
              ),
              const SizedBox(height: 12),
              Text(
                'Không tải được lịch tưới của vụ: $_error',
                textAlign: TextAlign.center,
                style: const TextStyle(color: _ink),
              ),
              const SizedBox(height: 14),
              FilledButton(
                style: FilledButton.styleFrom(backgroundColor: _green),
                onPressed: _load,
                child: const Text('Thử lại'),
              ),
            ],
          ),
        ),
      );
    }
    final c = _cal;
    if (c == null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.calendar_today, size: 48, color: _muted),
              const SizedBox(height: 12),
              const Text(
                'Zone chưa có vụ trồng đang chạy hoặc dự kiến. Vui lòng tạo vụ trồng cho Zone trước.',
                textAlign: TextAlign.center,
                style: TextStyle(color: _muted),
              ),
              const SizedBox(height: 14),
              OutlinedButton(onPressed: _load, child: const Text('Tải lại')),
            ],
          ),
        ),
      );
    }

    final days = c.inRangeDays;
    final visibleDays = _stageFilter == 'ALL'
        ? days
        : [
            for (final d in days)
              if ((d.stageId ?? '') == _stageFilter) d,
          ];

    final selectedDay = c.day(_selected) ?? days.firstOrNull;

    return RefreshIndicator(
      color: _green,
      onRefresh: () => _load(seasonId: _seasonId),
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(14),
        children: [
          // 1. Main Header Banner (Tiến trình vụ mùa & thông số)
          _buildHeaderBanner(c),
          const SizedBox(height: 10),
          if (c.seasonStatus == 'InProgress') ...[
            _buildAutoSyncNote(c),
            const SizedBox(height: 14),
          ],

          // 2. 4 Growth Stages Bar (Tổng quan 4 Giai đoạn sinh trưởng)
          _buildGrowthStagesOverview(c),
          const SizedBox(height: 14),

          // 3. Filter & Legend Bar (Thanh lọc & chú thích ca tưới)
          _buildFilterAndLegend(c),
          const SizedBox(height: 10),

          // 4. Calendar Day Grid (Lưới lịch tưới cả vụ)
          _buildCalendarGrid(c, visibleDays),
          const SizedBox(height: 14),

          // 5. Selected Day Detail & Editing Control Panel (Chi tiết 3 Ca tưới)
          if (selectedDay != null) _buildSelectedDayPanel(c, selectedDay),
          const SizedBox(height: 14),

          // Stale notification if needed
          if (c.isStale || c.outOfRangeDays.isNotEmpty) ...[
            _buildStaleBanner(c),
            const SizedBox(height: 14),
          ],

          const SizedBox(height: 24),
        ],
      ),
    );
  }

  /// Cho biết thiết bị có đang tưới theo kế hoạch từng ngày hay không.
  Widget _buildAutoSyncNote(SeasonIrrigationCalendar c) {
    final on = c.autoSyncEnabled;
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: on ? const Color(0xFFECFDF5) : const Color(0xFFFFFBEB),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: on ? const Color(0xFFA7F3D0) : const Color(0xFFFDE68A),
        ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            on ? Icons.sync_rounded : Icons.sync_disabled_rounded,
            size: 18,
            color: on ? const Color(0xFF047857) : const Color(0xFFB45309),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              on
                  ? 'Tự đồng bộ hằng ngày: BẬT. Mỗi ngày lịch tưới tự động của khu được thay bằng các ca của ngày đó trong kế hoạch này.'
                  : 'Tự đồng bộ hằng ngày: TẮT. Lịch tưới tự động không tự đổi theo kế hoạch từng ngày. Bấm "Đồng bộ lịch" (không chọn giai đoạn) để bật.',
              style: const TextStyle(fontSize: 12, color: Color(0xFF334155)),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildHeaderBanner(SeasonIrrigationCalendar c) {
    final startDt = getDayDate(c.startDate, 1);
    final endDt = getDayDate(c.startDate, c.totalDays);
    final startStr = startDt != null ? formatDisplayDate(startDt) : c.startDate;
    final endStr = endDt != null
        ? formatDisplayDate(endDt)
        : 'Ngày ${c.totalDays}';

    final todayNum = c.todayDayNumber;
    final todayStage = todayNum != null ? getStageInfo(c, todayNum) : null;

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [Color(0xFFECFDF5), Color(0xFFF0FDF4), Colors.white],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: const Color(0xFFA7F3D0)),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF047857).withValues(alpha: 0.06),
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  gradient: const LinearGradient(
                    colors: [Color(0xFF047857), Color(0xFF047857)],
                  ),
                  borderRadius: BorderRadius.circular(14),
                  boxShadow: [
                    BoxShadow(
                      color: const Color(0xFF047857).withValues(alpha: 0.3),
                      blurRadius: 8,
                      offset: const Offset(0, 3),
                    ),
                  ],
                ),
                child: const Icon(
                  Icons.calendar_month,
                  color: Colors.white,
                  size: 22,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  'Cuốn Lịch Tưới 3 Ca Vụ Mùa (${c.totalDays} Ngày)',
                  style: const TextStyle(
                    fontSize: 14.5,
                    fontWeight: FontWeight.bold,
                    color: _ink,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 4,
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                decoration: BoxDecoration(
                  color: const Color(0xFFD1FAE5),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: const Color(0xFFA7F3D0)),
                ),
                child: Text(
                  c.profileName,
                  style: const TextStyle(
                    fontSize: 10.5,
                    fontWeight: FontWeight.bold,
                    color: Color(0xFF065F46),
                  ),
                ),
              ),
              if (_seasons.length > 1)
                PopupMenuButton<String>(
                  tooltip: 'Chọn vụ trồng',
                  initialValue: _seasonId,
                  enabled: !_busy,
                  onSelected: (v) => _load(seasonId: v),
                  itemBuilder: (context) => [
                    for (final s in _seasons)
                      PopupMenuItem(
                        value: '${s['seasonId']}',
                        child: Text(
                          '${s['name']} (${s['status'] == 'InProgress' ? 'đang chạy' : 'dự kiến'})',
                          style: const TextStyle(fontSize: 12),
                        ),
                      ),
                  ],
                  child: Container(
                    constraints: const BoxConstraints(minHeight: 48),
                    alignment: Alignment.centerLeft,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 6,
                    ),
                    decoration: BoxDecoration(
                      color: const Color(0xFFE2E8F0),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Flexible(
                          child: Text(
                            c.seasonName,
                            style: const TextStyle(
                              fontSize: 12,
                              color: _ink,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        const SizedBox(width: 2),
                        const Icon(
                          Icons.arrow_drop_down,
                          size: 14,
                          color: _ink,
                        ),
                      ],
                    ),
                  ),
                )
              else
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 7,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: const Color(0xFFE2E8F0),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    c.seasonName,
                    style: const TextStyle(fontSize: 10.5, color: _ink),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            'Tiến trình canh tác Ngày 1 ➔ Ngày ${c.totalDays} ($startStr ➔ $endStr). Múi giờ: ${c.timeZone}.',
            style: const TextStyle(fontSize: 12, color: _muted, height: 1.4),
          ),
          const SizedBox(height: 10),
          const Divider(height: 1, color: Color(0xFFD1FAE5)),
          const SizedBox(height: 10),

          // Sub parameters row
          Wrap(
            spacing: 8,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              if (todayNum != null && todayStage != null)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: const Color(0xFFD1FAE5),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: const Color(0xFFA7F3D0)),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.auto_awesome, size: 13, color: _green),
                      const SizedBox(width: 4),
                      Flexible(
                        child: Text(
                          'Hôm nay: Ngày $todayNum/${c.totalDays} (${todayStage.shortName})',
                          style: const TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.bold,
                            color: Color(0xFF065F46),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: const Color(0xFFCBD5E1)),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.verified_user, size: 13, color: _green),
                    const SizedBox(width: 4),
                    Flexible(
                      child: Text(
                        'Tùy chỉnh riêng cho Zone ${widget.zone.name}',
                        style: const TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          color: _ink,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildGrowthStagesOverview(SeasonIrrigationCalendar c) {
    final stages = seasonStages(c);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            const Expanded(
              child: Text(
                'GIAI ĐOẠN SINH TRƯỞNG VIETGAP',
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.bold,
                  color: Color(0xFF475569),
                  letterSpacing: 0.5,
                ),
              ),
            ),
            if (_stageFilter != 'ALL')
              InkWell(
                onTap: () => setState(() => _stageFilter = 'ALL'),
                borderRadius: BorderRadius.circular(8),
                child: const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  child: Text(
                    'Xem tất cả',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: Color(0xFF0B5E56),
                    ),
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 8),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          physics: const BouncingScrollPhysics(),
          child: Row(
            children: [
              for (var idx = 0; idx < stages.length; idx++) ...[
                if (idx > 0) const SizedBox(width: 8),
                Builder(
                  builder: (_) {
                    final st = stages[idx];
                    final isFilter = _stageFilter == st.id;
                    return InkWell(
                      onTap: () {
                        setState(() {
                          _stageFilter = isFilter ? 'ALL' : st.id;
                        });
                      },
                      borderRadius: BorderRadius.circular(14),
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 160),
                        constraints: const BoxConstraints(minWidth: 132),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 9,
                        ),
                        decoration: BoxDecoration(
                          color: st.bgColor,
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(
                            color: isFilter ? st.color : st.borderColor,
                            width: isFilter ? 2 : 1,
                          ),
                          boxShadow: isFilter
                              ? [
                                  BoxShadow(
                                    color: st.color.withValues(alpha: 0.14),
                                    blurRadius: 6,
                                    offset: const Offset(0, 2),
                                  ),
                                ]
                              : null,
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Container(
                                  width: 7,
                                  height: 7,
                                  decoration: BoxDecoration(
                                    color: st.color,
                                    shape: BoxShape.circle,
                                  ),
                                ),
                                const SizedBox(width: 5),
                                Flexible(
                                  child: Text(
                                    st.shortName,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w800,
                                      color: st.color,
                                    ),
                                  ),
                                ),
                                if (isFilter) ...[
                                  const SizedBox(width: 5),
                                  Icon(
                                    Icons.check_circle,
                                    size: 13,
                                    color: st.color,
                                  ),
                                ],
                              ],
                            ),
                            const SizedBox(height: 3),
                            Text(
                              st.name,
                              style: const TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w700,
                                color: _ink,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            const SizedBox(height: 5),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 7,
                                vertical: 2,
                              ),
                              decoration: BoxDecoration(
                                color: Colors.white.withValues(alpha: 0.85),
                                borderRadius: BorderRadius.circular(6),
                                border: Border.all(
                                  color: st.borderColor.withValues(alpha: 0.7),
                                ),
                              ),
                              child: Text(
                                st.rangeText,
                                style: TextStyle(
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.w700,
                                  color: st.color,
                                  fontFeatures: const [
                                    FontFeature.tabularFigures(),
                                  ],
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildFilterAndLegend(SeasonIrrigationCalendar c) {
    final todayNum = c.todayDayNumber;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 6,
          runSpacing: 4,
          children: [
            ChoiceChip(
              label: Text(
                'Tất cả (${c.totalDays} ngày)',
                style: const TextStyle(fontSize: 11.5),
              ),
              selected: _stageFilter == 'ALL',
              selectedColor: const Color(0xFF0F172A),
              checkmarkColor: Colors.white,
              labelStyle: TextStyle(
                color: _stageFilter == 'ALL' ? Colors.white : _ink,
                fontWeight: FontWeight.bold,
              ),
              onSelected: (_) => setState(() => _stageFilter = 'ALL'),
            ),
            if (todayNum != null)
              ActionChip(
                avatar: const Icon(Icons.my_location, size: 14, color: _green),
                label: Text(
                  'Hôm nay (Ngày $todayNum)',
                  style: const TextStyle(
                    fontSize: 11.5,
                    color: _green,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                backgroundColor: const Color(0xFFD1FAE5),
                side: const BorderSide(color: Color(0xFFA7F3D0)),
                onPressed: () {
                  _onSelectDay(todayNum);
                  setState(() => _stageFilter = 'ALL');
                },
              ),
          ],
        ),
        const SizedBox(height: 6),
        // Chú thích: tự xuống dòng để thấy đủ 4 mục trên màn hẹp.
        Wrap(
          spacing: 12,
          runSpacing: 4,
          children: [
            _legendDot(const Color(0xFFF59E0B), 'Ca Sáng (Khởi động)'),
            _legendDot(const Color(0xFFF43F5E), 'Ca Trưa (Hạ nhiệt)'),
            _legendDot(const Color(0xFF6366F1), 'Ca Chiều (Bổ sung)'),
            _legendDot(_green, 'Đã tùy biến'),
          ],
        ),
      ],
    );
  }

  Widget _legendDot(Color color, String text) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 8,
          height: 8,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        const SizedBox(width: 4),
        Flexible(
          child: Text(
            text,
            style: const TextStyle(fontSize: 11, color: _muted),
          ),
        ),
      ],
    );
  }

  Widget _buildCalendarGrid(SeasonIrrigationCalendar c, List<SeasonDay> days) {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: const Color(0xFFE2E8F0)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.03),
            blurRadius: 8,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Table header
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            decoration: const BoxDecoration(
              gradient: LinearGradient(
                colors: [
                  Color(0xFF047857),
                  Color(0xFF047857),
                  Color(0xFF0D9488),
                ],
              ),
              borderRadius: BorderRadius.only(
                topLeft: Radius.circular(17),
                topRight: Radius.circular(17),
              ),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Flexible(
                  child: Row(
                    children: [
                      const Icon(
                        Icons.auto_awesome,
                        size: 14,
                        color: Color(0xFFFDE68A),
                      ),
                      const SizedBox(width: 6),
                      Flexible(
                        child: Text(
                          'LƯỚI LỊCH TƯỚI ${c.totalDays} NGÀY VỤ MÙA',
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.bold,
                            color: Colors.white,
                            letterSpacing: 0.5,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  '${days.length} / ${c.totalDays} ngày',
                  style: const TextStyle(fontSize: 11, color: Colors.white70),
                ),
              ],
            ),
          ),

          // Day cells grid (giới hạn chiều cao + thanh trượt khi nhiều ngày để không bị quá dài)
          Builder(
            builder: (context) {
              final scrollable = days.length > 16;
              final gridContent = LayoutBuilder(
                builder: (context, constraints) {
                  final totalWidth = constraints.maxWidth;
                  const spacing = 6.0;
                  final minCellWidth = MediaQuery.textScalerOf(
                    context,
                  ).scale(68);
                  final cols =
                      ((totalWidth + spacing) / (minCellWidth + spacing))
                          .floor()
                          .clamp(1, 5);
                  final cellWidth = ((totalWidth - (cols - 1) * spacing) / cols)
                      .floorToDouble();
                  return Wrap(
                    spacing: spacing,
                    runSpacing: spacing,
                    children: [
                      for (final d in days)
                        SizedBox(width: cellWidth, child: _buildDayCell(c, d)),
                    ],
                  );
                },
              );
              if (!scrollable) {
                return Padding(
                  padding: const EdgeInsets.all(10),
                  child: gridContent,
                );
              }
              return Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  ConstrainedBox(
                    key: const ValueKey('calendar_grid_scroll_box'),
                    constraints: const BoxConstraints(maxHeight: 336),
                    child: ScrollbarTheme(
                      data: ScrollbarThemeData(
                        thumbColor: WidgetStateProperty.all(
                          const Color(0xFF0B5E56).withValues(alpha: 0.72),
                        ),
                        trackColor: WidgetStateProperty.all(
                          const Color(0xFFE2E8F0),
                        ),
                        trackBorderColor: WidgetStateProperty.all(
                          Colors.transparent,
                        ),
                        radius: const Radius.circular(6),
                        thickness: WidgetStateProperty.all(6),
                      ),
                      child: Scrollbar(
                        controller: _gridScrollController,
                        thumbVisibility: true,
                        trackVisibility: true,
                        interactive: true,
                        child: SingleChildScrollView(
                          controller: _gridScrollController,
                          primary: false,
                          padding: const EdgeInsets.fromLTRB(10, 10, 18, 10),
                          child: gridContent,
                        ),
                      ),
                    ),
                  ),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 6,
                    ),
                    decoration: const BoxDecoration(
                      color: Color(0xFFF8FAFC),
                      border: Border(top: BorderSide(color: Color(0xFFE2E8F0))),
                      borderRadius: BorderRadius.only(
                        bottomLeft: Radius.circular(17),
                        bottomRight: Radius.circular(17),
                      ),
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        const Icon(
                          Icons.unfold_more_rounded,
                          size: 14,
                          color: _muted,
                        ),
                        const SizedBox(width: 4),
                        Flexible(
                          child: Text(
                            'Cuộn hoặc kéo thanh trượt bên phải để xem đủ ${days.length} ngày',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 10.5,
                              color: _muted,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              );
            },
          ),
        ],
      ),
    );
  }

  Widget _buildDayCell(SeasonIrrigationCalendar c, SeasonDay d) {
    final isSelected = d.dayNumber == _selected;
    final isToday = c.todayDayNumber == d.dayNumber;
    final stage = getStageInfo(c, d.dayNumber);
    final dayDt = getDayDate(c.startDate, d.dayNumber);
    final displayDate = dayDt != null ? formatDisplayDate(dayDt) : d.shortDate;
    final dayOfWeek = dayDt != null ? getDayOfWeekName(dayDt) : '';

    final effectiveDay = _effectiveDay(c, d.dayNumber) ?? d;
    final daySessions = isSelected
        ? _activeDaySessions
        : extractDaySessions(effectiveDay);
    final morning = daySessions[0];
    final noon = daySessions[1];
    final afternoon = daySessions[2];

    return InkWell(
      key: ValueKey('calendar_day_${d.dayNumber}'),
      onTap: () => _onSelectDay(d.dayNumber),
      borderRadius: BorderRadius.circular(12),
      child: Container(
        width: double.infinity,
        constraints: const BoxConstraints(minHeight: 72),
        padding: const EdgeInsets.all(5),
        decoration: BoxDecoration(
          color: isSelected
              ? const Color(0xFFECFDF5)
              : isToday
              ? const Color(0xFFFFFBEB)
              : Colors.white,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: isSelected
                ? _green
                : isToday
                ? _amber
                : const Color(0xFFE2E8F0),
            width: isSelected ? 2 : 1,
          ),
          boxShadow: isSelected
              ? [
                  BoxShadow(
                    color: _green.withValues(alpha: 0.15),
                    blurRadius: 6,
                    offset: const Offset(0, 2),
                  ),
                ]
              : null,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            // Top: Day number + customized indicator
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  'N${d.dayNumber}',
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.bold,
                    color: isSelected ? const Color(0xFF065F46) : _ink,
                  ),
                ),
                if (d.isOverride)
                  Container(
                    width: 7,
                    height: 7,
                    decoration: const BoxDecoration(
                      color: _green,
                      shape: BoxShape.circle,
                    ),
                  )
                else if (isToday)
                  Container(
                    width: 7,
                    height: 7,
                    decoration: const BoxDecoration(
                      color: _amber,
                      shape: BoxShape.circle,
                    ),
                  ),
              ],
            ),

            // Mid: Date + day of week
            const SizedBox(height: 2),
            Text(
              '$displayDate $dayOfWeek',
              style: TextStyle(
                fontSize: 9.5,
                fontWeight: FontWeight.w500,
                color: isSelected ? const Color(0xFF047857) : _muted,
              ),
            ),

            // Bottom: 3 Session indicator dots + Stage short pill
            const SizedBox(height: 4),
            Wrap(
              spacing: 4,
              runSpacing: 2,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (morning.enabled)
                      Container(
                        width: 5,
                        height: 5,
                        margin: const EdgeInsets.only(right: 2),
                        decoration: const BoxDecoration(
                          color: Color(0xFFF59E0B),
                          shape: BoxShape.circle,
                        ),
                      ),
                    if (noon.enabled)
                      Container(
                        width: 5,
                        height: 5,
                        margin: const EdgeInsets.only(right: 2),
                        decoration: const BoxDecoration(
                          color: Color(0xFFF43F5E),
                          shape: BoxShape.circle,
                        ),
                      ),
                    if (afternoon.enabled)
                      Container(
                        width: 5,
                        height: 5,
                        decoration: const BoxDecoration(
                          color: Color(0xFF6366F1),
                          shape: BoxShape.circle,
                        ),
                      ),
                  ],
                ),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 4,
                    vertical: 1,
                  ),
                  decoration: BoxDecoration(
                    color: stage.bgColor,
                    borderRadius: BorderRadius.circular(4),
                  ),
                  child: Text(
                    stage.shortName,
                    style: TextStyle(
                      fontSize: 8.5,
                      fontWeight: FontWeight.bold,
                      color: stage.color,
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSelectedDayPanel(
    SeasonIrrigationCalendar c,
    SeasonDay selectedDay,
  ) {
    final stage = getStageInfo(c, selectedDay.dayNumber);
    final dayDt = getDayDate(c.startDate, selectedDay.dayNumber);
    final fullDate = dayDt != null ? formatFullDate(dayDt) : selectedDay.date;
    final dayOfWeek = dayDt != null ? getDayOfWeekName(dayDt) : '';
    final isToday = c.todayDayNumber == selectedDay.dayNumber;
    final canEdit = c.isEditable;

    final morning = _activeDaySessions[0];
    final noon = _activeDaySessions[1];
    final afternoon = _activeDaySessions[2];

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: const Color(0xFFE2E8F0)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.04),
            blurRadius: 10,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Header of panel
          Row(
            children: [
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  color: const Color(0xFFD1FAE5),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: const Icon(
                  Icons.access_time_filled,
                  color: _green,
                  size: 20,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: 6,
                      runSpacing: 4,
                      children: [
                        Text(
                          'Chi tiết Lịch Tưới Ngày ${selectedDay.dayNumber}',
                          style: const TextStyle(
                            fontSize: 14.5,
                            fontWeight: FontWeight.bold,
                            color: _ink,
                          ),
                        ),
                        if (isToday)
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 1.5,
                            ),
                            decoration: BoxDecoration(
                              color: const Color(0xFFFEF3C7),
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(
                                color: const Color(0xFFFDE68A),
                              ),
                            ),
                            child: const Text(
                              'HÔM NAY',
                              style: TextStyle(
                                fontSize: 9.5,
                                fontWeight: FontWeight.bold,
                                color: _amber,
                              ),
                            ),
                          ),
                        if (selectedDay.isOverride)
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 1.5,
                            ),
                            decoration: BoxDecoration(
                              color: const Color(0xFFD1FAE5),
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(
                                color: const Color(0xFFA7F3D0),
                              ),
                            ),
                            child: const Text(
                              'ĐÃ TÙY BIẾN',
                              style: TextStyle(
                                fontSize: 9.5,
                                fontWeight: FontWeight.bold,
                                color: _green,
                              ),
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '$fullDate ($dayOfWeek) • ${stage.name} (${stage.rangeText})',
                      style: const TextStyle(fontSize: 11.5, color: _muted),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),

          // Mini KPI Thống kê nhanh trong ngày
          Builder(
            builder: (_) {
              final allSessions = [..._activeDaySessions, ..._extraSessions];
              final activeSessions = allSessions
                  .where((s) => s.enabled)
                  .toList();
              final totalMinutes = activeSessions.fold<int>(
                0,
                (sum, s) => sum + (s.durationSeconds / 60).round(),
              );
              return Container(
                margin: const EdgeInsets.only(bottom: 12),
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 8,
                ),
                decoration: BoxDecoration(
                  color: const Color(0xFFF8FAFC),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: const Color(0xFFE2E8F0)),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: _dayKpiItem(
                        icon: Icons.timer_outlined,
                        color: const Color(0xFF0284C7),
                        value: '$totalMinutes phút',
                        label: 'Tổng thời gian',
                      ),
                    ),
                    Container(
                      width: 1,
                      height: 24,
                      color: const Color(0xFFE2E8F0),
                    ),
                    Expanded(
                      child: _dayKpiItem(
                        icon: Icons.power_settings_new_rounded,
                        color: activeSessions.isNotEmpty ? _green : _muted,
                        value: '${activeSessions.length} ca',
                        label: 'Ca hoạt động',
                      ),
                    ),
                  ],
                ),
              );
            },
          ),

          if (!canEdit)
            Container(
              width: double.infinity,
              margin: const EdgeInsets.only(bottom: 10),
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: const Color(0xFFF1F5F9),
                borderRadius: BorderRadius.circular(10),
              ),
              child: const Text(
                'Bạn chỉ xem được lịch tưới này (chỉ Chủ trang trại được chỉnh sửa).',
                style: TextStyle(fontSize: 12, color: _muted, height: 1.35),
              ),
            ),
          // Batch Action Buttons (xếp cân 2 cột đều nhau, gọn chiều cao)
          if (canEdit)
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          backgroundColor: const Color(0xFFF0F9FF),
                          side: const BorderSide(color: Color(0xFFBAE6FD)),
                          foregroundColor: const Color(0xFF0369A1),
                          minimumSize: const Size(0, 40),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 8,
                          ),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(10),
                          ),
                        ),
                        onPressed: _busy ? null : _applyToStage,
                        icon: const Icon(Icons.bolt, size: 15),
                        label: const Text(
                          'Áp dụng cả Giai đoạn này',
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.bold,
                            height: 1.2,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          backgroundColor: const Color(0xFFECFDF5),
                          side: const BorderSide(color: Color(0xFFA7F3D0)),
                          foregroundColor: const Color(0xFF047857),
                          minimumSize: const Size(0, 40),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 8,
                          ),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(10),
                          ),
                        ),
                        onPressed: _busy ? null : _applyToAllDays,
                        icon: const Icon(Icons.public, size: 15),
                        label: Text(
                          'Áp dụng cả Vụ (${c.totalDays} ngày)',
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.bold,
                            height: 1.2,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
                if (selectedDay.isOverride)
                  Align(
                    alignment: Alignment.centerRight,
                    child: TextButton.icon(
                      style: TextButton.styleFrom(
                        foregroundColor: const Color(0xFF64748B),
                        visualDensity: VisualDensity.compact,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 4,
                        ),
                      ),
                      onPressed: _busy ? null : _resetSelectedDay,
                      icon: const Icon(Icons.undo, size: 14),
                      label: const Text(
                        'Bỏ tùy biến',
                        style: TextStyle(fontSize: 11.5),
                      ),
                    ),
                  ),
              ],
            ),
          const SizedBox(height: 12),

          // 3 Session Cards
          _buildSessionCard(
            index: 0,
            session: morning,
            sessionTypeTitle: 'Ca Sáng (Khởi động)',
            icon: Icons.wb_twilight,
            themeColor: const Color(0xFFD97706),
            bgColor: const Color(0xFFFFFBEB),
            borderColor: const Color(0xFFFDE68A),
            canEdit: canEdit,
          ),
          const SizedBox(height: 10),

          _buildSessionCard(
            index: 1,
            session: noon,
            sessionTypeTitle: 'Ca Trưa (Hạ nhiệt)',
            icon: Icons.wb_sunny,
            themeColor: const Color(0xFFE11D48),
            bgColor: const Color(0xFFFFF1F2),
            borderColor: const Color(0xFFFECDD3),
            canEdit: canEdit,
          ),
          const SizedBox(height: 10),

          _buildSessionCard(
            index: 2,
            session: afternoon,
            sessionTypeTitle: 'Ca Chiều (Bổ sung)',
            icon: Icons.nights_stay,
            themeColor: const Color(0xFF4F46E5),
            bgColor: const Color(0xFFEEF2FF),
            borderColor: const Color(0xFFC7D2FE),
            canEdit: canEdit,
          ),
          for (var i = 0; i < _extraSessions.length; i++) ...[
            const SizedBox(height: 10),
            _buildSessionCard(
              index: _activeDaySessions.length + i,
              session: _extraSessions[i],
              sessionTypeTitle: _extraSessions[i].title.trim().isNotEmpty
                  ? zoneIrrigationScheduleLabel(_extraSessions[i].title)
                  : 'Ca bổ sung ${i + 1}',
              icon: Icons.water_drop_outlined,
              themeColor: const Color(0xFF0D9488),
              bgColor: const Color(0xFFF0FDFA),
              borderColor: const Color(0xFF99F6E4),
              canEdit: canEdit,
              onRemove: canEdit ? () => _removeExtraSession(i) : null,
            ),
          ],
          if (canEdit && _savedSessionCount < _kMaxSessionsPerDay) ...[
            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size.fromHeight(46),
                  foregroundColor: const Color(0xFF0B5E56),
                  side: const BorderSide(color: Color(0xFFA7F3D0)),
                  backgroundColor: const Color(0xFFECFDF5),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
                onPressed: _busy ? null : _addExtraSession,
                icon: const Icon(Icons.add_circle_outline_rounded, size: 18),
                label: Text(
                  'Thêm ca tưới ($_savedSessionCount/$_kMaxSessionsPerDay)',
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ),
          ],
          const SizedBox(height: 12),

          // Save button for this day
          if (canEdit)
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                style: FilledButton.styleFrom(
                  minimumSize: const Size.fromHeight(48),
                  backgroundColor: _hasUnsavedChanges
                      ? const Color(0xFF047857)
                      : const Color(0xFF0B5E56),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                  elevation: _hasUnsavedChanges ? 2 : 0,
                ),
                onPressed: _busy ? null : _saveCurrentDay,
                icon: const Icon(Icons.save_outlined, size: 18),
                label: Text(
                  _hasUnsavedChanges
                      ? 'Lưu thay đổi Ngày ${selectedDay.dayNumber}'
                      : 'Lưu cấu hình Ngày ${selectedDay.dayNumber}',
                  style: const TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildSessionCard({
    required int index,
    required ProfileSession session,
    required String sessionTypeTitle,
    required IconData icon,
    required Color themeColor,
    required Color bgColor,
    required Color borderColor,
    required bool canEdit,
    VoidCallback? onRemove,
  }) {
    final durationMinutes = (session.durationSeconds / 60).round();

    return AnimatedContainer(
      duration: const Duration(milliseconds: 180),
      curve: Curves.easeOutCubic,
      padding: EdgeInsets.symmetric(
        horizontal: 14,
        vertical: session.enabled ? 14 : 10,
      ),
      decoration: BoxDecoration(
        color: session.enabled ? Colors.white : const Color(0xFFF8FAFC),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: session.enabled
              ? borderColor.withValues(alpha: 0.9)
              : const Color(0xFFE2E8F0),
          width: session.enabled ? 1.2 : 1,
        ),
        boxShadow: session.enabled
            ? [
                BoxShadow(
                  color: const Color(0xFF0F172A).withValues(alpha: 0.04),
                  blurRadius: 8,
                  offset: const Offset(0, 2),
                ),
              ]
            : null,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Card Title + Checkbox + Time Picker Button
          InkWell(
            onTap: canEdit && !session.enabled
                ? () => _toggleSession(index, true)
                : null,
            borderRadius: BorderRadius.circular(10),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Checkbox(
                  value: session.enabled,
                  activeColor: themeColor,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(5),
                  ),
                  materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  visualDensity: VisualDensity.compact,
                  onChanged: canEdit
                      ? (val) => _toggleSession(index, val ?? false)
                      : null,
                ),
                const SizedBox(width: 6),
                Container(
                  width: 32,
                  height: 32,
                  decoration: BoxDecoration(
                    color: session.enabled ? bgColor : const Color(0xFFF1F5F9),
                    borderRadius: BorderRadius.circular(9),
                    border: Border.all(
                      color: session.enabled
                          ? borderColor.withValues(alpha: 0.7)
                          : const Color(0xFFE2E8F0),
                    ),
                  ),
                  child: Icon(
                    icon,
                    size: 16,
                    color: session.enabled ? themeColor : _muted,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    sessionTypeTitle,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 13.5,
                      height: 1.25,
                      fontWeight: FontWeight.w700,
                      color: session.enabled ? _ink : _muted,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Material(
                  color: session.enabled ? bgColor : const Color(0xFFF8FAFC),
                  borderRadius: BorderRadius.circular(10),
                  child: InkWell(
                    onTap: canEdit && session.enabled
                        ? () => _pickTime(index)
                        : null,
                    borderRadius: BorderRadius.circular(10),
                    child: Container(
                      constraints: const BoxConstraints(minHeight: 38),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 7,
                      ),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                          color: session.enabled
                              ? themeColor.withValues(alpha: 0.35)
                              : const Color(0xFFCBD5E1),
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.schedule_rounded,
                            size: 14,
                            color: session.enabled ? themeColor : _muted,
                          ),
                          const SizedBox(width: 4),
                          Text(
                            session.startTime,
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w700,
                              color: session.enabled ? themeColor : _muted,
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                if (onRemove != null) ...[
                  const SizedBox(width: 6),
                  Material(
                    color: const Color(0xFFFEF2F2),
                    borderRadius: BorderRadius.circular(10),
                    child: IconButton(
                      tooltip: 'Xóa ca này',
                      constraints: const BoxConstraints(
                        minWidth: 38,
                        minHeight: 38,
                      ),
                      padding: EdgeInsets.zero,
                      icon: const Icon(
                        Icons.delete_outline_rounded,
                        size: 18,
                        color: Color(0xFFDC2626),
                      ),
                      onPressed: _busy ? null : onRemove,
                    ),
                  ),
                ],
              ],
            ),
          ),

          // Chỉ mở phần chỉnh chi tiết khi ca đang bật (Progressive Disclosure)
          if (session.enabled) ...[
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 10),
              child: Divider(height: 1, color: Color(0xFFF1F5F9)),
            ),

            // Duration Row
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Flexible(
                  child: Text(
                    'Thời lượng tưới',
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: Color(0xFF334155),
                    ),
                  ),
                ),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _stepperButton(
                      icon: Icons.remove_rounded,
                      enabled: canEdit,
                      tooltip: 'Giảm 5 phút',
                      onPressed: () => _adjustDuration(index, -5),
                    ),
                    Container(
                      width: 82,
                      alignment: Alignment.center,
                      child: Text(
                        '$durationMinutes phút',
                        style: const TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w800,
                          color: _ink,
                          fontFeatures: [FontFeature.tabularFigures()],
                        ),
                      ),
                    ),
                    _stepperButton(
                      icon: Icons.add_rounded,
                      enabled: canEdit,
                      tooltip: 'Tăng 5 phút',
                      onPressed: () => _adjustDuration(index, 5),
                    ),
                  ],
                ),
              ],
            ),
            if (canEdit) ...[
              const SizedBox(height: 10),
              Row(
                children: [
                  for (final preset in const [5, 10, 15, 20]) ...[
                    if (preset != 5) const SizedBox(width: 8),
                    Expanded(
                      child: Material(
                        color: durationMinutes == preset
                            ? themeColor
                            : const Color(0xFFF8FAFC),
                        borderRadius: BorderRadius.circular(10),
                        child: InkWell(
                          onTap: () =>
                              _adjustDuration(index, preset - durationMinutes),
                          borderRadius: BorderRadius.circular(10),
                          child: Container(
                            constraints: const BoxConstraints(minHeight: 38),
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(
                                color: durationMinutes == preset
                                    ? themeColor
                                    : const Color(0xFFE2E8F0),
                              ),
                            ),
                            child: Text(
                              '${preset}p',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                                fontFeatures: const [
                                  FontFeature.tabularFigures(),
                                ],
                                color: durationMinutes == preset
                                    ? Colors.white
                                    : const Color(0xFF475569),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ],
          ],
        ],
      ),
    );
  }

  Widget _stepperButton({
    required IconData icon,
    required bool enabled,
    required String tooltip,
    required VoidCallback onPressed,
  }) {
    return Tooltip(
      message: tooltip,
      child: Material(
        color: enabled ? const Color(0xFFF8FAFC) : const Color(0xFFF1F5F9),
        borderRadius: BorderRadius.circular(10),
        child: InkWell(
          onTap: enabled ? onPressed : null,
          borderRadius: BorderRadius.circular(10),
          child: Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: const Color(0xFFCBD5E1)),
            ),
            child: Icon(icon, size: 18, color: enabled ? _ink : _muted),
          ),
        ),
      ),
    );
  }

  Widget _dayKpiItem({
    required IconData icon,
    required Color color,
    required String value,
    required String label,
  }) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          mainAxisSize: MainAxisSize.min,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, size: 13, color: color),
            const SizedBox(width: 4),
            Flexible(
              child: Text(
                value,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.bold,
                  color: _ink,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 1),
        Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontSize: 9.5, color: _muted),
        ),
      ],
    );
  }

  Widget _buildStaleBanner(SeasonIrrigationCalendar c) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xFFFFFBEB),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFFFDE68A)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Row(
            children: [
              Icon(Icons.warning_amber_rounded, size: 16, color: _amber),
              SizedBox(width: 6),
              Text(
                'Lưu ý thay đổi mùa vụ',
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.bold,
                  color: _amber,
                ),
              ),
            ],
          ),
          for (final r in c.staleReasons)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                '• ${staleReasonText(r)}',
                style: const TextStyle(fontSize: 11.5, color: _ink),
              ),
            ),
          // Ngày đã tùy chỉnh nhưng nằm ngoài vụ hiện tại không có trong lưới: nêu rõ để không bị ẩn.
          for (final d in c.outOfRangeDays)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                '• Ngày ${d.dayNumber} (ngoài vụ): ${d.enabledCount} ca đã tùy chỉnh, không nằm trong lưới ${c.totalDays} ngày.',
                style: const TextStyle(fontSize: 11.5, color: _ink),
              ),
            ),
        ],
      ),
    );
  }
}
