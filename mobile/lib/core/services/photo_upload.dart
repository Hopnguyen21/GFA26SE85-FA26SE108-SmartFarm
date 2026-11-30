import 'dart:typed_data';

import 'package:image_picker/image_picker.dart';

import '../utils/image_compress.dart';
import 'api_service.dart';

/// Ảnh đã đọc và tối ưu, sẵn sàng tải lên (hoặc giữ lại để thử lại).
class PreparedPhoto {
  final String fileName;
  final Uint8List bytes;
  const PreparedPhoto({required this.fileName, required this.bytes});

  static Future<PreparedPhoto> fromFile(XFile photo) async {
    final raw = await photo.readAsBytes();
    if (raw.isEmpty) throw StateError('Ảnh trống.');
    final optimized = await ImageCompressUtil.optimizeForUpload(raw);
    return PreparedPhoto(
      fileName: ImageCompressUtil.uploadFileName(photo.name, raw, optimized),
      bytes: optimized,
    );
  }

  /// Trả về địa chỉ HTTPS của ảnh trên máy chủ.
  Future<String> upload(String folder) async {
    final result = await MediaApi.uploadFile(
      fileName: fileName,
      bytes: bytes,
      folder: folder,
    );
    if (result.secureUrl.isEmpty) {
      throw Exception('Máy chủ chưa trả về địa chỉ ảnh.');
    }
    return result.secureUrl;
  }
}
