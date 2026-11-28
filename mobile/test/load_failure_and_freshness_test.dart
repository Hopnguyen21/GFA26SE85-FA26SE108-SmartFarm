import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';
import 'package:smartfarm_mobile/core/models/models.dart';
import 'package:smartfarm_mobile/core/providers/farm_provider.dart';
import 'package:smartfarm_mobile/core/services/api_service.dart';
import 'package:smartfarm_mobile/features/home/widgets/zone_today_irrigation_card.dart';
import 'package:smartfarm_mobile/features/home/zone_sensor_thresholds.dart';

ZoneModel _zone({bool fresh = false}) => ZoneModel(
  zoneId: 'z1',
  farmId: 'f1',
  name: 'Khu A',
  currentCrop: 'Dưa lưới',
  currentStage: 'Vegetative',
  areaM2: 100,
  currentSoilMoisture: 61,
  currentTemp: 28,
  currentHumidity: 70,
  currentLux: 100,
  telemetryIsFresh: fresh,
  appliedRequirements: const [
    {
      'parameterCode': 'Temperature',
      'minValue': 20,
      'maxValue': 25,
      'targetValue': 22,
    },
    {
      'parameterCode': 'LightIntensity',
      'minValue': 200,
      'maxValue': 900,
      'targetValue': 500,
    },
  ],
);

