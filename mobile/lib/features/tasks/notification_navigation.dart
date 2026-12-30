import 'package:flutter/material.dart';

import '../ai/ai_screen.dart';
import '../contracts/contracts_depreciation_screen.dart';
import '../devices/device_health_screen.dart';
import '../devices/technician_devices_screen.dart';
import '../inventory/stock_out_screen.dart';
import '../support/support_requests_screen.dart';
import '../support/technician_maintenance_screen.dart';
import '../zones/zone_detail_screen.dart';
import 'alerts_tasks_screen.dart';
import 'task_detail_screen.dart';
import '../../core/models/models.dart';
import '../../core/providers/farm_provider.dart';

/// Màn đích khi chạm vào một thông báo.
enum NotificationDestination {
  none,
  serviceRequest,
  ownerRequests,
  stockOut,
  contracts,
  zoneDetail,
  task,
  aiAssistant,
  devices,
}

/// Trích xuất mã ServiceRequest từ ReferenceId của thông báo nhắc nghiệm thu
/// (`acceptance-reminder:owner:{srId}:d3` hoặc `acceptance-reminder:staff:{srId}:d7`).
String? acceptanceReminderRequestId(String? referenceId) {
  final ref = referenceId?.trim();
  if (ref == null || !ref.startsWith('acceptance-reminder:')) return null;
  final parts = ref.split(':');
  if (parts.length >= 3 && parts[2].trim().isNotEmpty) {
    return parts[2].trim();
  }
  return null;
}

/// Chọn màn theo loại thông báo + vai trò (hàm thuần để test).
/// Service: KTV mở chi tiết yêu cầu theo mã; Owner mở danh sách yêu cầu (có hợp đồng/nghiệm thu).
/// StockOut: màn Xuất kho. Contract (hợp đồng sắp/đã hết hạn): Owner mở màn Hợp đồng.
/// Alert (cảnh báo vi khí hậu/môi trường): mở màn chi tiết Zone tương ứng cho cả Owner và Farmer.
/// Task (giao việc, nộp kết quả, duyệt...): Owner và Farmer mở công việc tương ứng.
/// Advice: chỉ Owner có quyền dùng Trợ lý AI (backend `[Authorize(Roles = "FarmOwner")]`); Farmer xem ngữ cảnh Zone nếu có.
/// Inventory: KTV mở Xuất kho thiết bị; Owner/Farmer không còn dùng kho vật tư nông nghiệp.
/// IoT: KTV mở màn thiết bị kỹ thuật; Owner mở màn sức khỏe thiết bị IoT.
NotificationDestination notificationDestination({
  required String type,
  required String? referenceId,
  required String role,
}) {
  switch (type.trim().toLowerCase()) {
    case 'service':
      if (role == 'TECHNICIAN') {
        return referenceId == null || referenceId.isEmpty
            ? NotificationDestination.none
            : NotificationDestination.serviceRequest;
      }
      return role == 'OWNER'
          ? NotificationDestination.ownerRequests
          : NotificationDestination.none;
    case 'stockout':
      return role == 'TECHNICIAN'
          ? NotificationDestination.stockOut
          : NotificationDestination.none;
    case 'contract':
      if (acceptanceReminderRequestId(referenceId) != null) {
        if (role == 'OWNER') return NotificationDestination.ownerRequests;
        if (role == 'TECHNICIAN') return NotificationDestination.serviceRequest;
        return NotificationDestination.none;
      }
      return role == 'OWNER'
          ? NotificationDestination.contracts
          : NotificationDestination.none;
    case 'alert':
      return role == 'OWNER' || role == 'FARMER'
          ? NotificationDestination.zoneDetail
          : NotificationDestination.none;
    case 'task':
      return role == 'OWNER' || role == 'FARMER'
          ? NotificationDestination.task
          : NotificationDestination.none;
    case 'advice':
      return role == 'OWNER'
          ? NotificationDestination.aiAssistant
          : NotificationDestination.none;
    case 'inventory':
      return role == 'TECHNICIAN'
          ? NotificationDestination.stockOut
          : NotificationDestination.none;
    case 'iot':
      return role == 'TECHNICIAN' || role == 'OWNER'
          ? NotificationDestination.devices
          : NotificationDestination.none;
    default:
      return NotificationDestination.none;
  }
}

