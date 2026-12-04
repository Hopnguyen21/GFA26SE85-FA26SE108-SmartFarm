import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:smartfarm_mobile/core/models/models.dart';
import 'package:smartfarm_mobile/core/providers/farm_provider.dart';
import 'package:smartfarm_mobile/core/services/api_service.dart';
import 'package:smartfarm_mobile/features/zones/widgets/actuator_feedback.dart';

http.Response _json(Object body, [int status = 200]) => http.Response(
  jsonEncode(body),
  status,
  headers: {'content-type': 'application/json; charset=utf-8'},
);

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    ApiService.setClientForTesting(MockClient((_) async => _json([])));
    ApiService.setTokens(
      accessToken: 'token',
      refreshToken: 'refresh',
      email: 'owner@smartfarm.demo',
      role: 'FarmOwner',
    );
  });

  tearDown(() {
    ApiService.setClientForTesting(null);
  });

  test('friendlyActuatorCommandError và isAutomatedConflictError hoạt động đúng', () {
    const rawAutomated =
        'An automated command is active; set overrideActiveSchedules to request safe preemption.';
    expect(isAutomatedConflictError(rawAutomated), isTrue);
    final viAutomated = friendlyActuatorCommandError(rawAutomated);
    expect(viAutomated, contains('Đang có lệnh tự động'));
    expect(isAutomatedConflictError(viAutomated), isTrue);

    const rawManual = 'A manual command is already active in this Zone.';
    expect(isAutomatedConflictError(rawManual), isFalse);
    expect(
      friendlyActuatorCommandError(rawManual),
      contains('Đang có một lệnh thủ công'),
    );
  });

  test('AutomationRuleModel.fromJson đọc và clamp priority 1..100', () {
    final r1 = AutomationRuleModel.fromJson({
      'ruleId': 'r-1',
      'name': 'Luật 1',
      'priority': 5,
      'durationSeconds': 300,
      'isActive': true,
    });
    expect(r1.priority, 5);

    final rDefault = AutomationRuleModel.fromJson({'ruleId': 'r-2'});
    expect(rDefault.priority, 1);

    final rClamped = AutomationRuleModel.fromJson({
      'ruleId': 'r-3',
      'priority': 250,
    });
    expect(rClamped.priority, 100);
  });

  testWidgets(
    'toggleActuatorWithFeedback hỏi xác nhận ghi đè và gửi overrideActiveSchedules: true',
    (t) async {
      final postedBodies = <Map<String, dynamic>>[];
      ApiService.setClientForTesting(
        MockClient((r) async {
          if (r.method == 'POST' && r.url.path.endsWith('/command')) {
            final body = jsonDecode(r.body) as Map<String, dynamic>;
            postedBodies.add(body);
            if (body['overrideActiveSchedules'] != true) {
              return _json({
                'detail':
                    'An automated command is active; set overrideActiveSchedules to request safe preemption.',
              }, 409);
            }
            return _json({
              'commandId': 'cmd-override-1',
              'status': 'Pending',
            }, 202);
          }
          return _json([]);
        }),
      );

      final p = FarmProvider();
      await t.pump(const Duration(milliseconds: 100));
      p
        ..setSelectedFarmIdForTesting('f-1')
        ..setZonesForTesting([
          ZoneModel.fromJson(
            {'zoneId': 'z-1', 'name': 'Zone 1'},
            farmId: 'f-1',
            fieldId: 'fl-1',
          ),
        ])
        ..setActuatorsForTesting([
          ActuatorModel(
            actuatorId: 'act-1',
            zoneId: 'z-1',
            name: 'Máy bơm tưới #1',
            actuatorType: 'PUMP',
            isRunning: false,
          ),
        ], apiConnected: true);

      await t.pumpWidget(
        ChangeNotifierProvider<FarmProvider>.value(
          value: p,
          child: MaterialApp(
            home: Scaffold(
              body: Builder(
                builder: (ctx) => ElevatedButton(
                  onPressed: () => toggleActuatorWithFeedback(
                    ctx,
                    p,
                    'act-1',
                    confirm: false,
                    durationMinutes: 10,
                  ),
                  child: const Text('Bật bơm'),
                ),
              ),
            ),
          ),
        ),
      );
      await t.pumpAndSettle();

      await t.tap(find.text('Bật bơm'));
      await t.pumpAndSettle();

      // Lần 1 gửi overrideActiveSchedules = false -> 409 -> hiện hộp thoại xác nhận ghi đè
      expect(postedBodies.length, 1);
      expect(postedBodies.first['overrideActiveSchedules'], isFalse);
      expect(find.text('Đang có lệnh tự động chạy'), findsOneWidget);

      // Xác nhận ghi đè -> lần 2 gửi overrideActiveSchedules = true
      await t.tap(find.text('Dừng tự động & Bật thủ công'));
      await t.pumpAndSettle();

      expect(postedBodies.length, 2);
      expect(postedBodies.last['overrideActiveSchedules'], isTrue);
      expect(postedBodies.last['action'], 'TurnOn');

      await t.pumpWidget(const SizedBox());
      await t.pump(const Duration(seconds: 60));
      p.dispose();
    },
  );
}
