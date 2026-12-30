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
  'currentDeviceId': 'dev-old-1',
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
    'Luồng bảo trì rút gọn trên Mobile: Nhận việc -> Ghi chẩn đoán (không có Thay thế) -> Ghi kết quả sửa chữa -> Kiểm tra kết nối -> Đóng yêu cầu',
    (tester) async {
      var currentStatus = 'Assigned';
      String? currentResolution;
      String? currentDiagnosis;

      Map<String, dynamic>? diagnosisPayload;
      Map<String, dynamic>? workPayload;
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
        if (req.method == 'POST' &&
            path.endsWith('/api/v1/service-requests/sr-maint-1/work')) {
          workPayload = jsonDecode(req.body) as Map<String, dynamic>;
          currentStatus = 'WorkCompleted';
          return _json(
            _requestJson(
              status: currentStatus,
              resolutionAction: currentResolution,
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

      // Bước 2: InProgress -> Ghi chẩn đoán -> chỉ còn Bảo trì & Sửa chữa
      expect(find.text('Ghi chẩn đoán'), findsOneWidget);
      await tester.tap(find.text('Ghi chẩn đoán'));
      await tester.pumpAndSettle();

      await tester.enterText(
        find.widgetWithText(TextField, 'Ghi chú kiểm tra'),
        'Kiểm tra nguồn và đầu nối cảm biến',
      );
      await tester.enterText(
        find.widgetWithText(TextField, 'Kết luận chẩn đoán'),
        'Lỏng dây nguồn, sửa chữa tại chỗ',
      );
      await tester.tap(find.text('Gửi'));
      await tester.pumpAndSettle();

      expect(find.text('Hướng xử lý'), findsOneWidget);
      await tester.tap(find.byType(DropdownButtonFormField<String>));
      await tester.pumpAndSettle();
      expect(find.text('Thay thế thiết bị'), findsNothing);
      expect(find.text('Bảo trì'), findsWidgets);
      expect(find.text('Sửa chữa'), findsWidgets);
      await tester.tap(find.text('Sửa chữa').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Xác nhận'));
      await tester.pumpAndSettle();

      expect(diagnosisPayload?['resolutionAction'], 'Repair');
      expect(find.text('Thay nóng thiết bị'), findsNothing);

      // Bước 3: Diagnosed -> Ghi kết quả sửa chữa
      expect(find.text('Ghi kết quả sửa chữa'), findsOneWidget);
      await tester.tap(find.text('Ghi kết quả sửa chữa'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.widgetWithText(TextField, 'Công việc đã thực hiện'),
        'Đã đấu nối lại nguồn và vệ sinh đầu đo',
      );
      await tester.tap(find.text('Gửi'));
      await tester.pumpAndSettle();
      expect(
        workPayload?['workPerformed'],
        'Đã đấu nối lại nguồn và vệ sinh đầu đo',
      );

      // Bước 4: WorkCompleted -> Đóng yêu cầu trực tiếp (không hiện hộp thoại Kiểm tra kết nối; tự gọi connection-tests rồi close)
      expect(find.text('Ghi kết quả kiểm tra kết nối'), findsNothing);
      expect(find.text('Đóng yêu cầu'), findsOneWidget);
      await tester.tap(find.text('Đóng yêu cầu'));
      await tester.pumpAndSettle();
      expect(find.text('Xác nhận đóng yêu cầu'), findsOneWidget);
      expect(closedCalled, isFalse);
      await tester.tap(find.text('Xác nhận đóng'));
      await tester.pumpAndSettle();
      expect(connTestPayload?['succeeded'], isTrue);
      expect(closedCalled, isTrue);
    },
  );
}