void main() {
  late List<http.Request> calls;
  // Đường dẫn (hậu tố) đang bị lỗi; '*' = mất mạng hoàn toàn.
  final failing = <String>{};
  List<Map<String, dynamic>> metrics = [];

  setUp(() {
    calls = [];
    failing.clear();
    metrics = [
      {'parameterCode': 'Temperature', 'value': 31, 'isFresh': true},
    ];
    ApiService.setClientForTesting(
      MockClient((r) async {
        calls.add(r);
        final p = r.url.path;
        if (failing.contains('*')) throw http.ClientException('network down');
        if (failing.any(p.endsWith)) return http.Response('{}', 500);
        Object body = [];
        if (p.endsWith('/notifications')) {
          body = [
            {'notificationId': 'n1', 'title': 't', 'message': 'm'},
          ];
        } else if (p.endsWith('/zones/z1/schedules')) {
          body = [
            {
              'scheduleId': 's1',
              'zoneId': 'z1',
              'actuatorId': 'a1',
              'name': 'Ca sáng',
              'cronExpression': '0 6 * * *',
              'durationSeconds': 600,
              'isActive': true,
            },
          ];
        } else if (p.endsWith('/telemetry/latest')) {
          body = {'hasFreshTelemetry': true, 'metrics': metrics};
        } else if (p.endsWith('/status')) {
          body = {'currentState': 'Off'};
        }
        return http.Response.bytes(utf8.encode(jsonEncode(body)), 200);
      }),
    );
  });
  tearDown(() => ApiService.setClientForTesting(null));

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  group('lỗi tải không biến thành "không có dữ liệu"', () {
    test('thông báo: mất mạng giữ danh sách cũ và ghi lý do', () async {
      TestWidgetsFlutterBinding.ensureInitialized();
      final p = FarmProvider();
      await Future<void>.delayed(const Duration(milliseconds: 200));
      await p.fetchNotifications();
      expect(p.notifications, hasLength(1));
      expect(p.notificationsError, isNull);

      failing.add('*');
      await p.fetchNotifications();
      expect(p.notifications, hasLength(1));
      expect(p.notificationsError, contains('Không tải được thông báo'));

      failing.clear();
      await p.fetchNotifications();
      expect(p.notificationsError, isNull);
      p.dispose();
    });

    test('các API danh sách ném lỗi khi máy chủ lỗi', () async {
      failing.add('*');
      await expectLater(FarmApi.getFarmers(), throwsA(anything));
      await expectLater(AiApi.getAiHistory('z1'), throwsA(anything));
      await expectLater(StockOutApi.getFarmStockOuts('f1'), throwsA(anything));
      await expectLater(TaskApi.getNotifications(), throwsA(anything));
    });

    Future<void> pumpCard(WidgetTester tester, {int index = 0}) async {
      tester.view.physicalSize = const Size(900, 2000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final p = FarmProvider();
      final shown = ValueNotifier<int>(index);
      await tester.pumpWidget(
        ChangeNotifierProvider<FarmProvider>.value(
          value: p,
          child: MaterialApp(
            home: Scaffold(
              body: ValueListenableBuilder<int>(
                valueListenable: shown,
                builder: (_, i, _) => IndexedStack(
                  index: i,
                  children: [
                    SingleChildScrollView(
                      child: ZoneTodayIrrigationCard(zone: _zone()),
                    ),
                    TextButton(
                      onPressed: () => shown.value = 0,
                      child: const Text('tab khác'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
      await settle(tester);
      addTearDown(() async {
        await tester.pumpWidget(const SizedBox());
        p.dispose();
      });
    }

    testWidgets(
      'thẻ lịch: không tải được thì báo lỗi, không báo "chưa có ca"',
      (tester) async {
        failing.add('*');
        await pumpCard(tester);
        expect(find.textContaining('Không tải được lịch tưới'), findsOneWidget);
        expect(find.textContaining('Chưa có ca tưới'), findsNothing);
        expect(find.text('— ca'), findsOneWidget);

        failing.clear();
        await tester.tap(find.byTooltip('Thử lại'));
        await settle(tester);
        expect(find.text('Ca sáng'), findsOneWidget);
        expect(find.textContaining('Không tải được'), findsNothing);
      },
    );

    testWidgets('thẻ lịch: làm mới thất bại thì giữ ca cũ kèm cảnh báo', (
      tester,
    ) async {
      await pumpCard(tester);
      expect(find.text('Ca sáng'), findsOneWidget);
      failing.add('/schedules');
      await tester.tap(find.byIcon(Icons.refresh_rounded));
      await settle(tester);
      expect(find.text('Ca sáng'), findsOneWidget);
      expect(find.textContaining('Không tải được lịch tưới'), findsOneWidget);
    });

    testWidgets('thẻ lịch: tab đang ẩn thì ngừng hỏi trạng thái rơ-le', (
      tester,
    ) async {
      await pumpCard(tester);
      int statusCalls() =>
          calls.where((r) => r.url.path.endsWith('/status')).length;

      var before = statusCalls();
      await tester.pump(const Duration(seconds: 7));
      await settle(tester);
      expect(statusCalls(), greaterThan(before));

      // Chuyển sang tab khác: thẻ vẫn còn trong cây nhưng không hỏi nữa.
      final element = tester.element(find.byType(IndexedStack));
      final notifier =
          element
                  .findAncestorWidgetOfExactType<ValueListenableBuilder<int>>()!
                  .valueListenable
              as ValueNotifier<int>;
      notifier.value = 1;
      await settle(tester);
      before = statusCalls();
      await tester.pump(const Duration(seconds: 10));
      await settle(tester);
      expect(statusCalls(), before);

      await tester.tap(find.text('tab khác'));
      await tester.pump(); // dựng lại tab trước khi đồng hồ chạy tiếp
      await tester.pump(const Duration(seconds: 4));
      await settle(tester);
      expect(statusCalls(), greaterThan(before));
    });
  });

  group('số đo', () {
    Future<FarmProvider> start(WidgetTester tester) async {
      final p = FarmProvider()..switchRole('OWNER');
      await settle(tester);
      p.setSelectedFarmIdForTesting('f1');
      p.setZonesForTesting([_zone()]);
      p.setActuatorsForTesting(const [], apiConnected: true);
      addTearDown(p.dispose);
      return p;
    }

    Future<void> poll(WidgetTester tester) async {
      await tester.pump(const Duration(seconds: 5));
      await tester.pump(const Duration(milliseconds: 100));
    }

    testWidgets('chỉ có một cảm biến: số đo đó hiệu lực, còn lại thì không', (
      tester,
    ) async {
      final p = await start(tester);
      await poll(tester);
      final z = p.currentZone;
      expect(z.currentTemp, 31);
      expect(z.isFresh('Temperature'), isTrue);
      expect(z.isFresh('LightIntensity'), isFalse);
      expect(z.allMetricsFresh, isFalse);
      expect(outOfRange(z, 'Temperature', z.currentTemp), isTrue);
      // Số đo ánh sáng cũ không được đem so ngưỡng.
      expect(outOfRange(z, 'LightIntensity', z.currentLux), isNull);
    });

    testWidgets('mất kết nối 3 lượt liên tiếp thì số đo bị coi là cũ', (
      tester,
    ) async {
      final p = await start(tester);
      await poll(tester);
      expect(p.currentZone.telemetryIsFresh, isTrue);

      failing.add('*');
      await poll(tester);
      await poll(tester);
      expect(p.currentZone.telemetryIsFresh, isTrue); // một hai lượt rớt mạng
      await poll(tester);
      expect(p.currentZone.telemetryIsFresh, isFalse);
      expect(p.currentZone.isFresh('Temperature'), isFalse);

      failing.clear();
      await poll(tester);
      expect(p.currentZone.isFresh('Temperature'), isTrue);
    });
  });

  test('Zone dựng thủ công: cờ chung vẫn áp cho cả bốn số đo', () {
    expect(_zone(fresh: true).allMetricsFresh, isTrue);
    expect(_zone().isFresh('Temperature'), isFalse);
  });

  test('Android khai báo mở được link https (trang thanh toán)', () {
    final manifest = File(
      'android/app/src/main/AndroidManifest.xml',
    ).readAsStringSync();
    expect(
      manifest,
      contains(
        '<action android:name="android.intent.action.VIEW"/><data android:scheme="https"/>',
      ),
    );
  });
}
