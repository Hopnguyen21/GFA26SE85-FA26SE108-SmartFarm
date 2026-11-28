import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:smartfarm_mobile/core/models/models.dart';
import 'package:smartfarm_mobile/core/providers/farm_provider.dart';
import 'package:smartfarm_mobile/core/services/api_service.dart';
import 'package:smartfarm_mobile/features/farms/gis_map_screen.dart';

FieldModel _field() => FieldModel.fromJson({
  'fieldId': 'fl1',
  'farmId': 'f1',
  'name': 'Lô thử',
  'areaM2': 10607.72,
  'boundaryGeoJson': {
    'type': 'Polygon',
    'coordinates': [
      [
        [108.000, 11.000],
        [108.002, 11.000],
        [108.002, 11.002],
        [108.000, 11.002],
        [108.000, 11.000],
      ],
    ],
  },
});

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() {
    final tmp = Directory.systemTemp.createTempSync('gis_area_test').path;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/path_provider'),
          (_) async => tmp,
        );
  });

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
    ApiService.setClientForTesting(
      MockClient((_) async => http.Response('[]', 200)),
    );
    ApiService.setTokens(
      accessToken: 't',
      refreshToken: 'r',
      email: 'a@b.c',
      role: 'FarmOwner',
    );
  });

  testWidgets('diện tích Thửa đất hiện trên nhãn và trong thẻ khi chạm', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(400, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    late FarmProvider p;
    await tester.pumpWidget(
      ChangeNotifierProvider(
        create: (_) => p = FarmProvider(),
        child: const MaterialApp(home: GISMapScreen()),
      ),
    );
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 300)),
    );
    p.setStructureForTesting(fields: [_field()], zones: []);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    expect(find.text('10.608 m²'), findsOneWidget);
    expect(find.byKey(const ValueKey('gis-field-panel')), findsNothing);

    await tester.tap(find.text('10.608 m²'));
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('Diện tích thửa đất: 10.608 m²'), findsOneWidget);
    expect(find.textContaining('Chưa có Zone nào'), findsOneWidget);

    await tester.tap(find.byTooltip('Đóng'));
    await tester.pump();
    expect(find.byKey(const ValueKey('gis-field-panel')), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });
}
