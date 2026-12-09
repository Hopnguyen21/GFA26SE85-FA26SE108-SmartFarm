// Hồi quy thanh toán trên mobile: trạng thái liên kết PayOS, giao dịch đang chờ, nội dung chuyển khoản, nhập tiền.
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:smartfarm_mobile/core/models/models.dart';
import 'package:smartfarm_mobile/core/services/api_service.dart';
import 'package:smartfarm_mobile/core/utils/money_input.dart';
import 'package:smartfarm_mobile/core/utils/vietqr.dart';
import 'package:smartfarm_mobile/features/bills/payos_payment_sheet.dart';

String _tlv(String tag, String value) =>
    '$tag${value.length.toString().padLeft(2, '0')}$value';

String _vietQr(String account, String amount, String content) {
  final beneficiary = _tlv('00', '970422') + _tlv('01', account);
  final merchant =
      _tlv('00', 'A000000727') +
      _tlv('01', beneficiary) +
      _tlv('02', 'QRIBFTTA');
  return [
    _tlv('00', '01'),
    _tlv('01', '12'),
    _tlv('38', merchant),
    _tlv('53', '704'),
    _tlv('54', amount),
    _tlv('58', 'VN'),
    _tlv('62', _tlv('08', content)),
    '6304ABCD',
  ].join();
}

// Số tài khoản chứa "62": trường hợp từng đọc sai.
final _qr = _vietQr('VQRQ4362510812', '600000', 'CSABC123 TT 202611');

const _bill = BillModel(
  id: 'b1',
  billCode: 'HD-001',
  contractId: 'c1',
  contractNumber: 'C1',
  lesseeName: 'Chủ trại',
  amount: 1000000,
  paidAmount: 400000,
  remainingAmount: 600000,
  status: 'PartiallyPaid',
);

final _calls = <http.Request>[];
List<Map<String, dynamic>> _transactions = [];
String _status = 'PENDING';
double _paid = 0;
bool _conflict = false;

http.Response _json(Object body, [int code = 200]) => http.Response.bytes(
  utf8.encode(jsonEncode(body)),
  code,
  headers: {'content-type': 'application/json; charset=utf-8'},
);

Map<String, dynamic> _transaction(String status) => {
  'id': 't1',
  'orderCode': 77,
  'billId': 'b1',
  'amount': 600000,
  'description': 'noi dung may chu',
  'status': status,
  'checkoutUrl': 'https://pay.example.invalid/77',
  'qrCode': _qr,
  'bankAccountNumber': '123456',
};

