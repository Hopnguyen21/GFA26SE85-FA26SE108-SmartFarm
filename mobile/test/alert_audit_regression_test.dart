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
import 'package:smartfarm_mobile/features/tasks/alerts_tasks_screen.dart';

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
    'AlertModel.fromJson: fallback message khi chuỗi rỗng, đọc top-level actionTaken và chuẩn hóa status rỗng',
    () {
      const guid = 'aaaaaaaa-1111-2222-3333-444444444444';
      final a = AlertModel.fromJson({
        'alertId': 'al-empty-msg',
        'parameterCode': 'Temperature',
        'observedValue': 38.5,
        'minThreshold': 20,
        'maxThreshold': 30,
        'unit': '°C',
        'message': '   ',
        'status': '',
        'resolvedAtUtc': '2026-12-01T09:00:00Z',
        'actionTaken': 'Đã mở quạt làm mát ($guid)',
        'severity': 'Critical',
      });

      expect(a.message, contains('38,5'));
      expect(a.message, contains('20'));
      expect(a.message, contains('30'));
      expect(a.status, 'Resolved');
      expect(a.isResolved, isTrue);
      expect(a.isOpen, isFalse);
      expect(a.lastActionTaken, 'Đã mở quạt làm mát');
      expect(a.lastActionTaken, isNot(contains(guid)));
    },
  );

  test(
    'FarmProvider: openAlertCount không đếm cảnh báo Resolved, hỗ trợ alertId không phân biệt hoa thường và fingerprint phát hiện lastActionTaken',
    () async {
      ApiService.setTokens(
        accessToken: 'token',
        refreshToken: 'refresh',
        email: 'owner@smartfarm.demo',
        role: 'FarmOwner',
      );
      var serverAction = 'Đã kiểm tra lần 1';
      ApiService.setClientForTesting(
        MockClient((req) async {
          if (req.url.path == '/api/v1/farms/f1/alerts') {
            return _json([
              {
                'alertId': 'AL-UPPER-1',
                'title': 'Nhiệt độ cao',
                'message': '36 °C',
                'severity': 'Critical',
                'status': 'Resolved',
                'actionTaken': serverAction,
                'createdAtUtc': '2026-12-01T08:00:00Z',
              },
            ]);
          }
          if (req.method == 'PUT' &&
              req.url.path.toLowerCase() ==
                  '/api/v1/alerts/al-case-1/acknowledge') {
            return _json({'alertId': 'AL-CASE-1', 'status': 'Acknowledged'});
          }
          return _json([]);
        }),
      );

      final provider = FarmProvider()
        ..switchRole('OWNER')
        ..setSelectedFarmIdForTesting('f1')
        ..setActuatorsForTesting(const [], apiConnected: true);
      await Future<void>.delayed(const Duration(milliseconds: 50));

      provider.alerts
        ..clear()
        ..addAll([
          AlertModel(
            alertId: 'AL-CASE-1',
            title: 'Cảnh báo mở',
            message: 'Đất khô',
            severity: 'WARNING',
            time: '1 phút trước',
            status: 'Open',
            isAcknowledged: false,
          ),
          AlertModel(
            alertId: 'al-resolved-flag-false',
            title: 'Cảnh báo đã đóng',
            message: 'Đã ổn',
            severity: 'INFO',
            time: '5 phút trước',
            status: 'Resolved',
            isAcknowledged: false,
          ),
        ]);

      // Chỉ cảnh báo Open chưa xác nhận mới được đếm là openAlertCount
      expect(provider.openAlertCount, 1);

      // Xác nhận với alertId chữ thường vẫn khớp AL-CASE-1
      final err = await provider.acknowledgeAlertWithError('al-case-1');
      expect(err, isNull);
      expect(provider.openAlertCount, 0);
      expect(provider.alerts.first.status, 'Acknowledged');

      // refreshAlerts phải phát hiện thay đổi ở lastActionTaken
      await provider.refreshAlerts();
      expect(provider.alerts.single.lastActionTaken, 'Đã kiểm tra lần 1');

      var notified = false;
      provider.addListener(() => notified = true);
      serverAction = 'Đã bật quạt và hạ nhiệt';
      await provider.refreshAlerts();
      expect(notified, isTrue);
      expect(provider.alerts.single.lastActionTaken, 'Đã bật quạt và hạ nhiệt');

      provider.dispose();
    },
  );

  testWidgets(
    'AlertsTasksScreen: ẩn Quy tắc Zone, Xác nhận và Đóng cảnh báo với vai trò TECHNICIAN (tránh 403)',
    (tester) async {
      tester.view.physicalSize = const Size(440, 1200);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      ApiService.setTokens(
        accessToken: 't',
        refreshToken: 'r',
        email: 'tech@smartfarm.demo',
        role: 'PlatformTechnician',
      );
      ApiService.setClientForTesting(MockClient((_) async => _json([])));

      final zone = ZoneModel.fromJson(
        {'zoneId': 'z1', 'name': 'Nhà màng 01'},
        farmId: 'f1',
        fieldId: 'fl1',
      );
      final provider = FarmProvider()
        ..switchRole('TECHNICIAN')
        ..setSelectedFarmIdForTesting('f1')
        ..setZonesForTesting([zone]);
      provider.alerts
        ..clear()
        ..add(
          AlertModel(
            alertId: 'a-tech-1',
            title: 'Cảnh báo nhiệt độ',
            message: '37 °C',
            severity: 'CRITICAL',
            time: 'Vừa xong',
            zoneId: 'z1',
            zoneName: 'Nhà màng 01',
            status: 'Open',
          ),
        );

      await tester.pumpWidget(
        ChangeNotifierProvider<FarmProvider>.value(
          value: provider,
          child: const MaterialApp(home: AlertsTasksScreen(initialTab: 1)),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Quy tắc Zone'), findsNothing);
      expect(find.text('Xác nhận đã xem'), findsNothing);
      expect(find.text('Đóng cảnh báo'), findsNothing);

      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 1));
      provider.dispose();
    },
  );

  testWidgets(
    'ZoneAlertCenterScreen: chuẩn hóa status không phân biệt hoa thường, hiện top-level actionTaken và ẩn nút xử lý với TECHNICIAN',
    (tester) async {
      tester.view.physicalSize = const Size(480, 1400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      ApiService.setTokens(
        accessToken: 't',
        refreshToken: 'r',
        email: 'tech@smartfarm.demo',
        role: 'PlatformTechnician',
      );
      ApiService.setClientForTesting(
        MockClient((r) async {
          if (r.url.path == '/api/v1/zones/z1/alert-rules') {
            return _json([]);
          }
          if (r.url.path == '/api/v1/zones/z1/alerts') {
            return _json([
              {
                'alertId': 'a-lower-open',
                'parameterCode': 'Temperature',
                'observedValue': 36,
                'minThreshold': 20,
                'maxThreshold': 30,
                'unit': '°C',
                'severity': 'Critical',
                'status': 'open',
                'title': 'Nhiệt độ cao',
                'createdAtUtc': '2026-12-01T08:00:00Z',
              },
              {
                'alertId': 'a-upper-res',
                'parameterCode': 'SoilMoisture',
                'observedValue': 45,
                'minThreshold': 60,
                'maxThreshold': 80,
                'unit': '%',
                'severity': 'Warning',
                'status': 'RESOLVED',
                'title': 'Độ ẩm đất thấp',
                'actionTaken': 'Đã tưới bổ sung 5 phút',
                'createdAtUtc': '2026-12-01T07:00:00Z',
              },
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
        ..switchRole('TECHNICIAN')
        ..setSelectedFarmIdForTesting('f1')
        ..setZonesForTesting([zone]);

      await tester.pumpWidget(
        ChangeNotifierProvider<FarmProvider>.value(
          value: provider,
          child: MaterialApp(home: ZoneAlertCenterScreen(zone: zone)),
        ),
      );
      await tester.pumpAndSettle();

      // Status 'open' viết thường vẫn được đếm và hiển thị trong khối live alert
      expect(find.byKey(const Key('live_alert_a-lower-open')), findsOneWidget);
      expect(find.text('1 cảnh báo đang mở cần xử lý'), findsOneWidget);

      // Top-level actionTaken được hiển thị khi history rỗng
      expect(find.text('Đã xử lý: Đã tưới bổ sung 5 phút'), findsOneWidget);

      // Vai trò TECHNICIAN không thấy nút xử lý cảnh báo (tránh 403)
      expect(find.text('Xác nhận nhanh'), findsNothing);
      expect(find.text('Xác nhận'), findsNothing);
      expect(find.text('Đóng cảnh báo'), findsNothing);

      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 1));
      provider.dispose();
    },
  );

  testWidgets(
    'ZoneAlertCenterScreen: hiển thị đúng theo số thông số thực tế mà Node cung cấp (kể cả pH/EC, không bịa cảm biến thiếu)',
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
      ApiService.setClientForTesting(
        MockClient((r) async {
          if (r.url.path == '/api/v1/zones/z1/alert-rules') {
            return _json([]);
          }
          if (r.url.path == '/api/v1/zones/z1/alerts') {
            return _json([]);
          }
          if (r.url.path == '/api/v1/zones/z1/telemetry/latest') {
            return _json({
              'hasFreshTelemetry': true,
              'metrics': [
                {
                  'parameterCode': 'Temperature',
                  'value': 26.5,
                  'isFresh': true,
                },
                {
                  'parameterCode': 'SoilMoisture',
                  'value': 62,
                  'isFresh': true,
                },
                {
                  'parameterCode': 'Ph',
                  'value': 6.45,
                  'isFresh': true,
                },
              ],
            });
          }
          return _json([]);
        }),
      );

      final zone = ZoneModel.fromJson(
        {'zoneId': 'z1', 'name': 'Nhà màng 01'},
        farmId: 'f1',
        fieldId: 'fl1',
      ).copyWith(
        telemetryIsFresh: true,
        currentTemp: 25,
        currentHumidity: 70,
        currentSoilMoisture: 55,
        currentLux: 15000,
      );
      final provider = FarmProvider()
        ..switchRole('OWNER')
        ..setSelectedFarmIdForTesting('f1')
        ..setZonesForTesting([zone]);

      await tester.pumpWidget(
        ChangeNotifierProvider<FarmProvider>.value(
          value: provider,
          child: MaterialApp(home: ZoneAlertCenterScreen(zone: zone)),
        ),
      );
      await tester.pumpAndSettle();

      // Hiển thị đúng 3 thông số mà Node gửi lên (Temperature, SoilMoisture, Ph)
      expect(find.byKey(const Key('sensor_gauge_Temperature')), findsOneWidget);
      expect(
        find.byKey(const Key('sensor_gauge_SoilMoisture')),
        findsOneWidget,
      );
      expect(find.byKey(const Key('sensor_gauge_Ph')), findsOneWidget);
      expect(find.text('6.45 pH'), findsOneWidget);

      // Không hiển thị các cảm biến mà Node không cung cấp
      expect(find.byKey(const Key('sensor_gauge_AirHumidity')), findsNothing);
      expect(
        find.byKey(const Key('sensor_gauge_LightIntensity')),
        findsNothing,
      );

      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 1));
      provider.dispose();
    },
  );
}
