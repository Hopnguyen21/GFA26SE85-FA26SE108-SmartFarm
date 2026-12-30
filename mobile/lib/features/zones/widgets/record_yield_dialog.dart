import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../../core/providers/farm_provider.dart';
import '../../../core/services/api_service.dart';
import '../../../core/utils/user_error.dart';

/// Phân loại chất lượng khi thu hoạch (giống danh sách trên web).
const harvestQualityGrades = <String>[
  'Loại 1 (Xuất khẩu / Siêu thị cao cấp)',
  'Loại 2 (Thương phẩm nội địa / Chợ đầu mối)',
  'Loại 3 (Nhà máy chế biến / Đóng hộp)',
  'Đạt chuẩn VietGAP / GlobalGAP',
  'Hữu cơ Organic',
];

/// Backend không trả lại phân loại/ghi chú của vụ, nên app nhớ lần ghi gần nhất trong phiên để hiện trên thẻ.
final Map<String, ({String quality, String notes})> harvestNoteCache = {};

({String quality, String notes})? harvestNotes(Map<String, dynamic> season) {
  final saved = season['closeNotes']?.toString().trim();
  if (saved == null) return harvestNoteCache[harvestSeasonId(season)];
  for (final grade in harvestQualityGrades) {
    if (saved == grade) return (quality: grade, notes: '');
    if (saved.startsWith('$grade - ')) {
      return (quality: grade, notes: saved.substring(grade.length + 3));
    }
  }
  return (quality: '', notes: saved);
}

String? harvestSeasonId(Map<String, dynamic> s) {
  final v = '${s['seasonId'] ?? s['plantingSeasonId'] ?? ''}'.trim();
  return v.isEmpty || v.toLowerCase() == 'null' ? null : v;
}

/// Năng suất kg/m²; 0 khi chưa có diện tích.
double yieldPerM2(double kg, double areaM2) => areaM2 > 0 ? kg / areaM2 : 0;

/// Số kiểu Việt Nam: 1250 → "1.250", 12.5 → "12,5".
String fmtKg(num v) {
  final s = v == v.roundToDouble()
      ? v.toInt().toString()
      : v.toStringAsFixed(1);
  final parts = s.split('.');
  final i = parts[0].replaceAllMapped(
    RegExp(r'\B(?=(\d{3})+(?!\d))'),
    (_) => '.',
  );
  return parts.length > 1 ? '$i,${parts[1]}' : i;
}

String _vnDay(DateTime d) =>
    '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year}';

/// Ngày yyyy-MM-dd → dd/MM/yyyy; "—" khi thiếu/sai.
String harvestDayLabel(Object? iso) {
  final d = DateTime.tryParse('${iso ?? ''}');
  return d == null ? '—' : _vnDay(d);
}

/// Hộp thoại "Sản lượng thu hoạch" theo ĐỢT (khớp modal của web): danh sách đợt, tổng (+ tấn, kg/m²), tổng theo
/// phân loại, thêm/sửa/xóa đợt; chủ trang trại kết thúc vụ với tổng = tổng các đợt. Trả về true nếu có thay đổi.
Future<bool?> showHarvestYieldDialog(
  BuildContext context, {
  required String zoneId,
  required String zoneName,
  required double areaM2,
  required String cropLabel,
  required Map<String, dynamic> season,
}) {
  final isOwner = context.read<FarmProvider>().currentRole == 'OWNER';
  return showDialog<bool>(
    context: context,
    builder: (_) => _HarvestBatchesDialog(
      zoneId: zoneId,
      zoneName: zoneName,
      areaM2: areaM2,
      cropLabel: cropLabel,
      season: season,
      isOwner: isOwner,
    ),
  );
}

