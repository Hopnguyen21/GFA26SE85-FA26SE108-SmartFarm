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
import 'package:smartfarm_mobile/features/alerts/zone_alert_center_screen.dart';

http.Response _json(Object body, [int code = 200]) => http.Response.bytes(
  utf8.encode(jsonEncode(body)),
  code,
  headers: {'content-type': 'application/json; charset=utf-8'},
);

ZoneModel _zone(String id, String field) => ZoneModel(
  zoneId: id,
  farmId: 'f1',
  fieldId: field,
  name: 'Zone $id',
  currentCrop: 'Cà chua',
  currentStage: 'Ra hoa',
  areaM2: 100,
  currentSoilMoisture: 0,
  currentTemp: 0,
  currentHumidity: 0,
  currentLux: 0,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final calls = <String>[];

  setUpAll(() {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
  });
  setUp(() {
    calls.clear();
    ApiService.setClientForTesting(
      MockClient((r) async {
        final p = r.url.path;
        calls.add(p);
        if (p == '/api/v1/farms') return _json({}, 500);
        if (p.endsWith('/zones/z2/alerts')) {
          return _json([
            {
              'alertId': 'al1',
              'zoneId': 'z2',
              'parameterCode': 'SoilMoisture',
              'status': 'Open',
              'severity': 'Warning',
              'title': 'Đất khô ở Zone z2',
              'observedValue': 10,
              'minThreshold': 40,
              'maxThreshold': 80,
              'unit': '%',
              'createdAtUtc': DateTime.now().toUtc().toIso8601String(),
              'history': [],
            },
          ]);
        }
        if (p.endsWith('/ai/history')) return _json({'recommendations': []});
        if (p.endsWith('/ai/context')) {
          return _json({'zoneName': 'Zone ${p.split('/')[4]}'});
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

  /// App đang chọn z1 (lô a); z2 nằm ở lô b.
  Future<FarmProvider> pump(
    WidgetTester t,
    Widget home, {
    String? fieldFilter,
  }) async {
    final p = FarmProvider()
      ..switchRole('OWNER')
      ..setSelectedFarmIdForTesting('f1');
    await settle(t);
    p.setZonesForTesting([_zone('z1', 'a'), _zone('z2', 'b')]);
    p.selectField(fieldFilter);
    t.view.physicalSize = const Size(500, 2000);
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

  for (final filter in [null, 'a']) {
    final label = filter == null ? 'không lọc lô' : 'đang lọc lô khác';
    testWidgets('"Chẩn đoán AI" hỏi đúng Zone của cảnh báo ($label)', (
      t,
    ) async {
      final p = await pump(
        t,
        ZoneAlertCenterScreen(zone: _zone('z2', 'b')),
        fieldFilter: filter,
      );
      expect(p.currentZone.zoneId, 'z1');
      calls.clear();
      await t.ensureVisible(find.text('Chẩn đoán AI'));
      await t.tap(find.text('Chẩn đoán AI'));
      await settle(t);

      expect(find.byType(AiAssistantScreen), findsOneWidget);
      expect(p.currentZone.zoneId, 'z2');
      final ai = calls.where((c) => c.contains('/ai/')).toSet();
      expect(ai, {
        '/api/v1/zones/z2/ai/context',
        '/api/v1/zones/z2/ai/history',
      });
      await close(t, p);
    });
  }

  testWidgets('selectZoneById giữ bộ lọc lô nếu lô đó đã chứa Zone', (t) async {
    final p = await pump(t, const SizedBox(), fieldFilter: 'b');
    expect(p.selectZoneById('Z2'), isTrue);
    expect(p.selectedFieldId, 'b');
    expect(p.currentZone.zoneId, 'z2');
    await close(t, p);
  });

  testWidgets('selectZoneById với Zone không có thì giữ nguyên lựa chọn', (
    t,
  ) async {
    final p = await pump(t, const SizedBox(), fieldFilter: 'b');
    expect(p.selectZoneById('khong-co'), isFalse);
    expect(p.selectedFieldId, 'b');
    expect(p.currentZone.zoneId, 'z2');
    await close(t, p);
  });
}
