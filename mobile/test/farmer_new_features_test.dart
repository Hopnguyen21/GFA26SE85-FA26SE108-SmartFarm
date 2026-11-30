import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:smartfarm_mobile/core/models/models.dart';
import 'package:smartfarm_mobile/core/providers/farm_provider.dart';
import 'package:smartfarm_mobile/features/farmer/farmer_dashboard_screen.dart';

ZoneModel _zone(String id, String name, {bool fresh = true}) => ZoneModel(
  zoneId: id,
  farmId: 'f1',
  name: name,
  currentCrop: 'Dưa lưới',
  currentStage: 'Nuôi trái',
  areaM2: 800,
  currentSoilMoisture: 65.0,
  currentTemp: 26.5,
  currentHumidity: 75.0,
  currentLux: 600,
  telemetryIsFresh: fresh,
);

FarmProvider _provider() {
  final p = FarmProvider();
  p.switchRole('FARMER');
  p.setMeForTesting({
    'userId': 'u1',
    'fullName': 'Nông Dân Test',
    'role': 'Farmer',
    'zoneAccess': [
      {'zoneId': 'z1', 'canControl': true},
    ],
  });
  p.setZonesForTesting([_zone('z1', 'Nhà màng 01')]);
  return p;
}

Future<void> _pump(WidgetTester t, FarmProvider p) async {
  t.view.physicalSize = const Size(420, 2400);
  t.view.devicePixelRatio = 1.0;
  addTearDown(t.view.resetPhysicalSize);
  addTearDown(t.view.resetDevicePixelRatio);
  await t.pumpWidget(
    ChangeNotifierProvider<FarmProvider>.value(
      value: p,
      child: const MaterialApp(home: FarmerDashboardScreen()),
    ),
  );
  await t.pump();
}

void main() {
  group('Farmer Dashboard New Features & Emergency Safety', () {
    testWidgets('hiển thị nút Dừng khẩn cấp và Lịch sử cảm biến trong Lối tắt', (t) async {
      final p = _provider();
      await _pump(t, p);

      // Verify the 6 quick tiles exist
      expect(find.text('Bật tưới nhanh'), findsOneWidget);
      expect(find.text('Dừng khẩn cấp'), findsOneWidget);
      expect(find.text('Ngắt toàn bộ máy bơm'), findsOneWidget);
      expect(find.text('Công việc của tôi'), findsOneWidget);
      expect(find.text('Cảnh báo vi khí hậu'), findsOneWidget);
      expect(find.text('Bản đồ GIS & Node'), findsOneWidget);
      expect(find.text('Lịch sử cảm biến'), findsOneWidget);

      p.dispose();
    });

    testWidgets('nhấn Dừng khẩn cấp mở hộp thoại xác nhận với cảnh báo đỏ', (t) async {
      final p = _provider();
      await _pump(t, p);

      await t.tap(find.text('Dừng khẩn cấp'));
      await t.pumpAndSettle();

      expect(find.text('Dừng Khẩn Cấp Hệ Thống'), findsOneWidget);
      expect(find.textContaining('ngắt điện và tắt TOÀN BỘ máy bơm'), findsOneWidget);
      expect(find.text('Hủy bỏ'), findsOneWidget);
      expect(find.text('DỪNG KHẨN CẤP'), findsOneWidget);

      // Cancel dialog
      await t.tap(find.text('Hủy bỏ'));
      await t.pumpAndSettle();

      expect(find.text('Dừng Khẩn Cấp Hệ Thống'), findsNothing);
      p.dispose();
    });
  });
}
