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
import 'package:smartfarm_mobile/features/contracts/contracts_depreciation_screen.dart';
import 'package:smartfarm_mobile/features/contracts/zone_contract_forms.dart';

http.Response _json(Object o) => http.Response.bytes(
  utf8.encode(jsonEncode(o)),
  200,
  headers: {'content-type': 'application/json; charset=utf-8'},
);

String _ymd(DateTime d) =>
    '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

Map<String, dynamic> _contract(String no, String status, DateTime end) => {
  'id': no,
  'zoneId': 'z1',
  'zoneName': 'Zone 1',
  'contractNumber': no,
  'status': status,
  'startDate': '2025-01-01',
  'endDate': _ymd(end),
  'daysRemaining': end.difference(DateTime.now()).inDays,
  'lesseeName': 'Owner',
  'monthlyRentVnd': 1000000,
  if (no != 'HD-HET-HAN') 'contractPackageId': 'package-1',
  'depositVnd': 0,
  'totalContractValueVnd': 12000000,
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  var contracts = <Map<String, dynamic>>[];

  Future<http.Response> handler(http.Request r) async {
    if (r.url.path == '/api/v1/zones/z1/contracts') return _json(contracts);
    if (r.url.path == '/api/v1/contract-packages') {
      return _json([
        {
          'id': 'pkg-basic',
          'packageName': 'Gói Cơ bản',
          'durationMonths': 12,
          'price': 1000000,
          'status': 'Active',
        },
      ]);
    }
    if (r.method == 'POST' && r.url.path.endsWith('/renew-package')) {
      return _json({
        'bill': {'billId': 'bill-1', 'billCode': 'GH-DEMO'},
        'packageName': 'Gói Cơ bản',
        'monthsAdded': 12,
        'proposedEndDate': '2028-11-25',
        'finalAmount': 900000,
      });
    }
    return http.Response('[]', 200);
  }

  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
    ApiService.setTokens(
      accessToken: 't',
      refreshToken: 'r',
      email: 'o@b.c',
      role: 'FarmOwner',
    );
    await http.runWithClient(
      () => SupportApi.getServiceRequests().catchError(
        (_) => <Map<String, dynamic>>[],
      ),
      () => MockClient(handler),
    );
  });

  testWidgets(
    'Owner: hợp đồng có gói gia hạn được sau khi hết hạn; hợp đồng cũ thiếu gói tạo yêu cầu mới',
    (tester) async {
      contracts = [
        _contract(
          'HD-CON-HAN',
          'Active',
          DateTime.now().add(const Duration(days: 200)),
        ),
        _contract(
          'HD-HET-HAN',
          'Expired',
          DateTime.now().subtract(const Duration(days: 30)),
        ),
        _contract(
          'HD-HET-HAN-CO-GOI',
          'Expired',
          DateTime.now().subtract(const Duration(days: 60)),
        ),
      ];
      tester.view.physicalSize = const Size(600, 3000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final zone = ZoneModel.fromJson(
        {'zoneId': 'z1', 'name': 'Zone 1', 'areaM2': 10},
        farmId: 'f1',
        fieldId: 'fl1',
        farmName: 'Farm',
      );
      final provider = FarmProvider()..switchRole('OWNER');
      await http.runWithClient(() async {
        await tester.pumpWidget(
          ChangeNotifierProvider.value(
            value: provider,
            child: MaterialApp(
              home: ContractsDepreciationScreen(lockedZone: zone),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.textContaining('HD-CON-HAN'), findsWidgets);
        expect(find.textContaining('HD-HET-HAN'), findsWidgets);
        expect(find.text('Gia hạn gói'), findsNWidgets(2));
        expect(find.text('Tạo yêu cầu mới'), findsOneWidget);
        await tester.pumpWidget(const SizedBox());
        provider.dispose();
        await tester.pump(const Duration(seconds: 12));
      }, () => MockClient(handler));
    },
  );

  testWidgets('Owner xem giá gia hạn gói trước khi lập hóa đơn', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final contract = ZoneContractModel.fromJson(
      _contract('HD-DEMO', 'Active', DateTime(2027, 11, 25)),
    );
    final provider = FarmProvider()..switchRole('OWNER');
    await tester.pumpWidget(
      ChangeNotifierProvider.value(
        value: provider,
        child: MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => showRenewalSheet(context, contract),
                child: const Text('Mở gia hạn'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Mở gia hạn'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Gói Cơ bản (12 tháng)'), findsOneWidget);
    expect(find.text('Thời hạn cộng thêm: 12 tháng'), findsOneWidget);
    expect(find.text('Hạn mới dự kiến: 25/11/2028'), findsOneWidget);
    expect(find.textContaining('1.000.000'), findsOneWidget);
    expect(find.text('Lập hóa đơn và thanh toán'), findsOneWidget);
    expect(find.byType(TextField), findsNothing);
    await tester.tap(find.text('Lập hóa đơn và thanh toán'));
    await tester.pumpAndSettle();
    expect(
      tester.widget<TextField>(find.byType(TextField).first).controller?.text,
      'GH-DEMO',
    );
    await tester.tap(find.byTooltip('Xóa bộ lọc tìm kiếm'));
    await tester.pumpAndSettle();
    expect(
      tester.widget<TextField>(find.byType(TextField).first).controller?.text,
      isEmpty,
    );
    await tester.pumpWidget(const SizedBox());
    provider.dispose();
    await tester.pump(const Duration(seconds: 12));
  });
}