/// Hộp thoại trực tiếp "Kết thúc mùa vụ" cho Chủ trang trại: tự tải tổng sản lượng từ các đợt thu hoạch,
/// cho chọn ngày kết thúc thực tế + ghi chú, rồi gọi PUT /close. Trả về true khi đã đóng vụ thành công.
Future<bool?> showCloseSeasonDialog(
  BuildContext context, {
  required String zoneId,
  required String zoneName,
  required Map<String, dynamic> season,
}) {
  return showDialog<bool>(
    context: context,
    builder: (_) =>
        _CloseSeasonDialog(zoneId: zoneId, zoneName: zoneName, season: season),
  );
}

class _CloseSeasonDialog extends StatefulWidget {
  final String zoneId;
  final String zoneName;
  final Map<String, dynamic> season;

  const _CloseSeasonDialog({
    required this.zoneId,
    required this.zoneName,
    required this.season,
  });

  @override
  State<_CloseSeasonDialog> createState() => _CloseSeasonDialogState();
}

class _CloseSeasonDialogState extends State<_CloseSeasonDialog> {
  final _notesC = TextEditingController();
  late final DateTime _today;
  late DateTime _firstDate;
  late DateTime _endDate;
  bool _loading = true;
  bool _saving = false;
  bool _loadedBatches = false;
  double? _totalKg;
  int _batchCount = 0;
  String? _error;

  String? get _seasonId => harvestSeasonId(widget.season);

  @override
  void initState() {
    super.initState();
    _today = DateUtils.dateOnly(DateTime.now());
    final parsedStart = DateTime.tryParse(
      '${widget.season['startDate'] ?? ''}',
    );
    final start = parsedStart == null
        ? null
        : DateUtils.dateOnly(parsedStart.toLocal());
    _firstDate = start == null || start.isAfter(_today)
        ? DateTime(2020)
        : start;
    _endDate = _today;
    _totalKg = (widget.season['actualYieldKg'] as num?)?.toDouble();
    _loadHarvestSummary();
  }

  @override
  void dispose() {
    _notesC.dispose();
    super.dispose();
  }

