import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../core/models/models.dart';
import '../../core/services/api_service.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/farm_clock.dart';
import '../../core/utils/user_error.dart';
import '../../core/widgets/list_pagination_bar.dart';

/// Bảng hiển thị lịch sử các lượt tưới thực tế của một mùa vụ
/// (`GET /api/v1/zones/{zoneId}/planting-seasons/{seasonId}/irrigation-history`),
/// tách biệt rõ với màn lập lịch mùa vụ.
Future<void> showSeasonIrrigationHistorySheet(
  BuildContext context, {
  required String zoneId,
  required String zoneName,
  required String seasonId,
  required String seasonName,
}) {
  return Navigator.of(context).push<void>(
    MaterialPageRoute<void>(
      builder: (_) => SeasonIrrigationHistorySheet(
        zoneId: zoneId,
        zoneName: zoneName,
        seasonId: seasonId,
        seasonName: seasonName,
        fullPage: true,
      ),
    ),
  );
}

class SeasonIrrigationHistorySheet extends StatefulWidget {
  final String zoneId;
  final String zoneName;
  final String seasonId;
  final String seasonName;
  final bool fullPage;

  const SeasonIrrigationHistorySheet({
    super.key,
    required this.zoneId,
    required this.zoneName,
    required this.seasonId,
    required this.seasonName,
    this.fullPage = false,
  });

  @override
  State<SeasonIrrigationHistorySheet> createState() =>
      _SeasonIrrigationHistorySheetState();
}

