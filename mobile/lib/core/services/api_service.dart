import 'dart:async';
import 'dart:convert';
import 'dart:io' show Platform;
import 'dart:math' show Random;
import 'dart:typed_data';
import 'package:flutter/foundation.dart'
    show
        kDebugMode,
        kIsWeb,
        kReleaseMode,
        ValueNotifier,
        debugPrint,
        visibleForTesting;
import 'package:http/http.dart' as http;
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/models.dart';
import '../models/iot_deployment.dart';
import '../models/field_survey_report.dart';
import '../models/payos_payment_model.dart';
import 'app_role.dart';
import 'geocode_result.dart';
import 'pending_photo_store.dart';
import 'recoverable_photo_picker.dart';
import '../utils/image_metadata.dart';
import '../utils/user_error.dart';
export 'geocode_result.dart';
export '../models/payos_payment_model.dart';
part 'api/deployment_api.dart';
part 'api/support_api.dart';
part 'api/farm_api.dart';
part 'api/task_api.dart';
part 'api/automation_api.dart';
part 'api/account_api.dart';
part 'api/crop_api.dart';
part 'api/ai_api.dart';
part 'api/contract_api.dart';
part 'api/report_api.dart';
part 'api/bill_api.dart';
part 'api/alert_api.dart';
part 'api/stock_out_api.dart';
part 'api/field_survey_api.dart';
part 'api/media_api.dart';
part 'api/discount_and_packages_api.dart';
part 'api/payment_api.dart';

/// Cho phép mô phỏng Gateway (app đóng vai thiết bị tự đăng ký). Bật sẵn ở debug/profile;
/// bản release tắt, trừ khi build với --dart-define=ALLOW_GATEWAY_SIMULATION=true (buổi demo).
const bool kAllowGatewaySimulation = bool.fromEnvironment(
  'ALLOW_GATEWAY_SIMULATION',
  defaultValue: !kReleaseMode,
);

class SecurityException implements Exception {
  final String message;
  const SecurityException(this.message);
  @override
  String toString() => 'SecurityException: $message';
}

class ApiService {
  // Dùng chung một client để tái sử dụng kết nối (keep-alive) thay vì mở kết nối mới ở mỗi lệnh gọi.
  static http.Client _client = http.Client();

  @visibleForTesting
  static void setClientForTesting(http.Client? client) {
    _client = client ?? http.Client();
  }

  @visibleForTesting
  static void resetClientForTesting() {
    _client = http.Client();
  }

  // Danh sách host phát hành chính thức được tin cậy
  static const Set<String> _trustedReleaseHosts = {
    'api.smartfarm.vn',
    'smartfarm.vn',
    'app.smartfarm.vn',
  };

  static const _allowDemoHttpApi = bool.fromEnvironment('ALLOW_DEMO_HTTP_API');

  static bool _isDemoHttpApi(Uri uri) =>
      _allowDemoHttpApi &&
      uri.isScheme('http') &&
      uri.host == '160.191.50.86' &&
      uri.port == 80 &&
      uri.userInfo.isEmpty;

  static const String _deploymentBaseUrl = String.fromEnvironment(
    'API_BASE_URL',
    defaultValue: 'http://160.191.50.86',
  );

  static String get debugLocalBaseUrl {
    const configured = String.fromEnvironment('LOCAL_API_BASE_URL');
    if (configured.isNotEmpty) return configured;
    return !kIsWeb && Platform.isAndroid
        ? 'http://10.0.2.2:5144'
        : 'http://127.0.0.1:5144';
  }

  /// Base URL mặc định theo môi trường
  static String get defaultBaseUrl {
    if (kReleaseMode) {
      const envUrl = String.fromEnvironment(
        'API_BASE_URL',
        defaultValue: 'https://api.smartfarm.vn',
      );
      return envUrl;
    }
    return _deploymentBaseUrl;
  }

  // Base URL hiện tại
  static String _baseUrl = defaultBaseUrl;
  static String get baseUrl => _baseUrl;
  static set baseUrl(String value) => setBaseUrl(value);

  // Token đăng nhập lưu trong kho an toàn của hệ điều hành (Keystore/Keychain), TUYỆT ĐỐI không để trong SharedPreferences.
  static const FlutterSecureStorage _secure = FlutterSecureStorage();
  static String? _accessToken;
  static String? _refreshToken;
  static String? _userEmail;
  static String? _userRole;
  static Completer<bool>? _refreshCompleter;
  static Future<void>? _refreshSave;

