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
import 'package:smartfarm_mobile/core/theme/app_theme.dart';
import 'package:smartfarm_mobile/features/contracts/zone_contract_logic.dart';
import 'package:smartfarm_mobile/features/irrigation/schedule_shift_logic.dart';
import 'package:smartfarm_mobile/features/monitoring/monitoring_history_screen.dart';
import 'package:smartfarm_mobile/features/profile/profile_screen.dart';
import 'package:smartfarm_mobile/features/zones/widgets/zone_crop_plan_section.dart';
import 'package:smartfarm_mobile/features/zones/zone_crop_plan_controller.dart';

http.Response _json(Object body) => http.Response.bytes(
  utf8.encode(jsonEncode(body)),
  200,
  headers: {'content-type': 'application/json; charset=utf-8'},
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Audit fixes — Logic & Crash prevention', () {
    test(
      'validateZoneContractInput cho phép Technician/Admin tạo hợp đồng',
      () {
        final errOk = validateZoneContractInput(
          canCreateContract: true,
          zoneInSelectedFarm: true,
          lesseeName: 'Nguyễn Văn A',
          lesseePhone: '0912345678',
          monthlyRent: 2500000,
          start: DateTime(2026, 1, 1),
          end: DateTime(2026, 7, 1),
        );
        expect(errOk, isNull);

        final errDenied = validateZoneContractInput(
          canCreateContract: false,
          zoneInSelectedFarm: true,
          lesseeName: 'Nguyễn Văn A',
          monthlyRent: 2500000,
          start: DateTime(2026, 1, 1),
          end: DateTime(2026, 7, 1),
        );
        expect(errDenied, isNotNull);
      },
    );

    test(
      'AlertModel.fromJson Việt hóa parameterCode thay vì lộ mã kỹ thuật',
      () {
        final alert = AlertModel.fromJson({
          'alertId': '3fa85f64-5717-4562-b3fc-2c963f66afa6',
          'zoneId': '11111111-1111-1111-1111-111111111111',
          'severity': 'Warning',
          'parameterCode': 'SoilMoisture',
          'observedValue': 28.0,
          'unit': '%',
        });
        expect(alert.title, contains('Độ ẩm đất'));
        expect(alert.title, isNot(contains('SoilMoisture')));
      },
    );

    test(
      'FarmerModel.fromJson không crash RangeError khi createdAtUtc ngắn',
      () {
        final f1 = FarmerModel.fromJson({
          'userId': 'u1',
          'fullName': 'Anh Ba',
          'createdAtUtc': '',
        });
        final f2 = FarmerModel.fromJson({
          'userId': 'u2',
          'fullName': 'Chị Tư',
          'createdAtUtc': '2026',
        });
        expect(f1.joinedDate, isNotEmpty);
        expect(f2.joinedDate, '2026');
      },
    );

    test(
      'conflictingScheduleIds so khớp zoneId không phân biệt hoa/thường',
      () {
        final s1 = ScheduleModel(
          scheduleId: 's1',
          zoneId: 'AABBCCDD-1111-2222-3333-444455556666',
          zoneName: 'Nhà màng 1',
          actuatorId: 'a1',
          actuatorName: 'Bơm 1',
          name: 'Ca sáng 1',
          cronExpression: '0 6 * * *',
          startTime: '06:00',
          durationMinutes: 15,
          daysOfWeek: const ['T2'],
          isActive: true,
        );
        final s2 = ScheduleModel(
          scheduleId: 's2',
          zoneId: 'aabbccdd-1111-2222-3333-444455556666',
          zoneName: 'Nhà màng 1',
          actuatorId: 'a2',
          actuatorName: 'Bơm 2',
          name: 'Ca sáng 2',
          cronExpression: '10 6 * * *',
          startTime: '06:10',
          durationMinutes: 10,
          daysOfWeek: const ['T2'],
          isActive: true,
        );
        expect(conflictingScheduleIds([s1, s2]), containsAll(['s1', 's2']));
      },
    );

    testWidgets(
      'ZoneCropPlanSection dựng trong ListenableBuilder không gây setState during build',
      (tester) async {
        final ctrl = ZoneCropPlanController(
          fetchCrops: () async => [
            {'cropId': 'c1', 'name': 'Cà chua'},
          ],
          fetchVarieties: (_) async => const [],
          fetchProfiles: (_) async => const [],
          fetchIrrigation: (_) async => const {},
        );
        addTearDown(ctrl.dispose);

        await tester.pumpWidget(
          MaterialApp(
            theme: buildAppTheme(),
            home: Scaffold(
              body: ListenableBuilder(
                listenable: ctrl,
                builder: (_, _) => SingleChildScrollView(
                  child: ZoneCropPlanSection(controller: ctrl),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      },
    );
  });

  group('Audit fixes — Không lộ mã ID/GUID trên giao diện', () {
    const rawTenantGuid = '99999999-aaaa-bbbb-cccc-111111111111';
    const rawDeviceGuid = '88888888-dddd-eeee-ffff-222222222222';
    const rawZoneGuid = '77777777-1111-2222-3333-444444444444';

    http.Response route(http.Request req) {
      final p = req.url.path;
      if (p == '/api/v1/users/me') {
        return _json({
          'userId': 'u1',
          'fullName': 'Chủ Trang Trại A',
          'email': 'owner@smartfarm.demo',
          'role': 'FarmOwner',
          'tenantId': rawTenantGuid,
          'tenantName': 'HTX Nông Nghiệp Xanh',
        });
      }
      if (p == '/api/v1/farms') {
        return _json([
          {'farmId': 'f1', 'name': 'Trang trại Đà Lạt', 'totalAreaM2': 1000},
        ]);
      }
      if (p == '/api/v1/farms/f1/fields') {
        return _json([
          {'fieldId': 'fl1', 'farmId': 'f1', 'name': 'Lô 1', 'areaM2': 500},
        ]);
      }
      if (p == '/api/v1/fields/fl1/zones') {
        return _json([
          {
            'zoneId': rawZoneGuid,
            'farmId': 'f1',
            'fieldId': 'fl1',
            'name': 'Nhà màng 01',
            'areaM2': 500,
          },
        ]);
      }
      if (p == '/api/v1/zones/$rawZoneGuid/devices' ||
          p == '/api/v1/zones/$rawZoneGuid/devices/map-locations') {
        return _json([
          {
            'deviceId': rawDeviceGuid,
            'deviceName': 'Trạm đo trung tâm',
            'deviceType': 'SensorNode',
            'hardwareAddress': 'NODE-01',
          },
        ]);
      }
      return _json([]);
    }

    setUpAll(() async {
      SharedPreferences.setMockInitialValues({});
      FlutterSecureStorage.setMockInitialValues({});
      ApiService.setTokens(
        accessToken: 'tok',
        refreshToken: 'ref',
        email: 'owner@smartfarm.demo',
        role: 'FarmOwner',
      );
      await http.runWithClient(
        () => SupportApi.getServiceRequests(),
        () => MockClient((req) async => route(req)),
      );
    });

    setUp(() {
      ApiService.setTokens(
        accessToken: 'tok',
        refreshToken: 'ref',
        email: 'owner@smartfarm.demo',
        role: 'FarmOwner',
      );
    });

    testWidgets('ProfileScreen không hiển thị Mã Tenant (UUID)', (
      tester,
    ) async {
      final provider = FarmProvider();
      provider.switchRole('OWNER');
      await provider.fetchFromApi();
      addTearDown(provider.dispose);

      await tester.pumpWidget(
        ChangeNotifierProvider<FarmProvider>.value(
          value: provider,
          child: MaterialApp(
            theme: buildAppTheme(),
            home: const ProfileScreen(),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.text('Mã Tenant'), findsNothing);
      expect(find.textContaining(rawTenantGuid), findsNothing);
    });

    testWidgets(
      'MonitoringHistoryScreen không hiển thị raw deviceId GUID trong bộ lọc thiết bị',
      (tester) async {
        final provider = FarmProvider();
        provider.switchRole('OWNER');
        await provider.fetchFromApi();
        addTearDown(provider.dispose);

        await tester.pumpWidget(
          ChangeNotifierProvider<FarmProvider>.value(
            value: provider,
            child: MaterialApp(
              theme: buildAppTheme(),
              home: const MonitoringHistoryScreen(),
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 400));

        await tester.tap(find.text('Tất cả thiết bị trong Zone'));
        await tester.pumpAndSettle();

        expect(find.textContaining(rawDeviceGuid), findsNothing);
        expect(find.textContaining('Trạm đo trung tâm'), findsWidgets);
      },
    );
  });
}