  Future<void> _loadHarvestSummary() async {
    final id = _seasonId;
    if (id == null) {
      setState(() {
        _loading = false;
        _error = 'Thiếu mã mùa vụ nên chưa thể kết thúc vụ.';
      });
      return;
    }
    try {
      final view = await CropApi.getSeasonHarvests(widget.zoneId, id);
      if (!mounted) return;
      final batches = view['batches'] as List? ?? const [];
      DateTime minEnd = _firstDate;
      for (final b in batches) {
        if (b is! Map) continue;
        final d = DateTime.tryParse('${b['harvestDate'] ?? ''}');
        if (d == null) continue;
        final day = DateUtils.dateOnly(d.toLocal());
        if (day.isAfter(minEnd) && !day.isAfter(_today)) {
          minEnd = day;
        }
      }
      setState(() {
        _totalKg = (view['totalKg'] as num?)?.toDouble();
        _batchCount = batches.length;
        _loadedBatches = true;
        _firstDate = minEnd;
        if (_endDate.isBefore(_firstDate)) _endDate = _firstDate;
        _loading = false;
      });
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _submit() async {
    final id = _seasonId;
    if (id == null) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final trimmedNotes = _notesC.text.trim();
      await CropApi.closeSeason(
        widget.zoneId,
        id,
        actualEndDate: _endDate,
        actualYieldKg: _totalKg,
        notes: trimmedNotes.isEmpty ? null : trimmedNotes,
      );
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = userFacingError(e);
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final totalLabel = _totalKg == null
        ? '0 kg (chưa có đợt)'
        : _loadedBatches
        ? '${fmtKg(_totalKg!)} kg ($_batchCount đợt)'
        : '${fmtKg(_totalKg!)} kg';
    return PopScope(
      canPop: !_saving,
      child: AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: Text(
          'Kết thúc mùa vụ · ${widget.zoneName}',
          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
        ),
        content: _loading
            ? const Padding(
                padding: EdgeInsets.all(16),
                child: Center(child: CircularProgressIndicator()),
              )
            : SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: const Color(0xFFFFFBEB),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: const Color(0xFFFDE68A)),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Vụ: ${widget.season['name'] ?? '—'}',
                            style: const TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w700,
                              color: Color(0xFF0F172A),
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            'Tổng sản lượng chốt: $totalLabel',
                            style: const TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: Color(0xFF065F46),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 10),
                    const Text(
                      'Vụ đã kết thúc không mở lại được; lịch tưới gắn vụ sẽ được lưu trữ và cảnh báo đang mở sẽ tự đóng. Lưu ý hoàn tất các công việc đang mở của vụ trước khi đóng.',
                      style: TextStyle(fontSize: 12.5, height: 1.4),
                    ),
                    const SizedBox(height: 10),
                    OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size(0, 44),
                      ),
                      icon: const Icon(Icons.event, size: 18),
                      label: Text('Ngày kết thúc: ${_vnDay(_endDate)}'),
                      onPressed: _saving
                          ? null
                          : () async {
                              final picked = await showDatePicker(
                                context: context,
                                initialDate: _endDate,
                                firstDate: _firstDate,
                                lastDate: _today,
                              );
                              if (picked != null && mounted) {
                                setState(() => _endDate = picked);
                              }
                            },
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      key: const Key('close_season_notes'),
                      controller: _notesC,
                      maxLines: 2,
                      decoration: const InputDecoration(
                        labelText: 'Ghi chú kết thúc mùa vụ (tùy chọn)',
                        border: OutlineInputBorder(),
                        isDense: true,
                      ),
                    ),
                    if (_error != null) ...[
                      const SizedBox(height: 8),
                      Text(
                        _error!,
                        style: const TextStyle(
                          color: Color(0xFFDC2626),
                          fontSize: 12,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
        actions: [
          TextButton(
            style: TextButton.styleFrom(minimumSize: const Size(0, 44)),
            onPressed: _saving ? null : () => Navigator.pop(context, false),
            child: const Text('Hủy'),
          ),
          FilledButton.icon(
            key: const Key('close_season_confirm'),
            style: FilledButton.styleFrom(
              minimumSize: const Size(0, 44),
              backgroundColor: const Color(0xFFDC2626),
              foregroundColor: Colors.white,
            ),
            icon: _saving
                ? const SizedBox(
                    width: 14,
                    height: 14,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: Colors.white,
                    ),
                  )
                : const Icon(Icons.flag_outlined, size: 16),
            label: Text(_saving ? 'Đang kết thúc...' : 'Kết thúc mùa vụ'),
            onPressed: (_loading || _saving || _seasonId == null)
                ? null
                : _submit,
          ),
        ],
      ),
    );
  }
}

class _HarvestBatchesDialog extends StatefulWidget {
  final String zoneId;
  final String zoneName;
  final double areaM2;
  final String cropLabel;
  final Map<String, dynamic> season;
  final bool isOwner;

  const _HarvestBatchesDialog({
    required this.zoneId,
    required this.zoneName,
    required this.areaM2,
    required this.cropLabel,
    required this.season,
    required this.isOwner,
  });

  @override
  State<_HarvestBatchesDialog> createState() => _HarvestBatchesDialogState();
}

class _HarvestBatchesDialogState extends State<_HarvestBatchesDialog> {
  final _kgC = TextEditingController();
  final _notesC = TextEditingController();
  Map<String, dynamic>? _view;
  bool _loading = true;
  bool _saving = false;
  bool _changed = false;
  String? _error;
  String? _quality;
  String? _editingId;
  late DateTime _date;
  late final DateTime _today;
  late final DateTime _firstDate;

