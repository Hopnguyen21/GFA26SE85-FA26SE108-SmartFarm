import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:smartfarm_mobile/core/models/iot_deployment.dart';
import 'package:smartfarm_mobile/core/services/api_service.dart';
import 'package:smartfarm_mobile/features/support/quotation_editor.dart';

/// Mã giảm giá trong báo giá: phải tính theo bảng hiện tại và được gửi lên máy chủ.
http.Response _json(Object body, [int code = 200]) => http.Response.bytes(
  utf8.encode(jsonEncode(body)),
  code,
  headers: {'content-type': 'application/json; charset=utf-8'},
);

final _validated = <double>[];
final _posted = <Map<String, dynamic>>[];
String _validateMode = 'ok'; // ok | reject | error

Future<http.Response> _route(http.Request r) async {
  final p = r.url.path;
  if (p.endsWith('/discount-codes/validate')) {
    final amount = ((jsonDecode(r.body) as Map)['contractAmount'] as num)
        .toDouble();
    _validated.add(amount);
    if (_validateMode == 'error') return _json({'message': 'lỗi máy chủ'}, 500);
    if (_validateMode == 'reject') {
      return _json({
        'isValid': false,
        'message': 'Mã đã hết lượt sử dụng.',
        'code': 'SAVE10',
        'discountPercent': 0,
        'discountAmount': 0,
        'finalAmount': amount,
      });
    }
    return _json({
      'isValid': true,
      'code': 'SAVE10',
      'discountType': 0,
      'discountPercent': 10,
      'discountAmount': amount / 10,
      'finalAmount': amount * 0.9,
    });
  }
  if (r.method == 'POST' && p.endsWith('/quotation')) {
    _posted.add(jsonDecode(r.body) as Map<String, dynamic>);
    return _json({'id': 'q', 'status': 'SentToOwner', 'items': []}, 201);
  }
  return _json([]);
}

class _Out {
  QuotationDraft? draft;
}

Quotation _saved({
  String? code = 'SAVE10',
  double amount = 999,
  double percent = 10,
  String terms =
      'Bảo hành 12 tháng\n[Áp dụng ưu đãi: Mã SAVE10 giảm 999 đ (10%)]',
  String status = 'SentToOwner',
}) => Quotation.fromJson({
  'id': 'q',
  'status': status,
  'subtotal': 1000000,
  'vatAmount': 80000,
  'totalAmount': 1080000 - amount,
  'deposit30Percent': (1080000 - amount) * 0.3,
  'remaining70Percent': (1080000 - amount) * 0.7,
  'contractTerms': terms,
  'discountCode': code,
  'discountAmount': amount,
  'discountPercent': percent,
  'items': [
    {
      'code': 'GW',
      'name': 'Gateway',
      'category': 'HARDWARE',
      'unit': 'Bộ',
      'quantity': 1,
      'unitPrice': 1000000,
      'vatPercent': 8,
      'totalAmount': 1080000,
    },
  ],
});

Future<_Out> _open(
  WidgetTester t, {
  Quotation? initial,
  bool readOnly = false,
}) async {
  await t.binding.setSurfaceSize(const Size(1400, 9000));
  addTearDown(() => t.binding.setSurfaceSize(null));
  final out = _Out();
  await t.pumpWidget(
    MaterialApp(
      home: Builder(
        builder: (context) => Scaffold(
          body: ElevatedButton(
            onPressed: () async {
              out.draft = await Navigator.push<QuotationDraft>(
                context,
                MaterialPageRoute(
                  builder: (_) => QuotationEditor(
                    initial: initial ?? _noDiscount(),
                    readOnly: readOnly,
                  ),
                ),
              );
            },
            child: const Text('mở'),
          ),
        ),
      ),
    ),
  );
  await t.tap(find.text('mở'));
  await t.pumpAndSettle();
  return out;
}

Quotation _noDiscount() =>
    _saved(code: null, amount: 0, percent: 0, terms: 'Bảo hành 12 tháng');

Future<void> _applyCode(WidgetTester t) async {
  await t.tap(find.text('Nhập mã'));
  await t.pumpAndSettle();
  await t.enterText(
    find.widgetWithText(TextField, 'Nhập mã ưu đãi (VD: SMARTFARM)'),
    'SAVE10',
  );
  await t.tap(find.text('Kiểm tra'));
  await t.pumpAndSettle();
  await t.tap(find.text('Áp dụng mã này'));
  await t.pumpAndSettle();
}

Future<void> _submit(WidgetTester t) async {
  await t.tap(find.text('Xác nhận & gửi hợp đồng cho khách'));
  await t.pumpAndSettle();
}

