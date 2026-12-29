import 'package:flutter/material.dart';
import '../../../core/services/api_service.dart';
import '../../../core/utils/user_error.dart';

/// Hiển thị 2 mục lịch sử thay thế phần cứng của Zone:
/// 1. Lịch sử thay thế nguyên thiết bị (Node)
/// 2. Lịch sử thay thế linh kiện / cảm biến
class ZoneReplacementHistorySection extends StatefulWidget {
  final String zoneId;
  final String? deviceId;

  const ZoneReplacementHistorySection({
    super.key,
    required this.zoneId,
    this.deviceId,
  });

  @override
  State<ZoneReplacementHistorySection> createState() =>
      _ZoneReplacementHistorySectionState();
}

class _ZoneReplacementHistorySectionState
    extends State<ZoneReplacementHistorySection> {
  static const _primary = Color(0xFF047857);
  static const _ink = Color(0xFF0F172A);
  static const _muted = Color(0xFF64748B);
  static const _border = Color(0xFFE2E8F0);

  bool _loading = true;
  String? _error;
  int _tab = 0; // 0 = Node, 1 = Component/Sensor
  List<Map<String, dynamic>> _nodeReplacements = const [];
  List<Map<String, dynamic>> _componentReplacements = const [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(covariant ZoneReplacementHistorySection oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.zoneId != widget.zoneId ||
        oldWidget.deviceId != widget.deviceId) {
      _load();
    }
  }

  Future<void> _load() async {
    if (widget.zoneId.isEmpty) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final res = await DeploymentApi.getZoneReplacementHistory(
        widget.zoneId,
        deviceId: widget.deviceId,
      );
      if (!mounted) return;
      final nodes = res['nodeReplacements'];
      final comps = res['componentReplacements'];
      setState(() {
        _nodeReplacements = nodes is List
            ? nodes
                  .whereType<Map>()
                  .map((e) => Map<String, dynamic>.from(e))
                  .toList()
            : const [];
        _componentReplacements = comps is List
            ? comps
                  .whereType<Map>()
                  .map((e) => Map<String, dynamic>.from(e))
                  .toList()
            : const [];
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

  String _fmtDateTime(Object? raw) {
    final parsed = DateTime.tryParse('${raw ?? ''}');
    if (parsed == null) return '—';
    final d = parsed.isUtc ? parsed.toLocal() : parsed;
    final hh = d.hour.toString().padLeft(2, '0');
    final mi = d.minute.toString().padLeft(2, '0');
    final dd = d.day.toString().padLeft(2, '0');
    final mo = d.month.toString().padLeft(2, '0');
    return '$hh:$mi · $dd/$mo/${d.year}';
  }

  String _deviceTypeVi(Object? raw) => switch ('${raw ?? ''}') {
    'SensorNode' => 'Node Cảm biến',
    'ActuatorNode' => 'Node Điều khiển',
    '' => 'Thiết bị IoT',
    final s => s,
  };

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: _border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.history_rounded, size: 18, color: _primary),
              const SizedBox(width: 8),
              const Expanded(
                child: Text(
                  'Lịch sử thay thế thiết bị & linh kiện',
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w800,
                    color: _ink,
                  ),
                ),
              ),
              IconButton(
                tooltip: 'Làm mới lịch sử thay thế',
                constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
                onPressed: _loading ? null : _load,
                icon: const Icon(
                  Icons.refresh_rounded,
                  size: 18,
                  color: _muted,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              ChoiceChip(
                materialTapTargetSize: MaterialTapTargetSize.padded,
                selected: _tab == 0,
                selectedColor: _primary,
                backgroundColor: const Color(0xFFF8FAFC),
                showCheckmark: false,
                label: Text(
                  'Nguyên thiết bị (Node) (${_nodeReplacements.length})',
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                    color: _tab == 0 ? Colors.white : _ink,
                  ),
                ),
                onSelected: (_) => setState(() => _tab = 0),
              ),
              ChoiceChip(
                materialTapTargetSize: MaterialTapTargetSize.padded,
                selected: _tab == 1,
                selectedColor: _primary,
                backgroundColor: const Color(0xFFF8FAFC),
                showCheckmark: false,
                label: Text(
                  'Linh kiện / cảm biến (${_componentReplacements.length})',
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                    color: _tab == 1 ? Colors.white : _ink,
                  ),
                ),
                onSelected: (_) => setState(() => _tab = 1),
              ),
            ],
          ),
          const SizedBox(height: 10),
          if (_loading)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 16),
              child: Center(
                child: SizedBox(
                  width: 20,
                  height: 20,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: _primary,
                  ),
                ),
              ),
            )
          else if (_error != null)
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: const Color(0xFFFEF2F2),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: const Color(0xFFFECACA)),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      _error!,
                      style: const TextStyle(
                        fontSize: 12,
                        color: Color(0xFF991B1B),
                      ),
                    ),
                  ),
                  TextButton(onPressed: _load, child: const Text('Thử lại')),
                ],
              ),
            )
          else if (_tab == 0)
            _nodeReplacements.isEmpty
                ? _emptyBox(
                    'Chưa có lần thay thế nguyên thiết bị (Node) nào tại phân khu này.',
                  )
                : Column(
                    children: [
                      for (final item in _nodeReplacements) _nodeTile(item),
                    ],
                  )
          else
            _componentReplacements.isEmpty
                ? _emptyBox(
                    'Chưa có lần thay thế linh kiện / cảm biến nào tại phân khu này.',
                  )
                : Column(
                    children: [
                      for (final item in _componentReplacements)
                        _componentTile(item),
                    ],
                  ),
        ],
      ),
    );
  }

  Widget _emptyBox(String text) => Container(
    width: double.infinity,
    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
    decoration: BoxDecoration(
      color: const Color(0xFFF8FAFC),
      borderRadius: BorderRadius.circular(10),
      border: Border.all(color: _border),
    ),
    child: Text(
      text,
      textAlign: TextAlign.center,
      style: const TextStyle(fontSize: 12, color: _muted),
    ),
  );

  Widget _nodeTile(Map<String, dynamic> item) {
    final oldCode = '${item['oldDeviceCode'] ?? '—'}';
    final newCode = '${item['newDeviceCode'] ?? '—'}';
    final typeLabel = _deviceTypeVi(
      item['newDeviceType'] ?? item['oldDeviceType'],
    );
    final tech = '${item['technicianName'] ?? ''}'.trim();
    final notes = '${item['notes'] ?? ''}'.trim();
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: const Color(0xFFF8FAFC),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: _border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 6,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              _codePill(
                oldCode,
                const Color(0xFFFEF2F2),
                const Color(0xFFB91C1C),
              ),
              const Icon(Icons.arrow_forward_rounded, size: 14, color: _muted),
              _codePill(newCode, const Color(0xFFECFDF5), _primary),
            ],
          ),
          const SizedBox(height: 5),
          Text(
            '$typeLabel · ${_fmtDateTime(item['occurredAtUtc'])}',
            style: const TextStyle(fontSize: 11, color: _muted),
          ),
          if (tech.isNotEmpty) ...[
            const SizedBox(height: 3),
            Text(
              'Kỹ thuật viên: $tech',
              style: const TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w600,
                color: _ink,
              ),
            ),
          ],
          if (notes.isNotEmpty) ...[
            const SizedBox(height: 3),
            Text(notes, style: const TextStyle(fontSize: 11.5, color: _muted)),
          ],
        ],
      ),
    );
  }

  Widget _componentTile(Map<String, dynamic> item) {
    final category = '${item['category'] ?? 'Component'}';
    final (catLabel, bg, fg) = switch (category) {
      'Sensor' => (
        'Cảm biến',
        const Color(0xFFE0F2FE),
        const Color(0xFF0369A1),
      ),
      'Actuator' => (
        'Chấp hành',
        const Color(0xFFFFFBEB),
        const Color(0xFFB45309),
      ),
      _ => ('Linh kiện', const Color(0xFFECFDF5), _primary),
    };
    final code = '${item['deviceCode'] ?? '—'}';
    final summary = '${item['summary'] ?? ''}'.trim();
    final tech = '${item['technicianName'] ?? ''}'.trim();
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: const Color(0xFFF8FAFC),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: _border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              _codePill(catLabel, bg, fg),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  code,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: _ink,
                  ),
                ),
              ),
              Text(
                _fmtDateTime(item['occurredAtUtc']),
                style: const TextStyle(fontSize: 10.5, color: _muted),
              ),
            ],
          ),
          if (summary.isNotEmpty) ...[
            const SizedBox(height: 5),
            Text(
              summary,
              style: const TextStyle(fontSize: 12, color: _ink, height: 1.35),
            ),
          ],
          if (tech.isNotEmpty) ...[
            const SizedBox(height: 3),
            Text(
              'Kỹ thuật viên: $tech',
              style: const TextStyle(fontSize: 11, color: _muted),
            ),
          ],
        ],
      ),
    );
  }

  Widget _codePill(String text, Color bg, Color fg) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
    decoration: BoxDecoration(
      color: bg,
      borderRadius: BorderRadius.circular(6),
    ),
    child: Text(
      text,
      style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: fg),
    ),
  );
}
