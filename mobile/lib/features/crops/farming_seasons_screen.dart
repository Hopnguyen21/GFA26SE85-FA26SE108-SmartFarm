import 'package:flutter/material.dart';
import '../../core/services/api_service.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/haptics.dart';
import '../../core/utils/user_error.dart';
import '../../core/widgets/shimmer_loading.dart';

const _manualZoneCropMarker = '[DANH_SACH_ZONE_CAY]';

class ManualZoneCropEntry {
  String zoneName;
  String crops;
  String note;

  ManualZoneCropEntry({
    this.zoneName = '',
    this.crops = '',
    this.note = '',
  });
}

({String summary, List<ManualZoneCropEntry> entries})
parseFarmingSeasonDescription(String? raw) {
  final text = (raw ?? '').trim();
  if (text.isEmpty) {
    return (summary: '', entries: const <ManualZoneCropEntry>[]);
  }
  final idx = text.indexOf(_manualZoneCropMarker);
  if (idx == -1) {
    return (summary: text, entries: const <ManualZoneCropEntry>[]);
  }
  final summary = text.substring(0, idx).trim();
  final block = text.substring(idx + _manualZoneCropMarker.length).trim();
  final entries = <ManualZoneCropEntry>[];
  for (final line in block.split(RegExp(r'\r?\n'))) {
    final cleaned = line.replaceFirst(RegExp(r'^[-•*]\s*'), '').trim();
    if (cleaned.isEmpty) continue;
    final parts = cleaned.split('|').map((p) => p.trim()).toList();
    final zoneName = parts.isNotEmpty ? parts[0] : '';
    final crops = parts.length > 1 ? parts[1] : '';
    final note = parts.length > 2 ? parts.sublist(2).join(' / ').trim() : '';
    if (zoneName.isNotEmpty || crops.isNotEmpty) {
      entries.add(
        ManualZoneCropEntry(zoneName: zoneName, crops: crops, note: note),
      );
    }
  }
  return (summary: summary, entries: entries);
}

