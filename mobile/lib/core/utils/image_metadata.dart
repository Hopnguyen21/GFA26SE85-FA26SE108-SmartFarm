/// Gỡ siêu dữ liệu (toạ độ GPS, thông tin máy, ghi chú...) khỏi ảnh trước khi tải lên: link ảnh là công khai,
/// còn Android và iOS có thể chép nguyên EXIF của ảnh chụp sang ảnh đã thu nhỏ.
///
/// Không giải mã lại ảnh nên không giảm chất lượng. Hỗ trợ JPEG và PNG; định dạng khác hoặc tệp sai cấu trúc
/// được trả về nguyên vẹn.
library;

import 'dart:typed_data';

const _pngSignature = [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A];
const _pngMetadataChunks = {'eXIf', 'tEXt', 'zTXt', 'iTXt', 'tIME'};

Uint8List stripImageMetadata(Uint8List bytes) {
  if (bytes.length > 3 && bytes[0] == 0xFF && bytes[1] == 0xD8) {
    return _stripJpeg(bytes) ?? bytes;
  }
  if (bytes.length > 8 && _startsWith(bytes, 0, _pngSignature)) {
    return _stripPng(bytes) ?? bytes;
  }
  return bytes;
}

bool _startsWith(Uint8List bytes, int offset, List<int> prefix) {
  if (offset + prefix.length > bytes.length) return false;
  for (var i = 0; i < prefix.length; i++) {
    if (bytes[offset + i] != prefix[i]) return false;
  }
  return true;
}

/// Đi qua từng đoạn của JPEG, chỉ giữ phần cần để hiển thị. null nếu sai cấu trúc.
Uint8List? _stripJpeg(Uint8List bytes) {
  final kept = BytesBuilder();
  int? orientation;
  var i = 2;
  while (i + 1 < bytes.length) {
    if (bytes[i] != 0xFF) return null;
    final marker = bytes[i + 1];
    if (marker == 0xFF) {
      i++; // byte đệm
      continue;
    }
    if (marker == 0xD9) {
      // Hết ảnh chính: bỏ mọi thứ nối phía sau (ảnh phụ, khối dữ liệu của hãng máy).
      kept.add(const [0xFF, 0xD9]);
      break;
    }
    if (marker == 0x01 || (marker >= 0xD0 && marker <= 0xD7)) {
      kept.add([0xFF, marker]);
      i += 2;
      continue;
    }
    if (i + 4 > bytes.length) return null;
    final length = (bytes[i + 2] << 8) | bytes[i + 3];
    var end = i + 2 + length;
    if (length < 2 || end > bytes.length) return null;

    final isApp = marker >= 0xE0 && marker <= 0xEF;
    final isExif =
        marker == 0xE1 && _startsWith(bytes, i + 4, 'Exif\x00\x00'.codeUnits);
    if (isExif && i + 10 <= end) {
      orientation ??= _orientation(Uint8List.sublistView(bytes, i + 10, end));
    }
    // APP0 (JFIF), hồ sơ màu ICC và APP14 (Adobe) ảnh hưởng cách hiển thị; các APP còn lại và chú thích thì bỏ.
    final keep = isApp
        ? marker == 0xE0 ||
              marker == 0xEE ||
              (marker == 0xE2 &&
                  _startsWith(bytes, i + 4, 'ICC_PROFILE\x00'.codeUnits))
        : marker != 0xFE;

    if (marker == 0xDA) {
      // Dữ liệu điểm ảnh kéo dài tới dấu đoạn kế tiếp (FF00 và FFD0-D7 nằm trong dữ liệu).
      while (end < bytes.length) {
        if (bytes[end] == 0xFF && end + 1 < bytes.length) {
          final next = bytes[end + 1];
          if (next != 0x00 && !(next >= 0xD0 && next <= 0xD7)) break;
        }
        end++;
      }
    }
    if (keep) kept.add(Uint8List.sublistView(bytes, i, end));
    i = end;
  }

  final body = kept.takeBytes();
  return (BytesBuilder()
        ..add(const [0xFF, 0xD8])
        // Máy ảnh thường lưu điểm ảnh nằm ngang kèm hướng xoay: phải giữ hướng, nếu không ảnh bị lật.
        ..add(
          orientation != null && orientation > 1 && orientation <= 8
              ? _orientationOnlyExif(orientation)
              : const <int>[],
        )
        ..add(body))
      .takeBytes();
}

/// Giá trị thẻ Orientation (0x0112) trong khối TIFF của EXIF.
int? _orientation(Uint8List tiff) {
  if (tiff.length < 8) return null;
  final data = ByteData.sublistView(tiff);
  final order = tiff[0] == 0x49 ? Endian.little : Endian.big;
  final directory = data.getUint32(4, order);
  if (directory + 2 > tiff.length) return null;
  final count = data.getUint16(directory, order);
  for (var n = 0; n < count; n++) {
    final entry = directory + 2 + n * 12;
    if (entry + 12 > tiff.length) return null;
    if (data.getUint16(entry, order) == 0x0112) {
      return data.getUint16(entry + 8, order);
    }
  }
  return null;
}

/// Đoạn APP1 tối thiểu chỉ chứa hướng xoay.
List<int> _orientationOnlyExif(int orientation) => [
  0xFF, 0xE1, 0x00, 0x22, // độ dài 34
  ...'Exif\x00\x00'.codeUnits,
  0x4D, 0x4D, 0x00, 0x2A, 0x00, 0x00, 0x00, 0x08, // TIFF big-endian
  0x00, 0x01, // một thẻ
  0x01, 0x12, 0x00, 0x03, 0x00, 0x00, 0x00, 0x01, 0x00, orientation, 0x00, 0x00,
  0x00, 0x00, 0x00, 0x00, // không còn thư mục khác
];

Uint8List? _stripPng(Uint8List bytes) {
  final kept = BytesBuilder()..add(_pngSignature);
  final data = ByteData.sublistView(bytes);
  var i = _pngSignature.length;
  while (i + 12 <= bytes.length) {
    final end = i + 12 + data.getUint32(i);
    if (end > bytes.length) return null;
    final type = String.fromCharCodes(bytes, i + 4, i + 8);
    if (!_pngMetadataChunks.contains(type)) {
      kept.add(Uint8List.sublistView(bytes, i, end));
    }
    if (type == 'IEND') return kept.takeBytes();
    i = end;
  }
  return null;
}
