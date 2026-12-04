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
import 'package:smartfarm_mobile/features/zones/zone_operations_screens.dart';

/// Cảnh báo trước khi lưu trữ Zone phải đúng với máy chủ: không chặn và không tự tắt lịch.
final _zone = ZoneModel(
  zoneId: 'z1',
  farmId: 'f1',
  name: 'Nhà màng 1',
  currentCrop: 'Cà chua',
  currentStage: 'Ra hoa',
  areaM2: 500,
  currentSoilMoisture: 60,
  currentTemp: 25,
  currentHumidity: 70,
  currentLux: 500,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final calls = <http.Request>[];

  /// Chỉ xét yêu cầu làm thay đổi dữ liệu; bảng sửa Zone còn tự tải vụ trồng và cây trồng.
  Iterable<http.Request> writes() => calls.where((r) => r.method != 'GET');

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
    calls.clear();
    ApiService.setTokens(accessToken: 'test', role: 'FarmOwner');
    ApiService.setClientForTesting(
      MockClient((request) async {
        calls.add(request);
        return http.Response(request.method == 'GET' ? '[]' : '{}', 200);
      }),
    );
  });

  tearDown(() {
    ApiService.setTokens();
    ApiService.resetClientForTesting();
  });

  Future<List<String?>> openDialog(WidgetTester tester) async {
    // Màn thấp và chữ lớn: nội dung cảnh báo vẫn phải cuộn đọc được, nút vẫn bấm được.
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final results = <String?>[];
    final provider = FarmProvider();
    addTearDown(provider.dispose);
    await tester.pumpWidget(
      ChangeNotifierProvider<FarmProvider>.value(
        value: provider,
        child: MaterialApp(
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: const TextScaler.linear(1.3)),
            child: child!,
          ),
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () async =>
                    results.add(await showEditZoneSheet(context, _zone)),
                child: const Text('mở'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('mở'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Lưu trữ Zone'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Lưu trữ Zone'));
    await tester.pumpAndSettle();
    return results;
  }

  testWidgets('nói đúng hậu quả và việc cần làm trước, huỷ thì không gửi gì', (
    tester,
  ) async {
    await openDialog(tester);

    expect(tester.takeException(), isNull);
    expect(find.textContaining('không chặn và không tự tắt'), findsOneWidget);
    expect(find.textContaining('vẫn có thể gửi lệnh'), findsOneWidget);
    expect(find.textContaining('Không khôi phục lại được'), findsOneWidget);
    expect(find.textContaining('kỹ thuật viên gỡ thiết bị'), findsOneWidget);
    expect(find.textContaining('sẽ từ chối'), findsNothing);

    await tester.tap(find.text('Hủy'));
    await tester.pumpAndSettle();
    expect(writes(), isEmpty);
  });

  testWidgets('xác nhận thì gửi đúng một lệnh lưu trữ', (tester) async {
    final results = await openDialog(tester);

    await tester.tap(find.text('Lưu trữ'));
    await tester.pumpAndSettle();

    expect(writes().single.method, 'DELETE');
    expect(writes().single.url.path, '/api/v1/zones/z1');
    expect(results, ['archived']);
  });
}
