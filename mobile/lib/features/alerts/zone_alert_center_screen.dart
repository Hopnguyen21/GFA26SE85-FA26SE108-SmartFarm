import '../../core/theme/app_theme.dart';
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../core/models/models.dart';
import '../../core/providers/farm_provider.dart';
import '../../core/services/api_service.dart';
import '../../core/widgets/auto_refresh.dart';
import '../../core/widgets/dispose_later.dart';
import '../../core/widgets/page_bar.dart';
import '../../core/widgets/state_views.dart';
import '../ai/ai_screen.dart';
import 'alert_rules_logic.dart';
import '../../core/utils/ai_text.dart';
import '../../core/utils/user_error.dart';
import '../../core/utils/haptics.dart';

const _ink = Color(0xFF0F172A);
const _muted = Color(0xFF64748B);
const _green = Color(0xFF047857);

String _err(Object e) => userFacingError(e);

/// Trung tâm cảnh báo của một Zone (như web): quy tắc cảnh báo an toàn (thêm/sửa/bật tắt/xóa) và nhật ký cảnh báo
/// (xác nhận, đóng kèm hành động đã làm, chẩn đoán AI). Dữ liệu thật từ backend; Farmer chỉ xem quy tắc.
class ZoneAlertCenterScreen extends StatefulWidget {
  final ZoneModel zone;
  const ZoneAlertCenterScreen({super.key, required this.zone});

  @override
  State<ZoneAlertCenterScreen> createState() => _ZoneAlertCenterScreenState();
}

class _ZoneAlertCenterScreenState extends State<ZoneAlertCenterScreen> {
  static const _historyPageSize = 5;
  final _historyAnchor = GlobalKey();
  int _historyPage = 0;
  bool _loading = true;
  String? _error;
  List<Map<String, dynamic>> _rules = [];
  List<Map<String, dynamic>> _alerts = [];
  String?
  _rulesNote; // lý do chưa có quy tắc (vd. Zone chưa có vụ đang canh tác)
  final Set<String> _busy = {};
  String _historyFilter = 'All'; // All | Open | Acknowledged | Resolved
  bool _liveExpanded = true;
  bool _historyExpanded = true;
  bool _livePolling = true;
  Timer? _pollTimer;
  // Thông số thực tế mà Node của Zone cung cấp từ GET /zones/{id}/telemetry/latest
  Map<String, double>? _nodeTelemetry;

  @override
  void initState() {
    super.initState();
    _load();
    _startPolling();
  }

  @override
  void dispose() {
    _pollTimer?.cancel();
    super.dispose();
  }

  void _startPolling() {
    _pollTimer?.cancel();
    if (!_livePolling) return;
    _pollTimer = Timer.periodic(const Duration(seconds: 10), (_) {
      if (!mounted || !_livePolling || _loading || _busy.isNotEmpty) return;
      if (!isAppOnScreen()) return;
      if (!(ModalRoute.isCurrentOf(context) ?? true)) return;
      _silentRefresh();
    });
  }

  Map<String, double>? _normalizeNodeTelemetry(Map<String, double>? raw) {
    if (raw == null) return null;
    final out = <String, double>{};
    for (final entry in raw.entries) {
      if (entry.key.startsWith('__')) continue;
      final canonical = canonicalParameter(entry.key) ?? entry.key;
      out[canonical] = entry.value;
    }
    return out;
  }

  Future<void> _silentRefresh() async {
    try {
      final zoneId = widget.zone.zoneId;
      final seq = _loadSeq;
      final alerts = await AlertApi.getZoneAlerts(zoneId);
      final rawTelemetry = await FarmApi.getLatestTelemetry(
        zoneId,
      ).catchError((_) => null);
      if (!mounted || seq != _loadSeq || _busy.isNotEmpty) return;
      setState(() {
        _replaceAlerts(alerts);
        if (rawTelemetry != null) {
          _nodeTelemetry = _normalizeNodeTelemetry(rawTelemetry);
        }
      });
    } catch (_) {
      // Bỏ qua lỗi mạng tạm thời trong lần tự động cập nhật nền.
    }
  }

  /// Tăng mỗi lần tải đầy đủ để lượt tự cập nhật nền cũ hơn không ghi đè.
  int _loadSeq = 0;

