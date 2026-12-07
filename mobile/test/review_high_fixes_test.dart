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
import 'package:smartfarm_mobile/features/crops/crop_detail_screen.dart';
import 'package:smartfarm_mobile/features/devices/technician_devices_screen.dart';
import 'package:smartfarm_mobile/features/zones/widgets/actuator_feedback.dart';

/// Lệnh rơ-le đúng chiều đã xác nhận; không có nút lưu giả hay số đo tự tính.
http.Response _json(Object body, [int code = 200]) => http.Response.bytes(
  utf8.encode(jsonEncode(body)),
  code,
  headers: {'content-type': 'application/json; charset=utf-8'},
);

final _calls = <http.Request>[];

Future<http.Response> _route(http.Request r) async {
  _calls.add(r);
  final p = r.url.path;
  if (p.endsWith('/command')) return _json({'status': 'Pending'}, 202);
  if (p.endsWith('/spare-parts')) {
    return _json([
      {
        'id': 'p1',
        'code': 'SHT30',
        'name': 'Cảm biến SHT30',
        'category': 'Sensor',
        'quantityInStock': 3,
        'status': 'InTechnicianStock',
      },
    ]);
  }
  return _json([]);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
    await http.runWithClient(
      () => SupportApi.getServiceRequests(),
      () => MockClient(_route),
    );
  });

  setUp(() {
    _calls.clear();
    ApiService.setTokens(
      accessToken: 't',
      refreshToken: 'r',
      email: 'a@b.c',
      role: 'FarmOwner',
    );
  });

  for (final startsRunning in [true, false]) {
    final confirmed = startsRunning ? 'TurnOff' : 'TurnOn';
    testWidgets(
      'trạng thái đổi khi hộp đang mở: vẫn gửi đúng lệnh $confirmed đã xác nhận',
      (t) async {
        await t.binding.setSurfaceSize(const Size(800, 1400));
        addTearDown(() => t.binding.setSurfaceSize(null));
        final pump = ActuatorModel(
          actuatorId: 'a1',
          zoneId: 'z1',
          name: 'Bơm 1',
          actuatorType: 'PUMP',
          isRunning: startsRunning,
          relayChannel: 1,
        );
        final p = FarmProvider();
        await t.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: Builder(
                builder: (context) => TextButton(
                  onPressed: () => toggleActuatorWithFeedback(context, p, 'a1'),
                  child: const Text('mở'),
                ),
              ),
            ),
          ),
        );
        await t.pump(const Duration(seconds: 1));
        p.setActuatorsForTesting([pump]);
        await t.tap(find.text('mở'));
        await t.pumpAndSettle();
        pump.isRunning = !startsRunning; // máy chủ báo trạng thái mới
        await t.tap(find.byKey(const ValueKey('actuator-confirm')));
        await t.pump();
        await t.pump(const Duration(milliseconds: 300));
        final sent = jsonDecode(
          _calls.singleWhere((c) => c.url.path.endsWith('/command')).body,
        );
        expect(sent['action'], confirmed);
        expect(sent['durationSeconds'], startsRunning ? 1 : 900);
        await t.pumpWidget(const SizedBox());
        p.dispose();
        await t.pump(const Duration(seconds: 3));
      },
    );
  }

  testWidgets('kho KTV: không còn nút "Lưu điều chỉnh" không lưu gì', (
    t,
  ) async {
    t.view.physicalSize = const Size(900, 1800);
    t.view.devicePixelRatio = 1.0;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    final p = FarmProvider();
    await t.pumpWidget(
      ChangeNotifierProvider<FarmProvider>.value(
        value: p,
        child: const MaterialApp(home: TechnicianDevicesScreen()),
      ),
    );
    await t.pump();
    await t.tap(find.text('Kho & Xuất kho'));
    for (var i = 0; i < 8; i++) {
      await t.pump(const Duration(milliseconds: 200));
    }
    await t.tap(find.text('Quản lý'));
    await t.pumpAndSettle();
    expect(find.text('Quản lý: Cảm biến SHT30'), findsOneWidget);
    expect(find.text('Lưu điều chỉnh'), findsNothing);
    expect(find.text('Số lượng điều chỉnh:'), findsNothing);
    expect(find.textContaining('do Admin cập nhật trên web'), findsOneWidget);
    expect(find.text('Báo cáo lỗi'), findsOneWidget);
    expect(find.text('Trả về kho'), findsOneWidget);
    await t.pumpWidget(const SizedBox());
    p.dispose();
    await t.pump(const Duration(seconds: 1));
  });

  testWidgets('hồ sơ cây, tab Giai đoạn: chỉ có ngưỡng, không có số hiện tại', (
    t,
  ) async {
    await t.binding.setSurfaceSize(const Size(800, 2000));
    addTearDown(() => t.binding.setSurfaceSize(null));
    final profile = defaultCropProfileFromApi({
      'profileId': 'p1',
      'cropId': 'c1',
      'varietyId': 'v1',
      'cropName': 'Dưa lưới',
      'name': 'Tuỳ chỉnh',
      'stages': [
        {
          'stageId': 'st1',
          'name': 'Cây con',
          'stageOrder': 1,
          'durationDays': 20,
          'requirements': [],
        },
      ],
    }, null);
    final p = FarmProvider();
    await t.pumpWidget(
      ChangeNotifierProvider<FarmProvider>.value(
        value: p,
        child: MaterialApp(home: CropDetailScreen(profile: profile)),
      ),
    );
    await t.pumpAndSettle();
    await t.tap(find.widgetWithText(Tab, 'Giai đoạn'));
    await t.pumpAndSettle();
    expect(find.textContaining('TỐI THIỂU:'), findsNWidgets(3));
    expect(find.textContaining('TỐI ĐA:'), findsNWidgets(3));
    expect(find.text('Tối ưu VietGAP'), findsNothing);
    expect(find.text('Lệch ngưỡng'), findsNothing);
    // Không còn con số đứng riêng kiểu "64.0 %" như một số đo.
    expect(
      find.byWidgetPredicate(
        (w) =>
            w is Text && RegExp(r'^-?\d+\.\d (%|°C)$').hasMatch(w.data ?? ''),
      ),
      findsNothing,
    );
    await t.pumpWidget(const SizedBox());
    p.dispose();
    await t.pump(const Duration(seconds: 1));
  });
}
