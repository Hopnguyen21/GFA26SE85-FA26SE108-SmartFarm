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
import 'package:smartfarm_mobile/features/auth/register_screen.dart';
import 'package:smartfarm_mobile/features/contracts/contracts_depreciation_screen.dart';
import 'package:smartfarm_mobile/features/devices/device_health_screen.dart';
import 'package:smartfarm_mobile/features/profile/profile_screen.dart';
import 'package:smartfarm_mobile/features/support/field_survey_logic.dart';
import 'package:smartfarm_mobile/features/support/field_survey_report_screen.dart';

http.Response _json(Object body, [int status = 200]) => http.Response.bytes(
  utf8.encode(jsonEncode(body)),
  status,
  headers: {'content-type': 'application/json; charset=utf-8'},
);

void main() {
  setUpAll(() {
    FlutterSecureStorage.setMockInitialValues({});
    SharedPreferences.setMockInitialValues({});
  });

  tearDown(() {
    ApiService.resetClientForTesting();
  });

  testWidgets('RegisterScreen updates live password checklist as user types', (
    tester,
  ) async {
    await tester.pumpWidget(const MaterialApp(home: RegisterScreen()));
    await tester.pumpAndSettle();

    expect(find.text('Ít nhất 8 ký tự'), findsOneWidget);
    expect(find.text('Chữ hoa (A–Z)'), findsOneWidget);
    expect(find.text('Chữ thường (a–z)'), findsOneWidget);
    expect(find.text('Chữ số (0–9)'), findsOneWidget);
    expect(find.text('Ký tự đặc biệt (@#\$!...)'), findsOneWidget);
    expect(find.byIcon(Icons.check_circle), findsNothing);

    final passwordField = find.byType(TextField).at(3);
    await tester.enterText(passwordField, 'Abcdef1!');
    await tester.pump();

    expect(find.byIcon(Icons.check_circle), findsNWidgets(5));
  });

  testWidgets('ProfileScreen shows grouped menu and opens Help Guide sheet', (
    tester,
  ) async {
    final provider = FarmProvider();
    provider.switchRole('OWNER');

    await tester.pumpWidget(
      MaterialApp(
        home: ChangeNotifierProvider<FarmProvider>.value(
          value: provider,
          child: const ProfileScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('VẬN HÀNH & GIÁM SÁT'), findsOneWidget);
    expect(find.text('TÀI KHOẢN & CÀI ĐẶT'), findsOneWidget);

    final helpTile = find.text('Trợ giúp & Hướng dẫn sử dụng');
    await tester.ensureVisible(helpTile);
    await tester.pumpAndSettle();
    await tester.tap(helpTile);
    await tester.pumpAndSettle();

    expect(find.text('Trợ giúp & Hướng dẫn nhanh'), findsOneWidget);
    expect(find.textContaining('1900 6899'), findsOneWidget);

    provider.dispose();
  });

  testWidgets(
    'ContractsDepreciationScreen shows All-Zones option when multiple zones exist',
    (tester) async {
      ApiService.setClientForTesting(
        MockClient((req) async => _json(const [])),
      );
      final provider = FarmProvider();
      provider.switchRole('OWNER');
      provider.setZonesForTesting([
        ZoneModel(
          zoneId: 'z1',
          farmId: 'f1',
          farmName: 'Farm 1',
          fieldId: 'fd1',
          fieldName: 'Field 1',
          name: 'Zone A',
          currentCrop: 'Cà chua',
          currentStage: 'Ra hoa',
          areaM2: 500,
          currentSoilMoisture: 60,
          currentTemp: 25,
          currentHumidity: 70,
          currentLux: 20000,
        ),
        ZoneModel(
          zoneId: 'z2',
          farmId: 'f1',
          farmName: 'Farm 1',
          fieldId: 'fd1',
          fieldName: 'Field 1',
          name: 'Zone B',
          currentCrop: 'Dưa lưới',
          currentStage: 'Đậu quả',
          areaM2: 600,
          currentSoilMoisture: 62,
          currentTemp: 26,
          currentHumidity: 68,
          currentLux: 22000,
        ),
      ]);

      await tester.pumpWidget(
        MaterialApp(
          home: ChangeNotifierProvider<FarmProvider>.value(
            value: provider,
            child: const ContractsDepreciationScreen(initialZoneId: 'z1'),
          ),
        ),
      );
      await tester.pumpAndSettle();
      provider.setZonesForTesting([
        ZoneModel(
          zoneId: 'z1',
          farmId: 'f1',
          farmName: 'Farm 1',
          fieldId: 'fd1',
          fieldName: 'Field 1',
          name: 'Zone A',
          currentCrop: 'Cà chua',
          currentStage: 'Ra hoa',
          areaM2: 500,
          currentSoilMoisture: 60,
          currentTemp: 25,
          currentHumidity: 70,
          currentLux: 20000,
        ),
        ZoneModel(
          zoneId: 'z2',
          farmId: 'f1',
          farmName: 'Farm 1',
          fieldId: 'fd1',
          fieldName: 'Field 1',
          name: 'Zone B',
          currentCrop: 'Dưa lưới',
          currentStage: 'Đậu quả',
          areaM2: 600,
          currentSoilMoisture: 62,
          currentTemp: 26,
          currentHumidity: 68,
          currentLux: 22000,
        ),
      ]);
      await tester.pumpAndSettle();

      final fieldFinder = find.byKey(const ValueKey('zone-z1'));
      expect(fieldFinder, findsOneWidget);
      await tester.tap(fieldFinder);
      await tester.pumpAndSettle();

      expect(find.text('Tất cả Zone (2)'), findsWidgets);
      await tester.tap(find.text('Tất cả Zone (2)').last);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('zone-__ALL__')), findsOneWidget);
      provider.dispose();
    },
  );

  testWidgets('DeviceHealthScreen filters devices by status chips', (
    tester,
  ) async {
    ApiService.setClientForTesting(
      MockClient((req) async {
        final p = req.url.path;
        if (p == '/api/v1/farms/f1/gateways') {
          return _json([
            {
              'gatewayId': 'g1',
              'gatewaySerial': 'GW-ONLINE',
              'lastSeenAtUtc': DateTime.now().toUtc().toIso8601String(),
              'telemetryIntervalSec': 60,
            },
          ]);
        }
        if (p == '/api/v1/farms/f1/devices') {
          return _json([
            {
              'deviceId': 'd1',
              'hardwareAddress': 'NODE-OFFLINE',
              'deviceType': 'SensorNode',
              'zoneId': 'z1',
              'lastSeenAtUtc': DateTime.now()
                  .toUtc()
                  .subtract(const Duration(hours: 5))
                  .toIso8601String(),
            },
          ]);
        }
        return _json(const []);
      }),
    );

    final provider = FarmProvider();
    provider.switchRole('OWNER');
    provider.setFarmsForTesting([
      FarmModel(
        farmId: 'f1',
        name: 'Farm 1',
        address: 'Đà Lạt',
        totalAreaM2: 1000,
        zonesCount: 1,
      ),
    ]);
    provider.setSelectedFarmIdForTesting('f1');

    await tester.pumpWidget(
      MaterialApp(
        home: ChangeNotifierProvider<FarmProvider>.value(
          value: provider,
          child: const DeviceHealthScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Tất cả (2)'), findsOneWidget);
    expect(find.text('Ngoại tuyến (1)'), findsOneWidget);
    expect(find.text('Trực tuyến (1)'), findsOneWidget);

    await tester.tap(find.text('Ngoại tuyến (1)'));
    await tester.pumpAndSettle();
    expect(find.text('DANH SÁCH THIẾT BỊ (1)'), findsOneWidget);

    provider.dispose();
  });

  testWidgets(
    'FieldSurveyReportScreen prompts confirmation when leaving with unsaved edits',
    (tester) async {
      ApiService.setClientForTesting(
        MockClient((req) async => _json(const {}, 404)),
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (ctx) => Scaffold(
              body: ElevatedButton(
                onPressed: () => Navigator.push(
                  ctx,
                  MaterialPageRoute(
                    builder: (_) => const FieldSurveyReportScreen(
                      target: FieldSurveyTarget(
                        farmId: 'f1',
                        farmName: 'Farm 1',
                      ),
                    ),
                  ),
                ),
                child: const Text('Open Survey'),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Open Survey'));
      await tester.pumpAndSettle();

      await tester.enterText(
        find.byKey(const ValueKey('fs-location')),
        'Khu nhà kính số 1',
      );
      await tester.pump();

      await tester.pageBack();
      await tester.pumpAndSettle();

      expect(find.text('Có nội dung chưa lưu'), findsOneWidget);
      expect(find.text('Ở lại'), findsOneWidget);
      expect(find.text('Thoát không lưu'), findsOneWidget);

      await tester.tap(find.text('Thoát không lưu'));
      await tester.pumpAndSettle();
      expect(find.text('Open Survey'), findsOneWidget);
    },
  );
}