void main() {
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
    ApiService.setTokens(
      accessToken: 't',
      refreshToken: 'r',
      email: 't@b.c',
      role: 'PlatformTechnician',
    );
    await http.runWithClient(
      () => SupportApi.getServiceRequests(),
      () => MockClient(_route),
    );
  });

  setUp(() {
    _validated.clear();
    _posted.clear();
    _validateMode = 'ok';
  });

  testWidgets('áp mã: bản nháp mang mã và số tiền giảm', (t) async {
    final out = await _open(t);
    await _applyCode(t);
    expect(find.text('972.000 đ'), findsWidgets); // 1.080.000 − 10%
    await _submit(t);
    expect(out.draft!.discountCode, 'SAVE10');
    expect(out.draft!.discountAmount, 108000);
    expect(out.draft!.discountPercent, 10);
    expect(out.draft!.terms, contains('giảm 108.000 đ (10%)'));
  });

  testWidgets('đổi số lượng sau khi áp mã: tính lại theo bảng mới', (t) async {
    final out = await _open(t);
    await _applyCode(t);
    await t.tap(find.byTooltip('Tăng số lượng'));
    await t.pumpAndSettle();
    expect(_validated, [1080000, 2160000]);
    expect(find.text('1.944.000 đ'), findsWidgets);
    await _submit(t);
    expect(out.draft!.discountAmount, 216000);
  });

  testWidgets('đổi bảng mà mã không còn hợp lệ: bỏ mã và báo', (t) async {
    final out = await _open(t);
    await _applyCode(t);
    _validateMode = 'reject';
    await t.tap(find.byTooltip('Tăng số lượng'));
    await t.pumpAndSettle();
    expect(find.textContaining('Đã bỏ mã giảm giá'), findsOneWidget);
    expect(find.text('2.160.000 đ'), findsWidgets);
    await t.pump(const Duration(seconds: 5));
    await t.pumpAndSettle();
    await _submit(t);
    expect(out.draft!.discountCode, isNull);
    expect(out.draft!.discountAmount, isNull);
    expect(out.draft!.terms, isNot(contains('ưu đãi')));
  });

  testWidgets('không tính lại được: chặn gửi cho tới khi Thử lại thành công', (
    t,
  ) async {
    final out = await _open(t);
    await _applyCode(t);
    _validateMode = 'error';
    await t.tap(find.byTooltip('Tăng số lượng'));
    await t.pumpAndSettle();
    expect(find.textContaining('Chưa tính lại được mã SAVE10'), findsOneWidget);
    expect(_validated.length, 2, reason: 'không tự gọi lặp khi lỗi');
    await _submit(t);
    expect(find.byType(QuotationEditor), findsOneWidget);
    expect(out.draft, isNull);

    _validateMode = 'ok';
    await t.pump(const Duration(seconds: 5));
    await t.pumpAndSettle();
    await t.tap(find.text('Thử lại'));
    await t.pumpAndSettle();
    await _submit(t);
    expect(out.draft!.discountAmount, 216000);
  });

  testWidgets(
    'sửa hợp đồng đã có mã: giữ mã, tính lại, không chèn trùng ghi chú',
    (t) async {
      final out = await _open(t, initial: _saved());
      expect(_validated, [1080000]);
      await _submit(t);
      expect(out.draft!.discountCode, 'SAVE10');
      expect(out.draft!.discountAmount, 108000);
      expect('Áp dụng ưu đãi'.allMatches(out.draft!.terms).length, 1);
      expect(out.draft!.terms, isNot(contains('999 đ')));
      expect(out.draft!.terms, startsWith('Bảo hành 12 tháng'));
    },
  );

  testWidgets('ưu đãi mua lần 2 từ web: tính theo phần trăm, không hỏi mã', (
    t,
  ) async {
    final out = await _open(
      t,
      initial: _saved(code: 'REPEAT_PURCHASE', amount: 1, percent: 15),
    );
    expect(_validated, isEmpty);
    await _submit(t);
    expect(out.draft!.discountCode, 'REPEAT_PURCHASE');
    expect(out.draft!.discountAmount, 162000);
  });

  testWidgets('chỉ xem: hiện đúng ưu đãi máy chủ đã lưu', (t) async {
    await _open(
      t,
      initial: _saved(amount: 108000, status: 'SignedByOwner'),
      readOnly: true,
    );
    expect(
      find.textContaining('Đã áp dụng mã SAVE10: Giảm 108.000 đ'),
      findsOneWidget,
    );
    expect(find.text('Chiết khấu (SAVE10)'), findsOneWidget);
    expect(find.text('972.000 đ'), findsWidgets);
    expect(_validated, isEmpty);
  });

  test(
    'createQuotation gửi các trường giảm giá; không giảm thì không gửi',
    () async {
      await SupportApi.createQuotation(
        's1',
        items: const [],
        discountCode: 'SAVE10',
        discountAmount: 108000,
        discountPercent: 10,
      );
      await SupportApi.createQuotation('s1', items: const []);
      expect(_posted.first['discountCode'], 'SAVE10');
      expect(_posted.first['discountAmount'], 108000);
      expect(_posted.first['discountPercent'], 10);
      expect(_posted.last.keys, isNot(contains('discountAmount')));
      expect(_posted.last.keys, isNot(contains('discountCode')));
    },
  );
}
