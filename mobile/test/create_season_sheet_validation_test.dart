import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:smartfarm_mobile/core/models/models.dart';
import 'package:smartfarm_mobile/core/providers/farm_provider.dart';
import 'package:smartfarm_mobile/core/services/api_service.dart';
import 'package:smartfarm_mobile/features/crops/widgets/create_season_sheet.dart';
import 'package:smartfarm_mobile/features/zones/widgets/record_yield_dialog.dart';

Future<http.Response> Function(http.Request) _handler = (_) async =>
    http.Response('[]', 200);
final _calls = <http.Request>[];

http.Response _json(Object o, [int code = 200]) => http.Response.bytes(
  utf8.encode(jsonEncode(o)),
  code,
  headers: {'content-type': 'application/json; charset=utf-8'},
);

final _zoneWithLettuce = ZoneModel.fromJson(
  {
    'zoneId': 'z1',
    'name': 'Khu đất mẫu',
    'areaM2': 500,
    'currentCrop': 'Xà lách',
    'growthProfileId': 'prof-lettuce',
  },
  farmId: 'f1',
  fieldId: 'fl1',
  farmName: 'Trang trại A',
);

Map<String, dynamic> _mockCatalogResponse(http.Request req) {
  final path = req.url.path;
  if (path.endsWith('/api/v1/crops')) {
    return {
      '_list': [
        {'cropId': 'crop-lettuce', 'name': 'Xà lách', 'growthCycleDays': 45},
        {'cropId': 'crop-pepper', 'name': 'Ớt chuông', 'growthCycleDays': 90},
      ],
    };
  }
  if (path.endsWith('/api/v1/growth-profiles')) {
    return {
      '_list': [
        {
          'profileId': 'prof-lettuce',
          'cropId': 'crop-lettuce',
          'name': 'Quy trình Xà lách 45 ngày',
          'totalDays': 45,
          'stages': [
            {'stageOrder': 1, 'name': 'Cây con', 'durationDays': 15},
            {'stageOrder': 2, 'name': 'Thu hoạch', 'durationDays': 30},
          ],
        },
        {
          'profileId': 'prof-pepper',
          'cropId': 'crop-pepper',
          'name': 'Quy trình Ớt chuông 90 ngày',
          'totalDays': 90,
          'stages': [
            {'stageOrder': 1, 'name': 'Cây con', 'durationDays': 30},
            {'stageOrder': 2, 'name': 'Thu hoạch', 'durationDays': 60},
          ],
        },
      ],
    };
  }
  if (path.endsWith('/api/v1/varieties')) {
    return {'_list': []};
  }
  if (path.endsWith('/api/v1/planting-seasons')) {
    return {
      '_list': [
        {
          'seasonId': 's-old',
          'zoneId': 'z1',
          'name': 'Vụ Xà lách cũ',
          'status': 'Completed',
          'farmingSeasonId': 'ms-used',
          'startDate': '2026-09-01',
          'expectedEndDate': '2026-10-16',
          'actualEndDate': '2026-10-15',
        },
      ],
    };
  }
  if (path.endsWith('/api/v1/seasons')) {
    return {
      '_list': [
        {
          'id': 'ms-used',
          'code': 'MS-USED',
          'name': 'Vụ mùa đã dùng cho Zone',
          'year': 2026,
          'status': 'Active',
        },
        {
          'id': 'ms-comp',
          'code': 'MS-COMP',
          'name': 'Vụ mùa đã hoàn thành',
          'year': 2026,
          'status': 'Completed',
        },
        {
          'id': 'ms-ok',
          'code': 'MS-OK',
          'name': 'Vụ mùa hợp lệ',
          'year': 2027,
          'status': 'Active',
        },
      ],
    };
  }
  if (path.contains('/irrigation-schedule')) {
    return {'stages': []};
  }
  return {};
}

