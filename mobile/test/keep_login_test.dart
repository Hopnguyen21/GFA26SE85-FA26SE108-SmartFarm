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
