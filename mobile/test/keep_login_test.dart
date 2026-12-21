import 'dart:async';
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
import 'package:smartfarm_mobile/features/auth/login_screen.dart';
import 'package:smartfarm_mobile/features/devices/technician_devices_screen.dart';
import 'package:smartfarm_mobile/features/profile/profile_screen.dart';
import 'package:smartfarm_mobile/features/support/technician_work_screen.dart';
import 'package:smartfarm_mobile/features/tasks/technician_notifications_screen.dart';
import 'package:smartfarm_mobile/main.dart';

void main() {
  late List<http.Request> calls;
  // 'ok' | 'offline' | 'revoked'
  var server = 'ok';

  setUp(() {
    calls = [];
    server = 'ok';
    ApiService.setClientForTesting(
      MockClient((r) async {
        calls.add(r);
        if (server == 'offline') throw http.ClientException('network down');
        if (server == 'revoked') return http.Response('{}', 401);
        return http.Response.bytes(utf8.encode('[]'), 200);
      }),
    );
  });
  tearDown(() {
    ApiService.setClientForTesting(null);
    ApiService.setTokens();
    ApiService.baseUrl = ApiService.defaultBaseUrl;
  });

  test(
    '401 trả về từ máy chủ cũ không làm mới phiên trên máy chủ mới',
    () async {
      final pending = Completer<http.Response>();
      final started = Completer<http.Request>();
      ApiService.baseUrl = 'http://localhost:5144';
      ApiService.setTokens(
        accessToken: 'old',
        refreshToken: 'old-refresh',
        role: 'FarmOwner',
      );
      ApiService.setClientForTesting(
        MockClient((request) {
          calls.add(request);
          if (!started.isCompleted) started.complete(request);
          return pending.future;
        }),
      );
      final request = expectLater(FarmApi.getFarms(), throwsException);
      expect((await started.future).url.port, 5144);
      ApiService.baseUrl = 'http://localhost:5244';
      ApiService.setTokens(
        accessToken: 'new',
        refreshToken: 'new-refresh',
        role: 'FarmOwner',
      );
      pending.complete(http.Response('{}', 401));
      await request;
      expect(calls, hasLength(1));
      expect(ApiService.currentAccessToken, 'new');
    },
  );

  test('đổi máy chủ khi chờ đăng nhập thì bỏ phản hồi từ máy chủ cũ', () async {
    final pending = Completer<http.Response>();
    ApiService.baseUrl = 'http://localhost:5144';
    ApiService.setClientForTesting(MockClient((request) => pending.future));
    final login = ApiService.login('demo@example.test', 'demo');
    ApiService.baseUrl = 'http://localhost:5244';
    pending.complete(
      http.Response(
        '{"accessToken":"old","refreshToken":"old-refresh","role":"FarmOwner"}',
        200,
      ),
    );
    expect((await login)?['error'], 'server_changed');
    expect(ApiService.isAuthenticated, isFalse);
  });

  /// Phiên đã lưu từ lần mở app trước.
  void savedSession({String role = 'FarmOwner'}) {
    SharedPreferences.setMockInitialValues({
      'session_invalidated': false,
      'user_email': 'chu@trai.vn',
      'user_role': role,
    });
    FlutterSecureStorage.setMockInitialValues({
      'access_token': 'access',
      'refresh_token': 'refresh',
    });
  }

  Future<FarmProvider> launch(WidgetTester tester) async {
    tester.view.physicalSize = const Size(430, 2200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final p = FarmProvider();
    await tester.pumpWidget(
      ChangeNotifierProvider<FarmProvider>.value(
        value: p,
        child: const MaterialApp(home: AppEntryPoint()),
      ),
    );
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox());
      p.dispose();
    });
    return p;
  }

  testWidgets('mở lại app khi còn phiên: vào thẳng ứng dụng, không đăng nhập', (
    tester,
  ) async {
    savedSession(role: 'Farmer');
    final p = await launch(tester);
    expect(find.byType(LoginScreen), findsNothing);
    expect(find.byType(MainNavigationShell), findsOneWidget);
    expect(p.currentRole, 'FARMER');
    expect(ApiService.isAuthenticated, isTrue);
    expect(
      calls.any((r) => r.headers['Authorization'] == 'Bearer access'),
      isTrue,
    );
    const secure = FlutterSecureStorage();
    expect(await secure.read(key: 'refresh_token'), 'refresh');
  });

  testWidgets('phiên Technician mở đúng bốn tab của vai trò', (tester) async {
    savedSession(role: 'PlatformTechnician');
    final provider = await launch(tester);
    expect(provider.currentRole, 'TECHNICIAN');
    expect(find.byType(TechnicianWorkScreen), findsOneWidget);
    expect(find.byType(NavigationDestination), findsNWidgets(4));
    for (final (label, screen) in [
      ('Thiết Bị', TechnicianDevicesScreen),
      ('Thông Báo', TechnicianNotificationsScreen),
      ('Hồ Sơ', ProfileScreen),
    ]) {
      await tester.tap(
        find.descendant(
          of: find.byType(NavigationBar),
          matching: find.text(label),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(screen), findsOneWidget);
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets('mất mạng lúc mở app: vẫn giữ đăng nhập', (tester) async {
    savedSession();
    server = 'offline';
    await launch(tester);
    expect(find.byType(MainNavigationShell), findsOneWidget);
    expect(ApiService.isAuthenticated, isTrue);
  });

  testWidgets('máy chủ từ chối phiên: về màn đăng nhập và xoá token', (
    tester,
  ) async {
    savedSession();
    server = 'revoked';
    await launch(tester);
    expect(find.byType(LoginScreen), findsOneWidget);
    expect(ApiService.isAuthenticated, isFalse);
    const secure = FlutterSecureStorage();
    expect(await secure.read(key: 'access_token'), isNull);
  });

  testWidgets('chưa đăng nhập hoặc đã đăng xuất: hiện màn đăng nhập', (
    tester,
  ) async {
    savedSession();
    await ApiService.clearTokens(); // như khi bấm Đăng xuất
    await launch(tester);
    expect(find.byType(LoginScreen), findsOneWidget);
  });

  test('đổi máy chủ thì không khôi phục token của máy chủ cũ', () async {
    const deployment = 'https://160.191.50.86';
    SharedPreferences.setMockInitialValues({
      'debug_backend_url': deployment,
      'base_url': ApiService.defaultBaseUrl,
      'user_role': 'FarmOwner',
    });
    FlutterSecureStorage.setMockInitialValues({
      'access_token': 'old-token',
      'refresh_token': 'old-refresh',
    });
    addTearDown(() => ApiService.setBaseUrl(ApiService.defaultBaseUrl));
    expect(await ApiService.loadSavedTokens(), isFalse);
    expect(ApiService.isAuthenticated, isFalse);
    expect(ApiService.baseUrl, deployment);
    expect(
      await const FlutterSecureStorage().read(key: 'access_token'),
      isNull,
    );
  });

  testWidgets(
    'Debug có nút Local, mặc định dùng Deployment và ghi nhớ khi chuyển',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      ApiService.baseUrl = ApiService.defaultBaseUrl;
      await tester.pumpWidget(
        MaterialApp(home: LoginScreen(onLoginSuccess: () {})),
      );
      await tester.pumpAndSettle();
      final local = find.widgetWithText(ChoiceChip, 'Local');
      expect(local, findsOneWidget);
      expect(ApiService.baseUrl, ApiService.defaultBaseUrl);
      await tester.ensureVisible(local);
      await tester.tap(local);
      await tester.pumpAndSettle();
      expect(ApiService.baseUrl, ApiService.debugLocalBaseUrl);
      final prefs = await SharedPreferences.getInstance();
      expect(
        prefs.getString('debug_backend_url'),
        ApiService.debugLocalBaseUrl,
      );
    },
  );

  testWidgets('Màn đăng nhập ẩn Local khi tắt bộ chọn máy chủ', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: LoginScreen(onLoginSuccess: () {}, showServerPicker: false),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.widgetWithText(ChoiceChip, 'Local'), findsNothing);
  });

  test(
    'khôi phục phiên không làm mất địa chỉ máy chủ đã lưu (debug)',
    () async {
      TestWidgetsFlutterBinding.ensureInitialized();
      SharedPreferences.setMockInitialValues({
        'debug_backend_url': 'http://192.168.1.20:5144',
      });
      FlutterSecureStorage.setMockInitialValues({});
      await ApiService.loadDebugBaseUrl();
      expect(await ApiService.loadSavedTokens(), isFalse);
      expect(ApiService.baseUrl, 'http://192.168.1.20:5144');
    },
  );
}
