import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:smartfarm_mobile/core/services/api_service.dart';
import 'package:smartfarm_mobile/features/zones/widgets/zone_replacement_history_section.dart';

void main() {
  testWidgets(
    'ZoneReplacementHistorySection hiển thị đủ 2 tab: Nguyên thiết bị (Node) và Linh kiện / cảm biến',
    (tester) async {
      ApiService.setClientForTesting(
        MockClient((req) async {
          if (req.url.path == '/api/v1/zones/z1/replacement-history') {
            final body = jsonEncode({
              'zoneId': 'z1',
              'zoneName': 'Phân khu 1',
              'nodeReplacements': [
                {
                  'id': 'r1',
                  'zoneId': 'z1',
                  'oldDeviceId': 'd1',
                  'oldDeviceCode': 'NODE-OLD-01',
                  'oldDeviceType': 'SensorNode',
                  'newDeviceId': 'd2',
                  'newDeviceCode': 'NODE-NEW-02',
                  'newDeviceType': 'SensorNode',
                  'technicianUserId': 't1',
                  'technicianName': 'KTV Nguyễn Văn A',
                  'notes': 'Thay nóng node bị hỏng nguồn.',
                  'occurredAtUtc': '2026-12-29T08:00:00Z',
                },
              ],
              'componentReplacements': [
                {
                  'id': 'c1',
                  'deviceId': 'd2',
                  'deviceCode': 'NODE-NEW-02',
                  'deviceType': 'SensorNode',
                  'zoneId': 'z1',
                  'action': 'SensorReplaced',
                  'category': 'Sensor',
                  'summary': 'Thay cảm biến: gỡ [DHT11] → gắn [SHT31].',
                  'technicianUserId': 't1',
                  'technicianName': 'KTV Nguyễn Văn A',
                  'occurredAtUtc': '2026-12-29T09:00:00Z',
                },
              ],
            });
            return http.Response.bytes(
              utf8.encode(body),
              200,
              headers: {'content-type': 'application/json; charset=utf-8'},
            );
          }
          return http.Response('{}', 404);
        }),
      );
      addTearDown(ApiService.resetClientForTesting);

      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: ZoneReplacementHistorySection(zoneId: 'z1'),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Tab 1: Nguyên thiết bị (Node)
      expect(find.text('Nguyên thiết bị (Node) (1)'), findsOneWidget);
      expect(find.text('NODE-OLD-01'), findsOneWidget);
      expect(find.text('NODE-NEW-02'), findsOneWidget);
      expect(find.text('Thay nóng node bị hỏng nguồn.'), findsOneWidget);

      // Chuyển sang Tab 2: Linh kiện / cảm biến
      await tester.tap(find.text('Linh kiện / cảm biến (1)'));
      await tester.pumpAndSettle();
      expect(find.text('Cảm biến'), findsOneWidget);
      expect(
        find.text('Thay cảm biến: gỡ [DHT11] → gắn [SHT31].'),
        findsOneWidget,
      );
    },
  );
}
