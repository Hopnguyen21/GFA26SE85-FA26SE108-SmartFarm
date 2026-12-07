import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:smartfarm_mobile/core/services/api_service.dart';
import 'package:smartfarm_mobile/features/support/service_request_payos_sheet.dart';

void main() {
  for (final (stage, status, paid, expectedReference) in [
    ('DEPOSIT_30', 'PAID', 500000, 'BANK-77'),
    ('FINAL_70', 'EXPIRED', 0, null),
    ('FINAL_70', 'EXPIRED', 100000, null),
  ]) {
    testWidgets('$stage: $status, số tiền nhận $paid', (tester) async {
      String? returnedReference;
      var createCount = 0;
      var checkStatus = 'PENDING';
      ApiService.setTokens(accessToken: 'test-token', role: 'FarmOwner');
      ApiService.setClientForTesting(
        MockClient((request) async {
          final creating = request.url.path.endsWith(
            '/create-service-request-payment/request-1',
          );
          if (creating) {
            createCount++;
            expect(jsonDecode(request.body), {'stage': stage});
          } else {
            expect(request.url.path, endsWith('/check-status/77'));
          }
          return http.Response(
            jsonEncode({
              'orderCode': 77,
              'amount': 500000,
              'status': creating ? 'PENDING' : checkStatus,
              'qrCode': 'test-qr',
              'amountPaid': paid,
              'amountRemaining': 500000 - paid,
              'isSuccess': !creating && checkStatus == 'PAID',
              'reference': 'BANK-77',
            }),
            200,
          );
        }),
      );
      addTearDown(() => ApiService.setClientForTesting(null));
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) {
                return TextButton(
                  onPressed: () async {
                    returnedReference = await showServiceRequestPayOSSheet(
                      context,
                      serviceRequestId: 'request-1',
                      stage: stage,
                      title: 'Thanh toán lắp đặt',
                      amount: 500000,
                    );
                  },
                  child: const Text('Mở thanh toán'),
                );
              },
            ),
          ),
        ),
      );
      await tester.tap(find.text('Mở thanh toán'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 450));
      expect(find.text('Thanh toán lắp đặt'), findsOneWidget);
      checkStatus = status;
      await tester.pump(const Duration(seconds: 4));
      await tester.pumpAndSettle();
      expect(createCount, 1);
      expect(returnedReference, expectedReference);
      if (status == 'PAID') {
        expect(find.text('Thanh toán lắp đặt'), findsNothing);
      } else if (paid == 0) {
        expect(find.text('Tạo mã VietQR mới'), findsOneWidget);
      } else {
        expect(
          find.textContaining('hãy liên hệ quản trị viên'),
          findsOneWidget,
        );
        expect(find.text('Tạo mã VietQR mới'), findsNothing);
      }
      await tester.pumpWidget(const SizedBox());
    });
  }
}
