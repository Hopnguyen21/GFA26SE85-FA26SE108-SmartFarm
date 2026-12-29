import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:smartfarm_mobile/core/services/api_service.dart';
import 'package:smartfarm_mobile/features/zones/widgets/season_activity_sheet.dart';

http.Response _json(Object body, [int code = 200]) => http.Response.bytes(
  utf8.encode(jsonEncode(body)),
  code,
  headers: {'content-type': 'application/json; charset=utf-8'},
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
    ApiService.setTokens(
      accessToken: 'tok',
      refreshToken: 'ref',
      email: 'owner@smartfarm.vn',
      role: 'FarmOwner',
    );
  });

  testWidgets(
    'SeasonActivityScreen hiển thị toàn trang, lọc chip, trạng thái trống và không tràn ở 320px/1.3×',
    (tester) async {
      tester.view.physicalSize = const Size(320, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final calls = <Uri>[];
      final client = MockClient((req) async {
        calls.add(req.url);
        if (req.url.path == '/api/v1/zones/z1/planting-seasons/s1/activity') {
          final cat = req.url.queryParameters['category'];
          if (cat == 'Growth') {
            return _json({
              'timeZone': 'Asia/Ho_Chi_Minh',
              'entries': [],
              'hasMore': false,
              'materialUsage': [],
            });
          }
          return _json({
            'timeZone': 'Asia/Ho_Chi_Minh',
            'entries': [
              {
                'category': 'Irrigation',
                'kind': 'Run',
                'title': 'Tưới sáng tự động',
                'status': 'Acknowledged',
                'triggerSource': 'Schedule',
                'durationSeconds': 60,
                'occurredAtUtc': '2026-12-13T01:00:00Z',
                'confirmedStartedAtUtc': '2026-12-13T01:00:02Z',
                'confirmedStoppedAtUtc': '2026-12-13T01:01:02Z',
              },
              {
                'category': 'Irrigation',
                'kind': 'Run',
                'title':
                    '[AutoSync] Quy trình Chuẩn Dưa leo · Khu đất 01 · 66c19819c0e2443597170ca4a1167237 · Ngày 16 · Phát triển thân lá · Tưới trưa 11:30',
                'status': 'Cancelled',
                'errorCode': 'SCHEDULE_MISSED',
                'triggerSource': 'Schedule',
                'durationSeconds': 300,
                'occurredAtUtc': '2026-12-13T00:30:00Z',
              },
            ],
            'hasMore': false,
            'materialUsage': [],
          });
        }
        return _json({}, 404);
      });

      ApiService.setClientForTesting(client);
      addTearDown(ApiService.resetClientForTesting);

      await tester.pumpWidget(
        const MaterialApp(
          home: MediaQuery(
            data: MediaQueryData(
              size: Size(320, 800),
              textScaler: TextScaler.linear(1.3),
            ),
            child: SeasonActivityScreen(
              zoneId: 'z1',
              seasonId: 's1',
              seasonName: 'Vụ Dưa leo Baby 2026',
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Nhật ký hoạt động'), findsOneWidget);
      expect(find.text('Vụ Dưa leo Baby 2026'), findsOneWidget);
      expect(find.text('Tưới sáng tự động'), findsOneWidget);
      expect(find.text('Thiết bị đã phản hồi'), findsOneWidget);
      await tester.drag(find.byType(ListView), const Offset(0, -220));
      await tester.pumpAndSettle();
      expect(
        find.text('Đồng bộ · Ngày 16 · Phát triển thân lá · Tưới trưa 11:30'),
        findsOneWidget,
      );
      expect(
        find.textContaining('66c19819c0e2443597170ca4a1167237'),
        findsNothing,
      );

      expect(find.text('Kế hoạch tưới'), findsNothing);

      // Cuộn thanh chip sang phải và chọn "Sinh trưởng" → trạng thái trống + nút "Xem tất cả hoạt động"
      await tester.scrollUntilVisible(
        find.text('Sinh trưởng'),
        120,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(find.text('Sinh trưởng'));
      await tester.pumpAndSettle();

      expect(find.text('Chưa có hoạt động trong mục này'), findsOneWidget);
      expect(find.text('Xem tất cả hoạt động'), findsOneWidget);

      await tester.tap(find.text('Xem tất cả hoạt động'));
      await tester.pumpAndSettle();

      expect(find.text('Tưới sáng tự động'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