class _SeasonIrrigationHistorySheetState
    extends State<SeasonIrrigationHistorySheet> {
  int _days = 7;
  String _statusFilter = 'ALL'; // ALL | CONFIRMED | SKIPPED
  int _page = 1;
  static const int _pageSize = 15;
  bool _loading = true;
  String? _error;
  SeasonIrrigationHistoryModel? _history;
  int _reqSeq = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final seq = ++_reqSeq;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final now = DateTime.now().toUtc();
      final result = await AutomationApi.getSeasonIrrigationHistory(
        widget.zoneId,
        widget.seasonId,
        fromUtc: now.subtract(Duration(days: _days)),
        toUtc: now,
        limit: 200,
      );
      if (!mounted || seq != _reqSeq) return;
      setState(() {
        _history = result;
        _page = 1;
        _loading = false;
      });
    } catch (e) {
      if (!mounted || seq != _reqSeq) return;
      setState(() {
        _error = userFacingError(e);
        _loading = false;
      });
    }
  }

  String _formatDateTime(DateTime? utc) {
    if (utc == null) return '—';
    final local = farmLocalTime(utc, _history?.timeZone) ?? utc.toLocal();
    final dd = local.day.toString().padLeft(2, '0');
    final mo = local.month.toString().padLeft(2, '0');
    final hh = local.hour.toString().padLeft(2, '0');
    final mi = local.minute.toString().padLeft(2, '0');
    final ss = local.second.toString().padLeft(2, '0');
    return '$hh:$mi:$ss · $dd/$mo/${local.year}';
  }

  String _formatDuration(int? seconds) {
    if (seconds == null || seconds < 0) return '—';
    final hours = seconds ~/ 3600;
    final minutes = (seconds % 3600) ~/ 60;
    final secs = seconds % 60;
    final parts = <String>[
      if (hours > 0) '$hours giờ',
      if (minutes > 0) '$minutes phút',
      if (secs > 0 || (hours == 0 && minutes == 0)) '$secs giây',
    ];
    return parts.join(' ');
  }

  bool _isConfirmed(SeasonIrrigationRunModel run) =>
      run.status == 'Acknowledged' ||
      run.confirmedStartedAtUtc != null ||
      run.confirmedStoppedAtUtc != null;

  bool _isSkippedOrFailed(SeasonIrrigationRunModel run) =>
      !_isConfirmed(run) &&
      (run.errorCode == 'SCHEDULE_SKIPPED' ||
          run.errorCode == 'SCHEDULE_MISSED' ||
          run.status == 'Failed' ||
          run.status == 'TimedOut' ||
          run.status == 'Cancelled');

  ({Color bg, Color fg, Color border}) _statusStyle(
    SeasonIrrigationRunModel run,
  ) {
    if (run.errorCode == 'SCHEDULE_MISSED' ||
        run.errorCode == 'SCHEDULE_SKIPPED') {
      return (
        bg: AppColors.warningSoft,
        fg: const Color(0xFF92400E),
        border: const Color(0xFFFDE68A),
      );
    }
    if (_isConfirmed(run)) {
      return (
        bg: AppColors.primarySoft,
        fg: AppColors.primaryDark,
        border: const Color(0xFFA7F3D0),
      );
    }
    if (run.status == 'Failed' || run.status == 'TimedOut') {
      return (
        bg: AppColors.dangerSoft,
        fg: AppColors.danger,
        border: const Color(0xFFFECACA),
      );
    }
    if (run.status == 'Sent' || run.status == 'Pending') {
      return (
        bg: AppColors.infoSoft,
        fg: AppColors.info,
        border: const Color(0xFFBAE6FD),
      );
    }
    return (
      bg: AppColors.surfaceAlt,
      fg: AppColors.textMuted,
      border: AppColors.border,
    );
  }

  @override
  Widget build(BuildContext context) {
    final runs = _history?.runs ?? const <SeasonIrrigationRunModel>[];
    final confirmedCount = runs.where(_isConfirmed).length;
    final skippedCount = runs.where(_isSkippedOrFailed).length;
    final visibleRuns = switch (_statusFilter) {
      'CONFIRMED' => runs.where(_isConfirmed).toList(),
      'SKIPPED' => runs.where(_isSkippedOrFailed).toList(),
      _ => runs,
    };
    final totalPages = visibleRuns.isEmpty
        ? 1
        : (visibleRuns.length + _pageSize - 1) ~/ _pageSize;
    final safePage = _page.clamp(1, totalPages);
    final startIdx = (safePage - 1) * _pageSize;
    final endIdx = (startIdx + _pageSize).clamp(0, visibleRuns.length);
    final pagedRuns = visibleRuns.sublist(startIdx, endIdx);

    final content = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (!widget.fullPage) ...[
          Center(
            child: Padding(
              padding: const EdgeInsets.only(top: 10, bottom: 6),
              child: Container(
                width: 38,
                height: 4,
                decoration: BoxDecoration(
                  color: AppColors.borderStrong,
                  borderRadius: BorderRadius.circular(999),
                ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 8, 10),
            child: Row(
              children: [
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: AppColors.primarySoft,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: const Icon(
                    Icons.history_rounded,
                    color: AppColors.primaryDark,
                    size: 21,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Lịch sử tưới · ${widget.seasonName}',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 15.5,
                          fontWeight: FontWeight.w800,
                          color: AppColors.text,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '${widget.zoneName}${_history != null ? ' · ${_history!.timeZone}' : ''}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 12,
                          color: AppColors.textMuted,
                        ),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: 'Làm mới',
                  constraints: const BoxConstraints(
                    minWidth: 44,
                    minHeight: 44,
                  ),
                  icon: const Icon(Icons.refresh_rounded, color: AppColors.ink),
                  onPressed: _loading ? null : _load,
                ),
              ],
            ),
          ),
        ],
        Padding(
          padding: EdgeInsets.fromLTRB(16, widget.fullPage ? 12 : 0, 16, 10),
          child: Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              for (final d in const [7, 30, 90])
                ChoiceChip(
                  materialTapTargetSize: MaterialTapTargetSize.padded,
                  label: Text(
                    '$d ngày qua',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: _days == d ? Colors.white : AppColors.text,
                    ),
                  ),
                  selected: _days == d,
                  selectedColor: AppColors.ink,
                  backgroundColor: AppColors.surfaceAlt,
                  showCheckmark: false,
                  onSelected: _loading
                      ? null
                      : (_) {
                          if (_days == d) return;
                          HapticFeedback.selectionClick();
                          setState(() => _days = d);
                          _load();
                        },
                ),
            ],
          ),
        ),
        if (_error == null && runs.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
            child: AnimatedOpacity(
              duration: const Duration(milliseconds: 160),
              opacity: _loading ? 0.55 : 1.0,
              child: IgnorePointer(
                ignoring: _loading,
                child: Row(
                  children: [
                    Expanded(
                      child: _summaryPill(
                        'Tổng lượt',
                        '${runs.length}',
                        AppColors.ink,
                        selected: _statusFilter == 'ALL',
                        onTap: () => setState(() => _statusFilter = 'ALL'),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: _summaryPill(
                        'Đã xác nhận',
                        '$confirmedCount',
                        AppColors.primaryDark,
                        selected: _statusFilter == 'CONFIRMED',
                        onTap: () =>
                            setState(() => _statusFilter = 'CONFIRMED'),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: _summaryPill(
                        'Bỏ qua / Lỗi',
                        '$skippedCount',
                        skippedCount > 0
                            ? AppColors.warning
                            : AppColors.textMuted,
                        selected: _statusFilter == 'SKIPPED',
                        onTap: () => setState(() => _statusFilter = 'SKIPPED'),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        const Divider(height: 1, color: AppColors.border),
        if (_loading && _history != null)
          const LinearProgressIndicator(
            minHeight: 2.5,
            color: AppColors.primaryDark,
            backgroundColor: AppColors.surfaceAlt,
          ),
        Expanded(
          child: _loading && _history == null
              ? Semantics(
                  label: 'Đang tải lịch sử các lượt tưới',
                  child: const SingleChildScrollView(
                    padding: EdgeInsets.symmetric(vertical: 40, horizontal: 24),
                    child: Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          CircularProgressIndicator(
                            strokeWidth: 2.5,
                            color: AppColors.primaryDark,
                          ),
                          SizedBox(height: 12),
                          Text(
                            'Đang tải lịch sử các lượt tưới...',
                            style: TextStyle(
                              fontSize: 13,
                              color: AppColors.textMuted,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                )
              : _error != null
              ? RefreshIndicator(
                  color: AppColors.primaryDark,
                  onRefresh: _load,
                  child: SingleChildScrollView(
                    physics: const AlwaysScrollableScrollPhysics(),
                    padding: const EdgeInsets.all(20),
                    child: Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        color: AppColors.dangerSoft,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(
                          color: AppColors.danger.withValues(alpha: 0.25),
                        ),
                      ),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(
                            Icons.error_outline_rounded,
                            color: AppColors.danger,
                            size: 28,
                          ),
                          const SizedBox(height: 8),
                          Text(
                            _error!,
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                              fontSize: 13,
                              color: AppColors.text,
                            ),
                          ),
                          const SizedBox(height: 12),
                          OutlinedButton.icon(
                            onPressed: _load,
                            icon: const Icon(Icons.refresh_rounded, size: 18),
                            label: const Text('Thử lại'),
                            style: OutlinedButton.styleFrom(
                              foregroundColor: AppColors.danger,
                              minimumSize: const Size(0, 44),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                )
              : visibleRuns.isEmpty
              ? RefreshIndicator(
                  color: AppColors.primaryDark,
                  onRefresh: _load,
                  child: SingleChildScrollView(
                    physics: const AlwaysScrollableScrollPhysics(),
                    padding: const EdgeInsets.fromLTRB(24, 32, 24, 28),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          width: 54,
                          height: 54,
                          decoration: const BoxDecoration(
                            color: AppColors.primarySoft,
                            shape: BoxShape.circle,
                          ),
                          child: const Icon(
                            Icons.water_drop_outlined,
                            color: AppColors.primaryDark,
                            size: 26,
                          ),
                        ),
                        const SizedBox(height: 12),
                        Text(
                          runs.isEmpty
                              ? 'Chưa có lượt tưới trong khoảng thời gian này.'
                              : 'Không có lượt tưới nào thuộc mục đang lọc.',
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                            color: AppColors.text,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          runs.isEmpty
                              ? 'Khi lịch tưới đến hạn hoặc bạn bật bơm thủ công trong vụ này, từng lượt thực thi sẽ được lưu tại đây.'
                              : 'Chạm "Tổng lượt" để xem lại toàn bộ ${runs.length} lượt tưới.',
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            fontSize: 12.5,
                            color: AppColors.textMuted,
                            height: 1.4,
                          ),
                        ),
                        if (runs.isNotEmpty) ...[
                          const SizedBox(height: 12),
                          OutlinedButton(
                            onPressed: () =>
                                setState(() => _statusFilter = 'ALL'),
                            style: OutlinedButton.styleFrom(
                              minimumSize: const Size(0, 44),
                              foregroundColor: AppColors.primaryDark,
                            ),
                            child: const Text('Xem tất cả lượt tưới'),
                          ),
                        ],
                      ],
                    ),
                  ),
                )
              : RefreshIndicator(
                  color: AppColors.primaryDark,
                  onRefresh: _load,
                  child: AnimatedOpacity(
                    duration: const Duration(milliseconds: 160),
                    opacity: _loading ? 0.55 : 1.0,
                    child: IgnorePointer(
                      ignoring: _loading,
                      child: ListView.separated(
                        physics: const AlwaysScrollableScrollPhysics(),
                        padding: const EdgeInsets.fromLTRB(16, 12, 16, 20),
                        itemCount:
                            pagedRuns.length +
                            (visibleRuns.length > _pageSize ? 1 : 0),
                        separatorBuilder: (_, _) => const SizedBox(height: 10),
                        itemBuilder: (_, index) {
                          if (index == pagedRuns.length) {
                            return ListPaginationBar(
                              page: safePage,
                              pageSize: _pageSize,
                              totalItems: visibleRuns.length,
                              itemLabel: 'lượt tưới',
                              onPageChanged: (p) => setState(() => _page = p),
                            );
                          }
                          return _buildRunCard(pagedRuns[index]);
                        },
                      ),
                    ),
                  ),
                ),
        ),
      ],
    );

    if (widget.fullPage) {
      return Scaffold(
        backgroundColor: Colors.white,
        appBar: AppBar(
          backgroundColor: Colors.white,
          surfaceTintColor: Colors.white,
          elevation: 0,
          titleSpacing: 0,
          title: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Lịch sử tưới · ${widget.seasonName}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 15.5,
                  fontWeight: FontWeight.w800,
                  color: AppColors.text,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                [
                  if (widget.zoneName.trim().isNotEmpty) widget.zoneName.trim(),
                  if (_history != null) _history!.timeZone,
                ].join(' · '),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 12,
                  color: AppColors.textMuted,
                ),
              ),
            ],
          ),
          actions: [
            IconButton(
              tooltip: 'Làm mới',
              icon: const Icon(Icons.refresh_rounded, color: AppColors.ink),
              onPressed: _loading ? null : _load,
            ),
          ],
        ),
        body: SafeArea(top: false, child: content),
      );
    }

    return Container(
      decoration: const BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        boxShadow: [
          BoxShadow(
            color: Color(0x1F0F172A),
            blurRadius: 24,
            offset: Offset(0, -6),
          ),
        ],
      ),
      child: SafeArea(
        top: false,
        child: SizedBox(
          height: MediaQuery.sizeOf(context).height * 0.78,
          child: content,
        ),
      ),
    );
  }

  Widget _summaryPill(
    String label,
    String value,
    Color accent, {
    bool selected = false,
    VoidCallback? onTap,
  }) {
    return Semantics(
      button: true,
      selected: selected,
      label: '$label: $value',
      child: Material(
        color: selected
            ? accent.withValues(alpha: 0.09)
            : AppColors.surfaceMuted,
        borderRadius: BorderRadius.circular(10),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(10),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(10),
                border: Border.all(
                  color: selected ? accent : AppColors.border,
                  width: selected ? 1.4 : 1,
                ),
              ),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text(
                    value,
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w800,
                      color: accent,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                  const SizedBox(height: 1),
                  Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                      color: selected ? accent : AppColors.textMuted,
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

  Widget _buildRunCard(SeasonIrrigationRunModel run) {
    final style = _statusStyle(run);
    final actualSec = run.actualDurationSeconds;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.surfaceMuted,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    const Icon(
                      Icons.schedule_rounded,
                      size: 15,
                      color: AppColors.ink,
                    ),
                    Text(
                      run.sourceLabel,
                      style: const TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                        color: AppColors.text,
                      ),
                    ),
                    Text(
                      '${run.deviceLabel}${run.relayChannel > 0 ? ' #${run.relayChannel}' : ''}',
                      style: const TextStyle(
                        fontSize: 12.5,
                        color: AppColors.textMuted,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Flexible(
                flex: 0,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 145),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: style.bg,
                      borderRadius: BorderRadius.circular(999),
                      border: Border.all(color: style.border),
                    ),
                    child: Text(
                      run.statusLabel,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        color: style.fg,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          _kv(
            run.scheduledAtUtc != null ? 'Giờ dự kiến' : 'Giờ yêu cầu',
            _formatDateTime(run.scheduledAtUtc ?? run.queuedAtUtc),
          ),
          _kv('Thời lượng đặt', _formatDuration(run.durationSeconds)),
          _kv('Giờ xác nhận bật', _formatDateTime(run.confirmedStartedAtUtc)),
          _kv(
            'Giờ xác nhận dừng',
            run.confirmedStartedAtUtc != null &&
                    run.confirmedStoppedAtUtc == null
                ? 'Chưa xác nhận dừng'
                : _formatDateTime(run.confirmedStoppedAtUtc),
          ),
          if (actualSec != null)
            _kv('Thời lượng thực', _formatDuration(actualSec)),
          if (run.errorMessage != null &&
              run.errorMessage!.trim().isNotEmpty) ...[
            const SizedBox(height: 8),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
              decoration: BoxDecoration(
                color:
                    run.errorCode == 'SCHEDULE_SKIPPED' ||
                        run.errorCode == 'SCHEDULE_MISSED'
                    ? AppColors.warningSoft
                    : AppColors.dangerSoft,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(
                  color:
                      (run.errorCode == 'SCHEDULE_SKIPPED' ||
                                  run.errorCode == 'SCHEDULE_MISSED'
                              ? const Color(0xFFF59E0B)
                              : AppColors.danger)
                          .withValues(alpha: 0.3),
                ),
              ),
              child: Text(
                run.errorMessage!,
                style: TextStyle(
                  fontSize: 12,
                  color:
                      run.errorCode == 'SCHEDULE_SKIPPED' ||
                          run.errorCode == 'SCHEDULE_MISSED'
                      ? const Color(0xFF92400E)
                      : const Color(0xFF991B1B),
                  height: 1.35,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _kv(String label, String value) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            flex: 2,
            child: Text(
              label,
              style: const TextStyle(fontSize: 12, color: AppColors.textMuted),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            flex: 3,
            child: Text(
              value,
              style: const TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: AppColors.text,
                fontFeatures: [FontFeature.tabularFigures()],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
