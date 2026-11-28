import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:latlong2/latlong.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:smartfarm_mobile/core/models/models.dart';
import 'package:smartfarm_mobile/core/providers/farm_provider.dart';
import 'package:smartfarm_mobile/core/services/api_service.dart';
import 'package:smartfarm_mobile/core/widgets/mini_gis_map_picker.dart';

/// Hình chữ nhật: s/n = vĩ độ, w/e = kinh độ (đơn vị 0,001° quanh Đà Lạt).
List<LatLng> _rect(double w, double s, double e, double n) => [
  LatLng(11.9400 + n / 1000, 108.4500 + w / 1000),
  LatLng(11.9400 + n / 1000, 108.4500 + e / 1000),
  LatLng(11.9400 + s / 1000, 108.4500 + e / 1000),
  LatLng(11.9400 + s / 1000, 108.4500 + w / 1000),
];

final _existing = _rect(0, 0, 2, 1);
List<Map<String, dynamic>> get _others => [
  {'name': 'Lô A', 'polygon': _existing},
];

String? _check(List<LatLng> pts) => MiniGISMapPicker.validateBoundary(
  pts,
  existingPolygons: _others,
  level: 'FIELD',
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() {
    final tmp = Directory.systemTemp.createTempSync('gis_overlap_test').path;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/path_provider'),
          (_) async => tmp,
        );
  });

  group('Thửa đất không được chồng nhau', () {
    test('chồng một phần, nằm trong, bao trùm, trùng khít: đều bị chặn', () {
      for (final (name, pts) in [
        ('chồng một phần', _rect(1, 0.5, 3, 2)),
        ('nằm trong', _rect(0.5, 0.2, 1.5, 0.8)),
        ('bao trùm', _rect(-1, -1, 3, 2)),
        ('trùng khít', _rect(0, 0, 2, 1)),
        ('lệch ngang, chung hai đường biên', _rect(1, 0, 3, 1)),
        ('cắt chữ thập', _rect(0.8, -1, 1.2, 2)),
      ]) {
        expect(_check(pts), contains('chồng đè lên "Lô A"'), reason: name);
      }
    });

    test('tách rời hoặc chỉ giáp ranh thì được', () {
      for (final (name, pts) in [
        ('tách rời', _rect(3, 0, 5, 1)),
        ('chung cạnh phải', _rect(2, 0, 4, 1)),
        ('chung một phần cạnh trên', _rect(0.5, 1, 1.5, 2)),
        ('chạm một góc', _rect(2, 1, 3, 2)),
      ]) {
        expect(_check(pts), isNull, reason: name);
      }
    });

    testWidgets('bản đồ cấp FIELD: vẽ đè thì báo đỏ kèm tên thửa bị đè', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: MiniGISMapPicker(
              initialCenter: const LatLng(11.9405, 108.4510),
              initialPolygon: _rect(1, 0.5, 3, 2),
              existingPolygons: _others,
              level: 'FIELD',
              autoResolveOnInit: false,
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.textContaining('chồng đè lên "Lô A"'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 1));
    });

    testWidgets('ô mặc định của thửa mới né các thửa đã có', (tester) async {
      List<LatLng>? emitted;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: MiniGISMapPicker(
              // Tâm trang trại nằm ngay giữa thửa đã có.
              initialCenter: const LatLng(11.9405, 108.4510),
              existingPolygons: _others,
              level: 'FIELD',
              autoResolveOnInit: false,
              emitInitialPolygon: true,
              onPolygonChanged: (p) => emitted = List.of(p),
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 500));
      expect(emitted, isNotNull);
      expect(_check(emitted!), isNull);
      expect(find.textContaining('chồng đè lên'), findsNothing);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 1));
    });

    test('provider.addField từ chối thửa đè và không gọi API tạo', () async {
      SharedPreferences.setMockInitialValues({});
      FlutterSecureStorage.setMockInitialValues({});
      final posts = <String>[];
      ApiService.setClientForTesting(
        MockClient((req) async {
          if (req.method == 'POST') posts.add(req.url.path);
          return http.Response('[]', 200);
        }),
      );
      ApiService.setTokens(
        accessToken: 't',
        refreshToken: 'r',
        email: 'a@b.c',
        role: 'FarmOwner',
      );
      final p = FarmProvider();
      await Future<void>.delayed(const Duration(milliseconds: 300));
      p.setStructureForTesting(
        fields: [
          FieldModel.fromJson({
            'fieldId': 'fl1',
            'farmId': 'f1',
            'name': 'Lô A',
            'areaM2': 100,
            'boundaryGeoJson': {
              'type': 'Polygon',
              'coordinates': [
                [
                  for (final v in [..._existing, _existing.first])
                    [v.longitude, v.latitude],
                ],
              ],
            },
          }),
        ],
        zones: [],
      );
      final error = await p.addField(
        farmId: 'f1',
        name: 'Lô B',
        description: '',
        areaM2: 100,
        polygon: _rect(1, 0.5, 3, 2),
      );
      expect(error, contains('chồng đè lên "Lô A"'));
      expect(posts.where((x) => x.endsWith('/fields')), isEmpty);
      p.dispose();
    });
  });
}
