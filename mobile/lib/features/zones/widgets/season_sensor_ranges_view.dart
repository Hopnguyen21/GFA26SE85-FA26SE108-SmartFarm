import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../../core/services/api_service.dart';
import '../../../core/utils/user_error.dart';

class _SensorParamMeta {
  final String code;
  final String label;
  final String unit;
  final IconData icon;
  final Color color;
  final int decimals;

  const _SensorParamMeta({
    required this.code,
    required this.label,
    required this.unit,
    required this.icon,
    required this.color,
    this.decimals = 1,
  });
}

const _sensorParams = <_SensorParamMeta>[
  _SensorParamMeta(
    code: 'Temperature',
    label: 'Nhiệt độ',
    unit: '°C',
    icon: Icons.thermostat_rounded,
    color: Color(0xFFEA580C),
  ),
  _SensorParamMeta(
    code: 'SoilMoisture',
    label: 'Độ ẩm đất',
    unit: '%',
    icon: Icons.water_drop_rounded,
    color: Color(0xFF0284C7),
  ),
  _SensorParamMeta(
    code: 'AirHumidity',
    label: 'Độ ẩm không khí',
    unit: '%',
    icon: Icons.cloud_outlined,
    color: Color(0xFF0D9488),
  ),
  _SensorParamMeta(
    code: 'LightIntensity',
    label: 'Ánh sáng',
    unit: 'lux',
    icon: Icons.wb_sunny_rounded,
    color: Color(0xFFD97706),
    decimals: 0,
  ),
  _SensorParamMeta(
    code: 'Ph',
    label: 'Độ pH',
    unit: 'pH',
    icon: Icons.science_outlined,
    color: Color(0xFF7C3AED),
    decimals: 1,
  ),
  _SensorParamMeta(
    code: 'Ec',
    label: 'Dinh dưỡng EC',
    unit: 'mS/cm',
    icon: Icons.bolt_rounded,
    color: Color(0xFF4F46E5),
    decimals: 2,
  ),
];

class _ChartPoint {
  final DateTime timestampUtc;
  final double min;
  final double avg;
  final double max;
  final int count;

  const _ChartPoint({
    required this.timestampUtc,
    required this.min,
    required this.avg,
    required this.max,
    required this.count,
  });
}

class _ParamSeries {
  final _SensorParamMeta meta;
  final List<_ChartPoint> points;
  final double overallMin;
  final double overallMax;
  final double overallAvg;

  const _ParamSeries({
    required this.meta,
    required this.points,
    required this.overallMin,
    required this.overallMax,
    required this.overallAvg,
  });
}

/// Hiển thị biểu đồ đường diễn biến thông số cảm biến theo thời gian của mùa vụ
/// (dùng API GET /api/v1/zones/{zoneId}/telemetry/history, không cần sửa DB).
class SeasonSensorRangesView extends StatefulWidget {
  final String zoneId;
  final String seasonId;
  final int revision;

  const SeasonSensorRangesView({
    super.key,
    required this.zoneId,
    required this.seasonId,
    this.revision = 0,
  });

  @override
  State<SeasonSensorRangesView> createState() => _SeasonSensorRangesViewState();
}

class _SeasonSensorRangesViewState extends State<SeasonSensorRangesView> {
  static const _ink = Color(0xFF0F172A);
  static const _muted = Color(0xFF64748B);
  static const _border = Color(0xFFE2E8F0);
  static const _primary = Color(0xFF047857);