String serializeFarmingSeasonDescription(
  String summary,
  List<ManualZoneCropEntry> entries,
) {
  final cleanSummary = summary.trim();
  String cleanField(String v) => v
      .replaceAll(RegExp(r'[\r\n|]+'), ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
  final valid = entries
      .map(
        (e) => ManualZoneCropEntry(
          zoneName: cleanField(e.zoneName),
          crops: cleanField(e.crops),
          note: cleanField(e.note),
        ),
      )
      .where((e) => e.zoneName.isNotEmpty || e.crops.isNotEmpty)
      .toList();
  if (valid.isEmpty) return cleanSummary;
  final lines = valid.map(
    (e) => e.note.isNotEmpty
        ? '- ${e.zoneName} | ${e.crops} | ${e.note}'
        : '- ${e.zoneName} | ${e.crops}',
  );
  return cleanSummary.isNotEmpty
      ? '$cleanSummary\n\n$_manualZoneCropMarker\n${lines.join('\n')}'
      : '$_manualZoneCropMarker\n${lines.join('\n')}';
}

String _formatVnDate(dynamic iso) {
  final s = '${iso ?? ''}'.trim();
  if (s.isEmpty) return '—';
  final m = RegExp(r'^(\d{4})-(\d{2})-(\d{2})').firstMatch(s);
  return m != null ? '${m.group(3)}/${m.group(2)}/${m.group(1)}' : s;
}

int? _durationDays(dynamic startIso, dynamic endIso) {
  final s = DateTime.tryParse('${startIso ?? ''}');
  final e = DateTime.tryParse('${endIso ?? ''}');
  if (s == null || e == null) return null;
  final diff = e.difference(s).inDays;
  return diff > 0 ? diff : null;
}

/// Màn hình sổ ghi chép Vụ mùa chung (FarmingSeason) độc lập với đợt trồng của từng Zone.
/// Đồng bộ định dạng `[DANH_SACH_ZONE_CAY]` với Web để xem và sửa đồng nhất hai chiều.
class FarmingSeasonsScreen extends StatefulWidget {
  const FarmingSeasonsScreen({super.key});

  @override
  State<FarmingSeasonsScreen> createState() => _FarmingSeasonsScreenState();
}

class _FarmingSeasonsScreenState extends State<FarmingSeasonsScreen> {
  List<Map<String, dynamic>> _seasons = [];
  bool _loading = true;
  String? _error;
  String _search = '';
  String _statusFilter = 'ALL';
  final _searchCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final list = await CropApi.getFarmingSeasons();
      if (!mounted) return;
      setState(() {
        _seasons = list;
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

  List<Map<String, dynamic>> get _filtered {
    final q = _search.trim().toLowerCase();
    return _seasons.where((s) {
      final st = '${s['status'] ?? ''}'.toLowerCase();
      if (_statusFilter != 'ALL' && st != _statusFilter.toLowerCase()) {
        return false;
      }
      if (q.isNotEmpty) {
        final parsed = parseFarmingSeasonDescription(
          s['description']?.toString(),
        );
        final entriesText = parsed.entries
            .map((e) => '${e.zoneName} ${e.crops} ${e.note}')
            .join(' ');
        final hay =
            '${s['name'] ?? ''} ${s['code'] ?? ''} ${parsed.summary} $entriesText'
                .toLowerCase();
        if (!hay.contains(q)) return false;
      }
      return true;
    }).toList();
  }

  Future<void> _openForm([Map<String, dynamic>? existing]) async {
    final saved = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (_) => Padding(
        padding: EdgeInsets.only(
          bottom: MediaQuery.of(context).viewInsets.bottom,
        ),
        child: _FarmingSeasonFormSheet(existing: existing),
      ),
    );
    if (saved == true && mounted) {
      await _load();
    }
  }

  Future<void> _archiveSeason(Map<String, dynamic> s) async {
    final id = '${s['id'] ?? ''}'.trim();
    if (id.isEmpty) return;
    final name = '${s['name'] ?? 'Vụ mùa'}';
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Lưu trữ vụ mùa?', style: TextStyle(fontSize: 16)),
        content: Text(
          'Bạn có chắc muốn lưu trữ vụ mùa "$name"?',
          style: const TextStyle(fontSize: 13),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Hủy'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: const Color(0xFFDC2626),
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Lưu trữ'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    try {
      await CropApi.deleteFarmingSeason(id);
      AppHaptics.success();
      if (!mounted) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text('Đã lưu trữ vụ mùa "$name".')));
      await _load();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(userFacingError(e)),
            backgroundColor: const Color(0xFFDC2626),
          ),
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final items = _filtered;
    return Scaffold(
      backgroundColor: AppColors.farmCanvas,
      appBar: AppBar(
        title: const Text(
          'Vụ mùa chung',
          style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
        ),
        backgroundColor: AppColors.primary,
        foregroundColor: Colors.white,
        elevation: 0,
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _openForm(),
        backgroundColor: AppColors.primary,
        foregroundColor: Colors.white,
        icon: const Icon(Icons.add),
        label: const Text('Tạo vụ mùa'),
      ),
      body: RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(14, 14, 14, 88),
          children: [
            // Thanh tìm kiếm & lọc trạng thái
            TextField(
              controller: _searchCtrl,
              onChanged: (v) => setState(() => _search = v),
              decoration: InputDecoration(
                hintText: 'Tìm tên vụ, Zone hoặc cây trồng...',
                prefixIcon: const Icon(Icons.search, size: 20),
                suffixIcon: _search.isNotEmpty
                    ? IconButton(
                        icon: const Icon(Icons.clear, size: 18),
                        onPressed: () {
                          _searchCtrl.clear();
                          setState(() => _search = '');
                        },
                      )
                    : null,
                filled: true,
                fillColor: Colors.white,
                isDense: true,
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 11,
                ),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: const BorderSide(color: Color(0xFFE2E8F0)),
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: const BorderSide(color: Color(0xFFE2E8F0)),
                ),
              ),
            ),
            const SizedBox(height: 10),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  for (final opt in const [
                    ('ALL', 'Tất cả'),
                    ('Active', 'Đang diễn ra'),
                    ('Upcoming', 'Sắp tới'),
                    ('Completed', 'Đã hoàn thành'),
                  ])
                    Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: Builder(
                        builder: (_) {
                          final count = opt.$1 == 'ALL'
                              ? _seasons.length
                              : _seasons
                                    .where(
                                      (s) =>
                                          '${s['status'] ?? ''}'
                                              .toLowerCase() ==
                                          opt.$1.toLowerCase(),
                                    )
                                    .length;
                          final selected = _statusFilter == opt.$1;
                          return ChoiceChip(
                            label: Text(
                              '${opt.$2} ($count)',
                              style: TextStyle(
                                fontSize: 12.5,
                                fontWeight: selected
                                    ? FontWeight.w700
                                    : FontWeight.w500,
                                color: selected
                                    ? const Color(0xFF065F46)
                                    : const Color(0xFF334155),
                              ),
                            ),
                            selected: selected,
                            selectedColor: const Color(0xFFD1FAE5),
                            backgroundColor: Colors.white,
                            side: BorderSide(
                              color: selected
                                  ? const Color(0xFF10B981)
                                  : const Color(0xFFE2E8F0),
                            ),
                            materialTapTargetSize:
                                MaterialTapTargetSize.padded,
                            onSelected: (_) {
                              AppHaptics.selection();
                              setState(() => _statusFilter = opt.$1);
                            },
                          );
                        },
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            if (_loading)
              const _SeasonListSkeleton()
            else if (_error != null)
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: const Color(0xFFFECACA)),
                ),
                child: Column(
                  children: [
                    Text(
                      _error!,
                      style: const TextStyle(
                        color: Color(0xFFB91C1C),
                        fontSize: 13,
                      ),
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 10),
                    OutlinedButton(
                      onPressed: _load,
                      child: const Text('Thử lại'),
                    ),
                  ],
                ),
              )
            else if (items.isEmpty)
              Container(
                padding: const EdgeInsets.all(24),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: const Color(0xFFE2E8F0)),
                ),
                child: const Column(
                  children: [
                    Icon(
                      Icons.calendar_month_outlined,
                      size: 36,
                      color: Color(0xFF94A3B8),
                    ),
                    SizedBox(height: 8),
                    Text(
                      'Chưa có vụ mùa phù hợp',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: Color(0xFF334155),
                      ),
                    ),
                    SizedBox(height: 4),
                    Text(
                      'Bấm "Tạo vụ mùa" để tự ghi chép thời vụ và danh sách cây trồng theo Zone.',
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 12, color: Color(0xFF64748B)),
                    ),
                  ],
                ),
              )
            else
              for (final s in items) ...[
                _SeasonCard(
                  season: s,
                  onEdit: () => _openForm(s),
                  onArchive: () => _archiveSeason(s),
                ),
                const SizedBox(height: 12),
              ],
          ],
        ),
      ),
    );
  }
}

