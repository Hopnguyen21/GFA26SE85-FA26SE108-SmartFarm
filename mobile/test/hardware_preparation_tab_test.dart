import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:smartfarm_mobile/core/services/api_service.dart';
import 'package:smartfarm_mobile/features/devices/hardware_preparation_tab.dart';

void main() {
  testWidgets('Gateway thiếu handshake thì không xác minh và có thể thử lại', (
    tester,
  ) async {
    const root = '/api/v1/technician/hardware-preparations';
    var handshake = false;
    var status = 'FirmwarePrepared';
    final writes = <String>[];
    Map<String, dynamic> session() => {
      'id': 'prep',
      'hardwareItemId': 'gw',
      'deviceType': 'Gateway',
      'status': status,
    };
    ApiService.setClientForTesting(
      MockClient((request) async {
        final path = request.url.path;
        if (request.method == 'POST') writes.add(path);
        final Object? payload;
        if (path.endsWith('/spare-parts')) {
          payload = [
            {'id': 'gw', 'name': 'Gateway demo', 'category': 'Gateway'},
          ];
        } else if (path.endsWith('/firmware/releases')) {
          payload = [];
        } else if (path == root) {
          payload = [session()];
        } else if (path.endsWith('/gateway-enrollment/by-hardware/gw')) {
          payload = handshake
              ? {
                  'handshakeVerifiedAtUtc': '2026-12-04T08:00:00Z',
                  'macAddress': '00:11',
                  'chipId': 'chip',
                }
              : {};
        } else if (path == '$root/prep/status') {
          status = (jsonDecode(request.body) as Map)['status'] as String;
          payload = session();
        } else if (path == '$root/prep/connectivity-check') {
          expect((jsonDecode(request.body) as Map)['passed'], isTrue);
          payload = session();
        } else {
          return http.Response('{}', 404);
        }
        return http.Response(
          jsonEncode(payload),
          200,
          headers: {'content-type': 'application/json'},
        );
      }),
    );
    addTearDown(ApiService.resetClientForTesting);
    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: HardwarePreparationTab())),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Gateway demo'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Kiểm tra handshake Gateway'));
    await tester.pumpAndSettle();
    expect(
      find.textContaining('Chưa nhận được tín hiệu phản hồi từ Trạm thu phát'),
      findsOneWidget,
    );
    expect(writes, isEmpty);
    handshake = true;
    await tester.tap(find.text('Kiểm tra handshake Gateway'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Ghi nhận kiểm tra kết nối'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Sẵn sàng triển khai'));
    await tester.pumpAndSettle();
    expect(status, 'ReadyForDeployment');
  });

  testWidgets('Node đi qua ghi nhận USB, xác minh và sẵn sàng triển khai', (
    tester,
  ) async {
    const itemId = 'node-1';
    const sessionId = 'prep-1';
    const root = '/api/v1/technician/hardware-preparations';
    final requests = <String>[];
    var status = 'HardwarePreparation';
    var started = false;
    Map<String, dynamic> session() => {
      'id': sessionId,
      'hardwareItemId': itemId,
      'deviceType': 'SensorNode',
      'status': status,
    };
    ApiService.setClientForTesting(
      MockClient((request) async {
        final path = request.url.path;
        requests.add('${request.method} $path');
        Object result;
        if (path.endsWith('/spare-parts')) {
          result = [
            {
              'id': itemId,
              'name': 'Node cảm biến',
              'category': 'SensorNode',
              'code': 'NODE-01',
            },
          ];
        } else if (path.endsWith('/firmware/releases')) {
          result = [
            {'id': 'fw1', 'hardwareTarget': 'Nano Node', 'version': '1.0'},
          ];
        } else if (path == root) {
          result = started ? [session()] : [];
        } else if (path == '$root/$itemId/start') {
          started = true;
          result = session();
        } else if (path == '$root/$sessionId/firmware') {
          result = request.method == 'GET' ? [] : {'result': 'Succeeded'};
        } else if (path == '$root/$sessionId/status') {
          final body = jsonDecode(request.body) as Map<String, dynamic>;
          status = body['status'] as String;
          if (status == 'IdentityVerified') expect(body['nodeId'], 'NODE-01');
          result = session();
        } else {
          return http.Response('{}', 404);
        }
        return http.Response(
          jsonEncode(result),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      }),
    );
    addTearDown(ApiService.resetClientForTesting);
    await tester.binding.setSurfaceSize(const Size(320, 720));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: HardwarePreparationTab())),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Node cảm biến'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Phiên bản firmware'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('1.0 · Nano Node').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Ghi nhận đã nạp firmware'));
    await tester.pumpAndSettle();
    expect(requests, isNot(contains('POST $root/$sessionId/firmware')));
    await tester.tap(find.text('Xác nhận'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Xác nhận định danh Node'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Sẵn sàng triển khai'));
    await tester.pumpAndSettle();
    expect(status, 'ReadyForDeployment');
    expect(tester.takeException(), isNull);
  });
}
