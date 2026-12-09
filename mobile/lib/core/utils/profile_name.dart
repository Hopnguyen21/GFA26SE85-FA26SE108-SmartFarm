// Tên hồ sơ và giai đoạn để hiển thị tiếng Việt.
//
// Khi gắn hồ sơ hệ thống cho Zone hoặc bắt đầu vụ, backend tạo bản sao riêng của trang trại và đặt tên
// "tên hồ sơ · tên Zone · mã GUID" (mã GUID chỉ để tên không bị trùng). Phần đuôi đó là chi tiết kỹ thuật,
// không nên hiện cho người dùng.

final _idSegment = RegExp(
  r'\s*·\s*(?:[0-9a-fA-F]{32}|[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12})(?=\s*·|\s*$)',
);

/// Trả true nếu tên hồ sơ gốc từ backend chứa đoạn `· <GUID>` (bản sao tự sinh khi bắt đầu vụ / gắn hồ sơ hệ thống cho Zone).
bool isAutoClonedProfileName(String? rawName) {
  final s = (rawName ?? '').trim();
  return s.isNotEmpty && _idSegment.hasMatch(s);
}

const _profileTranslations = <String, String>{
  'Default Tomato Beef Profile': 'Hồ sơ chuẩn Cà chua Beef',
  'Default Cherry Tomato Profile': 'Hồ sơ chuẩn Cà chua bi',
  'Default Cucumber Profile': 'Hồ sơ chuẩn Dưa leo',
  'Default Bell Pepper Profile': 'Hồ sơ chuẩn Ớt chuông',
  'Default Strawberry Profile': 'Hồ sơ chuẩn Dâu tây',
  'Default Lettuce Profile': 'Hồ sơ chuẩn Xà lách',
  'Default Melon Profile': 'Hồ sơ chuẩn Dưa lưới',
};

const _cropTranslations = <String, String>{
  'Tomato': 'Cà chua',
  'Cherry Tomato': 'Cà chua bi',
  'Tomato Beef': 'Cà chua Beef',
  'Beef Tomato': 'Cà chua Beef',
  'Cucumber': 'Dưa leo',
  'Bell Pepper': 'Ớt chuông',
  'Sweet Pepper': 'Ớt ngọt',
  'Chili': 'Ớt cay',
  'Strawberry': 'Dâu tây',
  'Lettuce': 'Xà lách',
  'Melon': 'Dưa lưới',
  'Cantaloupe': 'Dưa lưới',
  'Watermelon': 'Dưa hấu',
  'Kale': 'Cải xoăn',
  'Spinach': 'Rau chân vịt',
  'Cabbage': 'Bắp cải',
  'Potato': 'Khoai tây',
  'Carrot': 'Cà rốt',
  'Corn': 'Ngô (Bắp)',
  'Rice': 'Lúa',
};

const _stageTranslations = <String, String>{
  'seedling': 'Cây con',
  'vegetative': 'Phát triển thân lá',
  'flowering': 'Ra hoa',
  'fruiting': 'Đậu quả',
  'fruit': 'Đậu quả',
  'harvest': 'Thu hoạch',
  'harvesting': 'Thu hoạch',
  'ripening': 'Chín / Thu hoạch',
  'transplanting': 'Cấy / Trồng cây con',
  'germination': 'Nảy mầm',
  'maturation': 'Thành thục',
};

/// Bỏ mã GUID ở cuối tên hồ sơ; nếu nêu [zoneName] thì bỏ luôn đoạn " · tên Zone" ở cuối (tên Zone đã hiện ở chỗ khác).
/// Việt hóa các tên mẫu tiếng Anh (vd: "Default Tomato Beef Profile" -> "Hồ sơ chuẩn Cà chua Beef").
String displayProfileName(String? name, {String? zoneName}) {
  var s = (name ?? '').trim();
  if (s.isEmpty) return s;
  s = s.replaceAll(_idSegment, '').trimRight();
  final zone = (zoneName ?? '').trim();
  if (zone.isNotEmpty) {
    final candidates = {zone, if (zone.length > 40) zone.substring(0, 40)};
    for (final z in candidates) {
      final suffix = ' · $z';
      if (s.length > suffix.length && s.endsWith(suffix)) {
        s = s.substring(0, s.length - suffix.length).trimRight();
        break;
      }
    }
  }

  // Dịch các tên hồ sơ mẫu tiếng Anh sang tiếng Việt
  for (final entry in _profileTranslations.entries) {
    if (s == entry.key) return entry.value;
    if (s.startsWith('${entry.key} · ')) {
      return '${entry.value} · ${s.substring(entry.key.length + 3)}';
    }
  }
  if (s.startsWith('Default ') && s.endsWith(' Profile')) {
    final core = s.substring(8, s.length - 8).trim();
    final translatedCore = displayCropName(core);
    return 'Hồ sơ chuẩn $translatedCore';
  }
  if (s.startsWith('Default ')) {
    final core = s.substring(8).trim();
    return 'Hồ sơ chuẩn ${displayCropName(core)}';
  }
  return s;
}

