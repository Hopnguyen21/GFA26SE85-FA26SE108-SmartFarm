import 'package:timezone/data/latest_all.dart' as tz_data;
import 'package:timezone/timezone.dart' as tz;

final _database = (() {
  tz_data.initializeTimeZones();
  return tz.timeZoneDatabase;
})();

/// Dùng ngày giờ tại trang trại. Dữ liệu cũ không có múi giờ dùng giờ thiết bị.
DateTime? farmLocalTime(DateTime instant, String? farmTimeZone) {
  final name = farmTimeZone?.trim();
  if (name == null || name.isEmpty) return instant.toLocal();
  final location = _database.locations[name];
  return location == null ? null : tz.TZDateTime.from(instant, location);
}
