final _suffix = RegExp(r'(vnđ|vnd|đ)$', caseSensitive: false);
final _wholeAmount = RegExp(r'^(\d+|\d{1,3}([.,]\d{3})+)$');

/// Số tiền đồng người dùng gõ: "500000", "500.000", "5,000,000 đ". Trả null nếu không phải số đồng nguyên.
///
/// Không bỏ bừa dấu chấm/phẩy: "500000.5" từng bị hiểu thành 5.000.005 đồng.
double? parseMoney(String text) {
  final value = text
      .trim()
      .replaceFirst(_suffix, '')
      .replaceAll(RegExp(r'[\s ]'), '');
  if (!_wholeAmount.hasMatch(value)) return null;
  return double.tryParse(value.replaceAll(RegExp(r'[.,]'), ''));
}
