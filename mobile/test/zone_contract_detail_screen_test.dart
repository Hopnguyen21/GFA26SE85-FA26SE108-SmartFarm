import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:smartfarm_mobile/core/models/models.dart';
import 'package:smartfarm_mobile/core/services/api_service.dart';
import 'package:smartfarm_mobile/features/contracts/zone_contract_forms.dart';

http.Response _json(Object body, [int code = 200]) => http.Response.bytes(
  utf8.encode(jsonEncode(body)),
  code,
  headers: {'content-type': 'application/json; charset=utf-8'},
);

Map<String, dynamic> _contract({
  int days = 200,
  String status = 'Active',
  bool withExtras = true,
}) => {
  'id': 'c1',
  'tenantId': 't1',
  'farmId': 'f1',
  'farmName': 'Trại A',
  'zoneId': 'z1',
  'zoneName': 'Zone 1',
  'contractNumber': 'HD-SR-ABCD1234',
  'cropType': 'Cà chua',
  'monthlyRentVnd': 1000000,
  'depositVnd': 3600000,
  'totalContractValueVnd': withExtras ? 17000000 : 12000000,
  'startDate': '2026-11-01',
  'endDate': '2027-11-01',
  'status': status,
  'statusText': days < 0 ? 'Đã hết hạn' : 'Đang hiệu lực',
  'daysRemaining': days,
  'lesseeName': 'Lê Văn An',
  'signedAtUtc': '2026-11-01T03:00:00Z',
  if (withExtras) ...{
    'contractPackageName': 'Gói Premium',
    'isCustomPackage': true,
    'parentContractNumber': 'HD-OLD-1',
    'specialTerms': 'Bảo hành 24 tháng.',
    'equipment': [
      {
        'code': 'GW-1',
        'name': 'Gateway ESP32',
        'category': 'GATEWAY',
        'unit': 'cái',
        'quantity': 1,
        'unitPrice': 2000000,
      },
      {
        'code': 'SN-1',
        'name': 'Cảm biến đất',
        'category': 'SENSOR_NODE',
        'unit': 'cái',
        'quantity': 3,
        'unitPrice': 500000,
      },
    ],
    'renewals': [
      {
        'id': 'r1',
        'newEndDate': '2028-11-01',
        'renewalValueVnd': 5000000,
        'notes': 'Gia hạn 1 năm',
        'createdAtUtc': '2027-10-01T00:00:00Z',
      },
    ],
  },
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  var body = _contract();

  Future<http.Response> handler(http.Request r) async {
    if (r.url.path == '/api/v1/zone-contracts/c1') return _json(body);
    return http.Response('', 404);
  }

  setUpAll(() async {
    await initializeDateFormatting('vi_VN');
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
    ApiService.setTokens(
      accessToken: 't',
      refreshToken: 'r',
      email: 'o@b.c',
      role: 'FarmOwner',
    );
  });

  Future<void> pump(WidgetTester tester, {double width = 900}) async {
    tester.view.physicalSize = Size(width, 3600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await http.runWithClient(() async {
      await tester.pumpWidget(
        MaterialApp(
          home: ZoneContractDetailScreen(
            contract: ZoneContractModel.fromJson(body),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }, () => MockClient(handler));
  }

  testWidgets(
    'hiển thị đủ các khối như web: banner, vị trí, khách hàng, tiền, thiết bị, điều khoản, gia hạn',
    (tester) async {
      body = _contract();
      await pump(tester);
      expect(find.text('Chi tiết hợp đồng #HD-SR-ABCD1234'), findsOneWidget);
      expect(find.textContaining('còn 200 ngày'), findsOneWidget);
      expect(find.text('Thông tin Vị trí & Cây trồng'), findsOneWidget);
      expect(
        find.textContaining('Gói Premium · Riêng khách hàng'),
        findsOneWidget,
      );
      expect(find.text('HD-OLD-1'), findsOneWidget);
      expect(find.text('Lê Văn An'), findsOneWidget);
      expect(find.textContaining('Tạm ứng khi ký ('), findsOneWidget);
      expect(find.textContaining('17.000.000'), findsOneWidget);
      expect(find.textContaining('8.400.000'), findsNothing);
      expect(find.text('Tổng giá trị hợp đồng'), findsOneWidget);
      expect(find.textContaining('2 loại · tổng 4 thiết bị'), findsOneWidget);
      expect(find.text('Gateway'), findsOneWidget);
      expect(find.text('Cảm biến'), findsOneWidget);
      expect(find.text('3 cái'), findsOneWidget);
      expect(find.text('Bảo hành 24 tháng.'), findsOneWidget);
      expect(find.text('Lịch sử gia hạn'), findsOneWidget);
      expect(find.text('01/11/2028'), findsOneWidget);
      expect(find.textContaining('5.000.000'), findsOneWidget);
    },
  );

  testWidgets('sắp hết hạn / đã hết hạn: banner cảnh báo theo số ngày', (
    tester,
  ) async {
    body = _contract(days: 10);
    await pump(tester);
    expect(find.textContaining('sắp hết hạn trong 10 ngày'), findsOneWidget);
    body = _contract(days: -3, status: 'Expired');
    await tester.pumpWidget(const SizedBox());
    await pump(tester);
    expect(find.textContaining('đã hết hạn hiệu lực'), findsOneWidget);
  });

  testWidgets(
    'hợp đồng không có thiết bị/gia hạn: báo trống, không bịa dữ liệu',
    (tester) async {
      body = _contract(withExtras: false);
      await pump(tester);
      expect(
        find.text('Hợp đồng này chưa ghi nhận danh mục thiết bị.'),
        findsOneWidget,
      );
      expect(find.textContaining('Gói hợp đồng'), findsNothing);
      expect(find.text('Chưa có lần gia hạn nào.'), findsOneWidget);
    },
  );

  group(
    'trạng thái hợp đồng Zone (enum backend: Active, ExpiringSoon, Expired, Terminated, Renewed)',
    () {
      ZoneContractModel m(String status, int days) =>
          ZoneContractModel.fromJson(
            _contract(days: days, status: status, withExtras: false),
          );

      test(
        'ExpiringSoon là hợp đồng đang chạy: tính vào đang hiệu lực và sắp hết hạn',
        () {
          final c = m('ExpiringSoon', 10);
          expect(c.status, 'ExpiringSoon');
          expect(c.isActive, isTrue);
          expect(c.isExpiringSoon, isTrue);
        },
      );

      test('Active còn nhiều ngày: đang hiệu lực, chưa sắp hết hạn', () {
        final c = m('Active', 200);
        expect(c.isActive, isTrue);
        expect(c.isExpiringSoon, isFalse);
      });

      test(
        'Renewed / Terminated / Expired: không còn hiệu lực, không tính sắp hết hạn dù còn ≤30 ngày',
        () {
          for (final s in ['Renewed', 'Terminated', 'Expired']) {
            final c = m(s, 10);
            expect(c.isActive, isFalse, reason: s);
            expect(c.isExpiringSoon, isFalse, reason: s);
          }
        },
      );

      test('số enum dự phòng đúng thứ tự backend', () {
        expect(m('1', 5).status, 'ExpiringSoon');
        expect(m('2', 5).status, 'Expired');
        expect(m('3', 5).status, 'Terminated');
        expect(m('4', 5).status, 'Renewed');
      });
    },
  );

  testWidgets('đã tái ký / chấm dứt: banner xám, không báo còn hiệu lực', (
    tester,
  ) async {
    body = _contract(status: 'Renewed', days: 10);
    await pump(tester);
    expect(find.textContaining('đã được tái ký'), findsOneWidget);
    expect(find.textContaining('sắp hết hạn'), findsNothing);
  });

  testWidgets('hợp đồng đã cọc 40% giữ tỷ lệ theo số tiền trên hợp đồng', (
    tester,
  ) async {
    body = {
      ..._contract(withExtras: false),
      'depositVnd': 4800000,
      'vatPercent': 10,
    };
    await pump(tester);
    expect(find.text('Tạm ứng khi ký (40%)'), findsOneWidget);
    expect(find.text('Thuế VAT (10%)'), findsOneWidget);
  });

  testWidgets('giữ số cọc khi tổng ghi nhận không đủ tách tiền gia hạn', (
    tester,
  ) async {
    body = {
      ..._contract(),
      'totalContractValueVnd': 60000000,
      'depositVnd': 10000000,
      'vatAmountVnd': 5700000,
    };
    await pump(tester);
    expect(find.textContaining('10.000.000'), findsOneWidget);
    expect(find.text('Tổng giá trị hợp đồng'), findsOneWidget);
    expect(find.text('Tạm ứng khi ký (16,67%)'), findsOneWidget);
    expect(find.textContaining('50.000.000'), findsOneWidget);
    expect(find.text('Giá trị sau tạm ứng (83,33%)'), findsOneWidget);
  });

  testWidgets('hiển thị tiền và VAT của hợp đồng 5,4 triệu theo dữ liệu API', (
    tester,
  ) async {
    body = {
      ..._contract(withExtras: false),
      'totalContractValueVnd': 5400000,
      'subtotalVnd': 5000000,
      'depositVnd': 1620000,
      'vatPercent': 0,
      'vatAmountVnd': 400000,
    };
    await pump(tester, width: 320);
    expect(find.text('Đơn giá thuê tháng'), findsOneWidget);
    expect(find.textContaining('5.400.000'), findsOneWidget);
    expect(find.text('Thuế VAT'), findsOneWidget);
    expect(find.textContaining(RegExp(r'^400\.000')), findsOneWidget);
    expect(find.text('Thuế VAT (8%)'), findsNothing);
    expect(find.textContaining('1.620.000'), findsOneWidget);
    expect(find.textContaining('3.780.000'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'hợp đồng chờ nghiệm thu (isPendingAcceptance): hiện banner chờ nghiệm thu, bảo hành tính từ ngày nghiệm thu, ẩn gia hạn',
    (tester) async {
      body = {
        ..._contract(days: 10),
        'status': 'Active',
        'statusText': 'Chờ nghiệm thu (đã cọc)',
        'isPendingAcceptance': true,
        'warrantyMonths': 24,
        'warrantyStartDate': null,
        'warrantyEndDate': null,
      };
      final model = ZoneContractModel.fromJson(body);
      expect(model.isPendingAcceptance, isTrue);
      expect(model.isExpiringSoon, isFalse);
      expect(model.canRenewPackage, isFalse);

      await pump(tester);
      expect(find.text('Chờ nghiệm thu (đã cọc)'), findsOneWidget);
      expect(
        find.textContaining('Mốc thời hạn hợp đồng và bảo hành thiết bị sẽ bắt đầu tính từ ngày nghiệm thu'),
        findsOneWidget,
      );
      expect(find.text('Chờ nghiệm thu'), findsOneWidget);
      expect(find.text('Tính sau khi nghiệm thu'), findsOneWidget);
      expect(find.text('Bảo hành (24 tháng)'), findsOneWidget);
      expect(find.text('Bắt đầu từ ngày nghiệm thu'), findsOneWidget);
      expect(find.text('Gia hạn gói dịch vụ'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );
}
