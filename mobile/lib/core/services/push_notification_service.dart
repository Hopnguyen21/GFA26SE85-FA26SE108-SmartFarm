import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/models.dart';
import 'api_service.dart';

const String kSmartFarmAlertChannelId = 'smartfarm_alerts';
const String _kPushEnabledPrefKey = 'smartfarm_push_enabled';

/// Quản lý thông báo hệ thống (thanh trạng thái Android/iOS) đồng bộ trực tiếp
/// từ hộp thư `GET /api/v1/notifications` của Backend đang chạy.
/// Trên Android, kết hợp dịch vụ chạy nền native (`NotificationMonitorService`)
/// để vẫn nhận thông báo khi khoá màn hình, chuyển ứng dụng hoặc vuốt tắt app
/// mà không cần sửa Backend hay cấu hình Firebase.
abstract final class PushNotificationService {
  static const MethodChannel _bgChannel = MethodChannel(
    'com.smartfarm.smartfarm_mobile/bg_notifications',
  );
  static final FlutterLocalNotificationsPlugin _local =
      FlutterLocalNotificationsPlugin();
  static bool _initialized = false;
  static bool _seeded = false;
  static bool _appInForeground = true;
  static bool _adoptingTokens = false;
  static final Set<String> _seenIds = <String>{};

  /// Tăng khi người dùng chạm vào thông báo hệ thống để UI làm mới ngay chuông/cảnh báo.
  static final ValueNotifier<int> incomingPushTick = ValueNotifier<int>(0);