Future<void> _openCreateSheet(WidgetTester tester) async {
  tester.view.physicalSize = const Size(600, 1400);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);

  ApiService.setTokens(
    accessToken: 't',
    refreshToken: 'r',
    email: 'owner@test.com',
    role: 'FarmOwner',
  );
  final provider = FarmProvider()..switchRole('OWNER');
  addTearDown(provider.dispose);
  await tester.pumpWidget(
    ChangeNotifierProvider.value(
      value: provider,
      child: MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (ctx) => ElevatedButton(
              onPressed: () => showCreateSeasonSheet(ctx, _zoneWithLettuce),
              child: const Text('Mở tạo vụ'),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('Mở tạo vụ'));
  await tester.pumpAndSettle();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
    await http.runWithClient(
      () => SupportApi.getServiceRequests(),
      () => MockClient((req) async {
        _calls.add(req);
        return _handler(req);
      }),
    );
  });
  setUp(() {
    _calls.clear();
    _handler = (req) async {
      final data = _mockCatalogResponse(req);
      if (data.containsKey('_list')) return _json(data['_list']!);
      return _json(data);
    };
  });

  testWidgets(
    'lọc bỏ Mùa vụ chung đã dùng cho Zone và Mùa vụ chung đã Completed',
    (tester) async {
      await _openCreateSheet(tester);

      // Mở dropdown Mùa vụ chung
      final dropdown = find.text('Không gắn mùa vụ chung (vụ độc lập)');
      await tester.ensureVisible(dropdown);
      await tester.tap(dropdown);
      await tester.pumpAndSettle();

      expect(find.textContaining('Vụ mùa hợp lệ'), findsWidgets);
      expect(find.textContaining('Vụ mùa đã dùng cho Zone'), findsNothing);
      expect(find.textContaining('Vụ mùa đã hoàn thành'), findsNothing);
    },
  );

  testWidgets(
    'tự phát hiện đổi cây của Zone: chặn gửi khi chưa tích xác nhận, cho gửi khi đã tích',
    (tester) async {
      Map<String, dynamic>? postedBody;
      _handler = (req) async {
        if (req.method == 'POST' &&
            req.url.path.endsWith('/api/v1/zones/z1/planting-seasons')) {
          postedBody = jsonDecode(req.body) as Map<String, dynamic>;
          return _json({'seasonId': 's-new'}, 201);
        }
        final data = _mockCatalogResponse(req);
        if (data.containsKey('_list')) return _json(data['_list']!);
        return _json(data);
      };

      await _openCreateSheet(tester);

      // Đổi cây từ Xà lách -> Ớt chuông mà KHÔNG tích checkbox xác nhận đổi cây
      await tester.tap(find.text('Xà lách').first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Ớt chuông').last);
      await tester.pumpAndSettle();

      // Bấm Tạo vụ trồng -> bị chặn ngay phía client
      final submitBtn = find.text('Tạo vụ trồng');
      await tester.ensureVisible(submitBtn);
      await tester.tap(submitBtn);
      await tester.pumpAndSettle();

      expect(
        find.textContaining('Cây của vụ mới khác cây hiện tại của Zone'),
        findsOneWidget,
      );
      expect(postedBody, isNull);

      // Tích checkbox xác nhận đổi cây -> bấm lại -> xác nhận hộp thoại -> gửi POST với setZoneCrop: true
      final checkbox = find.byType(CheckboxListTile);
      await tester.ensureVisible(checkbox);
      await tester.tap(checkbox);
      await tester.pumpAndSettle();

      await tester.ensureVisible(submitBtn);
      await tester.tap(submitBtn);
      await tester.pumpAndSettle();

      expect(find.text('Tạo vụ trồng cho Zone?'), findsOneWidget);
      await tester.tap(find.text('Xác nhận tạo vụ'));
      await tester.pumpAndSettle();

      expect(postedBody, isNotNull);
      expect(postedBody!['cropId'], 'crop-pepper');
      expect(postedBody!['setZoneCrop'], isTrue);
    },
  );

  testWidgets(
    'kết thúc vụ hiện cảnh báo công việc đang mở và gửi ghi chú đóng vụ lên PUT /close',
    (tester) async {
      Map<String, dynamic>? closeBody;
      _handler = (req) async {
        if (req.method == 'GET' && req.url.path.endsWith('/harvests')) {
          return _json({
            'seasonId': 's1',
            'seasonStatus': 'InProgress',
            'totalKg': 55.0,
            'batchCount': 1,
            'canAdd': true,
            'byQuality': [],
            'batches': [],
          });
        }
        if (req.method == 'PUT' && req.url.path.endsWith('/close')) {
          closeBody = jsonDecode(req.body) as Map<String, dynamic>;
          return _json({'seasonId': 's1', 'status': 'Completed'});
        }
        return _json([]);
      };

      tester.view.physicalSize = const Size(600, 1400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      ApiService.setTokens(
        accessToken: 't',
        refreshToken: 'r',
        email: 'owner@test.com',
        role: 'FarmOwner',
      );
      final provider = FarmProvider()..switchRole('OWNER');
  addTearDown(provider.dispose);
      await tester.pumpWidget(
        ChangeNotifierProvider.value(
          value: provider,
          child: MaterialApp(
            home: Scaffold(
              body: Builder(
                builder: (ctx) => ElevatedButton(
                  onPressed: () => showHarvestYieldDialog(
                    ctx,
                    zoneId: 'z1',
                    zoneName: 'Khu đất mẫu',
                    areaM2: 500,
                    cropLabel: 'Xà lách',
                    season: {
                      'seasonId': 's1',
                      'name': 'Vụ Xà lách 2026',
                      'status': 'InProgress',
                      'startDate': '2026-11-01',
                    },
                  ),
                  child: const Text('Mở sản lượng'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Mở sản lượng'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Kết thúc vụ'));
      await tester.pumpAndSettle();

      expect(
        find.textContaining('hoàn tất các công việc đang mở của vụ trước khi đóng'),
        findsOneWidget,
      );
      await tester.enterText(
        find.widgetWithText(TextField, 'Ghi chú kết thúc vụ (tùy chọn)'),
        'Chốt vụ đạt chuẩn VietGAP',
      );
      await tester.tap(find.byKey(const Key('yield_close_confirm')));
      await tester.pumpAndSettle();

      expect(closeBody, isNotNull);
      expect(closeBody!['notes'], 'Chốt vụ đạt chuẩn VietGAP');
    },
  );
}
