import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:smartfarm_mobile/core/models/models.dart';
import 'package:smartfarm_mobile/core/providers/farm_provider.dart';
import 'package:smartfarm_mobile/features/tasks/notification_navigation.dart';
import 'package:smartfarm_mobile/features/profile/connection_notification_screens.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('không báo đã gửi thông báo thử nếu dịch vụ chưa sẵn sàng', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(
      const MaterialApp(home: NotificationSettingsScreen()),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Gửi thông báo thử nghiệm'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Không gửi được thông báo thử'), findsOneWidget);
    expect(find.textContaining('Đã gửi yêu cầu'), findsNothing);
  });

  test('Service: KTV mở chi tiết yêu cầu, Owner mở danh sách yêu cầu', () {
    expect(
      notificationDestination(
        type: 'Service',
        referenceId: 'sr1',
        role: 'TECHNICIAN',
      ),
      NotificationDestination.serviceRequest,
    );
    expect(
      notificationDestination(
        type: 'Service',
        referenceId: '',
        role: 'TECHNICIAN',
      ),
      NotificationDestination.none,
    );
    expect(
      notificationDestination(
        type: 'Service',
        referenceId: 'sr1',
        role: 'OWNER',
      ),
      NotificationDestination.ownerRequests,
    );
    expect(
      notificationDestination(
        type: 'Service',
        referenceId: 'sr1',
        role: 'FARMER',
      ),
      NotificationDestination.none,
    );
  });

  test(
    'Contract (sắp hết hạn): Owner mở màn Hợp đồng, vai trò khác chỉ đánh dấu đã đọc',
    () {
      expect(
        notificationDestination(
          type: 'Contract',
          referenceId: 'c',
          role: 'OWNER',
        ),
        NotificationDestination.contracts,
      );
      expect(
        notificationDestination(
          type: 'Contract',
          referenceId: 'c',
          role: 'FARMER',
        ),
        NotificationDestination.none,
      );
      expect(notificationTypeLabel('Contract'), 'Hợp đồng');
    },
  );

  test(
    'Contract (nhắc nghiệm thu): Owner mở Yêu cầu hỗ trợ, KTV mở chi tiết phiếu theo srId',
    () {
      const ownerRef = 'acceptance-reminder:owner:sr-abc-123:d3';
      const staffRef = 'acceptance-reminder:staff:sr-abc-123:d7';
      expect(acceptanceReminderRequestId(ownerRef), 'sr-abc-123');
      expect(acceptanceReminderRequestId(staffRef), 'sr-abc-123');
      expect(
        notificationDestination(
          type: 'Contract',
          referenceId: ownerRef,
          role: 'OWNER',
        ),
        NotificationDestination.ownerRequests,
      );
      expect(
        notificationDestination(
          type: 'Contract',
          referenceId: staffRef,
          role: 'TECHNICIAN',
        ),
        NotificationDestination.serviceRequest,
      );
      expect(
        notificationDestination(
          type: 'Contract',
          referenceId: staffRef,
          role: 'FARMER',
        ),
        NotificationDestination.none,
      );
    },
  );

  test(
    'StockOut mở màn xuất kho cho KTV; Alert mở ZoneDetail; loại khác chỉ đánh dấu đã đọc',
    () {
      expect(
        notificationDestination(
          type: 'StockOut',
          referenceId: 'v1',
          role: 'TECHNICIAN',
        ),
        NotificationDestination.stockOut,
      );
      expect(
        notificationDestination(
          type: 'Alert',
          referenceId: 'a1',
          role: 'OWNER',
        ),
        NotificationDestination.zoneDetail,
      );
      expect(
        notificationDestination(
          type: 'Alert',
          referenceId: 'a1',
          role: 'FARMER',
        ),
        NotificationDestination.zoneDetail,
      );
      expect(notificationTypeLabel('Service'), 'Lắp đặt');
      expect(notificationTypeLabel('IoT'), 'IoT');
    },
  );

  test(
    'resolveZoneForAlert & resolveZoneForNotification: tìm theo zoneId, theo tên, hoặc nội dung thông báo',
    () {
      final p = FarmProvider();
      final z1 = ZoneModel(
        zoneId: 'z_tomato',
        farmId: 'f1',
        name: 'Nhà Cà Chua',
        currentCrop: 'Cà chua',
        currentStage: 'Ra hoa',
        areaM2: 500,
        currentSoilMoisture: 60,
        currentTemp: 25,
        currentHumidity: 70,
        currentLux: 500,
        telemetryIsFresh: true,
      );
      final z2 = ZoneModel(
        zoneId: 'z_lettuce',
        farmId: 'f1',
        name: 'Nhà Xà Lách',
        currentCrop: 'Xà lách',
        currentStage: 'Cây con',
        areaM2: 300,
        currentSoilMoisture: 50,
        currentTemp: 22,
        currentHumidity: 65,
        currentLux: 400,
        telemetryIsFresh: true,
      );
      p.setZonesForTesting([z1, z2]);

      // 1. Khớp theo zoneId
      final altById = AlertModel(
        alertId: 'a1',
        title: 'Cảnh báo nhiệt độ',
        message: 'Nhiệt độ cao',
        severity: 'WARNING',
        time: '12:00',
        zoneId: 'z_tomato',
      );
      expect(
        resolveZoneForAlert(alt: altById, provider: p)?.zoneId,
        'z_tomato',
      );

      // 2. Khớp theo tên zone trong title / message khi zoneId rỗng (giống hình user gửi)
      final altByTitle = AlertModel(
        alertId: 'a2',
        title:
            '[CẢNH BÁO MÔI TRƯỜNG] Độ ẩm không khí bất thường tại Nhà Cà Chua',
        message:
            'Độ ẩm không khí ghi nhận mức 65.1% (vượt ngưỡng cho phép 70 - 80%).',
        severity: 'WARNING',
        time: '12:00',
        zoneId: '',
      );
      expect(
        resolveZoneForAlert(alt: altByTitle, provider: p)?.name,
        'Nhà Cà Chua',
      );

      // 3. Khớp theo zoneName
      final altByName = AlertModel(
        alertId: 'a3',
        title: 'Cảnh báo',
        message: 'Độ ẩm thấp',
        severity: 'WARNING',
        time: '12:00',
        zoneName: 'Nhà Xà Lách',
      );
      expect(
        resolveZoneForAlert(alt: altByName, provider: p)?.zoneId,
        'z_lettuce',
      );

      // 4. resolveZoneForNotification tương tự
      final notif = AppNotificationModel(
        notificationId: 'n1',
        title: '[CẢNH BÁO] Độ ẩm bất thường tại Nhà Cà Chua',
        message: 'Kiểm tra hệ thống tưới',
        type: 'Alert',
        createdAt: '2026-11-19T10:00:00Z',
      );
      expect(
        resolveZoneForNotification(notif: notif, provider: p)?.name,
        'Nhà Cà Chua',
      );
    },
  );

  test(
    'M9: Không khớp nhầm "Nhà màng 1" khi thông báo ghi "Nhà màng 10" và không fallback bừa bãi',
    () {
      final p = FarmProvider();
      final z1 = ZoneModel(
        zoneId: 'z1',
        farmId: 'f1',
        name: 'Nhà màng 1',
        currentCrop: '',
        currentStage: '',
        areaM2: 100,
        currentSoilMoisture: 0,
        currentTemp: 0,
        currentHumidity: 0,
        currentLux: 0,
        telemetryIsFresh: false,
      );
      final z10 = ZoneModel(
        zoneId: 'z10',
        farmId: 'f1',
        name: 'Nhà màng 10',
        currentCrop: '',
        currentStage: '',
        areaM2: 100,
        currentSoilMoisture: 0,
        currentTemp: 0,
        currentHumidity: 0,
        currentLux: 0,
        telemetryIsFresh: false,
      );
      // z1 đứng trước z10 trong danh sách
      p.setZonesForTesting([z1, z10]);

      final notif10 = AppNotificationModel(
        notificationId: 'n10',
        title: 'Cảnh báo vi khí hậu',
        message: 'Nhiệt độ vượt ngưỡng tại Nhà màng 10',
        type: 'Alert',
        createdAt: '2026-11-30T10:00:00Z',
      );

      // Phải khớp chính xác Nhà màng 10, tuyệt đối không được khớp nhầm Nhà màng 1
      final resolved10 = resolveZoneForNotification(
        notif: notif10,
        provider: p,
      );
      expect(resolved10?.zoneId, 'z10');
      expect(resolved10?.name, 'Nhà màng 10');

      // Khi thông báo không nhắc tới Zone nào và không có referenceId/targetUrl hợp lệ:
      // Trả về null thay vì tự tiện gán sang z1 (tránh đưa người dùng sang công tắc Zone khác)
      final notifGeneral = AppNotificationModel(
        notificationId: 'ng',
        title: 'Cảnh báo hệ thống máy chủ',
        message: 'Mất kết nối gateway ngoại vi',
        type: 'Alert',
        createdAt: '2026-11-30T10:00:00Z',
      );
      expect(
        resolveZoneForNotification(notif: notifGeneral, provider: p),
        isNull,
      );
    },
  );

  test('Điều hướng mở rộng: Advice, Inventory, IoT, và Task qua referenceId', () {
    expect(
      notificationDestination(type: 'Advice', referenceId: null, role: 'OWNER'),
      NotificationDestination.aiAssistant,
    );
    // Backend AiAdvisoryController chỉ cho phép FarmOwner hỏi AI ([Authorize(Roles = "FarmOwner")]).
    expect(
      notificationDestination(
        type: 'Advice',
        referenceId: null,
        role: 'FARMER',
      ),
      NotificationDestination.none,
    );
    // Kho vật tư nông nghiệp của Owner/Farmer đã được tắt; chỉ KTV mở Xuất kho thiết bị.
    expect(
      notificationDestination(
        type: 'Inventory',
        referenceId: null,
        role: 'OWNER',
      ),
      NotificationDestination.none,
    );
    expect(
      notificationDestination(
        type: 'Inventory',
        referenceId: null,
        role: 'TECHNICIAN',
      ),
      NotificationDestination.stockOut,
    );
    expect(
      notificationDestination(type: 'IoT', referenceId: null, role: 'OWNER'),
      NotificationDestination.devices,
    );
    expect(
      notificationDestination(
        type: 'IoT',
        referenceId: null,
        role: 'TECHNICIAN',
      ),
      NotificationDestination.devices,
    );
    expect(
      taskIdFromNotification(
        targetUrl: '/owner/tasks?taskId=t123',
        referenceId: 't999',
      ),
      't123',
    );
    expect(
      taskIdFromNotification(targetUrl: null, referenceId: 't999'),
      't999',
    );
    // ReferenceId dạng khóa chống trùng từ backend không được truyền thẳng làm taskId
    expect(
      taskIdFromNotification(
        targetUrl: null,
        referenceId: 'ft:abc:f:1:v1:assigned',
      ),
      isNull,
    );
    expect(
      taskIdFromNotification(
        targetUrl: null,
        referenceId: 'farm-task:1:assigned',
      ),
      isNull,
    );
  });

  test(
    'resolveZoneForNotification: hỗ trợ đường dẫn /zones/{id} trong targetUrl',
    () {
      final p = FarmProvider();
      final z1 = ZoneModel(
        zoneId: '11111111-2222-3333-4444-555555555555',
        farmId: 'f1',
        name: 'Nhà màng A',
        currentCrop: '',
        currentStage: '',
        areaM2: 100,
        currentSoilMoisture: 0,
        currentTemp: 0,
        currentHumidity: 0,
        currentLux: 0,
        telemetryIsFresh: false,
      );
      p.setZonesForTesting([z1]);

      final notif = AppNotificationModel(
        notificationId: 'n-path',
        title: 'Cảnh báo môi trường',
        message: 'Kiểm tra hệ thống',
        type: 'Alert',
        targetUrl: '/owner/zones/11111111-2222-3333-4444-555555555555',
        createdAt: '2026-12-01T10:00:00Z',
      );
      expect(
        resolveZoneForNotification(notif: notif, provider: p)?.zoneId,
        z1.zoneId,
      );
      p.dispose();
    },
  );

  test(
    'Tuyệt đối không dùng mock data: không tự tạo fake ZoneModel khi Zone không tồn tại',
    () {
      final p = FarmProvider();
      p.setZonesForTesting([]); // Không có zone nào trong hệ thống

      final alertUnknown = AlertModel(
        alertId: 'a_unknown',
        title: 'Cảnh báo vi khí hậu',
        message: 'Nhiệt độ bất thường',
        severity: 'WARNING',
        time: '12:00',
        zoneId: 'non_existent_zone',
        zoneName: 'Khu vực chưa xác định',
      );
      // Phải trả về null, không được sinh fake ZoneModel 'unknown_zone'
      expect(resolveZoneForAlert(alt: alertUnknown, provider: p), isNull);

      final notifUnknown = AppNotificationModel(
        notificationId: 'n_unknown',
        title: 'Cảnh báo vi khí hậu',
        message: 'Sự cố tại Khu vực 99',
        type: 'Alert',
        referenceId: 'non_existent_zone',
        createdAt: '2026-11-30T10:00:00Z',
      );
      expect(
        resolveZoneForNotification(notif: notifUnknown, provider: p),
        isNull,
      );
    },
  );
}