  /// Kiểm tra và chuẩn hoá Base URL:
  /// - Bản Release: dùng HTTPS với host tin cậy. Bản demo có thể bật riêng
  ///   HTTP cho địa chỉ backend demo.
  /// - Bản Debug: cho phép HTTP/HTTPS cục bộ.
  static String validateAndNormalizeBaseUrl(
    String url, {
    bool isRelease = kReleaseMode,
  }) {
    var cleaned = url.trim();
    if (cleaned.endsWith('/')) {
      cleaned = cleaned.substring(0, cleaned.length - 1);
    }
    final uri = Uri.tryParse(cleaned);
    if (uri == null || !uri.hasScheme || uri.host.isEmpty) {
      throw FormatException('URL API không hợp lệ: $url');
    }

    final scheme = uri.scheme.toLowerCase();
    final host = uri.host.toLowerCase();

    if (isRelease) {
      if (_isDemoHttpApi(uri)) return cleaned;
      if (scheme != 'https') {
        throw SecurityException(
          'Bản release từ chối kết nối không mã hóa HTTP. Bắt buộc dùng HTTPS: $url',
        );
      }
      const envHost = String.fromEnvironment('API_HOST');
      final isTrusted =
          _trustedReleaseHosts.contains(host) ||
          (envHost.isNotEmpty && host == envHost.toLowerCase());
      if (!isTrusted) {
        throw SecurityException(
          'Host không nằm trong danh sách máy chủ tin cậy được phát hành: $host',
        );
      }
    } else {
      if (scheme != 'http' && scheme != 'https') {
        throw FormatException('Scheme không được hỗ trợ: ${uri.scheme}');
      }
    }

    return cleaned;
  }

  static void _assertSecureRequest(Uri uri) => assertSecureRequest(uri);

  /// Áp dụng chính sách kết nối release cho URL đích trước khi gửi yêu cầu.
  static void assertSecureRequest(Uri uri, {bool isRelease = kReleaseMode}) {
    if (!isRelease || _isDemoHttpApi(uri)) return;
    if (uri.scheme.toLowerCase() != 'https') {
      throw SecurityException(
        'Bản release nghiêm cấm gửi yêu cầu hoặc thông tin xác thực qua kết nối không mã hóa HTTP.',
      );
    }
    validateAndNormalizeBaseUrl('${uri.scheme}://${uri.host}', isRelease: true);
  }

  /// Tăng mỗi khi phiên bị xoá (đăng xuất / refresh thất bại) để UI quay về màn đăng nhập.
  static final ValueNotifier<int> sessionVersion = ValueNotifier<int>(0);

  static void setBaseUrl(String url) {
    final validated = validateAndNormalizeBaseUrl(url);
    if (!kIsWeb && !kReleaseMode && Platform.isAndroid) {
      _baseUrl = validated.replaceAll('localhost', '10.0.2.2');
    } else {
      _baseUrl = validated;
    }
  }

  static const _debugBaseUrlKey = 'debug_backend_url';
  static const debugServerPickerEnabled =
      kDebugMode &&
      bool.fromEnvironment('ENABLE_LOCAL_SERVER_PICKER', defaultValue: true);

  static String _debugServerFromPreferences(
    SharedPreferences prefs, {
    required bool allowLocal,
  }) {
    final saved =
        prefs.getString(_debugBaseUrlKey) ?? prefs.getString('base_url');
    if (saved == null || saved.trim().isEmpty) return defaultBaseUrl;
    final host = Uri.tryParse(saved)?.host.toLowerCase();
    if (!allowLocal &&
        const {'localhost', '127.0.0.1', '10.0.2.2'}.contains(host)) {
      return defaultBaseUrl;
    }
    return saved;
  }

