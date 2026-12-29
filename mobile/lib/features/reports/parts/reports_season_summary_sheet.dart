import 'package:flutter/material.dart';
import '../../../core/models/models.dart';
import '../../../core/services/api_service.dart';
import '../../../core/utils/crop_emoji.dart';
import '../../../core/utils/export_utils.dart';
import '../../../core/utils/user_error.dart';
import '../../zones/widgets/season_activity_sheet.dart';

/// Modal BottomSheet hiển thị báo cáo tóm tắt mùa vụ của một Phân khu (Zone).
/// Gọi GET /api/v1/zones/{zoneId}/report/season-summary
/// Cho phép xuất file Excel báo cáo vụ này qua GET /api/v1/zones/{zoneId}/report/season-summary/excel.
Future<void> showZoneSeasonSummarySheet(
  BuildContext context, {
  required String zoneId,
  required String zoneName,
  String? cropLabel,
  String? seasonId, // null → vụ đang chạy (hoặc mới nhất) của Zone
}) {
  return showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (ctx) => _ZoneSeasonSummarySheet(
      zoneId: zoneId,
      zoneName: zoneName,
      cropLabel: cropLabel,
      seasonId: seasonId,
    ),
  );
}

class _ZoneSeasonSummarySheet extends StatefulWidget {
  final String zoneId;
  final String zoneName;
  final String? cropLabel;
  final String? seasonId;

  const _ZoneSeasonSummarySheet({
    required this.zoneId,
    required this.zoneName,
    this.cropLabel,
    this.seasonId,
  });

  @override
  State<_ZoneSeasonSummarySheet> createState() =>
      _ZoneSeasonSummarySheetState();
}

class _ZoneSeasonSummarySheetState extends State<_ZoneSeasonSummarySheet> {
  bool _loading = true;
  bool _exporting = false;
  String? _error;
  Map<String, dynamic>? _data;
  Map<String, dynamic>? _seasonMeta;
  List<TaskModel> _tasks = const [];
  List<Map<String, dynamic>> _harvestEntries = const [];

  @override
  void initState() {
    super.initState();
    _fetch();
  }

  Future<void> _fetch() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final res = await ReportApi.getZoneSeasonSummaryReport(
        widget.zoneId,
        seasonId: widget.seasonId,
      );
      if (!mounted) return;
      final resolvedSeasonId = '${res['seasonId'] ?? widget.seasonId ?? ''}'
          .trim();
      final resolvedFarmId = '${res['farmId'] ?? ''}'.trim();

      // Tải thêm dữ liệu thật song song (không chặn báo cáo chính nếu 1 nguồn lỗi).
      final metaFuture = CropApi.getPlantingSeasons(zoneId: widget.zoneId)
          .then<Map<String, dynamic>?>((list) {
            for (final s in list) {
              final sid = '${s['seasonId'] ?? s['plantingSeasonId'] ?? ''}'
                  .trim();
              if (sid.isNotEmpty &&
                  sid.toLowerCase() == resolvedSeasonId.toLowerCase()) {
                return s;
              }
            }
            return null;
          })
          .catchError((_) => null);

      final tasksFuture =
          (resolvedFarmId.isNotEmpty && resolvedSeasonId.isNotEmpty)
          ? TaskApi.getTasks(resolvedFarmId, plantingSeasonId: resolvedSeasonId)
                .then(
                  (list) => list
                      .where(
                        (t) =>
                            t.zoneId == null ||
                            t.zoneId!.isEmpty ||
                            t.zoneId!.toLowerCase() ==
                                widget.zoneId.toLowerCase(),
                      )
                      .toList(),
                )
                .catchError((_) => const <TaskModel>[])
          : Future.value(const <TaskModel>[]);

      final harvestFuture = resolvedSeasonId.isNotEmpty
          ? CropApi.getSeasonActivity(
                  widget.zoneId,
                  resolvedSeasonId,
                  category: 'Harvest',
                  limit: 50,
                )
                .then((act) {
                  final raw = act['entries'];
                  if (raw is! List) return const <Map<String, dynamic>>[];
                  return raw
                      .whereType<Map>()
                      .map((e) => Map<String, dynamic>.from(e))
                      .toList();
                })
                .catchError((_) => const <Map<String, dynamic>>[])
          : Future.value(const <Map<String, dynamic>>[]);

