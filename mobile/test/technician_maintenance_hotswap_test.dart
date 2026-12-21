import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:smartfarm_mobile/core/providers/farm_provider.dart';
import 'package:smartfarm_mobile/core/services/api_service.dart';
import 'package:smartfarm_mobile/features/support/technician_maintenance_screen.dart';

Future<http.Response> Function(http.Request) _handler = (_) async =>
    http.Response('{}', 200);
final _calls = <http.Request>[];

http.Response _json(Object o, [int code = 200]) => http.Response.bytes(
  utf8.encode(jsonEncode(o)),
  code,
  headers: {'content-type': 'application/json; charset=utf-8'},
);

Map<String, dynamic> _requestJson({
  required String status,
  String? resolutionAction,
  String currentDeviceId = 'dev-old-1',
  String? diagnosis,
}) => {
  'serviceRequestId': 'sr-maint-1',
  'farmId': 'f1',
  'farmName': 'Trang trại Đà Lạt Eco',
  'zoneId': 'z1',
  'zoneName': 'Phân khu 1 - Dưa leo',
  'failureCode': 'SENSOR_OFFLINE',
  'description': 'Node cảm biến ẩm đất mất tín hiệu',
  'status': status,
  'originalDeviceId': 'dev-old-1',
  'currentDeviceId': currentDeviceId,
  'resolutionAction': ?resolutionAction,
  'diagnosis': ?diagnosis,
  'createdAtUtc': '2026-12-18T08:00:00Z',
  'history': const [],
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
    await http.runWithClient(
      () => SupportApi.getServiceRequests(),
      () => MockClient((req) async {
        _calls.add(req);
        return _handler(req);
      }),
    );
  });

  setUp(() {
    _calls.clear();
  });

  testWidgets(
    'Luồng bảo trì đầy đủ trên Mobile: Nhận việc -> Ghi chẩn đoán (Thay thế) -> Thay nóng thiết bị -> Kiểm tra kết nối -> Đóng yêu cầu',
    (tester) async {
      var currentStatus = 'Assigned';
      String? currentResolution;
      String? currentDiagnosis;
      var currentDeviceId = 'dev-old-1';

      Map<String, dynamic>? diagnosisPayload;
      Map<String, dynamic>? hotSwapPayload;
      Map<String, dynamic>? connTestPayload;
      var closedCalled = false;

      _handler = (req) async {
        final path = req.url.path;
        if (req.method == 'GET' &&
            path.endsWith('/api/v1/service-requests/sr-maint-1')) {
          return _json(
            _requestJson(
              status: currentStatus,
              resolutionAction: currentResolution,
              currentDeviceId: currentDeviceId,
              diagnosis: currentDiagnosis,
            ),
          );
        }
        if (req.method == 'POST' &&
            path.endsWith('/api/v1/service-requests/sr-maint-1/accept')) {
          currentStatus = 'InProgress';
          return _json(_requestJson(status: currentStatus));
        }
        if (req.method == 'POST' &&
            path.endsWith('/api/v1/service-requests/sr-maint-1/diagnosis')) {
          diagnosisPayload = jsonDecode(req.body) as Map<String, dynamic>;
          currentStatus = 'Diagnosed';
          currentResolution = '${diagnosisPayload!['resolutionAction']}';
          currentDiagnosis = '${diagnosisPayload!['diagnosis']}';
          return _json(
            _requestJson(
              status: currentStatus,
              resolutionAction: currentResolution,
              diagnosis: currentDiagnosis,
            ),
          );
        }
        if (req.method == 'GET' && path.endsWith('/api/v1/farms/f1/devices')) {
          return _json([
            {
              'deviceId': 'dev-old-1',
              'zoneId': 'z1',
              'deviceName': 'NODE-OLD-01',
              'hardwareAddress': 'SIM-NODE-OLD-01',
              'deviceType': 'SensorNode',
              'status': 'Offline',
            },
            {
              'deviceId': 'dev-other-zone',
              'zoneId': 'z2',
              'deviceName': 'NODE-OTHER-ZONE',
              'hardwareAddress': 'SIM-NODE-Z2',
              'deviceType': 'SensorNode',
              'status': 'Online',
            },
            {
              'deviceId': 'dev-decomm',
              'zoneId': null,
              'deviceName': 'NODE-DECOMM',
              'hardwareAddress': 'SIM-NODE-OLD-99',
              'deviceType': 'SensorNode',
              'status': 'Decommissioned',
            },
            {
              'deviceId': 'dev-wrong-type',
              'zoneId': null,
              'deviceName': 'ACTUATOR-WRONG',
              'hardwareAddress': 'SIM-ACT-01',
              'deviceType': 'ActuatorNode',
              'status': 'Unassigned',
            },
            {
              'deviceId': 'dev-new-2',
              'zoneId': null,
              'deviceName': 'NODE-SPARE-02',
              'hardwareAddress': 'SIM-NODE-SPARE-02',
              'deviceType': 'SensorNode',
              'status': 'Unassigned',
            },
          ]);
        }
        if (req.method == 'POST' &&
            path.endsWith('/api/v1/zones/z1/devices/dev-old-1/hot-swap')) {
          hotSwapPayload = jsonDecode(req.body) as Map<String, dynamic>;
          currentStatus = 'WorkCompleted';
          currentDeviceId = '${hotSwapPayload!['newDeviceId']}';
          return _json(
            _requestJson(
              status: currentStatus,
              resolutionAction: currentResolution,
              currentDeviceId: currentDeviceId,
              diagnosis: currentDiagnosis,
            ),
          );
        }
        if (req.method == 'POST' &&
            path.endsWith(
              '/api/v1/service-requests/sr-maint-1/connection-tests',
            )) {
          connTestPayload = jsonDecode(req.body) as Map<String, dynamic>;
          currentStatus = 'Verified';
          return _json(
            _requestJson(
              status: currentStatus,
              resolutionAction: currentResolution,
              currentDeviceId: currentDeviceId,
              diagnosis: currentDiagnosis,
            ),
          );
        }
        if (req.method == 'POST' &&
            path.endsWith('/api/v1/service-requests/sr-maint-1/close')) {
          closedCalled = true;
          currentStatus = 'Closed';
          return _json(
            _requestJson(
              status: currentStatus,
              resolutionAction: currentResolution,
              currentDeviceId: currentDeviceId,
              diagnosis: currentDiagnosis,
            ),
          );
        }
        return _json({});
      };

      tester.view.physicalSize = const Size(600, 1400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      ApiService.setTokens(
        accessToken: 't',
        refreshToken: 'r',
        email: 'technician@smartfarm.demo',
        role: 'PlatformTechnician',
      );
      final provider = FarmProvider()..switchRole('TECHNICIAN');
      addTearDown(provider.dispose);

      await tester.pumpWidget(
        ChangeNotifierProvider.value(
          value: provider,
          child: const MaterialApp(
            home: ServiceRequestDetailScreen(requestId: 'sr-maint-1'),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Bước 1: Assigned -> Nhận việc
      expect(find.text('Nhận việc'), findsOneWidget);
      await tester.tap(find.text('Nhận việc'));
      await tester.pumpAndSettle();

      // Bước 2: InProgress -> Ghi chẩn đoán -> chọn Thay thế thiết bị (Replacement)
      expect(find.text('Ghi chẩn đoán'), findsOneWidget);
      await tester.tap(find.text('Ghi chẩn đoán'));
      await tester.pumpAndSettle();

      await tester.enterText(
        find.widgetWithText(TextField, 'Ghi chú kiểm tra'),
        'Kiểm tra nguồn và bo mạch node ẩm đất',
      );
      await tester.enterText(
        find.widgetWithText(TextField, 'Kết luận chẩn đoán'),
        'Cháy cảm biến, cần thay node mới',
      );
      await tester.tap(find.text('Gửi'));
      await tester.pumpAndSettle();

      // Hộp thoại Hướng xử lý -> chọn "Thay thế thiết bị"
      expect(find.text('Hướng xử lý'), findsOneWidget);
      await tester.tap(find.byType(DropdownButtonFormField<String>));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Thay thế thiết bị').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Xác nhận'));
      await tester.pumpAndSettle();

      expect(diagnosisPayload, isNotNull);
      expect(diagnosisPayload!['resolutionAction'], 'Replacement');

      // Bước 3: Diagnosed (Replacement) -> CHỈ hiện "Thay nóng thiết bị", KHÔNG hiện "Ghi kết quả sửa chữa"
      expect(find.text('Thay nóng thiết bị'), findsOneWidget);
      expect(find.text('Ghi kết quả sửa chữa'), findsNothing);
      await tester.tap(find.text('Thay nóng thiết bị'));
      await tester.pumpAndSettle();

      // Mở dropdown -> chỉ hiện thiết bị dự phòng hợp lệ NODE-SPARE-02 (lọc bỏ thiết bị đã gắn Zone, Decommissioned, khác loại)
      await tester.tap(find.byType(DropdownButtonFormField<String>));
      await tester.pumpAndSettle();
      expect(find.textContaining('NODE-OTHER-ZONE'), findsNothing);
      expect(find.textContaining('NODE-DECOMM'), findsNothing);
      expect(find.textContaining('ACTUATOR-WRONG'), findsNothing);
      await tester.tap(find.textContaining('NODE-SPARE-02').last);
      await tester.pumpAndSettle();

      await tester.enterText(
        find.widgetWithText(TextField, 'Ghi chú (tuỳ chọn)'),
        'Thay node hỏng cảm biến ẩm',
      );
      await tester.tap(find.text('Xác nhận thay nóng'));
      await tester.pumpAndSettle();

      expect(hotSwapPayload, isNotNull);
      expect(hotSwapPayload!['serviceRequestId'], 'sr-maint-1');
      expect(hotSwapPayload!['newDeviceId'], 'dev-new-2');
      expect(hotSwapPayload!['notes'], 'Thay node hỏng cảm biến ẩm');

      // Bước 4: WorkCompleted -> Ghi kết quả kiểm tra kết nối
      expect(find.text('Ghi kết quả kiểm tra kết nối'), findsOneWidget);
      await tester.tap(find.text('Ghi kết quả kiểm tra kết nối'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.widgetWithText(TextField, 'RSSI (tuỳ chọn)'),
        '-68',
      );
      await tester.tap(find.text('Gửi'));
      await tester.pumpAndSettle();

      expect(connTestPayload, isNotNull);
      expect(connTestPayload!['succeeded'], isTrue);
      expect(connTestPayload!['rssi'], -68);

      // Bước 5: Verified -> Đóng yêu cầu
      expect(find.text('Đóng yêu cầu'), findsOneWidget);
      await tester.tap(find.text('Đóng yêu cầu'));
      await tester.pumpAndSettle();

      expect(closedCalled, isTrue);

      // Chờ Future.delayed(500ms) dispose các controller của hộp thoại hoàn tất
      await tester.pump(const Duration(milliseconds: 600));
    },
  );
}