  String? get _seasonId => harvestSeasonId(widget.season);
  bool get _running =>
      '${_view?['seasonStatus'] ?? widget.season['status']}' == 'InProgress';
  bool get _canAdd => _view?['canAdd'] == true;
  double? get _total => (_view?['totalKg'] as num?)?.toDouble();
  List<Map<String, dynamic>> get _batches => [
    for (final b in (_view?['batches'] as List? ?? const []))
      if (b is Map) Map<String, dynamic>.from(b),
  ];

  bool _isLockedApprovedTaskBatch(Map<String, dynamic> b) {
    if (widget.isOwner) return false;
    final taskId = '${b['farmTaskId'] ?? ''}'.trim();
    if (taskId.isEmpty) return false;
    final fp = context.read<FarmProvider>();
    final recordedById = '${b['recordedByUserId'] ?? ''}'.trim();
    for (final t in fp.tasks) {
      if (t.taskId != taskId) continue;
      if (t.status.toLowerCase() == 'approved') return true;
      for (final a in t.assignments) {
        if ((recordedById.isEmpty || a.farmerId == recordedById) &&
            a.status.toLowerCase() == 'approved') {
          return true;
        }
      }
    }
    return false;
  }

  @override
  void initState() {
    super.initState();
    _today = DateUtils.dateOnly(DateTime.now());
    final parsedStart = DateTime.tryParse(
      '${widget.season['startDate'] ?? ''}',
    );
    final start = parsedStart == null
        ? null
        : DateUtils.dateOnly(parsedStart.toLocal());
    _firstDate = start == null || start.isAfter(_today)
        ? DateTime(2020)
        : start;
    _date = _today;
    _load();
  }

  @override
  void dispose() {
    _kgC.dispose();
    _notesC.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final id = _seasonId;
    if (id == null) {
      setState(() {
        _loading = false;
        _error = 'Zone chưa có vụ trồng nên chưa ghi được sản lượng.';
      });
      return;
    }
    try {
      final v = await CropApi.getSeasonHarvests(widget.zoneId, id);
      if (mounted)
        setState(() {
          _view = v;
          _loading = false;
        });
    } catch (e) {
      if (mounted)
        setState(() {
          _loading = false;
          _error = userFacingError(e);
        });
    }
  }

  void _resetForm() {
    _editingId = null;
    _kgC.clear();
    _notesC.clear();
    _quality = null;
    _date = _today;
  }

  void _edit(Map<String, dynamic> b) {
    setState(() {
      _editingId = '${b['batchId']}';
      _kgC.text = '${b['quantityKg']}';
      _notesC.text = '${b['notes'] ?? ''}';
      final q = '${b['qualityGrade'] ?? ''}';
      _quality = harvestQualityGrades.contains(q) ? q : null;
      _date = DateTime.tryParse('${b['harvestDate']}') ?? _today;
      _error = null;
    });
  }

  Future<void> _save() async {
    final v = double.tryParse(_kgC.text.trim().replaceAll(',', '.'));
    if (v == null || !v.isFinite || v < 0.01 || v > 999999999) {
      setState(
        () => _error = 'Nhập số kg lớn hơn 0 (từ 0,01 đến 999.999.999 kg).',
      );
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final next = await CropApi.saveSeasonHarvest(
        widget.zoneId,
        _seasonId!,
        batchId: _editingId,
        harvestDate: _date,
        quantityKg: v,
        qualityGrade: _quality,
        notes: _notesC.text.trim(),
      );
      if (!mounted) return;
      setState(() {
        _view = next;
        _changed = true;
        _saving = false;
        _resetForm();
      });
    } catch (e) {
      if (mounted)
        setState(() {
          _saving = false;
          _error = userFacingError(e);
        });
    }
  }

