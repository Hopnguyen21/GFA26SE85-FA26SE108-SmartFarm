import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/models.dart';
import 'api_service.dart';

const String kSmartFarmAlertChannelId = 'smartfarm_alerts';
const String _routineChannelId = 'smartfarm_updates';
const String _kPushEnabledPrefKey = 'smartfarm_push_enabled';
const String _kSeenNotifIdsPrefKey = 'smartfarm_notified_ids_v1';
const String _kSeenAlertIdsPrefKey = 'smartfarm_notified_alert_ids_v1';
const int _kMaxPersistedIds = 200;
const Duration _kRecentUnreadWindow = Duration(minutes: 15);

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
  static bool _alertsSeeded = false;
  static bool _appInForeground = true;
  static bool _adoptingTokens = false;
  static final Set<String> _seenIds = <String>{};
  static final Set<String> _seenAlertIds = <String>{};
  static final Set<String> _notifiedRefIds = <String>{};

  /// Tăng khi người dùng chạm vào thông báo hệ thống để UI làm mới ngay chuông/cảnh báo.
  static final ValueNotifier<int> incomingPushTick = ValueNotifier<int>(0);
  static bool _notificationTapPending = false;

  static void _recordNotificationTap() {
    _notificationTapPending = true;
    incomingPushTick.value++;
  }

  static bool consumeNotificationTap() {
    final pending = _notificationTapPending;
    _notificationTapPending = false;
    return pending;
  }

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
    _notificationTapPending = false;
    _seeded = false;
    _alertsSeeded = false;
    _seenIds.clear();
    _seenAlertIds.clear();
    _notifiedRefIds.clear();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_kSeenNotifIdsPrefKey);
      await prefs.remove(_kSeenAlertIdsPrefKey);
    } catch (_) {}
    await _stopNativeMonitor(resetSeen: true);
  }

  static Future<bool> _loadPersistedIds(String key, Set<String> target) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final list = prefs.getStringList(key);
      if (list != null && list.isNotEmpty) {
        target.addAll(list);
        return true;
      }
    } catch (_) {}
    return false;
  }

  static Future<void> _savePersistedIds(String key, Set<String> source) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final list = source.length > _kMaxPersistedIds
          ? source.skip(source.length - _kMaxPersistedIds).toList()
          : source.toList();
      await prefs.setStringList(key, list);
    } catch (_) {}
  }

  static bool _isRecentUtc(DateTime? dt) {
    if (dt == null) return false;
    final age = DateTime.now().toUtc().difference(dt.toUtc());
    return age >= const Duration(minutes: -5) && age <= _kRecentUnreadWindow;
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
          _recordNotificationTap();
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
          _recordNotificationTap();
        },
      );
      final launch = await _local.getNotificationAppLaunchDetails();
      if (launch?.didNotificationLaunchApp == true) _recordNotificationTap();
      if (Platform.isAndroid) {
        if (await _bgChannel.invokeMethod<bool>('consumeNotificationLaunch') ==
            true) {
          _recordNotificationTap();
        }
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
  /// - Khi xuống nền: đồng bộ token mới nhất và để Android hỏi thông báo.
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
  /// Lưu bền vững danh sách ID đã hiện vào SharedPreferences để không bỏ sót thông báo khi vừa mở lại app:
  /// Chỉ hiện thông báo chưa đọc trong 15 phút gần nhất. Hộp thông báo vẫn giữ lịch sử đầy đủ.
  static Future<void> notifyNewServerNotifications(
    List<AppNotificationModel> items,
  ) async {
    if (kIsWeb || !_initialized) return;

    var hadPersisted = true;
    if (!_seeded) {
      hadPersisted = await _loadPersistedIds(_kSeenNotifIdsPrefKey, _seenIds);
      _seeded = true;
    }

    final newlySeenIds = <String>[];
    final fresh = <AppNotificationModel>[];
    for (final n in items) {
      if (n.referenceId != null && n.referenceId!.isNotEmpty) {
        _notifiedRefIds.add(n.referenceId!.toLowerCase());
      }
      if (_seenIds.add(n.notificationId)) {
        newlySeenIds.add(n.notificationId);
        if (!n.isRead) {
          final created = DateTime.tryParse(n.createdAt);
          if (_isRecentUtc(created)) {
            fresh.add(n);
          }
        }
      }
    }

    if (newlySeenIds.isNotEmpty) {
      unawaited(_savePersistedIds(_kSeenNotifIdsPrefKey, _seenIds));
      if (!hadPersisted) {
        unawaited(syncBackgroundMonitor(seedIds: _seenIds.toList()));
      } else {
        unawaited(_markSeenInNative(newlySeenIds));
      }
    }
    if (fresh.isEmpty) return;
    if (!await isPushEnabled()) return;

    // Giữ thứ tự API trong cùng một mức và dành chỗ cho cảnh báo nghiêm trọng trước.
    final prioritized = [
      ...fresh.where((n) => n.severity.toLowerCase() == 'critical'),
      ...fresh.where((n) => n.severity.toLowerCase() != 'critical'),
    ];
    final visibleCount = prioritized.length > 3 ? 2 : 3;
    for (final n in prioritized.take(visibleCount)) {
      final title = n.title.trim().isEmpty
          ? 'Thông báo SmartFarm'
          : n.title.trim();
      final body = n.message.trim();
      await showLocalAlert(
        id: _notificationId(
          n.type.toLowerCase() == 'alert' &&
                  (n.referenceId?.trim().isNotEmpty ?? false)
              ? 'alert:${n.referenceId!.trim().toLowerCase()}'
              : n.notificationId,
        ),
        title: title,
        body: body,
        payload: n.targetUrl,
        urgent: n.severity.toLowerCase() == 'critical',
      );
    }
    if (prioritized.length > 3) {
      await showLocalAlert(
        id: _notificationId('smartfarm-notification-summary'),
        title: 'Có thêm ${prioritized.length - visibleCount} thông báo mới',
        body: 'Mở Thông báo trong SmartFarm để xem đầy đủ.',
        urgent: false,
      );
    }
  }

  // Android dùng String.hashCode() cho notificationId. Dùng cùng ID để hai
  // luồng cập nhật một thẻ khi app chuyển giữa tiền cảnh và nền.
  static int _notificationId(String key) => key.codeUnits.fold<int>(
    0,
    (hash, unit) => (hash * 31 + unit) & 0x7fffffff,
  );

  /// Đẩy thông báo hệ thống khi phát sinh Cảnh báo (Alert) mới đang mở ở Farm/Zone,
  /// đề phòng trường hợp hộp `/notifications` bị gộp hoặc trễ. Tự khử trùng theo `alertId`/`referenceId`.
  static Future<void> notifyNewAlerts(List<AlertModel> alerts) async {
    if (kIsWeb || !_initialized) return;

    if (!_alertsSeeded) {
      await _loadPersistedIds(_kSeenAlertIdsPrefKey, _seenAlertIds);
      _alertsSeeded = true;
    }

    final newlySeen = <String>[];
    final fresh = <AlertModel>[];
    for (final a in alerts) {
      final id = a.alertId.trim();
      if (id.isEmpty) continue;
      if (_seenAlertIds.add(id)) {
        newlySeen.add(id);
        final isOpen = a.status.toLowerCase() == 'open' && !a.isAcknowledged;
        final alreadyViaNotif = _notifiedRefIds.contains(id.toLowerCase());
        if (isOpen && !alreadyViaNotif) {
          if (_isRecentUtc(a.createdAtUtc)) {
            fresh.add(a);
          }
        }
      }
    }

    if (newlySeen.isNotEmpty) {
      unawaited(_savePersistedIds(_kSeenAlertIdsPrefKey, _seenAlertIds));
    }
    if (fresh.isEmpty) return;
    if (!await isPushEnabled()) return;

    final prioritized = [
      ...fresh.where((a) => a.severity.toLowerCase() == 'critical'),
      ...fresh.where((a) => a.severity.toLowerCase() != 'critical'),
    ];
    final visibleCount = prioritized.length > 3 ? 2 : 3;
    for (final a in prioritized.take(visibleCount)) {
      final title = a.title.trim().isEmpty
          ? 'Cảnh báo SmartFarm'
          : a.title.trim();
      final body = a.message.trim().isEmpty
          ? (a.zoneName.isNotEmpty ? 'Khu vực: ${a.zoneName}' : title)
          : a.message.trim();
      await showLocalAlert(
        id: _notificationId('alert:${a.alertId.trim().toLowerCase()}'),
        title: title,
        body: body,
        urgent: a.severity.toLowerCase() == 'critical',
      );
    }
    if (prioritized.length > 3) {
      await showLocalAlert(
        id: _notificationId('smartfarm-notification-summary'),
        title: 'Có thêm ${prioritized.length - visibleCount} cảnh báo mới',
        body: 'Mở Cảnh báo trong SmartFarm để xem đầy đủ.',
        urgent: false,
      );
    }
  }

  /// Hiện thông báo hệ thống, có âm thanh và rung cho cảnh báo nghiêm trọng.
  static Future<bool> showLocalAlert({
    int? id,
    required String title,
    required String body,
    String? payload,
    bool urgent = true,
  }) async {
    if (kIsWeb || !_initialized) return false;
    try {
      if (Platform.isAndroid) {
        final android = _local
            .resolvePlatformSpecificImplementation<
              AndroidFlutterLocalNotificationsPlugin
            >();
        if (await android?.areNotificationsEnabled() != true) return false;
      }
      final notifId =
          id ?? DateTime.now().millisecondsSinceEpoch.remainder(100000);
      await _local.show(
        id: notifId,
        title: title,
        body: body,
        notificationDetails: NotificationDetails(
          android: AndroidNotificationDetails(
            urgent ? kSmartFarmAlertChannelId : _routineChannelId,
            urgent ? 'Cảnh báo & Thiết bị SmartFarm' : 'Cập nhật SmartFarm',
            importance: urgent ? Importance.high : Importance.low,
            priority: urgent ? Priority.high : Priority.low,
            playSound: urgent,
            enableVibration: urgent,
            onlyAlertOnce: true,
          ),
          iOS: DarwinNotificationDetails(
            presentAlert: true,
            presentBadge: true,
            presentSound: urgent,
          ),
        ),
        payload: payload,
      );
      return true;
    } catch (e) {
      debugPrint('[Notify] Local show failed: $e');
      return false;
    }
  }
}
