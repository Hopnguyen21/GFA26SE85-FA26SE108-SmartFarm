import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:smartfarm_mobile/core/widgets/form_section.dart';
import 'package:smartfarm_mobile/features/auth/login_screen.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
  });

  testWidgets('FormSection chứa công tắc (form Tạo Zone) không ném lỗi', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: FormSection(
            title: 'Vụ trồng',
            icon: Icons.eco_outlined,
            children: [
              SwitchListTile(
                value: false,
                onChanged: (_) {},
                title: const Text('Tạo vụ trồng cho Zone này'),
              ),
            ],
          ),
        ),
      ),
    );
    expect(tester.takeException(), isNull);
  });

  for (final width in [400.0, 800.0, 1200.0]) {
    testWidgets(
      'màn đăng nhập rộng ${width.toInt()}px dựng được, đủ trường đăng nhập',
      (tester) async {
        tester.view.physicalSize = Size(width, 1000);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        await tester.pumpWidget(
          MaterialApp(home: LoginScreen(onLoginSuccess: () {})),
        );
        await tester.pump(const Duration(milliseconds: 600));
        expect(tester.takeException(), isNull);
        expect(find.text('Đăng nhập Hệ thống'), findsOneWidget);
        expect(find.byType(TextField), findsNWidgets(2));
        expect(find.text('Đăng nhập ngay'), findsOneWidget);
        expect(find.text('Quên mật khẩu?'), findsOneWidget);
        await tester.pumpWidget(const SizedBox());
      },
    );
  }
}
