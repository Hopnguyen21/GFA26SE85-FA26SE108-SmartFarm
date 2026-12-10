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

/// Hộp thoại "Ghi nhận sản lượng & thu hoạch" (khớp modal của web): kg thực tế (+ tấn, kg/m²), ngày ghi nhận,
/// phân loại chất lượng, ghi chú. Lưu sản lượng và đóng vụ (chỉ Owner) là hai nút riêng. Trả về true nếu đã lưu.
Future<bool?> showHarvestYieldDialog(
  BuildContext context, {
  required String zoneId,
  required String zoneName,
  required double areaM2,
  required String cropLabel,
  required Map<String, dynamic> season,
}) {
  final seasonId = harvestSeasonId(season);
  final cached = harvestNotes(season);
  final running = '${season['status']}' == 'InProgress';
  final existing = season['actualYieldKg'];
  final kgC = TextEditingController(text: existing == null ? '' : '$existing');
  final notesC = TextEditingController(text: cached?.notes ?? '');
  String? quality = (cached?.quality ?? '').isEmpty ? null : cached!.quality;
  final today = DateUtils.dateOnly(DateTime.now());
  final start = DateTime.tryParse('${season['startDate'] ?? ''}');
  final firstDate = start == null || start.isAfter(today)
      ? DateTime(2020)
      : start;
  final previousDate = DateTime.tryParse('${season['actualEndDate'] ?? ''}');
  var date =
      previousDate != null &&
          !previousDate.isBefore(firstDate) &&
          !previousDate.isAfter(today)
      ? previousDate
      : today;
  final isOwner = context.read<FarmProvider>().currentRole == 'OWNER';
  // Vụ đã đóng chỉ chủ trang trại được sửa.
  final locked = !running && !isOwner;
  var saving = false;
  String? error;

  return showDialog<bool>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setLocal) {
        final kg = double.tryParse(kgC.text.trim().replaceAll(',', '.')) ?? 0;
        Future<void> submit({required bool close}) async {
          final raw = kgC.text.trim().replaceAll(',', '.');
          final v = double.tryParse(raw);
          // Nếu chỉ đóng vụ, gửi lại sản lượng đã ghi để API không đặt về null.
          if (!(close && raw.isEmpty) &&
              (v == null || !v.isFinite || v < 0 || v > 999999999)) {
            setLocal(
              () => error =
                  'Nhập sản lượng là số lớn hơn hoặc bằng 0 và tối đa 999.999.999 kg.',
            );
            return;
          }
          if (close) {
            final confirmed = await showDialog<bool>(
              context: ctx,
              builder: (c) => AlertDialog(
                title: const Text('Đóng vụ?'),
                content: Text(
                  'Ngày thu hoạch ${_vnDay(date)}. Vụ đã đóng không mở lại được. Bạn có thể kiểm tra lịch tưới còn bật trong tab Thiết bị.',
                ),
                actions: [
                  TextButton(
                    onPressed: () => Navigator.pop(c, false),
                    child: const Text('Hủy'),
                  ),
                  FilledButton(
                    key: const Key('yield_close_confirm'),
                    onPressed: () => Navigator.pop(c, true),
                    child: const Text('Đóng vụ'),
                  ),
                ],
              ),
            );
            if (confirmed != true || !ctx.mounted) return;
          }
          final note = notesC.text.trim();
          final notes = [
            if (quality != null) quality!,
            if (note.isNotEmpty) note,
          ].join(' - ');
          setLocal(() => saving = true);
          try {
            if (close) {
              await CropApi.closeSeason(
                zoneId,
                seasonId!,
                actualEndDate: date,
                actualYieldKg: v ?? double.tryParse('${existing ?? ''}'),
                notes: notes,
              );
            } else {
              await CropApi.recordSeasonYield(
                zoneId,
                seasonId!,
                actualYieldKg: v!,
                // Vụ đang chạy không có ngày kết thúc; chỉ sửa ngày khi vụ đã đóng.
                actualEndDate: running ? null : date,
                notes: notes,
              );
            }
            harvestNoteCache[seasonId] = (quality: quality ?? '', notes: note);
            if (ctx.mounted) Navigator.pop(ctx, true);
          } catch (e) {
            if (!ctx.mounted) return;
            setLocal(() {
              saving = false;
              error = userFacingError(e);
            });
          }
        }

        return AlertDialog(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
          scrollable: true,
          title: Text(
            'Ghi nhận sản lượng · $zoneName',
            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
          ),
          content: Column(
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
                child: Text(
                  'Vụ: ${season['name'] ?? '—'}\nCây trồng: $cropLabel\n'
                  'Diện tích: ${fmtKg(areaM2)} m²',
                  style: const TextStyle(fontSize: 12, height: 1.4),
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                key: const Key('yield_kg'),
                controller: kgC,
                onChanged: (_) => setLocal(() => error = null),
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                decoration: InputDecoration(
                  labelText: 'Sản lượng thu hoạch thực tế (kg) *',
                  helperText: 'Nếu thu nhiều đợt, nhập tổng sản lượng đã thu.',
                  helperMaxLines: 2,
                  hintText: 'VD: 1250',
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Wrap(
                  spacing: 12,
                  children: [
                    Text(
                      '≈ ${(kg / 1000).toStringAsFixed(2)} tấn',
                      key: const Key('yield_tons'),
                      style: const TextStyle(
                        fontSize: 11,
                        color: Color(0xFF64748B),
                      ),
                    ),
                    Text(
                      'Năng suất: ${yieldPerM2(kg, areaM2).toStringAsFixed(2)} kg/m²',
                      key: const Key('yield_per_m2'),
                      style: const TextStyle(
                        fontSize: 11,
                        color: Color(0xFF64748B),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 10),
              if (!running || isOwner)
                OutlinedButton.icon(
                  key: const Key('yield_date'),
                  icon: const Icon(Icons.event, size: 18),
                  label: Text('Ngày kết thúc vụ: ${_vnDay(date)}'),
                  onPressed: () async {
                    final picked = await showDatePicker(
                      context: ctx,
                      initialDate: date,
                      firstDate: firstDate,
                      lastDate: today,
                    );
                    if (picked != null && ctx.mounted) {
                      setLocal(() => date = picked);
                    }
                  },
                ),
              const SizedBox(height: 10),
              DropdownButtonFormField<String>(
                key: const Key('yield_quality'),
                isExpanded: true,
                initialValue: quality,
                decoration: InputDecoration(
                  labelText: 'Phân loại & tiêu chuẩn chất lượng',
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
                onChanged: (v) => setLocal(() => quality = v ?? quality),
              ),
              const SizedBox(height: 10),
              TextField(
                key: const Key('yield_notes'),
                controller: notesC,
                maxLines: 3,
                maxLength: 900,
                decoration: InputDecoration(
                  labelText: 'Ghi chú thu hoạch & đánh giá chất lượng',
                  hintText: 'Độ ngọt Brix, ngoại hình, đối tác thu mua...',
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
              ),
              if (locked)
                const Text(
                  'Vụ đã đóng: chỉ chủ trang trại được sửa sản lượng.',
                  style: TextStyle(fontSize: 12),
                ),
              if (error != null)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(
                    error!,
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
              onPressed: saving ? null : () => Navigator.pop(ctx, false),
              child: const Text('Hủy'),
            ),
            if (running && isOwner)
              OutlinedButton(
                key: const Key('yield_close'),
                onPressed: saving || seasonId == null
                    ? null
                    : () => submit(close: true),
                child: const Text('Đóng vụ'),
              ),
            FilledButton.icon(
              style: FilledButton.styleFrom(
                backgroundColor: const Color(0xFF047857),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
              key: const Key('yield_save'),
              icon: const Icon(Icons.save_outlined, size: 16),
              label: Text(saving ? 'Đang lưu...' : 'Lưu sản lượng'),
              onPressed: saving || seasonId == null || locked
                  ? null
                  : () => submit(close: false),
            ),
          ],
        );
      },
    ),
  );
  // Không dispose controller ở đây: hộp thoại còn chạy hiệu ứng đóng và vẫn dựng TextField; controller tự được thu gom.
}
