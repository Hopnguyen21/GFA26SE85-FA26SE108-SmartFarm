import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:smartfarm_mobile/core/models/iot_deployment.dart';
import 'package:smartfarm_mobile/core/models/models.dart';
import 'package:smartfarm_mobile/core/providers/farm_provider.dart';
import 'package:smartfarm_mobile/core/services/api_service.dart';
import 'package:smartfarm_mobile/features/ai/ai_screen.dart';
import 'package:smartfarm_mobile/features/crops/crop_detail_screen.dart';
import 'package:smartfarm_mobile/features/devices/technician_stock_logic.dart';
import 'package:smartfarm_mobile/features/reports/parts/reports_farm_overview_tab.dart';
import 'package:smartfarm_mobile/features/support/support_requests_screen.dart';
import 'package:smartfarm_mobile/features/workforce/zone_access_logic.dart';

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

  group('Model & Logic Null-Safety / Localization Regressions', () {
    test('IotGateway & IotDevice không tạo chuỗi "null" khi thiếu field', () {
      final gw = IotGateway.fromJson({'gatewayId': 'gw-1'});
      expect(gw.gatewaySerial, '');
      expect(gw.status, '');

      final dev = IotDevice.fromJson({
        'deviceId': 'd-1',
        'loRaAddress': 12.0,
      });
      expect(dev.hardwareAddress, '');
      expect(dev.deviceType, '');
      expect(dev.status, '');
      expect(dev.loraAddress, 12);
    });

    test('ZoneContractModel.statusText dịch đầy đủ các trạng thái hợp đồng', () {
      ZoneContractModel mk(String status) => ZoneContractModel.fromJson({
        'id': 'c-1',
        'contractNumber': 'HD-01',
        'status': status,
      });

      expect(mk('Active').statusText, 'Đang hiệu lực');
      expect(mk('ExpiringSoon').statusText, 'Sắp hết hạn');
      expect(mk('Expired').statusText, 'Đã hết hạn');
      expect(mk('Terminated').statusText, 'Đã chấm dứt');
      expect(mk('Renewed').statusText, 'Đã gia hạn');
      expect(mk('Draft').statusText, 'Bản nháp');
    });

    test('partQty parse an toàn cả num, chuỗi số và null', () {
      expect(partQty({'quantityInStock': 5}), 5);
      expect(partQty({'quantityInStock': '12'}), 12);
      expect(partQty({'quantity': '3.0'}), 3);
      expect(partQty({}), 0);
      expect(partQty({'quantityInStock': 'invalid'}), 0);
    });

    test('mergeZoneAccessPayload khớp GUID không phân biệt hoa/thường', () {
      final result = mergeZoneAccessPayload(
        existing: [
          (zoneId: 'ZONE-A', canControl: false),
          (zoneId: 'OTHER-FARM-ZONE', canControl: true),
        ],
        editableZoneIds: {'zone-a'},
        draft: {'zone-a': true},
      );
      expect(result.length, 2);
      expect(
        result.any(
          (e) => e['zoneId'] == 'OTHER-FARM-ZONE' && e['canControl'] == true,
        ),
        isTrue,
      );
      expect(
        result.any((e) => e['zoneId'] == 'zone-a' && e['canControl'] == true),
        isTrue,
      );
    });
  });

  group('FarmProvider 0-Farm Sync Regression', () {
    test('tài khoản 0 trang trại giữ nguyên tenant và isApiConnected = true', () async {
      ApiService.setClientForTesting(
        MockClient((r) async {
          if (r.url.path.endsWith('/users/me')) {
            return _json({'userId': 'u-1', 'fullName': 'Chủ Trại Mới'});
          }
          if (r.url.path.endsWith('/tenants/me')) {
            return _json({'tenantId': 't-1', 'companyName': 'Hợp Tác Xã Xanh'});
          }
          return _json([]);
        }),
      );

      final p = FarmProvider();
      await p.fetchFromApi();
      expect(p.isApiConnected, isTrue);
      expect(p.farms, isEmpty);
      expect(p.tenantName, 'Hợp Tác Xã Xanh');
      p.dispose();
    });
  });

  group('Widget RBAC & Crash Regressions', () {
    testWidgets('AiAssistantScreen chặn truy cập đối với vai trò Nông dân', (t) async {
      final calledPaths = <String>[];
      ApiService.setClientForTesting(
        MockClient((r) async {
          calledPaths.add(r.url.path);
          return _json([]);
        }),
      );
      ApiService.setTokens(
        accessToken: 'token',
        refreshToken: 'refresh',
        email: 'farmer@smartfarm.demo',
        role: 'Farmer',
      );

      final p = FarmProvider()..switchRole('FARMER');
      await t.pump(const Duration(milliseconds: 50));

      await t.pumpWidget(
        ChangeNotifierProvider<FarmProvider>.value(
          value: p,
          child: const MaterialApp(home: AiAssistantScreen()),
        ),
      );
      await t.pumpAndSettle();

      expect(find.textContaining('chỉ dành cho Chủ trang trại'), findsOneWidget);
      expect(calledPaths.where((x) => x.contains('/ai/')), isEmpty);

      await t.pumpWidget(const SizedBox());
      await t.pump(const Duration(seconds: 1));
      p.dispose();
    });

    testWidgets(
      'CropDetailScreen không crash khi growthStages rỗng và ẩn nút Áp Dụng cho Farmer',
      (t) async {
        final p = FarmProvider()..switchRole('FARMER');
        await t.pump(const Duration(milliseconds: 50));

        final emptyProfile = DefaultCropProfile(
          cropId: 'c-1',
          profileId: 'p-1',
          name: 'Cà chua không giai đoạn',
          nameEn: 'Tomato',
          variety: 'Beef F1',
          emoji: '🍅',
          standardType: 'VietGAP',
          totalCycleDays: 90,
          description: 'Hồ sơ thử nghiệm',
          origin: 'Việt Nam',
          difficulty: 'Trung bình',
          suitableRegion: 'Đà Lạt',
          compatibleActuators: const [],
          commonPests: const [],
          growthStages: const [],
        );

        await t.pumpWidget(
          ChangeNotifierProvider<FarmProvider>.value(
            value: p,
            child: MaterialApp(home: CropDetailScreen(profile: emptyProfile)),
          ),
        );
        await t.pumpAndSettle();

        expect(find.text('Cà chua không giai đoạn'), findsOneWidget);
        expect(find.text('Áp Dụng Cho Zone'), findsNothing);

        await t.pumpWidget(const SizedBox());
        await t.pump(const Duration(seconds: 1));
        p.dispose();
      },
    );

    testWidgets(
      'SupportRequestsScreen ẩn nút gửi yêu cầu khi rỗng với Farmer',
      (t) async {
        ApiService.setTokens(
          accessToken: 'token',
          refreshToken: 'refresh',
          email: 'farmer@smartfarm.demo',
          role: 'Farmer',
        );
        final p = FarmProvider()..switchRole('FARMER');
        await t.pump(const Duration(milliseconds: 50));

        await t.pumpWidget(
          ChangeNotifierProvider<FarmProvider>.value(
            value: p,
            child: const MaterialApp(home: SupportRequestsScreen()),
          ),
        );
        await t.pumpAndSettle();

        expect(find.text('Gửi yêu cầu hỗ trợ'), findsNothing);
        expect(find.text('Chưa có yêu cầu hỗ trợ nào.'), findsOneWidget);

        await t.pumpWidget(const SizedBox());
        await t.pump(const Duration(seconds: 1));
        p.dispose();
      },
    );

    testWidgets(
      'ReportsFarmOverviewTab không crash DropdownButton khi selectedFarmId không khớp',
      (t) async {
        final p = FarmProvider()
          ..switchRole('OWNER')
          ..setFarmsForTesting([
            FarmModel(
              farmId: 'f-1',
              name: 'Trang trại 1',
              address: 'Đà Lạt',
              totalAreaM2: 1000,
            ),
            FarmModel(
              farmId: 'f-2',
              name: 'Trang trại 2',
              address: 'Đơn Dương',
              totalAreaM2: 1500,
            ),
          ])
          ..setSelectedFarmIdForTesting('missing-farm-id');
        await t.pump(const Duration(milliseconds: 50));

        await t.pumpWidget(
          ChangeNotifierProvider<FarmProvider>.value(
            value: p,
            child: MaterialApp(
              home: Scaffold(
                body: ReportsFarmOverviewTab(
                  farmProvider: p,
                  overview: const {},
                  water: const {},
                  power: const {},
                  tasks: const {},
                  days: 7,
                  onDaysChanged: (_) {},
                  onFarmSelected: (_) {},
                  onRefresh: () {},
                ),
              ),
            ),
          ),
        );
        await t.pumpAndSettle();

        // KPIs không hiển thị chuỗi "null"
        expect(find.textContaining('null'), findsNothing);
        expect(find.text('0 Zone'), findsOneWidget);

        await t.pumpWidget(const SizedBox());
        await t.pump(const Duration(seconds: 1));
        p.dispose();
      },
    );
  });
}
