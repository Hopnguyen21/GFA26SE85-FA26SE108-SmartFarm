import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:smartfarm_mobile/core/models/models.dart';
import 'package:smartfarm_mobile/core/services/api_service.dart';
import 'package:smartfarm_mobile/features/irrigation/season_irrigation_history_sheet.dart';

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
    ApiService.setTokens(
      accessToken: 'tok',
      refreshToken: 'ref',
      email: 'owner@smartfarm.vn',
      role: 'FarmOwner',
    );
  });

  test('SeasonIrrigationRunModel phân biệt trạng thái và tính thời lượng thực', () {
    final stopped = SeasonIrrigationRunModel.fromJson({
      'commandId': 'c1',
      'actuatorId': 'a1',
      'actuatorType': 'IrrigationPump',
      'relayChannel': 1,
      'triggerSource': 'Schedule',
      'scheduledAtUtc': '2026-12-10T00:30:00Z',
      'queuedAtUtc': '2026-12-10T00:30:01Z',
      'confirmedStartedAtUtc': '2026-12-10T00:30:03Z',
      'confirmedStoppedAtUtc': '2026-12-10T00:35:05Z',
      'durationSeconds': 300,
      'status': 'Acknowledged',
    });
    expect(stopped.statusLabel, 'Đã xác nhận dừng');
    expect(stopped.sourceLabel, 'Theo lịch');
    expect(stopped.deviceLabel, 'Bơm tưới');
    expect(stopped.actualDurationSeconds, 302);

    final skipped = SeasonIrrigationRunModel.fromJson({
      'commandId': 'c2',
      'actuatorId': 'a1',
      'actuatorType': 'IrrigationPump',
      'relayChannel': 1,
      'triggerSource': 'Schedule',
      'scheduledAtUtc': '2026-12-10T05:00:00Z',
      'queuedAtUtc': '2026-12-10T05:00:00Z',
      'durationSeconds': 300,
      'status': 'Cancelled',
      'errorCode': 'SCHEDULE_SKIPPED',
      'errorMessage': 'Dự báo mưa 85%, vượt ngưỡng 70%.',
    });
    expect(skipped.statusLabel, 'Bỏ qua');
    expect(skipped.actualDurationSeconds, isNull);

    final missed = SeasonIrrigationRunModel.fromJson({
      'commandId': 'c3',
      'actuatorId': 'a1',
      'actuatorType': 'IrrigationPump',
      'relayChannel': 1,
      'triggerSource': 'Schedule',
      'durationSeconds': 300,
      'status': 'Cancelled',
      'errorCode': 'SCHEDULE_MISSED',
    });
    expect(missed.statusLabel, 'Bỏ lỡ');
  });

  testWidgets(
    'SeasonIrrigationHistorySheet hiển thị đủ lượt tưới, lọc 30 ngày và không tràn ở 320px',
    (tester) async {
      tester.view.physicalSize = const Size(320, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final calls = <Uri>[];
      final client = MockClient((req) async {
        calls.add(req.url);
        if (req.url.path ==
            '/api/v1/zones/z1/planting-seasons/s1/irrigation-history') {
          return _json({
            'plantingSeasonId': 's1',
            'timeZone': 'Asia/Ho_Chi_Minh',
            'runs': [
              {
                'commandId': 'cmd-1',
                'actuatorId': 'act-1',
                'actuatorType': 'IrrigationPump',
                'relayChannel': 1,
                'triggerSource': 'Schedule',
                'scheduledAtUtc': '2026-12-10T00:30:00Z',
                'queuedAtUtc': '2026-12-10T00:30:01Z',
                'confirmedStartedAtUtc': '2026-12-10T00:30:03Z',
                'confirmedStoppedAtUtc': '2026-12-10T00:35:03Z',
                'durationSeconds': 300,
                'status': 'Acknowledged',
              },
              {
                'commandId': 'cmd-2',
                'actuatorId': 'act-1',
                'actuatorType': 'IrrigationPump',
                'relayChannel': 1,
                'triggerSource': 'Schedule',
                'scheduledAtUtc': '2026-12-09T05:00:00Z',
                'queuedAtUtc': '2026-12-09T05:00:01Z',
                'durationSeconds': 180,
                'status': 'Cancelled',
                'errorCode': 'SCHEDULE_SKIPPED',
                'errorMessage': 'Hoãn tưới do mưa 90%.',
              },
            ],
          });
        }
        return http.Response('', 404);
      });
      await http.runWithClient(() async {
        ApiService.setClientForTesting(client);
        addTearDown(ApiService.resetClientForTesting);

        await tester.pumpWidget(
          MaterialApp(
            home: Builder(
              builder: (context) => MediaQuery(
                data: MediaQuery.of(context).copyWith(
                  textScaler: const TextScaler.linear(1.3),
                ),
                child: const Scaffold(
                  body: SeasonIrrigationHistorySheet(
                    zoneId: 'z1',
                    zoneName: 'Khu trồng cải xanh',
                    seasonId: 's1',
                    seasonName: 'Vụ Cải Ngọt Đông Xuân',
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(
          find.textContaining('Lịch sử tưới · Vụ Cải Ngọt Đông Xuân'),
          findsOneWidget,
        );
        expect(calls.length, 1);
        expect(find.text('Đã xác nhận dừng'), findsOneWidget);
        expect(find.text('5 phút'), findsNWidgets(2));

        await tester.scrollUntilVisible(
          find.text('Hoãn tưới do mưa 90%.'),
          250,
          scrollable: find.descendant(
            of: find.byType(ListView),
            matching: find.byType(Scrollable),
          ),
        );
        expect(find.text('Bỏ qua'), findsOneWidget);
        expect(find.text('Hoãn tưới do mưa 90%.'), findsOneWidget);
        expect(tester.takeException(), isNull);

        await tester.tap(find.text('30 ngày qua'));
        await tester.pumpAndSettle();
        expect(calls.length, 2);
        expect(tester.takeException(), isNull);
      }, () => client);
    },
  );
}
