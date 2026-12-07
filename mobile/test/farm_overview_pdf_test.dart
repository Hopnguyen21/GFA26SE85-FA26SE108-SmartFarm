import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:smartfarm_mobile/features/reports/farm_overview_pdf.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('tạo báo cáo PDF với tên trang trại tiếng Việt', () async {
    final bytes = await buildFarmOverviewPdf(
      farmName: 'Nông trại Đà Lạt – Vườn dưa leo',
      from: DateTime(2026, 11, 1),
      to: DateTime(2026, 12, 1),
      overview: {'fieldCount': 2, 'netCashFlowCurrentMonth': -120000},
      water: {'total': 0, 'unmeasuredCommandCount': 2},
      power: {'total': 12.5},
      tasks: {'total': 15, 'approved': 5},
    );
    expect(ascii.decode(bytes.take(5).toList()), '%PDF-');
    expect(bytes.length, greaterThan(1000));
  });
}
