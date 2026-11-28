import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';
import 'package:smartfarm_mobile/core/models/models.dart';
import 'package:smartfarm_mobile/core/providers/farm_provider.dart';
import 'package:smartfarm_mobile/core/services/api_service.dart';
import 'package:smartfarm_mobile/features/zones/widgets/emergency_stop_button.dart';

void main() {
  tearDown(() => ApiService.setClientForTesting(null));

  Future<void> pressStop(
    WidgetTester tester,
    Map<String, dynamic> response,
  ) async {
    ApiService.setClientForTesting(
      MockClient(
        (r) async => http.Response.bytes(
          utf8.encode(
            jsonEncode(r.url.path.endsWith('/emergency-stop') ? response : []),
          ),
          200,
        ),
      ),
    );
    final p = FarmProvider()..switchRole('OWNER');
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    p.setActuatorsForTesting(const [], apiConnected: true);
    await tester.pumpWidget(
      ChangeNotifierProvider<FarmProvider>.value(
        value: p,
        child: const MaterialApp(home: Scaffold(body: EmergencyStopButton())),
      ),
    );
    await tester.tap(find.textContaining('DỪNG KHẨN CẤP'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Dừng ngay'));
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox());
      p.dispose();
    });
  }

  testWidgets('đã phát lệnh: hiện đúng thông báo chờ xác nhận của máy chủ', (
    tester,
  ) async {
    const message =
        'Đã gửi lệnh dừng khẩn cấp tới 2 rơ-le, đang chờ thiết bị xác nhận.';
    await pressStop(tester, {
      'success': true,
      'stoppedCount': 2,
      'message': message,
    });
    expect(find.text('🛑 $message'), findsOneWidget);
  });

  testWidgets('máy chủ báo thất bại: hiện cảnh báo, không hiện như đã dừng', (
    tester,
  ) async {
    await pressStop(tester, {'success': false, 'stoppedCount': 0});
    expect(
      find.textContaining('Dừng khẩn cấp KHÔNG thành công'),
      findsOneWidget,
    );
    expect(find.textContaining('🛑'), findsNothing);
    expect(find.textContaining('Đã phát lệnh'), findsNothing);
  });

  test('thất bại mà không kèm lời nhắn vẫn nói rõ phải ngắt nguồn', () {
    final r = EmergencyStopResult.fromJson({'success': false});
    expect(r.message, contains('ngắt nguồn'));
  });
}
