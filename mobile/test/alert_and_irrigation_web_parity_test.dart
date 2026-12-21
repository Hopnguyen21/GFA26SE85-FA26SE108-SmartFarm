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
import 'package:smartfarm_mobile/features/alerts/zone_alert_center_screen.dart';
import 'package:smartfarm_mobile/features/irrigation/schedules_automation_screen.dart';
import 'package:smartfarm_mobile/features/tasks/alerts_tasks_screen.dart';

http.Response _json(Object body, [int code = 200]) => http.Response.bytes(
  utf8.encode(jsonEncode(body)),
  code,
  headers: {'content-type': 'application/json; charset=utf-8'},
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final calls = <String>[];
  final bodies = <Map<String, dynamic>>[];

  setUpAll(() {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
  });

  setUp(() {
    calls.clear();
    bodies.clear();
    ApiService.setTokens(
      accessToken: 'token',
      refreshToken: 'refresh',
      email: 'owner@smartfarm.demo',
      role: 'FarmOwner',
    );
  });

  tearDown(() => ApiService.setClientForTesting(null));

  testWidgets(
    'ZoneAlertCenterScreen: hiển thị Live Sensor Gauges, khối Real-time Open Alerts và lọc nhật ký giống Web',
    (t) async {
      t.view.physicalSize = const Size(480, 1400);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);

      ApiService.setClientForTesting(
        MockClient((r) async {
          if (r.url.path == '/api/v1/zones/z1/alert-rules') {
            return _json([
              {
                'ruleId': 'r1',
                'parameterCode': 'SoilMoisture',
                'minThreshold': 70,
                'maxThreshold': 80,
                'severity': 'Warning',
                'cooldownMinutes': 30,
                'isActive': true,
                'isSystemGenerated': false,
              },
            ]);
          }
          if (r.url.path == '/api/v1/zones/z1/alerts') {
            return _json([
              {
                'alertId': 'a-open',
                'parameterCode': 'SoilMoisture',
                'observedValue': 50,
                'minThreshold': 70,
                'maxThreshold': 80,
                'unit': '%',
                'severity': 'Warning',
                'status': 'Open',
                'title': 'Độ ẩm đất thấp',
                'createdAtUtc': '2026-12-01T08:00:00Z',
                'history': [],
              },
              {
                'alertId': 'a-res',
                'parameterCode': 'Temperature',
                'observedValue': 35,
                'minThreshold': 20,
                'maxThreshold': 30,
                'unit': '°C',
                'severity': 'Critical',
                'status': 'Resolved',
                'title': 'Nhiệt độ cao',
                'createdAtUtc': '2026-12-01T07:00:00Z',
                'history': [
                  {'eventType': 'Resolved', 'actionTaken': 'Đã bật quạt'},
                ],
              },
            ]);
          }
          return _json([]);
        }),
      );

      final zone =
          ZoneModel.fromJson(
            {'zoneId': 'z1', 'name': 'Nhà màng 01', 'areaM2': 200},
            farmId: 'f1',
            fieldId: 'fl1',
            farmName: 'Farm A',
          ).copyWith(
            telemetryIsFresh: true,
            currentSoilMoisture: 50,
            currentTemp: 25,
            currentHumidity: 70,
            currentLux: 15000,
          );

      final p = FarmProvider()
        ..switchRole('OWNER')
        ..setSelectedFarmIdForTesting('f1')
        ..setZonesForTesting([zone]);

      await t.pumpWidget(
        ChangeNotifierProvider<FarmProvider>.value(
          value: p,
          child: MaterialApp(home: ZoneAlertCenterScreen(zone: zone)),
        ),
      );
      await t.pumpAndSettle();

      // 1. Có lưới Live Sensor Gauges và cảnh báo vượt ngưỡng 70–80% cho Độ ẩm đất (50%)
      expect(find.byKey(const Key('live_sensor_gauges')), findsOneWidget);
      expect(find.text('Vượt ngưỡng 70–80%'), findsOneWidget);
      expect(find.text('Chưa có ngưỡng'), findsNWidgets(3));

      // 2. Có khối Cảnh báo Vi phạm Real-time cho cảnh báo đang mở
      expect(find.byKey(const Key('live_alerts_section')), findsOneWidget);
      expect(find.byKey(const Key('live_alert_a-open')), findsOneWidget);

      // 3. Có thanh trạng thái Telemetry Node thực
      await t.scrollUntilVisible(
        find.byKey(const Key('telemetry_live_footer')),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.byKey(const Key('telemetry_live_footer')), findsOneWidget);

      // 4. Lọc nhật ký theo trạng thái "Đã xử lý" chỉ giữ lại a-res
      await t.ensureVisible(find.byKey(const Key('alert_filter_Resolved')));
      await t.tap(find.byKey(const Key('alert_filter_Resolved')));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('alert_a-res')), findsOneWidget);
      expect(find.byKey(const Key('alert_a-open')), findsNothing);

      await t.pumpWidget(const SizedBox());
      await t.pump(const Duration(seconds: 1));
      p.dispose();
    },
  );

  testWidgets(
    'AlertsTab: hỗ trợ lọc trạng thái và Đóng cảnh báo (resolve) gọi API thật',
    (t) async {
      t.view.physicalSize = const Size(480, 1200);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);

      var resolved = false;
      ApiService.setClientForTesting(
        MockClient((r) async {
          calls.add('${r.method} ${r.url.path}');
          if (r.body.isNotEmpty) {
            bodies.add(jsonDecode(r.body) as Map<String, dynamic>);
          }
          if (r.method == 'GET' && r.url.path == '/api/v1/farms/f1/alerts') {
            return _json([
              {
                'alertId': 'al-1',
                'title': 'Độ ẩm đất thấp tại Zone A',
                'message': 'Độ ẩm đất: 40% (ngưỡng 60–80%)',
                'severity': 'Critical',
                'zoneId': 'z1',
                'zoneName': 'Zone A',
                'status': resolved ? 'Resolved' : 'Open',
                'createdAtUtc': '2026-12-01T08:00:00Z',
                if (resolved) 'actionTaken': 'Đã tưới bổ sung 10 phút',
              },
            ]);
          }
          if (r.method == 'PUT' &&
              r.url.path == '/api/v1/alerts/al-1/resolve') {
            resolved = true;
            return _json({'alertId': 'al-1', 'status': 'Resolved'});
          }
          return _json([]);
        }),
      );

      final p = FarmProvider()
        ..switchRole('OWNER')
        ..setSelectedFarmIdForTesting('f1');
      await t.pump(const Duration(milliseconds: 100));
      p.setZonesForTesting([
        ZoneModel.fromJson(
          {'zoneId': 'z1', 'name': 'Zone A'},
          farmId: 'f1',
          fieldId: 'fl1',
        ),
      ]);
      p.alerts
        ..clear()
        ..add(
          AlertModel(
            alertId: 'al-1',
            title: 'Độ ẩm đất thấp tại Zone A',
            message: 'Độ ẩm đất: 40% (ngưỡng 60–80%)',
            severity: 'CRITICAL',
            time: '5 phút trước',
            zoneId: 'z1',
            zoneName: 'Zone A',
            status: 'Open',
          ),
        );

      await t.pumpWidget(
        ChangeNotifierProvider<FarmProvider>.value(
          value: p,
          child: const MaterialApp(home: AlertsTasksScreen(initialTab: 1)),
        ),
      );
      await t.pumpAndSettle();

      expect(find.byKey(const Key('alerts_tab_filter_open')), findsOneWidget);
      expect(find.text('Đóng cảnh báo'), findsOneWidget);

      await t.tap(find.text('Đóng cảnh báo'));
      await t.pumpAndSettle();
      await t.enterText(
        find.byKey(const Key('alerts_tab_resolve_action')),
        'Đã tưới bổ sung 10 phút',
      );
      await t.tap(find.text('Đóng cảnh báo').last);
      await t.pumpAndSettle();

      expect(calls, contains('PUT /api/v1/alerts/al-1/resolve'));
      expect(bodies.last['actionTaken'], 'Đã tưới bổ sung 10 phút');
      expect(find.text('Đã xử lý: Đã tưới bổ sung 10 phút'), findsOneWidget);

      await t.pumpWidget(const SizedBox());
      await t.pump(const Duration(seconds: 1));
      p.dispose();
    },
  );

  testWidgets(
    'SchedulesAutomationScreen: xóa Lịch Cron và xóa AutoRule gọi đúng API DELETE thật',
    (t) async {
      t.view.physicalSize = const Size(480, 1200);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);

      ApiService.setClientForTesting(
        MockClient((r) async {
          calls.add('${r.method} ${r.url.path}');
          if (r.method == 'DELETE') return http.Response('', 204);
          return _json([]);
        }),
      );

      final p = FarmProvider()
        ..switchRole('OWNER')
        ..setSelectedFarmIdForTesting('f1');
      await t.pump(const Duration(milliseconds: 100));
      p.setZonesForTesting([
        ZoneModel.fromJson(
          {'zoneId': 'z1', 'name': 'Nhà màng 01'},
          farmId: 'f1',
          fieldId: 'fl1',
        ),
      ]);
      p.setAutomationRulesForTesting([
        AutomationRuleModel(
          ruleId: 'rule-1',
          zoneId: 'z1',
          name: 'Cứu hạn đất khô',
          zoneName: 'Nhà màng 01',
          parameterCode: 'Độ ẩm đất',
          operator: '<',
          thresholdValue: 50,
          actuatorName: 'Bơm 1',
          actionType: 'BẬT',
          actionDurationMinutes: 10,
          isActive: true,
          raw: {'ruleId': 'rule-1', 'name': 'Cứu hạn đất khô'},
        ),
      ]);
      p.setSchedulesForTesting([
        ScheduleModel(
          scheduleId: 'sch-1',
          zoneId: 'z1',
          actuatorId: 'act-1',
          name: 'Tưới sáng 06:30',
          zoneName: 'Nhà màng 01',
          actuatorName: 'Bơm 1',
          startTime: '06:30',
          durationMinutes: 10,
          daysOfWeek: const ['Hằng ngày'],
          isActive: true,
        ),
      ]);

      await t.pumpWidget(
        ChangeNotifierProvider<FarmProvider>.value(
          value: p,
          child: const MaterialApp(home: SchedulesAutomationScreen()),
        ),
      );
      await t.pumpAndSettle();

      // 1. Xóa AutoRule trên tab Auto-Rules
      await t.tap(find.byKey(const Key('delete_rule_rule-1')));
      await t.pumpAndSettle();
      await t.tap(find.text('Xóa'));
      await t.pumpAndSettle();
      expect(calls, contains('DELETE /api/v1/zones/z1/rules/rule-1'));

      // 2. Chuyển sang tab Lịch Cron Định kỳ và xóa Schedule
      await t.tap(find.byType(Tab).last);
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('delete_schedule_sch-1')));
      await t.pumpAndSettle();
      await t.tap(find.text('Xóa').last);
      await t.pumpAndSettle();
      expect(calls, contains('DELETE /api/v1/zones/z1/schedules/sch-1'));

      await t.pumpWidget(const SizedBox());
      await t.pump(const Duration(seconds: 1));
      p.dispose();
    },
  );

  testWidgets('Lưu lịch chờ đọc được vụ và gửi lại với đúng mã vụ', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(480, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    var seasonsAvailable = false;
    ApiService.setClientForTesting(
      MockClient((request) async {
        calls.add('${request.method} ${request.url.path}');
        if (request.url.path == '/api/v1/planting-seasons') {
          return seasonsAvailable
              ? _json([
                  {
                    'seasonId': 'season-1',
                    'zoneId': 'z1',
                    'status': 'InProgress',
                  },
                ])
              : _json({'title': 'Không tải được vụ'}, 503);
        }
        if (request.method == 'POST' &&
            request.url.path == '/api/v1/zones/z1/schedules') {
          bodies.add(jsonDecode(request.body) as Map<String, dynamic>);
          return _json({'scheduleId': 's-new'}, 201);
        }
        return _json([]);
      }),
    );
    final provider = FarmProvider()
      ..switchRole('OWNER')
      ..setSelectedFarmIdForTesting('f1');
    await tester.pump(const Duration(milliseconds: 100));
    provider.setZonesForTesting([
      ZoneModel.fromJson(
        {'zoneId': 'z1', 'name': 'Nhà màng 01'},
        farmId: 'f1',
        fieldId: 'fl1',
      ),
    ]);
    await tester.pumpWidget(
      ChangeNotifierProvider<FarmProvider>.value(
        value: provider,
        child: const MaterialApp(home: SchedulesAutomationScreen()),
      ),
    );
    await tester.pumpAndSettle();
    provider.setActuatorsForTesting([
      ActuatorModel(
        actuatorId: 'a1',
        zoneId: 'z1',
        name: 'Bơm 1',
        actuatorType: 'PUMP',
      ),
    ]);
    await tester.pumpAndSettle();

    await tester.tap(find.text('Thêm Mới'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Thêm lịch tưới định kỳ'));
    await tester.pumpAndSettle();
    final save = find.text('Lưu Lịch');
    await tester.tap(save);
    await tester.pumpAndSettle();
    expect(calls, contains('GET /api/v1/planting-seasons'));
    expect(bodies, isEmpty);
    expect(save, findsOneWidget);

    seasonsAvailable = true;
    await tester.tap(save);
    await tester.pumpAndSettle();
    expect(bodies.single['plantingSeasonId'], 'season-1');
    expect(save, findsNothing);

    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
    provider.dispose();
  });

  test(
    'AutomationApi.createSchedule sinh cron hằng ngày theo hợp đồng backend và chặn quá 30 phút',
    () async {
      ApiService.setClientForTesting(
        MockClient((r) async {
          calls.add('${r.method} ${r.url.path}');
          bodies.add(jsonDecode(r.body) as Map<String, dynamic>);
          return _json({'scheduleId': 's-new'}, 201);
        }),
      );

      await AutomationApi.createSchedule(
        zoneId: 'z1',
        actuatorId: 'a1',
        name: 'Tưới hằng ngày',
        startTime: '06:30',
        durationMinutes: 12,

        enableRainDelay: true,
        rainThresholdPercent: 65,
      );

      expect(calls.single, 'POST /api/v1/zones/z1/schedules');
      expect(bodies.single['cronExpression'], '30 6 * * *');
      expect(bodies.single['durationSeconds'], 720);
      expect(bodies.single['enableRainDelay'], isTrue);
      expect(bodies.single['rainThresholdPercent'], 65);

      await expectLater(
        AutomationApi.createSchedule(
          zoneId: 'z1',
          actuatorId: 'a1',
          name: 'Quá hạn',
          startTime: '06:30',
          durationMinutes: 45,
        ),
        throwsA(isA<Exception>()),
      );
    },
  );
}