Iterable<http.Request> _requests(String part) =>
    _calls.where((r) => r.url.path.contains(part));

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    // Phông thật để đo tràn bố cục đúng như trên máy.
    final root = Platform.environment['FLUTTER_ROOT'];
    final font = File(
      '$root/bin/cache/artifacts/material_fonts/Roboto-Regular.ttf',
    );
    if (root != null && font.existsSync()) {
      final bytes = font.readAsBytesSync();
      await (FontLoader(
        'Roboto',
      )..addFont(Future.value(ByteData.view(bytes.buffer)))).load();
    }
  });

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
    _calls.clear();
    _transactions = [];
    _status = 'PENDING';
    _paid = 0;
    _conflict = false;
    ApiService.setTokens(accessToken: 'test', role: 'FarmOwner');
    ApiService.setClientForTesting(
      MockClient((request) async {
        _calls.add(request);
        final path = request.url.path;
        if (path.contains('/transactions/')) return _json(_transactions);
        if (path.contains('/create-bill-payment/')) {
          if (_conflict) {
            _transactions = [_transaction('PENDING')];
            return _json({
              'detail': 'Hóa đơn đã có giao dịch PayOS đang chờ xử lý.',
            }, 409);
          }
          return _json({..._transaction('PENDING'), 'billCode': 'HD-001'});
        }
        if (path.contains('/check-status/') ||
            path.contains('/confirm-manual/')) {
          return _json({
            'orderCode': 77,
            'status': _status,
            'amount': 600000,
            'amountPaid': _paid,
            'amountRemaining': 600000 - _paid,
            'isSuccess': _status == 'PAID',
          });
        }
        return _json([]);
      }),
    );
  });

  tearDown(() {
    ApiService.setTokens();
    ApiService.resetClientForTesting();
  });

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  Future<void> open(
    WidgetTester tester, {
    double width = 420,
    BillModel bill = _bill,
  }) async {
    tester.view.physicalSize = Size(width, 1800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: PayOSPaymentSheet(bill: bill)),
      ),
    );
    await settle(tester);
  }

  Future<void> create(WidgetTester tester) async {
    await tester.tap(find.text('Tạo mã QR thanh toán'));
    await settle(tester);
  }

  Future<void> nextPoll(WidgetTester tester) async {
    await tester.pump(const Duration(seconds: 4));
    await settle(tester);
  }

  Future<void> close(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 5));
  }

  final qrHint = find.text('Dùng ứng dụng ngân hàng để quét mã VietQR');

  testWidgets('hóa đơn gia hạn khóa tiền và gửi đủ số dư', (tester) async {
    final bill = BillModel.fromJson({
      'id': 'b1',
      'billCode': 'GH-202612-AB0123',
      'status': 'Issued',
      'amount': 600000,
      'remainingAmount': 600000,
    });
    await open(tester, width: 320, bill: bill);
    expect(tester.widget<TextField>(find.byType(TextField)).readOnly, isTrue);
    await create(tester);
    final request = _requests('/create-bill-payment/').single;
    expect((jsonDecode(request.body) as Map)['amount'], 600000);
    expect(qrHint, findsOneWidget);
    await close(tester);
  });

  for (final (status, message) in [
    ('CANCELLED', 'Liên kết thanh toán đã bị huỷ'),
    ('EXPIRED', 'Liên kết thanh toán đã hết hạn'),
  ]) {
    testWidgets('$status: ẩn mã QR, ngừng hỏi, cho tạo mã mới', (tester) async {
      await open(tester);
      await create(tester);
      expect(qrHint, findsOneWidget);

      _status = status;
      await nextPoll(tester);

      expect(find.textContaining(message), findsOneWidget);
      expect(qrHint, findsNothing);
      final polls = _requests('/check-status/').length;
      await nextPoll(tester);
      expect(_requests('/check-status/'), hasLength(polls));

      await tester.tap(find.text('Tạo mã mới'));
      await settle(tester);
      expect(find.text('Tạo mã QR thanh toán'), findsOneWidget);
      await close(tester);
    });
  }

  for (final (name, status, paid) in [
    ('PayOS báo cần đối soát', 'REQUIRES_REVIEW', 600000.0),
    ('liên kết đóng nhưng đã có tiền vào', 'CANCELLED', 100000.0),
  ]) {
    testWidgets('$name: dặn không chuyển thêm, không mời trả lại', (
      tester,
    ) async {
      await open(tester);
      await create(tester);

      _status = status;
      _paid = paid;
      await tester.tap(find.text('Kiểm tra ngay'));
      await settle(tester);

      expect(find.textContaining('KHÔNG chuyển tiền thêm'), findsOneWidget);
      expect(find.textContaining('chưa ghi nhận tiền'), findsNothing);
      expect(qrHint, findsNothing);
      expect(find.text('Tạo mã mới'), findsNothing);
      await close(tester);
    });
  }

  testWidgets('còn đang chờ thì giữ mã QR và không có đồng hồ giả', (
    tester,
  ) async {
    await open(tester);
    await create(tester);
    await tester.pump(const Duration(minutes: 20));
    await settle(tester);

    expect(qrHint, findsOneWidget);
    expect(find.textContaining(RegExp(r'^\d\d:\d\d$')), findsNothing);
    await close(tester);
  });

  testWidgets('trả xong thì báo thành công', (tester) async {
    await open(tester);
    await create(tester);

    _status = 'PAID';
    _paid = 600000;
    await nextPoll(tester);

    expect(find.text('Thanh toán thành công qua PayOS'), findsOneWidget);
    await close(tester);
  });

  testWidgets('giao dịch đang chờ được mở lại, nội dung lấy đúng từ mã QR', (
    tester,
  ) async {
    _transactions = [_transaction('PENDING')];
    await open(tester);
    expect(find.textContaining('đang có giao dịch chờ'), findsOneWidget);

    await tester.tap(find.text('Mở lại giao dịch đang chờ'));
    await settle(tester);

    expect(qrHint, findsOneWidget);
    expect(find.text('CSABC123 TT 202611'), findsOneWidget);
    expect(find.text('noi dung may chu'), findsNothing);
    expect(_requests('/create-bill-payment/'), isEmpty);
    expect(_requests('/check-status/77'), isNotEmpty);
    await close(tester);
  });

  testWidgets('đã trả xong khi app bị đóng: mở lại bảng là báo thành công', (
    tester,
  ) async {
    _transactions = [_transaction('PENDING')];
    _status = 'PAID';
    _paid = 600000;
    var successes = 0;
    tester.view.physicalSize = const Size(420, 1800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: PayOSPaymentSheet(
            bill: _bill,
            onPaymentSuccess: () => successes++,
          ),
        ),
      ),
    );
    await settle(tester);
    await nextPoll(tester);

    expect(find.text('Thanh toán thành công qua PayOS'), findsOneWidget);
    expect(find.textContaining('600.000'), findsOneWidget);
    expect(successes, 1);
    expect(_requests('/check-status/77'), hasLength(1));
    expect(_requests('/create-bill-payment/'), isEmpty);
    await close(tester);
  });

  testWidgets('giao dịch cũ đã bị huỷ: báo ngay và cho tạo mã mới', (
    tester,
  ) async {
    _transactions = [_transaction('PENDING')];
    _status = 'CANCELLED';
    await open(tester);

    expect(find.textContaining('đã bị huỷ'), findsOneWidget);
    expect(find.text('Mở lại giao dịch đang chờ'), findsNothing);

    _transactions = [_transaction('CANCELLED')];
    await tester.tap(find.text('Tạo mã mới'));
    await settle(tester);
    expect(find.text('Tạo mã QR thanh toán'), findsOneWidget);
    await close(tester);
  });

  testWidgets('mã cũ đòi nhiều hơn số còn nợ thì không cho trả theo mã đó', (
    tester,
  ) async {
    _transactions = [
      {..._transaction('PENDING'), 'amount': 1000000},
    ];
    await open(tester);
    expect(find.textContaining('nhiều hơn số còn nợ'), findsOneWidget);

    await tester.tap(find.text('Mở lại giao dịch đang chờ'));
    await settle(tester);

    expect(find.textContaining('KHÔNG chuyển tiền'), findsOneWidget);
    expect(qrHint, findsNothing);
    expect(find.text('CSABC123 TT 202611'), findsNothing);
    expect(find.text('123456'), findsNothing);
    expect(find.text('Mở link PayOS'), findsOneWidget);
    expect(find.text('Kiểm tra ngay'), findsOneWidget);
    await close(tester);
  });

  testWidgets('tạo mã bị từ chối vì còn giao dịch cũ thì hiện nút mở lại', (
    tester,
  ) async {
    _conflict = true;
    await open(tester);
    expect(find.text('Mở lại giao dịch đang chờ'), findsNothing);

    await create(tester);

    expect(find.text('Mở lại giao dịch đang chờ'), findsOneWidget);
    await close(tester);
  });

  testWidgets('hóa đơn có giao dịch cần đối soát thì không cho tạo mã', (
    tester,
  ) async {
    _transactions = [_transaction('REQUIRES_REVIEW')];
    await open(tester);

    expect(find.textContaining('KHÔNG chuyển tiền thêm'), findsOneWidget);
    expect(find.text('Tạo mã QR thanh toán'), findsNothing);
    await close(tester);
  });

  testWidgets('số lẻ bị từ chối, không gửi gì lên máy chủ', (tester) async {
    await open(tester);
    await tester.enterText(find.byType(TextField), '500000.5');
    await create(tester);

    expect(find.textContaining('số đồng nguyên'), findsOneWidget);
    expect(_requests('/create-bill-payment/'), isEmpty);

    await tester.enterText(find.byType(TextField), '500.000');
    await create(tester);
    expect(
      jsonDecode(_requests('/create-bill-payment/').single.body)['amount'],
      500000,
    );
    await close(tester);
  });

  for (final width in [320.0, 360.0, 393.0]) {
    testWidgets('không tràn bố cục ở màn rộng $width', (tester) async {
      _transactions = [_transaction('PENDING')];
      await open(tester, width: width);
      expect(tester.takeException(), isNull);
      await tester.tap(find.text('Mở lại giao dịch đang chờ'));
      await settle(tester);
      expect(tester.takeException(), isNull);
      await close(tester);
    });
  }

  test('đọc nội dung chuyển khoản theo cấu trúc VietQR', () {
    expect(vietQrTransferContent(_qr), 'CSABC123 TT 202611');
    for (var i = 0; i < 3000; i++) {
      final account = 'VQRQ${(6200000000 + i * 7919).toString()}';
      final content = 'CS$i TT ${620800 + i}';
      expect(
        vietQrTransferContent(_vietQr(account, '${6208 + i * 1000}', content)),
        content,
      );
    }
    expect(vietQrTransferContent(null), isNull);
    expect(vietQrTransferContent('khong phai ma QR'), isNull);
    expect(vietQrTransferContent('000201010212'), isNull);
  });

  test('số tiền chỉ nhận số đồng nguyên', () {
    for (final (text, value) in [
      ('500000', 500000.0),
      ('500.000', 500000.0),
      ('5,000,000', 5000000.0),
      (' 1.500.000 đ ', 1500000.0),
      ('250000 VND', 250000.0),
    ]) {
      expect(parseMoney(text), value, reason: text);
    }
    for (final text in [
      '500000.5',
      '1.5',
      '12,34',
      '-5000',
      'abc',
      '',
      '1..000',
    ]) {
      expect(parseMoney(text), isNull, reason: text);
    }
  });

  test('hóa đơn nháp không mời thanh toán; trạng thái có nhãn tiếng Việt', () {
    BillModel withStatus(String status) => BillModel.fromJson({
      'id': 'b',
      'amount': 10,
      'remainingAmount': 10,
      'status': status,
    });
    expect(withStatus('Draft').canPayOnline, isFalse);
    expect(withStatus('Issued').canPayOnline, isTrue);
    expect(withStatus('Cancelled').canPayOnline, isFalse);
    expect(payOSStatusLabel('REQUIRES_REVIEW'), 'Cần đối soát');
    expect(payOSStatusLabel('expired'), 'Hết hạn');
    expect(payOSStatusLabel('LA_LUNG'), 'Không rõ trạng thái');
  });

  test('hóa đơn gia hạn BILL nhận diện metadata và giữ ghi chú nghiệp vụ', () {
    const notes =
        'Gia hạn gói dịch vụ. [RENEW_PACKAGE:{"DurationMonths":12}] [RENEWED_APPLIED]';
    final bill = BillModel.fromJson({
      'billCode': 'BILL-202612-123',
      'notes': notes,
    });
    expect(bill.isRenewal, isTrue);
    expect(bill.notes, notes);
    expect(bill.displayNotes, 'Gia hạn gói dịch vụ.');
    expect(
      BillModel.fromJson({
        'billCode': 'BILL-202612-456',
        'notes': 'Hóa đơn đặt cọc',
      }).isRenewal,
      isFalse,
    );
  });
}
