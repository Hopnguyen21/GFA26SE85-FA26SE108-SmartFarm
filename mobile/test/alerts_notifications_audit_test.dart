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
import 'package:smartfarm_mobile/features/devices/device_health_screen.dart';
import 'package:smartfarm_mobile/features/devices/technician_devices_screen.dart';
import 'package:smartfarm_mobile/features/tasks/alerts_tasks_screen.dart';
import 'package:smartfarm_mobile/features/tasks/notification_navigation.dart';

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

  test(
    'AlertModel và AppNotificationModel: lọc sạch GUID kỹ thuật và chuẩn hóa trạng thái không phân biệt hoa thường',
    () {
      const guid = 'aaaaaaaa-1111-2222-3333-444444444444';
      final alert = AlertModel.fromJson({
        'alertId': guid,
        'title': 'Cảnh báo nhiệt độ (ID: $guid)',
        'message': 'Thiết bị $guid ghi nhận 35.000 °C',
        'severity': 'Info',
        'status': 'acknowledged',
        'parameterCode': 'UnknownParam',
        'history': [
          {'eventType': 'resolved', 'actionTaken': 'Đã kiểm tra van ($guid)'},
        ],
      });
      expect(alert.title, isNot(contains(guid)));
      expect(alert.message, isNot(contains(guid)));
      expect(alert.message, contains('35 °C'));
      expect(alert.severity, 'INFO');
      expect(alert.isAcknowledged, isTrue);
      expect(alert.lastActionTaken, 'Đã kiểm tra van');

      final alertFallback = AlertModel.fromJson({
        'alertId': 'a-2',
        'parameterCode': 'UnknownParam',
        'severity': 'Warning',
      });
      expect(alertFallback.title, 'Cảnh báo vi khí hậu');

      final notif = AppNotificationModel.fromJson({
        'notificationId': 'n-1',
        'title': 'Sự cố thiết bị (ActuatorId: $guid)',
        'message': 'Kiểm tra thiết bị $guid ở 70.00%',
        'type': 'IoT',
        'severity': 'Warning',
        'isRead': false,
        'createdAtUtc': '2026-12-01T10:00:00Z',
      });
      expect(notif.title, isNot(contains(guid)));
      expect(notif.message, isNot(contains(guid)));
      expect(notif.message, contains('70%'));
    },
  );

  testWidgets(
    'IoT notification: Owner mở DeviceHealthScreen (không mở TechnicianDevicesScreen gây 403), Technician mở TechnicianDevicesScreen',
    (tester) async {
      ApiService.setTokens(
        accessToken: 't',
        refreshToken: 'r',
        email: 'owner@smartfarm.demo',
        role: 'FarmOwner',
      );
      ApiService.setClientForTesting(MockClient((_) async => _json([])));

      final provider = FarmProvider()..switchRole('OWNER');
      await tester.pumpWidget(
        ChangeNotifierProvider<FarmProvider>.value(
          value: provider,
          child: MaterialApp(
            home: Builder(
              builder: (ctx) => Scaffold(
                body: Column(
                  children: [
                    ElevatedButton(
                      key: const Key('open_owner_iot'),
                      onPressed: () => openNotificationTarget(
                        ctx,
                        type: 'IoT',
                        referenceId: 'd-1',
                        role: 'OWNER',
                      ),
                      child: const Text('Owner IoT'),
                    ),
                    ElevatedButton(
                      key: const Key('open_tech_iot'),
                      onPressed: () => openNotificationTarget(
                        ctx,
                        type: 'IoT',
                        referenceId: 'd-1',
                        role: 'TECHNICIAN',
                      ),
                      child: const Text('Tech IoT'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.byKey(const Key('open_owner_iot')));
      await tester.pumpAndSettle();
      expect(find.byType(DeviceHealthScreen), findsOneWidget);
      expect(find.byType(TechnicianDevicesScreen), findsNothing);

      Navigator.of(tester.element(find.byType(DeviceHealthScreen))).pop();
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('open_tech_iot')));
      await tester.pumpAndSettle();
      expect(find.byType(TechnicianDevicesScreen), findsOneWidget);

      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 1));
      provider.dispose();
    },
  );

  testWidgets(
    'AlertsTasksScreen: tab Cảnh Báo hiện trạng thái trống rõ ràng và nhãn THÔNG TIN cho mức INFO',
    (tester) async {
      tester.view.physicalSize = const Size(440, 1200);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      ApiService.setTokens(
        accessToken: 't',
        refreshToken: 'r',
        email: 'farmer@smartfarm.demo',
        role: 'Farmer',
      );
      ApiService.setClientForTesting(
        MockClient((r) async {
          if (r.url.path == '/api/v1/farms/f1/alerts') {
            return _json([
              {
                'alertId': 'a-info',
                'title': 'Thông tin độ ẩm',
                'message': 'Độ ẩm ổn định',
                'severity': 'Info',
                'status': 'Open',
                'zoneId': 'z1',
                'zoneName': 'Nhà A',
                'createdAtUtc': '2026-12-01T08:00:00Z',
              },
            ]);
          }
          return _json([]);
        }),
      );

      final provider = FarmProvider()
        ..switchRole('FARMER')
        ..setSelectedFarmIdForTesting('f1');

      await tester.pumpWidget(
        ChangeNotifierProvider<FarmProvider>.value(
          value: provider,
          child: const MaterialApp(home: AlertsTasksScreen(initialTab: 1)),
        ),
      );
      await tester.pumpAndSettle();

      // Ban đầu chưa có cảnh báo -> phải hiện empty state (không trắng màn)
      expect(
        find.text('Không có cảnh báo nào. Hệ thống đang vận hành an toàn.'),
        findsOneWidget,
      );

      // Nạp cảnh báo mức INFO và kiểm tra badge "THÔNG TIN"
      provider.setActuatorsForTesting(const [], apiConnected: true);
      await provider.refreshAlerts();
      await tester.pumpAndSettle();

      expect(find.text('THÔNG TIN'), findsOneWidget);

      // Lọc Nguy cấp (0) -> phải hiện empty state lọc
      final critChip = find.byKey(const Key('alerts_tab_filter_critical'));
      await tester.ensureVisible(critChip);
      await tester.pumpAndSettle();
      await tester.tap(critChip);
      await tester.pumpAndSettle();
      expect(
        find.text('Không có cảnh báo nào khớp bộ lọc hiện tại.'),
        findsOneWidget,
      );

      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 1));
      provider.dispose();
    },
  );

  testWidgets(
    'ZoneAlertCenterScreen: ẩn nút AI Tư vấn / Chẩn đoán AI với vai trò Farmer (tránh 403)',
    (tester) async {
      tester.view.physicalSize = const Size(440, 1400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      ApiService.setTokens(
        accessToken: 't',
        refreshToken: 'r',
        email: 'farmer@smartfarm.demo',
        role: 'Farmer',
      );
      ApiService.setClientForTesting(
        MockClient((r) async {
          if (r.url.path == '/api/v1/zones/z1/alert-rules') {
            return _json([]);
          }
          if (r.url.path == '/api/v1/zones/z1/alerts') {
            return _json([
              {
                'alertId': 'a-farmer',
                'parameterCode': 'Temperature',
                'observedValue': 34,
                'minThreshold': 20,
                'maxThreshold': 30,
                'unit': '°C',
                'severity': 'Critical',
                'status': 'Open',
                'title': 'Nhiệt độ cao',
                'createdAtUtc': '2026-12-01T08:00:00Z',
                'history': [],
              },
            ]);
          }
          return _json([]);
        }),
      );

      final zone = ZoneModel.fromJson(
        {'zoneId': 'z1', 'name': 'Nhà cà chua', 'areaM2': 100},
        farmId: 'f1',
        fieldId: 'fl1',
        farmName: 'Farm A',
      );
      final provider = FarmProvider()
        ..switchRole('FARMER')
        ..setZonesForTesting([zone]);

      await tester.pumpWidget(
        ChangeNotifierProvider<FarmProvider>.value(
          value: provider,
          child: MaterialApp(home: ZoneAlertCenterScreen(zone: zone)),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('AI Tư vấn'), findsNothing);
      expect(find.text('Chẩn đoán AI'), findsNothing);
      expect(find.byKey(const Key('live_ack_a-farmer')), findsOneWidget);

      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 1));
      provider.dispose();
    },
  );

  testWidgets(
    'ZoneAlertCenterScreen (Chỉnh sửa quy tắc): hiện đủ phần relay, lệnh, thời gian chạy, mô tả hành động và cập nhật AutoRule thật',
    (tester) async {
      tester.view.physicalSize = const Size(440, 1400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final calls = <String>[];
      final updatedAutoBodies = <Map<String, dynamic>>[];

      ApiService.setTokens(
        accessToken: 't',
        refreshToken: 'r',
        email: 'owner@smartfarm.demo',
        role: 'FarmOwner',
      );
      ApiService.setClientForTesting(
        MockClient((r) async {
          calls.add('${r.method} ${r.url.path}');
          if (r.url.path == '/api/v1/zones/z1/alert-rules' &&
              r.method == 'GET') {
            return _json([
              {
                'ruleId': 'ar-1',
                'zoneId': 'z1',
                'parameterCode': 'Temperature',
                'minThreshold': 18,
                'maxThreshold': 30,
                'severity': 'Warning',
                'cooldownMinutes': 30,
                'isActive': true,
                'isSystemGenerated': false,
              },
            ]);
          }
          if (r.url.path == '/api/v1/zones/z1/alert-rules/ar-1' &&
              r.method == 'PUT') {
            return _json({'ruleId': 'ar-1'});
          }
          if (r.url.path == '/api/v1/zones/z1/actuators' && r.method == 'GET') {
            return _json([
              {
                'actuatorId': 'act-fan',
                'zoneId': 'z1',
                'name': 'Quạt đối lưu',
                'actuatorType': 'FAN',
                'relayChannel': 2,
              },
            ]);
          }
          if (r.url.path == '/api/v1/zones/z1/rules' && r.method == 'GET') {
            return _json([
              {
                'ruleId': 'auto-max',
                'zoneId': 'z1',
                'name': 'Nhiệt độ cao (vượt MAX)',
                'parameterCode': 'Temperature',
                'operator': 'GreaterThan',
                'threshold': 30,
                'actuatorId': 'act-fan',
                'action': 'TurnOn',
                'durationSeconds': 120,
                'isActive': true,
              },
              {
                'ruleId': 'auto-min',
                'zoneId': 'z1',
                'name': 'Nhiệt độ cao (dưới MIN)',
                'parameterCode': 'Temperature',
                'operator': 'LessThan',
                'threshold': 18,
                'actuatorId': 'act-fan',
                'action': 'TurnOn',
                'durationSeconds': 120,
                'isActive': true,
              },
            ]);
          }
          if (r.url.path.startsWith('/api/v1/zones/z1/rules/') &&
              r.method == 'PUT') {
            updatedAutoBodies.add(jsonDecode(r.body) as Map<String, dynamic>);
            return _json({});
          }
          return _json([]);
        }),
      );

      final zone =
          ZoneModel.fromJson(
            {'zoneId': 'z1', 'name': 'Nhà cà chua', 'areaM2': 100},
            farmId: 'f1',
            fieldId: 'fl1',
            farmName: 'Farm A',
          ).copyWith(
            appliedRequirements: const [
              {'parameterCode': 'Temperature', 'minValue': 18, 'maxValue': 30},
            ],
          );
      final provider = FarmProvider()
        ..switchRole('OWNER')
        ..setZonesForTesting([zone])
        ..setActuatorsForTesting([
          ActuatorModel(
            actuatorId: 'act-fan',
            zoneId: 'z1',
            name: 'Quạt đối lưu',
            actuatorType: 'FAN',
            relayChannel: 2,
          ),
        ]);

      await tester.pumpWidget(
        ChangeNotifierProvider<FarmProvider>.value(
          value: provider,
          child: MaterialApp(home: ZoneAlertCenterScreen(zone: zone)),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('Sửa luật'));
      await tester.pumpAndSettle();

      // Hiện đầy đủ các trường Relay, Lệnh, Thời gian chạy và Mô tả hành động ngay trong chế độ Chỉnh sửa
      expect(find.text('Chỉnh sửa Quy tắc Cảnh báo'), findsOneWidget);
      expect(find.byKey(const Key('rule_actuator')), findsOneWidget);
      expect(find.byKey(const Key('rule_action_mode')), findsOneWidget);
      expect(find.byKey(const Key('rule_duration')), findsOneWidget);
      expect(find.byKey(const Key('rule_action_desc')), findsOneWidget);

      // Tự điền sẵn relay và thời gian chạy từ AutoRule đang gắn
      expect(find.textContaining('Quạt đối lưu'), findsOneWidget);
      expect(find.text('120'), findsOneWidget);

      // Cập nhật ngưỡng MAX thành 32 và thời gian chạy thành 180 giây rồi Lưu
      await tester.enterText(find.byKey(const Key('rule_max')), '32');
      await tester.enterText(find.byKey(const Key('rule_duration')), '180');
      await tester.ensureVisible(find.byKey(const Key('rule_cooldown')));
      await tester.enterText(find.byKey(const Key('rule_cooldown')), '7');
      await tester.ensureVisible(find.byKey(const Key('rule_save')));
      await tester.tap(find.byKey(const Key('rule_save')));
      await tester.pumpAndSettle();

      expect(calls.contains('PUT /api/v1/zones/z1/alert-rules/ar-1'), isTrue);
      expect(calls.contains('PUT /api/v1/zones/z1/rules/auto-max'), isTrue);
      expect(calls.contains('PUT /api/v1/zones/z1/rules/auto-min'), isTrue);
      expect(updatedAutoBodies, hasLength(2));
      expect(
        updatedAutoBodies.every(
          (b) =>
              b['actuatorId'] == 'act-fan' &&
              b['durationSeconds'] == 180 &&
              b['cooldownMinutes'] == 7,
        ),
        isTrue,
      );

      updatedAutoBodies.clear();
      await tester.tap(find.byType(Switch).first);
      await tester.pumpAndSettle();
      expect(updatedAutoBodies, hasLength(2));
      expect(
        updatedAutoBodies.every((body) => body['isActive'] == false),
        isTrue,
      );

      calls.clear();
      await tester.tap(find.byTooltip('Xóa luật'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Xóa', findRichText: true));
      await tester.pumpAndSettle();
      expect(calls, contains('DELETE /api/v1/zones/z1/rules/auto-max'));
      expect(calls, contains('DELETE /api/v1/zones/z1/rules/auto-min'));
      expect(
        calls.indexOf('DELETE /api/v1/zones/z1/alert-rules/ar-1'),
        lessThan(calls.indexOf('DELETE /api/v1/zones/z1/rules/auto-min')),
      );
      expect(
        calls.indexOf('PUT /api/v1/zones/z1/rules/auto-min'),
        lessThan(calls.indexOf('DELETE /api/v1/zones/z1/alert-rules/ar-1')),
      );

      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 1));
      provider.dispose();
    },
  );

  test(
    'FarmProvider: xác nhận hoặc đóng cảnh báo tự động đánh dấu đã đọc thông báo Alert tương ứng',
    () async {
      const alertId = 'aaaaaaaa-1111-2222-3333-444444444444';
      ApiService.setTokens(
        accessToken: 't',
        refreshToken: 'r',
        email: 'owner@smartfarm.demo',
        role: 'FarmOwner',
      );
      ApiService.setClientForTesting(
        MockClient((r) async {
          if (r.url.path == '/api/v1/farms/f1/alerts') {
            return _json([
              {
                'alertId': alertId,
                'title': 'Cảnh báo nhiệt độ',
                'message': 'Nhiệt độ cao',
                'severity': 'Critical',
                'status': 'Open',
                'zoneId': 'z1',
                'createdAtUtc': '2026-12-01T08:00:00Z',
              },
            ]);
          }
          if (r.url.path == '/api/v1/notifications') {
            return _json([
              {
                'notificationId': 'n-alert',
                'title': 'Cảnh báo nhiệt độ vượt ngưỡng',
                'message': 'Nhiệt độ 36°C',
                'type': 'Alert',
                'severity': 'Critical',
                'isRead': false,
                'targetUrl': '/owner/alerts?zoneId=z1',
                'referenceId': alertId,
                'createdAtUtc': '2026-12-01T08:00:00Z',
              },
              {
                'notificationId': 'n-other',
                'title': 'Công việc mới',
                'message': 'Kiểm tra tưới',
                'type': 'Task',
                'severity': 'Info',
                'isRead': false,
                'referenceId': 'task-1',
                'createdAtUtc': '2026-12-01T08:01:00Z',
              },
            ]);
          }
          if (r.url.path == '/api/v1/alerts/$alertId/acknowledge' &&
              r.method == 'PUT') {
            return _json({'alertId': alertId, 'status': 'Acknowledged'});
          }
          return _json([]);
        }),
      );

      final provider = FarmProvider()
        ..switchRole('OWNER')
        ..setSelectedFarmIdForTesting('f1')
        ..setActuatorsForTesting(const [], apiConnected: true);
      await provider.refreshAlerts();
      await provider.fetchNotifications();

      expect(provider.unreadNotificationCount, 2);
      final err = await provider.acknowledgeAlertWithError(alertId);
      expect(err, isNull);

      // Thông báo Alert khớp alertId phải tự chuyển sang đã đọc, còn thông báo Task vẫn chưa đọc
      expect(provider.unreadNotificationCount, 1);
      expect(
        provider.notifications
            .firstWhere((n) => n.notificationId == 'n-alert')
            .isRead,
        isTrue,
      );
      expect(
        provider.notifications
            .firstWhere((n) => n.notificationId == 'n-other')
            .isRead,
        isFalse,
      );

      provider.dispose();
    },
  );
}
