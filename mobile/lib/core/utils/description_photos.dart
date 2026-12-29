/// Yêu cầu hỗ trợ/triển khai chưa có trường ảnh riêng: link ảnh nằm trong mô tả, mỗi ảnh một dòng.
library;

const _label = 'Ảnh hiện trường: ';

// Nhận ảnh do hệ thống tải lên (Cloudinary hoặc local fallback /uploads/ trên server SmartFarm).
final _photoLine = RegExp(
  '^[ \\t]*$_label((?:https://res\\.cloudinary\\.com/|https?://[^\\s]+/uploads/|/uploads/)\\S+)[ \\t]*\$',
  multiLine: true,
);

/// Ghép link ảnh vào cuối mô tả.
String composeWithPhotos(String text, List<String> urls) => urls.isEmpty
    ? text
    : '$text\n\n${urls.map((url) => '$_label$url').join('\n')}';

/// Tách mô tả thành phần chữ và danh sách link ảnh.
({String text, List<String> photos}) splitPhotos(String description) {
  final photos = [
    for (final match in _photoLine.allMatches(description)) match.group(1)!,
  ];
  if (photos.isEmpty) return (text: description.trim(), photos: photos);
  final text = description
      .replaceAll(_photoLine, '')
      .replaceAll(RegExp(r'\n\s*\n(\s*\n)+'), '\n\n')
      .trim();
  return (text: text, photos: photos);
}

/// Mô tả cho các thẻ tóm tắt: bỏ link, chỉ ghi số ảnh.
String descriptionSummary(String description) {
  final parts = splitPhotos(description);
  if (parts.photos.isEmpty) return parts.text;
  return '${parts.text}\n(${parts.photos.length} ảnh đính kèm)'.trim();
}
