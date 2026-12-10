// ignore_for_file: invalid_use_of_visible_for_testing_member

import 'dart:io';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:smartfarm_mobile/core/providers/farm_provider.dart';
import 'package:smartfarm_mobile/core/services/api_service.dart';
import 'package:smartfarm_mobile/core/widgets/mini_gis_map_picker.dart';

Future<void> _loginDemo(String email) async {
  SharedPreferences.setMockInitialValues({});
  FlutterSecureStorage.setMockInitialValues({});
  ApiService.baseUrl = 'http://localhost:5144';
  ApiService.setTokens();
  final response = await ApiService.login(email, 'Demo@12345');
  expect(
    ApiService.isAuthenticated,
    isTrue,
    reason: 'Đăng nhập local thất bại: ${response?['error'] ?? 'thiếu phiên'}.',
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  HttpOverrides.global = null;

  test('Owner đọc lịch sử và bối cảnh AI đúng Zone qua API local', () async {
    await _loginDemo('owner@smartfarm.demo');
    final provider = FarmProvider()..switchRole('OWNER');
    addTearDown(provider.dispose);
    await provider.fetchFromApi();
    final zones = provider.allZones;
    expect(zones, isNotEmpty);
    var chatCount = 0;
    var turnCount = 0;
    var inspectedContext = false;
    for (final zone in zones) {
      final conversations = await AiApi.listConversations(zone.zoneId);
      chatCount += conversations.length;
      for (final chat in conversations) {
        expect(chat['zoneId'], zone.zoneId);
        expect(chat['id'], isA<String>().having((id) => id, 'id', isNotEmpty));
      }
      if (conversations.isNotEmpty) {
        final recent = conversations.first['id'] as String;
        final turns = await AiApi.getConversationMessages(zone.zoneId, recent);
        turnCount += turns.length;
        for (final turn in turns) {
          expect(turn['question'], isA<String>());
        }
      }
      if (!inspectedContext) {
        final context = await AiApi.getAiContext(zone.zoneId);
        expect(context, isNotNull);
        expect(context!['zoneId'], zone.zoneId);
        final readings = (context['telemetry'] as List).cast<Map>();
        for (final reading in readings) {
          expect(reading['value'], isA<num>());
          expect(reading['isFresh'], isA<bool>());
        }
        if (readings.isNotEmpty) {
          final history = await AiApi.getAiHistory(zone.zoneId);
          // ignore: avoid_print
          print(
            'AI Zone có ${history.length} mục lịch sử, ${readings.length} chỉ số',
          );
          inspectedContext = true;
        }
      }
    }
    // ignore: avoid_print
    print(
      'Lịch sử AI: ${zones.length} Zone, $chatCount hội thoại, $turnCount lượt đọc theo hội thoại; có số đo: $inspectedContext',
    );
  }, timeout: const Timeout(Duration(seconds: 75)));

  test('Owner và Farmer đọc công việc từ trang trại local', () async {
    for (final (role, email) in [
      ('OWNER', 'owner@smartfarm.demo'),
      ('FARMER', 'farmer@smartfarm.demo'),
    ]) {
      await _loginDemo(email);
      final provider = FarmProvider()..switchRole(role);
      try {
        await provider.fetchFromApi();
        expect(provider.farms, isNotEmpty);
        var total = 0;
        for (final farm in provider.farms) {
          final tasks = await TaskApi.getTasks(farm.farmId);
          total += tasks.length;
          for (final task in tasks) {
            expect(task.taskId, isNotEmpty);
            expect(task.zoneId, isNotEmpty);
            if (role == 'FARMER') expect(task.assignments, hasLength(1));
          }
        }
        // ignore: avoid_print
        print('$role: ${provider.farms.length} trang trại, $total công việc');
      } finally {
        provider.dispose();
      }
    }
  });

  test(
    'Owner tải tên thửa, ranh giới Zone và vị trí node từ API local',
    () async {
      await _loginDemo('owner@smartfarm.demo');
      final provider = FarmProvider()..switchRole('OWNER');
      addTearDown(provider.dispose);
      await provider.fetchFromApi();
      final zones = provider.allZones;
      expect(zones, isNotEmpty);
      var boundaries = 0;
      var markerCount = 0;
      for (final zone in zones) {
        expect(zone.fieldName, isNotEmpty);
        expect(zone.boundaryProblem, isNull, reason: zone.name);
        if (zone.polygon != null) {
          expect(zone.polygon!.length, greaterThanOrEqualTo(3));
          boundaries++;
        }
        final locations = await FarmApi.getDeviceMapLocations(zone.zoneId);
        for (final location in locations) {
          if (location['latitude'] == null || location['longitude'] == null)
            continue;
          final marker = MapNodeMarker.fromJson(
            location,
            zoneId: zone.zoneId,
            zoneName: zone.name,
          );
          expect(marker, isNotNull);
          expect(marker!.deviceId, isNotEmpty);
          expect(marker.zoneId, zone.zoneId);
          markerCount++;
        }
      }
      // ignore: avoid_print
      print(
        'GIS Owner: ${zones.length} Zone, $boundaries ranh giới, $markerCount node có vị trí',
      );
    },
  );

  test('Owner đọc tồn kho vật tư của từng trang trại local', () async {
    await _loginDemo('owner@smartfarm.demo');
    final farms = await FarmApi.getFarms();
    expect(farms, isNotEmpty);
    var itemCount = 0;
    for (final farm in farms) {
      final items = await TaskApi.getInventory(farm.farmId);
      itemCount += items.length;
      for (final item in items) {
        expect(item.farmId, farm.farmId);
        expect(item.inventoryId, isNotEmpty);
        expect(item.materialName, isNotEmpty);
        expect(item.quantity, greaterThanOrEqualTo(0));
      }
    }
    // ignore: avoid_print
    print('Kho Owner: ${farms.length} trang trại, $itemCount vật tư');
  });

  test('Owner tải báo cáo trang trại và báo cáo vụ trồng dạng Excel', () async {
    await _loginDemo('owner@smartfarm.demo');
    final provider = FarmProvider()..switchRole('OWNER');
    addTearDown(provider.dispose);
    await provider.fetchFromApi();
    final zone = provider.allZones.firstWhere((zone) => zone.farmId.isNotEmpty);

    void checkWorkbook(List<int> bytes) {
      expect(bytes.take(4), [0x50, 0x4b, 0x03, 0x04]);
      expect(String.fromCharCodes(bytes), contains('xl/workbook.xml'));
    }

    for (final kind in [
      'overview',
      'water-usage',
      'electricity',
      'inventory',
      'tasks',
      'maintenance',
    ]) {
      expect(
        await ReportApi.getFarmReport(zone.farmId, kind),
        isNotEmpty,
        reason: kind,
      );
      checkWorkbook(
        await ReportApi.downloadFarmReportExcel(zone.farmId, kind: kind),
      );
    }
    checkWorkbook(await ReportApi.downloadFarmReportExcel(zone.farmId));
    expect(await ReportApi.getZoneSeasonSummaryReport(zone.zoneId), isNotEmpty);
    checkWorkbook(await ReportApi.downloadZoneSeasonReportExcel(zone.zoneId));
  });

  test(
    'Technician đọc hồ sơ triển khai, hỗ trợ, kho và thông báo local',
    () async {
      await _loginDemo('technician@smartfarm.demo');
      final requests = await DeploymentApi.getTechnicianDeploymentRequests();
      for (final request in requests) {
        expect(request.requestId, isNotEmpty);
        expect(request.zoneId, isNotEmpty);
        expect(request.status, isNotEmpty);
        final detail = await DeploymentApi.getDeploymentRequest(
          request.requestId,
          technician: true,
        );
        expect(detail.requestId, request.requestId);
        expect(detail.zoneId, request.zoneId);
      }
      final support = await SupportApi.getServiceRequests();
      final preparations = await DeploymentApi.listHardwarePreparations();
      final spareParts = await DeploymentApi.getTechnicianSpareParts();
      final notifications = await TaskApi.getNotifications();
      expect(
        requests.map((request) => request.requestId).toSet(),
        hasLength(requests.length),
      );
      for (final notification in notifications) {
        expect(notification.notificationId, isNotEmpty);
        expect(notification.title, isNotEmpty);
      }
      // ignore: avoid_print
      print(
        'Technician: ${requests.length} hồ sơ triển khai, ${support.length} yêu cầu hỗ trợ, ${preparations.length} hồ sơ chuẩn bị, ${spareParts.length} mục vật tư, ${notifications.length} thông báo',
      );
    },
  );

  test(
    'Farmer bị từ chối khi mở danh sách triển khai dành cho Technician',
    () async {
      await _loginDemo('farmer@smartfarm.demo');
      await expectLater(
        DeploymentApi.getTechnicianDeploymentRequests(),
        throwsA(
          isA<Exception>().having(
            (error) => error.toString(),
            'lý do',
            contains('không có quyền'),
          ),
        ),
      );
    },
  );

  test('Owner đọc lịch tưới, lệnh thiết bị và giao dịch từ API local', () async {
    await _loginDemo('owner@smartfarm.demo');
    final provider = FarmProvider()..switchRole('OWNER');
    addTearDown(provider.dispose);
    await provider.fetchFromApi();
    final zones = provider.allZones.map((zone) => zone.zoneId).toSet();
    expect(zones, isNotEmpty);

    var scheduleCount = 0;
    final scheduledStatuses = <String, int>{};
    final observedStates = <String, int>{};
    for (final zone in zones) {
      final schedules = await AutomationApi.fetchZoneSchedules(zone);
      scheduleCount += schedules.length;
      for (final schedule in schedules) {
        expect(schedule.scheduleId, isNotEmpty);
        expect(schedule.actuatorId, isNotEmpty);
        expect(schedule.durationSeconds, greaterThan(0));
      }
      final commands = await AutomationApi.getActuatorHistory(zone);
      for (final command in commands) {
        if (command['status'] != 'Acknowledged') continue;
        final observed =
            command['observedState']?.toString() ?? 'Chưa có trạng thái';
        observedStates.update(
          observed,
          (count) => count + 1,
          ifAbsent: () => 1,
        );
      }
      final scheduled = commands.where(
        (command) => command['triggerSource'] == 'Schedule',
      );
      for (final command in scheduled) {
        expect(command['status'], isA<String>());
        final status = command['status'] as String;
        if (command['errorCode'] == 'SCHEDULE_SKIPPED') {
          expect(command['sentAtUtc'], isNull);
          expect(
            command['errorMessage'],
            isA<String>().having((s) => s.trim(), 'lý do', isNotEmpty),
          );
          // ignore: avoid_print
          print('Ca tưới bị bỏ qua: ${command['errorMessage']}');
        }
        scheduledStatuses.update(
          status,
          (count) => count + 1,
          ifAbsent: () => 1,
        );
      }
    }

    final bills = await BillApi.getBills();
    var transactionCount = 0;
    for (final bill in bills) {
      expect(bill.id, isNotEmpty);
      expect(bill.amount, greaterThanOrEqualTo(0));
      final transactions = await PaymentApi.getTransactions(bill.id);
      transactionCount += transactions.length;
      for (final transaction in transactions) {
        expect(transaction.billId, bill.id);
        expect(transaction.orderCode, greaterThan(0));
        expect(transaction.status, isNotEmpty);
      }
    }
    // ignore: avoid_print
    print(
      '${zones.length} Zone, $scheduleCount lịch, trạng thái lệnh theo lịch $scheduledStatuses, phản hồi lệnh đã nhận $observedStates, ${bills.length} hóa đơn, $transactionCount giao dịch PayOS',
    );
  });

  for (final (role, email) in [
    ('OWNER', 'owner@smartfarm.demo'),
    ('FARMER', 'farmer@smartfarm.demo'),
  ]) {
    test('$role đọc vi khí hậu và mùa vụ đúng Zone từ API local', () async {
      await _loginDemo(email);
      final provider = FarmProvider()..switchRole(role);
      addTearDown(provider.dispose);
      await provider.fetchFromApi();
      final zones = provider.allZones.map((zone) => zone.zoneId).toSet();
      expect(zones, isNotEmpty);
      var fresh = 0;
      var stale = 0;
      var seasonCount = 0;
      for (final zone in zones) {
        final readings = await FarmApi.getZoneTelemetry(zone);
        expect(readings['zoneId'], zone);
        final metrics = (readings['metrics'] as List).cast<Map>();
        for (final metric in metrics) {
          expect(metric['value'], isA<num>());
          expect(DateTime.tryParse('${metric['capturedAtUtc']}'), isNotNull);
          expect(metric['isFresh'], isA<bool>());
          if (metric['isFresh'] == true) {
            fresh++;
          } else {
            stale++;
          }
        }
        final seasons = await CropApi.getPlantingSeasons(zoneId: zone);
        seasonCount += seasons.length;
        for (final season in seasons) {
          expect(season['zoneId'], zone);
          expect(season['status'], isNotNull);
        }
      }
      // ignore: avoid_print
      print(
        '$role: ${zones.length} Zone, $seasonCount vụ trồng, $fresh số đo mới, $stale số đo cũ',
      );
    });
  }
}
