import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:smartfarm_mobile/core/services/api_service.dart';
import 'package:smartfarm_mobile/features/zones/widgets/season_activity_sheet.dart';

void main() {
  testWidgets(
    'Nhật ký hoạt động lọc theo ngày trên Mobile (Hôm nay, 7 ngày, Xóa lọc)',
    (tester) async {
      final nowUtc = DateTime.now().toUtc();
      final todayIso = nowUtc.toIso8601String();
      final threeDaysAgoIso = nowUtc
          .subtract(const Duration(days: 3))
          .toIso8601String();
      final twentyDaysAgoIso = nowUtc
          .subtract(const Duration(days: 20))
          .toIso8601String();

      ApiService.setClientForTesting(
        MockClient((req) async {
          final body = jsonEncode({
            'seasonId': 's1',
            'timeZone': 'Asia/Ho_Chi_Minh',
            'hasMore': false,
            'entries': [
              {
                'id': 'e1',
                'category': 'Irrigation',
                'kind': 'Run',
                'occurredAtUtc': todayIso,
                'title': 'Tưới hôm nay',
              },
              {
                'id': 'e2',
                'category': 'Task',
                'kind': 'Completed',
                'occurredAtUtc': threeDaysAgoIso,
                'title': 'Việc 3 ngày trước',
              },
              {
                'id': 'e3',
                'category': 'Growth',
                'kind': 'SeasonStarted',
                'occurredAtUtc': twentyDaysAgoIso,
                'title': 'Bắt đầu 20 ngày trước',
              },
            ],
          });
          return http.Response.bytes(
            utf8.encode(body),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }),
      );
      addTearDown(ApiService.resetClientForTesting);

      await tester.pumpWidget(
        const MaterialApp(
          home: SeasonActivityScreen(
            zoneId: 'z1',
            zoneName: 'Zone 1',
            seasonId: 's1',
            seasonName: 'Vụ Dưa Leo',
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Ban đầu hiện đủ cả 3 mục.
      expect(find.text('Tưới hôm nay'), findsOneWidget);
      expect(find.text('Việc 3 ngày trước'), findsOneWidget);
      expect(find.text('Bắt đầu 20 ngày trước'), findsOneWidget);
      expect(find.byKey(const Key('activity_clear_date')), findsNothing);

      // Bấm "Hôm nay": chỉ còn mục hôm nay.
      await tester.tap(find.byKey(const Key('activity_today_filter')));
      await tester.pumpAndSettle();
      expect(find.text('Tưới hôm nay'), findsOneWidget);
      expect(find.text('Việc 3 ngày trước'), findsNothing);
      expect(find.text('Bắt đầu 20 ngày trước'), findsNothing);
      expect(find.byKey(const Key('activity_clear_date')), findsOneWidget);

      // Bấm "7 ngày": hiện mục hôm nay và 3 ngày trước, ẩn mục 20 ngày trước.
      await tester.tap(find.byKey(const Key('activity_7d_filter')));
      await tester.pumpAndSettle();
      expect(find.text('Tưới hôm nay'), findsOneWidget);
      expect(find.text('Việc 3 ngày trước'), findsOneWidget);
      expect(find.text('Bắt đầu 20 ngày trước'), findsNothing);

      // Bấm "Xóa lọc ngày": hiện lại đủ cả 3 mục.
      await tester.tap(find.byKey(const Key('activity_clear_date')));
      await tester.pumpAndSettle();
      expect(find.text('Tưới hôm nay'), findsOneWidget);
      expect(find.text('Việc 3 ngày trước'), findsOneWidget);
      expect(find.text('Bắt đầu 20 ngày trước'), findsOneWidget);
      expect(find.byKey(const Key('activity_clear_date')), findsNothing);
    },
  );

  testWidgets(
    'Vụ đã kết thúc trong quá khứ: ẩn nút Hôm nay và giới hạn 7 ngày trong mùa vụ',
    (tester) async {
      ApiService.setClientForTesting(
        MockClient((req) async {
          final body = jsonEncode({
            'seasonId': 's-old',
            'timeZone': 'Asia/Ho_Chi_Minh',
            'hasMore': false,
            'entries': [
              {
                'id': 'o1',
                'category': 'Growth',
                'kind': 'SeasonStarted',
                'occurredAtUtc': '2025-01-01T02:00:00Z',
                'title': 'Bắt đầu vụ cũ',
              },
              {
                'id': 'o2',
                'category': 'Growth',
                'kind': 'SeasonClosed',
                'occurredAtUtc': '2025-01-20T02:00:00Z',
                'title': 'Kết thúc vụ cũ',
              },
            ],
          });
          return http.Response.bytes(
            utf8.encode(body),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }),
      );
      addTearDown(ApiService.resetClientForTesting);

      await tester.pumpWidget(
        const MaterialApp(
          home: SeasonActivityScreen(
            zoneId: 'z1',
            zoneName: 'Zone 1',
            seasonId: 's-old',
            seasonName: 'Vụ cũ 2025',
            startDate: '2025-01-01',
            endDate: '2025-01-20',
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Hôm nay nằm ngoài khoảng 01/01/2025..20/01/2025 nên nút Hôm nay bị ẩn.
      expect(find.byKey(const Key('activity_today_filter')), findsNothing);
      expect(
        find.text('Trong mùa vụ: 01/01/2025 – 20/01/2025'),
        findsOneWidget,
      );
      // Bấm 7 ngày: lọc 14/01/2025..20/01/2025 nên chỉ còn mục 20/01/2025.
      await tester.tap(find.byKey(const Key('activity_7d_filter')));
      await tester.pumpAndSettle();
      expect(find.text('Kết thúc vụ cũ'), findsOneWidget);
      expect(find.text('Bắt đầu vụ cũ'), findsNothing);
      expect(find.text('Từ: 14/01/2025'), findsOneWidget);
      expect(find.text('Đến: 20/01/2025'), findsOneWidget);

      // Mở DatePicker Từ ngày: chỉ được chọn trong 01/01/2025 – 20/01/2025.
      await tester.tap(find.byKey(const Key('activity_from_date')));
      await tester.pumpAndSettle();
      final picker = tester.widget<CalendarDatePicker>(
        find.byType(CalendarDatePicker),
      );
      expect(picker.firstDate, DateTime(2025, 1, 1));
      expect(picker.lastDate, DateTime(2025, 1, 20));
      expect(
        find.text('Chọn từ ngày (01/01/2025 – 20/01/2025)'),
        findsOneWidget,
      );
    },
  );

  testWidgets(
    'Tự động tải ngày bắt đầu/kết thúc mùa vụ khi caller không truyền vào',
    (tester) async {
      ApiService.setClientForTesting(
        MockClient((req) async {
          if (req.url.path.contains('/planting-seasons') &&
              !req.url.path.contains('/activity')) {
            final seasonsBody = jsonEncode([
              {
                'seasonId': 's-auto',
                'startDate': '2025-03-05',
                'actualEndDate': '2025-03-25',
              },
            ]);
            return http.Response.bytes(
              utf8.encode(seasonsBody),
              200,
              headers: {'content-type': 'application/json; charset=utf-8'},
            );
          }
          final body = jsonEncode({
            'seasonId': 's-auto',
            'timeZone': 'Asia/Ho_Chi_Minh',
            'hasMore': false,
            'entries': [
              {
                'id': 'a1',
                'category': 'Growth',
                'kind': 'SeasonStarted',
                'occurredAtUtc': '2025-03-05T02:00:00Z',
                'title': 'Bắt đầu vụ tự tải biên',
              },
            ],
          });
          return http.Response.bytes(
            utf8.encode(body),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }),
      );
      addTearDown(ApiService.resetClientForTesting);

      await tester.pumpWidget(
        const MaterialApp(
          home: SeasonActivityScreen(
            zoneId: 'z1',
            zoneName: 'Zone 1',
            seasonId: 's-auto',
            seasonName: 'Vụ tự tải biên',
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.text('Trong mùa vụ: 05/03/2025 – 25/03/2025'),
        findsOneWidget,
      );
      expect(find.byKey(const Key('activity_today_filter')), findsNothing);

      await tester.tap(find.byKey(const Key('activity_to_date')));
      await tester.pumpAndSettle();
      final picker = tester.widget<CalendarDatePicker>(
        find.byType(CalendarDatePicker),
      );
      expect(picker.firstDate, DateTime(2025, 3, 5));
      expect(picker.lastDate, DateTime(2025, 3, 25));
    },
  );
}