  Future<void> _delete(Map<String, dynamic> b) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Xóa đợt thu hoạch?'),
        content: Text(
          'Đợt ${harvestDayLabel(b['harvestDate'])} (${fmtKg(b['quantityKg'] as num? ?? 0)} kg). Tổng sản lượng sẽ được tính lại; lịch sử mùa vụ vẫn ghi lại lần xóa.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: const Text('Hủy'),
          ),
          FilledButton(
            key: const Key('harvest_delete_confirm'),
            onPressed: () => Navigator.pop(c, true),
            child: const Text('Xóa'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final next = await CropApi.deleteSeasonHarvest(
        widget.zoneId,
        _seasonId!,
        '${b['batchId']}',
      );
      if (!mounted) return;
      setState(() {
        _view = next;
        _changed = true;
        _saving = false;
        if (_editingId == '${b['batchId']}') _resetForm();
      });
    } catch (e) {
      if (mounted)
        setState(() {
          _saving = false;
          _error = userFacingError(e);
        });
    }
  }

  Future<void> _close() async {
    var minEnd = _firstDate;
    for (final b in _batches) {
      final raw = '${b['harvestDate'] ?? ''}'.trim();
      final parsed = DateTime.tryParse(raw);
      if (parsed != null) {
        final d = DateTime(parsed.year, parsed.month, parsed.day);
        if (d.isAfter(minEnd)) minEnd = d;
      }
    }
    if (minEnd.isAfter(_today)) minEnd = _today;
    var endDate = _today;
    var closeNotes = '';
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, setLocal) => AlertDialog(
          title: const Text('Kết thúc vụ?'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Chốt tổng sản lượng ${fmtKg(_total ?? 0)} kg. Vụ đã kết thúc không mở lại được; lịch tưới gắn vụ sẽ được lưu trữ và cảnh báo đang mở sẽ tự đóng. Lưu ý hoàn tất các công việc đang mở của vụ trước khi đóng.',
                ),
                const SizedBox(height: 10),
                OutlinedButton.icon(
                  icon: const Icon(Icons.event, size: 18),
                  label: Text('Ngày kết thúc: ${_vnDay(endDate)}'),
                  onPressed: () async {
                    final picked = await showDatePicker(
                      context: c,
                      initialDate: endDate.isBefore(minEnd) ? minEnd : endDate,
                      firstDate: minEnd,
                      lastDate: _today,
                    );
                    if (picked != null && c.mounted) {
                      setLocal(() => endDate = picked);
                    }
                  },
                ),
                const SizedBox(height: 10),
                TextField(
                  maxLines: 2,
                  onChanged: (v) => closeNotes = v,
                  decoration: const InputDecoration(
                    labelText: 'Ghi chú kết thúc vụ (tùy chọn)',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(c, false),
              child: const Text('Hủy'),
            ),
            FilledButton(
              key: const Key('yield_close_confirm'),
              onPressed: () => Navigator.pop(c, true),
              child: const Text('Kết thúc vụ'),
            ),
          ],
        ),
      ),
    );
    final trimmedNotes = closeNotes.trim();
    if (confirmed != true || !mounted) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await CropApi.closeSeason(
        widget.zoneId,
        _seasonId!,
        actualEndDate: endDate,
        actualYieldKg: _total,
        notes: trimmedNotes.isEmpty ? null : trimmedNotes,
      );
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted)
        setState(() {
          _saving = false;
          _error = userFacingError(e);
        });
    }
  }

  @override
  Widget build(BuildContext context) {
    const muted = TextStyle(fontSize: 11, color: Color(0xFF64748B));
    final total = _total;
    final byQuality = [
      for (final q in (_view?['byQuality'] as List? ?? const []))
        if (q is Map) Map<String, dynamic>.from(q),
    ];
    return PopScope(
      canPop: !_saving,
      child: AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        scrollable: true,
        title: Text(
          'Sản lượng thu hoạch · ${widget.zoneName}',
          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
        ),
        content: _loading
            ? const Padding(
                padding: EdgeInsets.all(16),
                child: Center(child: CircularProgressIndicator()),
              )
            : Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: const Color(0xFFECFDF5),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: const Color(0xFFA7F3D0)),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Vụ: ${widget.season['name'] ?? '—'} · ${widget.cropLabel}',
                          style: const TextStyle(fontSize: 12),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          total == null
                              ? 'Chưa có đợt thu hoạch'
                              : 'Tổng: ${fmtKg(total)} kg (${_batches.length} đợt)',
                          key: const Key('harvest_total'),
                          style: const TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.bold,
                            color: Color(0xFF065F46),
                          ),
                        ),
                        if (total != null)
                          Text(
                            '≈ ${(total / 1000).toStringAsFixed(2)} tấn · Năng suất: ${yieldPerM2(total, widget.areaM2).toStringAsFixed(2)} kg/m²',
                            style: muted,
                          ),
                      ],
                    ),
                  ),
                  if (byQuality.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      children: [
                        for (final q in byQuality)
                          Chip(
                            visualDensity: VisualDensity.compact,
                            label: Text(
                              '${(q['qualityGrade'] ?? '').toString().isEmpty ? 'Chưa phân loại' : q['qualityGrade']}: ${fmtKg(q['quantityKg'] as num? ?? 0)} kg',
                              style: const TextStyle(fontSize: 11),
                            ),
                          ),
                      ],
                    ),
                  ],
                  const SizedBox(height: 8),
                  for (final b in _batches)
                    Container(
                      margin: const EdgeInsets.only(bottom: 6),
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: _editingId == '${b['batchId']}'
                            ? const Color(0xFFFFFBEB)
                            : const Color(0xFFF8FAFC),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: const Color(0xFFE2E8F0)),
                      ),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  '${harvestDayLabel(b['harvestDate'])} · ${fmtKg(b['quantityKg'] as num? ?? 0)} kg',
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w600,
                                    fontSize: 13,
                                  ),
                                ),
                                Text(
                                  [
                                    (b['qualityGrade'] ?? '').toString().isEmpty
                                        ? 'Chưa phân loại'
                                        : '${b['qualityGrade']}',
                                    if ((b['recordedByName'] ?? '')
                                        .toString()
                                        .isNotEmpty)
                                      'Ghi bởi ${b['recordedByName']}',
                                    if ((b['farmTaskTitle'] ?? '')
                                        .toString()
                                        .isNotEmpty)
                                      'Từ việc “${b['farmTaskTitle']}”',
                                  ].join(' · '),
                                  style: muted,
                                ),
                                if ((b['notes'] ?? '').toString().isNotEmpty)
                                  Text(
                                    '${b['notes']}',
                                    style: const TextStyle(fontSize: 12),
                                  ),
                              ],
                            ),
                          ),
                          if (_isLockedApprovedTaskBatch(b))
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 4,
                              ),
                              decoration: BoxDecoration(
                                color: const Color(0xFFECFDF5),
                                borderRadius: BorderRadius.circular(999),
                                border: Border.all(
                                  color: const Color(0xFFA7F3D0),
                                ),
                              ),
                              child: const Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    Icons.lock_outline_rounded,
                                    size: 12,
                                    color: Color(0xFF047857),
                                  ),
                                  SizedBox(width: 4),
                                  Text(
                                    'Đã duyệt',
                                    style: TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w700,
                                      color: Color(0xFF047857),
                                    ),
                                  ),
                                ],
                              ),
                            )
                          else if (b['canEdit'] == true) ...[
                            IconButton(
                              tooltip: 'Sửa đợt',
                              visualDensity: VisualDensity.compact,
                              icon: const Icon(Icons.edit_outlined, size: 18),
                              onPressed: _saving ? null : () => _edit(b),
                            ),
                            IconButton(
                              tooltip: 'Xóa đợt',
                              visualDensity: VisualDensity.compact,
                              icon: const Icon(
                                Icons.delete_outline,
                                size: 18,
                                color: Color(0xFFDC2626),
                              ),
                              onPressed: _saving ? null : () => _delete(b),
                            ),
                          ],
                        ],
                      ),
                    ),
                  if (_view != null && !_canAdd)
                    Text(
                      _view?['seasonStatus'] == 'Completed'
                          ? 'Vụ đã kết thúc: chỉ chủ trang trại được sửa sản lượng.'
                          : 'Vụ này không ghi sản lượng (vụ dự kiến hoặc đã hủy).',
                      style: const TextStyle(fontSize: 12),
                    ),
                  if (_canAdd) ...[
                    const Divider(height: 20),
                    Text(
                      _editingId == null
                          ? 'Thêm đợt thu hoạch'
                          : 'Sửa đợt thu hoạch',
                      style: const TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 13,
                      ),
                    ),
                    const SizedBox(height: 8),
                    OutlinedButton.icon(
                      key: const Key('yield_date'),
                      icon: const Icon(Icons.event, size: 18),
                      label: Text('Ngày thu hoạch: ${_vnDay(_date)}'),
                      onPressed: () async {
                        final clampedInitial = _date.isBefore(_firstDate)
                            ? _firstDate
                            : (_date.isAfter(_today) ? _today : _date);
                        final picked = await showDatePicker(
                          context: context,
                          initialDate: clampedInitial,
                          firstDate: _firstDate,
                          lastDate: _today,
                        );
                        if (picked != null && mounted)
                          setState(() => _date = picked);
                      },
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      key: const Key('yield_kg'),
                      controller: _kgC,
                      onChanged: (_) => setState(() => _error = null),
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      decoration: InputDecoration(
                        labelText: 'Số kg của đợt *',
                        hintText: 'VD: 120',
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(10),
                        ),
                      ),
                    ),
                    const SizedBox(height: 8),
                    DropdownButtonFormField<String>(
                      key: ValueKey(
                        'yield_quality_${_editingId ?? 'new'}_$_quality',
                      ),
                      isExpanded: true,
                      initialValue: _quality,
                      decoration: InputDecoration(
                        labelText: 'Phân loại chất lượng',
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(10),
                        ),
                      ),
                      items: [
                        for (final g in harvestQualityGrades)
                          DropdownMenuItem(
                            value: g,
                            child: Text(
                              g,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(fontSize: 13),
                            ),
                          ),
                      ],
                      onChanged: (v) => setState(() => _quality = v),
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      key: const Key('yield_notes'),
                      controller: _notesC,
                      maxLines: 2,
                      maxLength: 900,
                      decoration: InputDecoration(
                        labelText: 'Ghi chú',
                        hintText: 'Luống, độ ngọt, đối tác thu mua...',
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(10),
                        ),
                      ),
                    ),
                  ],
                  if (_error != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Text(
                        _error!,
                        style: const TextStyle(
                          color: Color(0xFFDC2626),
                          fontSize: 12,
                        ),
                      ),
                    ),
                ],
              ),
        actions: [
          TextButton(
            onPressed: _saving ? null : () => Navigator.pop(context, _changed),
            child: const Text('Đóng'),
          ),
          if (_editingId != null)
            TextButton(
              onPressed: _saving ? null : () => setState(_resetForm),
              child: const Text('Hủy sửa'),
            ),
          if (_running && widget.isOwner && _view != null)
            OutlinedButton(
              key: const Key('yield_close'),
              onPressed: _saving ? null : _close,
              child: const Text('Kết thúc vụ'),
            ),
          if (_canAdd)
            FilledButton.icon(
              style: FilledButton.styleFrom(
                backgroundColor: const Color(0xFF047857),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
              key: const Key('yield_save'),
              icon: Icon(
                _editingId == null ? Icons.add : Icons.save_outlined,
                size: 16,
              ),
              label: Text(
                _saving
                    ? 'Đang lưu...'
                    : _editingId == null
                    ? 'Thêm đợt'
                    : 'Lưu đợt',
              ),
              onPressed: _saving ? null : _save,
            ),
        ],
      ),
    );
  }
}
