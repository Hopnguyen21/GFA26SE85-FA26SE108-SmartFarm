import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:smartfarm_mobile/core/models/models.dart';
import 'package:smartfarm_mobile/core/providers/farm_provider.dart';
import 'package:smartfarm_mobile/core/services/api_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('ActuatorModel.fromJson parses nodeCode', () {
    final withCode = ActuatorModel.fromJson({
      'actuatorId': 'a1',
      'zoneId': 'z1',
      'name': 'Bơm tưới 1',
      'actuatorType': 'PUMP',
      'status': 'OFF',
      'nodeCode': 'SIM-NODE-01',
    });
    expect(withCode.nodeCode, 'SIM-NODE-01');

    final withoutCode = ActuatorModel.fromJson({
      'actuatorId': 'a2',
      'zoneId': 'z1',
      'name': 'Quạt 1',
      'actuatorType': 'FAN',
      'status': 'OFF',
    });
    expect(withoutCode.nodeCode, '');
  });

  test('AlertApi.createRule and updateRule send triggerAfterViolations & maxActionAttempts', () async {
    ApiService.setTokens(
      accessToken: 'tok',
      refreshToken: 'ref',
      email: 'owner@smartfarm.demo',
      role: 'FarmOwner',
    );
    final bodies = <Map<String, dynamic>>[];

    await http.runWithClient(() async {
      await AlertApi.createRule(
        'z1',
        parameterCode: 'SoilMoisture',
        minThreshold: 60,
        maxThreshold: 80,
        severity: 'Warning',
        cooldownMinutes: 30,
        triggerAfterViolations: 4,
        maxActionAttempts: 5,
      );
      await AlertApi.updateRule(
        'z1',
        'r1',
        parameterCode: 'SoilMoisture',
        minThreshold: 60,
        maxThreshold: 80,
        severity: 'Critical',
        cooldownMinutes: 15,
        isActive: true,
        triggerAfterViolations: 3,
        maxActionAttempts: 6,
      );
    }, () => MockClient((req) async {
          bodies.add(Map<String, dynamic>.from(jsonDecode(req.body) as Map));
          return http.Response(
            jsonEncode({'ruleId': 'r1', 'parameterCode': 'SoilMoisture'}),
            200,
            headers: {'content-type': 'application/json'},
          );
        }));

    expect(bodies, hasLength(2));
    expect(bodies[0]['triggerAfterViolations'], 4);
    expect(bodies[0]['maxActionAttempts'], 5);
    expect(bodies[1]['triggerAfterViolations'], 3);
    expect(bodies[1]['maxActionAttempts'], 6);
  });

  test('FarmProvider.unreadBellCount deduplicates open alerts already in unread notifications', () {
    final provider = FarmProvider();
    addTearDown(provider.dispose);

    provider.alerts.addAll([
      AlertModel(
        alertId: 'alert-1',
        zoneId: 'z1',
        title: 'Cảnh báo 1',
        message: 'M1',
        severity: 'WARNING',
        time: '2026-12-03T10:00:00Z',
        isAcknowledged: false,
      ),
      AlertModel(
        alertId: 'alert-2',
        zoneId: 'z1',
        title: 'Cảnh báo 2',
        message: 'M2',
        severity: 'CRITICAL',
        time: '2026-12-03T10:05:00Z',
        isAcknowledged: false,
      ),
      AlertModel(
        alertId: 'alert-3',
        zoneId: 'z1',
        title: 'Đã xác nhận',
        message: 'M3',
        severity: 'WARNING',
        time: '2026-12-03T09:00:00Z',
        isAcknowledged: true,
      ),
    ]);
    provider.notifications.addAll([
      AppNotificationModel(
        notificationId: 'n1',
        title: 'Cảnh báo 1',
        message: 'M1',
        type: 'Alert',
        severity: 'Warning',
        referenceId: 'alert-1',
        isRead: false,
        createdAt: '2026-12-03T10:00:00Z',
      ),
    ]);

    // n1 (unread, covers alert-1) + alert-2 (open, no unread notif) = 2 (no double count!)
    expect(provider.unreadBellCount, 2);
  });
}
