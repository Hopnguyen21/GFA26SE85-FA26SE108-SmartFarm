import 'package:flutter_test/flutter_test.dart';
import 'package:smartfarm_mobile/core/utils/paging.dart';

void main() {
  test('phân trang 10 dòng: số trang, cắt trang, kẹp trang', () {
    final items = List.generate(23, (i) => i);
    expect(pageCount(23), 3);
    expect(pageCount(0), 1);
    expect(pageCount(10), 1);
    expect(pageCount(11), 2);
    expect(pageSlice(items, 0), [0, 1, 2, 3, 4, 5, 6, 7, 8, 9]);
    expect(pageSlice(items, 2), [20, 21, 22]);
    expect(pageSlice(items, 9), [20, 21, 22]); // quá trang cuối → trang cuối
    expect(pageSlice(items, -3).length, 10);
    expect(pageSlice(<int>[], 0), isEmpty);
    expect(clampPage(5, 12), 1);
  });

  test('mới nhất lên đầu, không có thời gian xuống cuối, ổn định', () {
    final rows = [
      ('a', '2026-11-10T08:00:00'),
      ('b', null),
      ('c', '2026-11-16T08:00:00Z'),
      ('d', '2026-11-16T08:00:00Z'),
      ('e', 'rác'),
    ];
    final out = sortNewestFirst(rows, (r) => parseTime(r.$2));
    expect(out.map((e) => e.$1), ['c', 'd', 'a', 'b', 'e']);
  });

  test('parseTime coi chuỗi không múi giờ là UTC', () {
    expect(parseTime('2026-11-16T08:00:00')!.isUtc, isTrue);
    expect(parseTime('2026-11-16T08:00:00Z')!.isUtc, isTrue);
    expect(parseTime(''), isNull);
    expect(parseTime(null), isNull);
  });

  test('formatDate, formatDateTime, formatTimeOnly xử lý chuẩn định dạng địa phương', () {
    final dt = DateTime(2026, 11, 28, 8, 5);
    expect(formatDate(dt), '28/11/2026');
    expect(formatDate('2026-11-28'), '28/11/2026');
    expect(formatDate(null), '—');

    expect(formatDateTime(dt), '28/11/2026 08:05');
    expect(formatDateTime(null), '—');

    expect(formatTimeOnly(dt), '08:05');
    expect(formatTimeOnly('07:30:00'), '07:30');
    expect(formatTimeOnly('7:5'), '07:05');
    expect(formatTimeOnly(null), '—');
  });

  test('formatRelativeTime xử lý lệch giờ, vừa xong, phút, giờ, hôm qua, cũ hơn', () {
    final now = DateTime(2026, 11, 28, 14, 0);

    // Vừa xong và lệch đồng hồ tương lai
    expect(formatRelativeTime(now.add(const Duration(minutes: 2)), now: now), 'Vừa xong');
    expect(formatRelativeTime(now.subtract(const Duration(seconds: 30)), now: now), 'Vừa xong');

    // Phút trước
    expect(formatRelativeTime(now.subtract(const Duration(minutes: 15)), now: now), '15 phút trước');

    // Giờ trước trong ngày
    expect(formatRelativeTime(now.subtract(const Duration(hours: 3)), now: now), '3 giờ trước');

    // Hôm qua
    final yesterday = DateTime(2026, 11, 27, 9, 15);
    expect(formatRelativeTime(yesterday, now: now), 'Hôm qua 09:15');

    // Ngày cũ hơn
    final old = DateTime(2026, 11, 20, 16, 45);
    expect(formatRelativeTime(old, now: now), '20/11/2026 16:45');
  });
}