/// Tìm Zone phù hợp nhất từ thông báo để chuyển hướng.
ZoneModel? resolveZoneForNotification({
  required AppNotificationModel notif,
  required FarmProvider provider,
}) {
  // 1. Tìm qua referenceId (alertId của AlertModel hoặc trực tiếp là zoneId)
  if (notif.referenceId != null && notif.referenceId!.isNotEmpty) {
    final ref = notif.referenceId!.toLowerCase();
    final directZone = provider.allZones
        .where((x) => x.zoneId.toLowerCase() == ref)
        .firstOrNull;
    if (directZone != null) return directZone;

    final alert = provider.alerts
        .where((a) => a.alertId.toLowerCase() == ref)
        .firstOrNull;
    if (alert != null && alert.zoneId.isNotEmpty) {
      final z = provider.allZones
          .where((x) => x.zoneId.toLowerCase() == alert.zoneId.toLowerCase())
          .firstOrNull;
      if (z != null) return z;
    }
  }

  // 2. Tìm theo targetUrl (query param `zoneId` hoặc đường dẫn `/zones/{id}`)
  if (notif.targetUrl != null && notif.targetUrl!.isNotEmpty) {
    final uri = Uri.tryParse(notif.targetUrl!);
    final qZid = uri?.queryParameters['zoneId'];
    if (qZid != null && qZid.isNotEmpty) {
      final z = provider.allZones
          .where((x) => x.zoneId.toLowerCase() == qZid.toLowerCase())
          .firstOrNull;
      if (z != null) return z;
    }
    final segments = uri?.pathSegments ?? const <String>[];
    for (var i = 0; i < segments.length - 1; i++) {
      if (segments[i].toLowerCase() == 'zones' && segments[i + 1].isNotEmpty) {
        final segId = segments[i + 1].toLowerCase();
        final z = provider.allZones
            .where((x) => x.zoneId.toLowerCase() == segId)
            .firstOrNull;
        if (z != null) return z;
      }
    }
  }

  // 3. Tìm theo tên Zone xuất hiện trong tiêu đề hoặc nội dung thông báo.
  // QUAN TRỌNG (M9): Sắp xếp tên giảm dần và dùng biên từ unicode để "Khu vực 1"
  // không khớp nhầm vào "Khu vực 10" hay "Khu vực 12".
  final sortedZones = [...provider.allZones]
    ..sort((a, b) => b.name.length.compareTo(a.name.length));
  for (final z in sortedZones) {
    final name = z.name.trim();
    if (name.isEmpty) continue;
    final regex = RegExp(
      r'(?:^|[^\p{L}\p{N}])' + RegExp.escape(name) + r'(?:[^\p{L}\p{N}]|$)',
      unicode: true,
      caseSensitive: false,
    );
    if (regex.hasMatch(notif.title) || regex.hasMatch(notif.message)) {
      return z;
    }
  }

  // Không fallback về provider.allZones.first bừa bãi khi không khớp để tránh đưa người dùng
  // sang công tắc thiết bị của Zone hoàn toàn không liên quan (M9).
  return null;
}

/// Tìm Zone phù hợp nhất từ AlertModel để chuyển hướng.
ZoneModel? resolveZoneForAlert({
  required AlertModel alt,
  required FarmProvider provider,
}) {
  // 1. Tìm theo zoneId
  if (alt.zoneId.isNotEmpty) {
    final z = provider.allZones
        .where((x) => x.zoneId.toLowerCase() == alt.zoneId.toLowerCase())
        .firstOrNull;
    if (z != null) return z;
  }

  // 2. Tìm theo zoneName
  if (alt.zoneName.isNotEmpty) {
    final z = provider.allZones
        .where((x) => x.name.toLowerCase() == alt.zoneName.toLowerCase())
        .firstOrNull;
    if (z != null) return z;
  }

  // 3. Tìm theo tên Zone xuất hiện trong title hoặc message (ưu tiên tên dài trước)
  final sortedZones = [...provider.allZones]
    ..sort((a, b) => b.name.length.compareTo(a.name.length));
  for (final z in sortedZones) {
    final name = z.name.trim();
    if (name.isEmpty) continue;
    final regex = RegExp(
      r'(?:^|[^\p{L}\p{N}])' + RegExp.escape(name) + r'(?:[^\p{L}\p{N}]|$)',
      unicode: true,
      caseSensitive: false,
    );
    if (regex.hasMatch(alt.title) || regex.hasMatch(alt.message)) {
      return z;
    }
  }

  // Tuyệt đối không dùng mock data: không tự chế ZoneModel giả khi Zone chưa có trong allZones.
  // Trả về null để openNotificationTarget điều hướng đến tab danh sách cảnh báo thật.
  return null;
}

