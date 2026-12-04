import 'dart:async';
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
import 'package:smartfarm_mobile/features/ai/ai_screen.dart';
import 'package:smartfarm_mobile/features/zones/widgets/zone_climate_panel.dart';
import 'package:smartfarm_mobile/main.dart';

/// Hồi quy cho phần cập nhật theo thời gian thực: vòng hỏi sống lại sau khi chuyển nền, số đo, cảnh báo và thông báo tự
/// hiện trong 10 giây, lệnh điều khiển hết hạn phải được báo, tab ẩn không hỏi, và màn Trợ lý AI không lẫn giữa các Zone.
http.Response _json(Object body, [int code = 200]) => http.Response.bytes(
  utf8.encode(jsonEncode(body)),
  code,
  headers: {'content-type': 'application/json; charset=utf-8'},
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final calls = <String>[];
  var offline = false;
  var farmsFail = false;
  var actuatorState = 'Off';
  var listState = 'OFF';
  var commandStatus = 'Sent';
  var alerts = <Map<String, dynamic>>[];
  var notes = <Map<String, dynamic>>[];
  var twoZones = false;
  var telemetryCode = 200;
  final moisture = <String, int>{};
  Completer<void>? holdZ1Context;

  int count(String suffix) => calls.where((c) => c.endsWith(suffix)).length;

  Future<http.Response> handler(http.Request r) async {
    final path = r.url.path;
    calls.add('${r.method} $path');
    if (offline) throw http.ClientException('network down');
    if (path.endsWith('/users/me')) return _json({'userId': 'u1'});
    if (path == '/api/v1/farms') {
      if (farmsFail) return _json({}, 500);
      return _json([
        {'farmId': 'f1', 'name': 'Trại A'},
      ]);
    }
    if (path.endsWith('/farms/f1/fields')) {
      return _json([
        {'fieldId': 'fd1', 'farmId': 'f1', 'name': 'Lô'},
      ]);
    }
    if (path.endsWith('/fields/fd1/zones')) {
      return _json([
        {'zoneId': 'z1', 'name': 'Zone 1'},
        if (twoZones) {'zoneId': 'z2', 'name': 'Zone 2'},
      ]);
    }
    if (path.endsWith('/farms/f1/alerts')) return _json(alerts);
    if (path == '/api/v1/notifications') return _json(notes);
    final latest = RegExp(r'/zones/(z\d)/telemetry/latest$').firstMatch(path);
    if (latest != null) {
      return _json({
        'hasFreshTelemetry': true,
        'metrics': [
          {
            'parameterCode': 'SoilMoisture',
            'value': moisture[latest.group(1)] ?? 65,
            'unit': '%',
            'capturedAtUtc': '2026-11-11T08:00:00Z',
            'isFresh': true,
          },
        ],
      }, telemetryCode);
    }
    if (path == '/api/v1/growth-profiles') {
      return _json([
        {
          'profileId': 'p1',
          'name': 'VietGAP',
          'stages': [
            {
              'stageId': 'st1',
              'name': 'Cây con',
              'stageOrder': 1,
              'durationDays': 20,
              'requirements': [
                {
                  'parameterCode': 'SoilMoisture',
                  'minValue': 60,
                  'maxValue': 80,
                  'targetValue': 70,
                  'unit': '%',
                },
              ],
            },
          ],
        },
      ]);
    }
    if (path.endsWith('/command')) {
      return _json({'commandId': 'c1', 'status': 'Sent'}, 202);
    }
    if (path.endsWith('/actuators/history')) {
      return _json({
        'commands': [
          {'commandId': 'c1', 'status': commandStatus},
        ],
      });
    }
    if (path.endsWith('/status')) {
      return _json({'currentState': actuatorState, 'remainingSeconds': 600});
    }
    if (path.endsWith('/actuators')) {
      return _json([
        {
          'actuatorId': 'a1',
          'name': 'Bơm',
          'actuatorType': 'PUMP',
          'status': listState,
        },
      ]);
    }
    if (path.endsWith('/ai/apply-recommendation')) {
      return _json({'message': 'sai Zone'}, 404);
    }
    final ctx = RegExp(r'/zones/(z\d)/ai/context$').firstMatch(path);
    if (ctx != null) {
      final id = ctx.group(1)!;
      if (id == 'z1' && holdZ1Context != null) await holdZ1Context!.future;
      return _json({'zoneName': 'Zone ${id.substring(1)}'});
    }
    final hist = RegExp(r'/zones/(z\d)/ai/history$').firstMatch(path);
    if (hist != null) {
      final n = hist.group(1)!.substring(1);
      return _json([
        {
          'recommendationId': 'r$n',
          'question': 'Câu hỏi của Zone $n',
          'summary': 'Trả lời của Zone $n',
          if (n == '1') ...{
            'status': 'Ready',
            'isActionable': true,
            'proposedAction': 'TurnOn',
            'proposedDurationSeconds': 600,
            'validUntilUtc': DateTime.now()
                .toUtc()
                .add(const Duration(hours: 1))
                .toIso8601String(),
          },
        },
      ]);
    }
    return _json([]);
  }

  setUpAll(() {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
  });

  setUp(() {
    calls.clear();
    offline = false;
    farmsFail = false;
    actuatorState = 'Off';
    listState = 'OFF';
    commandStatus = 'Sent';
    alerts = [];
    notes = [];
    twoZones = false;
    telemetryCode = 200;
    moisture.clear();
    holdZ1Context = null;
    ApiService.setClientForTesting(MockClient(handler));
    ApiService.setTokens(
      accessToken: 't',
      refreshToken: 'r',
      email: 'a@b.c',
      role: 'FarmOwner',
    );
  });
  tearDown(() => ApiService.setClientForTesting(null));

  Future<void> settle(WidgetTester t, [int times = 10]) async {
    for (var i = 0; i < times; i++) {
      await t.pump(const Duration(milliseconds: 100));
    }
  }

  Future<void> seconds(WidgetTester t, int s) async {
    for (var i = 0; i < s; i++) {
      await t.pump(const Duration(seconds: 1));
    }
  }

  Future<void> background(WidgetTester t) async {
    for (final s in [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.paused,
    ]) {
      t.binding.handleAppLifecycleStateChanged(s);
    }
    await t.pump();
  }

  Future<void> foreground(WidgetTester t) async {
    for (final s in [
      AppLifecycleState.hidden,
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ]) {
      t.binding.handleAppLifecycleStateChanged(s);
    }
    await t.pump();
  }

  Future<void> close(WidgetTester t, FarmProvider p) async {
    await t.pumpWidget(const SizedBox());
    p.dispose();
    await seconds(t, 60);
  }

  Future<FarmProvider> connected(WidgetTester t) async {
    final p = FarmProvider();
    await settle(t, 30);
    expect(p.isApiConnected, isTrue);
    return p;
  }

  group('vòng cập nhật', () {
    testWidgets(
      'mở app lúc mất mạng rồi chuyển nền: có mạng lại vẫn cập nhật',
      (t) async {
        offline = true;
        final p = FarmProvider();
        await settle(t);
        await background(t);
        await foreground(t);
        offline = false;
        unawaited(p.fetchFromApi());
        await settle(t);
        calls.clear();
        await seconds(t, 30);
        expect(count('/telemetry/latest'), greaterThan(0));
        expect(count('/notifications'), greaterThan(0));
        await close(t, p);
      },
    );

    testWidgets('đăng xuất, chuyển nền, đăng nhập lại: vẫn cập nhật', (
      t,
    ) async {
      final p = await connected(t);
      p.resetState();
      await background(t);
      await foreground(t);
      unawaited(p.fetchFromApi());
      await settle(t);
      calls.clear();
      await seconds(t, 30);
      expect(count('/telemetry/latest'), greaterThan(0));
      await close(t, p);
    });

    testWidgets('app ở nền thì không hỏi số đo và cảnh báo', (t) async {
      final p = await connected(t);
      await background(t);
      calls.clear();
      await seconds(t, 30);
      expect(count('/telemetry/latest') + count('/alerts'), 0);
      await foreground(t);
      await close(t, p);
    });

    testWidgets('cảnh báo mới tự hiện trong 10 giây', (t) async {
      final p = await connected(t);
      expect(p.alerts, isEmpty);
      alerts = [
        {
          'alertId': 'al1',
          'severity': 'Critical',
          'message': 'Độ ẩm đất xuống thấp',
          'zoneId': 'z1',
          'createdAtUtc': DateTime.now().toUtc().toIso8601String(),
        },
      ];
      var waited = 0;
      while (p.alerts.isEmpty && waited < 20) {
        await seconds(t, 1);
        waited++;
      }
      expect(p.alerts, hasLength(1));
      expect(waited, lessThanOrEqualTo(10));
      await close(t, p);
    });

    testWidgets('Zone không được chọn có số đo mới trong 10 giây', (t) async {
      twoZones = true;
      final p = await connected(t);
      await seconds(t, 12);
      moisture['z2'] = 41;
      double other() =>
          p.allZones.firstWhere((z) => z.zoneId == 'z2').currentSoilMoisture;
      var waited = 0;
      while (other() != 41 && waited < 40) {
        await seconds(t, 1);
        waited++;
      }
      expect(waited, lessThanOrEqualTo(10));
      await close(t, p);
    });

    for (final role in ['FarmOwner', 'Farmer', 'PlatformTechnician']) {
      testWidgets('thông báo mới tự hiện trong 10 giây ($role)', (t) async {
        ApiService.setTokens(
          accessToken: 't',
          refreshToken: 'r',
          email: 'a@b.c',
          role: role,
        );
        final p = FarmProvider();
        await settle(t, 30);
        await seconds(t, 12);
        expect(p.notifications, isEmpty);
        notes = [
          {
            'notificationId': 'n1',
            'title': 'Bạn được giao việc mới',
            'message': 'Kiểm tra đầu tưới',
            'isRead': false,
            'createdAtUtc': DateTime.now().toUtc().toIso8601String(),
          },
        ];
        var waited = 0;
        while (p.notifications.isEmpty && waited < 40) {
          await seconds(t, 1);
          waited++;
        }
        expect(waited, lessThanOrEqualTo(10));
        await close(t, p);
      });
    }

    testWidgets('cửa sổ web mất tiêu điểm (inactive) vẫn cập nhật', (t) async {
      final p = await connected(t);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      calls.clear();
      await seconds(t, 20);
      expect(count('/telemetry/latest'), greaterThan(0));
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await close(t, p);
    });
  });

  group('tab Vi khí hậu', () {
    Future<void> pumpPanel(WidgetTester t) async {
      t.view.physicalSize = const Size(600, 3000);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ZoneClimatePanel(
              zone: ZoneModel.fromJson(
                {
                  'zoneId': 'z1',
                  'name': 'Zone 1',
                  'areaM2': 100,
                  'seasonStatus': 'InProgress',
                  'currentStage': 'Cây con',
                  'growthProfileId': 'p1',
                },
                farmId: 'f1',
                fieldId: 'fd1',
              ),
              clock: () => DateTime.utc(2026, 11, 11, 8, 10),
            ),
          ),
        ),
      );
      await settle(t);
      expect(find.text('Trong ngưỡng'), findsOneWidget);
    }

    Future<void> unmount(WidgetTester t) async {
      await t.pumpWidget(const SizedBox());
      await seconds(t, 5);
    }

    testWidgets('mở tab chỉ tải số đo một lần', (t) async {
      await pumpPanel(t);
      expect(count('/telemetry/latest'), 1);
      await unmount(t);
    });

    testWidgets('số đo mới hiện trong 10 giây', (t) async {
      await pumpPanel(t);
      await seconds(t, 7);
      moisture['z1'] = 41;
      var waited = 0;
      while (find.textContaining('41').evaluate().isEmpty && waited < 40) {
        await seconds(t, 1);
        waited++;
      }
      expect(waited, lessThanOrEqualTo(10));
      await unmount(t);
    });

    testWidgets('app ở nền thì ngừng hỏi, quay lại thì hỏi ngay', (t) async {
      await pumpPanel(t);
      await background(t);
      calls.clear();
      await seconds(t, 30);
      expect(count('/telemetry/latest'), 0);
      await foreground(t);
      await settle(t);
      expect(count('/telemetry/latest'), greaterThan(0));
      await unmount(t);
    });

    testWidgets(
      'làm mới lỗi liên tục thì thôi chấm ngưỡng, có lại thì chấm lại',
      (t) async {
        await pumpPanel(t);
        telemetryCode = 500;
        await seconds(t, 6);
        // Một lần hỏng chưa đủ kết luận số đo đã cũ.
        expect(find.textContaining('Không làm mới được'), findsOneWidget);
        expect(find.text('Trong ngưỡng'), findsOneWidget);
        await seconds(t, 20);
        expect(find.text('Trong ngưỡng'), findsNothing);
        expect(find.text('Số đo cũ'), findsOneWidget);
        expect(find.textContaining('Telemetry đã cũ'), findsOneWidget);
        telemetryCode = 200;
        await seconds(t, 6);
        expect(find.text('Trong ngưỡng'), findsOneWidget);
        await unmount(t);
      },
    );
  });

  group('lệnh điều khiển', () {
    Future<FarmProvider> sendOn(WidgetTester t) async {
      final p = await connected(t);
      actuatorState = 'PendingFeedback';
      listState = 'ON';
      String? error = 'chưa chạy';
      unawaited(p.toggleActuator('a1', turnOn: true).then((e) => error = e));
      await settle(t);
      expect(error, isNull);
      return p;
    }

    testWidgets('hết hạn chờ ACK: báo cho người dùng và gắn vào thiết bị', (
      t,
    ) async {
      final p = await sendOn(t);
      final shown = <String>[];
      p.commandAlert.addListener(() {
        if (p.commandAlert.value != null) shown.add(p.commandAlert.value!);
      });
      await seconds(t, 28);
      expect(shown, isEmpty);
      actuatorState = 'Unknown';
      listState = 'OFF';
      commandStatus = 'TimedOut';
      await seconds(t, 6);
      expect(shown, hasLength(1));
      expect(shown.single, contains('không được gateway xác nhận'));
      expect(p.actuatorProblemFor('a1'), shown.single);
      expect(p.lastActuatorNotice, shown.single);
      expect(p.actuators.single.awaitingAck, isFalse);
      expect(p.actuators.single.isRunning, isFalse);
      await close(t, p);
    });

    testWidgets('gateway im lặng suốt thời gian theo dõi: vẫn báo', (t) async {
      final p = await sendOn(t);
      await seconds(t, 55);
      expect(p.actuatorProblemFor('a1'), contains('chưa nhận được phản hồi'));
      await close(t, p);
    });

    testWidgets('lệnh còn xếp hàng rồi được ACK: không báo lỗi giả', (t) async {
      final p = await sendOn(t);
      actuatorState = 'Unknown';
      commandStatus = 'Pending';
      await seconds(t, 8);
      expect(p.actuatorProblemFor('a1'), isNull);
      actuatorState = 'Running';
      await seconds(t, 55);
      expect(p.actuatorProblemFor('a1'), isNull);
      expect(p.actuators.single.isRunning, isTrue);
      expect(p.lastActuatorNotice, contains('đã xác nhận'));
      await close(t, p);
    });

    testWidgets('gửi lệnh mới thì xóa cảnh báo của lệnh cũ', (t) async {
      final p = await sendOn(t);
      await seconds(t, 55);
      expect(p.actuatorProblemFor('a1'), isNotNull);
      unawaited(p.toggleActuator('a1', turnOn: false));
      await settle(t);
      expect(p.actuatorProblemFor('a1'), isNull);
      await close(t, p);
    });

    testWidgets('thanh điều hướng hiện SnackBar khi có sự cố lệnh', (t) async {
      farmsFail = true;
      final p = FarmProvider();
      await settle(t);
      t.view.physicalSize = const Size(600, 2000);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      await t.pumpWidget(
        ChangeNotifierProvider<FarmProvider>.value(
          value: p,
          child: const MaterialApp(home: MainNavigationShell()),
        ),
      );
      await settle(t);
      p.commandAlert.value = 'Lệnh BẬT thiết bị [Bơm] đã bị hủy.';
      await settle(t);
      expect(find.text('Lệnh BẬT thiết bị [Bơm] đã bị hủy.'), findsOneWidget);
      await close(t, p);
    });
  });

  group('Trợ lý AI theo Zone', () {
    List<ZoneModel> zones() => [
      for (final n in ['1', '2'])
        ZoneModel(
          zoneId: 'z$n',
          farmId: 'f1',
          name: 'Zone $n',
          currentCrop: 'Cà chua',
          currentStage: 'Ra hoa',
          areaM2: 100,
          currentSoilMoisture: 0,
          currentTemp: 0,
          currentHumidity: 0,
          currentLux: 0,
        ),
    ];

    Future<FarmProvider> open(WidgetTester t) async {
      farmsFail = true;
      final p = FarmProvider()
        ..switchRole('OWNER')
        ..setSelectedFarmIdForTesting('f1');
      await settle(t);
      p.setZonesForTesting(zones());
      t.view.physicalSize = const Size(500, 2600);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      await t.pumpWidget(
        ChangeNotifierProvider<FarmProvider>.value(
          value: p,
          child: const MaterialApp(home: AiAssistantScreen()),
        ),
      );
      await settle(t);
      return p;
    }

    testWidgets('đổi Zone ở màn khác: bỏ hội thoại và nút duyệt của Zone cũ', (
      t,
    ) async {
      final p = await open(t);
      expect(find.text('Câu hỏi của Zone 1'), findsOneWidget);
      expect(find.textContaining('Duyệt bật'), findsWidgets);
      p.selectZone(1);
      await settle(t);
      expect(find.text('Câu hỏi của Zone 1'), findsNothing);
      expect(find.text('Câu hỏi của Zone 2'), findsOneWidget);
      expect(find.textContaining('Duyệt bật'), findsNothing);
      await close(t, p);
    });

    testWidgets('tab ẩn hoặc app ở nền thì không hỏi bối cảnh AI', (t) async {
      farmsFail = true;
      final p = FarmProvider()
        ..switchRole('OWNER')
        ..setSelectedFarmIdForTesting('f1');
      await settle(t);
      p.setZonesForTesting(zones());
      t.view.physicalSize = const Size(500, 2600);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      final tab = ValueNotifier(0);
      addTearDown(tab.dispose);
      await t.pumpWidget(
        ChangeNotifierProvider<FarmProvider>.value(
          value: p,
          child: MaterialApp(
            home: ValueListenableBuilder<int>(
              valueListenable: tab,
              builder: (_, i, _) => IndexedStack(
                index: i,
                children: const [AiAssistantScreen(), SizedBox()],
              ),
            ),
          ),
        ),
      );
      await settle(t);
      calls.clear();
      await seconds(t, 30);
      expect(count('/ai/context'), greaterThan(0), reason: 'đang xem thì hỏi');
      tab.value = 1;
      await settle(t);
      calls.clear();
      await seconds(t, 30);
      expect(count('/ai/context'), 0, reason: 'tab ẩn');
      tab.value = 0;
      await settle(t);
      expect(count('/ai/context'), greaterThan(0), reason: 'quay lại hỏi ngay');
      await background(t);
      calls.clear();
      await seconds(t, 30);
      expect(count('/ai/context'), 0, reason: 'app ở nền');
      await foreground(t);
      await close(t, p);
    });

    testWidgets('phản hồi trễ của Zone cũ không ghi đè bối cảnh Zone mới', (
      t,
    ) async {
      final p = await open(t);
      holdZ1Context = Completer<void>();
      await seconds(t, 10);
      p.selectZone(1);
      await settle(t);
      holdZ1Context!.complete();
      holdZ1Context = null;
      await settle(t);
      expect(
        find.textContaining('Bối cảnh AI: Zone 1', findRichText: true),
        findsNothing,
      );
      await close(t, p);
    });
  });
}