class _SeasonCard extends StatelessWidget {
  final Map<String, dynamic> season;
  final VoidCallback onEdit;
  final VoidCallback onArchive;

  const _SeasonCard({
    required this.season,
    required this.onEdit,
    required this.onArchive,
  });

  (String label, Color bg, Color fg, Color dot) _statusStyle(String raw) {
    switch (raw.toLowerCase()) {
      case 'active':
        return (
          'Đang diễn ra',
          const Color(0xFFECFDF5),
          const Color(0xFF065F46),
          const Color(0xFF10B981),
        );
      case 'upcoming':
        return (
          'Sắp tới',
          const Color(0xFFF0F9FF),
          const Color(0xFF075985),
          const Color(0xFF0EA5E9),
        );
      case 'completed':
        return (
          'Đã hoàn thành',
          const Color(0xFFF1F5F9),
          const Color(0xFF334155),
          const Color(0xFF64748B),
        );
      default:
        return (
          raw.isEmpty ? '—' : raw,
          const Color(0xFFF1F5F9),
          const Color(0xFF334155),
          const Color(0xFF94A3B8),
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final name = '${season['name'] ?? 'Vụ mùa'}';
    final year = season['year'];
    final status = _statusStyle('${season['status'] ?? ''}');
    final parsed = parseFarmingSeasonDescription(
      season['description']?.toString(),
    );
    final days = _durationDays(season['startDate'], season['endDate']);

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFE2E8F0)),
        boxShadow: const [
          BoxShadow(
            color: Color(0x0A0F172A),
            blurRadius: 8,
            offset: Offset(0, 2),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (year != null)
                      Container(
                        margin: const EdgeInsets.only(bottom: 6),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: const Color(0xFFECFDF5),
                          borderRadius: BorderRadius.circular(6),
                          border: Border.all(color: const Color(0xFFA7F3D0)),
                        ),
                        child: Text(
                          'Năm $year',
                          style: const TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            color: Color(0xFF065F46),
                          ),
                        ),
                      ),
                    Text(
                      name,
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        color: Color(0xFF0F172A),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 4,
                ),
                decoration: BoxDecoration(
                  color: status.$2,
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(color: status.$4.withValues(alpha: 0.35)),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 6,
                      height: 6,
                      decoration: BoxDecoration(
                        color: status.$4,
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 6),
                    Text(
                      status.$1,
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: status.$3,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          if (parsed.summary.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(
              parsed.summary,
              style: const TextStyle(
                fontSize: 12.5,
                color: Color(0xFF475569),
                height: 1.4,
              ),
            ),
          ],
          const SizedBox(height: 10),
          // Thanh thời gian tham khảo
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            decoration: BoxDecoration(
              color: const Color(0xFFF8FAFC),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: const Color(0xFFE2E8F0)),
            ),
            child: Row(
              children: [
                const Icon(
                  Icons.calendar_today_outlined,
                  size: 14,
                  color: Color(0xFF059669),
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    '${_formatVnDate(season['startDate'])} → ${_formatVnDate(season['endDate'])}',
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: Color(0xFF334155),
                    ),
                  ),
                ),
                if (days != null)
                  Text(
                    '$days ngày',
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: Color(0xFF475569),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          // Danh sách cây trồng theo Zone (tự ghi chép)
          Row(
            children: [
              const Icon(Icons.eco_outlined, size: 15, color: Color(0xFF059669)),
              const SizedBox(width: 6),
              const Text(
                'Danh sách cây trồng theo Zone',
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                  color: Color(0xFF1E293B),
                ),
              ),
              const SizedBox(width: 6),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                decoration: BoxDecoration(
                  color: const Color(0xFFECFDF5),
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  '${parsed.entries.length}',
                  style: const TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: Color(0xFF065F46),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          if (parsed.entries.isEmpty)
            InkWell(
              onTap: () {
                AppHaptics.selection();
                onEdit();
              },
              borderRadius: BorderRadius.circular(12),
              child: Container(
                width: double.infinity,
                constraints: const BoxConstraints(minHeight: 44),
                alignment: Alignment.center,
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 10,
                ),
                decoration: BoxDecoration(
                  color: const Color(0xFFF8FAFC),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: const Color(0xFFCBD5E1)),
                ),
                child: const Text(
                  '+ Chưa có ghi chép — chạm để thêm Zone & cây trồng',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 12.5,
                    color: Color(0xFF334155),
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            )
          else
            Column(
              children: [
                for (final entry in parsed.entries)
                  Container(
                    width: double.infinity,
                    margin: const EdgeInsets.only(bottom: 8),
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: const Color(0xFFF8FAFC),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: const Color(0xFFE2E8F0)),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            const Icon(
                              Icons.location_on_outlined,
                              size: 14,
                              color: Color(0xFF059669),
                            ),
                            const SizedBox(width: 4),
                            Expanded(
                              child: Text(
                                entry.zoneName.isNotEmpty
                                    ? entry.zoneName
                                    : 'Zone chưa đặt tên',
                                style: const TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w700,
                                  color: Color(0xFF0F172A),
                                ),
                              ),
                            ),
                            if (entry.note.isNotEmpty)
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 7,
                                  vertical: 2,
                                ),
                                decoration: BoxDecoration(
                                  color: Colors.white,
                                  borderRadius: BorderRadius.circular(6),
                                  border: Border.all(
                                    color: const Color(0xFFE2E8F0),
                                  ),
                                ),
                                child: Text(
                                  entry.note,
                                  style: const TextStyle(
                                    fontSize: 11,
                                    color: Color(0xFF475569),
                                    fontWeight: FontWeight.w500,
                                  ),
                                ),
                              ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          children: [
                            for (final crop in entry.crops
                                .split(RegExp(r'[,;]+'))
                                .map((c) => c.trim())
                                .where((c) => c.isNotEmpty))
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 3,
                                ),
                                decoration: BoxDecoration(
                                  color: const Color(0xFFECFDF5),
                                  borderRadius: BorderRadius.circular(999),
                                  border: Border.all(
                                    color: const Color(0xFFA7F3D0),
                                  ),
                                ),
                                child: Text(
                                  crop,
                                  style: const TextStyle(
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w600,
                                    color: Color(0xFF065F46),
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          const Divider(height: 20, color: Color(0xFFF1F5F9)),
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              OutlinedButton.icon(
                onPressed: () {
                  AppHaptics.light();
                  onEdit();
                },
                icon: const Icon(Icons.edit_outlined, size: 16),
                label: const Text('Sửa ghi chép'),
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size(44, 44),
                  foregroundColor: const Color(0xFF1E293B),
                  side: const BorderSide(color: Color(0xFFCBD5E1)),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 10,
                  ),
                  textStyle: const TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              const SizedBox(width: 10),
              TextButton.icon(
                onPressed: () {
                  AppHaptics.light();
                  onArchive();
                },
                icon: const Icon(Icons.delete_outline, size: 16),
                label: const Text('Lưu trữ'),
                style: TextButton.styleFrom(
                  minimumSize: const Size(44, 44),
                  foregroundColor: const Color(0xFFDC2626),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 10,
                  ),
                  textStyle: const TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _EntryControllers {
  final TextEditingController zone;
  final TextEditingController crops;
  final TextEditingController note;

  _EntryControllers({String zone = '', String crops = '', String note = ''})
    : zone = TextEditingController(text: zone),
      crops = TextEditingController(text: crops),
      note = TextEditingController(text: note);

  void dispose() {
    zone.dispose();
    crops.dispose();
    note.dispose();
  }
}

class _FarmingSeasonFormSheet extends StatefulWidget {
  final Map<String, dynamic>? existing;
  const _FarmingSeasonFormSheet({this.existing});

  @override
  State<_FarmingSeasonFormSheet> createState() =>
      _FarmingSeasonFormSheetState();
}

class _FarmingSeasonFormSheetState extends State<_FarmingSeasonFormSheet> {
  final _nameCtrl = TextEditingController();
  final _yearCtrl = TextEditingController();
  final _descCtrl = TextEditingController();
  final List<_EntryControllers> _rows = [];
  DateTime _start = DateUtils.dateOnly(DateTime.now());
  DateTime _end = DateUtils.dateOnly(
    DateTime.now(),
  ).add(const Duration(days: 120));
  String _status = 'Active';
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    final e = widget.existing;
    if (e != null) {
      _nameCtrl.text = '${e['name'] ?? ''}';
      _yearCtrl.text = '${e['year'] ?? _start.year}';
      _start = DateTime.tryParse('${e['startDate'] ?? ''}') ?? _start;
      _end = DateTime.tryParse('${e['endDate'] ?? ''}') ?? _end;
      final stLower = '${e['status'] ?? 'Active'}'.trim().toLowerCase();
      _status = switch (stLower) {
        'upcoming' => 'Upcoming',
        'completed' => 'Completed',
        _ => 'Active',
      };
      final parsed = parseFarmingSeasonDescription(
        e['description']?.toString(),
      );
      _descCtrl.text = parsed.summary;
      for (final entry in parsed.entries) {
        _rows.add(
          _EntryControllers(
            zone: entry.zoneName,
            crops: entry.crops,
            note: entry.note,
          ),
        );
      }
    } else {
      _yearCtrl.text = '${_start.year}';
      _rows.add(_EntryControllers());
    }
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _yearCtrl.dispose();
    _descCtrl.dispose();
    for (final r in _rows) {
      r.dispose();
    }
    super.dispose();
  }

  String _fmt(DateTime d) =>
      '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year}';

  Future<void> _pickDate(bool isStart) async {
    final picked = await showDatePicker(
      context: context,
      initialDate: isStart ? _start : _end,
      firstDate: DateTime(2020),
      lastDate: DateTime(2035),
    );
    if (picked == null || !mounted) return;
    setState(() {
      if (isStart) {
        _start = picked;
        _yearCtrl.text = '${picked.year}';
        if (!_end.isAfter(_start)) {
          _end = _start.add(const Duration(days: 120));
        }
      } else {
        _end = picked;
      }
    });
  }

  Future<void> _save() async {
    final name = _nameCtrl.text.trim();
    final year = int.tryParse(_yearCtrl.text.trim());
    if (name.isEmpty) {
      setState(() => _error = 'Vui lòng nhập tên vụ mùa.');
      return;
    }
    if (year == null || year < 2020 || year > 2035) {
      setState(() => _error = 'Năm canh tác không hợp lệ.');
      return;
    }
    if (!DateUtils.dateOnly(_end).isAfter(DateUtils.dateOnly(_start))) {
      setState(() => _error = 'Ngày kết thúc phải sau ngày bắt đầu.');
      return;
    }

    final entries = _rows
        .map(
          (r) => ManualZoneCropEntry(
            zoneName: r.zone.text,
            crops: r.crops.text,
            note: r.note.text,
          ),
        )
        .toList();
    final description = serializeFarmingSeasonDescription(
      _descCtrl.text,
      entries,
    );

    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final existing = widget.existing;
      if (existing != null) {
        await CropApi.updateFarmingSeason(
          '${existing['id']}',
          code: existing['code']?.toString(),
          name: name,
          year: year,
          startDate: _start,
          endDate: _end,
          description: description,
          status: _status,
        );
      } else {
        await CropApi.createFarmingSeason(
          name: name,
          year: year,
          startDate: _start,
          endDate: _end,
          description: description,
          status: _status,
        );
      }
      if (mounted) {
        AppHaptics.success();
        Navigator.pop(context, true);
      }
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
    final isEdit = widget.existing != null;
    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.of(context).size.height * 0.88,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // Drag handle + Pinned header
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 10, 8, 6),
              child: Column(
                children: [
                  Container(
                    width: 40,
                    height: 4,
                    margin: const EdgeInsets.only(bottom: 10),
                    decoration: BoxDecoration(
                      color: const Color(0xFFCBD5E1),
                      borderRadius: BorderRadius.circular(999),
                    ),
                  ),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          isEdit ? 'Chỉnh sửa vụ mùa' : 'Tạo vụ mùa chung mới',
                          style: const TextStyle(
                            fontSize: 16.5,
                            fontWeight: FontWeight.w700,
                            color: Color(0xFF0F172A),
                          ),
                        ),
                      ),
                      IconButton(
                        tooltip: 'Đóng',
                        constraints: const BoxConstraints(
                          minWidth: 44,
                          minHeight: 44,
                        ),
                        onPressed: _saving ? null : () => Navigator.pop(context),
                        icon: const Icon(Icons.close),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const Divider(height: 1, color: Color(0xFFE2E8F0)),
            // Scrollable form body
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (_error != null)
                      Container(
                        width: double.infinity,
                        margin: const EdgeInsets.only(bottom: 12),
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: const Color(0xFFFEF2F2),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: const Color(0xFFFECACA)),
                        ),
                        child: Text(
                          _error!,
                          style: const TextStyle(
                            color: Color(0xFFB91C1C),
                            fontSize: 12.5,
                          ),
                        ),
                      ),
                    TextField(
                      controller: _nameCtrl,
                      textInputAction: TextInputAction.next,
                      textCapitalization: TextCapitalization.sentences,
                      decoration: const InputDecoration(
                        labelText: 'Tên vụ mùa *',
                        hintText: 'VD: Vụ Đông - Xuân 2027',
                        border: OutlineInputBorder(),
                        isDense: true,
                      ),
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: _yearCtrl,
                            textInputAction: TextInputAction.next,
                            keyboardType: TextInputType.number,
                            decoration: const InputDecoration(
                              labelText: 'Năm *',
                              border: OutlineInputBorder(),
                              isDense: true,
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          flex: 2,
                          child: DropdownButtonFormField<String>(
                            initialValue: _status,
                            decoration: const InputDecoration(
                              labelText: 'Trạng thái',
                              border: OutlineInputBorder(),
                              isDense: true,
                            ),
                            items: const [
                              DropdownMenuItem(
                                value: 'Active',
                                child: Text('Đang diễn ra'),
                              ),
                              DropdownMenuItem(
                                value: 'Upcoming',
                                child: Text('Sắp tới'),
                              ),
                              DropdownMenuItem(
                                value: 'Completed',
                                child: Text('Đã hoàn thành'),
                              ),
                            ],
                            onChanged: (v) {
                              if (v != null) setState(() => _status = v);
                            },
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton.icon(
                            style: OutlinedButton.styleFrom(
                              minimumSize: const Size(0, 44),
                            ),
                            onPressed: () => _pickDate(true),
                            icon: const Icon(Icons.event, size: 16),
                            label: Text('Bắt đầu: ${_fmt(_start)}'),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: OutlinedButton.icon(
                            style: OutlinedButton.styleFrom(
                              minimumSize: const Size(0, 44),
                            ),
                            onPressed: () => _pickDate(false),
                            icon: const Icon(Icons.event_available, size: 16),
                            label: Text('Kết thúc: ${_fmt(_end)}'),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: _descCtrl,
                      maxLines: 2,
                      decoration: const InputDecoration(
                        labelText: 'Mô tả & ghi chú chung',
                        hintText: 'Đặc điểm thời tiết, kế hoạch luân canh...',
                        border: OutlineInputBorder(),
                        isDense: true,
                      ),
                    ),
                    const SizedBox(height: 14),
                    // Mục tự ghi danh sách Zone & Cây trồng
                    Container(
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
                              const Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      'Danh sách Zone & Cây trồng',
                                      style: TextStyle(
                                        fontSize: 13.5,
                                        fontWeight: FontWeight.w700,
                                        color: Color(0xFF0F172A),
                                      ),
                                    ),
                                    Text(
                                      'Tự ghi chép (ngăn cách cây bằng dấu phẩy)',
                                      style: TextStyle(
                                        fontSize: 11.5,
                                        color: Color(0xFF475569),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              FilledButton.icon(
                                onPressed: () {
                                  AppHaptics.light();
                                  setState(
                                    () => _rows.add(_EntryControllers()),
                                  );
                                },
                                style: FilledButton.styleFrom(
                                  minimumSize: const Size(44, 40),
                                  backgroundColor: AppColors.primary,
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 12,
                                    vertical: 8,
                                  ),
                                  textStyle: const TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                icon: const Icon(Icons.add, size: 16),
                                label: const Text('Thêm dòng'),
                              ),
                            ],
                          ),
                          const SizedBox(height: 10),
                          if (_rows.isEmpty)
                            const Padding(
                              padding: EdgeInsets.symmetric(vertical: 8),
                              child: Text(
                                'Chưa có dòng nào. Bấm "Thêm dòng" để tự ghi Zone và danh sách cây trồng.',
                                style: TextStyle(
                                  fontSize: 12,
                                  color: Color(0xFF475569),
                                  fontStyle: FontStyle.italic,
                                ),
                              ),
                            )
                          else
                            for (var i = 0; i < _rows.length; i++)
                              Container(
                                margin: const EdgeInsets.only(bottom: 10),
                                padding: const EdgeInsets.all(10),
                                decoration: BoxDecoration(
                                  color: Colors.white,
                                  borderRadius: BorderRadius.circular(12),
                                  border: Border.all(
                                    color: const Color(0xFFE2E8F0),
                                  ),
                                ),
                                child: Column(
                                  children: [
                                    Row(
                                      children: [
                                        Expanded(
                                          child: TextField(
                                            controller: _rows[i].zone,
                                            textInputAction:
                                                TextInputAction.next,
                                            decoration: InputDecoration(
                                              labelText: 'Tên Zone #${i + 1}',
                                              hintText: 'VD: Khu A - Lô 1',
                                              border:
                                                  const OutlineInputBorder(),
                                              isDense: true,
                                            ),
                                          ),
                                        ),
                                        const SizedBox(width: 4),
                                        IconButton(
                                          tooltip: 'Xóa dòng',
                                          constraints: const BoxConstraints(
                                            minWidth: 44,
                                            minHeight: 44,
                                          ),
                                          icon: const Icon(
                                            Icons.delete_outline,
                                            color: Color(0xFFDC2626),
                                            size: 20,
                                          ),
                                          onPressed: () {
                                            AppHaptics.light();
                                            final removed = _rows[i];
                                            setState(() {
                                              _rows.removeAt(i);
                                            });
                                            WidgetsBinding.instance
                                                .addPostFrameCallback(
                                                  (_) => removed.dispose(),
                                                );
                                          },
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: 8),
                                    TextField(
                                      controller: _rows[i].crops,
                                      textInputAction: TextInputAction.next,
                                      decoration: const InputDecoration(
                                        labelText: 'Danh sách cây trồng',
                                        hintText: 'VD: Dưa lưới, Xà lách',
                                        border: OutlineInputBorder(),
                                        isDense: true,
                                      ),
                                    ),
                                    const SizedBox(height: 8),
                                    TextField(
                                      controller: _rows[i].note,
                                      textInputAction: TextInputAction.done,
                                      decoration: const InputDecoration(
                                        labelText: 'Ghi chú (tùy chọn)',
                                        hintText: 'VD: 2 lứa, nhà kính',
                                        border: OutlineInputBorder(),
                                        isDense: true,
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
              ),
            ),
            // Pinned sticky footer actions
            const Divider(height: 1, color: Color(0xFFE2E8F0)),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
              child: Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size(0, 44),
                      ),
                      onPressed: _saving ? null : () => Navigator.pop(context),
                      child: const Text('Hủy'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    flex: 2,
                    child: FilledButton(
                      onPressed: _saving ? null : _save,
                      style: FilledButton.styleFrom(
                        minimumSize: const Size(0, 44),
                        backgroundColor: AppColors.primary,
                      ),
                      child: Text(
                        _saving
                            ? 'Đang lưu…'
                            : (isEdit ? 'Lưu thay đổi' : 'Tạo vụ mùa'),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SeasonListSkeleton extends StatelessWidget {
  const _SeasonListSkeleton();

  @override
  Widget build(BuildContext context) {
    Widget card() => Container(
      margin: const EdgeInsets.only(bottom: 12),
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
            children: [
              Container(
                width: 68,
                height: 20,
                decoration: BoxDecoration(
                  color: const Color(0xFFE2E8F0),
                  borderRadius: BorderRadius.circular(6),
                ),
              ),
              const Spacer(),
              Container(
                width: 88,
                height: 22,
                decoration: BoxDecoration(
                  color: const Color(0xFFE2E8F0),
                  borderRadius: BorderRadius.circular(999),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Container(
            width: 210,
            height: 16,
            decoration: BoxDecoration(
              color: const Color(0xFFE2E8F0),
              borderRadius: BorderRadius.circular(6),
            ),
          ),
          const SizedBox(height: 12),
          Container(
            width: double.infinity,
            height: 36,
            decoration: BoxDecoration(
              color: const Color(0xFFE2E8F0),
              borderRadius: BorderRadius.circular(10),
            ),
          ),
          const SizedBox(height: 12),
          Container(
            width: double.infinity,
            height: 58,
            decoration: BoxDecoration(
              color: const Color(0xFFE2E8F0),
              borderRadius: BorderRadius.circular(10),
            ),
          ),
        ],
      ),
    );

    return ShimmerLoading(
      child: Column(children: [card(), card()]),
    );
  }
}