  bool _loading = true;
  String? _error;
  bool _notStartedYet = false;
  DateTime? _fromUtc;
  DateTime? _toUtc;
  bool _hourly = false;
  bool _windowClipped = false;
  List<_ParamSeries> _series = const [];
  String? _selectedCode;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(SeasonSensorRangesView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.zoneId != widget.zoneId ||
        oldWidget.seasonId != widget.seasonId ||
        oldWidget.revision != widget.revision) {
      _load();
    }
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
      _notStartedYet = false;
    });
    try {
      final seasons = await CropApi.getPlantingSeasons(zoneId: widget.zoneId);
      Map<String, dynamic>? matched;
      for (final s in seasons) {
        final sid = '${s['seasonId'] ?? s['plantingSeasonId'] ?? ''}'.trim();
        if (sid.toLowerCase() == widget.seasonId.toLowerCase()) {
          matched = s;
          break;
        }
      }

      final status = '${matched?['status'] ?? ''}'.trim();
      if (status == 'Planned') {
        if (!mounted) return;
        setState(() {
          _notStartedYet = true;
          _series = const [];
          _loading = false;
        });
        return;
      }

      final nowUtc = DateTime.now().toUtc();
      DateTime fromUtc = nowUtc.subtract(const Duration(days: 30));
      DateTime toUtc = nowUtc;

      if (matched != null) {
        final activated = DateTime.tryParse('${matched['activatedAtUtc'] ?? ''}');
        final start = DateTime.tryParse('${matched['startDate'] ?? ''}');
        final closed = DateTime.tryParse('${matched['closedAtUtc'] ?? ''}');
        final end = DateTime.tryParse('${matched['actualEndDate'] ?? ''}');
        final expectedEnd = status == 'Completed'
            ? DateTime.tryParse('${matched['expectedEndDate'] ?? ''}')
            : null;
        if (activated != null) {
          fromUtc = activated.toUtc();
        } else if (start != null) {
          fromUtc = DateTime(start.year, start.month, start.day).toUtc();
        }
        if (closed != null) {
          final cUtc = closed.toUtc();
          toUtc = cUtc.isAfter(nowUtc) ? nowUtc : cUtc;
        } else if (end != null) {
          final endOfDay = DateTime(end.year, end.month, end.day, 23, 59, 59).toUtc();
          toUtc = endOfDay.isAfter(nowUtc) ? nowUtc : endOfDay;
        } else if (expectedEnd != null) {
          final endOfDay = DateTime(expectedEnd.year, expectedEnd.month, expectedEnd.day, 23, 59, 59).toUtc();
          toUtc = endOfDay.isAfter(nowUtc) ? nowUtc : endOfDay;
        }
      }

      if (!toUtc.isAfter(fromUtc)) {
        toUtc = fromUtc.add(const Duration(hours: 24));
      }
      // Backend telemetry/history giới hạn tối đa 90 ngày mỗi lần gọi.
      final clipped = toUtc.difference(fromUtc).inDays > 89;
      if (clipped) {
        fromUtc = toUtc.subtract(const Duration(days: 89));
      }

      final spanDays = toUtc.difference(fromUtc).inDays;
      final hourly = spanDays <= 2;
      final interval = hourly ? '1h' : '1d';

      var anySuccess = false;
      Object? firstError;

      final fetched = await Future.wait(
        _sensorParams.map((meta) async {
          try {
            final raw = await FarmApi.getTelemetryHistory(
              zoneId: widget.zoneId,
              parameterCode: meta.code,
              fromUtc: fromUtc,
              toUtc: toUtc,
              interval: interval,
            );
            anySuccess = true;
            final pts = <_ChartPoint>[];
            for (final item in raw) {
              final ts = DateTime.tryParse(
                '${item['bucketStartUtc'] ?? item['timestampUtc'] ?? item['timestamp'] ?? ''}',
              );
              final avgV = _toDouble(item['average'] ?? item['avg'] ?? item['value']);
              final minV = _toDouble(item['minimum'] ?? item['min'] ?? item['minValue']) ?? avgV;
              final maxV = _toDouble(item['maximum'] ?? item['max'] ?? item['maxValue']) ?? avgV;
              final cnt = (item['count'] as num?)?.toInt() ?? 1;
              if (ts == null || minV == null || maxV == null || avgV == null) {
                continue;
              }
              pts.add(
                _ChartPoint(
                  timestampUtc: ts.toUtc(),
                  min: minV,
                  avg: avgV,
                  max: maxV,
                  count: cnt > 0 ? cnt : 1,
                ),
              );
            }
            if (pts.isEmpty) return null;
            // Sắp xếp tăng dần theo thời gian để vẽ biểu đồ từ trái sang phải.
            pts.sort((a, b) => a.timestampUtc.compareTo(b.timestampUtc));
            var gMin = pts.first.min;
            var gMax = pts.first.max;
            double weightedSum = 0;
            int totalCount = 0;
            for (final p in pts) {
              if (p.min < gMin) gMin = p.min;
              if (p.max > gMax) gMax = p.max;
              weightedSum += p.avg * p.count;
              totalCount += p.count;
            }
            return _ParamSeries(
              meta: meta,
              points: pts,
              overallMin: gMin,
              overallMax: gMax,
              overallAvg: totalCount > 0 ? weightedSum / totalCount : pts.first.avg,
            );
          } catch (e) {
            firstError ??= e;
            return null;
          }
        }),
      );

      if (!mounted) return;
      if (!anySuccess && firstError != null) {
        setState(() {
          _error = userFacingError(firstError!);
          _loading = false;
        });
        return;
      }
      final list = fetched.whereType<_ParamSeries>().toList();
      setState(() {
        _fromUtc = fromUtc;
        _toUtc = toUtc;
        _hourly = hourly;
        _windowClipped = clipped;
        _series = list;
        _selectedCode =
            list.any((s) => s.meta.code == _selectedCode)
                ? _selectedCode
                : (list.isNotEmpty ? list.first.meta.code : null);
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = userFacingError(e);
        _loading = false;
      });
    }
  }

  static double? _toDouble(Object? v) {
    if (v is num) return v.toDouble();
    return double.tryParse('${v ?? ''}');
  }

  String _fmtValue(double v, _SensorParamMeta meta) {
    if (meta.decimals == 0) return '${v.round()}${meta.unit == '%' ? '%' : ' ${meta.unit}'}';
    final s = v.toStringAsFixed(meta.decimals);
    return meta.unit == '%' || meta.unit == '°C' ? '$s${meta.unit}' : '$s ${meta.unit}';
  }

  String _fmtAxisY(double v, _SensorParamMeta meta) {
    if (meta.code == 'LightIntensity' && v >= 1000) {
      return '${(v / 1000).toStringAsFixed(0)}k';
    }
    if (meta.decimals >= 1 && v != v.roundToDouble()) {
      return v.toStringAsFixed(1);
    }
    return '${v.round()}';
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return _buildSkeleton();
    }

    if (_error != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Container(
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: const Color(0xFFFECDD3)),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.error_outline_rounded, color: Color(0xFFDC2626), size: 32),
                const SizedBox(height: 8),
                Text(
                  _error!,
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontSize: 13, color: _muted, height: 1.4),
                ),
                const SizedBox(height: 14),
                FilledButton.icon(
                  onPressed: _load,
                  style: FilledButton.styleFrom(
                    backgroundColor: _primary,
                    minimumSize: const Size(120, 44),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                  icon: const Icon(Icons.refresh_rounded, size: 17),
                  label: const Text('Thử lại'),
                ),
              ],
            ),
          ),
        ),
      );
    }

    if (_series.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Container(
            padding: const EdgeInsets.all(22),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: _border),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 52,
                  height: 52,
                  decoration: BoxDecoration(
                    color: const Color(0xFFF1F5F9),
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: const Icon(Icons.show_chart_rounded, size: 28, color: Color(0xFF64748B)),
                ),
                const SizedBox(height: 12),
                Text(
                  _notStartedYet
                      ? 'Mùa vụ chưa bắt đầu'
                      : 'Chưa có dữ liệu cảm biến trong mùa vụ này',
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700, color: _ink),
                ),
                const SizedBox(height: 6),
                Text(
                  _notStartedYet
                      ? 'Biểu đồ diễn biến thông số cảm biến sẽ hiển thị sau khi mùa vụ được bắt đầu.'
                      : 'Biểu đồ diễn biến sẽ tự động hiển thị khi Sensor Node gửi số đo trong thời gian canh tác.',
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontSize: 12.5, color: _muted, height: 1.45),
                ),
              ],
            ),
          ),
        ),
      );
    }

    final active = _series.firstWhere(
      (s) => s.meta.code == _selectedCode,
      orElse: () => _series.first,
    );
    final fmtShort = DateFormat('dd/MM');
    final rangeBadge = (_fromUtc != null && _toUtc != null)
        ? '${fmtShort.format(_fromUtc!.toLocal())} – ${fmtShort.format(_toUtc!.toLocal())}'
        : 'Trong vụ';

    return RefreshIndicator(
      color: _primary,
      onRefresh: _load,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
        children: [
          // Thanh chọn nhanh thông số cảm biến
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                for (var i = 0; i < _series.length; i++) ...[
                  if (i > 0) const SizedBox(width: 8),
                  _paramChip(
                    _series[i],
                    selected: _series[i].meta.code == active.meta.code,
                    onTap: () => setState(() => _selectedCode = _series[i].meta.code),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 12),

          // Card biểu đồ diễn biến theo thời gian
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: _border),
              boxShadow: const [
                BoxShadow(color: Color(0x080F172A), blurRadius: 12, offset: Offset(0, 3)),
              ],
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: active.meta.color.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(13),
                      ),
                      child: Icon(active.meta.icon, color: active.meta.color, size: 22),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            active.meta.label,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontWeight: FontWeight.w800,
                              fontSize: 16,
                              color: _ink,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            '${active.points.length} mốc đo trong vụ',
                            style: const TextStyle(fontSize: 12, color: _muted),
                          ),
                        ],
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                      decoration: BoxDecoration(
                        color: const Color(0xFFECFDF5),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: const Color(0xFFA7F3D0)),
                      ),
                      child: Text(
                        rangeBadge,
                        style: const TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          color: _primary,
                          fontFeatures: [FontFeature.tabularFigures()],
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                // 3 KPI tóm tắt gọn: Thấp nhất / Trung bình / Cao nhất
                Row(
                  children: [
                    Expanded(
                      child: _kpiBox(
                        label: 'Thấp nhất',
                        value: _fmtValue(active.overallMin, active.meta),
                        tint: const Color(0xFFF8FAFC),
                        valueColor: const Color(0xFF334155),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: _kpiBox(
                        label: 'Trung bình vụ',
                        value: _fmtValue(active.overallAvg, active.meta),
                        tint: active.meta.color.withValues(alpha: 0.08),
                        borderColor: active.meta.color.withValues(alpha: 0.25),
                        valueColor: active.meta.color,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: _kpiBox(
                        label: 'Cao nhất',
                        value: _fmtValue(active.overallMax, active.meta),
                        tint: const Color(0xFFF8FAFC),
                        valueColor: _ink,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text(
                      'BIỂU ĐỒ DIỄN BIẾN THEO THỜI GIAN',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w800,
                        color: _muted,
                        letterSpacing: 0.5,
                      ),
                    ),
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          width: 14,
                          height: 2,
                          color: active.meta.color.withValues(alpha: 0.55),
                        ),
                        const SizedBox(width: 5),
                        const Text(
                          'Mức TB',
                          style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w600, color: _muted),
                        ),
                      ],
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                _buildLineChart(active),
                const SizedBox(height: 16),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                  decoration: BoxDecoration(
                    color: const Color(0xFFF8FAFC),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: _border),
                  ),
                  child: Row(
                    children: [
                      Icon(Icons.info_outline_rounded, size: 18, color: active.meta.color),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          'Chạm vào từng điểm trên biểu đồ để xem giá trị trung bình, thấp nhất và cao nhất trong ngày.${_windowClipped ? ' (Mùa vụ dài hơn 89 ngày: biểu đồ đang hiển thị 89 ngày gần nhất của vụ.)' : ''}',
                          style: const TextStyle(fontSize: 12, color: Color(0xFF475569), height: 1.35),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildLineChart(_ParamSeries series) {
    final pts = series.points;
    final spots = [
      for (var i = 0; i < pts.length; i++) FlSpot(i.toDouble(), pts[i].avg),
    ];
    final avgs = pts.map((p) => p.avg).toList();
    final rawMin = avgs.reduce((a, b) => a < b ? a : b);
    final rawMax = avgs.reduce((a, b) => a > b ? a : b);
    final pad = ((rawMax - rawMin) * 0.2).clamp(1.0, double.infinity);
    var minY = (rawMin - pad).floorToDouble();
    var maxY = (rawMax + pad).ceilToDouble();
    if (series.meta.unit == '%' && minY < 0) minY = 0;
    if (series.meta.unit == '%' && maxY > 100) maxY = 100;
    if (maxY <= minY) maxY = minY + 1;

    final labelInterval = pts.length > 6 ? (pts.length / 4).ceilToDouble() : 1.0;
    final xFmt = _hourly ? DateFormat('HH:mm') : DateFormat('dd/MM');
    final tipFmt = _hourly ? DateFormat('HH:mm dd/MM') : DateFormat('dd/MM/yyyy');

    return SizedBox(
      height: 220,
      child: RepaintBoundary(
        child: LineChart(
          LineChartData(
            extraLinesData: ExtraLinesData(
              horizontalLines: [
                HorizontalLine(
                  y: series.overallAvg,
                  color: series.meta.color.withValues(alpha: 0.45),
                  strokeWidth: 1.3,
                  dashArray: [5, 4],
                ),
              ],
            ),
            gridData: FlGridData(
              show: true,
              drawVerticalLine: false,
              horizontalInterval: (maxY - minY) / 4,
              getDrawingHorizontalLine: (_) => const FlLine(
                color: Color(0xFFF1F5F9),
                strokeWidth: 1,
              ),
            ),
            titlesData: FlTitlesData(
              leftTitles: AxisTitles(
                sideTitles: SideTitles(
                  showTitles: true,
                  reservedSize: 38,
                  interval: (maxY - minY) / 4,
                  getTitlesWidget: (v, _) => Text(
                    _fmtAxisY(v, series.meta),
                    style: const TextStyle(fontSize: 11, color: _muted),
                  ),
                ),
              ),
              bottomTitles: AxisTitles(
                sideTitles: SideTitles(
                  showTitles: true,
                  reservedSize: 24,
                  interval: labelInterval,
                  getTitlesWidget: (v, _) {
                    if (v != v.roundToDouble()) return const SizedBox.shrink();
                    final idx = v.toInt();
                    if (idx < 0 || idx >= pts.length) return const SizedBox.shrink();
                    return Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Text(
                        xFmt.format(pts[idx].timestampUtc.toLocal()),
                        style: const TextStyle(fontSize: 11, color: _muted),
                      ),
                    );
                  },
                ),
              ),
              rightTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
              topTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
            ),
            borderData: FlBorderData(show: false),
            minX: 0,
            maxX: pts.length > 1 ? (pts.length - 1).toDouble() : 1.0,
            minY: minY,
            maxY: maxY,
            lineTouchData: LineTouchData(
              handleBuiltInTouches: true,
              touchTooltipData: LineTouchTooltipData(
                getTooltipColor: (_) => const Color(0xFF0F172A),
                tooltipBorderRadius: BorderRadius.circular(10),
                getTooltipItems: (touchedSpots) => touchedSpots.map((spot) {
                  final idx = spot.x.round().clamp(0, pts.length - 1);
                  final p = pts[idx];
                  final dateStr = tipFmt.format(p.timestampUtc.toLocal());
                  return LineTooltipItem(
                    '$dateStr\nTB: ${_fmtValue(p.avg, series.meta)}\n${_fmtValue(p.min, series.meta)} – ${_fmtValue(p.max, series.meta)}',
                    const TextStyle(
                      color: Colors.white,
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      height: 1.35,
                    ),
                  );
                }).toList(),
              ),
            ),
            lineBarsData: [
              LineChartBarData(
                spots: spots,
                isCurved: true,
                curveSmoothness: 0.3,
                preventCurveOverShooting: true,
                color: series.meta.color,
                barWidth: 3,
                isStrokeCapRound: true,
                dotData: FlDotData(
                  show: pts.length <= 24,
                  getDotPainter: (_, _, _, _) => FlDotCirclePainter(
                    radius: 3.5,
                    color: series.meta.color,
                    strokeWidth: 1.5,
                    strokeColor: Colors.white,
                  ),
                ),
                belowBarData: BarAreaData(
                  show: true,
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      series.meta.color.withValues(alpha: 0.22),
                      series.meta.color.withValues(alpha: 0.02),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _kpiBox({
    required String label,
    required String value,
    required Color tint,
    required Color valueColor,
    Color? borderColor,
  }) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
    decoration: BoxDecoration(
      color: tint,
      borderRadius: BorderRadius.circular(12),
      border: Border.all(color: borderColor ?? _border),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(
            fontSize: 10.5,
            fontWeight: FontWeight.w600,
            color: _muted,
          ),
        ),
        const SizedBox(height: 3),
        Text(
          value,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: 13.5,
            fontWeight: FontWeight.w800,
            color: valueColor,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
      ],
    ),
  );

  Widget _paramChip(
    _ParamSeries s, {
    required bool selected,
    required VoidCallback onTap,
  }) {
    return Semantics(
      button: true,
      selected: selected,
      label: '${s.meta.label}, trung bình ${_fmtValue(s.overallAvg, s.meta)}',
      child: InkWell(
        borderRadius: BorderRadius.circular(999),
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          constraints: const BoxConstraints(minHeight: 42),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: BoxDecoration(
            color: selected ? s.meta.color : Colors.white,
            borderRadius: BorderRadius.circular(999),
            border: Border.all(color: selected ? s.meta.color : _border),
            boxShadow: selected
                ? [
                    BoxShadow(
                      color: s.meta.color.withValues(alpha: 0.22),
                      blurRadius: 8,
                      offset: const Offset(0, 2),
                    ),
                  ]
                : null,
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(s.meta.icon, size: 15, color: selected ? Colors.white : s.meta.color),
              const SizedBox(width: 6),
              Text(
                s.meta.label,
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                  color: selected ? Colors.white : const Color(0xFF334155),
                ),
              ),
              const SizedBox(width: 5),
              Text(
                _fmtValue(s.overallAvg, s.meta),
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w600,
                  color: selected ? Colors.white.withValues(alpha: 0.9) : _muted,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildSkeleton() {
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
      children: [
        Row(
          children: [
            for (var i = 0; i < 3; i++) ...[
              if (i > 0) const SizedBox(width: 8),
              Container(
                width: 96,
                height: 40,
                decoration: BoxDecoration(
                  color: const Color(0xFFE2E8F0),
                  borderRadius: BorderRadius.circular(999),
                ),
              ),
            ],
          ],
        ),
        const SizedBox(height: 12),
        Container(
          height: 320,
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: _border),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(width: 150, height: 18, decoration: BoxDecoration(color: const Color(0xFFE2E8F0), borderRadius: BorderRadius.circular(6))),
              const SizedBox(height: 16),
              Row(
                children: [
                  for (var i = 0; i < 3; i++) ...[
                    if (i > 0) const SizedBox(width: 8),
                    Expanded(
                      child: Container(
                        height: 52,
                        decoration: BoxDecoration(
                          color: const Color(0xFFF1F5F9),
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
              const SizedBox(height: 18),
              Expanded(
                child: Container(
                  decoration: BoxDecoration(
                    color: const Color(0xFFF8FAFC),
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
