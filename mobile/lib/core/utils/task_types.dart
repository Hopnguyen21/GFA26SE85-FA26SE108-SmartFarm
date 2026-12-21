/// Loại công việc (khớp enum FarmTaskType của backend).
const Map<String, String> farmTaskTypeLabels = {
  'Fertilizing': 'Bón phân',
  'Spraying': 'Phun thuốc',
  'Weeding': 'Làm cỏ',
  'Planting': 'Gieo trồng',
  'Pruning': 'Tỉa cành',
  'Harvesting': 'Thu hoạch',
  'Other': 'Khác',
};

/// Nhãn loại vật tư (khớp enum MaterialType của backend).
const Map<String, String> materialTypeLabels = {
  'Seed': 'Giống',
  'Fertilizer': 'Phân bón',
  'Pesticide': 'Thuốc BVTV',
  'GrowingMedium': 'Giá thể',
  'Tool': 'Dụng cụ',
  'Other': 'Khác',
};

/// Gợi ý loại việc từ tên công việc (người dùng vẫn đổi được).
String guessFarmTaskType(String title) {
  final t = title.toLowerCase();
  if (t.contains('bón') || t.contains('npk') || t.contains('dinh dưỡng')) {
    return 'Fertilizing';
  }
  if (t.contains('phun') || t.contains('thuốc') || t.contains('sâu')) {
    return 'Spraying';
  }
  if (t.contains('cỏ')) return 'Weeding';
  if (t.contains('gieo') || t.contains('xuống giống')) return 'Planting';
  if (t.contains('tỉa')) return 'Pruning';
  if (t.contains('thu hoạch')) return 'Harvesting';
  return 'Other';
}
