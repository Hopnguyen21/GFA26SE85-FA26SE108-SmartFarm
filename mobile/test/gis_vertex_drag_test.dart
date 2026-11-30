import 'dart:io';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:smartfarm_mobile/core/widgets/mini_gis_map_picker.dart';

const _box = [
  LatLng(11.9415, 108.4568),
  LatLng(11.9415, 108.4582),
  LatLng(11.9405, 108.4582),
  LatLng(11.9405, 108.4568),
];

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() {
    final tmp = Directory.systemTemp.createTempSync('gis_drag_test').path;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/path_provider'),
          (_) async => tmp,
        );
  });

  /// Giống form "Tạo Zone": bản đồ nằm trong bottom sheet cuộn được (kéo xuống đóng sheet).
  Future<(List<List<LatLng>>, ScrollController)> openSheet(
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final changes = <List<LatLng>>[];
    final scroll = ScrollController();
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => showModalBottomSheet<void>(
                context: context,
                isScrollControlled: true,
                builder: (_) => SizedBox(
                  height: 700,
                  child: SingleChildScrollView(
                    controller: scroll,
                    child: Column(
                      children: [
                        const SizedBox(height: 200),
                        MiniGISMapPicker(
                          initialCenter: const LatLng(11.9410, 108.4575),
                          initialPolygon: _box,
                          level: 'ZONE',
                          autoResolveOnInit: false,
                          onPolygonChanged: (p) => changes.add(List.of(p)),
                        ),
                        const SizedBox(height: 900),
                      ],
                    ),
                  ),
                ),
              ),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    scroll.jumpTo(100);
    await tester.pump(const Duration(milliseconds: 400));
    return (changes, scroll);
  }

  /// Ngón tay thật di chuyển từng chút một (không nhảy một phát như tester.drag).
  Future<void> fingerDrag(WidgetTester tester, Offset from, Offset step) async {
    final g = await tester.startGesture(from, kind: PointerDeviceKind.touch);
    for (var i = 0; i < 12; i++) {
      await g.moveBy(step);
      await tester.pump(const Duration(milliseconds: 16));
    }
    await g.up();
    await tester.pump(const Duration(milliseconds: 400));
  }

  for (final (name, step) in [
    ('xuống dưới', const Offset(0, 5)),
    ('lên trên', const Offset(0, -5)),
    ('ngang', const Offset(5, 0)),
  ]) {
    testWidgets('kéo đỉnh #1 $name: đỉnh di chuyển, trang không cuộn', (
      tester,
    ) async {
      final (changes, scroll) = await openSheet(tester);
      final offsetBefore = scroll.offset;
      final handle = tester.getCenter(find.text('#1')) + const Offset(0, 20);
      await fingerDrag(tester, handle, step);

      expect(changes, isNotEmpty, reason: 'đỉnh không nhận được cử chỉ kéo');
      final moved = changes.last;
      expect(moved.first, isNot(_box.first));
      expect(moved.sublist(1), _box.sublist(1), reason: 'chỉ đỉnh #1 đổi');
      if (step.dy > 0) expect(moved.first.latitude, lessThan(11.9415));
      if (step.dy < 0) expect(moved.first.latitude, greaterThan(11.9415));
      if (step.dx > 0) expect(moved.first.longitude, greaterThan(108.4568));
      expect(scroll.offset, offsetBefore);
      expect(find.byType(MiniGISMapPicker), findsOneWidget);
    });
  }

  testWidgets('đỉnh đi đúng theo ngón tay (cả 4 đỉnh)', (tester) async {
    final (changes, _) = await openSheet(tester);
    final map = tester.widget<FlutterMap>(find.byType(FlutterMap));
    final camera = map.mapController!.camera;
    // Đặt tay lệch tâm chấm vài px như người dùng thật; mỗi đỉnh kéo một hướng.
    for (final (i, delta) in const [
      Offset(-36, -24),
      Offset(36, -24),
      Offset(36, 24),
      Offset(-24, 36),
    ].indexed) {
      final current = changes.isEmpty ? _box : changes.last;
      final origin = tester.getTopLeft(find.byType(FlutterMap));
      final before = origin + camera.latLngToScreenOffset(current[i]);
      await fingerDrag(tester, before + const Offset(4, 6), delta / 12);
      final after =
          tester.getTopLeft(find.byType(FlutterMap)) +
          camera.latLngToScreenOffset(changes.last[i]);
      expect(
        (after - before - delta).distance,
        lessThan(1.5),
        reason: 'đỉnh #${i + 1}: đi ${after - before}, ngón tay đi $delta',
      );
    }
  });

  testWidgets(
    'chạm đỉnh để chọn, chạm lại để bỏ chọn (không làm đổi ranh giới)',
    (tester) async {
      final (changes, _) = await openSheet(tester);
      final before = changes.length;
      final handle = tester.getCenter(find.text('#1')) + const Offset(0, 20);
      await tester.tapAt(handle);
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.textContaining('Đang chọn đỉnh #1'), findsOneWidget);
      await tester.tapAt(handle);
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.textContaining('Đang chọn đỉnh #1'), findsNothing);
      expect(changes.length, before);
    },
  );
  testWidgets('vẽ Zone: hiện diện tích Thửa đất mẹ (theo dữ liệu đã lưu)', (
    tester,
  ) async {
    Widget picker(double? stored) => MaterialApp(
      home: Scaffold(
        body: MiniGISMapPicker(
          initialCenter: const LatLng(11.9410, 108.4575),
          initialPolygon: _box,
          parentPolygon: _box,
          parentAreaM2: stored,
          level: 'ZONE',
          autoResolveOnInit: false,
        ),
      ),
    );
    await tester.pumpWidget(picker(25426));
    await tester.pump();
    expect(find.text('Thửa đất: 25.426 m²'), findsOneWidget);
    // Không có số đã lưu thì tính từ ranh giới thửa (~110 m × 152 m).
    await tester.pumpWidget(picker(null));
    await tester.pump();
    expect(
      find.textContaining(RegExp(r'Thửa đất: 16\.\d{3} m²')),
      findsOneWidget,
    );
  });
}