  static Future<bool> isPushEnabled() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      return prefs.getBool(_kPushEnabledPrefKey) ?? true;
    } catch (_) {
      return true;
    }
  }

  static Future<void> setPushEnabled(bool enabled) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_kPushEnabledPrefKey, enabled);
    } catch (_) {}
    if (enabled && !kIsWeb && _initialized && Platform.isAndroid) {
      try {
        final androidImpl = _local
            .resolvePlatformSpecificImplementation<
              AndroidFlutterLocalNotificationsPlugin
            >();
        await androidImpl?.requestNotificationsPermission();
      } catch (_) {}
    }
    await syncBackgroundMonitor();
  }

  /// Xoá danh sách ID đã thấy và dừng dịch vụ chạy nền khi đăng xuất / mất phiên.
  static Future<void> resetSession() async {
    _seeded = false;
    _seenIds.clear();
    await _stopNativeMonitor(resetSeen: true);
  }

  static Future<void> init() async {
    if (_initialized || kIsWeb) return;
    _initialized = true;
    ApiService.onBeforeLogout = resetSession;
    ApiService.onTokensSaved = () {
      if (_adoptingTokens) return;
      unawaited(syncBackgroundMonitor());
    };
    ApiService.onTokensCleared = () {
      unawaited(resetSession());
    };

    if (Platform.isAndroid) {
      _bgChannel.setMethodCallHandler((call) async {
        if (call.method == 'onNotificationTapped') {
          incomingPushTick.value++;
        }
      });
    }

    try {
      const androidInit = AndroidInitializationSettings('@mipmap/ic_launcher');
      const darwinInit = DarwinInitializationSettings();
      await _local.initialize(
        settings: const InitializationSettings(
          android: androidInit,
          iOS: darwinInit,
        ),
        onDidReceiveNotificationResponse: (_) {
          incomingPushTick.value++;
        },
      );
      if (Platform.isAndroid) {
        final androidImpl = _local
            .resolvePlatformSpecificImplementation<
              AndroidFlutterLocalNotificationsPlugin
            >();
        await androidImpl?.createNotificationChannel(
          const AndroidNotificationChannel(
            kSmartFarmAlertChannelId,
            'Cảnh báo & Thiết bị SmartFarm',
            description:
                'Thông báo cảnh báo cảm biến, kích hoạt thiết bị tự động và công việc nông trại.',
            importance: Importance.max,
            playSound: true,
            enableVibration: true,
          ),
        );
        await androidImpl?.requestNotificationsPermission();
      }
    } catch (e) {
      debugPrint('[Notify] Local notifications init skipped: $e');
    }
  }

  /// Báo cho dịch vụ nền Android biết app đang mở Foreground hay đã xuống nền.
  /// - Khi quay lại Foreground: nhận trước cặp token mới (nếu dịch vụ nền vừa xoay JWT) rồi tạm nghỉ poll nền.
  /// - Khi xuống nền: đồng bộ token mới nhất và bật poll nền 15 giây/lần.
  static Future<void> setAppInForeground(bool inForeground) async {
    _appInForeground = inForeground;
    if (kIsWeb || !_initialized || !Platform.isAndroid) return;
    try {
      if (inForeground) {
        await _bgChannel.invokeMethod<bool>('setAppForeground', {
          'inForeground': true,
        });
        await adoptNativeRefreshedTokens();
      } else {
        await _bgChannel.invokeMethod<bool>('setAppForeground', {
          'inForeground': false,
        });
      }
    } catch (e) {
      debugPrint('[Notify] setAppInForeground skipped: $e');
    }
  }

  /// Nếu dịch vụ nền Android vừa làm mới (xoay) refresh token trong lúc tắt màn hình,
  /// nhận lại cặp token mới đó vào `ApiService` để tránh bị văng phiên khi mở lại app.
  static Future<void> adoptNativeRefreshedTokens() async {
    if (kIsWeb || !_initialized || !Platform.isAndroid) return;
    if (!ApiService.isAuthenticated) return;
    try {
      final raw = await _bgChannel.invokeMethod<dynamic>('getRefreshedTokens');
      if (raw is! Map) return;
      final newAccess = raw['accessToken']?.toString().trim();
      final newRefresh = raw['refreshToken']?.toString().trim();
      if (newAccess == null ||
          newAccess.isEmpty ||
          newRefresh == null ||
          newRefresh.isEmpty) {
        return;
      }
      _adoptingTokens = true;
      try {
        await ApiService.saveTokens(
          accessToken: newAccess,
          refreshToken: newRefresh,
          email: ApiService.userEmail,
          role: ApiService.userRole,
        );
      } finally {
        _adoptingTokens = false;
      }
    } catch (e) {
      debugPrint('[Notify] adoptNativeRefreshedTokens skipped: $e');
    }
  }

  /// Khởi động hoặc dừng dịch vụ theo dõi thông báo chạy nền trên Android
  /// tuỳ theo trạng thái đăng nhập và công tắc Cài đặt thông báo.
  static Future<void> syncBackgroundMonitor({List<String>? seedIds}) async {
    if (kIsWeb || !_initialized || !Platform.isAndroid) return;
    await adoptNativeRefreshedTokens();
    final enabled = await isPushEnabled();
    final token = ApiService.currentAccessToken;
    if (!enabled ||
        !ApiService.isAuthenticated ||
        token == null ||
        token.isEmpty) {
      await _stopNativeMonitor(resetSeen: false);
      return;
    }
    try {
      await _bgChannel.invokeMethod<bool>('startMonitor', {
        'baseUrl': ApiService.baseUrl,
        'accessToken': token,
        'refreshToken': ApiService.currentRefreshToken ?? '',
        'inForeground': _appInForeground,
        if (seedIds != null && seedIds.isNotEmpty) 'seedIds': seedIds,
      });
    } catch (e) {
      debugPrint('[Notify] Start native background monitor skipped: $e');
    }
  }

  static Future<void> _stopNativeMonitor({required bool resetSeen}) async {
    if (kIsWeb || !Platform.isAndroid) return;
    try {
      await _bgChannel.invokeMethod<bool>('stopMonitor', {
        'resetSeen': resetSeen,
      });
    } catch (e) {
      debugPrint('[Notify] Stop native background monitor skipped: $e');
    }
  }

  static Future<void> _markSeenInNative(List<String> ids) async {
    if (kIsWeb || !_initialized || !Platform.isAndroid || ids.isEmpty) return;
    try {
      await _bgChannel.invokeMethod<bool>('markSeen', {'ids': ids});
    } catch (_) {}
  }

  /// So sánh danh sách thông báo vừa lấy từ `GET /api/v1/notifications`.
  /// Lần đầu trong phiên chỉ ghi nhận các ID cũ (tránh bật hàng loạt thông báo cũ khi mới đăng nhập);
  /// các lần đồng bộ sau nếu có thông báo mới chưa đọc sẽ tự động hiện lên thanh trạng thái.
  static Future<void> notifyNewServerNotifications(
    List<AppNotificationModel> items,
  ) async {
    if (kIsWeb || !_initialized) return;

    if (!_seeded) {
      for (final n in items) {
        _seenIds.add(n.notificationId);
      }
      _seeded = true;
      unawaited(syncBackgroundMonitor(seedIds: _seenIds.toList()));
      return;
    }

    final newlySeenIds = <String>[];
    final fresh = <AppNotificationModel>[];
    for (final n in items) {
      if (_seenIds.add(n.notificationId)) {
        newlySeenIds.add(n.notificationId);
        if (!n.isRead) {
          fresh.add(n);
        }
      }
    }
    if (newlySeenIds.isNotEmpty) {
      unawaited(_markSeenInNative(newlySeenIds));
    }
    if (fresh.isEmpty) return;
    if (!await isPushEnabled()) return;

    // Giới hạn tối đa 3 banner mỗi lượt đồng bộ để không làm ngập thanh trạng thái.
    for (final n in fresh.take(3)) {
      final title = n.title.trim().isEmpty
          ? 'Thông báo SmartFarm'
          : n.title.trim();
      final body = n.message.trim();
      await showLocalAlert(
        id: n.notificationId.hashCode & 0x7fffffff,
        title: title,
        body: body,
        payload: n.targetUrl,
      );
    }
  }

  /// Hiện thông báo hệ thống trên thanh trạng thái Android/iOS kèm âm thanh và rung.
  static Future<void> showLocalAlert({
    int? id,
    required String title,
    required String body,
    String? payload,
  }) async {
    if (kIsWeb || !_initialized) return;
    try {
      final notifId =
          id ?? DateTime.now().millisecondsSinceEpoch.remainder(100000);
      await _local.show(
        id: notifId,
        title: title,
        body: body,
        notificationDetails: const NotificationDetails(
          android: AndroidNotificationDetails(
            kSmartFarmAlertChannelId,
            'Cảnh báo & Thiết bị SmartFarm',
            channelDescription:
                'Thông báo cảnh báo cảm biến, kích hoạt thiết bị tự động và công việc nông trại.',
            importance: Importance.max,
            priority: Priority.high,
            playSound: true,
            enableVibration: true,
          ),
          iOS: DarwinNotificationDetails(
            presentAlert: true,
            presentBadge: true,
            presentSound: true,
          ),
        ),
        payload: payload,
      );
    } catch (e) {
      debugPrint('[Notify] Local show failed: $e');
    }
  }
}