      final extras = await Future.wait<Object?>([
        metaFuture,
        tasksFuture,
        harvestFuture,
      ]);
      if (!mounted) return;
      setState(() {
        _data = res;
        _seasonMeta = extras[0] as Map<String, dynamic>?;
        _tasks = extras[1] as List<TaskModel>;
        _harvestEntries = extras[2] as List<Map<String, dynamic>>;
      });
    } catch (e) {
      if (!mounted) return;
      final msg = userFacingError(e);
      final is404 =
          msg.contains('404') ||
          msg.toLowerCase().contains('not found') ||
          msg.contains('không tìm thấy');
      setState(
        () => _error = is404
            ? 'Phân khu "${widget.zoneName}" hiện chưa có vụ mùa nào đang canh tác hoặc đã hoàn thành.'
            : msg,
      );
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _exportExcel() async {
    if (_exporting) return;
    setState(() => _exporting = true);
    try {
      final bytes = await ReportApi.downloadZoneSeasonReportExcel(
        widget.zoneId,
        seasonId: widget.seasonId,
      );
      if (!mounted || ModalRoute.isCurrentOf(context) == false) return;
      final seasonName = _data?['seasonName'] ?? 'mua-vu';
      final safeName =
          'bao-cao-vu-${widget.zoneName}-$seasonName-${DateTime.now().toIso8601String().substring(0, 10)}.xlsx'
              .replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '_');
      await saveAndShareFile(
        safeName,
        bytes,
        mimeType:
            'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Xuất Excel vụ thất bại: ${userFacingError(e)}'),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  String _fmtKg(num? v) {
    if (v == null) return '—';
    final s = v == v.roundToDouble()
        ? v.toInt().toString()
        : v.toStringAsFixed(1);
    final parts = s.split('.');
    final i = parts[0].replaceAllMapped(
      RegExp(r'\B(?=(\d{3})+(?!\d))'),
      (_) => '.',
    );
    return parts.length > 1 ? '$i,${parts[1]} kg' : '$i kg';
  }

  String _fmtDate(Object? d) {
    if (d == null) return '—';
    final parsed = DateTime.tryParse('$d');
    if (parsed == null) return '$d';
    final local = parsed.isUtc ? parsed.toLocal() : parsed;
    return '${local.day.toString().padLeft(2, '0')}/${local.month.toString().padLeft(2, '0')}/${local.year}';
  }

  @override
  Widget build(BuildContext context) {
    return DraggableScrollableSheet(
      initialChildSize: 0.75,
      minChildSize: 0.4,
      maxChildSize: 0.95,
      builder: (ctx, scrollController) => Container(
        decoration: const BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        ),
        child: Column(
          children: [
            // Handle bar
            const SizedBox(height: 10),
            Center(
              child: Container(
                width: 44,
                height: 4,
                decoration: BoxDecoration(
                  color: const Color(0xFFCBD5E1),
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            // Header
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 14, 16, 12),
              child: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: const Color(0xFF047857).withValues(alpha: 0.12),
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(
                      Icons.eco_rounded,
                      color: Color(0xFF047857),
                      size: 22,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Báo Cáo Tóm Tắt Mùa Vụ',
                          style: TextStyle(
                            fontSize: 16.5,
                            fontWeight: FontWeight.bold,
                            color: Color(0xFF0F172A),
                          ),
                        ),
                        Text(
                          widget.zoneName,
                          style: const TextStyle(
                            fontSize: 12.5,
                            color: Color(0xFF64748B),
                            fontWeight: FontWeight.w500,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ),
                  ),
                  if (_data != null) ...[
                    if ((widget.seasonId ??
                            _data?['seasonId']?.toString() ??
                            _data?['plantingSeasonId']?.toString() ??
                            '')
                        .isNotEmpty)
                      IconButton(
                        icon: const Icon(
                          Icons.history_edu_rounded,
                          color: Color(0xFF047857),
                        ),
                        tooltip: 'Nhật ký hoạt động vụ này',
                        onPressed: () {
                          final sid =
                              widget.seasonId ??
                              _data?['seasonId']?.toString() ??
                              _data?['plantingSeasonId']?.toString() ??
                              '';
                          if (sid.isEmpty) return;
                          showSeasonActivitySheet(
                            context,
                            zoneId: widget.zoneId,
                            zoneName: widget.zoneName,
                            seasonId: sid,
                            seasonName:
                                '${_data?['seasonName'] ?? widget.zoneName}',
                            startDate:
                                (_data?['startDate'] ??
                                        _seasonMeta?['startDate'])
                                    ?.toString(),
                            endDate:
                                (_data?['endDate'] ??
                                        _seasonMeta?['actualEndDate'] ??
                                        ('${_data?['status'] ?? ''}' ==
                                                'InProgress'
                                            ? null
                                            : _seasonMeta?['expectedEndDate']))
                                    ?.toString(),
                          );
                        },
                      ),
                    IconButton(
                      icon: _exporting
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: Color(0xFF047857),
                              ),
                            )
                          : const Icon(
                              Icons.download_rounded,
                              color: Color(0xFF047857),
                            ),
                      tooltip: 'Xuất Excel vụ này',
                      onPressed: _exporting ? null : _exportExcel,
                    ),
                  ],
                  IconButton(
                    tooltip: 'Đóng',
                    icon: const Icon(Icons.close, color: Color(0xFF64748B)),
                    onPressed: () => Navigator.pop(context),
                  ),
                ],
              ),
            ),
            const Divider(height: 1, color: Color(0xFFE2E8F0)),

            // Content
            Expanded(
              child: _loading
                  ? const Center(
                      child: CircularProgressIndicator(
                        color: Color(0xFF047857),
                      ),
                    )
                  : _error != null
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(
                              Icons.info_outline_rounded,
                              color: Color(0xFF64748B),
                              size: 44,
                            ),
                            const SizedBox(height: 12),
                            Text(
                              _error!,
                              textAlign: TextAlign.center,
                              style: const TextStyle(
                                color: Color(0xFF334155),
                                fontSize: 13.5,
                                height: 1.4,
                              ),
                            ),
                            const SizedBox(height: 16),
                            OutlinedButton.icon(
                              onPressed: _fetch,
                              icon: const Icon(Icons.refresh, size: 16),
                              label: const Text('Tải lại'),
                            ),
                          ],
                        ),
                      ),
                    )
                  : _buildReportContent(scrollController),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildReportContent(ScrollController scrollController) {
    final d = _data!;
    final seasonId = '${d['seasonId'] ?? widget.seasonId ?? ''}'.trim();
    final seasonName = '${d['seasonName'] ?? '—'}';
    final cropName = displayCropName(
      '${d['cropName'] ?? widget.cropLabel ?? 'Cây trồng'}',
    );
    final varietyName = d['varietyName'] as String?;
    final growthStageName = displayStageName('${d['growthStageName'] ?? '—'}');
    final profileName = displayProfileNameOrNull(
      _seasonMeta?['growthProfileName']?.toString(),
      zoneName: widget.zoneName,
    );
    final status = '${d['status'] ?? '—'}';
    final startDateRaw = d['startDate'];
    final endDateRaw = d['endDate'];
    final expectedEndRaw = _seasonMeta?['expectedEndDate'];
    final startDate = _fmtDate(startDateRaw);
    final endDate = _fmtDate(endDateRaw ?? expectedEndRaw);
    final hasActualEnd = endDateRaw != null && '$endDateRaw'.trim().isNotEmpty;
    final actualYieldKg = d['actualYieldKg'] as num?;
    final previousYieldKg = d['previousYieldKg'] as num?;
    final alertCount = (d['alertCount'] as num?)?.toInt() ?? 0;
    final cmdCount =
        (d['acknowledgedIrrigationCommandCount'] as num?)?.toInt() ?? 0;

    // Tính tiến độ thời gian canh tác (dựa trên ngày bắt đầu & dự kiến / thực tế kết thúc).
    final parsedStart = DateTime.tryParse('$startDateRaw');
    final parsedEnd = DateTime.tryParse('${endDateRaw ?? expectedEndRaw}');
    int? elapsedDays;
    int? totalCycleDays;
    if (parsedStart != null) {
      final startDay = DateTime.utc(
        parsedStart.year,
        parsedStart.month,
        parsedStart.day,
      );
      final now = DateTime.now();
      final refDay = hasActualEnd && parsedEnd != null
          ? DateTime.utc(parsedEnd.year, parsedEnd.month, parsedEnd.day)
          : DateTime.utc(now.year, now.month, now.day);
      elapsedDays = (refDay.difference(startDay).inDays + 1).clamp(1, 9999);
      if (parsedEnd != null) {
        final endDay = DateTime.utc(
          parsedEnd.year,
          parsedEnd.month,
          parsedEnd.day,
        );
        final span = endDay.difference(startDay).inDays + 1;
        if (span > 0) {
          totalCycleDays = span;
          if (elapsedDays > totalCycleDays) elapsedDays = totalCycleDays;
        }
      }
    }

    // Tổng hợp công việc thật trong vụ.
    final nowUtc = DateTime.now().toUtc();
    var doneTasks = 0;
    var inProgressTasks = 0;
    var overdueTasks = 0;
    var pendingTasks = 0;
    for (final t in _tasks) {
      final st = t.status.toLowerCase();
      final isDoneTask = t.isCompleted || st == 'completed' || st == 'approved';
      if (isDoneTask) {
        doneTasks++;
      } else if (st == 'overdue' ||
          (t.dueAtUtc != null && t.dueAtUtc!.isBefore(nowUtc))) {
        overdueTasks++;
      } else if (st == 'inprogress' || st == 'accepted') {
        inProgressTasks++;
      } else {
        pendingTasks++;
      }
    }
    final totalTasks = _tasks.length;
    final taskCompletionPct = totalTasks > 0
        ? ((doneTasks * 100) / totalTasks).round()
        : 0;

    final harvestCount = _harvestEntries.length;

    final isDone = status == 'Completed';
    final statusVi = switch (status.toLowerCase()) {
      'completed' => 'Đã thu hoạch',
      'inprogress' => 'Đang canh tác',
      'planned' => 'Kế hoạch',
      'cancelled' || 'canceled' => 'Đã hủy',
      'failed' => 'Thất bại',
      _ => status,
    };
    final statusColor = isDone
        ? const Color(0xFF7C3AED)
        : status == 'InProgress'
        ? const Color(0xFF047857)
        : const Color(0xFF0284C7);

    return ListView(
      controller: scrollController,
      padding: const EdgeInsets.fromLTRB(18, 14, 18, 28),
      children: [
        // Card 1: Header Vụ trồng
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            gradient: const LinearGradient(
              colors: [Color(0xFF0B5E56), Color(0xFF047857)],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
            borderRadius: BorderRadius.circular(18),
            boxShadow: [
              BoxShadow(
                color: const Color(0xFF047857).withValues(alpha: 0.2),
                blurRadius: 10,
                offset: const Offset(0, 3),
              ),
            ],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    width: 44,
                    height: 44,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.15),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Text(
                      cropEmoji(cropName),
                      style: const TextStyle(fontSize: 24),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          seasonName,
                          style: const TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.bold,
                            color: Colors.white,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          varietyName != null
                              ? '$cropName · Giống: $varietyName'
                              : cropName,
                          style: const TextStyle(
                            fontSize: 12.5,
                            color: Color(0xFFD1FAE5),
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: statusColor.withValues(alpha: 0.3),
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(color: Colors.white24),
                    ),
                    child: Text(
                      statusVi,
                      style: const TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                        color: Colors.white,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: Colors.black.withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Row(
                  children: [
                    const Icon(
                      Icons.timelapse_rounded,
                      color: Colors.white70,
                      size: 16,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Giai đoạn hiện tại: $growthStageName',
                            style: const TextStyle(
                              fontSize: 12,
                              color: Colors.white,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          if (profileName != null &&
                              profileName.isNotEmpty) ...[
                            const SizedBox(height: 2),
                            Text(
                              'Hồ sơ: $profileName',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 11,
                                color: Color(0xFFD1FAE5),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              if (elapsedDays != null) ...[
                const SizedBox(height: 10),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      totalCycleDays != null
                          ? 'Tiến độ chu kỳ: Ngày $elapsedDays / $totalCycleDays'
                          : 'Thời gian đã canh tác: $elapsedDays ngày',
                      style: const TextStyle(
                        fontSize: 11,
                        color: Color(0xFFD1FAE5),
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    if (totalCycleDays != null)
                      Text(
                        '${((elapsedDays / totalCycleDays) * 100).round().clamp(0, 100)}%',
                        style: const TextStyle(
                          fontSize: 11,
                          color: Colors.white,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                  ],
                ),
                if (totalCycleDays != null) ...[
                  const SizedBox(height: 5),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(999),
                    child: LinearProgressIndicator(
                      value: (elapsedDays / totalCycleDays).clamp(0.0, 1.0),
                      minHeight: 5,
                      backgroundColor: Colors.white.withValues(alpha: 0.2),
                      valueColor: const AlwaysStoppedAnimation<Color>(
                        Color(0xFFA7F3D0),
                      ),
                    ),
                  ),
                ],
              ],
              const SizedBox(height: 8),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    'Bắt đầu: $startDate',
                    style: const TextStyle(fontSize: 11, color: Colors.white70),
                  ),
                  Text(
                    '${hasActualEnd ? 'Kết thúc' : 'Dự kiến'}: $endDate',
                    style: const TextStyle(fontSize: 11, color: Colors.white70),
                  ),
                ],
              ),
            ],
          ),
        ),

        const SizedBox(height: 18),

        // Card 2: Vận hành trong vụ (2x2 chỉ số thật)
        const Text(
          'VẬN HÀNH TRONG VỤ',
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w800,
            color: Color(0xFF64748B),
            letterSpacing: 0.5,
          ),
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              child: _statTile(
                title: 'Lượt tưới hoàn thành',
                value: '$cmdCount lượt',
                subtitle: 'Đã xác nhận qua IoT',
                icon: Icons.water_drop_rounded,
                color: const Color(0xFF0284C7),
                bgTint: const Color(0xFFF0F9FF),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: _statTile(
                title: 'Cảnh báo phát sinh',
                value: '$alertCount',
                subtitle: 'Ngưỡng vi khí hậu vụ',
                icon: Icons.warning_amber_rounded,
                color: alertCount > 0
                    ? const Color(0xFFE11D48)
                    : const Color(0xFF64748B),
                bgTint: alertCount > 0
                    ? const Color(0xFFFFF1F2)
                    : const Color(0xFFF8FAFC),
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              child: _statTile(
                title: 'Công việc trong vụ',
                value: totalTasks > 0 ? '$doneTasks / $totalTasks' : '0',
                subtitle: totalTasks > 0
                    ? 'Hoàn thành $taskCompletionPct%'
                    : 'Chưa có công việc',
                icon: Icons.assignment_turned_in_rounded,
                color: const Color(0xFF4F46E5),
                bgTint: const Color(0xFFEEF2FF),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: _statTile(
                title: 'Đợt thu hoạch',
                value: '$harvestCount đợt',
                subtitle: harvestCount > 0
                    ? 'Đã ghi nhận trong vụ'
                    : 'Chưa ghi nhận đợt nào',
                icon: Icons.agriculture_rounded,
                color: const Color(0xFF047857),
                bgTint: const Color(0xFFECFDF5),
              ),
            ),
          ],
        ),

        if (totalTasks > 0) ...[
          const SizedBox(height: 18),
          const Text(
            'TIẾN ĐỘ CÔNG VIỆC TRONG VỤ',
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w800,
              color: Color(0xFF64748B),
              letterSpacing: 0.5,
            ),
          ),
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: const Color(0xFFE2E8F0)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      'Đã hoàn thành $doneTasks/$totalTasks công việc',
                      style: const TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        color: Color(0xFF0F172A),
                      ),
                    ),
                    Text(
                      '$taskCompletionPct%',
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w800,
                        color: Color(0xFF047857),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                ClipRRect(
                  borderRadius: BorderRadius.circular(999),
                  child: LinearProgressIndicator(
                    value: (doneTasks / totalTasks).clamp(0.0, 1.0),
                    minHeight: 7,
                    backgroundColor: const Color(0xFFE2E8F0),
                    valueColor: const AlwaysStoppedAnimation<Color>(
                      Color(0xFF047857),
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    _miniChip(
                      'Đã xong: $doneTasks',
                      const Color(0xFF047857),
                      const Color(0xFFECFDF5),
                    ),
                    _miniChip(
                      'Đang làm: $inProgressTasks',
                      const Color(0xFF0284C7),
                      const Color(0xFFF0F9FF),
                    ),
                    _miniChip(
                      'Chờ nhận: $pendingTasks',
                      const Color(0xFF64748B),
                      const Color(0xFFF1F5F9),
                    ),
                    if (overdueTasks > 0)
                      _miniChip(
                        'Quá hạn: $overdueTasks',
                        const Color(0xFFDC2626),
                        const Color(0xFFFEF2F2),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ],

        const SizedBox(height: 18),

        // Card 3: Năng suất & Thu hoạch
        const Text(
          'NĂNG SUẤT & THU HOẠCH',
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w800,
            color: Color(0xFF64748B),
            letterSpacing: 0.5,
          ),
        ),
        const SizedBox(height: 10),
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: const Color(0xFFE2E8F0)),
            boxShadow: const [
              BoxShadow(
                color: Color(0x06000000),
                blurRadius: 8,
                offset: Offset(0, 2),
              ),
            ],
          ),
          child: Column(
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Expanded(
                    child: Text(
                      'Sản lượng thực tế vụ này',
                      style: TextStyle(
                        fontSize: 13,
                        color: Color(0xFF475569),
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                  Text(
                    actualYieldKg != null
                        ? _fmtKg(actualYieldKg)
                        : (isDone ? 'Chưa ghi nhận' : 'Chưa thu hoạch'),
                    style: TextStyle(
                      fontSize: 15.5,
                      fontWeight: FontWeight.w800,
                      color: actualYieldKg != null
                          ? const Color(0xFF047857)
                          : const Color(0xFF94A3B8),
                    ),
                  ),
                ],
              ),
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 10),
                child: Divider(height: 1, color: Color(0xFFF1F5F9)),
              ),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Expanded(
                    child: Text(
                      'Sản lượng vụ trước',
                      style: TextStyle(
                        fontSize: 13,
                        color: Color(0xFF475569),
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                  Text(
                    previousYieldKg != null
                        ? _fmtKg(previousYieldKg)
                        : 'Không có dữ liệu',
                    style: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: Color(0xFF64748B),
                    ),
                  ),
                ],
              ),
              if (actualYieldKg != null &&
                  previousYieldKg != null &&
                  previousYieldKg > 0) ...[
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 10),
                  child: Divider(height: 1, color: Color(0xFFF1F5F9)),
                ),
                Builder(
                  builder: (_) {
                    final deltaKg = actualYieldKg - previousYieldKg;
                    final deltaPercent = (deltaKg / previousYieldKg) * 100;
                    final isPositive = deltaKg >= 0;
                    return Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Expanded(
                          child: Text(
                            'Tăng trưởng vụ trước',
                            style: TextStyle(
                              fontSize: 13,
                              color: Color(0xFF475569),
                              fontWeight: FontWeight.w500,
                            ),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        Row(
                          children: [
                            Icon(
                              isPositive
                                  ? Icons.trending_up_rounded
                                  : Icons.trending_down_rounded,
                              size: 18,
                              color: isPositive
                                  ? const Color(0xFF047857)
                                  : const Color(0xFFDC2626),
                            ),
                            const SizedBox(width: 4),
                            Text(
                              '${isPositive ? '+' : ''}${deltaPercent.toStringAsFixed(1)}% (${isPositive ? '+' : ''}${_fmtKg(deltaKg)})',
                              style: TextStyle(
                                fontSize: 13.5,
                                fontWeight: FontWeight.bold,
                                color: isPositive
                                    ? const Color(0xFF047857)
                                    : const Color(0xFFDC2626),
                              ),
                            ),
                          ],
                        ),
                      ],
                    );
                  },
                ),
              ],
            ],
          ),
        ),

        if (_harvestEntries.isNotEmpty) ...[
          const SizedBox(height: 14),
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: const Color(0xFFE2E8F0)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text(
                      'Các đợt thu hoạch gần đây',
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        color: Color(0xFF0F172A),
                      ),
                    ),
                    Text(
                      '$harvestCount đợt',
                      style: const TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                        color: Color(0xFF047857),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                for (var i = 0; i < _harvestEntries.length && i < 5; i++) ...[
                  if (i > 0)
                    const Divider(height: 12, color: Color(0xFFF1F5F9)),
                  _harvestRow(_harvestEntries[i]),
                ],
                if (_harvestEntries.length > 5) ...[
                  const SizedBox(height: 8),
                  Text(
                    'Và ${_harvestEntries.length - 5} đợt khác trong nhật ký hoạt động.',
                    style: const TextStyle(
                      fontSize: 11,
                      color: Color(0xFF64748B),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],

        const SizedBox(height: 18),

        if (seasonId.isNotEmpty) ...[
          SizedBox(
            width: double.infinity,
            child: OutlinedButton.icon(
              onPressed: () => showSeasonActivitySheet(
                context,
                zoneId: widget.zoneId,
                zoneName: widget.zoneName,
                seasonId: seasonId,
                seasonName: seasonName,
                startDate: (_data?['startDate'] ?? _seasonMeta?['startDate'])
                    ?.toString(),
                endDate:
                    (_data?['endDate'] ??
                            _seasonMeta?['actualEndDate'] ??
                            (status == 'InProgress'
                                ? null
                                : _seasonMeta?['expectedEndDate']))
                        ?.toString(),
              ),
              style: OutlinedButton.styleFrom(
                foregroundColor: const Color(0xFF047857),
                side: const BorderSide(color: Color(0xFFA7F3D0)),
                backgroundColor: const Color(0xFFF0FDF4),
                padding: const EdgeInsets.symmetric(vertical: 12),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
              ),
              icon: const Icon(Icons.history_edu_rounded, size: 18),
              label: const Text(
                'Xem nhật ký hoạt động đầy đủ',
                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13.5),
              ),
            ),
          ),
          const SizedBox(height: 10),
        ],

        // Nút xuất Excel vụ này
        SizedBox(
          width: double.infinity,
          child: ElevatedButton.icon(
            onPressed: _exporting ? null : _exportExcel,
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF047857),
              foregroundColor: Colors.white,
              padding: const EdgeInsets.symmetric(vertical: 14),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
              ),
              elevation: 0,
            ),
            icon: _exporting
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: Colors.white,
                    ),
                  )
                : const Icon(Icons.table_chart_rounded, size: 20),
            label: Text(
              _exporting
                  ? 'Đang chuẩn bị file Excel...'
                  : 'Xuất Báo Cáo Vụ Này (.xlsx)',
              style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
            ),
          ),
        ),
      ],
    );
  }

  Widget _miniChip(String label, Color color, Color bg) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
    decoration: BoxDecoration(
      color: bg,
      borderRadius: BorderRadius.circular(999),
      border: Border.all(color: color.withValues(alpha: 0.25)),
    ),
    child: Text(
      label,
      style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: color),
    ),
  );

  Widget _harvestRow(Map<String, dynamic> entry) {
    final title = '${entry['title'] ?? 'Đợt thu hoạch'}'.trim();
    final actor = '${entry['actorName'] ?? ''}'.trim();
    final dateStr = _fmtDate(entry['occurredAtUtc'] ?? entry['occurredAt']);
    final qty = entry['quantity'];
    final qtyNum = qty is num ? qty : num.tryParse('${qty ?? ''}');
    final unit = '${entry['unit'] ?? 'kg'}'.trim();
    final meta = [
      if (dateStr != '—') dateStr,
      if (actor.isNotEmpty) actor,
    ].join(' · ');
    return Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title.isNotEmpty ? title : 'Đợt thu hoạch',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  color: Color(0xFF0F172A),
                ),
              ),
              if (meta.isNotEmpty) ...[
                const SizedBox(height: 2),
                Text(
                  meta,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 11,
                    color: Color(0xFF64748B),
                  ),
                ),
              ],
            ],
          ),
        ),
        if (qtyNum != null) ...[
          const SizedBox(width: 8),
          Text(
            unit.toLowerCase() == 'kg' ? _fmtKg(qtyNum) : '$qtyNum $unit',
            style: const TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w800,
              color: Color(0xFF047857),
            ),
          ),
        ],
      ],
    );
  }

  Widget _statTile({
    required String title,
    required String value,
    required String subtitle,
    required IconData icon,
    required Color color,
    required Color bgTint,
  }) {
    return Container(
      padding: const EdgeInsets.all(13),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: color.withValues(alpha: 0.2)),
        boxShadow: [
          BoxShadow(
            color: color.withValues(alpha: 0.05),
            blurRadius: 8,
            offset: const Offset(0, 2),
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
                  color: bgTint,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Icon(icon, size: 16, color: color),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  title,
                  style: const TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: Color(0xFF64748B),
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            value,
            style: TextStyle(
              fontSize: 15.5,
              fontWeight: FontWeight.w800,
              color: color,
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          const SizedBox(height: 2),
          Text(
            subtitle,
            style: const TextStyle(fontSize: 10.5, color: Color(0xFF94A3B8)),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ],
      ),
    );
  }
}
