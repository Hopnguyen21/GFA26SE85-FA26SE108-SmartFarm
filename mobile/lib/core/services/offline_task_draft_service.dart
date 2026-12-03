import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';

import 'pending_photo_store.dart';

/// Dịch vụ lưu trữ và khôi phục bản nháp báo cáo công việc khi mất mạng (Offline Task Drafts).
/// Giúp nông dân không bị mất nội dung đã nhập hoặc ảnh đã chọn khi đang tác nghiệp ở vùng mất sóng.
class OfflineTaskDraftService {
  OfflineTaskDraftService._();

  static const _prefix = 'smartfarm_task_draft_';

  static Future<void> saveDraft({
    required String taskId,
    required String result,
    required List<String> imageUrls,
    List<String> pendingPhotos = const [],
  }) async {
    final prefs = await SharedPreferences.getInstance();
    final data = {
      'taskId': taskId,
      'result': result,
      'imageUrls': imageUrls,
      if (pendingPhotos.isNotEmpty) 'pendingPhotos': pendingPhotos,
      'savedAt': DateTime.now().toUtc().toIso8601String(),
    };
    await prefs.setString('$_prefix$taskId', jsonEncode(data));
  }

  /// `pendingPhotos`: mã các ảnh chưa tải lên được, tệp nằm trong [PendingPhotoStore].
  static Future<
    ({
      String result,
      List<String> imageUrls,
      List<String> pendingPhotos,
      DateTime savedAt,
    })?
  >
  getDraft(String taskId) async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString('$_prefix$taskId');
    if (raw == null) return null;
    try {
      final map = jsonDecode(raw) as Map<String, dynamic>;
      final result = map['result'] as String? ?? '';
      final images =
          (map['imageUrls'] as List<dynamic>?)
              ?.map((e) => e.toString())
              .toList() ??
          <String>[];
      final pending =
          (map['pendingPhotos'] as List<dynamic>?)
              ?.map((e) => e.toString())
              .toList() ??
          <String>[];
      final savedAt =
          DateTime.tryParse(map['savedAt'] as String? ?? '') ?? DateTime.now();
      return (
        result: result,
        imageUrls: images,
        pendingPhotos: pending,
        savedAt: savedAt,
      );
    } catch (_) {
      return null;
    }
  }

  /// Xoá bản nháp cùng các tệp ảnh chờ tải của nó.
  static Future<void> clearDraft(String taskId) async {
    final draft = await getDraft(taskId);
    for (final id in draft?.pendingPhotos ?? const <String>[]) {
      await PendingPhotoStore.delete(id);
    }
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove('$_prefix$taskId');
  }

  static Future<bool> hasDraft(String taskId) async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.containsKey('$_prefix$taskId');
  }
}