  Future<void> _load() async {
    if (!mounted) return;
    _loadSeq++;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final zoneId = widget.zone.zoneId;
      // Quy tắc theo giai đoạn của vụ đang canh tác: Zone chưa có vụ thì backend trả lỗi, vẫn xem được nhật ký.
      String? note;
      var rules = <Map<String, dynamic>>[];
      try {
        rules = await AlertApi.getRules(zoneId);
      } catch (e) {
        note = _err(e);
      }
      final alerts = await AlertApi.getZoneAlerts(zoneId);
      final rawTelemetry = await FarmApi.getLatestTelemetry(
        zoneId,
      ).catchError((_) => null);
      if (!mounted) return;
      setState(() {
        _rules = rules;
        _replaceAlerts(alerts);
        _rulesNote = note;
        if (rawTelemetry != null) {
          _nodeTelemetry = _normalizeNodeTelemetry(rawTelemetry);
        }
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = _err(e);
        _loading = false;
      });
    }
  }

  bool get _isOwner => context.read<FarmProvider>().currentRole == 'OWNER';
  bool get _canHandleAlerts =>
      context.read<FarmProvider>().currentRole != 'TECHNICIAN';

  String _normStatus(Object? raw) {
    final s = '${raw ?? ''}'.trim();
    return switch (s.toLowerCase()) {
      'open' => 'Open',
      'acknowledged' => 'Acknowledged',
      'resolved' => 'Resolved',
      _ => s,
    };
  }

  /// Zone mới nhất từ FarmProvider (số đo/ngưỡng cập nhật liên tục); không có thì dùng bản được truyền vào.
  ZoneModel _zoneFrom(FarmProvider p) =>
      p.allZones
          .where(
            (z) => z.zoneId.toLowerCase() == widget.zone.zoneId.toLowerCase(),
          )
          .firstOrNull ??
      widget.zone;

  Future<void> _guard(
    String key,
    Future<void> Function() job,
    String ok, {
    bool syncFarmAlerts = false,
    bool reloadOnError = false,
  }) async {
    if (!mounted || _busy.contains(key)) return;
    setState(() => _busy.add(key));
    try {
      await job();
      if (mounted) {
        showAppSnack(context, ok);
        if (syncFarmAlerts) {
          final fp = context.read<FarmProvider>();
          unawaited(fp.refreshAlerts());
          unawaited(fp.fetchNotifications());
        }
      }
      await _load();
    } catch (e) {
      if (mounted) showAppSnack(context, _err(e), error: true);
      if (reloadOnError && mounted) await _load();
    } finally {
      if (mounted) setState(() => _busy.remove(key));
    }
  }

  Future<void> _toggle(Map<String, dynamic> r, bool value) {
    AppHaptics.selection();
    final minVal = (r['minThreshold'] as num?)?.toDouble();
    final maxVal = (r['maxThreshold'] as num?)?.toDouble();
    final coolVal = (r['cooldownMinutes'] as num?)?.toInt() ?? 15;
    final triggerVal = (r['triggerAfterViolations'] as num?)?.toInt() ?? 2;
    final maxAttemptsVal = (r['maxActionAttempts'] as num?)?.toInt() ?? 3;
    if (minVal == null || maxVal == null) {
      showAppSnack(
        context,
        'Dữ liệu ngưỡng quy tắc không hợp lệ.',
        error: true,
      );
      return Future.value();
    }
    return _guard(
      'rule-${r['ruleId']}',
      () => _syncRuleAndRelays(
        r,
        target: value,
        updateRule: () => AlertApi.updateRule(
          widget.zone.zoneId,
          '${r['ruleId']}',
          parameterCode: '${r['parameterCode']}',
          minThreshold: minVal,
          maxThreshold: maxVal,
          severity: '${r['severity']}',
          cooldownMinutes: coolVal,
          isActive: value,
          triggerAfterViolations: triggerVal,
          maxActionAttempts: maxAttemptsVal,
        ),
      ),
      value ? 'Đã bật quy tắc.' : 'Đã tắt quy tắc.',
      reloadOnError: true,
    );
  }

  Future<void> _delete(Map<String, dynamic> r) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Xóa quy tắc?', style: TextStyle(fontSize: 16)),
        content: Text(
          'Quy tắc ${parameterLabel('${r['parameterCode']}')} (${severityLabel('${r['severity']}')}) sẽ không còn theo dõi Zone này.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Giữ lại'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: const Color(0xFFDC2626),
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Xóa'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    await _guard(
      'rule-${r['ruleId']}',
      () => _syncRuleAndRelays(
        r,
        target: null,
        updateRule: () =>
            AlertApi.archiveRule(widget.zone.zoneId, '${r['ruleId']}'),
      ),
      'Đã xóa quy tắc.',
      reloadOnError: true,
    );
  }

  Future<void> _syncRuleAndRelays(
    Map<String, dynamic> rule, {
    required bool? target,
    required Future<void> Function() updateRule,
  }) async {
    final zoneId = widget.zone.zoneId;
    final linked = _linkedRelayRules(
      rule,
      _rules,
      await AutomationApi.getAutoRules(zoneId),
    );
    final linkedIds = linked.map((relay) => relay['ruleId']).toSet();
    try {
      // Disable before deleting so a failed archive leaves no active relay rule.
      if (target != true) await _writeLinkedRelays(zoneId, linked, false);
      await updateRule();
      if (target != false) await _writeLinkedRelays(zoneId, linked, target);
    } catch (error) {
      try {
        final rules = await AlertApi.getRules(zoneId);
        final saved = rules
            .where((entry) => entry['ruleId'] == rule['ruleId'])
            .firstOrNull;
        final savedState = saved == null ? null : saved['isActive'] == true;
        final remaining = (await AutomationApi.getAutoRules(
          zoneId,
        )).where((relay) => linkedIds.contains(relay['ruleId']));
        await _writeLinkedRelays(zoneId, remaining, savedState);
        if (savedState == target) return;
      } catch (_) {
        throw Exception(
          '${_err(error)} Chưa xác nhận được trạng thái đồng bộ với rơ-le.',
        );
      }
      rethrow;
    } finally {
      if (linked.isNotEmpty && mounted) {
        unawaited(context.read<FarmProvider>().refreshSchedulesAndRules());
      }
    }
  }

  Future<void> _writeLinkedRelays(
    String zoneId,
    Iterable<Map<String, dynamic>> relays,
    bool? active,
  ) async {
    for (final relay in relays) {
      final id = '${relay['ruleId']}';
      if (active == null) {
        await AutomationApi.archiveAutoRule(zoneId, id);
      } else if (relay['isActive'] != active) {
        await AutomationApi.updateAutoRule(zoneId, id, {
          ...relay,
          'isActive': active,
        });
      }
    }
  }

  Future<void> _openEditor([Map<String, dynamic>? rule]) async {
    final zone = _zoneFrom(context.read<FarmProvider>());
    // true: đã lưu; chuỗi: đã lưu quy tắc nhưng tự động hóa bị lỗi.
    final saved = await showModalBottomSheet<Object>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (_) => _RuleEditor(zone: zone, rule: rule, existing: _rules),
    );
    if (saved == true || saved is String) {
      if (saved is String && mounted) {
        showAppSnack(context, saved, error: true);
      } else if (mounted) {
        showAppSnack(
          context,
          rule == null ? 'Đã thêm quy tắc cảnh báo.' : 'Đã lưu quy tắc.',
        );
      }
      await _load();
    }
  }

  Future<void> _ack(Map<String, dynamic> a) => _guard(
    'alert-${a['alertId']}',
    () => AlertApi.acknowledge(
      '${a['alertId']}',
      notes: 'Đã xác nhận từ ứng dụng di động',
    ),
    'Đã xác nhận cảnh báo.',
    syncFarmAlerts: true,
  );

  Future<void> _resolve(Map<String, dynamic> a) async {
    final c = TextEditingController();
    String? err;
    final action = await showDialog<String>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          title: const Text('Đóng cảnh báo', style: TextStyle(fontSize: 16)),
          content: TextField(
            key: const Key('resolve_action'),
            controller: c,
            maxLength: 500,
            maxLines: 3,
            decoration: InputDecoration(
              labelText: 'Hành động đã thực hiện *',
              hintText: 'VD: Đã bật quạt thông gió và kiểm tra lại cảm biến',
              errorText: err,
              border: const OutlineInputBorder(),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Hủy'),
            ),
            FilledButton(
              onPressed: () {
                final t = c.text.trim();
                if (t.isEmpty) {
                  setLocal(() => err = 'Bắt buộc ghi hành động đã làm.');
                  return;
                }
                Navigator.pop(ctx, t);
              },
              child: const Text('Đóng cảnh báo'),
            ),
          ],
        ),
      ),
    );
    disposeControllersLater([c]);
    if (!mounted || action == null) return;
    await _guard(
      'alert-${a['alertId']}',
      () => AlertApi.resolve('${a['alertId']}', actionTaken: action),
      'Đã đóng cảnh báo.',
      syncFarmAlerts: true,
    );
  }

  @override
  Widget build(BuildContext context) {
    final zone = _zoneFrom(context.watch<FarmProvider>());
    final open = _alerts
        .where((a) => _normStatus(a['status']) == 'Open')
        .length;
    final history = _filteredAlerts();
    return Scaffold(
      backgroundColor: AppColors.farmCanvas,
      appBar: AppBar(
        backgroundColor: AppColors.farmCanvas,
        foregroundColor: AppColors.ink,
        elevation: 0,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text(
              'Cảnh báo & Quy tắc',
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.bold,
                color: AppColors.ink,
              ),
            ),
            Text(
              zone.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w500,
                color: AppColors.ink,
              ),
            ),
          ],
        ),
        actions: [
          IconButton(
            tooltip: 'Tải lại',
            onPressed: _loading ? null : _load,
            icon: const Icon(Icons.refresh, color: AppColors.ink),
          ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      'Không tải được cảnh báo: $_error',
                      textAlign: TextAlign.center,
                      style: const TextStyle(color: Color(0xFFB91C1C)),
                    ),
                    const SizedBox(height: 8),
                    FilledButton(
                      onPressed: _load,
                      child: const Text('Thử lại'),
                    ),
                  ],
                ),
              ),
            )
          : RefreshIndicator(
              onRefresh: _load,
              child: ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 80),
                children: [
                  _summary(
                    zone,
                    open,
                    _alerts
                        .where(
                          (a) => _normStatus(a['status']) == 'Acknowledged',
                        )
                        .length,
                  ),
                  const SizedBox(height: 12),
                  _sensorGaugeGrid(zone),
                  const SizedBox(height: 14),
                  _rulesCard(zone),
                  if (open > 0) ...[
                    const SizedBox(height: 16),
                    _liveOpenAlertsSection(
                      _alerts
                          .where((a) => _normStatus(a['status']) == 'Open')
                          .toList(),
                    ),
                  ],
                  const SizedBox(height: 18),
                  Row(
                    key: _historyAnchor,
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Expanded(
                        child: Text(
                          'Nhật ký sự cố & cảnh báo (${_alerts.length})',
                          key: const Key('alert_log_title'),
                          style: const TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w800,
                            color: _ink,
                          ),
                        ),
                      ),
                      TextButton.icon(
                        style: TextButton.styleFrom(
                          visualDensity: VisualDensity.compact,
                          foregroundColor: _muted,
                        ),
                        onPressed: () => setState(
                          () => _historyExpanded = !_historyExpanded,
                        ),
                        icon: Icon(
                          _historyExpanded
                              ? Icons.expand_less
                              : Icons.expand_more,
                          size: 16,
                        ),
                        label: Text(
                          _historyExpanded ? 'Thu gọn' : 'Xem nhật ký',
                          style: const TextStyle(fontSize: 11.5),
                        ),
                      ),
                    ],
                  ),
                  if (_historyExpanded) ...[
                    if (_alerts.isNotEmpty) ...[
                      const SizedBox(height: 6),
                      _historyFilterBar(),
                    ],
                    const SizedBox(height: 8),
                    if (_alerts.isEmpty)
                      const Padding(
                        padding: EdgeInsets.symmetric(vertical: 12),
                        child: Text(
                          'Zone chưa có cảnh báo nào.',
                          style: TextStyle(fontSize: 12, color: _muted),
                        ),
                      )
                    else if (history.isEmpty)
                      const Padding(
                        padding: EdgeInsets.symmetric(vertical: 12),
                        child: Text(
                          'Không có cảnh báo nào khớp bộ lọc trạng thái hiện tại.',
                          style: TextStyle(fontSize: 12, color: _muted),
                        ),
                      )
                    else ...[
                      for (final a in pageSlice(
                        history,
                        _historyPage,
                        _historyPageSize,
                      ))
                        _alertCard(a),
                      PageBar(
                        page: _historyPage,
                        total: history.length,
                        size: _historyPageSize,
                        onPage: _goToHistoryPage,
                      ),
                    ],
                  ],
                  const SizedBox(height: 14),
                  _liveTelemetryFooter(),
                ],
              ),
            ),
    );
  }

  void _replaceAlerts(List<Map<String, dynamic>> alerts) {
    _alerts = sortNewestFirst(alerts, (a) => parseTime(a['createdAtUtc']));
    _historyPage = clampPage(
      _historyPage,
      _filteredAlerts().length,
      _historyPageSize,
    );
  }

  void _goToHistoryPage(int page) {
    setState(() => _historyPage = page);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final anchor = _historyAnchor.currentContext;
      if (mounted && anchor != null) Scrollable.ensureVisible(anchor);
    });
  }

  List<Map<String, dynamic>> _filteredAlerts() {
    if (_historyFilter == 'All') return _alerts;
    return _alerts
        .where((a) => _normStatus(a['status']) == _historyFilter)
        .toList();
  }

  Widget _historyFilterBar() {
    final openCount = _alerts
        .where((a) => _normStatus(a['status']) == 'Open')
        .length;
    final ackCount = _alerts
        .where((a) => _normStatus(a['status']) == 'Acknowledged')
        .length;
    final resCount = _alerts
        .where((a) => _normStatus(a['status']) == 'Resolved')
        .length;
    final items = [
      ('All', 'Tất cả (${_alerts.length})'),
      ('Open', 'Đang mở ($openCount)'),
      ('Acknowledged', 'Đã xác nhận ($ackCount)'),
      ('Resolved', 'Đã xử lý ($resCount)'),
    ];
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          for (final (code, label) in items)
            Padding(
              padding: const EdgeInsets.only(right: 6),
              child: ChoiceChip(
                key: Key('alert_filter_$code'),
                label: Text(
                  label,
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: _historyFilter == code ? Colors.white : _ink,
                  ),
                ),
                selected: _historyFilter == code,
                selectedColor: _green,
                checkmarkColor: Colors.white,
                backgroundColor: Colors.white,
                side: BorderSide(
                  color: _historyFilter == code
                      ? _green
                      : const Color(0xFFE2E8F0),
                ),
                visualDensity: VisualDensity.compact,
                onSelected: (_) => setState(() {
                  _historyFilter = code;
                  _historyPage = 0;
                }),
              ),
            ),
        ],
      ),
    );
  }

  String _shortMetricLabel(String code) =>
      switch (canonicalParameter(code) ?? code) {
        'Temperature' => 'Nhiệt độ',
        'AirHumidity' => 'Độ ẩm KK',
        'SoilMoisture' => 'Độ ẩm đất',
        'LightIntensity' => 'Ánh sáng',
        'Ph' => 'pH đất',
        'Ec' => 'Độ dẫn điện EC',
        _ => parameterLabel(code),
      };

  Widget _sensorGaugeGrid(ZoneModel zone) {
    final List<({String code, String label, String unit, double value})>
    metrics;
    if (_nodeTelemetry != null) {
      // Hiển thị CHÍNH XÁC các thông số mà Node của Zone đang gửi lên (bao gồm cả pH, EC nếu có).
      const preferredOrder = [
        'Temperature',
        'AirHumidity',
        'SoilMoisture',
        'LightIntensity',
        'Ph',
        'Ec',
      ];
      final keys = _nodeTelemetry!.keys.toList()
        ..sort((a, b) {
          final ia = preferredOrder.indexOf(a);
          final ib = preferredOrder.indexOf(b);
          if (ia != -1 && ib != -1) return ia.compareTo(ib);
          if (ia != -1) return -1;
          if (ib != -1) return 1;
          return a.compareTo(b);
        });
      metrics = [
        for (final k in keys)
          (
            code: k,
            label: _shortMetricLabel(k),
            unit: parameterUnit(k),
            value: _nodeTelemetry![k]!,
          ),
      ];
    } else {
      // Fallback theo các cảm biến còn hiệu lực trên ZoneModel khi chưa gọi được API latest.
      final fallback = [
        (
          code: 'Temperature',
          label: 'Nhiệt độ',
          unit: '°C',
          value: zone.isFresh('Temperature')
              ? zone.currentTemp.toDouble()
              : null,
        ),
        (
          code: 'AirHumidity',
          label: 'Độ ẩm KK',
          unit: '%',
          value: zone.isFresh('AirHumidity')
              ? zone.currentHumidity.toDouble()
              : null,
        ),
        (
          code: 'SoilMoisture',
          label: 'Độ ẩm đất',
          unit: '%',
          value: zone.isFresh('SoilMoisture')
              ? zone.currentSoilMoisture.toDouble()
              : null,
        ),
        (
          code: 'LightIntensity',
          label: 'Ánh sáng',
          unit: 'lux',
          value: zone.isFresh('LightIntensity')
              ? zone.currentLux.toDouble()
              : null,
        ),
      ];
      metrics = [
        for (final m in fallback)
          if (m.value != null)
            (code: m.code, label: m.label, unit: m.unit, value: m.value!),
      ];
    }

    if (metrics.isEmpty) return const SizedBox.shrink();

    String fmt(double v, String code) {
      if (code == 'LightIntensity') {
        return v >= 1000
            ? '${(v / 1000).toStringAsFixed(1)}k'
            : v.toStringAsFixed(0);
      }
      if (code == 'Ph' || code == 'Ec') {
        return v == v.roundToDouble() ? '${v.toInt()}' : v.toStringAsFixed(2);
      }
      return v == v.roundToDouble() ? '${v.toInt()}' : v.toStringAsFixed(1);
    }

    Widget buildGaugeCard(
      ({String code, String label, String unit, double value}) m,
    ) {
      final val = m.value;
      final applicableRules = _rules.where(
        (rule) =>
            rule['isActive'] == true &&
            canonicalParameter('${rule['parameterCode']}') == m.code &&
            rule['minThreshold'] is num &&
            rule['maxThreshold'] is num,
      );
      final violatingRule = applicableRules
          .where(
            (rule) =>
                val < (rule['minThreshold'] as num) ||
                val > (rule['maxThreshold'] as num),
          )
          .firstOrNull;
      final bad = violatingRule != null;
      return Container(
        key: Key('sensor_gauge_${m.code}'),
        constraints: const BoxConstraints(minHeight: 88),
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 9),
        decoration: BoxDecoration(
          color: bad ? const Color(0xFFFFF1F2) : Colors.white,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: bad ? const Color(0xFFFDA4AF) : const Color(0xFFE2E8F0),
            width: bad ? 1.4 : 1,
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(
                  child: Text(
                    m.label,
                    style: const TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      color: _muted,
                    ),
                  ),
                ),
                const SizedBox(width: 4),
                Icon(
                  parameterIcon(m.code),
                  size: 15,
                  color: bad ? const Color(0xFFDC2626) : parameterColor(m.code),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              '${fmt(val, m.code)}${m.unit.isEmpty ? '' : ' ${m.unit}'}',
              style: TextStyle(
                fontSize: 15.5,
                fontWeight: FontWeight.w800,
                color: bad ? const Color(0xFFBE123C) : _ink,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
            const SizedBox(height: 4),
            Text(
              bad
                  ? 'Vượt ngưỡng ${_trimNum((violatingRule['minThreshold'] as num?) ?? 0)}–${_trimNum((violatingRule['maxThreshold'] as num?) ?? 0)}${m.unit}'
                  : applicableRules.isEmpty
                  ? 'Chưa có ngưỡng'
                  : '✓ Trong ngưỡng',
              style: TextStyle(
                fontSize: 10.5,
                fontWeight: FontWeight.w700,
                color: bad
                    ? const Color(0xFFBE123C)
                    : applicableRules.isEmpty
                    ? _muted
                    : const Color(0xFF047857),
              ),
            ),
          ],
        ),
      );
    }

    // Bố cục linh hoạt theo đúng số thông số Node gửi: chẵn -> 2 cột đều; lẻ (1/3/5) -> thẻ cuối dàn full chiều rộng, không để khoảng trống.
    return LayoutBuilder(
      key: const Key('live_sensor_gauges'),
      builder: (context, constraints) {
        const spacing = 8.0;
        final fullW = constraints.maxWidth;
        final halfW = (fullW - spacing) / 2;
        final isOdd = metrics.length.isOdd;
        return Wrap(
          spacing: spacing,
          runSpacing: spacing,
          children: [
            for (var i = 0; i < metrics.length; i++)
              SizedBox(
                width: (isOdd && i == metrics.length - 1) ? fullW : halfW,
                child: buildGaugeCard(metrics[i]),
              ),
          ],
        );
      },
    );
  }

  Widget _liveOpenAlertsSection(List<Map<String, dynamic>> openAlerts) {
    return Column(
      key: const Key('live_alerts_section'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Expanded(
              child: Row(
                children: [
                  const Icon(
                    Icons.notifications_active_outlined,
                    size: 16,
                    color: Color(0xFFBE123C),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      'Cảnh báo đang mở (${openAlerts.length})',
                      style: const TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w800,
                        color: Color(0xFFBE123C),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            TextButton.icon(
              style: TextButton.styleFrom(
                visualDensity: VisualDensity.compact,
                foregroundColor: _muted,
              ),
              onPressed: () => setState(() => _liveExpanded = !_liveExpanded),
              icon: Icon(
                _liveExpanded ? Icons.expand_less : Icons.expand_more,
                size: 16,
              ),
              label: Text(
                _liveExpanded ? 'Thu gọn' : 'Mở rộng',
                style: const TextStyle(fontSize: 11.5),
              ),
            ),
          ],
        ),
        if (_liveExpanded) ...[
          const SizedBox(height: 6),
          for (final a in openAlerts) _liveAlertBannerCard(a),
        ],
      ],
    );
  }

  Widget _liveAlertBannerCard(Map<String, dynamic> a) {
    final id = '${a['alertId']}';
    final sev = '${a['severity']}';
    final isCrit = sev.toLowerCase() == 'critical';
    final isInfo = sev.toLowerCase() == 'info';
    final code = '${a['parameterCode']}';
    final unit = '${a['unit'] ?? parameterUnit(code)}';
    String n(Object? v) => v is num
        ? (v == v.roundToDouble() ? '${v.toInt()}' : v.toStringAsFixed(1))
        : '—';
    final busy = _busy.contains('alert-$id');
    return Container(
      key: Key('live_alert_$id'),
      margin: const EdgeInsets.only(bottom: 8),
      decoration: BoxDecoration(
        color: isCrit
            ? const Color(0xFFFFF1F2)
            : isInfo
            ? const Color(0xFFF0F9FF)
            : const Color(0xFFFFFBEB),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: isCrit
              ? const Color(0xFFFDA4AF)
              : isInfo
              ? const Color(0xFF7DD3FC)
              : const Color(0xFFFCD34D),
          width: 1.4,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              width: 4,
              color: isCrit
                  ? const Color(0xFFE11D48)
                  : isInfo
                  ? const Color(0xFF0284C7)
                  : const Color(0xFFF59E0B),
            ),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.all(11),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        _badge(
                          severityCode(sev),
                          isCrit
                              ? const Color(0xFFDC2626)
                              : isInfo
                              ? const Color(0xFF0284C7)
                              : const Color(0xFFD97706),
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            parameterLabel(code),
                            style: const TextStyle(
                              fontWeight: FontWeight.w800,
                              fontSize: 12.5,
                              color: _ink,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    if (isCrit &&
                        '${a['title'] ?? ''}'.startsWith('Cảm biến bất thường'))
                      Text(
                        '${a['title']}',
                        style: const TextStyle(
                          fontWeight: FontWeight.w700,
                          color: Color(0xFF9F1239),
                        ),
                      ),
                    Text(
                      'Lúc ghi nhận: ${n(a['observedValue'])} $unit, ngoài dải [${n(a['minThreshold'])} – ${n(a['maxThreshold'])} $unit]',
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                        color: isCrit
                            ? const Color(0xFF9F1239)
                            : isInfo
                            ? const Color(0xFF0369A1)
                            : const Color(0xFF92400E),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      children: [
                        if (_isOwner)
                          OutlinedButton.icon(
                            style: OutlinedButton.styleFrom(
                              backgroundColor: Colors.white,
                              minimumSize: const Size(0, 34),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                              ),
                            ),
                            onPressed: () => Navigator.push(
                              context,
                              MaterialPageRoute(
                                builder: (_) => AiAssistantScreen(
                                  initialZoneId: widget.zone.zoneId,
                                ),
                              ),
                            ),
                            icon: const Icon(
                              Icons.smart_toy_outlined,
                              size: 14,
                              color: _green,
                            ),
                            label: const Text(
                              'AI Tư vấn',
                              style: TextStyle(fontSize: 11.5),
                            ),
                          ),
                        if (_canHandleAlerts)
                          FilledButton.icon(
                            key: Key('live_ack_$id'),
                            style: FilledButton.styleFrom(
                              backgroundColor: const Color(0xFF0F172A),
                              minimumSize: const Size(0, 34),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                              ),
                            ),
                            onPressed: busy ? null : () => _ack(a),
                            icon: const Icon(
                              Icons.check_circle_outline,
                              size: 14,
                            ),
                            label: const Text(
                              'Xác nhận nhanh',
                              style: TextStyle(fontSize: 11.5),
                            ),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _liveTelemetryFooter() => Container(
    key: const Key('telemetry_live_footer'),
    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
    decoration: BoxDecoration(
      color: const Color(0xFF0F172A),
      borderRadius: BorderRadius.circular(12),
    ),
    child: Row(
      children: [
        Container(
          width: 8,
          height: 8,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: _livePolling
                ? const Color(0xFF34D399)
                : const Color(0xFF64748B),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            _livePolling
                ? 'Dữ liệu cảm biến Node thực: ĐANG CẬP NHẬT (10s)'
                : 'Dữ liệu cảm biến Node thực: TẠM DỪNG',
            style: const TextStyle(
              color: Colors.white,
              fontSize: 11,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
        OutlinedButton.icon(
          style: OutlinedButton.styleFrom(
            foregroundColor: Colors.white,
            side: const BorderSide(color: Color(0xFF334155)),
            visualDensity: VisualDensity.compact,
            padding: const EdgeInsets.symmetric(horizontal: 8),
          ),
          onPressed: () {
            setState(() => _livePolling = !_livePolling);
            _startPolling();
          },
          icon: Icon(
            _livePolling ? Icons.pause : Icons.play_arrow,
            size: 14,
            color: _livePolling
                ? const Color(0xFFFBBF24)
                : const Color(0xFF34D399),
          ),
          label: Text(
            _livePolling ? 'Tạm dừng' : 'Đọc dữ liệu',
            style: const TextStyle(fontSize: 11),
          ),
        ),
      ],
    ),
  );

  Widget _summary(ZoneModel zone, int open, int acknowledged) {
    final hasCrop =
        zone.currentCrop.isNotEmpty && !zone.currentCrop.startsWith('Chưa gán');
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [Color(0xFF047857), Color(0xFF0B6F3C)],
        ),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        children: [
          const Icon(Icons.shield_outlined, color: Colors.white, size: 26),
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
                    const Text(
                      'TRUNG TÂM CẢNH BÁO NÔNG NGHIỆP',
                      style: TextStyle(
                        color: Color(0xFFD1FAE5),
                        fontWeight: FontWeight.w800,
                        fontSize: 10.5,
                        letterSpacing: 0.4,
                      ),
                    ),
                    if (hasCrop)
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 1,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: 0.2),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          zone.currentCrop,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 10,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 3),
                Text(
                  open > 0
                      ? '$open cảnh báo đang mở cần xử lý'
                      : acknowledged > 0
                      ? '$acknowledged cảnh báo đã xác nhận, chưa xử lý xong'
                      : !_rules.any((rule) => rule['isActive'] != false)
                      ? 'Chưa có quy tắc đang bật để đánh giá'
                      : 'Không có cảnh báo đang mở',
                  key: const Key('alert_summary'),
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w800,
                    fontSize: 14,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _rulesCard(ZoneModel zone) {
    final canEdit = _isOwner;
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: double.infinity,
            color: _green,
            padding: const EdgeInsets.fromLTRB(14, 10, 8, 10),
            child: Row(
              children: [
                const Icon(Icons.settings, color: Colors.white, size: 16),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    _rulesNote == null
                        ? 'Cấu hình Quy tắc Cảnh báo An toàn Zone (${_rules.length} luật phù hợp)'
                        : 'Quy tắc cảnh báo của Zone',
                    style: const TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.bold,
                      fontSize: 13,
                    ),
                  ),
                ),
                if (canEdit)
                  TextButton.icon(
                    key: const Key('add_rule'),
                    style: TextButton.styleFrom(foregroundColor: Colors.white),
                    onPressed: _rulesNote != null ? null : () => _openEditor(),
                    icon: const Icon(Icons.add, size: 16),
                    label: const Text(
                      'Thêm quy tắc mới',
                      style: TextStyle(fontSize: 12),
                    ),
                  ),
              ],
            ),
          ),
          if (_rulesNote != null)
            Padding(
              padding: const EdgeInsets.all(14),
              child: Text(
                'Chưa đọc được quy tắc: $_rulesNote (quy tắc gắn với giai đoạn của vụ đang canh tác).',
                key: const Key('rules_note'),
                style: const TextStyle(fontSize: 12, color: Color(0xFFB45309)),
              ),
            )
          else if (_rules.isEmpty)
            Padding(
              padding: const EdgeInsets.all(14),
              child: Text(
                canEdit
                    ? 'Chưa có luật cảnh báo nào được cấu hình cho Zone (theo giai đoạn hiện tại). Bấm "Thêm quy tắc mới" để thiết lập ngưỡng an toàn!'
                    : 'Chưa có quy tắc nào cho giai đoạn hiện tại.',
                key: const Key('rules_empty'),
                style: const TextStyle(fontSize: 12, color: _muted),
              ),
            )
          else
            for (final r in _rules) _ruleRow(r, zone, canEdit),
        ],
      ),
    );
  }

  Widget _ruleRow(Map<String, dynamic> r, ZoneModel zone, bool canEdit) {
    final code = '${r['parameterCode']}';
    final min = (r['minThreshold'] as num?)?.toDouble() ?? 0.0;
    final max = (r['maxThreshold'] as num?)?.toDouble() ?? 0.0;
    final active = r['isActive'] == true;
    final system = r['isSystemGenerated'] == true;
    final sev = '${r['severity']}';
    final canonical = canonicalParameter(code) ?? code;
    final current = _nodeTelemetry != null
        ? _nodeTelemetry![canonical]
        : currentValueOf(
            code,
            telemetryFresh: zone.isFresh(canonical),
            temp: zone.currentTemp.toDouble(),
            soil: zone.currentSoilMoisture.toDouble(),
            humidity: zone.currentHumidity.toDouble(),
            lux: zone.currentLux.toDouble(),
          );
    final bad = isViolating(
      ruleActive: active,
      current: current,
      min: min,
      max: max,
    );
    final unit = parameterUnit(code);
    String n(double v) =>
        v == v.roundToDouble() ? '${v.toInt()}' : v.toStringAsFixed(1);
    final busy = _busy.contains('rule-${r['ruleId']}');
    return Container(
      key: Key('rule_${r['ruleId']}'),
      decoration: BoxDecoration(
        color: !active
            ? const Color(0xFFF8FAFC)
            : bad
            ? const Color(0xFFFFF1F2)
            : Colors.white,
        border: const Border(top: BorderSide(color: Color(0xFFF1F5F9))),
      ),
      padding: const EdgeInsets.fromLTRB(10, 10, 6, 10),
      child: Opacity(
        opacity: active ? 1 : 0.55,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Tooltip(
              message: active ? 'Đang bật' : 'Đang tắt',
              child: Switch(
                value: active,
                onChanged: canEdit && !system && !busy
                    ? (v) => _toggle(r, v)
                    : null,
              ),
            ),
            Container(
              margin: const EdgeInsets.only(right: 8, top: 2),
              padding: const EdgeInsets.all(6),
              decoration: BoxDecoration(
                color: parameterColor(code).withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(
                  color: parameterColor(code).withValues(alpha: 0.35),
                ),
              ),
              child: Icon(
                parameterIcon(code),
                size: 16,
                color: parameterColor(code),
              ),
            ),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    spacing: 6,
                    runSpacing: 2,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(
                        parameterLabel(code),
                        style: const TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 13,
                          color: _ink,
                        ),
                      ),
                      _badge(
                        severityCode(sev),
                        sev.toLowerCase() == 'critical'
                            ? const Color(0xFFDC2626)
                            : sev.toLowerCase() == 'info'
                            ? const Color(0xFF2563EB)
                            : const Color(0xFFD97706),
                      ),
                      if (system) _badge('Hệ thống', _muted),
                      if (bad)
                        _badge(
                          '⚡ ĐANG VI PHẠM',
                          const Color(0xFFDC2626),
                          solid: true,
                        ),
                    ],
                  ),
                  const SizedBox(height: 3),
                  Text(
                    'Tham số: ${parameterLabel(code)}',
                    style: const TextStyle(
                      fontSize: 11.5,
                      color: Color(0xFF475569),
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    'Dải an toàn: [${n(min)} – ${n(max)}] $unit',
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: Color(0xFF0F172A),
                    ),
                  ),
                  const SizedBox(height: 4),
                  Wrap(
                    spacing: 6,
                    runSpacing: 4,
                    children: [
                      _metaTag('Chờ ${r['cooldownMinutes']}p'),
                      _metaTag('≥${r['triggerAfterViolations'] ?? 2} lần'),
                      _metaTag('Tối đa ${r['maxActionAttempts'] ?? 3}'),
                    ],
                  ),
                  if (system)
                    const Padding(
                      padding: EdgeInsets.only(top: 4),
                      child: Text(
                        'Quy tắc do hệ thống quản lý. Xem ngưỡng trong hồ sơ canh tác của Zone.',
                        style: TextStyle(
                          fontSize: 11.5,
                          color: Color(0xFF475569),
                        ),
                      ),
                    ),
                  if (current != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Text(
                        'Thực tế: ${n(current)} $unit',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.bold,
                          color: bad
                              ? const Color(0xFFDC2626)
                              : const Color(0xFF047857),
                        ),
                      ),
                    ),
                ],
              ),
            ),
            if (canEdit && !system)
              IconButton(
                tooltip: 'Sửa luật',
                visualDensity: VisualDensity.compact,
                onPressed: busy ? null : () => _openEditor(r),
                icon: const Icon(
                  Icons.edit_outlined,
                  size: 18,
                  color: Color(0xFF475569),
                ),
              ),
            if (canEdit)
              IconButton(
                tooltip: 'Xóa luật',
                onPressed: busy ? null : () => _delete(r),
                icon: const Icon(
                  Icons.delete_outline,
                  size: 18,
                  color: Color(0xFFDC2626),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _badge(String t, Color c, {bool solid = false}) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1.5),
    decoration: BoxDecoration(
      color: solid ? c : c.withValues(alpha: 0.1),
      borderRadius: BorderRadius.circular(5),
    ),
    child: Text(
      t,
      style: TextStyle(
        fontSize: 10,
        fontWeight: FontWeight.bold,
        color: solid ? Colors.white : c,
      ),
    ),
  );

  Widget _metaTag(String text) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
    decoration: BoxDecoration(
      color: const Color(0xFFF1F5F9),
      borderRadius: BorderRadius.circular(5),
      border: Border.all(color: const Color(0xFFE2E8F0)),
    ),
    child: Text(
      text,
      style: const TextStyle(
        fontSize: 10.5,
        fontWeight: FontWeight.w600,
        color: Color(0xFF475569),
      ),
    ),
  );

  Widget _alertCard(Map<String, dynamic> a) {
    final status = _normStatus(a['status']);
    final sev = '${a['severity']}';
    final code = '${a['parameterCode']}';
    final unit = '${a['unit'] ?? parameterUnit(code)}';
    String n(Object? v) => v is num
        ? (v == v.roundToDouble() ? '${v.toInt()}' : v.toStringAsFixed(1))
        : '—';
    final created = DateTime.tryParse('${a['createdAtUtc']}')?.toLocal();
    String two(int v) => v.toString().padLeft(2, '0');
    final when = created == null
        ? '—'
        : '${two(created.day)}/${two(created.month)}/${created.year} ${two(created.hour)}:${two(created.minute)}';
    final id = '${a['alertId']}';
    final busy = _busy.contains('alert-$id');
    final statusColor = switch (status) {
      'Open' => const Color(0xFFDC2626),
      'Acknowledged' => const Color(0xFFD97706),
      _ => const Color(0xFF047857),
    };
    final history =
        (a['history'] as List?)?.whereType<Map>().toList() ?? const [];
    final topAction = cleanTechnicalIds('${a['actionTaken'] ?? ''}');
    final lastAction =
        history
            .where((h) => '${h['eventType']}'.toLowerCase() == 'resolved')
            .map((h) => cleanTechnicalIds('${h['actionTaken'] ?? ''}'))
            .where((t) => t.isNotEmpty)
            .firstOrNull ??
        (topAction.isNotEmpty ? topAction : null);
    final cleanTitle = cleanTechnicalIds('${a['title'] ?? ''}');
    final isCrit = sev.toLowerCase() == 'critical';
    final isInfo = sev.toLowerCase() == 'info';
    return Container(
      key: Key('alert_$id'),
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 6,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              _badge(alertStatusLabels[status] ?? status, statusColor),
              _badge(
                severityLabel(sev),
                isCrit
                    ? const Color(0xFFDC2626)
                    : isInfo
                    ? const Color(0xFF0284C7)
                    : const Color(0xFFD97706),
              ),
              Text(when, style: const TextStyle(fontSize: 11, color: _muted)),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            cleanTitle.isNotEmpty
                ? cleanTitle
                : 'Cảnh báo ${parameterLabel(code)}',
            style: const TextStyle(
              fontWeight: FontWeight.bold,
              fontSize: 13,
              color: _ink,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            'Giá trị vi phạm: ${n(a['observedValue'])} $unit · ngưỡng ${n(a['minThreshold'])}–${n(a['maxThreshold'])} $unit',
            style: const TextStyle(fontSize: 11, color: _muted),
          ),
          if (lastAction != null)
            Padding(
              padding: const EdgeInsets.only(top: 3),
              child: Text(
                'Đã xử lý: $lastAction',
                style: const TextStyle(fontSize: 11, color: Color(0xFF047857)),
              ),
            ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              if (_isOwner)
                OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(0, 40),
                  ),
                  onPressed: () => Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) =>
                          AiAssistantScreen(initialZoneId: widget.zone.zoneId),
                    ),
                  ),
                  icon: const Icon(
                    Icons.smart_toy_outlined,
                    size: 16,
                    color: _green,
                  ),
                  label: const Text(
                    'Chẩn đoán AI',
                    style: TextStyle(fontSize: 12),
                  ),
                ),
              if (_canHandleAlerts && status == 'Open')
                FilledButton.icon(
                  key: Key('ack_$id'),
                  style: FilledButton.styleFrom(minimumSize: const Size(0, 40)),
                  onPressed: busy ? null : () => _ack(a),
                  icon: const Icon(Icons.check_circle_outline, size: 16),
                  label: const Text('Xác nhận', style: TextStyle(fontSize: 12)),
                ),
              if (_canHandleAlerts && status != 'Resolved')
                FilledButton.tonalIcon(
                  key: Key('resolve_$id'),
                  style: FilledButton.styleFrom(minimumSize: const Size(0, 40)),
                  onPressed: busy ? null : () => _resolve(a),
                  icon: const Icon(Icons.task_alt, size: 16),
                  label: const Text(
                    'Đóng cảnh báo',
                    style: TextStyle(fontSize: 12),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Biểu mẫu thêm/sửa quy tắc: tham số lấy từ ngưỡng của giai đoạn hiện tại (backend chỉ nhận tham số có trong giai đoạn).
/// 18.0 → "18", 18.5 → "18.5".
String _trimNum(num v) => v == v.roundToDouble() ? '${v.toInt()}' : '$v';

final _alertLinkSuffix = RegExp(r' \[alert:[^\]]+\]$');

String _withoutAlertLink(String name) =>
    name.replaceFirst(_alertLinkSuffix, '');

String _linkedRelayName(String name, String direction, String alertId) {
  final suffix = ' $direction [alert:$alertId]';
  final maxLength = 200 - suffix.length;
  return '${name.length > maxLength ? name.substring(0, maxLength) : name}$suffix';
}

List<Map<String, dynamic>> _linkedRelayRules(
  Map<String, dynamic> alert,
  List<Map<String, dynamic>> alerts,
  List<Map<String, dynamic>> relays,
) {
  final marker = ' [alert:${alert['ruleId']}]';
  final parameter = canonicalParameter('${alert['parameterCode']}');
  final sameParameter = relays.where(
    (relay) => canonicalParameter('${relay['parameterCode']}') == parameter,
  );
  final linked = sameParameter
      .where((relay) => '${relay['name']}'.endsWith(marker))
      .toList();
  if (linked.map((relay) => relay['operator']).toSet().length !=
      linked.length) {
    throw StateError(
      'Có nhiều luật relay cùng chiều cho quy tắc cảnh báo này.',
    );
  }
  if (linked.length == 2) return linked;

  final legacyCandidates = sameParameter.where((relay) {
    final name = '${relay['name']}';
    return name.endsWith(' (vượt MAX)') || name.endsWith(' (dưới MIN)');
  }).toList();
  final legacy = legacyCandidates.where((relay) {
    final name = '${relay['name']}';
    return switch (relay['operator']) {
      'GreaterThan' =>
        name.endsWith(' (vượt MAX)') &&
            relay['threshold'] == alert['maxThreshold'],
      'LessThan' =>
        name.endsWith(' (dưới MIN)') &&
            relay['threshold'] == alert['minThreshold'],
      _ => false,
    };
  }).toList();
  if (legacyCandidates.isEmpty) return linked;
  final sameMetricAlerts = alerts.where(
    (rule) => canonicalParameter('${rule['parameterCode']}') == parameter,
  );
  final pair = [...linked, ...legacy];
  final names = pair
      .map(
        (relay) => _withoutAlertLink(
          '${relay['name']}',
        ).replaceFirst(RegExp(r' \((vượt MAX|dưới MIN)\)$'), ''),
      )
      .toSet();
  if (sameMetricAlerts.length > 1 ||
      pair.length != 2 ||
      names.length != 1 ||
      pair.map((relay) => relay['operator']).toSet().length != 2 ||
      (linked.isEmpty &&
          pair.map((relay) => relay['actuatorId']).toSet().length != 1)) {
    throw StateError(
      'Không xác định được cặp luật relay cũ. Kiểm tra mục Lịch & Luật tự động.',
    );
  }
  return pair;
}

class _RuleEditor extends StatefulWidget {
  final ZoneModel zone;
  final Map<String, dynamic>? rule;
  final List<Map<String, dynamic>> existing;
  const _RuleEditor({
    required this.zone,
    required this.rule,
    required this.existing,
  });

  @override
  State<_RuleEditor> createState() => _RuleEditorState();
}

class _RuleEditorState extends State<_RuleEditor> {
  late final TextEditingController _nameCtrl;
  late String? _param;
  late String _severity;
  late bool _active;
  late final TextEditingController _min;
  late final TextEditingController _max;
  late final TextEditingController _cool;
  final _violationSamples = TextEditingController(text: '2');
  final _maxActions = TextEditingController(text: '3');
  final _actuatorFieldKey = GlobalKey<FormFieldState<String?>>();
  final _actionModeFieldKey = GlobalKey<FormFieldState<String>>();
  String? _selectedActuatorId;
  bool _automaticAction = false;
  String _actionMode = 'TurnOn';
  late final TextEditingController _durationCtrl;
  late final TextEditingController _actionCtrl;
  List<ActuatorModel> _zoneActuators = [];
  bool _loadingActuators = true;
  String? _linkageError;
  Map<String, dynamic>? _linkedMaxAutoRule;
  Map<String, dynamic>? _linkedMinAutoRule;
  bool _hadLinkedRelay = false;
  String? _error;
  bool _saving = false;

  bool get _editing => widget.rule != null;

  /// Zone có vụ mùa đang canh tác (như Web): cần vụ đang chạy để hệ thống tính giai đoạn và nạp ngưỡng.
  bool get _hasActiveSeason =>
      _available.isNotEmpty ||
      widget.zone.seasonStatus == 'InProgress' ||
      (!widget.zone.currentCrop.startsWith('Chưa gán cây') &&
          !widget.zone.currentStage.startsWith('Chưa có vụ'));

  /// Tham số có trong giai đoạn hiện tại và được backend hỗ trợ (kèm khoảng gợi ý min/max của giai đoạn).
  Map<String, ({double min, double max})> get _available {
    final out = <String, ({double min, double max})>{};
    for (final r in widget.zone.appliedRequirements) {
      final code = canonicalParameter('${r['parameterCode']}');
      final mn = (r['minValue'] as num?)?.toDouble();
      final mx = (r['maxValue'] as num?)?.toDouble();
      if (code != null && mn != null && mx != null) {
        out[code] = (min: mn, max: mx);
      }
    }
    return out;
  }

  @override
  void initState() {
    super.initState();
    final r = widget.rule;
    _param = r == null
        ? _available.keys.firstOrNull
        : canonicalParameter('${r['parameterCode']}');
    final rawSeverity = r == null ? 'Warning' : '${r['severity'] ?? ''}'.trim();
    _severity = switch (rawSeverity.toLowerCase()) {
      'critical' => 'Critical',
      'info' => 'Info',
      _ => 'Warning',
    };
    _active = r == null ? true : r['isActive'] == true;
    _nameCtrl = TextEditingController(
      text: r != null
          ? (r['name']?.toString() ??
                '${parameterLabel(_param ?? '')} - Cảnh báo ngưỡng')
          : (_param != null
                ? '${parameterLabel(_param!)} - Cảnh báo ngưỡng'
                : ''),
    );
    String f(Object? v) =>
        v is num ? (v == v.roundToDouble() ? '${v.toInt()}' : '$v') : '';
    final hint = _param == null ? null : _available[_param];
    _min = TextEditingController(
      text: r != null ? f(r['minThreshold']) : f(hint?.min),
    );
    _max = TextEditingController(
      text: r != null ? f(r['maxThreshold']) : f(hint?.max),
    );
    _cool = TextEditingController(
      text: r != null ? f(r['cooldownMinutes']) : '30',
    );
    if (r?['triggerAfterViolations'] is num) {
      _violationSamples.text = f(r!['triggerAfterViolations']);
    }
    if (r?['maxActionAttempts'] is num) {
      _maxActions.text = f(r!['maxActionAttempts']);
    }
    _durationCtrl = TextEditingController(text: '60');
    _actionCtrl = TextEditingController(text: r?['action']?.toString() ?? '');
    _loadZoneActuators();
  }

  Future<void> _loadZoneActuators() async {
    final provider = context.read<FarmProvider>();
    var actuators = provider.actuators
        .where(
          (a) =>
              a.zoneId.toLowerCase() == widget.zone.zoneId.toLowerCase() &&
              a.status.toUpperCase() != 'DECOMMISSIONED',
        )
        .toList();
    if (actuators.isEmpty) {
      if (mounted) setState(() => _loadingActuators = true);
      try {
        actuators = (await FarmApi.fetchZoneActuators(
          widget.zone.zoneId,
        )).where((a) => a.status.toUpperCase() != 'DECOMMISSIONED').toList();
      } catch (_) {}
    }

    List<Map<String, dynamic>> linkedRules = [];
    String? linkageError;
    if (_editing) {
      try {
        linkedRules = _linkedRelayRules(
          widget.rule!,
          widget.existing,
          await AutomationApi.getAutoRules(widget.zone.zoneId),
        );
      } catch (error) {
        linkageError = _err(error);
      }
    }
    final maxRule = linkedRules
        .where((r) => r['operator'] == 'GreaterThan')
        .firstOrNull;
    final minRule = linkedRules
        .where((r) => r['operator'] == 'LessThan')
        .firstOrNull;

    if (!mounted) return;
    final linked = maxRule ?? minRule;
    final linkedActuatorId = linked?['actuatorId']?.toString();
    final matchedActuator = linkedActuatorId == null
        ? null
        : actuators
              .where(
                (a) =>
                    a.actuatorId.toLowerCase() ==
                    linkedActuatorId.toLowerCase(),
              )
              .firstOrNull;
    final hasActuatorInList = matchedActuator != null;

    setState(() {
      _zoneActuators = actuators;
      _loadingActuators = false;
      _linkageError = linkageError;
      if (linkageError != null) _error = linkageError;
      _linkedMaxAutoRule = maxRule;
      _linkedMinAutoRule = minRule;
      if (linked != null) {
        _hadLinkedRelay = true;
        _automaticAction = true;
        _selectedActuatorId = matchedActuator?.actuatorId;
        final act = '${linked['action'] ?? ''}';
        if (act == 'TurnOn' || act == 'TurnOff') {
          _actionMode = act;
        }
        final dur = (linked['durationSeconds'] as num?)?.toInt();
        if (widget.rule?['triggerAfterViolations'] is! num &&
            linked['requiredViolationSamples'] is num) {
          _violationSamples.text = '${linked['requiredViolationSamples']}';
        }
        if (widget.rule?['maxActionAttempts'] is! num &&
            linked['maxActionsPerViolation'] is num) {
          _maxActions.text = '${linked['maxActionsPerViolation']}';
        }
        if (dur != null && dur > 0) {
          _durationCtrl.text = '$dur';
        }
        final rawLinkedName = _withoutAlertLink(
          '${linked['name'] ?? ''}',
        ).replaceAll(' (vượt MAX)', '').replaceAll(' (dưới MIN)', '').trim();
        if (rawLinkedName.isNotEmpty &&
            (_nameCtrl.text.isEmpty ||
                _nameCtrl.text.endsWith(' - Cảnh báo ngưỡng'))) {
          _nameCtrl.text = rawLinkedName;
        }
      }
    });
    if (linked != null && hasActuatorInList) {
      _actuatorFieldKey.currentState?.didChange(_selectedActuatorId);
      _actionModeFieldKey.currentState?.didChange(_actionMode);
    }
  }

  Future<void> _save() async {
    if (_loadingActuators || _linkageError != null) return;
    if (_automaticAction && _selectedActuatorId == null) {
      setState(
        () => _error = 'Chọn thiết bị chấp hành hoặc chuyển sang Chỉ cảnh báo.',
      );
      return;
    }
    if (!_editing && !_hasActiveSeason) {
      setState(
        () => _error =
            'Zone chưa có vụ mùa đang canh tác. Hãy bắt đầu vụ mùa trước khi tạo quy tắc.',
      );
      return;
    }
    final ruleName = _nameCtrl.text.trim();
    if (ruleName.isEmpty) {
      setState(() => _error = 'Vui lòng nhập Tên Quy tắc Cảnh báo.');
      return;
    }
    final min = double.tryParse(_min.text.trim().replaceAll(',', '.'));
    final max = double.tryParse(_max.text.trim().replaceAll(',', '.'));
    final cool = int.tryParse(_cool.text.trim());
    final violationSamples = int.tryParse(_violationSamples.text.trim());
    final maxActions = int.tryParse(_maxActions.text.trim());
    if (violationSamples == null ||
        violationSamples < 1 ||
        violationSamples > 100) {
      setState(
        () => _error = 'Số lần vượt ngưỡng kích hoạt phải từ 1 đến 100.',
      );
      return;
    }
    if (maxActions == null || maxActions < 1 || maxActions > 20) {
      setState(() => _error = 'Số lần thử hành động tối đa phải từ 1 đến 20.');
      return;
    }
    if (_param == null) {
      setState(() => _error = 'Chọn tham số cần theo dõi.');
      return;
    }
    final bad = validateRuleInput(min: min, max: max, cooldownMinutes: cool);
    if (bad != null) {
      setState(() => _error = bad);
      return;
    }
    // Backend không cho hai quy tắc cùng tham số + mức độ trong một giai đoạn: báo sớm, đỡ một vòng gọi API.
    final editingRuleId = '${widget.rule?['ruleId'] ?? ''}'.toLowerCase();
    final dup = widget.existing.any(
      (e) =>
          '${e['ruleId'] ?? ''}'.toLowerCase() != editingRuleId &&
          canonicalParameter('${e['parameterCode']}') == _param &&
          '${e['severity'] ?? ''}'.toLowerCase() == _severity.toLowerCase(),
    );
    if (dup) {
      setState(
        () => _error =
            'Đã có quy tắc ${parameterLabel(_param!)} mức ${severityLabel(_severity)} cho giai đoạn này. Hãy sửa quy tắc đó.',
      );
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      String alertRuleId;
      if (_editing) {
        alertRuleId = widget.rule!['ruleId'].toString();
        await AlertApi.updateRule(
          widget.zone.zoneId,
          '${widget.rule!['ruleId']}',
          parameterCode: _param!,
          minThreshold: min!,
          maxThreshold: max!,
          severity: _severity,
          cooldownMinutes: cool!,
          isActive: _active,
          triggerAfterViolations: violationSamples,
          maxActionAttempts: maxActions,
        );
      } else {
        final created = await AlertApi.createRule(
          widget.zone.zoneId,
          parameterCode: _param!,
          minThreshold: min!,
          maxThreshold: max!,
          severity: _severity,
          cooldownMinutes: cool!,
          triggerAfterViolations: violationSamples,
          maxActionAttempts: maxActions,
        );
        alertRuleId = created['ruleId']?.toString() ?? '';
      }

      String? automationError;
      var touchedAutoRules = false;
      // NẾU người dùng đã chọn thiết bị chấp hành khi vi phạm (cả khi Thêm mới và Chỉnh sửa):
      // Tạo mới hoặc cập nhật cặp 2 AutoRule (vượt MAX và dưới MIN) để kích hoạt relay chấp hành, giống Web (CF2 -> CF3)
      if (_automaticAction) {
        try {
          final durSec = (int.tryParse(_durationCtrl.text.trim()) ?? 60).clamp(
            1,
            1800,
          );
          final autoRuleBase = {
            'parameterCode': _param!,
            'conditionDurationMinutes': 1,
            'requiredViolationSamples': violationSamples,
            'maxActionsPerViolation': maxActions,
            'actuatorId': _selectedActuatorId,
            'action': _actionMode,
            'durationSeconds': durSec,
            'priority': _severity == 'Critical' ? 1 : 2,
            // Cho phép đánh giá lại sau khi một chu kỳ hành động kết thúc (khớp Web).
            'cooldownMinutes': cool,
            'enableRainDelay': true,
            'rainThresholdPercent': 70,
            'isActive': _editing ? _active : true,
          };
          if (alertRuleId.isEmpty) {
            throw StateError('Không nhận được mã quy tắc cảnh báo.');
          }
          final maxName = _linkedRelayName(ruleName, '(vượt MAX)', alertRuleId);
          final minName = _linkedRelayName(ruleName, '(dưới MIN)', alertRuleId);
          final maxBody = {
            ...autoRuleBase,
            'name': maxName,
            'operator': 'GreaterThan',
            'threshold': max,
          };
          final minBody = {
            ...autoRuleBase,
            'name': minName,
            'operator': 'LessThan',
            'threshold': min,
          };

          final maxId = _linkedMaxAutoRule?['ruleId']?.toString() ?? '';
          final minId = _linkedMinAutoRule?['ruleId']?.toString() ?? '';
          if (_editing && maxId.isNotEmpty) {
            await AutomationApi.updateAutoRule(
              widget.zone.zoneId,
              maxId,
              maxBody,
            );
          } else {
            await AutomationApi.createAutoRule(widget.zone.zoneId, maxBody);
          }
          if (_editing && minId.isNotEmpty) {
            await AutomationApi.updateAutoRule(
              widget.zone.zoneId,
              minId,
              minBody,
            );
          } else {
            await AutomationApi.createAutoRule(widget.zone.zoneId, minBody);
          }
          touchedAutoRules = true;
        } catch (autoErr) {
          automationError =
              'Đã lưu quy tắc cảnh báo, nhưng chưa đồng bộ đủ luật tự động cho relay: ${_err(autoErr)} '
              'Kiểm tra lại trong mục Lịch & Luật tự động.';
        }
      } else if (_editing && _hadLinkedRelay) {
        // Người dùng bỏ chọn relay liên kết: gỡ (lưu trữ) 2 AutoRule đã gắn trước đó.
        try {
          final maxId = _linkedMaxAutoRule?['ruleId']?.toString() ?? '';
          final minId = _linkedMinAutoRule?['ruleId']?.toString() ?? '';
          if (maxId.isNotEmpty) {
            await AutomationApi.archiveAutoRule(widget.zone.zoneId, maxId);
          }
          if (minId.isNotEmpty) {
            await AutomationApi.archiveAutoRule(widget.zone.zoneId, minId);
          }
          touchedAutoRules = true;
        } catch (autoErr) {
          automationError =
              'Đã lưu quy tắc cảnh báo, nhưng chưa gỡ được liên kết relay cũ: ${_err(autoErr)}';
        }
      }

      if (touchedAutoRules && mounted) {
        unawaited(context.read<FarmProvider>().refreshSchedulesAndRules());
      }

      if (mounted) Navigator.pop<Object>(context, automationError ?? true);
    } catch (e) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = _err(e);
        });
      }
    }
  }

  InputDecoration _fieldDeco({
    required String label,
    String? hint,
    String? helper,
    String? suffix,
  }) => InputDecoration(
    labelText: label,
    labelStyle: const TextStyle(
      fontSize: 12.5,
      fontWeight: FontWeight.w500,
      color: Color(0xFF475569),
    ),
    floatingLabelStyle: const TextStyle(
      fontSize: 12,
      fontWeight: FontWeight.w600,
      color: Color(0xFF0B5E56),
    ),
    hintText: hint,
    hintStyle: const TextStyle(fontSize: 13, color: Color(0xFF94A3B8)),
    helperText: helper,
    helperMaxLines: 2,
    helperStyle: const TextStyle(fontSize: 11, color: Color(0xFF64748B)),
    suffixText: suffix,
    suffixStyle: const TextStyle(
      fontSize: 12,
      fontWeight: FontWeight.w600,
      color: Color(0xFF64748B),
    ),
    filled: true,
    fillColor: Colors.white,
    isDense: true,
    contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
    border: OutlineInputBorder(
      borderRadius: BorderRadius.circular(12),
      borderSide: const BorderSide(color: Color(0xFFCBD5E1)),
    ),
    enabledBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(12),
      borderSide: const BorderSide(color: Color(0xFFCBD5E1)),
    ),
    focusedBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(12),
      borderSide: const BorderSide(color: Color(0xFF0B5E56), width: 1.5),
    ),
  );

  Widget _formSection({
    required IconData icon,
    required String title,
    required List<Widget> children,
  }) => Container(
    padding: const EdgeInsets.all(12),
    decoration: BoxDecoration(
      color: const Color(0xFFF8FAFC),
      borderRadius: BorderRadius.circular(14),
      border: Border.all(color: const Color(0xFFE2E8F0)),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(icon, size: 15, color: const Color(0xFF0B5E56)),
            const SizedBox(width: 6),
            Text(
              title,
              style: const TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w800,
                color: Color(0xFF334155),
                letterSpacing: 0.4,
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        ...children,
      ],
    ),
  );

  static const _inputTextStyle = TextStyle(
    fontSize: 13.5,
    fontWeight: FontWeight.w600,
    color: Color(0xFF0F172A),
  );

  Color _severityDotColor(String key) => switch (key.toLowerCase()) {
    'critical' => const Color(0xFFDC2626),
    'info' => const Color(0xFF0284C7),
    _ => const Color(0xFFD97706),
  };

  String _shortSeverityLabel(String key) => switch (key.toLowerCase()) {
    'critical' => 'Nghiêm trọng',
    'info' => 'Thông tin',
    _ => 'Cảnh báo',
  };

  @override
  Widget build(BuildContext context) {
    final avail = _available;
    final maxH = MediaQuery.of(context).size.height * 0.88;
    return Padding(
      padding: EdgeInsets.only(
        bottom: MediaQuery.of(context).viewInsets.bottom,
      ),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: maxH),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Drag handle
            Center(
              child: Container(
                width: 36,
                height: 4,
                margin: const EdgeInsets.only(top: 10, bottom: 6),
                decoration: BoxDecoration(
                  color: const Color(0xFFCBD5E1),
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            // Sheet Header
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 2, 8, 10),
              child: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: const Color(0xFFECFDF5),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: const Icon(
                      Icons.tune_rounded,
                      size: 18,
                      color: Color(0xFF0B5E56),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          _editing
                              ? 'Chỉnh sửa Quy tắc Cảnh báo'
                              : 'Thêm Quy tắc Cảnh báo Mới',
                          style: const TextStyle(
                            fontSize: 15.5,
                            fontWeight: FontWeight.w800,
                            color: Color(0xFF0F172A),
                          ),
                        ),
                        Text(
                          widget.zone.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 11.5,
                            color: Color(0xFF64748B),
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: 'Đóng',
                    onPressed: _saving
                        ? null
                        : () => Navigator.pop(context, false),
                    icon: const Icon(
                      Icons.close,
                      size: 20,
                      color: Color(0xFF64748B),
                    ),
                  ),
                ],
              ),
            ),
            const Divider(height: 1, color: Color(0xFFE2E8F0)),
            // Scrollable Form Body
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (!_editing && avail.isEmpty)
                      Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: const Color(0xFFFFFBEB),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: const Color(0xFFFDE68A)),
                        ),
                        child: const Text(
                          'Zone chưa có ngưỡng của giai đoạn hiện tại (cần vụ đang canh tác) nên chưa thể tạo quy tắc.',
                          key: Key('editor_no_params'),
                          style: TextStyle(
                            fontSize: 12.5,
                            color: Color(0xFF92400E),
                          ),
                        ),
                      )
                    else ...[
                      // ── Section 1: Ngưỡng cảnh báo ──
                      _formSection(
                        icon: Icons.sensors_rounded,
                        title: 'NGƯỠNG CẢNH BÁO',
                        children: [
                          TextField(
                            key: const Key('rule_name'),
                            controller: _nameCtrl,
                            style: _inputTextStyle,
                            decoration: _fieldDeco(
                              label: 'Tên quy tắc *',
                              hint: 'VD: Đất quá khô – Bật bơm nhỏ giọt',
                            ),
                          ),
                          const SizedBox(height: 10),
                          Row(
                            children: [
                              Expanded(
                                child: DropdownButtonFormField<String>(
                                  key: const Key('rule_param'),
                                  isExpanded: true,
                                  initialValue: _param,
                                  style: _inputTextStyle,
                                  decoration: _fieldDeco(label: 'Tham số *'),
                                  items: [
                                    for (final code in {?_param, ...avail.keys})
                                      DropdownMenuItem(
                                        value: code,
                                        child: Text(
                                          parameterLabel(code),
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                      ),
                                  ],
                                  onChanged: _editing
                                      ? null
                                      : (v) => setState(() {
                                          _param = v;
                                          final h = v == null ? null : avail[v];
                                          if (h != null) {
                                            _min.text =
                                                h.min == h.min.roundToDouble()
                                                ? '${h.min.toInt()}'
                                                : '${h.min}';
                                            _max.text =
                                                h.max == h.max.roundToDouble()
                                                ? '${h.max.toInt()}'
                                                : '${h.max}';
                                          }
                                          if (_nameCtrl.text.isEmpty ||
                                              _nameCtrl.text.endsWith(
                                                ' - Cảnh báo ngưỡng',
                                              )) {
                                            _nameCtrl.text = v != null
                                                ? '${parameterLabel(v)} - Cảnh báo ngưỡng'
                                                : '';
                                          }
                                        }),
                                ),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: DropdownButtonFormField<String>(
                                  key: const Key('rule_severity'),
                                  isExpanded: true,
                                  initialValue: _severity,
                                  style: _inputTextStyle,
                                  decoration: _fieldDeco(label: 'Mức độ *'),
                                  selectedItemBuilder: (ctx) => [
                                    for (final e
                                        in alertSeverityFormLabels.entries)
                                      Row(
                                        children: [
                                          Container(
                                            width: 7,
                                            height: 7,
                                            decoration: BoxDecoration(
                                              shape: BoxShape.circle,
                                              color: _severityDotColor(e.key),
                                            ),
                                          ),
                                          const SizedBox(width: 6),
                                          Expanded(
                                            child: Text(
                                              _shortSeverityLabel(e.key),
                                              overflow: TextOverflow.ellipsis,
                                              style: _inputTextStyle,
                                            ),
                                          ),
                                        ],
                                      ),
                                  ],
                                  items: [
                                    for (final e
                                        in alertSeverityFormLabels.entries)
                                      DropdownMenuItem(
                                        value: e.key,
                                        child: Text(
                                          e.value,
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                      ),
                                  ],
                                  onChanged: (v) => setState(
                                    () => _severity = v ?? _severity,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 10),
                          Row(
                            children: [
                              Expanded(
                                child: TextField(
                                  key: const Key('rule_min'),
                                  controller: _min,
                                  style: _inputTextStyle,
                                  keyboardType:
                                      const TextInputType.numberWithOptions(
                                        decimal: true,
                                        signed: true,
                                      ),
                                  decoration: _fieldDeco(
                                    label: 'Ngưỡng MIN',
                                    suffix: _param == null
                                        ? null
                                        : parameterUnit(_param!),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: TextField(
                                  key: const Key('rule_max'),
                                  controller: _max,
                                  style: _inputTextStyle,
                                  keyboardType:
                                      const TextInputType.numberWithOptions(
                                        decimal: true,
                                        signed: true,
                                      ),
                                  decoration: _fieldDeco(
                                    label: 'Ngưỡng MAX',
                                    suffix: _param == null
                                        ? null
                                        : parameterUnit(_param!),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),

                      // ── Section 2: Hành động tự động ──
                      _formSection(
                        icon: Icons.bolt_rounded,
                        title: 'KHI VƯỢT NGƯỠNG',
                        children: [
                          Material(
                            type: MaterialType.transparency,
                            child: SwitchListTile(
                              key: const Key('rule_automatic_action'),
                              contentPadding: EdgeInsets.zero,
                              title: Text(
                                _automaticAction
                                    ? 'Cảnh báo và điều khiển thiết bị'
                                    : 'Chỉ cảnh báo',
                              ),
                              subtitle: Text(
                                _automaticAction
                                    ? 'Gửi cảnh báo và chạy lệnh đã cài đặt.'
                                    : 'Bật công tắc để thêm hành động tự động.',
                              ),
                              value: _automaticAction,
                              onChanged:
                                  _loadingActuators ||
                                      _saving ||
                                      (_zoneActuators.isEmpty &&
                                          !_automaticAction)
                                  ? null
                                  : (enabled) => setState(
                                      () => _automaticAction = enabled,
                                    ),
                            ),
                          ),
                          if (!_loadingActuators && _zoneActuators.isEmpty)
                            const Text('Zone chưa có thiết bị chấp hành.'),
                          if (_automaticAction) ...[
                            KeyedSubtree(
                              key: const Key('rule_actuator'),
                              child: DropdownButtonFormField<String?>(
                                key: _actuatorFieldKey,
                                isExpanded: true,
                                initialValue: _selectedActuatorId,
                                style: _inputTextStyle,
                                decoration: _fieldDeco(
                                  label: 'Thiết bị chấp hành',
                                  helper: _zoneActuators.isEmpty
                                      ? (_loadingActuators
                                            ? 'Đang tải thiết bị...'
                                            : 'Zone chưa có relay (vẫn lưu cảnh báo bình thường)')
                                      : 'Tự động kích hoạt khi vượt ngưỡng MIN/MAX',
                                ),
                                items: [
                                  for (final a in _zoneActuators)
                                    DropdownMenuItem<String?>(
                                      value: a.actuatorId,
                                      child: Text(
                                        '${a.name.isNotEmpty ? a.name : switch (a.actuatorType.toUpperCase()) {
                                                'PUMP' => 'Máy bơm',
                                                'VALVE' => 'Van tưới',
                                                'FAN' => 'Quạt',
                                                'GROW_LIGHT' || 'LIGHT' => 'Đèn trồng cây',
                                                _ => 'Chấp hành',
                                              }} · Kênh ${a.relayChannel ?? 1}',
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ),
                                ],
                                onChanged: (v) =>
                                    setState(() => _selectedActuatorId = v),
                              ),
                            ),
                            const SizedBox(height: 10),
                            Row(
                              children: [
                                Expanded(
                                  child: KeyedSubtree(
                                    key: const Key('rule_action_mode'),
                                    child: DropdownButtonFormField<String>(
                                      key: _actionModeFieldKey,
                                      isExpanded: true,
                                      initialValue: _actionMode,
                                      style: _inputTextStyle,
                                      decoration: _fieldDeco(label: 'Lệnh'),
                                      items: const [
                                        DropdownMenuItem(
                                          value: 'TurnOn',
                                          child: Text('Bật relay'),
                                        ),
                                        DropdownMenuItem(
                                          value: 'TurnOff',
                                          child: Text('Tắt relay'),
                                        ),
                                      ],
                                      onChanged: (v) => setState(
                                        () => _actionMode = v ?? 'TurnOn',
                                      ),
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: TextField(
                                    key: const Key('rule_duration'),
                                    controller: _durationCtrl,
                                    style: _inputTextStyle,
                                    keyboardType: TextInputType.number,
                                    decoration: _fieldDeco(
                                      label: 'Thời lượng',
                                      suffix: 'giây',
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 10),
                            TextField(
                              key: const Key('rule_action_desc'),
                              controller: _actionCtrl,
                              style: _inputTextStyle,
                              decoration: _fieldDeco(
                                label: 'Mô tả hành động',
                                hint: 'VD: Bật quạt đối lưu & phun sương',
                              ),
                            ),
                          ],
                        ],
                      ),
                      const SizedBox(height: 12),

                      // ── Section 3: Chống nhiễu & Chu kỳ ──
                      _formSection(
                        icon: Icons.timer_outlined,
                        title: 'CHỐNG NHIỄU & CHU KỲ',
                        children: [
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Expanded(
                                child: TextField(
                                  key: const Key('rule_violation_samples'),
                                  controller: _violationSamples,
                                  style: _inputTextStyle,
                                  keyboardType: TextInputType.number,
                                  decoration: _fieldDeco(
                                    label: 'Vượt ngưỡng (1–100)',
                                    helper: 'Số mẫu liên tiếp để kích hoạt.',
                                  ),
                                ),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: TextField(
                                  key: const Key('rule_max_actions'),
                                  controller: _maxActions,
                                  style: _inputTextStyle,
                                  keyboardType: TextInputType.number,
                                  decoration: _fieldDeco(
                                    label: 'Thử tối đa (1–20)',
                                    helper: 'Số lệnh tối đa mỗi đợt.',
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 10),
                          TextField(
                            key: const Key('rule_cooldown'),
                            controller: _cool,
                            style: _inputTextStyle,
                            keyboardType: TextInputType.number,
                            decoration: _fieldDeco(
                              label: 'Thời gian chờ (1–1440)',
                              suffix: 'phút',
                              helper:
                                  'Áp dụng cho cảnh báo và lần chạy relay kế tiếp.',
                            ),
                          ),
                          if (_editing) ...[
                            const SizedBox(height: 4),
                            Material(
                              type: MaterialType.transparency,
                              child: SwitchListTile(
                                contentPadding: EdgeInsets.zero,
                                activeThumbColor: const Color(0xFF0B5E56),
                                title: const Text(
                                  'Đang bật quy tắc',
                                  style: TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w600,
                                    color: Color(0xFF0F172A),
                                  ),
                                ),
                                value: _active,
                                onChanged: (v) => setState(() => _active = v),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ],
                    if (_error != null)
                      Container(
                        width: double.infinity,
                        margin: const EdgeInsets.only(top: 10),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 8,
                        ),
                        decoration: BoxDecoration(
                          color: const Color(0xFFFEF2F2),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: const Color(0xFFFECACA)),
                        ),
                        child: Text(
                          _error!,
                          key: const Key('rule_error'),
                          style: const TextStyle(
                            color: Color(0xFFB91C1C),
                            fontSize: 12,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
            // Sticky Bottom CTA Bar
            Container(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 16),
              decoration: const BoxDecoration(
                color: Colors.white,
                border: Border(top: BorderSide(color: Color(0xFFE2E8F0))),
              ),
              child: SafeArea(
                top: false,
                child: Row(
                  children: [
                    Expanded(
                      flex: 2,
                      child: SizedBox(
                        height: 46,
                        child: OutlinedButton(
                          style: OutlinedButton.styleFrom(
                            foregroundColor: const Color(0xFF475569),
                            side: const BorderSide(color: Color(0xFFCBD5E1)),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                          ),
                          onPressed: _saving
                              ? null
                              : () => Navigator.pop(context, false),
                          child: const Text(
                            'Hủy',
                            style: TextStyle(fontWeight: FontWeight.w700),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      flex: 3,
                      child: SizedBox(
                        height: 46,
                        child: FilledButton(
                          key: const Key('rule_save'),
                          style: FilledButton.styleFrom(
                            backgroundColor: const Color(0xFF0B5E56),
                            foregroundColor: Colors.white,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                          ),
                          onPressed:
                              _saving ||
                                  _loadingActuators ||
                                  _linkageError != null ||
                                  (!_editing && avail.isEmpty)
                              ? null
                              : _save,
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(
                              _saving ? 'Đang lưu...' : 'Lưu Quy tắc Cảnh báo',
                              maxLines: 1,
                              style: const TextStyle(
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _min.dispose();
    _max.dispose();
    _cool.dispose();
    _violationSamples.dispose();
    _maxActions.dispose();
    _durationCtrl.dispose();
    _actionCtrl.dispose();
    super.dispose();
  }
}

/// Biểu tượng và màu theo tham số (như các thẻ chỉ số của trang web).
IconData parameterIcon(String code) =>
    switch (canonicalParameter(code) ?? code) {
      'Temperature' => Icons.thermostat,
      'SoilMoisture' => Icons.water_drop_outlined,
      'AirHumidity' => Icons.air,
      'LightIntensity' => Icons.wb_sunny_outlined,
      'Ph' => Icons.science_outlined,
      'Ec' => Icons.bolt,
      _ => Icons.sensors,
    };

Color parameterColor(String code) => switch (canonicalParameter(code) ?? code) {
  'Temperature' => const Color(0xFFEA580C),
  'SoilMoisture' => const Color(0xFF0284C7),
  'AirHumidity' => const Color(0xFF0D9488),
  'LightIntensity' => const Color(0xFFCA8A04),
  'Ph' => const Color(0xFF7C3AED),
  'Ec' => const Color(0xFF047857),
  _ => const Color(0xFF64748B),
};
