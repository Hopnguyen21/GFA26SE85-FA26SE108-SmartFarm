import 'package:flutter/foundation.dart';
import 'package:image_picker/image_picker.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Chọn/chụp ảnh có thể khôi phục: máy Android ít RAM có thể đóng app trong lúc mở camera/thư viện,
/// khi đó ảnh chỉ lấy lại được bằng `retrieveLostData` ở lần mở sau.
///
/// `owner` ghi nhớ màn hình nào đã yêu cầu ảnh, để ảnh khôi phục không bị gắn nhầm vào chỗ khác.
class RecoverablePhotoPicker {
  RecoverablePhotoPicker._();

  static const prefsKey = 'smartfarm_pending_photo';

  static Future<XFile?> pick({
    required String owner,
    required ImageSource source,
    double maxDimension = 1920,
  }) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(prefsKey, owner);
    } catch (_) {
      // Không ghi được dấu khôi phục thì vẫn cho chọn ảnh bình thường.
    }
    try {
      return await ImagePicker().pickImage(
        source: source,
        maxWidth: maxDimension,
        maxHeight: maxDimension,
        imageQuality: 85,
      );
    } finally {
      // Chỉ chạy khi app còn sống; app bị đóng giữa chừng thì dấu được giữ lại cho [recover].
      try {
        final prefs = await SharedPreferences.getInstance();
        await prefs.remove(prefsKey);
      } catch (_) {}
    }
  }

  /// Ảnh của lần chọn bị gián đoạn do [owner] yêu cầu; null nếu không có.
  static Future<XFile?> recover(String owner) async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return null;
    try {
      final prefs = await SharedPreferences.getInstance();
      if (prefs.getString(prefsKey) != owner) return null;
      await prefs.remove(prefsKey);
    } catch (_) {
      return null;
    }
    final lost = await ImagePicker().retrieveLostData();
    if (lost.isEmpty) return null;
    final error = lost.exception;
    if (error != null) throw error;
    return lost.file;
  }
}
