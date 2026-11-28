import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';
import 'package:smartfarm_mobile/core/models/models.dart';
import 'package:smartfarm_mobile/core/providers/farm_provider.dart';
import 'package:smartfarm_mobile/core/services/api_service.dart';
import 'package:smartfarm_mobile/features/home/widgets/zone_today_irrigation_card.dart';
import 'package:smartfarm_mobile/features/irrigation/schedule_shift_logic.dart';
import 'package:smartfarm_mobile/features/irrigation/schedules_automation_screen.dart';

const _pumpId = '11111111-2222-3333-4444-555555555555';

ZoneModel _zone(String id, String name, {String farmId = 'f1'}) => ZoneModel(
  zoneId: id,
  farmId: farmId,
  name: name,
  currentCrop: 'Dưa lưới',
  currentStage: 'Vegetative',
  areaM2: 100,
  currentSoilMoisture: 60,
  currentTemp: 28,
  currentHumidity: 70,
  currentLux: 100,
);

ActuatorModel _device(String id, String zoneId, String name, String type) =>
    ActuatorModel(
      actuatorId: id,
      zoneId: zoneId,
      name: name,
      actuatorType: type,
    );

void main() {
  late List<http.Request> calls;
  late List<Map<String, dynamic>> schedules;
  var status = 'Off';
  var commandResult = <String, dynamic>{'status': 'Sent'};
  var scheduleReadFails = false;

  Map<String, dynamic> schedule({
    String cron = '30 17 * * *',
    String actuatorId = _pumpId,
  }) => {
    'scheduleId': 's1',
    'zoneId': 'z1',
    'actuatorId': actuatorId,
    'name': 'Ca tối',
    'cronExpression': cron,
    'durationSeconds': 600,
    'enableRainDelay': false,
    'rainThresholdPercent': 40,
    'isActive': true,
  };

  /// Lịch bắt đầu đúng phút hiện tại: đồng hồ đang nằm trong khung giờ tưới.
  String cronNow() {
    final now = DateTime.now();
    return '${now.minute} ${now.hour} * * *';
  }

  setUp(() {
    calls = [];
    schedules = [schedule()];
    status = 'Off';
    commandResult = {'status': 'Sent'};
    scheduleReadFails = false;
    ApiService.setClientForTesting(
      MockClient((r) async {
        calls.add(r);
        Object body = [];
        var code = 200;
        final path = r.url.path;
        if (r.method == 'GET' && path.endsWith('/zones/z1/schedules')) {
          if (scheduleReadFails) {
            code = 500;
            body = {};
          } else {
            body = schedules;
          }
        } else if (r.method == 'PUT') {
          body = {...schedules.first, ...jsonDecode(r.body) as Map};
        } else if (path.endsWith('/status')) {
          body = {'currentState': status, 'remainingSeconds': 300};
        } else if (r.method == 'POST' && path.endsWith('/command')) {
          code = 202;
          body = commandResult;
        } else if (r.method == 'POST' && path.endsWith('/schedules')) {
          code = 201;
          body = {'scheduleId': 'new'};
        }
        return http.Response.bytes(utf8.encode(jsonEncode(body)), code);
      }),
    );
  });
  tearDown(() => ApiService.setClientForTesting(null));

  List<http.Request> sent(String method, String suffix) => calls
      .where((r) => r.method == method && r.url.path.endsWith(suffix))
      .toList();

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  Future<FarmProvider> pumpScreen(
    WidgetTester tester,
    Widget child, {
    required List<ZoneModel> zones,
    List<ActuatorModel> actuators = const [],
  }) async {
    tester.view.physicalSize = const Size(900, 2000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final p = FarmProvider()..switchRole('OWNER');
    await tester.pumpWidget(
      ChangeNotifierProvider<FarmProvider>.value(
        value: p,
        child: MaterialApp(home: child),
      ),
    );
    await settle(tester);
    // Đặt dữ liệu sau khi provider tự đồng bộ xong.
    p.setSelectedFarmIdForTesting('f1');
    p.setZonesForTesting(zones);
    p.setActuatorsForTesting(actuators);
    await tester.pump();
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox());
      p.dispose();
    });
    return p;
  }

  Future<FarmProvider> pumpCard(
    WidgetTester tester, {
    List<ActuatorModel>? actuators,
  }) => pumpScreen(
    tester,
    Scaffold(
      body: SingleChildScrollView(
        child: ZoneTodayIrrigationCard(zone: _zone('z1', 'Khu A')),
      ),
    ),
    zones: [_zone('z1', 'Khu A')],
    actuators: actuators ?? [_device(_pumpId, 'z1', 'Bơm giọt A', 'PUMP')],
  );

  Future<void> runNow(WidgetTester tester) async {
    await tester.tap(find.text('Tưới ngay'));
    await settle(tester);
    await tester.tap(find.textContaining('Bật tưới ngay'));
    await settle(tester);
  }

  group('Bật/tắt lịch', () {
    testWidgets('lịch chưa có trong bộ nhớ: PUT giữ nguyên giờ, thời lượng, '
        'tên và ngưỡng mưa thật', (tester) async {
      final p = await pumpCard(tester);
      expect(p.schedules, isEmpty);
      await tester.tap(find.byType(Switch));
      await settle(tester);

      final body = jsonDecode(sent('PUT', '/schedules/s1').single.body) as Map;
      expect(body, {
        'name': 'Ca tối',
        'cronExpression': '30 17 * * *',
        'durationSeconds': 600,
        'enableRainDelay': false,
        'rainThresholdPercent': 40.0,
        'isActive': false,
      });
      expect(p.schedules.single.isEnabled, isFalse);
    });

    testWidgets('bộ nhớ đã cũ: dùng giá trị mới nhất trên máy chủ', (
      tester,
    ) async {
      final p = await pumpCard(tester);
      p.setSchedulesForTesting([ScheduleModel.fromJson(schedule())]);
      schedules = [schedule(cron: '15 5 * * *')]; // vừa đổi giờ trên web
      expect(await p.toggleScheduleEnabled('s1', false), isTrue);
      final body = jsonDecode(sent('PUT', '/schedules/s1').single.body) as Map;
      expect(body['cronExpression'], '15 5 * * *');
    });

    testWidgets('không đọc được lịch thật thì không gửi gì', (tester) async {
      final p = await pumpCard(tester);
      scheduleReadFails = true;
      expect(await p.toggleScheduleEnabled('s1', false, zoneId: 'z1'), isFalse);
      expect(sent('PUT', '/schedules/s1'), isEmpty);
    });
  });

  group('Trạng thái và lệnh trên thẻ hôm nay', () {
    testWidgets('đang trong khung giờ nhưng rơ-le tắt: không ghi Đang tưới', (
      tester,
    ) async {
      schedules = [schedule(cron: cronNow())];
      await pumpCard(tester);
      expect(find.text('Đang tưới'), findsNothing);
      expect(find.text('Tưới ngay'), findsOneWidget);
    });

    testWidgets('backend báo đang chạy: ghi Đang tưới và cho dừng; lệnh tắt '
        'thất bại thì báo lỗi', (tester) async {
      schedules = [schedule(cron: cronNow())];
      status = 'Running';
      await pumpCard(tester);
      expect(find.text('Đang tưới'), findsOneWidget);

      commandResult = {'status': 'Failed', 'errorMessage': 'MQTT mất kết nối'};
      await tester.tap(find.text('Dừng tưới'));
      await settle(tester);
      expect(find.textContaining('Không tắt được thiết bị'), findsOneWidget);
      expect(find.textContaining('MQTT mất kết nối'), findsOneWidget);
      final body = jsonDecode(sent('POST', '/command').single.body) as Map;
      expect(body['action'], 'TurnOff');
    });

    testWidgets('lệnh bật Failed: báo lỗi, không báo đã bật', (tester) async {
      commandResult = {'status': 'Failed', 'errorMessage': 'MQTT mất kết nối'};
      await pumpCard(tester);
      await runNow(tester);
      expect(find.textContaining('Không bật được thiết bị'), findsOneWidget);
      expect(find.textContaining('Đã gửi lệnh bật'), findsNothing);
      expect(find.text('Đang tưới'), findsNothing);
    });

    testWidgets('lệnh mới được gửi: chờ xác nhận, ACK xong mới Đang tưới', (
      tester,
    ) async {
      await pumpCard(tester);
      status = 'PendingFeedback';
      await runNow(tester);
      expect(find.textContaining('đang chờ gateway xác nhận'), findsOneWidget);
      expect(find.text('Chờ xác nhận'), findsOneWidget);
      expect(find.text('Đang tưới'), findsNothing);

      status = 'Running';
      await tester.pump(const Duration(seconds: 3));
      await settle(tester);
      expect(find.text('Đang tưới'), findsOneWidget);

      status = 'Off';
      await tester.pump(const Duration(seconds: 3));
      await settle(tester);
      expect(find.text('Đang tưới'), findsNothing);
    });

    testWidgets('hiện tên thiết bị và ngưỡng mưa thật, không hiện mã', (
      tester,
    ) async {
      schedules = [
        {...schedule(), 'enableRainDelay': true},
      ];
      await pumpCard(tester);
      expect(find.text('Bơm giọt A'), findsOneWidget);
      expect(find.textContaining(_pumpId), findsNothing);
      expect(find.textContaining('Hoãn khi mưa ≥40%'), findsOneWidget);
    });

    testWidgets('ca không gắn thiết bị, Zone chỉ có quạt: không gửi lệnh', (
      tester,
    ) async {
      schedules = [schedule(actuatorId: '')];
      await pumpCard(tester, actuators: [_device('fan', 'z1', 'Quạt', 'FAN')]);
      await tester.tap(find.text('Tưới ngay'));
      await settle(tester);
      expect(
        find.textContaining('chưa có thiết bị rơ-le bơm/van'),
        findsOneWidget,
      );
      expect(sent('POST', '/command'), isEmpty);
    });
  });

  testWidgets('tạo lịch: chọn đúng Zone và bơm/van, không đưa quạt vào', (
    tester,
  ) async {
    await pumpScreen(
      tester,
      const SchedulesAutomationScreen(),
      zones: [_zone('z1', 'Khu A'), _zone('z2', 'Khu B')],
      actuators: [
        _device('p1', 'z1', 'Bơm A', 'PUMP'),
        _device('fan2', 'z2', 'Quạt B', 'FAN'),
        _device('v2', 'z2', 'Van B', 'VALVE'),
      ],
    );
    await tester.tap(find.text('Thêm Mới'));
    await settle(tester);
    await tester.tap(find.text('Thêm Lịch Tưới Định Kỳ (Cron)'));
    await settle(tester);

    await tester.tap(find.byKey(const Key('schedule_zone')));
    await settle(tester);
    await tester.tap(find.text('Khu B').last);
    await settle(tester);
    expect(find.text('Van B'), findsOneWidget);
    expect(find.text('Quạt B'), findsNothing);
    expect(find.text('Bơm A'), findsNothing);

    await tester.tap(find.text('Lưu Lịch'));
    await settle(tester);
    final post = sent('POST', '/zones/z2/schedules').single;
    expect((jsonDecode(post.body) as Map)['actuatorId'], 'v2');
  });

  test('nameSchedules điền tên từ dữ liệu đã tải, thiếu thì để trống', () {
    final raw = ScheduleModel.fromJson(schedule());
    expect(raw.actuatorName, isEmpty);
    expect(raw.zoneName, isEmpty);
    final named = nameSchedules([raw], [_zone('z1', 'Khu A')], [
      _device(_pumpId, 'z1', 'Bơm giọt A', 'PUMP'),
    ]).single;
    expect(named.zoneName, 'Khu A');
    expect(named.actuatorName, 'Bơm giọt A');
    expect(named.cronExpression, raw.cronExpression);
    expect(nameSchedules([raw], const [], const []).single.zoneName, isEmpty);
  });
}
