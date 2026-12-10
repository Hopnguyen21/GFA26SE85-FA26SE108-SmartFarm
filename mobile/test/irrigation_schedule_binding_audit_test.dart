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
import 'package:smartfarm_mobile/features/irrigation/schedules_automation_screen.dart';
import 'package:smartfarm_mobile/features/zones/widgets/zone_irrigation_panel.dart';
import 'package:smartfarm_mobile/features/zones/zone_operations_screens.dart';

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
  });

  tearDown(() => ApiService.setClientForTesting(null));

  testWidgets('lịch sử phân biệt ca tưới bị bỏ qua và phản hồi thiết bị', (
    tester,
  ) async {
    ApiService.setTokens(
      accessToken: 't',
      refreshToken: 'r',
      email: 'owner@smartfarm.demo',
      role: 'FarmOwner',
    );
    ApiService.setClientForTesting(
      MockClient((request) async {
        expect(request.url.path, '/api/v1/zones/z1/actuators/history');
        return _json({
          'commands': [
            {
              'status': 'Cancelled',
              'triggerSource': 'Schedule',
              'action': 'TurnOn',
              'errorCode': 'SCHEDULE_SKIPPED',
              'errorMessage': 'Dự báo mưa 73%, ngưỡng 70%.',
            },
            {
              'status': 'Cancelled',
              'triggerSource': 'Manual',
              'action': 'TurnOn',
            },
            {
              'status': 'Acknowledged',
              'triggerSource': 'Manual',
              'action': 'TurnOn',
              'observedState': 'Off',
            },
          ],
        });
      }),
    );
    final provider = FarmProvider();
    addTearDown(provider.dispose);
    await tester.pumpWidget(
      ChangeNotifierProvider.value(
        value: provider,
        child: MaterialApp(
          home: ActuatorHistoryScreen(
            zone: ZoneModel.fromJson({'zoneId': 'z1', 'name': 'Zone 1'}),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Bỏ qua ca tưới'), findsOneWidget);
    expect(find.text('Dự báo mưa 73%, ngưỡng 70%.'), findsOneWidget);
    expect(find.text('Đã hủy'), findsOneWidget);
    expect(find.text('Thiết bị đã nhận'), findsOneWidget);
    expect(find.text('Phản hồi cuối: Đã tắt'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets(
    'ZoneIrrigationPanel: bật tưới ngay giữ đủ thời lượng 25 phút (không bị cắt 15 phút) và không đoán bừa bơm khi Zone có 2 bơm',
    (tester) async {
      tester.view.physicalSize = const Size(480, 1400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      ApiService.setTokens(
        accessToken: 't',
        refreshToken: 'r',
        email: 'owner@smartfarm.demo',
        role: 'FarmOwner',
      );

      final commands = <Map<String, dynamic>>[];
      ApiService.setClientForTesting(
        MockClient((req) async {
          if (req.url.path == '/api/v1/zones/z1/actuators') {
            return _json([
              {
                'actuatorId': 'PUMP-1',
                'zoneId': 'z1',
                'name': 'Bơm 1',
                'actuatorType': 'PUMP',
                'status': 'OFF',
                'deviceStatus': 'Online',
                'isConnected': true,
              },
              {
                'actuatorId': 'PUMP-2',
                'zoneId': 'z1',
                'name': 'Bơm 2',
                'actuatorType': 'PUMP',
                'status': 'OFF',
                'deviceStatus': 'Online',
                'isConnected': true,
              },
            ]);
          }
          if (req.url.path == '/api/v1/zones/z1/schedules') {
            return _json([
              {
                'scheduleId': 's-25m',
                'zoneId': 'z1',
                'actuatorId': 'pump-1', // khác chữ hoa/thường với PUMP-1
                'name': 'Tưới 25 phút',
                'cronExpression': '30 6 * * *',
                'durationSeconds': 1500,
                'enableRainDelay': true,
                'rainThresholdPercent': 70,
                'isActive': true,
              },
              {
                'scheduleId': 's-no-act',
                'zoneId': 'z1',
                'actuatorId': '',
                'name': 'Lịch thiếu thiết bị',
                'cronExpression': '0 17 * * *',
                'durationSeconds': 600,
                'enableRainDelay': true,
                'rainThresholdPercent': 70,
                'isActive': true,
              },
            ]);
          }
          if (req.method == 'POST' &&
              req.url.path == '/api/v1/zones/z1/actuators/PUMP-1/command') {
            commands.add(jsonDecode(req.body) as Map<String, dynamic>);
            return _json({'commandId': 'c1', 'status': 'Acknowledged'}, 202);
          }
          return _json([]);
        }),
      );

      final zone = ZoneModel.fromJson(
        {'zoneId': 'z1', 'name': 'Nhà màng 01'},
        farmId: 'f1',
        fieldId: 'fl1',
      );
      final provider = FarmProvider()
        ..switchRole('OWNER')
        ..setSelectedFarmIdForTesting('f1')
        ..setZonesForTesting([zone]);

      await tester.pumpWidget(
        ChangeNotifierProvider<FarmProvider>.value(
          value: provider,
          child: MaterialApp(
            home: Scaffold(
              body: SingleChildScrollView(
                child: ZoneIrrigationPanel(zone: zone),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final playButtons = find.byTooltip('Bật tưới ngay qua LoRa');
      expect(playButtons, findsNWidgets(2));

      // 1. Lịch 25 phút với actuatorId khác hoa/thường vẫn khớp PUMP-1 và gửi đủ 1500 giây
      await tester.tap(playButtons.first);
      await tester.pumpAndSettle();
      expect(commands, hasLength(1));
      expect(commands.single['durationSeconds'], 1500);

      // 2. Lịch không có actuatorId khi Zone có 2 bơm: từ chối đoán bừa, không gửi lệnh
      await tester.tap(playButtons.last);
      await tester.pumpAndSettle();
      expect(commands, hasLength(1));
      expect(
        find.textContaining('chưa gán thiết bị rơ-le bơm/van cụ thể'),
        findsOneWidget,
      );

      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 1));
      provider.dispose();
    },
  );

  testWidgets(
    'SchedulesAutomationScreen: đồng bộ từ Thư viện Cây tự nạp thiết bị của Zone nếu provider chưa có và đọc được khóa id',
    (tester) async {
      tester.view.physicalSize = const Size(480, 1200);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      ApiService.setTokens(
        accessToken: 't',
        refreshToken: 'r',
        email: 'owner@smartfarm.demo',
        role: 'FarmOwner',
      );

      Map<String, dynamic>? syncBody;
      ApiService.setClientForTesting(
        MockClient((req) async {
          if (req.url.path == '/api/v1/zones/z1/actuators') {
            return _json([
              {
                'actuatorId': 'a-live-1',
                'zoneId': 'z1',
                'name': 'Bơm nhỏ giọt A',
                'actuatorType': 'PUMP',
                'status': 'OFF',
              },
            ]);
          }
          if (req.url.path == '/api/v1/crops') {
            return _json([
              {'id': 'crop-id-fallback', 'name': 'Dưa lưới chuẩn'},
            ]);
          }
          if (req.method == 'POST' &&
              req.url.path == '/api/v1/zones/z1/schedules/sync-from-crop') {
            syncBody = jsonDecode(req.body) as Map<String, dynamic>;
            return _json([
              {'scheduleId': 's1'},
              {'scheduleId': 's2'},
            ]);
          }
          return _json([]);
        }),
      );

      final zone = ZoneModel.fromJson(
        {'zoneId': 'z1', 'name': 'Nhà màng 01'},
        farmId: 'f1',
        fieldId: 'fl1',
      );
      final provider = FarmProvider()
        ..switchRole('OWNER')
        ..setSelectedFarmIdForTesting('f1');

      await tester.pumpWidget(
        ChangeNotifierProvider<FarmProvider>.value(
          value: provider,
          child: const MaterialApp(home: SchedulesAutomationScreen()),
        ),
      );
      await tester.pumpAndSettle();

      provider
        ..setSelectedFarmIdForTesting('f1')
        ..setZonesForTesting([zone])
        ..setActuatorsForTesting(const [], apiConnected: true);
      await tester.pumpAndSettle();

      // Chuyển sang tab Lịch tưới định kỳ
      await tester.tap(find.byType(Tab).last);
      await tester.pumpAndSettle();

      await tester.tap(
        find.byKey(const ValueKey('sync-from-crop-library-btn')),
      );
      await tester.pumpAndSettle();

      expect(find.text('Dưa lưới chuẩn'), findsOneWidget);
      expect(find.text('Bơm nhỏ giọt A'), findsOneWidget);

      await tester.tap(find.text('Đồng bộ ngay'));
      await tester.pumpAndSettle();

      expect(syncBody, isNotNull);
      expect(syncBody!['cropId'], 'crop-id-fallback');
      expect(syncBody!['actuatorId'], 'a-live-1');

      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 1));
      provider.dispose();
    },
  );
}
