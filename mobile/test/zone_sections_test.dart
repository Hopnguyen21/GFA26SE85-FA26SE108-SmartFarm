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
import 'package:smartfarm_mobile/features/crops/widgets/season_profile_preview.dart';
import 'package:smartfarm_mobile/features/support/support_requests_screen.dart';
import 'package:smartfarm_mobile/features/zones/widgets/zone_contracts_section.dart';
import 'package:smartfarm_mobile/features/zones/widgets/zone_depreciation_section.dart';
import 'package:smartfarm_mobile/features/zones/widgets/zone_seasons_section.dart';
import 'package:smartfarm_mobile/features/zones/widgets/zone_support_section.dart';

Future<http.Response> Function(http.Request) handler = (_) async =>
    http.Response('[]', 200);
final calls = <http.Request>[];

http.Response utf8Json(Object o, [int code = 200]) => http.Response.bytes(
  utf8.encode(jsonEncode(o)),
  code,
  headers: {'content-type': 'application/json; charset=utf-8'},
);

final _zone = ZoneModel.fromJson(
  {'zoneId': 'z1', 'name': 'Nhà màng 1', 'areaM2': 100},
  farmId: 'f1',
  fieldId: 'fl1',
  farmName: 'Trang trại A',
);

FarmProvider? _provider;

Future<void> _pump(WidgetTester tester, Widget child) async {
  tester.view.physicalSize = const Size(600, 3000);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  final provider = _provider = FarmProvider();
  await tester.pumpWidget(
    ChangeNotifierProvider.value(
      value: provider,
      child: MaterialApp(
        home: child is SupportRequestsScreen
            ? child
            : Scaffold(body: SingleChildScrollView(child: child)),
      ),
    ),
  );
  await tester.pumpAndSettle();
  await tester.pumpAndSettle();
}

