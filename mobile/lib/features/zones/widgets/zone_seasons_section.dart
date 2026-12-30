import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../../core/models/models.dart';
import '../../../core/utils/farm_clock.dart';
import '../../../core/providers/farm_provider.dart';
import '../../../core/services/api_service.dart';
import '../../../core/widgets/state_views.dart';
import '../../crops/widgets/create_season_sheet.dart';
import '../../irrigation/season_irrigation_calendar_screen.dart';
import '../zone_auto_season.dart'
    show hasRunningSeason, seasonCropLabel, startSeasonForZone;
import '../zone_operations_screens.dart';
import 'record_yield_dialog.dart';
import 'season_tasks_sheet.dart';
import 'season_activity_sheet.dart';
import '../../../core/utils/user_error.dart';

const _ink = Color(0xFF0F172A);
const _muted = Color(0xFF64748B);
const _green = Color(0xFF047857);

const _statusVi = {
  'Planned': ('Dự kiến', Color(0xFF0284C7)),
  'InProgress': ('Đang canh tác', _green),
  'Completed': ('Đã thu hoạch', Color(0xFF7C3AED)),
  'Cancelled': ('Đã hủy', _muted),
};

const _statusOrder = ['InProgress', 'Planned', 'Completed', 'Cancelled'];

/// Hộp xác nhận bắt đầu một vụ dự kiến. Nói rõ hệ quả: vụ chuyển sang đang canh tác và cây/hồ sơ của vụ được áp dụng cho Zone.
Future<bool> confirmStartSeason(
  BuildContext context,
  Map<String, dynamic> season,
) async =>
    await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Bắt đầu vụ?', style: TextStyle(fontSize: 16)),
        content: Text(
          'Vụ: ${season['name'] ?? '—'}\n'
          'Cây: ${season['cropName'] ?? '—'}\n'
          'Dự kiến ${formatDate(season['startDate'])} → ${formatDate(season['expectedEndDate'])}\n\n'
          'Vụ chuyển sang đang canh tác; cây và hồ sơ của vụ được áp dụng cho Zone. '
          'Zone chỉ có một vụ đang canh tác, và chỉ bắt đầu được khi đã đến ngày bắt đầu của vụ.',
          style: const TextStyle(fontSize: 13, height: 1.4),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Hủy'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Bắt đầu vụ'),
          ),
        ],
      ),
    ) ??
    false;

/// Thứ tự hiển thị vụ trồng (giống web): đang canh tác, dự kiến, đã thu hoạch, đã hủy; cùng trạng thái thì vụ mới hơn lên trước.
int compareSeasonsForDisplay(Map<String, dynamic> a, Map<String, dynamic> b) {
  int rank(Map<String, dynamic> s) {
    final i = _statusOrder.indexOf('${s['status']}');
    return i < 0 ? _statusOrder.length : i;
  }

  final byStatus = rank(a).compareTo(rank(b));
  return byStatus != 0
      ? byStatus
      : '${b['startDate']}'.compareTo('${a['startDate']}');
}

/// Tiến độ theo thời gian của vụ ĐANG CANH TÁC: ngày thứ mấy trên tổng số ngày dự kiến (backend không trả tiến độ).
/// null khi vụ không đang chạy hoặc thiếu/sai ngày.
({int percent, int day, int totalDays})? seasonTimeProgress(
  Map<String, dynamic> s, {
  DateTime? now,
  String? farmTimeZone,
}) {
  if ('${s['status']}' != 'InProgress') return null;
  final start = DateTime.tryParse('${s['startDate']}');
  final end = DateTime.tryParse('${s['expectedEndDate']}');
  if (start == null || end == null) return null;
  // Tính theo ngày lịch, khớp số ngày của lịch tưới backend (gồm hai đầu).
  DateTime calendarDate(DateTime date) =>
      DateTime.utc(date.year, date.month, date.day);
  final total = calendarDate(end).difference(calendarDate(start)).inDays + 1;
  if (total <= 0) return null;
  final today = farmLocalTime(now ?? DateTime.now(), farmTimeZone);
  if (today == null) return null;
  final elapsed = calendarDate(today).difference(calendarDate(start)).inDays;
  return (
    percent: elapsed >= total
        ? 100
        : (elapsed * 100 / total).round().clamp(0, 99),
    day: (elapsed + 1).clamp(0, total),
    totalDays: total,
  );
}

