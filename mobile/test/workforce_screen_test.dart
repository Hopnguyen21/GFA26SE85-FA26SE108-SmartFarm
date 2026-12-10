import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';
import 'package:smartfarm_mobile/core/providers/farm_provider.dart';
import 'package:smartfarm_mobile/core/services/api_service.dart';
import 'package:smartfarm_mobile/features/workforce/farm_invitations_screen.dart';
import 'package:smartfarm_mobile/features/workforce/workforce_screen.dart';

Future<FarmProvider> _pump(WidgetTester tester, String role) async {
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  final provider = FarmProvider();
  provider.switchRole(role);
  await tester.pumpWidget(
    ChangeNotifierProvider.value(
      value: provider,
      child: const MaterialApp(home: WorkforceScreen()),
    ),
  );
  await tester.pump();
  return provider;
}

void main() {
  testWidgets('lời mời đã chấp nhận nhưng refresh lỗi thì báo đúng kết quả', (
    tester,
  ) async {
    final provider = FarmProvider();
    addTearDown(provider.dispose);
    ApiService.setTokens(
      accessToken: 'demo',
      refreshToken: 'refresh',
      role: 'Farmer',
    );
    addTearDown(ApiService.setTokens);
    var accepted = false;
    ApiService.setClientForTesting(
      MockClient((request) async {
        if (request.url.path == '/api/v1/farm-invitations/inv/accept') {
          accepted = true;
          return http.Response('{}', 200);
        }
        return switch (request.url.path) {
          '/api/v1/farm-invitations/mine' =>
            accepted
                ? http.Response('{}', 503)
                : http.Response(
                    '[{"id":"inv","farmName":"Demo Farm","status":"Pending"}]',
                    200,
                  ),
          '/api/v1/auth/refresh' => http.Response('{}', 503),
          _ => http.Response('{}', 404),
        };
      }),
    );
    addTearDown(() => ApiService.setClientForTesting(null));
    await tester.pumpWidget(
      ChangeNotifierProvider.value(
        value: provider,
        child: const MaterialApp(home: FarmInvitationsScreen()),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Chấp nhận'));
    await tester.pumpAndSettle();
    expect(accepted, isTrue);
    expect(find.textContaining('chưa làm mới được phiên'), findsOneWidget);
    expect(find.text('Chấp nhận'), findsNothing);
  });
  testWidgets('blocks non-owner', (tester) async {
    final provider = await _pump(tester, 'FARMER');
    expect(find.textContaining('Chỉ chủ trang trại'), findsOneWidget);
    provider.dispose();
  });

  testWidgets('owner without API data sees empty state, not sample farms', (
    tester,
  ) async {
    final provider = await _pump(tester, 'OWNER');
    expect(find.text('Chưa có trang trại nào.'), findsOneWidget);
    expect(find.textContaining('Đà Lạt'), findsNothing);
    provider.dispose();
  });
}