Future<void> _dispose(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox());
  await tester.pump(const Duration(seconds: 1));
  _provider?.dispose();
  _provider = null;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
    await http.runWithClient(
      () => SupportApi.getServiceRequests(),
      () => MockClient((req) async {
        calls.add(req);
        return handler(req);
      }),
    );
  });

  setUp(() {
    calls.clear();
    SharedPreferences.setMockInitialValues({});
    ApiService.setTokens(
      accessToken: 't',
      refreshToken: 'r',
      email: 'a@b.c',
      role: 'FarmOwner',
    );
  });

  testWidgets('xem hồ sơ: Thử lại tải được sau lỗi API', (tester) async {
    var requests = 0;
    handler = (r) async {
      if (r.url.path.endsWith('/growth-profiles/p1/stages')) {
        return ++requests == 1
            ? utf8Json({'detail': 'unavailable'}, 500)
            : utf8Json([]);
      }
      return utf8Json({});
    };
    await tester.pumpWidget(
      const MaterialApp(home: SeasonProfilePreview(profileId: 'p1')),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Thử lại'));
    await tester.pumpAndSettle();
    expect(requests, 2);
    expect(find.textContaining('Không tải được hồ sơ'), findsNothing);
  });

  testWidgets('khấu hao: Tải lại tải được sau lỗi API', (tester) async {
    var requests = 0;
    handler = (r) async {
      if (r.url.path.endsWith('/zones/z1/depreciations') && ++requests == 1) {
        return utf8Json({'detail': 'unavailable'}, 500);
      }
      return utf8Json([]);
    };
    await _pump(tester, ZoneDepreciationSection(zone: _zone));
    expect(find.textContaining('Không tải được khấu hao'), findsOneWidget);
    await tester.tap(find.byTooltip('Tải lại khấu hao'));
    await tester.pumpAndSettle();
    expect(requests, 2);
    expect(find.text('Zone chưa có hồ sơ khấu hao.'), findsOneWidget);
    await _dispose(tester);
  });

  group('vụ trồng của Zone', () {
    testWidgets(
      'chỉ hiện vụ của Zone này; nút theo trạng thái; ID "null" không mở được giai đoạn',
      (tester) async {
        handler = (r) async {
          if (r.url.path == '/api/v1/planting-seasons') {
            return utf8Json([
              {
                'seasonId': 's1',
                'zoneId': 'z1',
                'name': 'Vụ đang chạy',
                'status': 'InProgress',
                'cropName': 'Dưa lưới',
                'growthProfileId': 'p1',
                'growthProfileName': 'VietGAP',
                'currentGrowthStageName': 'Cây con',
                'startDate': '2026-11-01',
                'expectedEndDate': '2027-01-20',
              },
              {
                'seasonId': 's2',
                'zoneId': 'z1',
                'name': 'Vụ đã hủy',
                'status': 'Cancelled',
                'cropName': 'Cà chua',
                'growthProfileId': null,
                'startDate': '2020-01-01',
                'expectedEndDate': '2026-03-01',
              },
              {
                'seasonId': 's3',
                'zoneId': 'khac',
                'name': 'Vụ của Zone khác',
                'status': 'InProgress',
                'startDate': '2026-11-02',
              },
            ]);
          }
          return utf8Json([]);
        };
        await _pump(tester, ZoneSeasonsSection(zone: _zone));

        expect(find.text('Vụ đang chạy'), findsOneWidget);
        // Mùa vụ cũ được thu gọn mặc định trong dropdown Mùa vụ cũ (1).
        expect(find.text('Mùa vụ cũ (1)'), findsOneWidget);
        expect(find.text('Vụ đã hủy'), findsNothing);
        expect(find.text('Đã hủy'), findsNothing);
        expect(
          find.text('Vụ của Zone khác'),
          findsNothing,
          reason: 'không lấy vụ của Zone khác',
        );
        expect(find.text('Đang canh tác'), findsOneWidget);
        expect(
          find.text('Lịch tưới theo ngày'),
          findsOneWidget,
          reason: 'chỉ vụ Planned/InProgress có lịch tưới',
        );
        expect(
          find.text('Thu hoạch'),
          findsOneWidget,
          reason: 'vụ đang canh tác mở được Thu hoạch (vụ đã hủy thì không)',
        );
        expect(
          find.text('Kết thúc mùa vụ'),
          findsOneWidget,
          reason: 'Owner thấy nút Kết thúc mùa vụ cho vụ đang canh tác',
        );

        // Mở dropdown Mùa vụ cũ (1) để xem chi tiết vụ đã hủy.
        await tester.tap(
          find.byKey(const ValueKey('past_seasons_dropdown_toggle')),
        );
        await tester.pumpAndSettle();
        expect(find.text('Vụ đã hủy'), findsOneWidget);
        expect(find.text('Đã hủy'), findsOneWidget);
        expect(find.text('Giai đoạn (thiếu hồ sơ)'), findsOneWidget);
        final stageButton = tester.widget<TextButton>(
          find.widgetWithText(TextButton, 'Giai đoạn (thiếu hồ sơ)'),
        );
        expect(stageButton.onPressed, isNull);
        // Zone đã có vụ đang canh tác: không cho tạo thêm vụ, chỉ báo lý do.
        expect(find.text('Tạo vụ trồng cho Zone này'), findsNothing);
        expect(find.textContaining('chưa tạo được vụ mới'), findsOneWidget);
        expect(
          calls.any((c) => c.url.queryParameters['zoneId'] == 'z1'),
          isTrue,
        );
        expect(
          calls.any((c) => c.url.toString().contains('farmingSeasonId')),
          isFalse,
        );
        await _dispose(tester);
      },
    );

    testWidgets(
      'có vụ đang canh tác: vụ dự kiến KHÔNG có nút Bắt đầu vụ (chỉ báo lý do); chưa có vụ đang chạy thì bắt đầu và tạo vụ được',
      (tester) async {
        final planned = {
          'seasonId': 'sp',
          'zoneId': 'z1',
          'name': 'Vụ dự kiến',
          'status': 'Planned',
          'growthProfileId': 'p1',
          'startDate': '2026-11-01',
          'expectedEndDate': '2027-02-01',
        };
        handler = (r) async => r.url.path == '/api/v1/planting-seasons'
            ? utf8Json([
                {
                  'seasonId': 'sr',
                  'zoneId': 'z1',
                  'name': 'Vụ đang chạy',
                  'status': 'InProgress',
                  'growthProfileId': 'p1',
                  'startDate': '2026-10-01',
                  'expectedEndDate': '2027-01-01',
                },
                planned,
              ])
            : utf8Json([]);
        await _pump(tester, ZoneSeasonsSection(zone: _zone));
        expect(find.text('Bắt đầu vụ'), findsNothing);
        expect(
          find.textContaining('thu hoạch hoặc kết thúc vụ đó trước'),
          findsOneWidget,
        );
        expect(find.text('Tạo vụ trồng cho Zone này'), findsNothing);
        await _dispose(tester);

        // Chỉ có vụ dự kiến: bắt đầu được và tạo vụ mới được.
        handler = (r) async => r.url.path == '/api/v1/planting-seasons'
            ? utf8Json([planned])
            : utf8Json([]);
        await _pump(tester, ZoneSeasonsSection(zone: _zone));
        expect(find.text('Bắt đầu vụ'), findsOneWidget);
        expect(find.text('Tạo vụ trồng cho Zone này'), findsOneWidget);
        await _dispose(tester);
      },
    );

    testWidgets('chưa có vụ: trạng thái rỗng; lỗi tải: có thử lại', (
      tester,
    ) async {
      handler = (_) async => utf8Json([]);
      await _pump(tester, ZoneSeasonsSection(zone: _zone));
      expect(find.text('Zone chưa có vụ trồng nào.'), findsOneWidget);
      await _dispose(tester);

      handler = (_) async => utf8Json({'message': 'Máy chủ bận'}, 500);
      await _pump(tester, ZoneSeasonsSection(zone: _zone));
      expect(find.textContaining('Không tải được vụ trồng'), findsOneWidget);
      expect(find.text('Thử lại'), findsOneWidget);
      await _dispose(tester);
    });

    test('validId loại bỏ null, rỗng và chuỗi "null"', () {
      expect(validId(null), isNull);
      expect(validId(''), isNull);
      expect(validId('null'), isNull);
      expect(validId(' NULL '), isNull);
      expect(validId('abc'), 'abc');
    });
  });

  group('hợp đồng của Zone', () {
    testWidgets(
      'báo giá Confirmed của phiếu cũ hiện là Hợp đồng đang áp dụng khớp Web',
      (tester) async {
        handler = (r) async => switch (r.url.path) {
          '/api/v1/service-requests' => utf8Json([
            {
              'id': 'legacy',
              'zoneId': 'z1',
              'failureCode': 'MAINTENANCE_PREVENTIVE',
              'status': 'Closed',
            },
          ]),
          '/api/v1/service-requests/legacy/quotation' => utf8Json({
            'id': '82000000-0000-0000-0000-000000000001',
            'status': 'Confirmed',
            'totalAmount': 5400000,
            'deposit30Percent': 1620000,
            'vatPercent': 8,
            'vatAmount': 400000,
          }),
          _ => utf8Json([]),
        };
        await _pump(tester, ZoneContractsSection(zone: _zone, canManage: true));
        expect(find.text('Hợp đồng đang áp dụng'), findsOneWidget);
        expect(find.text('HD-SR-82000000'), findsOneWidget);
        expect(find.text('ĐANG HOẠT ĐỘNG'), findsOneWidget);
        expect(find.text('Báo giá / yêu cầu đang xử lý'), findsNothing);
        await _dispose(tester);
      },
    );

    testWidgets(
      'báo giá chưa ký (SentToOwner) ở mục chờ xử lý, không đẩy hợp đồng đang áp dụng xuống lịch sử',
      (tester) async {
        handler = (r) async => switch (r.url.path) {
          '/api/v1/zones/z1/contracts' => utf8Json([
            {
              'id': 'current',
              'zoneId': 'z1',
              'contractNumber': 'HD-ZONE-01-2026',
              'status': 'Active',
              'endDate': '2099-12-31',
            },
          ]),
          '/api/v1/service-requests' => utf8Json([
            {'id': 'mine', 'zoneId': 'z1', 'failureCode': 'NEW_INSTALL'},
            {'id': 'other', 'zoneId': 'z2', 'failureCode': 'NEW_INSTALL'},
          ]),
          '/api/v1/service-requests/mine/quotation' => utf8Json({
            'id': '82000000-0000-0000-0000-000000000001',
            'status': 'SentToOwner',
            'totalAmount': 5400000,
          }),
          _ => utf8Json([]),
        };
        await _pump(tester, ZoneContractsSection(zone: _zone, canManage: true));
        expect(find.text('Hợp đồng đang áp dụng'), findsOneWidget);
        expect(find.text('HD-ZONE-01-2026'), findsOneWidget);
        expect(find.text('Báo giá / yêu cầu đang xử lý'), findsOneWidget);
        expect(find.text('HD-SR-82000000'), findsOneWidget);
        expect(
          find.textContaining('Chờ ký và tạm ứng · 5.400.000'),
          findsOneWidget,
        );
        expect(find.text('Lịch sử hợp đồng'), findsOneWidget);
        expect(
          calls.any((c) => c.url.path.contains('/other/quotation')),
          isFalse,
        );
        await _dispose(tester);
      },
    );

    testWidgets(
      'gọi API theo zoneId, lọc đúng Zone, hiển thị dữ liệu thật và nút tạo cho Owner',
      (tester) async {
        handler = (r) async {
          if (r.url.path == '/api/v1/zones/z1/contracts') {
            return utf8Json([
              {
                'id': 'old',
                'zoneId': 'z1',
                'contractNumber': 'HD-CU',
                'status': 'Expired',
                'totalContractValueVnd': 60000000,
              },
              {
                'id': 'c1',
                'zoneId': 'z1',
                'contractNumber': 'HD-2026-001',
                'startDate': '2020-01-01',
                'endDate': '2099-12-31',
                'status': 'Active',
                'statusText': 'Đang hiệu lực',
                'contractPackageId': 'package-1',
                'lesseeName': 'Công ty A',
                'totalContractValueVnd': 5400000,
              },
              {'id': 'c2', 'zoneId': 'khac', 'contractNumber': 'HD-KHAC'},
            ]);
          }
          return utf8Json([]);
        };
        await _pump(tester, ZoneContractsSection(zone: _zone, canManage: true));
        expect(find.text('HD-2026-001'), findsOneWidget);
        expect(find.text('HD-KHAC'), findsNothing);
        expect(find.text('Hợp đồng đang áp dụng'), findsOneWidget);
        expect(find.text('Lịch sử hợp đồng'), findsOneWidget);
        expect(find.text('Giá gốc trước chiết khấu'), findsNothing);
        expect(find.textContaining('60.000.000'), findsOneWidget);
        expect(
          tester.getTopLeft(find.text('HD-2026-001')).dy,
          lessThan(tester.getTopLeft(find.text('HD-CU')).dy),
        );
        expect(find.text('Đang hiệu lực'), findsOneWidget);
        expect(find.text('Gửi yêu cầu hỗ trợ kỹ thuật'), findsOneWidget);
        expect(
          calls.any((c) => c.url.path == '/api/v1/zones/z1/contracts'),
          isTrue,
        );
        expect(
          calls.any((c) => c.url.path == '/api/v1/zone-contracts'),
          isFalse,
          reason: 'không tải toàn bộ hợp đồng',
        );
        expect(find.text('Gia hạn gói'), findsOneWidget);
        await tester.tap(find.text('Yêu cầu mở rộng'));
        await tester.pumpAndSettle();
        expect(
          find.text('Yêu cầu mở rộng hợp đồng cho Nhà màng 1'),
          findsOneWidget,
        );
        expect(
          find.textContaining('mở rộng hợp đồng HD-2026-001'),
          findsOneWidget,
        );
        expect(calls.where((req) => req.method == 'POST'), isEmpty);
        await _dispose(tester);
      },
    );

    testWidgets(
      'chưa có hợp đồng: rỗng + nút tạo; Technician không có nút tạo; lỗi 403 hiện thông báo',
      (tester) async {
        handler = (_) async => utf8Json([]);
        await _pump(tester, ZoneContractsSection(zone: _zone, canManage: true));
        expect(find.textContaining('Zone chưa có hợp đồng.'), findsOneWidget);
        expect(find.text('Lịch sử hợp đồng'), findsOneWidget);
        expect(find.textContaining('Chưa có hợp đồng cũ'), findsOneWidget);
        expect(find.text('Gửi yêu cầu hỗ trợ kỹ thuật'), findsOneWidget);
        await _dispose(tester);

        await _pump(
          tester,
          ZoneContractsSection(zone: _zone, canManage: false),
        );
        expect(find.textContaining('Tạo hợp đồng'), findsNothing);
        await _dispose(tester);

        handler = (_) async =>
            utf8Json({'message': 'Bạn không có quyền xem hợp đồng'}, 403);
        await _pump(
          tester,
          ZoneContractsSection(zone: _zone, canManage: false),
        );
        expect(find.textContaining('Không tải được hợp đồng'), findsOneWidget);
        await _dispose(tester);
      },
    );
  });

  group('hỗ trợ kỹ thuật của Zone', () {
    testWidgets('lối tắt khấu hao mở form bảo trì đúng thiết bị', (
      tester,
    ) async {
      ApiService.setTokens(accessToken: 'demo', role: 'FarmOwner');
      handler = (_) async => utf8Json([]);
      await _pump(
        tester,
        SupportRequestsScreen(
          zone: _zone,
          openCreateForm: true,
          maintenanceDevice: 'Bơm số 1 · PUMP-01',
          maintenanceDeviceId: 'device-1',
        ),
      );
      expect(
        find.textContaining('Kiểm tra và bảo trì thiết bị Bơm số 1'),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('type-z1')), findsOneWidget);
      expect(calls.where((req) => req.method == 'POST'), isEmpty);
      await _dispose(tester);
    });
    Future<void> openForm(WidgetTester tester) async {
      await tester.tap(find.text('Gửi yêu cầu hỗ trợ kỹ thuật'));
      await tester.pumpAndSettle();
    }

    void route({http.Response Function(http.Request)? onPost}) {
      handler = (r) async {
        if (r.method == 'POST' &&
            r.url.path == '/api/v1/farms/f1/service-requests') {
          return onPost?.call(r) ??
              utf8Json({'id': 'abcdef12-0000', 'status': 'Open'}, 201);
        }
        if (r.url.path == '/api/v1/service-requests') {
          return utf8Json([
            {
              'id': 'r1',
              'zoneId': 'z1',
              'failureCode': 'SENSOR_OFFLINE',
              'description': 'Mất kết nối',
              'status': 'Open',
            },
            {
              'id': 'r2',
              'zoneId': 'khac',
              'failureCode': 'OTHER',
              'description': 'Zone khác',
              'status': 'Open',
            },
          ]);
        }
        if (r.url.path == '/api/v1/zones/z1/devices') {
          return utf8Json([
            {
              'deviceId': 'd1',
              'zoneId': 'z1',
              'hardwareAddress': 'AA:01',
              'deviceType': 'SensorNode',
            },
          ]);
        }
        return utf8Json([]);
      };
    }

    testWidgets(
      'nút đúng nhãn; chỉ liệt kê yêu cầu của Zone; gửi đúng API với Farm/Zone/thiết bị của Zone',
      (tester) async {
        route();
        await _pump(tester, ZoneSupportSection(zone: _zone, canCreate: true));
        expect(find.text('Gửi yêu cầu hỗ trợ kỹ thuật'), findsOneWidget);
        expect(find.text('Cảm biến mất kết nối'), findsOneWidget);
        expect(find.text('Zone khác'), findsNothing);

        await openForm(tester);
        expect(
          find.textContaining('Trang trại A › Nhà màng 1'),
          findsOneWidget,
        );
        await tester.tap(find.text('Không chọn thiết bị cụ thể'));
        await tester.pumpAndSettle();
        await tester.tap(find.textContaining('AA:01').last);
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byType(TextField),
          'Cảm biến độ ẩm không gửi số liệu từ sáng',
        );
        await tester.tap(find.text('Gửi'));
        await tester.pumpAndSettle();

        final post = calls.singleWhere((c) => c.method == 'POST');
        final body = jsonDecode(post.body) as Map<String, dynamic>;
        expect(post.url.path, '/api/v1/farms/f1/service-requests');
        expect(body['zoneId'], 'z1');
        expect(body['deviceId'], 'd1');
        expect(body['failureCode'], 'SENSOR_OFFLINE');
        expect(body.containsKey('farmingSeasonId'), isFalse);
        expect(
          find.textContaining(
            'Đã gửi yêu cầu hỗ trợ kỹ thuật · trạng thái: Chờ tiếp nhận',
          ),
          findsOneWidget,
        );
        await _dispose(tester);
      },
    );

    testWidgets(
      'thiếu mô tả: chặn; lỗi 409/403: giữ nội dung form và hiện lý do; không gửi lặp khi đang xử lý',
      (tester) async {
        route(
          onPost: (_) => utf8Json({
            'message': 'Thiết bị đang có yêu cầu hỗ trợ chưa đóng',
          }, 409),
        );
        await _pump(tester, ZoneSupportSection(zone: _zone, canCreate: true));
        await openForm(tester);
        await tester.tap(find.text('Gửi'));
        await tester.pumpAndSettle();
        expect(find.textContaining('Hãy mô tả sự cố'), findsOneWidget);
        expect(calls.where((c) => c.method == 'POST'), isEmpty);

        await tester.enterText(
          find.byType(TextField),
          'Nội dung mô tả giữ nguyên khi lỗi',
        );
        await tester.tap(find.text('Gửi'));
        await tester.pumpAndSettle();
        expect(
          find.textContaining('Thiết bị đang có yêu cầu hỗ trợ chưa đóng'),
          findsOneWidget,
        );
        expect(
          find.text('Nội dung mô tả giữ nguyên khi lỗi'),
          findsOneWidget,
          reason: 'giữ nội dung form',
        );
        expect(calls.where((c) => c.method == 'POST'), hasLength(1));
        await _dispose(tester);
      },
    );

    testWidgets(
      'không có quyền tạo (Technician): không có nút gửi, vẫn xem được danh sách',
      (tester) async {
        route();
        await _pump(tester, ZoneSupportSection(zone: _zone, canCreate: false));
        expect(find.text('Gửi yêu cầu hỗ trợ kỹ thuật'), findsNothing);
        expect(find.text('Cảm biến mất kết nối'), findsOneWidget);
        await _dispose(tester);
      },
    );
  });
}