/// null, rỗng hoặc chuỗi "null" (do nội suy chuỗi) đều là ID thiếu.
String? validId(Object? v) {
  final t = '${v ?? ''}'.trim();
  return t.isEmpty || t.toLowerCase() == 'null' ? null : t;
}

/// Danh sách vụ trồng (PlantingSeason) của ĐÚNG Zone đang mở, ngay trong Zone Detail. Không có mùa vụ chung/farmingSeasonId.
/// Từ mỗi vụ mở các thao tác phù hợp trạng thái: giai đoạn, lịch tưới theo ngày, ghi/sửa sản lượng, kết thúc vụ.
class ZoneSeasonsSection extends StatefulWidget {
  final ZoneModel zone;

  /// Tăng để tải lại từ bên ngoài.
  final int version;

  /// Gọi sau khi một thao tác làm đổi dữ liệu (tạo vụ, ghi sản lượng...) để màn cha tải lại Zone.
  final Future<void> Function()? onChanged;
  const ZoneSeasonsSection({
    super.key,
    required this.zone,
    this.version = 0,
    this.onChanged,
  });

  @override
  State<ZoneSeasonsSection> createState() => _ZoneSeasonsSectionState();
}

class _ZoneSeasonsSectionState extends State<ZoneSeasonsSection> {
  bool _loading = true;
  String? _error;
  List<Map<String, dynamic>> _seasons = [];
  bool _showPastSeasons = false;
  final Set<String> _expandedPastSeasonKeys = {};

  bool get _hasRunning => hasRunningSeason(_seasons);

  static bool _isOpenSeason(Map<String, dynamic> s) {
    final st = '${s['status']}';
    return st == 'InProgress' || st == 'Planned';
  }

  static String _seasonKey(Map<String, dynamic> s, int index) =>
      validId(s['seasonId'] ?? s['plantingSeasonId']) ??
      '${s['name'] ?? 'season'}_$index';

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(ZoneSeasonsSection old) {
    super.didUpdateWidget(old);
    if (old.zone.zoneId != widget.zone.zoneId) {
      _showPastSeasons = false;
      _expandedPastSeasonKeys.clear();
    }
    if (old.version != widget.version ||
        old.zone.zoneId != widget.zone.zoneId) {
      _load();
    }
  }

  int _loadSeq = 0;

