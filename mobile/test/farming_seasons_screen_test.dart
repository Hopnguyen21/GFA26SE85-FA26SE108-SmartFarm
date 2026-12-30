import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:smartfarm_mobile/core/services/api_service.dart';
import 'package:smartfarm_mobile/features/crops/farming_seasons_screen.dart';

http.Response _json(Object body, [int status = 200]) => http.Response(
  jsonEncode(body),
  status,
  headers: {'content-type': 'application/json; charset=utf-8'},
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late List<http.Request> calls;
  late Future<http.Response> Function(http.Request) handler;

  setUpAll(() {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
    ApiService.setTokens(
      accessToken: 'tok',
      refreshToken: 'ref',
      email: 'owner@smartfarm.demo',
      role: 'FarmOwner',
    );
  });

  setUp(() {
    calls = [];
    handler = (_) async => _json([]);
  });

  Future<void> pumpScreen(WidgetTester tester) async {
    await http.runWithClient(
      () async {
        await tester.pumpWidget(
          const MaterialApp(home: FarmingSeasonsScreen()),
        );
        await tester.pumpAndSettle();
      },
      () => MockClient((req) async {
        calls.add(req);
        return handler(req);
      }),
    );
  }

  test('parse & serialize đồng bộ định dạng [DANH_SACH_ZONE_CAY] với Web', () {
    final serialized = serializeFarmingSeasonDescription('Kế hoạch xuân hè.', [
      ManualZoneCropEntry(
        zoneName: 'Khu A | Lô 1',
        crops: 'Dưa lưới, Xà lách',
        note: '2 lứa\nnhà kính',
      ),
      ManualZoneCropEntry(zoneName: '', crops: '', note: 'bỏ qua dòng trống'),
    ]);
    expect(serialized, contains('[DANH_SACH_ZONE_CAY]'));
    final parsed = parseFarmingSeasonDescription(serialized);
    expect(parsed.summary, 'Kế hoạch xuân hè.');
    expect(parsed.entries.length, 1);
    expect(parsed.entries.first.zoneName, 'Khu A Lô 1');
    expect(parsed.entries.first.crops, 'Dưa lưới, Xà lách');
    expect(parsed.entries.first.note, '2 lứa nhà kính');
  });

  testWidgets(
    'hiển thị danh sách Zone & pill cây trồng từ dữ liệu Web, ẩn mã vụ và lọc tìm kiếm chuẩn',
    (tester) async {
      handler = (req) async {
        if (req.url.path == '/api/v1/seasons') {
          return _json([
            {
              'id': 'fs-1',
              'code': 'DEMO-DX-2027',
              'name': 'Vụ Demo Đông Xuân 2027',
              'year': 2027,
              'startDate': '2026-12-18',
              'endDate': '2027-06-30',
              'status': 'Active',
              'description':
                  'Vụ chính năm 2027.\n\n[DANH_SACH_ZONE_CAY]\n'
                  '- Khu đất 01 - Lô C2 | Cà chua Beef, Dưa leo Baby | 2 lứa\n'
                  '- Khu vực 01 - Khu Đà Lạt | Dâu tây Nhật | Nhà kính',
            },
            {
              'id': 'fs-2',
              'code': 'DEMO-TD-2026',
              'name': 'Vụ Demo Thu Đông 2026',
              'year': 2026,
              'startDate': '2026-12-01',
              'endDate': '2027-03-31',
              'status': 'Completed',
              'description':
                  '[DANH_SACH_ZONE_CAY]\n- Khu đất 02 | Dưa lưới Ichiba',
            },
          ]);
        }
        return _json([]);
      };

      await pumpScreen(tester);

      // Không hiển thị mã vụ và không lộ marker nội bộ
      expect(find.text('DEMO-DX-2027'), findsNothing);
      expect(find.textContaining('DANH_SACH_ZONE_CAY'), findsNothing);

      // Hiển thị tên vụ, ngày Việt Nam, Zone và từng pill cây trồng
      expect(find.text('Vụ Demo Đông Xuân 2027'), findsOneWidget);
      expect(find.text('18/12/2026 → 30/06/2027'), findsOneWidget);
      expect(find.text('Khu đất 01 - Lô C2'), findsOneWidget);
      expect(find.text('Cà chua Beef'), findsOneWidget);
      expect(find.text('Dưa leo Baby'), findsOneWidget);
      expect(find.text('Dâu tây Nhật'), findsOneWidget);

      // Tìm theo tên cây chỉ giữ lại vụ khớp; tìm chuỗi marker nội bộ không khớp giả
      await tester.enterText(find.byType(TextField).first, 'Dâu tây');
      await tester.pumpAndSettle();
      expect(find.text('Vụ Demo Đông Xuân 2027'), findsOneWidget);
      expect(find.text('Vụ Demo Thu Đông 2026'), findsNothing);

      await tester.enterText(find.byType(TextField).first, 'DANH_SACH_ZONE_CAY');
      await tester.pumpAndSettle();
      expect(find.text('Chưa có vụ mùa phù hợp'), findsOneWidget);
    },
  );

  testWidgets(
    'tạo vụ mùa chung mới kèm ghi chép thủ công gửi đúng POST /api/v1/seasons',
    (tester) async {
      final stored = <Map<String, dynamic>>[];
      Map<String, dynamic>? postedBody;

      handler = (req) async {
        if (req.method == 'GET' && req.url.path == '/api/v1/seasons') {
          return _json(stored);
        }
        if (req.method == 'POST' && req.url.path == '/api/v1/seasons') {
          postedBody = jsonDecode(req.body) as Map<String, dynamic>;
          final created = {'id': 'fs-new', ...postedBody!};
          stored.add(created);
          return _json(created, 201);
        }
        return _json([]);
      };

      await http.runWithClient(
        () async {
          await tester.pumpWidget(
            const MaterialApp(home: FarmingSeasonsScreen()),
          );
          await tester.pumpAndSettle();

          await tester.tap(find.text('Tạo vụ mùa'));
          await tester.pumpAndSettle();

          await tester.enterText(
            find.widgetWithText(TextField, 'Tên vụ mùa *'),
            'Vụ Mobile Ghi Chép 2027',
          );
          await tester.enterText(
            find.widgetWithText(TextField, 'Tên Zone #1'),
            'Khu B - Lô 5',
          );
          await tester.enterText(
            find.widgetWithText(TextField, 'Danh sách cây trồng'),
            'Ớt chuông, Xà lách',
          );
          await tester.enterText(
            find.widgetWithText(TextField, 'Ghi chú (tùy chọn)'),
            'Nhà kính',
          );

          final submit = find.widgetWithText(FilledButton, 'Tạo vụ mùa');
          await tester.ensureVisible(submit);
          await tester.tap(submit);
          await tester.pumpAndSettle();
        },
        () => MockClient((req) async {
          calls.add(req);
          return handler(req);
        }),
      );

      expect(postedBody, isNotNull);
      expect(postedBody!['name'], 'Vụ Mobile Ghi Chép 2027');
      expect(
        postedBody!['description'],
        '[DANH_SACH_ZONE_CAY]\n- Khu B - Lô 5 | Ớt chuông, Xà lách | Nhà kính',
      );
      expect(find.text('Vụ Mobile Ghi Chép 2027'), findsOneWidget);
      expect(find.text('Khu B - Lô 5'), findsOneWidget);
      expect(find.text('Ớt chuông'), findsOneWidget);
      expect(find.text('Xà lách'), findsOneWidget);
    },
  );

  testWidgets(
    'validation form tạo vụ mùa: chặn tên trống, năm không hợp lệ và không gọi API',
    (tester) async {
      await http.runWithClient(
        () async {
          await tester.pumpWidget(
            const MaterialApp(home: FarmingSeasonsScreen()),
          );
          await tester.pumpAndSettle();

          await tester.tap(find.text('Tạo vụ mùa'));
          await tester.pumpAndSettle();

          // Tên trống -> chặn
          await tester.tap(find.widgetWithText(FilledButton, 'Tạo vụ mùa'));
          await tester.pumpAndSettle();
          expect(find.text('Vui lòng nhập tên vụ mùa.'), findsOneWidget);
          expect(calls.where((c) => c.method == 'POST'), isEmpty);

          // Nhập tên hợp lệ nhưng năm không hợp lệ -> chặn
          await tester.enterText(
            find.widgetWithText(TextField, 'Tên vụ mùa *'),
            'Vụ kiểm thử năm',
          );
          await tester.enterText(
            find.widgetWithText(TextField, 'Năm *'),
            '1999',
          );
          await tester.tap(find.widgetWithText(FilledButton, 'Tạo vụ mùa'));
          await tester.pumpAndSettle();
          expect(find.text('Năm canh tác không hợp lệ.'), findsOneWidget);
          expect(calls.where((c) => c.method == 'POST'), isEmpty);
        },
        () => MockClient((req) async {
          calls.add(req);
          return handler(req);
        }),
      );
    },
  );

  testWidgets(
    'lọc theo chip trạng thái (Đang diễn ra / Đã hoàn thành / Sắp tới) kèm số đếm',
    (tester) async {
      handler = (req) async {
        if (req.url.path == '/api/v1/seasons') {
          return _json([
            {
              'id': 's-active',
              'name': 'Vụ Đang Chạy',
              'year': 2027,
              'startDate': '2027-01-01',
              'endDate': '2027-05-01',
              'status': 'Active',
              'description': '',
            },
            {
              'id': 's-done',
              'name': 'Vụ Đã Xong',
              'year': 2026,
              'startDate': '2026-01-01',
              'endDate': '2026-05-01',
              'status': 'Completed',
              'description': '',
            },
          ]);
        }
        return _json([]);
      };

      await pumpScreen(tester);

      expect(find.text('Tất cả (2)'), findsOneWidget);
      expect(find.text('Đang diễn ra (1)'), findsOneWidget);
      expect(find.text('Sắp tới (0)'), findsOneWidget);
      expect(find.text('Đã hoàn thành (1)'), findsOneWidget);

      await tester.tap(find.text('Đã hoàn thành (1)'));
      await tester.pumpAndSettle();
      expect(find.text('Vụ Đã Xong'), findsOneWidget);
      expect(find.text('Vụ Đang Chạy'), findsNothing);

      await tester.tap(find.text('Sắp tới (0)'));
      await tester.pumpAndSettle();
      expect(find.text('Chưa có vụ mùa phù hợp'), findsOneWidget);
    },
  );

  testWidgets(
    'sửa vụ mùa: chuẩn hóa status chữ thường, thêm/xóa dòng Zone an toàn và gọi PUT',
    (tester) async {
      final stored = <Map<String, dynamic>>[
        {
          'id': 'fs-edit',
          'code': 'EDIT-2026',
          'name': 'Vụ Cũ',
          'year': 2026,
          'startDate': '2026-01-01',
          'endDate': '2026-06-01',
          'status': 'completed', // chữ thường để kiểm tra chuẩn hóa
          'description':
              'Mô tả cũ.\n\n[DANH_SACH_ZONE_CAY]\n- Khu 1 | Xà lách | Lứa 1',
        },
      ];
      Map<String, dynamic>? putBody;

      handler = (req) async {
        if (req.method == 'GET' && req.url.path == '/api/v1/seasons') {
          return _json(stored);
        }
        if (req.method == 'PUT' && req.url.path == '/api/v1/seasons/fs-edit') {
          putBody = jsonDecode(req.body) as Map<String, dynamic>;
          stored[0] = {'id': 'fs-edit', ...putBody!};
          return _json(stored[0], 200);
        }
        return _json([]);
      };

      await http.runWithClient(
        () async {
          await tester.pumpWidget(
            const MaterialApp(home: FarmingSeasonsScreen()),
          );
          await tester.pumpAndSettle();

          await tester.tap(find.text('Sửa ghi chép'));
          await tester.pumpAndSettle();

          // Thêm 1 dòng mới rồi xóa dòng cũ #1 để kiểm tra dispose controller an toàn
          await tester.tap(find.text('Thêm dòng'));
          await tester.pumpAndSettle();
          await tester.enterText(
            find.widgetWithText(TextField, 'Tên Zone #2'),
            'Khu 2 Mới',
          );
          await tester.enterText(
            find.widgetWithText(TextField, 'Danh sách cây trồng').last,
            'Dưa lưới, Dâu tây',
          );

          // Xóa dòng #1 (Khu 1)
          final delFirst = find.byTooltip('Xóa dòng').first;
          await tester.ensureVisible(delFirst);
          await tester.tap(delFirst);
          await tester.pumpAndSettle();

          // Lưu thay đổi
          await tester.tap(find.text('Lưu thay đổi'));
          await tester.pumpAndSettle();
        },
        () => MockClient((req) async {
          calls.add(req);
          return handler(req);
        }),
      );

      expect(putBody, isNotNull);
      expect(putBody!['status'], 'Completed');
      expect(
        putBody!['description'],
        'Mô tả cũ.\n\n[DANH_SACH_ZONE_CAY]\n- Khu 2 Mới | Dưa lưới, Dâu tây',
      );
      expect(find.text('Khu 2 Mới'), findsOneWidget);
      expect(find.text('Khu 1'), findsNothing);
    },
  );

  testWidgets(
    'lưu trữ vụ mùa: xác nhận xóa gọi DELETE 204; lỗi 404 từ backend hiện SnackBar',
    (tester) async {
      final stored = <Map<String, dynamic>>[
        {
          'id': 'fs-del',
          'name': 'Vụ Cần Lưu Trữ',
          'year': 2027,
          'startDate': '2027-01-01',
          'endDate': '2027-06-01',
          'status': 'Active',
          'description': '',
        },
        {
          'id': 'fs-global',
          'name': 'Vụ Mẫu Hệ Thống',
          'year': 2027,
          'startDate': '2027-01-01',
          'endDate': '2027-06-01',
          'status': 'Active',
          'description': '',
        },
      ];

      handler = (req) async {
        if (req.method == 'GET' && req.url.path == '/api/v1/seasons') {
          return _json(stored);
        }
        if (req.method == 'DELETE' &&
            req.url.path == '/api/v1/seasons/fs-del') {
          stored.removeWhere((x) => x['id'] == 'fs-del');
          return http.Response('', 204);
        }
        if (req.method == 'DELETE' &&
            req.url.path == '/api/v1/seasons/fs-global') {
          return _json({
            'message': 'Bạn không có quyền xóa vụ mùa mẫu toàn cục.',
          }, 404);
        }
        return _json([]);
      };

      await http.runWithClient(
        () async {
          await tester.pumpWidget(
            const MaterialApp(home: FarmingSeasonsScreen()),
          );
          await tester.pumpAndSettle();

          // Xóa thành công vụ của tenant
          await tester.tap(find.text('Lưu trữ').first);
          await tester.pumpAndSettle();
          await tester.tap(find.widgetWithText(FilledButton, 'Lưu trữ'));
          await tester.pumpAndSettle();
          expect(find.text('Vụ Cần Lưu Trữ'), findsNothing);

          // Xóa vụ mẫu hệ thống -> hiện lỗi 404 trong SnackBar và giữ nguyên thẻ
          await tester.tap(find.text('Lưu trữ').first);
          await tester.pumpAndSettle();
          await tester.tap(find.widgetWithText(FilledButton, 'Lưu trữ'));
          await tester.pumpAndSettle();
          expect(find.text('Vụ Mẫu Hệ Thống'), findsOneWidget);
          expect(
            find.textContaining('không có quyền xóa vụ mùa mẫu toàn cục'),
            findsOneWidget,
          );
        },
        () => MockClient((req) async {
          calls.add(req);
          return handler(req);
        }),
      );
    },
  );
}
