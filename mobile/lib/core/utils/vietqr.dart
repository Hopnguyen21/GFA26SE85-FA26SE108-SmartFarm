/// Đọc mã VietQR (chuẩn EMVCo): chuỗi các trường "thẻ(2) độ dài(2) giá trị".
library;

/// Nội dung chuyển khoản nằm ở trường 08 trong thẻ 62; null nếu mã không có hoặc sai cấu trúc.
///
/// Duyệt lần lượt từng trường, không dò chuỗi: số tài khoản hay số tiền có thể chứa đúng các chữ số của mã thẻ.
String? vietQrTransferContent(String? qr) {
  final content = _field(_field(qr?.trim(), '62'), '08')?.trim();
  return content == null || content.isEmpty ? null : content;
}

final _twoDigits = RegExp(r'^\d{2}$');

String? _field(String? data, String tag) {
  if (data == null) return null;
  var i = 0;
  while (i + 4 <= data.length) {
    final rawLength = data.substring(i + 2, i + 4);
    if (!_twoDigits.hasMatch(rawLength)) return null;
    final end = i + 4 + int.parse(rawLength);
    if (end > data.length) return null;
    if (data.substring(i, i + 2) == tag) return data.substring(i + 4, end);
    i = end;
  }
  return null;
}