/// Mã công việc trong đường dẫn đích của backend, dạng `/owner/tasks?taskId=...`; null nếu không có.
String? taskIdFromTargetUrl(String? targetUrl) {
  final id = Uri.tryParse(targetUrl ?? '')?.queryParameters['taskId'];
  return id == null || id.isEmpty ? null : id;
}

/// Lấy mã công việc từ targetUrl hoặc referenceId của thông báo.
String? taskIdFromNotification({String? targetUrl, String? referenceId}) {
  final fromUrl = taskIdFromTargetUrl(targetUrl);
  if (fromUrl != null && fromUrl.isNotEmpty) return fromUrl;
  final ref = referenceId?.trim();
  if (ref != null &&
      ref.isNotEmpty &&
      !ref.startsWith('http') &&
      !ref.startsWith('ft:') &&
      !ref.startsWith('farm-task:')) {
    return ref;
  }
  return null;
}

/// Mở màn tương ứng; trả false nếu thông báo không có màn đích.
bool openNotificationTarget(
  BuildContext context, {
  required String type,
  required String? referenceId,
  required String role,
  ZoneModel? zone,
  String? targetUrl,
}) {
  final dest = notificationDestination(
    type: type,
    referenceId: referenceId,
    role: role,
  );
  final taskId = taskIdFromNotification(
    targetUrl: targetUrl,
    referenceId: referenceId,
  );

  // Nếu đang ở chính màn AlertsTasksScreen và đích là một tab của nó (Cảnh báo / Nhiệm vụ),
  // chuyển tab trực tiếp thay vì đẩy chồng thêm một AlertsTasksScreen mới.
  final inAlertsTasks =
      context.findAncestorWidgetOfExactType<AlertsTasksScreen>() != null;
  if (inAlertsTasks) {
    final tabController = DefaultTabController.maybeOf(context);
    if (tabController != null) {
      if (dest == NotificationDestination.zoneDetail && zone == null) {
        tabController.animateTo(1);
        return true;
      }
      if (dest == NotificationDestination.task && taskId == null) {
        tabController.animateTo(2);
        return true;
      }
    }
  }

  final Widget? screen = switch (dest) {
    NotificationDestination.task =>
      taskId == null
          ? const AlertsTasksScreen(initialTab: 2)
          : TaskDetailScreen(taskId: taskId),
    NotificationDestination.serviceRequest => ServiceRequestDetailScreen(
      requestId: acceptanceReminderRequestId(referenceId) ?? referenceId!,
    ),
    NotificationDestination.ownerRequests => const SupportRequestsScreen(),
    NotificationDestination.stockOut => const StockOutScreen(),
    NotificationDestination.contracts => const ContractsDepreciationScreen(),
    NotificationDestination.zoneDetail =>
      zone != null
          ? ZoneDetailScreen(zone: zone)
          : const AlertsTasksScreen(initialTab: 1),
    NotificationDestination.aiAssistant => AiAssistantScreen(
      initialZoneId: zone?.zoneId,
    ),
    NotificationDestination.devices =>
      role == 'TECHNICIAN'
          ? const TechnicianDevicesScreen()
          : const DeviceHealthScreen(),
    NotificationDestination.none => null,
  };
  if (screen == null) return false;
  Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => screen));
  return true;
}

/// Thời điểm thông báo cho người dùng: "Vừa xong", "N phút trước", "N giờ trước", từ 24 giờ trở đi là "dd/MM/yyyy HH:mm" (giờ máy).
/// Chuỗi không đọc được (ví dụ "Vừa xong" mặc định khi thiếu dữ liệu) giữ nguyên.
String notificationTimeLabel(String raw, {DateTime? now}) {
  return formatRelativeTime(raw, now: now);
}

/// Nhãn loại thông báo hiển thị cho người dùng.
String notificationTypeLabel(String type) => switch (type.trim().toLowerCase()) {
  'service' => 'Lắp đặt',
  'stockout' => 'Xuất kho',
  'contract' => 'Hợp đồng',
  'alert' => 'Cảnh báo',
  'task' => 'Công việc',
  'inventory' => 'Kho',
  'advice' => 'Tư vấn',
  'iot' => 'IoT',
  'system' => 'Hệ thống',
  _ => type,
};
