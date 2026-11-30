import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

/// Ảnh đã chọn nhưng chưa tải lên được (mất mạng...): giữ tệp trên máy để thử lại sau.
///
/// Mỗi ảnh được nhận diện bằng tên tệp, không lưu đường dẫn đầy đủ vì thư mục ứng dụng có thể đổi sau khi cập nhật.
/// Nền tảng không ghi được tệp (web) thì [save] ném lỗi và nơi gọi chỉ giữ ảnh trong bộ nhớ.
class PendingPhotoStore {
  PendingPhotoStore._();

  static const _folder = 'pending_photos';

  @visibleForTesting
  static Future<Directory> Function() rootDirectory =
      getApplicationDocumentsDirectory;

  static Future<Directory> _directory() async =>
      Directory('${(await rootDirectory()).path}/$_folder');

  static Future<String> save(String fileName, Uint8List bytes) async {
    if (kIsWeb) {
      throw UnsupportedError('PendingPhotoStore is not supported on web.');
    }
    var safe = fileName.replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '_');
    // Giữ phần cuối để không mất đuôi tệp.
    if (safe.length > 80) safe = safe.substring(safe.length - 80);
    final id = '${DateTime.now().microsecondsSinceEpoch}_$safe';
    final directory = await _directory();
    directory.createSync(recursive: true);
    File('${directory.path}/$id').writeAsBytesSync(bytes, flush: true);
    return id;
  }

  /// Tên tệp gốc (dùng khi tải lên lại).
  static String fileNameOf(String id) => id.substring(id.indexOf('_') + 1);

  /// null nếu tệp không còn.
  static Future<Uint8List?> read(String id) async {
    if (kIsWeb) return null;
    try {
      final file = File('${(await _directory()).path}/$id');
      return file.existsSync() ? file.readAsBytesSync() : null;
    } catch (_) {
      return null;
    }
  }

  static Future<void> delete(String id) async {
    if (kIsWeb) return;
    try {
      final file = File('${(await _directory()).path}/$id');
      if (file.existsSync()) file.deleteSync();
    } catch (_) {}
  }

  static Future<void> clearAll() async {
    if (kIsWeb) return;
    try {
      final directory = await _directory();
      if (directory.existsSync()) directory.deleteSync(recursive: true);
    } catch (_) {}
  }
}