  Future<void> _load() async {
    final zoneId = widget.zone.zoneId;
    final seq = ++_loadSeq;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final all = await CropApi.getPlantingSeasons(zoneId: zoneId);
      if (!mounted || seq != _loadSeq || widget.zone.zoneId != zoneId) return;
      // Phòng thủ: chỉ giữ vụ thuộc đúng Zone này.
      setState(() {
        _seasons = [
          for (final s in all)
            if ('${s['zoneId'] ?? zoneId}'.toLowerCase() ==
                zoneId.toLowerCase())
              s,
        ]..sort(compareSeasonsForDisplay);
        _loading = false;
      });
    } catch (e) {
      if (!mounted || seq != _loadSeq || widget.zone.zoneId != zoneId) return;
      setState(() {
        _error = userFacingError(e);
        _loading = false;
      });
    }
  }

  Future<void> _changed() async {
    await widget.onChanged?.call();
    if (mounted) await _load();
  }

  Future<void> _create() async {
    final created = await showCreateSeasonSheet(context, widget.zone);
    if (created == true) await _changed();
  }

  String? _startingSeasonId;

  /// Bắt đầu một vụ dự kiến: xác nhận, gọi backend, rồi báo kết quả (kể cả lý do bị từ chối) và tải lại.
  Future<void> _startSeason(Map<String, dynamic> s, String seasonId) async {
    if (_startingSeasonId != null) return;
    final ok = await confirmStartSeason(context, s);
    if (!ok || !mounted) return;
    setState(() => _startingSeasonId = seasonId);
    try {
      final result = await startSeasonForZone(widget.zone.zoneId, seasonId);
      if (!mounted) return;
      showAppSnack(context, result.message, error: !result.ok);
      if (result.ok) await _changed();
    } finally {
      if (mounted) setState(() => _startingSeasonId = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<FarmProvider>();
    final role = provider.currentRole;
    final farmTimeZone = provider.farms
        .where(
          (farm) =>
              farm.farmId.toLowerCase() == widget.zone.farmId.toLowerCase(),
        )
        .firstOrNull
        ?.timeZone;
    final isOwner = role == 'OWNER';
    // Chỉ Chủ trang trại có nút Thu hoạch trực tiếp trên mùa vụ; Nông dân nhập thu hoạch qua công việc được giao.
    final canYield = isOwner;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFE2E8F0)),
        boxShadow: const [
          BoxShadow(
            color: Color(0x080F172A),
            blurRadius: 10,
            offset: Offset(0, 3),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(5),
                decoration: BoxDecoration(
                  color: const Color(0xFFECFDF5),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: const Icon(Icons.eco_outlined, size: 14, color: _green),
              ),
              const SizedBox(width: 8),
              const Expanded(
                child: Text(
                  'VỤ TRỒNG CỦA ZONE NÀY',
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w800,
                    color: _green,
                    letterSpacing: 0.4,
                  ),
                ),
              ),
              IconButton(
                tooltip: 'Tải lại',
                onPressed: _loading ? null : _load,
                icon: const Icon(Icons.refresh, size: 18),
              ),
            ],
          ),
          if (_loading)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 12),
              child: LinearProgressIndicator(minHeight: 2),
            )
          else if (_error != null)
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Không tải được vụ trồng: $_error',
                    style: const TextStyle(
                      fontSize: 12,
                      color: Color(0xFFB91C1C),
                    ),
                  ),
                ),
                TextButton(
                  style: TextButton.styleFrom(minimumSize: const Size(0, 44)),
                  onPressed: _load,
                  child: const Text('Thử lại'),
                ),
              ],
            )
          else if (_seasons.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 8),
              child: Text(
                'Zone chưa có vụ trồng nào.',
                style: TextStyle(fontSize: 12, color: _muted),
              ),
            )
          else ...[
            for (final s in _seasons.where(_isOpenSeason))
              _card(s, canYield: canYield, farmTimeZone: farmTimeZone),
            if (_seasons.any((s) => !_isOpenSeason(s)))
              _pastSeasonsSection(
                _seasons.where((s) => !_isOpenSeason(s)).toList(),
                canYield: canYield,
                farmTimeZone: farmTimeZone,
              ),
          ],
          if (isOwner)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: SizedBox(
                width: double.infinity,
                child: _hasRunning
                    ? Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: const Color(0xFFFFFBEB),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: const Color(0xFFF59E0B)),
                        ),
                        child: const Text(
                          'Zone đã có vụ đang canh tác nên chưa tạo được vụ mới. Hãy ghi sản lượng và kết thúc vụ hiện tại trước.',
                          style: TextStyle(
                            fontSize: 12,
                            color: Color(0xFF92400E),
                            height: 1.4,
                          ),
                        ),
                      )
                    : FilledButton.icon(
                        onPressed: _loading ? null : _create,
                        style: FilledButton.styleFrom(
                          backgroundColor: const Color(0xFF15803D),
                          foregroundColor: Colors.white,
                          minimumSize: const Size.fromHeight(48),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                          textStyle: const TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 13,
                          ),
                        ),
                        icon: const Icon(Icons.add, size: 18),
                        label: const Text('Tạo vụ trồng cho Zone này'),
                      ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _pastSeasonsSection(
    List<Map<String, dynamic>> pastSeasons, {
    required bool canYield,
    required String? farmTimeZone,
  }) {
    final latestName = '${pastSeasons.first['name'] ?? ''}'.trim();
    return Container(
      margin: const EdgeInsets.only(top: 10),
      decoration: BoxDecoration(
        color: const Color(0xFFF8FAFC),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          InkWell(
            key: const ValueKey('past_seasons_dropdown_toggle'),
            borderRadius: BorderRadius.circular(14),
            onTap: () => setState(() => _showPastSeasons = !_showPastSeasons),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
              child: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(6),
                    decoration: BoxDecoration(
                      color: const Color(0xFFEDE9FE),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: const Icon(
                      Icons.history_rounded,
                      size: 16,
                      color: Color(0xFF6D28D9),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Mùa vụ cũ (${pastSeasons.length})',
                          style: const TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                            color: _ink,
                          ),
                        ),
                        const SizedBox(height: 1),
                        Text(
                          _showPastSeasons
                              ? 'Nhấn để thu gọn danh sách'
                              : (latestName.isNotEmpty
                                    ? 'Gần nhất: $latestName'
                                    : 'Nhấn để xem các vụ đã kết thúc'),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 11, color: _muted),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 6),
                  Icon(
                    _showPastSeasons
                        ? Icons.keyboard_arrow_up_rounded
                        : Icons.keyboard_arrow_down_rounded,
                    size: 22,
                    color: _muted,
                  ),
                ],
              ),
            ),
          ),
          if (_showPastSeasons)
            Padding(
              padding: const EdgeInsets.fromLTRB(10, 0, 10, 10),
              child: Column(
                children: [
                  if (pastSeasons.length == 1)
                    _card(
                      pastSeasons.first,
                      canYield: canYield,
                      farmTimeZone: farmTimeZone,
                    )
                  else
                    for (int i = 0; i < pastSeasons.length; i++)
                      _pastSeasonTile(
                        pastSeasons[i],
                        itemKey: _seasonKey(pastSeasons[i], i),
                        canYield: canYield,
                        farmTimeZone: farmTimeZone,
                      ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _pastSeasonTile(
    Map<String, dynamic> s, {
    required String itemKey,
    required bool canYield,
    required String? farmTimeZone,
  }) {
    final expanded = _expandedPastSeasonKeys.contains(itemKey);
    final statusCode = '${s['status']}';
    final status = _statusVi[statusCode] ?? (statusCode, _muted);
    final startStr = formatDate(s['startDate']);
    final endStr = formatDate(s['actualEndDate'] ?? s['expectedEndDate']);
    final yieldKg = s['actualYieldKg'];
    final metaParts = <String>[
      if (startStr != '—' || endStr != '—') '$startStr → $endStr',
      if (yieldKg != null) '$yieldKg kg',
    ];
    return Container(
      margin: const EdgeInsets.only(top: 8),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: () => setState(() {
              if (expanded) {
                _expandedPastSeasonKeys.remove(itemKey);
              } else {
                _expandedPastSeasonKeys.add(itemKey);
              }
            }),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${s['name'] ?? '—'}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                            color: _ink,
                          ),
                        ),
                        if (metaParts.isNotEmpty) ...[
                          const SizedBox(height: 2),
                          Text(
                            metaParts.join(' · '),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 11, color: _muted),
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 7,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      color: status.$2.withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(6),
                      border: Border.all(
                        color: status.$2.withValues(alpha: 0.3),
                      ),
                    ),
                    child: Text(
                      status.$1,
                      style: TextStyle(
                        fontSize: 10.5,
                        fontWeight: FontWeight.bold,
                        color: status.$2,
                      ),
                    ),
                  ),
                  const SizedBox(width: 4),
                  Icon(
                    expanded
                        ? Icons.keyboard_arrow_up_rounded
                        : Icons.keyboard_arrow_down_rounded,
                    size: 18,
                    color: _muted,
                  ),
                ],
              ),
            ),
          ),
          if (expanded)
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
              child: _card(s, canYield: canYield, farmTimeZone: farmTimeZone),
            ),
        ],
      ),
    );
  }

  Widget _row(String label, Object? value) {
    final v = validId(value) ?? '—';
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 120,
            child: Text(
              label,
              style: const TextStyle(fontSize: 11.5, color: _muted),
            ),
          ),
          Expanded(
            child: Text(
              v,
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w600,
                color: v == '—' ? _muted : _ink,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _card(
    Map<String, dynamic> s, {
    required bool canYield,
    required String? farmTimeZone,
  }) {
    final statusCode = '${s['status']}';
    final status = _statusVi[statusCode] ?? (statusCode, _muted);
    final open = statusCode == 'InProgress' || statusCode == 'Planned';
    final seasonId = validId(s['seasonId'] ?? s['plantingSeasonId']);
    final profileId = validId(s['growthProfileId']);
    final yieldKg = s['actualYieldKg'];
    final canYieldStatus =
        statusCode == 'InProgress' || statusCode == 'Completed';
    final progress = s['progressPercent'] ?? s['progress'];
    final timeProgress = seasonTimeProgress(s, farmTimeZone: farmTimeZone);
    final isOwner = context.read<FarmProvider>().currentRole == 'OWNER';
    final canRecord =
        canYield &&
        canYieldStatus &&
        seasonId != null &&
        (statusCode != 'Completed' || isOwner);
    // Vụ dự kiến chỉ chạy thật sau khi Owner bắt đầu vụ tường minh.
    // Vụ dự kiến chỉ bắt đầu được khi Zone chưa có vụ nào đang canh tác (backend từ chối nếu có).
    final canStart =
        isOwner && statusCode == 'Planned' && seasonId != null && !_hasRunning;
    final startBlocked =
        isOwner && statusCode == 'Planned' && seasonId != null && _hasRunning;
    return Container(
      margin: const EdgeInsets.only(top: 8),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: statusCode == 'InProgress'
            ? const Color(0xFFF0FDF4)
            : const Color(0xFFF8FAFC),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: statusCode == 'InProgress'
              ? const Color(0xFFA7F3D0)
              : const Color(0xFFE2E8F0),
          width: statusCode == 'InProgress' ? 1.3 : 1,
        ),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF0F172A).withValues(alpha: 0.03),
            blurRadius: 6,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  '${s['name'] ?? '—'}',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 13,
                    color: _ink,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: status.$2.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(6),
                  border: Border.all(color: status.$2.withValues(alpha: 0.3)),
                ),
                child: Text(
                  status.$1,
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.bold,
                    color: status.$2,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          _row(
            'Cây / giống',
            '${seasonCropLabel(s, widget.zone.currentCrop)}${validId(s['varietyName']) != null ? ' · ${s['varietyName']}' : ''}',
          ),
          _row(
            'Hồ sơ của vụ',
            displayProfileNameOrNull(
              s['growthProfileName']?.toString(),
              zoneName: widget.zone.name,
            ),
          ),
          _row(
            'Giai đoạn hiện tại',
            displayStageName(s['currentGrowthStageName']?.toString()),
          ),
          _row('Bắt đầu', formatDate(s['startDate'])),
          _row('Dự kiến kết thúc', formatDate(s['expectedEndDate'])),
          if (validId(s['actualEndDate']) != null)
            _row('Kết thúc thực tế', formatDate(s['actualEndDate'])),
          if (progress != null)
            _row('Tiến độ', '$progress%')
          else if (timeProgress != null) ...[
            _row(
              'Tiến độ thời gian',
              'Ngày ${timeProgress.day}/${timeProgress.totalDays} · ${timeProgress.percent}% đã qua',
            ),
            Padding(
              padding: const EdgeInsets.only(top: 6, bottom: 4),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(4),
                child: LinearProgressIndicator(
                  value: (timeProgress.percent / 100).clamp(0.0, 1.0),
                  semanticsLabel: 'Thời gian dự kiến của vụ đã qua',
                  minHeight: 6,
                  backgroundColor: const Color(0xFFD1FAE5),
                  valueColor: const AlwaysStoppedAnimation<Color>(
                    Color(0xFF0B5E56),
                  ),
                ),
              ),
            ),
          ],
          if (yieldKg != null) _row('Sản lượng', '$yieldKg kg'),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              TextButton.icon(
                style: TextButton.styleFrom(
                  backgroundColor: Colors.white,
                  foregroundColor: const Color(0xFF0B5E56),
                  side: const BorderSide(color: Color(0xFFA7F3D0)),
                  minimumSize: const Size(0, 44),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 6,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                  textStyle: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                icon: const Icon(Icons.timeline, size: 15),
                label: Text(
                  profileId == null ? 'Giai đoạn (thiếu hồ sơ)' : 'Giai đoạn',
                ),
                onPressed: profileId == null
                    ? null
                    : () => Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => GrowthStagesScreen(
                            profileId: profileId,
                            title:
                                displayProfileNameOrNull(
                                  s['growthProfileName']?.toString(),
                                  zoneName: widget.zone.name,
                                ) ??
                                '${s['cropName'] ?? 'Hồ sơ sinh trưởng'}',
                            currentStageId: validId(s['currentGrowthStageId']),
                          ),
                        ),
                      ),
              ),
              if (startBlocked)
                const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 4, vertical: 4),
                  child: Text(
                    'Zone đang có vụ đang canh tác: thu hoạch hoặc kết thúc vụ đó trước khi bắt đầu vụ này.',
                    style: TextStyle(fontSize: 12, color: Color(0xFFB45309)),
                  ),
                ),
              if (canStart)
                FilledButton.icon(
                  style: FilledButton.styleFrom(
                    backgroundColor: const Color(0xFF0B5E56),
                    foregroundColor: Colors.white,
                    minimumSize: const Size(0, 44),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 6,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                    textStyle: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  icon: _startingSeasonId == seasonId
                      ? const SizedBox(
                          width: 15,
                          height: 15,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        )
                      : const Icon(Icons.play_arrow, size: 17),
                  label: Text(
                    _startingSeasonId == seasonId
                        ? 'Đang bắt đầu...'
                        : 'Bắt đầu vụ',
                  ),
                  onPressed: _startingSeasonId != null
                      ? null
                      : () => _startSeason(s, seasonId),
                ),
              if (seasonId != null)
                OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    backgroundColor: Colors.white,
                    foregroundColor: const Color(0xFF0B5E56),
                    side: const BorderSide(color: Color(0xFFA7F3D0)),
                    minimumSize: const Size(0, 44),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 6,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                    textStyle: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  icon: const Icon(Icons.history_edu_rounded, size: 15),
                  label: const Text('Nhật ký hoạt động'),
                  onPressed: () => showSeasonActivitySheet(
                    context,
                    zoneId: widget.zone.zoneId,
                    zoneName: widget.zone.name,
                    seasonId: seasonId,
                    seasonName: '${s['name'] ?? 'Mùa vụ'}',
                    startDate: s['startDate']?.toString(),
                    endDate:
                        (s['actualEndDate'] ??
                                (statusCode == 'InProgress'
                                    ? null
                                    : s['expectedEndDate']))
                            ?.toString(),
                  ),
                ),
              if (seasonId != null && widget.zone.farmId.isNotEmpty)
                OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    backgroundColor: Colors.white,
                    foregroundColor: const Color(0xFF0369A1),
                    side: const BorderSide(color: Color(0xFFBAE6FD)),
                    minimumSize: const Size(0, 44),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 6,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                    textStyle: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  icon: const Icon(Icons.assignment_outlined, size: 15),
                  label: const Text('Công việc'),
                  onPressed: () => showSeasonTasksSheet(
                    context,
                    farmId: widget.zone.farmId,
                    zoneId: widget.zone.zoneId,
                    zoneName: widget.zone.name,
                    seasonId: seasonId,
                    seasonName: '${s['name'] ?? 'Mùa vụ'}',
                    canCreateTask: isOwner && open,
                  ),
                ),
              if (open && seasonId != null)
                OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    backgroundColor: Colors.white,
                    foregroundColor: const Color(0xFF0B5E56),
                    side: const BorderSide(color: Color(0xFFA7F3D0)),
                    minimumSize: const Size(0, 44),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 6,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                    textStyle: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  icon: const Icon(Icons.calendar_month_outlined, size: 15),
                  label: const Text('Lịch tưới theo ngày'),
                  onPressed: () => Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => SeasonIrrigationCalendarScreen(
                        zone: widget.zone,
                        seasonId: seasonId,
                      ),
                    ),
                  ),
                ),
              if (canRecord)
                FilledButton.tonalIcon(
                  key: ValueKey('season_harvest_$seasonId'),
                  style: FilledButton.styleFrom(
                    backgroundColor: const Color(0xFFD1FAE5),
                    foregroundColor: const Color(0xFF065F46),
                    minimumSize: const Size(0, 44),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 6,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                    textStyle: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  icon: const Icon(Icons.agriculture_outlined, size: 16),
                  label: Text(
                    statusCode == 'Completed' ? 'Sửa thu hoạch' : 'Thu hoạch',
                  ),
                  onPressed: () async {
                    final ok = await showHarvestYieldDialog(
                      context,
                      zoneId: widget.zone.zoneId,
                      zoneName: widget.zone.name,
                      areaM2: widget.zone.areaM2,
                      cropLabel: seasonCropLabel(s, widget.zone.currentCrop),
                      season: s,
                    );
                    if (ok == true) await _changed();
                  },
                ),
              if (isOwner && statusCode == 'InProgress' && seasonId != null)
                OutlinedButton.icon(
                  key: ValueKey('season_close_$seasonId'),
                  style: OutlinedButton.styleFrom(
                    backgroundColor: const Color(0xFFFEF2F2),
                    foregroundColor: const Color(0xFFB91C1C),
                    side: const BorderSide(color: Color(0xFFFECACA)),
                    minimumSize: const Size(0, 44),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 6,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                    textStyle: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  icon: const Icon(Icons.flag_outlined, size: 16),
                  label: const Text('Kết thúc mùa vụ'),
                  onPressed: () async {
                    final ok = await showCloseSeasonDialog(
                      context,
                      zoneId: widget.zone.zoneId,
                      zoneName: widget.zone.name,
                      season: s,
                    );
                    if (ok == true && mounted) {
                      showAppSnack(context, 'Đã kết thúc mùa vụ.');
                      await _changed();
                    }
                  },
                ),
            ],
          ),
        ],
      ),
    );
  }
}