  static Future<void> loadDebugBaseUrl({
    bool allowLocal = debugServerPickerEnabled,
  }) async {
    if (kReleaseMode) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      setBaseUrl(_debugServerFromPreferences(prefs, allowLocal: allowLocal));
    } catch (_) {
      _baseUrl = defaultBaseUrl;
    }
  }

  static Future<void> saveDebugBaseUrl(String url) async {
    if (kReleaseMode) return;
    final validated = validateAndNormalizeBaseUrl(url);
    final prefs = await SharedPreferences.getInstance();
    if (!await prefs.setString(_debugBaseUrlKey, validated)) {
      throw StateError('Không lưu được URL máy chủ.');
    }
    setBaseUrl(validated);
  }

  static void setTokens({
    String? accessToken,
    String? refreshToken,
    String? email,
    String? role,
  }) {
    _accessToken = accessToken;
    _refreshToken = refreshToken;
    _userEmail = email;
    _userRole = role;
  }

  static bool get isAuthenticated =>
      _accessToken != null && _accessToken!.isNotEmpty;
  static String? get currentAccessToken => _accessToken;
  static String? get currentRefreshToken => _refreshToken;
  static String? get userEmail => _userEmail;
  static String? get userRole => _userRole;

  /// Role đã chuẩn hoá (null nếu không được mobile hỗ trợ).
  static AppRole? get appRole => parseAppRole(_userRole);

  /// Nạp token đã lưu từ kho an toàn (FlutterSecureStorage) khi ứng dụng khởi động
  static Future<bool> loadSavedTokens() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (prefs.getBool('session_invalidated') == true) {
        _accessToken = null;
        _refreshToken = null;
        _userEmail = null;
        _userRole = null;
        return false;
      }

      // Đảm bảo không tồn tại token lưu trái phép trong SharedPreferences
      await prefs.remove('access_token');
      await prefs.remove('refresh_token');

      // Đọc token từ kho an toàn duy nhất (Keystore/Keychain)
      _accessToken = await _secure.read(key: 'access_token');
      _refreshToken = await _secure.read(key: 'refresh_token');
      _userEmail = prefs.getString('user_email');
      _userRole = prefs.getString('user_role');
      if (_accessToken != null && parseAppRole(_userRole) == null) {
        // Phiên cũ có role thiếu/không hỗ trợ: xoá sạch, buộc đăng nhập lại.
        await clearTokens();
        return false;
      }

      // Bản debug: địa chỉ máy chủ người dùng đã lưu ở màn đăng nhập được ưu tiên, không bị trả về mặc định.
      final sessionUrl = prefs.getString('base_url');
      final savedUrl = kReleaseMode
          ? sessionUrl
          : _debugServerFromPreferences(
              prefs,
              allowLocal: debugServerPickerEnabled,
            );
      if (_accessToken?.isNotEmpty == true &&
          sessionUrl != null &&
          savedUrl != null &&
          validateAndNormalizeBaseUrl(sessionUrl) !=
              validateAndNormalizeBaseUrl(savedUrl)) {
        await clearTokens();
        setBaseUrl(savedUrl);
        return false;
      }
      if (savedUrl != null && savedUrl.isNotEmpty) {
        try {
          setBaseUrl(savedUrl);
        } catch (_) {
          // Nếu URL đã lưu không vượt qua kiểm định an toàn ở bản release, hoàn nguyên về default
          _baseUrl = defaultBaseUrl;
          await prefs.remove('base_url');
        }
      } else {
        _baseUrl = defaultBaseUrl;
      }
      return _accessToken != null && _accessToken!.isNotEmpty;
    } catch (_) {
      _accessToken = null;
      _refreshToken = null;
      _userEmail = null;
      _userRole = null;
      return false;
    }
  }

  /// Lưu token DUY NHẤT vào kho an toàn (FlutterSecureStorage) và thông tin phiên không nhạy cảm vào SharedPreferences
  static Future<void> saveTokens({
    required String accessToken,
    required String refreshToken,
    String? email,
    String? role,
  }) async {
    _accessToken = accessToken;
    _refreshToken = refreshToken;
    _userEmail = email;
    _userRole = role;
    try {
      final prefs = await SharedPreferences.getInstance();
      if (!await prefs.setBool('session_invalidated', true))
        throw StateError('Không thể bảo vệ phiên đăng nhập.');
      // 1. Ghi token vào kho an toàn hệ thống
      await _secure.write(key: 'access_token', value: accessToken);
      await _secure.write(key: 'refresh_token', value: refreshToken);

      // 2. Bảo đảm KHÔNG BAO GIỜ lưu token vào SharedPreferences
      await prefs.remove('access_token');
      await prefs.remove('refresh_token');

      if (email != null) await prefs.setString('user_email', email);
      if (role != null) await prefs.setString('user_role', role);

      // Chỉ lưu baseUrl nếu hợp lệ
      if (kReleaseMode) {
        if (Uri.tryParse(_baseUrl)?.scheme == 'https') {
          await prefs.setString('base_url', _baseUrl);
        }
      } else {
        await prefs.setString('base_url', _baseUrl);
      }
      if (!await prefs.setBool('session_invalidated', false))
        throw StateError('Không lưu được phiên đăng nhập.');
      if (_accessToken == accessToken) onTokensSaved?.call();
    } catch (_) {
      _accessToken = null;
      _refreshToken = null;
      _userEmail = null;
      _userRole = null;
      sessionVersion.value++;
      rethrow;
    }
  }

  /// Xóa sạch token trong kho an toàn và toàn bộ thông tin phiên khi đăng xuất
  static Future<void> clearTokens() async {
    _refreshCompleter = null;
    final refreshSave = _refreshSave;
    _accessToken = null;
    _refreshToken = null;
    _userEmail = null;
    _userRole = null;
    // Finish any refresh write already in progress before deleting its keys.
    if (refreshSave != null) {
      try {
        await refreshSave;
      } catch (_) {}
    }
    var invalidatedOnDisk = false;
    try {
      final prefs = await SharedPreferences.getInstance();
      invalidatedOnDisk = await prefs.setBool('session_invalidated', true);
      for (final key in [
        'access_token',
        'refresh_token',
        'user_email',
        'user_role',
        'base_url',
      ]) {
        await prefs.remove(key);
      }
    } catch (_) {
      // Secure storage cleanup below is independent of preference availability.
    }
    try {
      await _secure.deleteAll();
      invalidatedOnDisk = true;
    } catch (_) {
      // A persisted invalidation marker prevents restoration of surviving keys.
    }
    sessionVersion.value++;
    onTokensCleared?.call();
    if (!invalidatedOnDisk)
      throw StateError(
        'Không thể xóa phiên đã lưu. Vui lòng thử đăng xuất lại.',
      );
  }

  static Map<String, String> get _headers => {
    'Content-Type': 'application/json',
    'Accept': 'application/json',
    if (_accessToken != null) 'Authorization': 'Bearer $_accessToken',
  };

  // ─── Helper: auto refresh on 401 ────────────────────────────────────
  static Future<http.Response?> _getWithAuth(
    String url, {
    Duration timeout = const Duration(seconds: 15),
  }) async {
    // Id rỗng ("/zones//..."): chưa có Zone/Trang trại được chọn, gọi lên máy chủ chỉ tốn một lượt mạng rồi lỗi.
    if (RegExp(r'/(zones|farms|fields)//').hasMatch(url)) return null;
    final uri = Uri.parse(url);
    _assertSecureRequest(uri);
    final server = baseUrl;
    final session = sessionVersion.value;
    var resp = await _client.get(uri, headers: _headers).timeout(timeout);
    if (resp.statusCode == 401 &&
        server == baseUrl &&
        session == sessionVersion.value) {
      final ok = await refreshToken();
      if (ok && server == baseUrl && session == sessionVersion.value) {
        resp = await _client.get(uri, headers: _headers).timeout(timeout);
      }
    }
    return resp;
  }

  static Future<http.Response?> _postWithAuth(
    String url,
    Map<String, dynamic> body, {
    Duration timeout = const Duration(seconds: 15),
  }) async {
    final uri = Uri.parse(url);
    _assertSecureRequest(uri);
    final server = baseUrl;
    final session = sessionVersion.value;
    var resp = await _client
        .post(uri, headers: _headers, body: jsonEncode(body))
        .timeout(timeout);
    if (resp.statusCode == 401 &&
        server == baseUrl &&
        session == sessionVersion.value) {
      final ok = await refreshToken();
      if (ok && server == baseUrl && session == sessionVersion.value) {
        resp = await _client
            .post(uri, headers: _headers, body: jsonEncode(body))
            .timeout(timeout);
      }
    }
    return resp;
  }

  static Future<http.Response?> _deleteWithAuth(
    String url, {
    Duration timeout = const Duration(seconds: 15),
  }) async {
    final uri = Uri.parse(url);
    _assertSecureRequest(uri);
    final server = baseUrl;
    final session = sessionVersion.value;
    var resp = await _client.delete(uri, headers: _headers).timeout(timeout);
    if (resp.statusCode == 401 &&
        server == baseUrl &&
        session == sessionVersion.value) {
      final ok = await refreshToken();
      if (ok && server == baseUrl && session == sessionVersion.value) {
        resp = await _client.delete(uri, headers: _headers).timeout(timeout);
      }
    }
    return resp;
  }

  static Future<http.Response?> _putWithAuth(
    String url,
    Map<String, dynamic> body, {
    Duration timeout = const Duration(seconds: 15),
  }) async {
    final uri = Uri.parse(url);
    _assertSecureRequest(uri);
    final server = baseUrl;
    final session = sessionVersion.value;
    var resp = await _client
        .put(uri, headers: _headers, body: jsonEncode(body))
        .timeout(timeout);
    if (resp.statusCode == 401 &&
        server == baseUrl &&
        session == sessionVersion.value) {
      final ok = await refreshToken();
      if (ok && server == baseUrl && session == sessionVersion.value) {
        resp = await _client
            .put(uri, headers: _headers, body: jsonEncode(body))
            .timeout(timeout);
      }
    }
    return resp;
  }

  // ─── 1. Auth: Đăng nhập ─────────────────────────────────────────────
  static Future<Map<String, dynamic>?> login(
    String email,
    String password,
  ) async {
    try {
      final server = baseUrl;
      final loginUri = Uri.parse('$server/api/v1/auth/login');
      _assertSecureRequest(loginUri);
      final response = await _client
          .post(
            loginUri,
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode({'email': email, 'password': password}),
          )
          .timeout(const Duration(seconds: 8));

      if (server != baseUrl) {
        return {
          'error': 'server_changed',
          'detail': 'Địa chỉ máy chủ đã thay đổi. Vui lòng đăng nhập lại.',
        };
      }

      if (response.statusCode == 200) {
        final data = jsonDecode(utf8.decode(response.bodyBytes));
        final token = data['accessToken'] as String?;
        final rToken = data['refreshToken'] as String?;
        final role = (data['user'] is Map ? data['user']['role'] : data['role'])
            ?.toString();
        if (parseAppRole(role) == null) {
          // Role không hỗ trợ: thu hồi token vừa cấp (best effort) mà không xóa dữ liệu ngoại tuyến của người dùng trước.
          if (token != null && token.isNotEmpty) {
            try {
              final logoutUri = Uri.parse('$server/api/v1/auth/logout');
              _assertSecureRequest(logoutUri);
              await _client
                  .post(
                    logoutUri,
                    headers: {
                      'Content-Type': 'application/json',
                      'Authorization': 'Bearer $token',
                    },
                    body: jsonEncode({'refreshToken': rToken ?? ''}),
                  )
                  .timeout(const Duration(seconds: 4));
            } catch (_) {}
          }
          return {
            'error': 'unsupported_role',
            'message': unsupportedRoleMessage(role),
          };
        }
        if (token == null ||
            token.isEmpty ||
            rToken == null ||
            rToken.isEmpty) {
          return {
            'error': 'invalid_response',
            'detail': 'Phản hồi đăng nhập từ máy chủ không hợp lệ.',
          };
        }
        // Tài khoản khác người dùng trước trên máy: xoá bản nháp/đệm GIS của người cũ.
        await _claimUserLocalData(email);
        await saveTokens(
          accessToken: token,
          refreshToken: rToken,
          email: email,
          role: role,
        );
        return data;
      }
      // `detail`: lý do cụ thể do backend trả (vd. tài khoản bị khóa tạm thời), giống web hiển thị extractApiError.
      return {
        'error': response.statusCode,
        'body': response.body,
        'detail': ?_loginDetail(response),
      };
    } catch (e) {
      return {'error': 'network', 'message': _viMessage(e.toString())};
    }
  }

  static String? _loginDetail(http.Response response) {
    try {
      final body = jsonDecode(utf8.decode(response.bodyBytes));
      if (body is Map<String, dynamic>) {
        final d =
            body['detail']?.toString().trim() ??
            body['message']?.toString().trim();
        if (d != null &&
            d.isNotEmpty &&
            !_genericHttpTitles.contains(d.toLowerCase())) {
          return _viMessage(d);
        }
      }
    } catch (_) {}
    return null;
  }

  // ─── Auth: Đăng ký tài khoản ─────────────────────────────────────────
  static Future<Map<String, dynamic>?> register({
    required String email,
    required String fullName,
    required String password,
    String? phone,
    String role = 'Farmer',
  }) async {
    try {
      final registerUri = Uri.parse('$baseUrl/api/v1/auth/register');
      _assertSecureRequest(registerUri);
      final response = await _client
          .post(
            registerUri,
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode({
              'email': email,
              'fullName': fullName,
              'phone': phone,
              'password': password,
              'role': role,
            }),
          )
          .timeout(const Duration(seconds: 8));

      if (response.statusCode == 201 || response.statusCode == 200) {
        return jsonDecode(utf8.decode(response.bodyBytes));
      }
      return {
        'error': response.statusCode,
        'body': response.body,
        'message': errorMessageFor(response),
      };
    } catch (e) {
      return {'error': 'network', 'message': _viMessage(e.toString())};
    }
  }

  /// Hook tùy chọn chạy trước khi thu hồi phiên (vd. dừng dịch vụ theo dõi nền).
  static Future<void> Function()? onBeforeLogout;

  /// Hook tùy chọn chạy sau khi lưu token mới (đăng nhập hoặc làm mới JWT).
  static void Function()? onTokensSaved;

  /// Hook tùy chọn chạy sau khi xóa token (đăng xuất, phiên hết hạn, đổi máy chủ).
  static void Function()? onTokensCleared;

  // ─── Auth: Đăng xuất ────────────────────────────────────────────────
  static Future<bool> logout() async {
    try {
      if (_accessToken != null) {
        try {
          await onBeforeLogout?.call().timeout(const Duration(seconds: 3));
        } catch (_) {}
        final logoutUri = Uri.parse('$baseUrl/api/v1/auth/logout');
        _assertSecureRequest(logoutUri);
        await _client
            .post(
              logoutUri,
              headers: _headers,
              body: jsonEncode({
                'refreshToken': _refreshToken,
                'revokeAllDevices': false,
              }),
            )
            .timeout(const Duration(seconds: 5));
      }
    } catch (_) {}
    await clearTokens();
    await clearUserLocalData();
    return true;
  }

  /// Khoá lưu cục bộ theo người dùng: bản nháp công việc và bộ nhớ đệm GIS ngoại tuyến.
  static const List<String> _userLocalDataPrefixes = [
    'smartfarm_task_draft_',
    'smartfarm_gis_',
    RecoverablePhotoPicker.prefsKey,
  ];
  static const String _localDataOwnerKey = 'local_data_owner';

  /// Xoá dữ liệu cục bộ của tài khoản (bản nháp, đệm GIS) để tài khoản khác dùng chung máy không thấy.
  /// Gọi khi đăng xuất chủ động. KHÔNG gọi ở [clearTokens] vì app xoá phiên mỗi lần khởi động,
  /// còn bản nháp cần giữ qua lần mở app sau khi mất mạng.
  static Future<void> clearUserLocalData() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      for (final key in prefs.getKeys().toList()) {
        if (_userLocalDataPrefixes.any(key.startsWith)) await prefs.remove(key);
      }
      await prefs.remove(_localDataOwnerKey);
    } catch (_) {}
    // Xoá tệp ảnh chờ tải; không chờ để đăng xuất không phụ thuộc vào bộ nhớ thiết bị.
    PendingPhotoStore.clearAll().ignore();
  }

  /// Đăng nhập bằng tài khoản khác chủ dữ liệu cục bộ hiện có → xoá dữ liệu cũ trước.
  static Future<void> _claimUserLocalData(String? email) async {
    if (email == null || email.trim().isEmpty) return;
    final owner = email.trim().toLowerCase();
    try {
      final prefs = await SharedPreferences.getInstance();
      final current = prefs.getString(_localDataOwnerKey);
      if (current != owner) {
        await clearUserLocalData();
        await prefs.setString(_localDataOwnerKey, owner);
      }
    } catch (_) {}
  }

  // ─── Refresh Token (Concurrency Guarded) ───────────────────────────
  static Future<bool> refreshToken() async {
    if (_refreshToken == null || _refreshToken!.trim().isEmpty) {
      // Do not leave a stale access token active in the UI after the server rejects it.
      // The session listener will route the app back to sign-in.
      if (_accessToken != null && _accessToken!.isNotEmpty) await clearTokens();
      return false;
    }
    if (_refreshCompleter != null) {
      return _refreshCompleter!.future;
    }
    final refresh = Completer<bool>();
    _refreshCompleter = refresh;
    final server = baseUrl;
    final token = _refreshToken;
    var refreshed = false;
    try {
      final refreshUri = Uri.parse('$server/api/v1/auth/refresh');
      _assertSecureRequest(refreshUri);
      final response = await _client
          .post(
            refreshUri,
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode({'refreshToken': token}),
          )
          .timeout(const Duration(seconds: 6));

      if (!identical(_refreshCompleter, refresh) ||
          server != baseUrl ||
          token != _refreshToken) {
        return false;
      }
      if (response.statusCode == 200) {
        final data = jsonDecode(utf8.decode(response.bodyBytes));
        final newAccess = data is Map ? data['accessToken']?.toString() : null;
        final newRefresh =
            (data is Map ? data['refreshToken']?.toString() : null) ?? token;
        if (newAccess == null || newAccess.isEmpty || newRefresh == null) {
          await clearTokens();
          return false;
        }
        final save = saveTokens(
          accessToken: newAccess,
          refreshToken: newRefresh,
          email: _userEmail,
          role: _userRole,
        );
        _refreshSave = save;
        try {
          await save;
        } finally {
          if (identical(_refreshSave, save)) _refreshSave = null;
        }
        refreshed = identical(_refreshCompleter, refresh) && server == baseUrl;
        return refreshed;
      }
      if (response.statusCode == 400 ||
          response.statusCode == 401 ||
          response.statusCode == 403) {
        // Refresh token bị từ chối/hết hạn/bị thu hồi: xoá phiên.
        await clearTokens();
      }
      return false;
    } catch (_) {
      return false;
    } finally {
      if (identical(_refreshCompleter, refresh)) _refreshCompleter = null;
      refresh.complete(refreshed);
    }
  }

  // ─── IoT deployment (IOT-V1) ────────────────────────────────────────
  // TenantId/FarmId không do client quyết định: backend lấy từ JWT và từ deployment request.
  static dynamic _decodeOrThrow(
    http.Response? resp, {
    Set<int> ok = const {200, 201},
  }) {
    if (resp == null || !ok.contains(resp.statusCode)) {
      throw Exception(_apiErrorMessage(resp));
    }
    return resp.bodyBytes.isEmpty
        ? null
        : jsonDecode(utf8.decode(resp.bodyBytes));
  }

  // ─── Lời mời & quyền Zone của nhân công ──────────
  static List<Map<String, dynamic>> _asMapList(dynamic data) => [
    for (final item in (data as List? ?? const []))
      Map<String, dynamic>.from(item as Map),
  ];

  // ─── 10c. Luồng đồng bộ với Web FE ────────────────────────────────────
  static List<Map<String, dynamic>> _listOf(dynamic data) {
    final raw = data is Map && data['value'] is List ? data['value'] : data;
    return raw is List ? _asMapList(raw) : <Map<String, dynamic>>[];
  }

  static String _isoDate(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  /// Giống _decodeOrThrow nhưng luôn giải mã UTF-8 (tên tiếng Việt) bất kể header charset.
  static dynamic _decodeUtf8OrThrow(
    http.Response? resp, {
    Set<int> ok = const {200, 201},
  }) {
    if (resp == null || !ok.contains(resp.statusCode))
      throw Exception(_apiErrorMessage(resp));
    return resp.bodyBytes.isEmpty
        ? null
        : jsonDecode(utf8.decode(resp.bodyBytes));
  }

  // ─── VietGAP Knowledge Documents ──────────────────────────────────────────
  static String _apiErrorMessage(http.Response? response) =>
      errorMessageFor(response);

  /// Thông báo lỗi dễ hiểu cho người dùng từ phản hồi của backend.
  /// Ưu tiên nội dung do backend trả về (detail/message/errors); khi không có hoặc chỉ là tiêu đề chung
  /// ("Forbidden", "Bad Request"...) thì dùng câu tiếng Việt theo mã HTTP, đặc biệt 401/403.
  /// Việt hóa các thông báo tiếng Anh của backend gặp trong luồng lắp đặt / hợp đồng (kiểm tra theo cụm từ, không phân biệt hoa thường).
  static const _viMessages = <String, String>{
    'the authenticated role is not allowed to access this resource':
        'Tài khoản của bạn không có quyền thực hiện thao tác này.',
    'only the assigned technician':
        'Phiếu dịch vụ này chưa được quản trị viên giao cho bạn nên bạn chưa lập được báo giá. Hãy nhờ quản trị viên gán phiếu cho bạn rồi thử lại.',
    'plan items must be non-empty':
        'Kế hoạch thiết bị đang trống hoặc không hợp lệ: cần ít nhất một model thiết bị, mỗi model một dòng, số lượng 1–100. Hãy lập kế hoạch trước.',
    'device model is not in the confirmed deployment plan':
        'Thiết bị này không thuộc model nào trong kế hoạch đã xác nhận. Hãy cấp phát lại với đúng model trong kế hoạch.',
    'final acceptance requires the linked deployment request to be completed':
        'Chỉ nghiệm thu được khi kỹ thuật viên đã bấm "Hoàn tất lắp đặt".',
    'deposit must be paid before':
        'Cần ký hợp đồng và thanh toán cọc trước bước này.',
    'zone already has a non-terminal deployment request':
        'Zone này đang có một yêu cầu triển khai chưa kết thúc. Hãy hoàn tất hoặc hủy yêu cầu đó trước.',
    'an account with this email already exists':
        'Email này đã được sử dụng cho một tài khoản khác. Vui lòng đăng nhập hoặc dùng email khác.',
    'public registration allows only':
        'Đăng ký công khai chỉ áp dụng cho Chủ trang trại hoặc Nông dân.',
    'password must be 8-100 characters':
        'Mật khẩu phải dài 8–100 ký tự và bao gồm chữ hoa, chữ thường, chữ số và ký tự đặc biệt.',
    'the otp field is required': 'Vui lòng nhập mã OTP xác thực.',
    'the account is temporarily locked':
        'Tài khoản đã bị tạm khóa do nhập sai mật khẩu nhiều lần. Vui lòng thử lại sau 15 phút hoặc liên hệ quản trị viên.',
    'the account is not active':
        'Tài khoản hiện đang bị khóa hoặc chưa được kích hoạt.',
    'invalid email or password': 'Email hoặc mật khẩu không chính xác.',
    'current password is incorrect': 'Mật khẩu hiện tại không chính xác.',
    'an operating zone cannot change area or boundary':
        'Zone đang ở trạng thái Vận hành nên không đổi được ranh giới/diện tích. Chuyển Zone về Ngừng hoạt động (Inactive) rồi sửa lại.',
    'exceeds the farm area':
        'Diện tích thửa đất vượt diện tích còn lại của trang trại. Hãy thu nhỏ thửa đất hoặc cập nhật diện tích trang trại trước.',
    'connection refused':
        'Không thể kết nối máy chủ backend (kết nối bị từ chối). Vui lòng kiểm tra lại URL máy chủ.',
    'failed host lookup':
        'Không tìm thấy địa chỉ máy chủ. Vui lòng kiểm tra lại URL backend hoặc kết nối mạng.',
    'network is unreachable':
        'Mạng không khả dụng. Vui lòng kiểm tra kết nối Wi-Fi hoặc 4G/5G.',
    'connection was aborted':
        'Kết nối tới máy chủ đã bị ngắt quãng. Vui lòng thử lại.',
    'timed out':
        'Kết nối tới máy chủ quá thời gian chờ (timeout). Vui lòng thử lại.',
    'hóa đơn đã có giao dịch payos đang chờ xử lý':
        'Hóa đơn đã có giao dịch PayOS đang chờ xử lý. Vui lòng hoàn tất hoặc kiểm tra lại giao dịch hiện có.',
    'cổng thanh toán payos chưa được cấu hình':
        'Cổng thanh toán PayOS chưa được cấu hình trên hệ thống. Quản trị viên vui lòng kiểm tra thiết lập PayOS.',
    'hóa đơn này đã hoàn tất thanh toán':
        'Hóa đơn này đã được thanh toán đầy đủ.',
    'hóa đơn đã bị hủy, không thể tạo liên kết thanh toán':
        'Hóa đơn đã bị hủy, không thể tạo liên kết thanh toán.',
    // Từ chối khi duyệt khuyến nghị AI và khi thiếu quyền trên Zone.
    'already has an owner decision':
        'Khuyến nghị này đã được quyết định trước đó.',
    'not actionable or does not meet the confidence threshold':
        'Khuyến nghị không có hành động thực hiện được hoặc chưa đạt độ tin cậy tối thiểu.',
    'recommendation has expired':
        'Khuyến nghị đã hết hạn. Hãy yêu cầu AI phân tích mới.',
    'recommended actuator is no longer available':
        'Thiết bị được đề xuất không còn dùng được trong Zone này.',
    'soil-moisture telemetry is stale':
        'Số đo độ ẩm đất đã cũ. Hãy yêu cầu AI phân tích mới sau khi có số đo mới.',
    'planting season or growth stage changed':
        'Vụ trồng hoặc giai đoạn sinh trưởng đã thay đổi. Hãy yêu cầu AI phân tích mới.',
    'recommendation is not valid for this control action':
        'Khuyến nghị không còn hợp lệ cho thao tác điều khiển này.',
    'active command conflicts with this ai-approved action':
        'Đang có lệnh điều khiển khác trong Zone. Hãy chờ lệnh đó kết thúc rồi duyệt lại.',
    'does not have control permission for this zone':
        'Bạn chưa được cấp quyền điều khiển Zone này.',
    'farmer is not assigned to this zone':
        'Bạn chưa được phân công vào Zone này.',
    'farmer does not have access to this zone':
        'Bạn chưa được phân công vào Zone này.',
    'user does not belong to the requested tenant':
        'Tài khoản của bạn không có quyền thực hiện thao tác này.',
    'access is forbidden':
        'Tài khoản của bạn không có quyền thực hiện thao tác này.',
    'access forbidden':
        'Tài khoản của bạn không có quyền thực hiện thao tác này.',
  };

  static String _viMessage(String text) {
    final lower = text.toLowerCase();
    for (final e in _viMessages.entries) {
      if (lower.contains(e.key)) return e.value;
    }
    return text;
  }

  static String errorMessageFor(http.Response? response) {
    if (response == null) return 'Không nhận được phản hồi từ máy chủ.';
    String? fromBody;
    String? problemTitle;
    String? problemDetail;
    try {
      final body = jsonDecode(utf8.decode(response.bodyBytes));
      if (body is Map<String, dynamic>) {
        problemTitle = body['title']?.toString().trim();
        problemDetail = body['detail']?.toString().trim();
        final errors = body['errors'];
        String? validation;
        if (errors is Map) {
          final parts = <String>[
            for (final v in errors.values)
              if (v is List) ...v.map((e) => '$e') else '$v',
          ].where((e) => e.trim().isNotEmpty).toList();
          if (parts.isNotEmpty) validation = parts.join(' ');
        }
        final candidates = [
          body['detail'],
          body['message'],
          validation,
          body['title'],
        ];
        for (final c in candidates) {
          final t = c?.toString().trim();
          if (t != null &&
              t.isNotEmpty &&
              !_genericHttpTitles.contains(t.toLowerCase())) {
            fromBody = t;
            break;
          }
        }
      } else if (body is String && body.trim().isNotEmpty) {
        fromBody = body.trim();
      }
    } catch (_) {
      final raw = response.body.trim();
      if (raw.isNotEmpty && raw.length < 300 && !raw.startsWith('<'))
        fromBody = raw;
    }
    if (response.statusCode == 401 &&
        (problemTitle?.toLowerCase() == 'authentication required' ||
            problemDetail?.toLowerCase().contains(
                  'valid, active bearer token',
                ) ==
                true)) {
      return 'Phiên đăng nhập không còn hợp lệ. Vui lòng đăng nhập lại rồi thử lại.';
    }
    if (fromBody != null) return _viMessage(fromBody);
    switch (response.statusCode) {
      case 400:
      case 422:
        return 'Dữ liệu gửi lên chưa hợp lệ. Vui lòng kiểm tra lại các trường đã nhập.';
      case 401:
        return 'Phiên đăng nhập đã hết hạn. Vui lòng đăng nhập lại.';
      case 403:
        return 'Tài khoản của bạn không có quyền thực hiện thao tác này.';
      case 404:
        return 'Không tìm thấy dữ liệu yêu cầu (có thể đã bị xóa hoặc không thuộc tài khoản của bạn).';
      case 409:
        return 'Thao tác xung đột với dữ liệu hiện có. Hãy tải lại rồi thử lại.';
      case 429:
        return 'Bạn thao tác quá nhanh. Vui lòng thử lại sau ít phút.';
    }
    if (response.statusCode >= 500)
      return 'Máy chủ đang gặp lỗi (HTTP ${response.statusCode}). Vui lòng thử lại sau.';
    return 'Yêu cầu thất bại (HTTP ${response.statusCode}).';
  }

  static const Set<String> _genericHttpTitles = {
    'bad request',
    'unauthorized',
    'forbidden',
    'not found',
    'conflict',
    'internal server error',
    'one or more validation errors occurred.',
    'unprocessable entity',
  };
}

/// Backend chưa cung cấp endpoint tương ứng.
class UnsupportedApiException implements Exception {
  final String message;
  UnsupportedApiException(this.message);
  @override
  String toString() => message;
}
