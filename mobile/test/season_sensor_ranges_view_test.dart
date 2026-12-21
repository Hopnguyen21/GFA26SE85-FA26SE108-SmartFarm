import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:smartfarm_mobile/core/services/api_service.dart';
import 'package:smartfarm_mobile/features/zones/widgets/season_sensor_ranges_view.dart';

http.Response _json(Object body, [int code = 200]) => http.Response.bytes(
  utf8.encode(jsonEncode(body)),
  code,
  headers: {'content-type': 'application/json; charset=utf-8'},
);

void main() {
  late Future<http.Response> Function(http.Request) handler;
  final calls = <http.Request>[];

  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    FlutterSecureStorage.setMockInitialValues({});
    SharedPreferences.setMockInitialValues({});
    handler = (_) async => _json([]);
    await http.runWithClient(
      () => CropApi.getPlantingSeasons(zoneId: 'init'),
      () => MockClient((r) {
        calls.add(r);
        return handler(r);
      }),
    );
  });

  setUp(() {
    calls.clear();
    SharedPreferences.setMockInitialValues({});
    ApiService.setTokens(
      accessToken: 't',
      refreshToken: 'r',
      email: 'a@b.c',
      role: 'FarmOwner',
    );
    handler = (_) async => _json([]);
  });

  testWidgets(
    'parses real backend TelemetryHistoryPoint fields (bucketStartUtc/average/minimum/maximum) and renders without clamp crash',
    (tester) async {
      handler = (r) async {
        if (r.url.path == '/api/v1/planting-seasons') {
          return _json([
            {
              'seasonId': 's1',
              'zoneId': 'z1',
              'status': 'InProgress',
              'startDate': '2026-12-01',
              'activatedAtUtc': '2026-12-01T00:00:00Z',
            },
          ]);
        }
        if (r.url.path == '/api/v1/zones/z1/telemetry/history') {
          final param = r.url.queryParameters['parameterCode'];
          if (param == 'Temperature') {
            return _json({
              'zoneId': 'z1',
              'parameterCode': 'Temperature',
              'interval': '1d',
              'data': [
                {
                  'bucketStartUtc': '2026-12-18T00:00:00Z',
                  'average': 28.5,
                  'minimum': 22.0,
                  'maximum': 34.0,
                  'count': 120,
                },
                {
                  // Edge case: min == max == domainMax (previously threw ArgumentError in clamp)
                  'bucketStartUtc': '2026-12-19T00:00:00Z',
                  'average': 34.0,
                  'minimum': 34.0,
                  'maximum': 34.0,
                  'count': 10,
                },
              ],
            });
          }
          return _json({'zoneId': 'z1', 'parameterCode': param, 'interval': '1d', 'data': []});
        }
        return _json([]);
      };

      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: SeasonSensorRangesView(zoneId: 'z1', seasonId: 's1'),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.text('BIỂU ĐỒ DIỄN BIẾN THEO THỜI GIAN'), findsOneWidget);
      expect(find.text('Nhiệt độ'), findsWidgets);
      expect(find.text('Thấp nhất'), findsOneWidget);
      expect(find.text('Trung bình vụ'), findsOneWidget);
      expect(find.text('Cao nhất'), findsOneWidget);
    },
  );

  testWidgets('Planned season shows not-started message without calling telemetry/history', (
    tester,
  ) async {
    handler = (r) async {
      if (r.url.path == '/api/v1/planting-seasons') {
        return _json([
          {
            'seasonId': 's-plan',
            'zoneId': 'z1',
            'status': 'Planned',
            'startDate': '2026-12-25',
          },
        ]);
      }
      return _json([]);
    };

    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: SeasonSensorRangesView(zoneId: 'z1', seasonId: 's-plan'),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Mùa vụ chưa bắt đầu'), findsOneWidget);
    expect(
      calls.any((c) => c.url.path.contains('/telemetry/history')),
      isFalse,
    );
  });

  testWidgets('shows error state with retry when all telemetry history calls fail', (
    tester,
  ) async {
    handler = (r) async {
      if (r.url.path == '/api/v1/planting-seasons') {
        return _json([
          {
            'seasonId': 's1',
            'zoneId': 'z1',
            'status': 'InProgress',
            'startDate': '2026-12-01',
          },
        ]);
      }
      return _json({'detail': 'Máy chủ quá tải'}, 500);
    };

    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: SeasonSensorRangesView(zoneId: 'z1', seasonId: 's1'),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Thử lại'), findsOneWidget);
  });
}
