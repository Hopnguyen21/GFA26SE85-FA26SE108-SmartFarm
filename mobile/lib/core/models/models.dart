// ─────────────────────────────────────────
// Domain Models – SmartFarm Mobile
// Mỗi nhóm model nằm trong một file part ở thư mục parts/:
//   farm · devices · alerts_tasks · ai · automation · crops · inventory · contracts
// Nơi khác chỉ cần import file này.
// ─────────────────────────────────────────
import 'dart:convert';
import 'dart:math' as math;
import 'package:latlong2/latlong.dart';
import 'geo_polygon.dart';
import '../utils/ai_text.dart';
import '../utils/crop_emoji.dart';
import '../utils/cron_utils.dart';
import '../utils/paging.dart';
import '../utils/json_utils.dart';
import '../utils/profile_name.dart';
export '../utils/paging.dart';
export '../utils/profile_name.dart';
export 'geo_polygon.dart';
export 'weather_model.dart';
export 'cloudinary_upload_result.dart';
export 'contract_package_model.dart';
export 'discount_code_model.dart';
part 'parts/models_farm.dart';
part 'parts/models_devices.dart';
part 'parts/models_alerts_tasks.dart';
part 'parts/models_ai.dart';
part 'parts/models_automation.dart';
part 'parts/models_crops.dart';
part 'parts/models_inventory.dart';
part 'parts/models_contracts.dart';
