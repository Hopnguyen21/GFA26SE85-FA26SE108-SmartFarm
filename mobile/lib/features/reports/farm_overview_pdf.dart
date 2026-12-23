import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pdf;

Future<Uint8List> buildFarmOverviewPdf({
  required String farmName,
  required DateTime from,
  required DateTime to,
  required Map<String, dynamic> overview,
  Map<String, dynamic> water = const {},
  Map<String, dynamic> power = const {},
  required Map<String, dynamic> tasks,
}) async {
  final font = pdf.Font.ttf(
    await rootBundle.load('assets/fonts/roboto-regular.ttf'),
  );
  final date = DateFormat('dd/MM/yyyy');
  final number = NumberFormat('#,##0.##', 'vi_VN');
  String value(Object? v, [String unit = '']) =>
      v is num && v.isFinite ? '${number.format(v)}$unit' : '—';

  pdf.Widget section(String title, List<(String, String)> rows) => pdf.Column(
    crossAxisAlignment: pdf.CrossAxisAlignment.start,
    children: [
      pdf.SizedBox(height: 14),
      pdf.Text(
        title,
        style: const pdf.TextStyle(fontSize: 14, color: PdfColors.teal800),
      ),
      pdf.Divider(color: PdfColors.grey300),
      for (final (label, result) in rows)
        pdf.Padding(
          padding: const pdf.EdgeInsets.symmetric(vertical: 3),
          child: pdf.Row(
            mainAxisAlignment: pdf.MainAxisAlignment.spaceBetween,
            children: [pdf.Text(label), pdf.Text(result)],
          ),
        ),
    ],
  );

  final document = pdf.Document(title: 'Báo cáo tổng quan trang trại');
  document.addPage(
    pdf.MultiPage(
      pageFormat: PdfPageFormat.a4,
      theme: pdf.ThemeData.withFont(base: font),
      build: (_) => [
        pdf.Text(
          'Báo cáo tổng quan trang trại',
          style: const pdf.TextStyle(fontSize: 23, color: PdfColors.teal800),
        ),
        pdf.SizedBox(height: 6),
        pdf.Text(farmName, style: const pdf.TextStyle(fontSize: 15)),
        pdf.Text(
          '${date.format(from.toLocal())} – ${date.format(to.toLocal())}',
        ),
        section('Vận hành hiện tại', [
          ('Khu đất', value(overview['fieldCount'])),
          ('Phân khu', value(overview['zoneCount'])),
          ('Vụ đang canh tác', value(overview['activeSeasonCount'])),
          ('Thiết bị trực tuyến', value(overview['onlineDeviceCount'])),
          ('Cảnh báo đang mở', value(overview['openAlertCount'])),
        ]),
        section('Công việc trong kỳ', [
          ('Tổng số', value(tasks['total'])),
          ('Đã duyệt', value(tasks['approved'])),
          ('Quá hạn', value(tasks['overdue'])),
          ('Tỷ lệ hoàn thành', value(tasks['completionRatePercent'], '%')),
        ]),
      ],
    ),
  );
  return document.save();
}
