import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:smartfarm_mobile/core/models/models.dart';
import 'package:smartfarm_mobile/core/services/api_service.dart';
import 'package:smartfarm_mobile/features/bills/payos_payment_sheet.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('PayOS Models Serialization & Logic', () {
    test('PayOSPaymentLinkModel parses json correctly', () {
      final json = {
        'orderCode': 123456789,
        'amount': 500000.0,
        'description': 'SFBILL123 TT 123456789',
        'status': 'PENDING',
        'checkoutUrl': 'https://pay.payos.vn/web/123456789',
        'qrCode': '00020101021238540010A00000072701260006970422...',
        'bankAccountNumber': '1234567890',
        'bankAccountName': 'CONG TY SMARTFARM',
        'bankBin': '970422',
        'bankName': 'MBBank',
        'paymentLinkId': 'pl_123',
        'billId': 'bill-001',
        'billCode': 'HD-001',
      };

      final model = PayOSPaymentLinkModel.fromJson(json);
      expect(model.orderCode, 123456789);
      expect(model.amount, 500000.0);
      expect(model.status, 'PENDING');
      expect(model.bankName, 'MBBank');
      expect(model.billCode, 'HD-001');

      final back = model.toJson();
      expect(back['orderCode'], 123456789);
      expect(back['amount'], 500000.0);
    });

    test('PayOSPaymentStatusModel handles both bool and status string', () {
      final paid = PayOSPaymentStatusModel.fromJson({
        'orderCode': 123,
        'status': 'PAID',
        'amount': 200000,
        'amountPaid': 200000,
        'amountRemaining': 0,
        'isSuccess': true,
      });
      expect(paid.isSuccess, isTrue);
      expect(paid.orderCode, 123);

      final pending = PayOSPaymentStatusModel.fromJson({
        'orderCode': 456,
        'status': 'PENDING',
        'amount': 200000,
        'amountPaid': 0,
        'amountRemaining': 200000,
        'isSuccess': false,
      });
      expect(pending.isSuccess, isFalse);
    });

    test('PayOSTransactionModel parses view model and flags correctly', () {
      final tx = PayOSTransactionModel.fromJson({
        'id': 'tx-1',
        'orderCode': 998877,
        'billId': 'b-1',
        'amount': 300000.0,
        'description': 'TT BILL',
        'status': 'PAID',
        'checkoutUrl': 'https://pay.payos.vn/test',
        'paidAtUtc': '2026-11-28T09:00:00Z',
        'createdAtUtc': '2026-11-28T08:55:00Z',
      });

      expect(tx.id, 'tx-1');
      expect(tx.orderCode, 998877);
      expect(tx.isPaid, isTrue);
      expect(tx.isPending, isFalse);
      expect(tx.isCancelled, isFalse);
      expect(tx.paidAtUtc, isNotNull);
      expect(tx.createdAtUtc, isNotNull);
    });
  });

  group('PaymentApi Endpoints Integration', () {
    test('PaymentApi calls correct endpoints', () async {
      final requests = <http.Request>[];
      final client = MockClient((req) async {
        requests.add(req);
        if (req.url.path.contains('/create-bill-payment/')) {
          return http.Response(
            jsonEncode({
              'orderCode': 111,
              'amount': 150000,
              'description': 'HD111',
              'status': 'PENDING',
              'checkoutUrl': 'https://payos.vn/111',
              'billId': 'bill-1',
              'billCode': 'HD-1',
            }),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }
        if (req.url.path.contains('/check-status/')) {
          return http.Response(
            jsonEncode({
              'orderCode': 111,
              'status': 'PAID',
              'amount': 150000,
              'amountPaid': 150000,
              'amountRemaining': 0,
              'isSuccess': true,
            }),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }
        if (req.url.path.contains('/transactions/')) {
          return http.Response(
            jsonEncode([
              {
                'id': 'tx-1',
                'orderCode': 111,
                'amount': 150000,
                'description': 'HD111',
                'status': 'PAID',
              },
            ]),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }
        return http.Response('{}', 200);
      });

      await http.runWithClient(() async {
        final link = await PaymentApi.createBillPayment('bill-1', amount: 150000);
        expect(link.orderCode, 111);

        final st = await PaymentApi.checkPayOSStatus(111);
        expect(st.isSuccess, isTrue);

        final txs = await PaymentApi.getTransactions('bill-1');
        expect(txs.length, 1);
        expect(txs.first.orderCode, 111);
      }, () => client);

      expect(requests.length, 3);
      expect(requests[0].url.path, '/api/v1/payments/payos/create-bill-payment/bill-1');
      expect(requests[1].url.path, '/api/v1/payments/payos/check-status/111');
      expect(requests[2].url.path, '/api/v1/payments/payos/transactions/bill-1');
    });
  });

  group('PayOSPaymentSheet Widget Flow', () {
    final testBill = BillModel(
      id: 'b-100',
      billCode: 'HDN-2026-001',
      contractId: 'c-100',
      contractNumber: 'HD-2026',
      lesseeName: 'Nguyễn Văn Minh',
      amount: 1000000,
      paidAmount: 300000,
      remainingAmount: 700000,
      issueDate: DateTime(2026, 11, 1),
      dueDate: DateTime(2026, 12, 1),
      status: 'Issued',
      createdByName: 'Kỹ thuật viên',
    );

    testWidgets('renders payment summary and validates amount correctly', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: PayOSPaymentSheet(bill: testBill),
          ),
        ),
      );

      // Verify Bill Code and Customer Name
      expect(find.textContaining('HDN-2026-001'), findsOneWidget);
      expect(find.textContaining('Nguyễn Văn Minh'), findsOneWidget);

      // Verify Remaining Amount
      expect(find.textContaining('700.000'), findsWidgets);

      // Verify initial amount in input field is 700000
      expect(find.text('700000'), findsOneWidget);

      // Input amount greater than remainingAmount: 900000
      await tester.enterText(find.byType(TextField), '900000');
      await tester.tap(find.text('Tạo mã QR thanh toán'));
      await tester.pumpAndSettle();

      // Error banner should appear
      expect(
        find.textContaining('Số tiền thanh toán không được vượt quá số còn lại'),
        findsOneWidget,
      );
    });

    testWidgets('disables payment creation when bill remaining amount is 0', (tester) async {
      final paidBill = BillModel(
        id: 'b-200',
        billCode: 'HDN-PAID-001',
        contractId: 'c-200',
        contractNumber: 'HD-PAID',
        lesseeName: 'Trần Thị Hoa',
        amount: 500000,
        paidAmount: 500000,
        remainingAmount: 0,
        issueDate: DateTime(2026, 11, 1),
        dueDate: DateTime(2026, 12, 1),
        status: 'Paid',
        createdByName: 'Kỹ thuật viên',
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: PayOSPaymentSheet(bill: paidBill),
          ),
        ),
      );

      expect(find.text('Hóa đơn này đã được thanh toán đầy đủ.'), findsOneWidget);
      final button = tester.widget<FilledButton>(
        find.widgetWithText(FilledButton, 'Tạo mã QR thanh toán'),
      );
      expect(button.onPressed, isNull);
    });
  });
}
