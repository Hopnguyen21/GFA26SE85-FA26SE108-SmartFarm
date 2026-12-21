import 'package:flutter_test/flutter_test.dart';
import 'package:smartfarm_mobile/core/models/models.dart';
import 'package:smartfarm_mobile/features/zones/actuator_labels.dart';
import 'package:smartfarm_mobile/features/zones/zone_irrigation_logic.dart';

ActuatorModel _act({
  required String id,
  required String type,
  required String status,
  String name = 'Máy bơm #1',
}) => ActuatorModel.fromJson({
  'actuatorId': id,
  'deviceId': 'dev-$id',
  'zoneId': 'z1',
  'name': name,
  'actuatorType': type,
  'status': status,
  'relayChannel': 1,
});

void main() {
  group('Lọc thiết bị Decommissioned khỏi danh sách Actuator & đếm Node', () {
    test('irrigationActuators loại bỏ thiết bị Decommissioned sau Hot-Swap', () {
      final list = [
        _act(id: 'old-pump', type: 'PUMP', status: 'Decommissioned'),
        _act(id: 'old-valve', type: 'VALVE', status: 'DECOMMISSIONED'),
        _act(id: 'new-pump', type: 'PUMP', status: 'OFF'),
        _act(id: 'new-valve', type: 'VALVE', status: 'ON'),
        _act(id: 'fan-1', type: 'FAN', status: 'OFF'),
      ];

      final res = irrigationActuators(list);
      expect(res.map((a) => a.actuatorId).toList(), ['new-pump', 'new-valve']);
    });

    test(
      'syncableIrrigationActuators chỉ giữ máy bơm chưa Decommissioned',
      () {
        final list = [
          _act(id: 'old-pump', type: 'PUMP', status: 'DECOMMISSIONED'),
          _act(id: 'new-pump', type: 'PUMP', status: 'OFF'),
          _act(id: 'valve-1', type: 'VALVE', status: 'OFF'),
        ];

        final res = syncableIrrigationActuators(list);
        expect(res.map((a) => a.actuatorId).toList(), ['new-pump']);
      },
    );

    test('countZoneNodes bỏ qua các node Decommissioned khi thống kê Zone', () {
      final nodes = [
        {
          'deviceId': 'd1',
          'deviceType': 'SensorNode',
          'hardwareAddress': 'SIM-NODE-01',
          'status': 'Online',
        },
        {
          'deviceId': 'd2',
          'deviceType': 'ActuatorNode',
          'hardwareAddress': 'ACT-OLD-01',
          'status': 'Decommissioned',
        },
        {
          'deviceId': 'd3',
          'deviceType': 'ActuatorNode',
          'hardwareAddress': 'SIM-ACT-NEW-01',
          'status': 'Online',
        },
      ];

      final c = countZoneNodes(nodes);
      expect(c.total, 2);
      expect(c.sensors, 1);
      expect(c.actuators, 1);
      expect(c.simulated, 2);
      expect(c.online, 2);
    });
  });
}
