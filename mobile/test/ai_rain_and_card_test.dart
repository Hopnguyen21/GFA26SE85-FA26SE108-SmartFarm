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
import 'package:smartfarm_mobile/features/ai/rain_delay_note.dart';
import 'package:smartfarm_mobile/features/home/widgets/zone_ai_advice_card.dart';

http.Response _json(Object body, [int code = 200]) => http.Response.bytes(
  utf8.encode(jsonEncode(body)),
  code,
  headers: {'content-type': 'application/json; charset=utf-8'},
);

const _pump = {'actuatorId': 'P1', 'actuatorType': 'IrrigationPump'};
const _fan = {'actuatorId': 'F1', 'actuatorType': 'VentilationFan'};

Map<String, dynamic> _schedule({
  String actuator = 'p1',
  double threshold = 60,
  bool delay = true,
  bool active = true,
}) => {
  'scheduleId': 's1',
  'zoneId': 'z1',
  'actuatorId': actuator,
  'name': 'Ca sáng',
  'cronExpression': '0 6 * * *',
  'durationSeconds': 600,
  'enableRainDelay': delay,
  'rainThresholdPercent': threshold,
  'isActive': active,
};

Map<String, dynamic> _rule({
  String actuator = 'p1',
  double threshold = 60,
  bool delay = true,
  bool active = true,
  String action = 'TurnOn',
}) => {
  'ruleId': 'r1',
  'zoneId': 'z1',
  'actuatorId': actuator,
  'action': action,
  'enableRainDelay': delay,
  'rainThresholdPercent': threshold,
  'isActive': active,
};

