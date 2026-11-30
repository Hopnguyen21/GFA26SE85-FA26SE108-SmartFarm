// Ảnh tải lên không được mang theo toạ độ GPS, nhưng phải còn xem được đúng chiều.
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:smartfarm_mobile/core/services/api_service.dart';
import 'package:smartfarm_mobile/core/utils/image_metadata.dart';

const _secret = 'GPS-10.762622,106.660172';

List<int> _segment(int marker, List<int> payload) => [
  0xFF,
  marker,
  (payload.length + 2) >> 8,
  (payload.length + 2) & 0xFF,
  ...payload,
];

/// EXIF little-endian có thẻ hướng xoay, kèm chuỗi bí mật đóng vai dữ liệu GPS.
List<int> _exif(int orientation) => [
  ...'Exif\x00\x00'.codeUnits,
  0x49,
  0x49,
  0x2A,
  0x00,
  8,
  0,
  0,
  0,
  1,
  0,
  0x12,
  0x01,
  3,
  0,
  1,
  0,
  0,
  0,
  orientation,
  0,
  0,
  0,
  0,
  0,
  0,
  0,
  ...ascii.encode(_secret),
];

/// Chèn các đoạn siêu dữ liệu ngay sau SOI và nối một "ảnh phụ" sau ảnh chính.
Uint8List _withMetadata(Uint8List jpeg, {int? orientation}) =>
    Uint8List.fromList([
      0xFF,
      0xD8,
      if (orientation != null) ..._segment(0xE1, _exif(orientation)),
      ..._segment(0xE1, ascii.encode('http://ns.adobe.com/xap/1.0/ $_secret')),
      ..._segment(0xE2, ascii.encode('MPF\x00$_secret')),
      ..._segment(0xE2, ascii.encode('ICC_PROFILE\x00giu-lai')),
      ..._segment(0xED, ascii.encode('Photoshop $_secret')),
      ..._segment(0xFE, ascii.encode(_secret)),
      ...jpeg.sublist(2),
      0xFF,
      0xD8,
      ...ascii.encode(_secret),
      0xFF,
      0xD9,
    ]);

Future<(int, int)> _size(Uint8List bytes) async {
  final codec = await ui.instantiateImageCodec(bytes);
  final image = (await codec.getNextFrame()).image;
  return (image.width, image.height);
}

bool _contains(List<int> bytes, String text) =>
    latin1.decode(bytes).contains(text);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final photo = File('assets/images/banner.jpg').readAsBytesSync();

  test('JPEG: bỏ GPS/XMP/ảnh phụ, giữ hồ sơ màu và vẫn giải mã được', () async {
    final (width, height) = await _size(photo);
    final tagged = _withMetadata(photo);
    expect(_contains(tagged, _secret), isTrue);

    final clean = stripImageMetadata(tagged);

    expect(_contains(clean, _secret), isFalse);
    expect(_contains(clean, 'ICC_PROFILE'), isTrue);
    expect(_contains(clean, 'Exif'), isFalse);
    expect(clean.sublist(clean.length - 2), [0xFF, 0xD9]);
    expect(await _size(clean), (width, height));
    expect(stripImageMetadata(clean), clean);
  });

  test('JPEG: ảnh chụp xoay vẫn hiển thị đúng chiều', () async {
    final (width, height) = await _size(photo);
    expect(width, isNot(height));
    final tagged = _withMetadata(photo, orientation: 6);

    final clean = stripImageMetadata(tagged);

    expect(_contains(clean, _secret), isFalse);
    // Hướng 6 = xoay 90 độ: chiều rộng và cao đổi chỗ, giống ảnh gốc còn EXIF.
    expect(await _size(clean), (height, width));
    expect(await _size(clean), await _size(tagged));
  });

  test('PNG: bỏ khối chữ và EXIF', () async {
    final recorder = ui.PictureRecorder();
    ui.Canvas(
      recorder,
    ).drawRect(const ui.Rect.fromLTWH(0, 0, 4, 2), ui.Paint());
    final image = await recorder.endRecording().toImage(4, 2);
    final png = (await image.toByteData(
      format: ui.ImageByteFormat.png,
    ))!.buffer.asUint8List();
    List<int> chunk(String type) {
      final data = ascii.encode(_secret);
      return [0, 0, 0, data.length, ...ascii.encode(type), ...data, 0, 0, 0, 0];
    }

    // IHDR dài 25 byte, đứng ngay sau chữ ký 8 byte.
    final tagged = Uint8List.fromList([
      ...png.sublist(0, 33),
      ...chunk('tEXt'),
      ...chunk('eXIf'),
      ...png.sublist(33),
    ]);

    final clean = stripImageMetadata(tagged);

    expect(clean, png);
    expect(await _size(clean), (4, 2));
  });

  test('tệp lạ hoặc hỏng được giữ nguyên', () {
    for (final bytes in [
      Uint8List.fromList([1, 2, 3]),
      Uint8List.fromList(ascii.encode('%PDF-1.7 noi dung')),
      Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xE1, 0xFF, 0xFF, 1]),
      Uint8List(0),
    ]) {
      expect(identical(stripImageMetadata(bytes), bytes), isTrue);
    }
  });

  test('mọi lượt tải lên đều gửi ảnh đã gỡ siêu dữ liệu', () async {
    late List<int> sent;
    ApiService.setClientForTesting(
      MockClient((request) async {
        sent = request.bodyBytes;
        return http.Response(
          '{"secureUrl":"https://res.cloudinary.com/demo/p.jpg"}',
          200,
        );
      }),
    );
    addTearDown(ApiService.resetClientForTesting);

    await MediaApi.uploadFile(
      fileName: 'p.jpg',
      bytes: _withMetadata(photo, orientation: 6),
      folder: 'tasks',
    );

    expect(_contains(sent, 'filename="p.jpg"'), isTrue);
    expect(_contains(sent, _secret), isFalse);
  });
}
