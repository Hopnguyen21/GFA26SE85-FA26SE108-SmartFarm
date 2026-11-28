/// Phân trang và sắp xếp theo thời gian dùng chung cho các danh sách dài (mỗi trang 10 dòng).
const int kPageSize = 10;

/// Số trang (tối thiểu 1 để hiển thị "Trang 1/1" khi rỗng).
int pageCount(int total, [int size = kPageSize]) =>
    total <= 0 ? 1 : (total + size - 1) ~/ size;

/// Giữ số trang trong [0, pageCount-1] (danh sách co lại sau khi lọc/xóa thì lùi về trang cuối).
int clampPage(int page, int total, [int size = kPageSize]) =>
    page.clamp(0, pageCount(total, size) - 1);

/// Các phần tử của trang [page] (đếm từ 0).
List<T> pageSlice<T>(List<T> items, int page, [int size = kPageSize]) {
  final p = clampPage(page, items.length, size);
  final start = p * size;
  final end = (start + size) > items.length ? items.length : start + size;
  return items.sublist(start, end);
}

/// Đọc mốc thời gian ISO-8601 (có hoặc không có "Z"); coi không có múi giờ là UTC như API. Không đọc được → null.
DateTime? parseTime(Object? v) {
  final s = '${v ?? ''}'.trim();
  if (s.isEmpty || s == 'null') return null;
  final hasZone = s.endsWith('Z') || RegExp(r'[+-]\d{2}:?\d{2}$').hasMatch(s);
  return DateTime.tryParse(hasZone || !s.contains('T') ? s : '${s}Z');
}

String _twoDigits(int v) => v.toString().padLeft(2, '0');

/// Định dạng ngày địa phương chuẩn Việt Nam: "dd/MM/yyyy".
String formatDate(Object? v) {
  if (v == null) return '—';
  if (v is DateTime) {
    final local = v.toLocal();
    return '${_twoDigits(local.day)}/${_twoDigits(local.month)}/${local.year}';
  }
  final s = '$v'.trim();
  if (s.isEmpty || s == 'null') return '—';
  final dt = parseTime(s)?.toLocal();
  if (dt != null) {
    return '${_twoDigits(dt.day)}/${_twoDigits(dt.month)}/${dt.year}';
  }
  final parts = s.split(RegExp(r'[-/]'));
  if (parts.length == 3 && parts[0].length == 4) {
    return '${parts[2].padLeft(2, '0')}/${parts[1].padLeft(2, '0')}/${parts[0]}';
  }
  return s;
}

/// Định dạng ngày giờ địa phương chuẩn: "dd/MM/yyyy HH:mm".
String formatDateTime(Object? v) {
  if (v == null) return '—';
  final local = v is DateTime ? v.toLocal() : parseTime(v)?.toLocal();
  if (local == null) return '$v';
  return '${_twoDigits(local.day)}/${_twoDigits(local.month)}/${local.year} ${_twoDigits(local.hour)}:${_twoDigits(local.minute)}';
}

/// Định dạng giờ địa phương: "HH:mm". Hỗ trợ cả DateTime, ISO string và chuỗi "HH:mm[:ss]".
String formatTimeOnly(Object? v) {
  if (v == null) return '—';
  if (v is DateTime) {
    final local = v.toLocal();
    return '${_twoDigits(local.hour)}:${_twoDigits(local.minute)}';
  }
  final s = '$v'.trim();
  if (s.isEmpty || s == 'null') return '—';
  if (RegExp(r'^\d{1,2}:\d{1,2}(:\d{1,2})?$').hasMatch(s)) {
    final parts = s.split(':');
    return '${parts[0].padLeft(2, '0')}:${parts[1].padLeft(2, '0')}';
  }
  final local = parseTime(s)?.toLocal();
  if (local != null) {
    return '${_twoDigits(local.hour)}:${_twoDigits(local.minute)}';
  }
  return s;
}

/// Thời gian tương đối dễ đọc cho cảnh báo, thông báo, nhật ký theo giờ địa phương:
/// "Vừa xong", "N phút trước", "N giờ trước", "Hôm nay HH:mm", "Hôm qua HH:mm", "dd/MM/yyyy HH:mm".
String formatRelativeTime(Object? v, {DateTime? now}) {
  if (v == null) return '—';
  final t = (v is DateTime ? v : parseTime(v))?.toLocal();
  if (t == null) return '$v';
  final current = now ?? DateTime.now();
  final d = current.difference(t);
  if (d.isNegative || d.inSeconds < 60) return 'Vừa xong';
  if (d.inMinutes < 60) return '${d.inMinutes} phút trước';
  if (d.inHours < 24) return '${d.inHours} giờ trước';

  final yesterday = current.subtract(const Duration(days: 1));
  final isYesterday = t.year == yesterday.year &&
      t.month == yesterday.month &&
      t.day == yesterday.day;
  if (isYesterday) {
    return 'Hôm qua ${_twoDigits(t.hour)}:${_twoDigits(t.minute)}';
  }
  return '${_twoDigits(t.day)}/${_twoDigits(t.month)}/${t.year} ${_twoDigits(t.hour)}:${_twoDigits(t.minute)}';
}

/// Mới nhất lên đầu; phần tử không có thời gian xuống cuối và giữ thứ tự gốc (sắp xếp ổn định).
List<T> sortNewestFirst<T>(Iterable<T> items, DateTime? Function(T) timeOf) {
  final indexed = [for (final (i, e) in items.indexed) (e, i, timeOf(e))];
  indexed.sort((a, b) {
    final ta = a.$3, tb = b.$3;
    if (ta == null && tb == null) return a.$2.compareTo(b.$2);
    if (ta == null) return 1;
    if (tb == null) return -1;
    final c = tb.compareTo(ta);
    return c != 0 ? c : a.$2.compareTo(b.$2);
  });
  return [for (final e in indexed) e.$1];
}