String? _note(
  num rain, {
  List<Map<String, dynamic>> actuators = const [_pump, _fan],
  List<Map<String, dynamic>> schedules = const [],
  List<Map<String, dynamic>> rules = const [],
  double platform = 70,
}) => rainDelayNote(
  rainPercent: rain,
  actuators: actuators,
  schedules: schedules.map(ScheduleModel.fromJson).toList(),
  rules: rules,
  platformThreshold: platform,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('rainDelayNote theo quy tắc backend', () {
    test('dùng ngưỡng riêng của lịch, bằng ngưỡng là cảnh báo', () {
      expect(_note(60, schedules: [_schedule()]), 'Cảnh báo mưa: 1 lịch tưới');
      expect(_note(59, schedules: [_schedule()]), isNull);
    });

    test('mưa trên 70% nhưng ngưỡng của Zone và hệ thống cao hơn', () {
      expect(
        _note(
          75,
          schedules: [_schedule(threshold: 90)],
          rules: [_rule(threshold: 80)],
          platform: 85,
        ),
        isNull,
      );
    });

    test('gộp lịch, luật và ngưỡng chung của hệ thống', () {
      expect(
        _note(75, schedules: [_schedule()], rules: [_rule()]),
        'Cảnh báo mưa: 1 lịch tưới, 1 luật tự động · khi bật bơm (từ 70%)',
      );
      expect(_note(75), 'Cảnh báo mưa khi bật bơm (từ 70%)');
    });

    test('bỏ qua mục tắt, không bật hoãn mưa, lệnh TẮT, không phải bơm', () {
      expect(
        _note(
          65,
          schedules: [
            _schedule(active: false),
            _schedule(delay: false),
            _schedule(actuator: 'f1'),
            _schedule(actuator: 'zone-khac'),
          ],
          rules: [
            _rule(active: false),
            _rule(delay: false),
            _rule(action: 'TurnOff'),
            _rule(actuator: 'f1'),
          ],
        ),
        isNull,
      );
    });

    test('Zone không có máy bơm thì không ghi hoãn tưới', () {
      expect(_note(99, actuators: [_fan]), isNull);
      expect(_note(99, actuators: const []), isNull);
    });

    test('van nước cũng là bơm như backend', () {
      expect(
        _note(
          65,
          actuators: const [
            {'actuatorId': 'p1', 'actuatorType': 'WaterValve'},
          ],
          rules: [_rule()],
        ),
        'Cảnh báo mưa: 1 luật tự động',
      );
    });
  });

  group('giao diện', () {
    var rain = 75;
    var actuators = <Map<String, dynamic>>[_pump];
    var schedules = <Map<String, dynamic>>[];
    var rules = <Map<String, dynamic>>[];
    var history = <Map<String, dynamic>>[];
    var historyCode = 200;
    final calls = <String>[];

    setUpAll(() {
      SharedPreferences.setMockInitialValues({});
      FlutterSecureStorage.setMockInitialValues({});
    });
    setUp(() {
      rain = 75;
      actuators = [_pump];
      schedules = [];
      rules = [];
      history = [];
      historyCode = 200;
      calls.clear();
      BusinessParametersStore.current = BusinessParameters.fallback;
      ApiService.setClientForTesting(
        MockClient((r) async {
          final p = r.url.path;
          calls.add(p);
          if (p == '/api/v1/farms') return _json({}, 500);
          if (p.endsWith('/business-parameters')) return _json({}, 500);
          if (p.endsWith('/zones/z1/ai/context')) {
            return _json({
              'zoneName': 'Zone z1',
              'actuators': actuators,
              'weather': {
                'available': true,
                'rainProbabilityNext6HoursMaxPercent': rain,
              },
            });
          }
          if (p.endsWith('/zones/z1/schedules')) return _json(schedules);
          if (p.endsWith('/zones/z1/rules')) return _json(rules);
          if (p.endsWith('/ai/history')) {
            return _json({'recommendations': history}, historyCode);
          }
          return _json([]);
        }),
      );
      ApiService.setTokens(
        accessToken: 't',
        refreshToken: 'r',
        email: 'a@b.c',
        role: 'FarmOwner',
      );
    });
    tearDown(() => ApiService.setClientForTesting(null));

    Future<void> settle(WidgetTester t) async {
      for (var i = 0; i < 12; i++) {
        await t.pump(const Duration(milliseconds: 100));
      }
    }

    Future<FarmProvider> pump(
      WidgetTester t,
      Widget home, {
      Size size = const Size(500, 1800),
    }) async {
      final p = FarmProvider()
        ..switchRole('OWNER')
        ..setSelectedFarmIdForTesting('f1');
      await settle(t);
      p.setZonesForTesting([
        ZoneModel(
          zoneId: 'z1',
          farmId: 'f1',
          name: 'Zone z1',
          currentCrop: 'Cà chua',
          currentStage: 'Ra hoa',
          areaM2: 100,
          currentSoilMoisture: 0,
          currentTemp: 0,
          currentHumidity: 0,
          currentLux: 0,
        ),
      ]);
      t.view.physicalSize = size;
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      await t.pumpWidget(
        ChangeNotifierProvider<FarmProvider>.value(
          value: p,
          child: MaterialApp(home: home),
        ),
      );
      await settle(t);
      return p;
    }

    Future<void> close(WidgetTester t, FarmProvider p) async {
      await t.pumpWidget(const SizedBox());
      p.dispose();
      await t.pump(const Duration(seconds: 60));
    }

    Future<void> openSensors(WidgetTester t) async {
      await t.tap(find.textContaining('thông số có số đo mới'));
      await settle(t);
    }

    testWidgets('màn AI ghi mục bị hoãn theo lịch của Zone, tự cập nhật', (
      t,
    ) async {
      rain = 65;
      schedules = [_schedule()];
      final p = await pump(t, const AiAssistantScreen());
      calls.clear();
      await openSensors(t);
      expect(calls.where((c) => c.endsWith('/z1/schedules')), isNotEmpty);
      expect(
        find.text('Dự báo 6h: 65% mưa (Cảnh báo mưa: 1 lịch tưới)'),
        findsOneWidget,
      );
      expect(find.byIcon(Icons.thunderstorm_outlined), findsOneWidget);
      expect(find.textContaining('BR-01'), findsNothing);

      // Ngưỡng được nâng ở nơi khác (web): lượt làm mới 10 giây bỏ ghi chú.
      schedules = [_schedule(threshold: 80)];
      await t.pump(const Duration(seconds: 10));
      await settle(t);
      expect(find.text('Dự báo 6h: 65% mưa'), findsOneWidget);
      expect(find.byIcon(Icons.thunderstorm_outlined), findsNothing);
      await close(t, p);
    });

    testWidgets('màn AI: mưa 75% ở Zone không có bơm thì chỉ nêu dự báo', (
      t,
    ) async {
      actuators = [_fan];
      final p = await pump(t, const AiAssistantScreen());
      await openSensors(t);
      expect(find.text('Dự báo 6h: 75% mưa'), findsOneWidget);
      expect(find.byIcon(Icons.thunderstorm_outlined), findsNothing);
      await close(t, p);
    });

    testWidgets('màn AI: ghi chú dài hiện trọn trên màn hẹp', (t) async {
      schedules = [_schedule()];
      rules = [_rule()];
      final p = await pump(
        t,
        const AiAssistantScreen(),
        size: const Size(360, 800),
      );
      await openSensors(t);
      expect(
        find.text(
          'Dự báo 6h: 75% mưa (Cảnh báo mưa: 1 lịch tưới, 1 luật tự động · '
          'khi bật bơm (từ 70%))',
        ),
        findsOneWidget,
      );
      expect(t.takeException(), isNull);
      await close(t, p);
    });

    testWidgets('không mở chi tiết thì không tải lịch và luật', (t) async {
      final p = await pump(t, const AiAssistantScreen());
      calls.clear();
      await t.pump(const Duration(seconds: 10));
      await settle(t);
      expect(calls.where((c) => c.endsWith('/ai/context')), isNotEmpty);
      expect(calls.where((c) => c.endsWith('/z1/rules')), isEmpty);
      expect(calls.where((c) => c.endsWith('/z1/schedules')), isEmpty);
      await close(t, p);
    });

    const card = Scaffold(
      body: SingleChildScrollView(
        child: ZoneAiAdviceCard(zoneId: 'z1', zoneName: 'Nhà màng A'),
      ),
    );

    Map<String, dynamic> rec(String summary, {int minutesAgo = 0}) => {
      'recommendationId': summary,
      'summary': summary,
      'status': 'Ready',
      'isActionable': true,
      'proposedAction': 'TurnOn',
      'validUntilUtc': DateTime.now()
          .toUtc()
          .add(const Duration(minutes: 10))
          .toIso8601String(),
      'createdAtUtc': DateTime.now()
          .toUtc()
          .subtract(Duration(minutes: minutesAgo))
          .toIso8601String(),
    };

    testWidgets('thẻ AI có độ tin cậy, giới hạn dữ liệu và tên Zone', (
      t,
    ) async {
      history = [
        {
          ...rec('Nên tưới nhẹ'),
          'confidence': 0.824,
          'limitations': [
            'Thiếu thông tin: weather, fresh telemetry',
            'Chỉ có một trạm đo',
          ],
        },
      ];
      final p = await pump(t, card, size: const Size(320, 900));
      expect(find.text('Độ tin cậy: 82%'), findsOneWidget);
      expect(
        find.textContaining(
          'Giới hạn dữ liệu: Thiếu thông tin: dữ liệu thời tiết, '
          'số đo cảm biến mới; Chỉ có một trạm đo',
          findRichText: true,
        ),
        findsOneWidget,
      );
      expect(find.text('Khu vực: Nhà màng A'), findsOneWidget);
      expect(t.takeException(), isNull);
      await close(t, p);
    });

    testWidgets('thẻ AI không tự đặt độ tin cậy hay giới hạn', (t) async {
      history = [
        {...rec('Ổn'), 'limitations': <String>[]},
      ];
      final p = await pump(t, card);
      expect(find.textContaining('Độ tin cậy'), findsNothing);
      expect(
        find.textContaining('Giới hạn dữ liệu', findRichText: true),
        findsNothing,
      );
      expect(find.text('Khu vực: Nhà màng A'), findsOneWidget);
      await close(t, p);
    });

    testWidgets('thẻ AI chưa có khuyến nghị thì không có ba mục này', (
      t,
    ) async {
      final p = await pump(t, card);
      expect(find.textContaining('Độ tin cậy'), findsNothing);
      expect(find.textContaining('Zone: '), findsNothing);
      expect(find.text('Hỏi AI'), findsOneWidget);
      await close(t, p);
    });

    testWidgets(
      'thẻ AI bỏ khuyến nghị đã quyết định, hết hạn, không hành động',
      (t) async {
        final past = DateTime.now()
            .toUtc()
            .subtract(const Duration(minutes: 1))
            .toIso8601String();
        history = [
          {...rec('Đã từ chối'), 'status': 'Rejected'},
          {...rec('Đã duyệt'), 'status': 'Accepted'},
          {...rec('Thiếu dữ liệu'), 'status': 'InsufficientData'},
          {...rec('Hết hạn'), 'validUntilUtc': past},
          {...rec('Chỉ tư vấn'), 'isActionable': false},
          {...rec('Không lệnh'), 'proposedAction': null},
          {...rec('Còn hiệu lực', minutesAgo: 30), 'confidence': 0.7},
          rec('Cũ hơn', minutesAgo: 60),
        ];
        final p = await pump(t, card);
        expect(find.text('Còn hiệu lực'), findsOneWidget);
        expect(find.text('Độ tin cậy: 70%'), findsOneWidget);
        for (final hidden in [
          'Đã từ chối',
          'Đã duyệt',
          'Thiếu dữ liệu',
          'Hết hạn',
          'Chỉ tư vấn',
          'Không lệnh',
          'Cũ hơn',
        ]) {
          expect(find.text(hidden), findsNothing, reason: hidden);
        }
        await close(t, p);
      },
    );

    testWidgets('thẻ AI tải lại ngay khi quay lại từ màn AI', (t) async {
      history = [rec('Bản cũ', minutesAgo: 5)];
      final p = await pump(t, card);
      await t.tap(find.text('Xem & hỏi thêm'));
      await settle(t);
      history = [rec('Bản mới'), ...history];
      t.state<NavigatorState>(find.byType(Navigator).first).pop();
      await settle(t);
      expect(find.text('Bản mới'), findsOneWidget);
      expect(find.text('Bản cũ'), findsNothing);
      await close(t, p);
    });

    testWidgets('thẻ AI ở tab ẩn không gọi mạng, mở lại tab thì tải ngay', (
      t,
    ) async {
      history = [rec('Trước khi đổi tab')];
      final tab = ValueNotifier(0);
      final p = await pump(
        t,
        ValueListenableBuilder<int>(
          valueListenable: tab,
          builder: (_, index, _) =>
              IndexedStack(index: index, children: const [card, SizedBox()]),
        ),
      );
      tab.value = 1;
      await settle(t);
      calls.clear();
      history = [rec('Sau khi đổi tab')];
      await t.pump(const Duration(seconds: 60));
      await settle(t);
      expect(calls.where((c) => c.endsWith('/z1/ai/history')), isEmpty);

      tab.value = 0;
      await settle(t);
      expect(find.text('Sau khi đổi tab'), findsOneWidget);
      await close(t, p);
    });

    testWidgets('thẻ AI tự làm mới mỗi 30 giây, mỗi lượt một yêu cầu', (
      t,
    ) async {
      history = [rec('Đang chờ duyệt')];
      calls.clear();
      final p = await pump(t, card);
      int requests() => calls.where((c) => c.endsWith('/z1/ai/history')).length;
      expect(requests(), 1);

      // Được duyệt ở nơi khác (web).
      history = [
        {...rec('Đang chờ duyệt'), 'status': 'Accepted'},
      ];
      await t.pump(const Duration(seconds: 30));
      await settle(t);
      expect(requests(), 2);
      expect(find.text('Đang chờ duyệt'), findsNothing);
      expect(find.text('Hỏi AI'), findsOneWidget);
      await close(t, p);
    });

    testWidgets('thẻ AI lỗi tải nền: giữ bản còn hạn, ẩn khi hết hạn', (
      t,
    ) async {
      history = [
        {
          ...rec('Sắp hết hạn'),
          'validUntilUtc': DateTime.now()
              .toUtc()
              .add(const Duration(seconds: 4))
              .toIso8601String(),
        },
      ];
      final p = await pump(t, card);
      historyCode = 500;
      await t.pump(const Duration(seconds: 30));
      await settle(t);
      expect(find.text('Sắp hết hạn'), findsOneWidget);
      expect(find.text('Không tải được khuyến nghị gần nhất.'), findsNothing);

      await t.runAsync(() => Future<void>.delayed(const Duration(seconds: 5)));
      await t.pump(const Duration(seconds: 30));
      await settle(t);
      expect(find.text('Sắp hết hạn'), findsNothing);
      await close(t, p);
    });

    testWidgets('thẻ AI chưa tải được lần nào thì báo lỗi, rồi tự thử lại', (
      t,
    ) async {
      historyCode = 500;
      final p = await pump(t, card);
      expect(find.text('Không tải được khuyến nghị gần nhất.'), findsOneWidget);
      historyCode = 200;
      history = [rec('Đã có mạng')];
      await t.pump(const Duration(seconds: 30));
      await settle(t);
      expect(find.text('Đã có mạng'), findsOneWidget);
      await close(t, p);
    });
  });
}
