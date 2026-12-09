import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:smartfarm_mobile/core/services/api_service.dart';
import 'package:smartfarm_mobile/main.dart';
import 'package:smartfarm_mobile/features/auth/login_screen.dart';

http.Response _json(Object body, [int code = 200]) => http.Response.bytes(
  utf8.encode(jsonEncode(body)),
  code,
  headers: {'content-type': 'application/json; charset=utf-8'},
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  var loginCode = 200;
  Object loginBody = {};
  final loginPosts = <Map<String, dynamic>>[];

  Future<http.Response> handler(http.Request r) async {
    if (r.url.path == '/api/v1/auth/login') {
      loginPosts.add(jsonDecode(r.body) as Map<String, dynamic>);
      return _json(loginBody, loginCode);
    }
    if (r.url.path == '/api/v1/platform/business-parameters') {
      return _json({
        'depositPercent': 30,
        'rainGuardThresholdPercent': 70,
        'repeatPurchaseDiscountPercent': 15,
        'renewalDiscountPercent': 10,
      });
    }
    return http.Response('', 404);
  }

  setUpAll(() async {
    FlutterSecureStorage.setMockInitialValues({});
    // Gắn MockClient cho ApiService (client được tạo trong vùng chạy này).
    await http.runWithClient(
      () => ApiService.login('x@x.x', 'x'),
      () => MockClient(handler),
    );
  });

  setUp(() {
    loginCode = 200;
    loginBody = {};
    loginPosts.clear();
    SharedPreferences.setMockInitialValues({});
  });

  Future<void> pumpLogin(
    WidgetTester tester, {
    String? initialEmail,
    String? initialMessage,
    VoidCallback? onSuccess,
  }) async {
    tester.view.physicalSize = const Size(420, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await http.runWithClient(() async {
      await tester.pumpWidget(
        MaterialApp(
          home: LoginScreen(
            onLoginSuccess: onSuccess ?? () {},
            initialEmail: initialEmail,
            initialMessage: initialMessage,
          ),
        ),
      );
      await tester.pumpAndSettle();
    }, () => MockClient(handler));
  }

  testWidgets('chuyển Deployment rồi trở lại Local đổi đúng máy chủ', (
    tester,
  ) async {
    ApiService.setBaseUrl(ApiService.defaultBaseUrl);
    addTearDown(() => ApiService.setBaseUrl(ApiService.defaultBaseUrl));
    await pumpLogin(tester);
    await tester.tap(find.widgetWithText(ChoiceChip, 'Deployment'));
    await tester.pumpAndSettle();
    expect(ApiService.baseUrl, 'http://160.191.50.86');
    expect(loginPosts, isEmpty);
    await tester.tap(find.widgetWithText(ChoiceChip, 'Local'));
    await tester.pumpAndSettle();
    expect(ApiService.baseUrl, ApiService.defaultBaseUrl);
    await tester.enterText(find.byType(TextField).first, 'owner@example.test');
    await tester.ensureVisible(find.text('Đăng nhập ngay'));
    await tester.tap(find.text('Đăng nhập ngay'));
    await tester.pumpAndSettle();
    expect(
      find.text('Vui lòng nhập lại mật khẩu sau khi đổi máy chủ.'),
      findsOneWidget,
    );
    expect(loginPosts, isEmpty);
  });

  testWidgets('chuyển Deployment rồi quay lại Local giữ nguyên URL Local đã lưu', (
    tester,
  ) async {
    ApiService.setBaseUrl('http://127.0.0.1:5144');
    addTearDown(() => ApiService.setBaseUrl(ApiService.defaultBaseUrl));
    await pumpLogin(tester);
    await tester.tap(find.widgetWithText(ChoiceChip, 'Deployment'));
    await tester.pumpAndSettle();
    expect(ApiService.baseUrl, 'http://160.191.50.86');
    await tester.tap(find.widgetWithText(ChoiceChip, 'Local'));
    await tester.pumpAndSettle();
    expect(ApiService.baseUrl, 'http://127.0.0.1:5144');
  });

  testWidgets('sửa URL máy chủ rồi đăng nhập yêu cầu nhập lại mật khẩu', (
    tester,
  ) async {
    ApiService.setBaseUrl(ApiService.defaultBaseUrl);
    addTearDown(() => ApiService.setBaseUrl(ApiService.defaultBaseUrl));
    await pumpLogin(tester);
    await tester.tap(find.textContaining('Cấu hình địa chỉ máy chủ'));
    await tester.pumpAndSettle();
    final fields = find.byType(TextField);
    await tester.enterText(fields.at(0), 'owner@example.test');
    await tester.enterText(fields.at(1), 'example-password');
    await tester.enterText(fields.at(2), 'http://127.0.0.1:5145');
    await tester.tap(find.text('Đăng nhập ngay'));
    await tester.pumpAndSettle();
    expect(ApiService.baseUrl, 'http://127.0.0.1:5145');
    expect(tester.widget<TextField>(fields.at(1)).controller!.text, isEmpty);
    expect(
      find.text('Vui lòng nhập lại mật khẩu sau khi đổi máy chủ.'),
      findsOneWidget,
    );
    expect(loginPosts, isEmpty);
  });
  testWidgets('đăng nhập: bố cục và chữ như web', (tester) async {
    await pumpLogin(tester);
    expect(find.text('SmartFarm SaaS'), findsOneWidget);
    expect(
      find.text('Nền tảng Quản lý Nông nghiệp Thông minh Tích hợp AI'),
      findsOneWidget,
    );
    expect(find.text('Đăng nhập Hệ thống'), findsOneWidget);
    expect(
      find.text('Nhập tài khoản của bạn để truy cập Workspace'),
      findsOneWidget,
    );
    expect(find.text('Email / Tên đăng nhập'), findsOneWidget);
    expect(find.text('Mật khẩu'), findsOneWidget);
    expect(find.text('Ghi nhớ'), findsOneWidget);
    expect(find.text('Quên mật khẩu?'), findsOneWidget);
    expect(find.text('Đăng ký?'), findsOneWidget);
    expect(find.text('Đăng ký ngay'), findsOneWidget);
    expect(find.text('Đăng nhập ngay'), findsOneWidget);
  });

  testWidgets(
    'sau đăng ký: điền sẵn email, mật khẩu trống và hiện thông báo thành công',
    (tester) async {
      await pumpLogin(
        tester,
        initialEmail: 'moi@trangtrai.vn',
        initialMessage:
            'Đăng ký tài khoản thành công! Hãy nhập mật khẩu của bạn để đăng nhập.',
      );
      expect(find.text('moi@trangtrai.vn'), findsOneWidget);
      expect(
        find.textContaining('Đăng ký tài khoản thành công!'),
        findsOneWidget,
      );
      final fields = tester
          .widgetList<TextField>(find.byType(TextField))
          .toList();
      expect(fields[1].controller!.text, isEmpty);
    },
  );

  testWidgets('thiếu email hoặc mật khẩu: báo lỗi, không gọi API', (
    tester,
  ) async {
    await pumpLogin(tester);
    final fields = find.byType(TextField);
    await tester.enterText(fields.at(0), '');
    await tester.enterText(fields.at(1), '');
    await tester.tap(find.text('Đăng nhập ngay'));
    await tester.pumpAndSettle();
    expect(find.text('Vui lòng nhập email và mật khẩu.'), findsOneWidget);
    expect(loginPosts, isEmpty);
  });

  testWidgets(
    'đăng nhập sai: hiện đúng lý do backend trả (như web), không phải câu chung',
    (tester) async {
      loginCode = 401;
      loginBody = {
        'title': 'Unauthorized',
        'detail': 'Tài khoản tạm khóa 15 phút do đăng nhập sai nhiều lần.',
      };
      await pumpLogin(tester);
      final fields = find.byType(TextField);
      await tester.enterText(fields.at(0), 'a@b.vn');
      await tester.enterText(fields.at(1), 'sai-mat-khau');
      await http.runWithClient(() async {
        await tester.tap(find.text('Đăng nhập ngay'));
        await tester.pumpAndSettle();
      }, () => MockClient(handler));
      expect(
        find.text('Tài khoản tạm khóa 15 phút do đăng nhập sai nhiều lần.'),
        findsOneWidget,
      );
      expect(loginPosts.single['email'], 'a@b.vn');
    },
  );

  testWidgets('đăng nhập sai không kèm lý do: câu mặc định như web', (
    tester,
  ) async {
    loginCode = 401;
    loginBody = {'title': 'Unauthorized'};
    await pumpLogin(tester);
    final fields = find.byType(TextField);
    await tester.enterText(fields.at(0), 'a@b.vn');
    await tester.enterText(fields.at(1), 'x');
    await http.runWithClient(() async {
      await tester.tap(find.text('Đăng nhập ngay'));
      await tester.pumpAndSettle();
    }, () => MockClient(handler));
    expect(
      find.text('Đăng nhập thất bại. Vui lòng kiểm tra email và mật khẩu.'),
      findsOneWidget,
    );
  });

  testWidgets(
    'đăng nhập thành công: gọi onLoginSuccess; "Ghi nhớ" chỉ nhớ email, không lưu mật khẩu',
    (tester) async {
      loginBody = {
        'accessToken': 'a',
        'refreshToken': 'r',
        'user': {'role': 'FarmOwner'},
      };
      var ok = 0;
      await pumpLogin(tester, onSuccess: () => ok++);
      final fields = find.byType(TextField);
      await tester.enterText(fields.at(0), 'chu@trai.vn');
      await tester.enterText(fields.at(1), 'MatKhau#1');
      await http.runWithClient(() async {
        await tester.tap(find.text('Đăng nhập ngay'));
        await tester.pumpAndSettle();
      }, () => MockClient(handler));
      expect(ok, 1);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('login_remembered_email'), 'chu@trai.vn');
      expect(
        prefs.getKeys().any(
          (k) => (prefs.get(k) ?? '').toString().contains('MatKhau#1'),
        ),
        isFalse,
      );
    },
  );

  testWidgets('bỏ tích "Ghi nhớ": không lưu email', (tester) async {
    loginBody = {
      'accessToken': 'a',
      'refreshToken': 'r',
      'user': {'role': 'FarmOwner'},
    };
    await pumpLogin(tester);
    await tester.tap(find.byType(Checkbox));
    await tester.pump();
    final fields = find.byType(TextField);
    await tester.enterText(fields.at(0), 'chu@trai.vn');
    await tester.enterText(fields.at(1), 'MatKhau#1');
    await http.runWithClient(() async {
      await tester.tap(find.text('Đăng nhập ngay'));
      await tester.pumpAndSettle();
    }, () => MockClient(handler));
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('login_remembered_email'), isNull);
  });

  testWidgets('email đã ghi nhớ được điền sẵn lần sau', (tester) async {
    SharedPreferences.setMockInitialValues({
      'login_remembered_email': 'cu@trai.vn',
    });
    await pumpLogin(tester);
    expect(find.text('cu@trai.vn'), findsOneWidget);
  });

  testWidgets(
    'AppEntryPoint vào trực tiếp màn hình Đăng nhập (bỏ màn hình landing)',
    (tester) async {
      tester.view.physicalSize = const Size(420, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await http.runWithClient(() async {
        await tester.pumpWidget(const MaterialApp(home: AppEntryPoint()));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));
        await tester.pump(const Duration(milliseconds: 100));
        expect(find.byType(LoginScreen), findsOneWidget);
        expect(find.text('Đăng nhập Hệ thống'), findsOneWidget);
        expect(
          find.text('HỆ THỐNG QUẢN TRỊ NÔNG NGHIỆP THÔNG MINH SỐ 1'),
          findsNothing,
        );
      }, () => MockClient(handler));
    },
  );
}
