import 'package:flutter_test/flutter_test.dart';
import 'package:smartfarm_mobile/core/models/models.dart';

void main() {
  final json = {
    'id': 't1',
    'zoneId': 'z1',
    'title': 'Tưới',
    'status': 'CompletedPendingReview',
    'dueAtUtc': '2026-11-05T10:00:00Z',
    'assignments': [
      {
        'farmerId': 'f1',
        'farmerName': 'An',
        'status': 'CompletedPendingReview',
        'progressPercent': 100,
        'result': 'Xong',
      },
      {
        'farmerId': 'f2',
        'farmerName': 'Bình',
        'status': 'Pending',
        'progressPercent': 0,
      },
    ],
  };

  test('task reads backend status and every assignment', () {
    final task = TaskModel.fromJson(json);
    expect(task.status, 'CompletedPendingReview');
    expect(task.isCompleted, isTrue);
    expect(task.zoneId, 'z1');
    expect(task.assignments.length, 2);
    expect(task.assignedFarmerName, 'An, Bình');
    expect(task.dueDate, contains('2026'));
    expect(task.dueDate, isNot(contains('T10')));
  });

  test(
    'pending task is not completed and missing due date is not invented',
    () {
      final task = TaskModel.fromJson({
        'id': 't2',
        'title': 'X',
        'status': 'Pending',
      });
      expect(task.isCompleted, isFalse);
      expect(task.dueDate, 'Chưa đặt hạn');
    },
  );

  test('farmer keeps zone access from the API', () {
    final farmer = FarmerModel.fromJson({
      'userId': 'f1',
      'fullName': 'An',
      'role': 'Farmer',
      'farmId': 'farm1',
      'zoneAccess': [
        {'zoneId': 'z1', 'canControl': true},
      ],
    });
    expect(farmer.farmId, 'farm1');
    expect(farmer.zoneAccess.single.zoneId, 'z1');
    expect(farmer.zoneAccess.single.canControl, isTrue);
  });

  test('inventory item maps the API fields', () {
    final item = MaterialInventoryModel.fromJson({
      'id': 'i1',
      'farmId': 'farm1',
      'name': 'NPK',
      'materialType': 'Fertilizer',
      'unit': 'kg',
      'quantityOnHand': 5,
      'lowStockThreshold': 10,
      'isLowStock': true,
    });
    expect(item.category, 'FERTILIZER');
    expect(item.quantity, 5);
    expect(item.isLowStock, isTrue);
  });

  test('auto rule shows readable values and keeps raw data for updates', () {
    final json = {
      'ruleId': 'r1',
      'zoneId': 'z1',
      'name': 'Tưới',
      'parameterCode': 'SoilMoisture',
      'operator': 'LessThan',
      'threshold': 40,
      'actuatorId': 'a1',
      'action': 'TurnOn',
      'durationSeconds': 600,
      'isActive': true,
    };
    final rule = AutomationRuleModel.fromJson(json, actuatorName: 'Bơm');
    expect(rule.operator, '<');
    expect(rule.parameterCode, 'Độ ẩm đất');
    expect(rule.actionDurationMinutes, 10);
    expect(rule.actuatorName, 'Bơm');
    expect(rule.raw, json);
  });

  group('formatTaskRequirements & task parsing', () {
    test('suppresses raw technical dump and duplicate description', () {
      const rawDump =
          '[{id: 0000076a-3456-7890-abcd-ef1234567890, requestId: 0000076a-3456-7890-abcd-ef1234567890, '
          'serviceRequestId: 0000076a-3456-7890-abcd-ef1234567890, taskId: 0000076a-3456-7890-abcd-ef1234567890, '
          'notes: Kiểm tra định kỳ, message: Kiểm tra định kỳ, description: Kiểm tra định kỳ}]';

      // Khi description là "Kiểm tra định kỳ" và raw dump chỉ lặp lại cùng nội dung + tech IDs -> trả về null để ẩn
      final res = formatTaskRequirements(rawDump, description: 'Kiểm tra định kỳ');
      expect(res, isNull);

      // Khi parse vào TaskModel.fromJson
      final task = TaskModel.fromJson({
        'id': 't-dump',
        'title': 'Nhà màng 01',
        'zoneName': 'Nhà màng 01',
        'description': 'Kiểm tra định kỳ',
        'requirements': rawDump,
      });
      expect(task.requirements, isNull);

      // Trường hợp dump mock dữ liệu chứa lặp lại tên farm/zone trong itemName
      const mockEchoDump =
          '[{id: 0000076a-3456-7890-abcd-ef1234567890, requestId: 0000076a-3456-7890-abcd-ef1234567890, '
          'farmName: Nhà màng 01, itemName: Nhà màng 01, description: Kiểm tra định kỳ, notes: Kiểm tra định kỳ}]';
      expect(formatTaskRequirements(mockEchoDump, description: 'Kiểm tra định kỳ'), isNull);

      // Trường hợp chuỗi dump kỹ thuật khổng lồ như trong Ảnh 1 của người dùng
      const fullTechnicalDumpFromUserImage =
          '[{id: 0000076a-3456-7890-abcd-ef1234567890, requestId: 0000076a-3456-7890-abcd-ef1234567890, '
          'serviceRequestId: 0000076a-3456-7890-abcd-ef1234567890, taskId: 0000076a-3456-7890-abcd-ef1234567890, '
          'deploymentRequestId: 0000076a-3456-7890-abcd-ef1234567890, deviceId: 0000076a-3456-7890-abcd-ef1234567890, '
          'gatewayId: 0000076a-3456-7890-abcd-ef1234567890, actuatorId: 0000076a-3456-7890-abcd-ef1234567890, '
          'alertId: 0000076a-3456-7890-abcd-ef1234567890, billId: 0000076a-3456-7890-abcd-ef1234567890, '
          'contractId: 0000076a-3456-7890-abcd-ef1234567890, zoneContractId: 0000076a-3456-7890-abcd-ef1234567890, '
          'documentId: 0000076a-3456-7890-abcd-ef1234567890, reportId: 0000076a-3456-7890-abcd-ef1234567890, '
          'inventoryId: 0000076a-3456-7890-abcd-ef1234567890, itemId: 0000076a-3456-7890-abcd-ef1234567890, '
          'seasonId: 0000076a-3456-7890-abcd-ef1234567890, plantingSeasonId: 0000076a-3456-7890-abcd-ef1234567890, '
          'profileId: 0000076a-3456-7890-abcd-ef1234567890, growthProfileId: 0000076a-3456-7890-abcd-ef1234567890, '
          'cropId: 0000076a-3456-7890-abcd-ef1234567890, userId: 0000076a-3456-7890-abcd-ef1234567890, '
          'farmerId: 0000076a-3456-7890-abcd-ef1234567890, invitationId: 0000076a-3456-7890-abcd-ef1234567890, '
          'notificationId: 0000076a-3456-7890-abcd-ef1234567890, commandId: 0000076a-3456-7890-abcd-ef1234567890, '
          'ruleId: 0000076a-3456-7890-abcd-ef1234567890, scheduleId: 0000076a-3456-7890-abcd-ef1234567890, '
          'stageId: 0000076a-3456-7890-abcd-ef1234567890, nodeId: 0000076a-3456-7890-abcd-ef1234567890, '
          'packageId: 0000076a-3456-7890-abcd-ef1234567890, orderId: 0000076a-3456-7890-abcd-ef1234567890, '
          'sessionId: 0000076a-3456-7890-abcd-ef1234567890, technicianId: 0000076a-3456-7890-abcd-ef1234567890, '
          'zoneId: z1, farmId: f1, fieldId: fl1, name: Nhà màng 01, title: Nhà màng 01, farmName: Nhà màng 01, '
          'fieldName: Nhà màng 01, cropName: Dưa lưới, profileName: Nhà màng 01, itemName: Nhà màng 01, '
          'packageName: Nhà màng 01, description: Kiểm tra định kỳ, notes: Kiểm tra định kỳ, message: Kiểm tra định kỳ, '
          'reason: Kiểm tra định kỳ, contractTerms: Kiểm tra định kỳ, address: Kiểm tra định kỳ, locationText: Kiểm tra}]';
      expect(formatTaskRequirements(fullTechnicalDumpFromUserImage, description: 'Kiểm tra định kỳ'), isNull);
    });

    test('formats valid structured material requirements cleanly', () {
      final reqList = [
        {'itemName': 'NPK 16-16-8', 'quantity': 5, 'unit': 'kg'},
        {'itemName': 'Vôi bột', 'quantity': 2, 'unit': 'bao', 'notes': 'Rải đều gốc'},
      ];
      final res = formatTaskRequirements(reqList, description: 'Bón thúc đợt 1');
      expect(res, contains('• NPK 16-16-8: 5 kg'));
      expect(res, contains('• Vôi bột: 2 bao (Rải đều gốc)'));
    });

    test('retains valid human note when not duplicate', () {
      const note = 'Kiểm tra kỹ áp suất hệ thống nhỏ giọt';
      final res = formatTaskRequirements(note, description: 'Kiểm tra định kỳ');
      expect(res, 'Kiểm tra kỹ áp suất hệ thống nhỏ giọt');
    });
  });
}