/// Như [displayProfileName] nhưng giữ null.
String? displayProfileNameOrNull(String? name, {String? zoneName}) =>
    name == null ? null : displayProfileName(name, zoneName: zoneName);

/// Việt hóa tên giai đoạn sinh trưởng (nếu backend trả tiếng Anh như "Seedling", "Vegetative", v.v.)
String displayStageName(String? stageName) {
  final s = (stageName ?? '').trim();
  if (s.isEmpty || s == '—' || s == 'null') return '—';
  final lower = s.toLowerCase();
  if (_stageTranslations.containsKey(lower)) {
    return _stageTranslations[lower]!;
  }
  for (final entry in _stageTranslations.entries) {
    if (lower == entry.key ||
        (lower.contains(entry.key) && !lower.startsWith('giai đoạn'))) {
      return entry.value;
    }
  }
  return s;
}

/// Như [displayStageName] nhưng giữ null.
String? displayStageNameOrNull(String? stageName) =>
    stageName == null ? null : displayStageName(stageName);

/// Việt hóa tên loại cây trồng (nếu backend trả tiếng Anh như "Tomato", "Cucumber", v.v.)
String displayCropName(String? cropName) {
  final s = (cropName ?? '').trim();
  if (s.isEmpty || s == '—' || s == 'null') return s;
  for (final entry in _cropTranslations.entries) {
    if (entry.key.toLowerCase() == s.toLowerCase()) {
      return entry.value;
    }
  }
  return s;
}

/// Bản sao danh sách hồ sơ sinh trưởng với tên đã bỏ mã GUID và Việt hóa.
List<Map<String, dynamic>> withDisplayProfileNames(
  List<Map<String, dynamic>> items,
) => [
  for (final m in items)
    {
      ...m,
      if (m['name'] is String && isAutoClonedProfileName(m['name'] as String))
        'isAutoClone': true,
      if (m['name'] is String) 'name': displayProfileName(m['name'] as String),
      if (m['growthProfileName'] is String)
        'growthProfileName': displayProfileName(
          m['growthProfileName'] as String,
        ),
      if (m['currentGrowthStageName'] is String)
        'currentGrowthStageName': displayStageName(
          m['currentGrowthStageName'] as String,
        ),
    },
];

/// Bản sao danh sách vụ trồng (`PlantingSeasonView`): chỉ làm sạch tên hồ sơ & giai đoạn,
/// KHÔNG sửa trường `name` vì đó là tên vụ trồng do người dùng đặt.
List<Map<String, dynamic>> withDisplaySeasonNames(
  List<Map<String, dynamic>> items,
) => [
  for (final m in items)
    {
      ...m,
      if (m['growthProfileName'] is String)
        'growthProfileName': displayProfileName(
          m['growthProfileName'] as String,
        ),
      if (m['currentGrowthStageName'] is String)
        'currentGrowthStageName': displayStageName(
          m['currentGrowthStageName'] as String,
        ),
    },
];

/// Việt hóa loại thiết bị / phần cứng (SensorNode, ActuatorNode, Gateway, Pump, Valve, ...).
String displayDeviceType(String? raw) {
  final s = (raw ?? '').trim();
  if (s.isEmpty) return '—';
  return switch (s.toLowerCase().replaceAll('_', '').replaceAll(' ', '')) {
    'sensornode' || 'sensor' => 'Node cảm biến',
    'actuatornode' || 'actuator' => 'Node điều khiển',
    'gateway' => 'Gateway trung tâm',
    'pump' => 'Máy bơm',
    'valve' => 'Van tưới',
    'fan' => 'Quạt thông gió',
    'growlight' || 'light' => 'Đèn chiếu sáng',
    'mister' || 'misting' => 'Phun sương',
    'shade' || 'shadenet' => 'Lưới che nắng',
    _ => s,
  };
}

/// Việt hóa trạng thái thiết bị / gateway / OTA (Online, Offline, Provisioned, ...).
String displayDeviceStatus(String? raw) {
  final s = (raw ?? '').trim();
  if (s.isEmpty) return '—';
  return switch (s.toLowerCase().replaceAll('_', '').replaceAll(' ', '')) {
    'online' || 'connected' => 'Trực tuyến',
    'offline' || 'disconnected' => 'Ngoại tuyến',
    'provisioned' => 'Đã cấp phát',
    'pending' => 'Đang chờ',
    'active' => 'Đang hoạt động',
    'inactive' => 'Ngưng hoạt động',
    'maintenance' => 'Đang bảo trì',
    'decommissioned' => 'Đã gỡ bỏ',
    'fault' || 'error' || 'failed' => 'Lỗi',
    'completed' || 'succeeded' || 'success' => 'Hoàn thành',
    'inprogress' || 'running' || 'downloading' || 'installing' => 'Đang thực hiện',
    'queued' || 'scheduled' => 'Đã xếp lịch',
    'cancelled' || 'canceled' => 'Đã hủy',
    'warning' => 'Cảnh báo',
    _ => s,
  };
}
