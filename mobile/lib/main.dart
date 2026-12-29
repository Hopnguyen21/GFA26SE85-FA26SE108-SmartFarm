import 'dart:async';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:provider/provider.dart';
import 'core/providers/farm_provider.dart';
import 'core/services/api_service.dart';
import 'core/services/app_role.dart';
import 'core/services/push_notification_service.dart';
import 'core/theme/app_theme.dart';
import 'features/home/home_screen.dart';
import 'features/ai/ai_screen.dart';
import 'features/crops/crop_profiles_screen.dart';
import 'features/workforce/work_management_screen.dart';
import 'features/farms/gis_map_screen.dart';
import 'features/profile/profile_screen.dart';
import 'features/farmer/farmer_dashboard_screen.dart';
import 'features/tasks/alerts_tasks_screen.dart';
import 'features/support/technician_work_screen.dart';
import 'features/devices/technician_devices_screen.dart';
import 'features/tasks/technician_notifications_screen.dart';
import 'core/utils/haptics.dart';
import 'features/auth/login_screen.dart';

/// Chỉ dùng cho môi trường Debug/Phát triển nội bộ khi làm việc với chứng chỉ tự ký cục bộ.
/// Tuyệt đối KHÔNG bỏ qua xác minh chứng chỉ trong bản Release hoặc cho các host ngoài danh sách cục bộ.
class DebugLocalHttpOverrides extends HttpOverrides {
  static const Set<String> localDevHosts = {
    'localhost',
    '127.0.0.1',
    '10.0.2.2',
  };

  /// Kiểm tra host có được phép dùng chứng chỉ tự ký hay không.
  /// Tuyệt đối từ chối nếu không phải chế độ debug hoặc không phải host nội bộ.
  static bool isHostPermittedForSelfSigned(
    String host, {
    bool isDebug = kDebugMode,
  }) {
    if (!isDebug) return false;
    return localDevHosts.contains(host.toLowerCase());
  }

  @override
  HttpClient createHttpClient(SecurityContext? context) {
    final client = super.createHttpClient(context);
    if (!kDebugMode) {
      return client;
    }
    client
        .badCertificateCallback = (X509Certificate cert, String host, int port) {
      // Chỉ cho phép chứng chỉ tự ký cục bộ trong chế độ debug cho host phát triển nội bộ
      return isHostPermittedForSelfSigned(host, isDebug: true);
    };
    return client;
  }
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  if (!kReleaseMode) {
    await ApiService.loadDebugBaseUrl();
  }
  await PushNotificationService.init();
  // Bản release TUYỆT ĐỐI không dùng HttpOverrides, tuân thủ xác minh TLS chuẩn của hệ điều hành
  if (kDebugMode) {
    HttpOverrides.global = DebugLocalHttpOverrides();
  } else {
    HttpOverrides.global = null;
  }
  runApp(
    MultiProvider(
      providers: [ChangeNotifierProvider(create: (_) => FarmProvider())],
      child: const SmartFarmApp(),
    ),
  );
}

class SmartFarmApp extends StatelessWidget {
  const SmartFarmApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'SmartFarm Nông Nghiệp Thông Minh',
      debugShowCheckedModeBanner: false,
      theme: buildAppTheme(),
      locale: const Locale('vi', 'VN'),
      supportedLocales: const [Locale('vi', 'VN'), Locale('en', 'US')],
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      builder: (context, child) {
        // Cho phép người dùng phóng chữ theo cài đặt hệ thống nhưng giới hạn để bố cục không vỡ.
        final media = MediaQuery.of(context);
        return MediaQuery(
          data: media.copyWith(
            textScaler: media.textScaler.clamp(
              minScaleFactor: 0.9,
              maxScaleFactor: 1.3,
            ),
          ),
          // Chạm vào vùng trống để ẩn bàn phím.
          child: GestureDetector(
            behavior: HitTestBehavior.translucent,
            onTap: () => FocusManager.instance.primaryFocus?.unfocus(),
            child: child ?? const SizedBox.shrink(),
          ),
        );
      },
      shortcuts: {
        ...WidgetsApp.defaultShortcuts,
        const SingleActivator(
          LogicalKeyboardKey.arrowLeft,
        ): const ExtendSelectionByCharacterIntent(
          forward: false,
          collapseSelection: true,
        ),
        const SingleActivator(
          LogicalKeyboardKey.arrowRight,
        ): const ExtendSelectionByCharacterIntent(
          forward: true,
          collapseSelection: true,
        ),
        const SingleActivator(
          LogicalKeyboardKey.arrowUp,
        ): const ExtendSelectionVerticallyToAdjacentLineIntent(
          forward: false,
          collapseSelection: true,
        ),
        const SingleActivator(
          LogicalKeyboardKey.arrowDown,
        ): const ExtendSelectionVerticallyToAdjacentLineIntent(
          forward: true,
          collapseSelection: true,
        ),
      },
      home: const AppEntryPoint(),
    );
  }
}

/// Entry point: Show LoginScreen nếu chưa đăng nhập, MainNavigationShell nếu đã đăng nhập
class AppEntryPoint extends StatefulWidget {
  const AppEntryPoint({super.key});

  @override
  State<AppEntryPoint> createState() => _AppEntryPointState();
}

class _AppEntryPointState extends State<AppEntryPoint> {
  bool _isCheckingAuth = true;
  bool _hasSession = false;

  void _onSessionChanged() {
    if (!mounted) return;
    // Phiên bị xoá (đăng xuất hoặc hết hạn): bỏ dữ liệu của tài khoản cũ trước khi tài khoản khác đăng nhập.
    if (!ApiService.isAuthenticated && _hasSession) {
      _hasSession = false;
      Provider.of<FarmProvider>(context, listen: false).resetState();
    }
    setState(() {});
  }

  @override
  void initState() {
    super.initState();
    ApiService.sessionVersion.addListener(_onSessionChanged);
    _restoreSession();
  }

  @override
  void dispose() {
    ApiService.sessionVersion.removeListener(_onSessionChanged);
    super.dispose();
  }

  /// Giữ đăng nhập: khôi phục phiên lưu trong kho an toàn. Access token hết hạn thì lệnh gọi API đầu tiên tự làm mới;
  /// máy chủ từ chối làm mới thì ApiService xoá phiên và màn đăng nhập hiện lại. Mất mạng thì vẫn giữ phiên.
  Future<void> _restoreSession() async {
    final restored = await ApiService.loadSavedTokens();
    if (!mounted) return;
    if (restored)
      _startSession(); // đặt vai trò trước khi dựng thanh điều hướng
    setState(() => _isCheckingAuth = false);
  }

  void _onLoginSuccess() {
    setState(() {});
    _startSession();
  }

  void _startSession() {
    final role = parseAppRole(ApiService.userRole);
    if (role == null) {
      ApiService.clearTokens();
      return;
    }
    _hasSession = true;
    final provider = Provider.of<FarmProvider>(context, listen: false);
    provider.switchRole(providerRoleName(role));
    provider.fetchFromApi();
  }

  @override
  Widget build(BuildContext context) {
    if (_isCheckingAuth) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    if (!ApiService.isAuthenticated) {
      return LoginScreen(onLoginSuccess: _onLoginSuccess);
    }
    return const MainNavigationShell();
  }
}

class MainNavigationShell extends StatefulWidget {
  const MainNavigationShell({super.key});

  @override
  State<MainNavigationShell> createState() => _MainNavigationShellState();
}

class _MainNavigationShellState extends State<MainNavigationShell> {
  int _currentIndex = 0;

  ValueNotifier<String?>? _commandAlert;
  bool _notificationInboxOpen = false;

  @override
  void initState() {
    super.initState();
    PushNotificationService.syncBackgroundMonitor();
    PushNotificationService.incomingPushTick.addListener(_onIncomingPush);
    WidgetsBinding.instance.addPostFrameCallback((_) => _onIncomingPush());
  }

  void _onIncomingPush() {
    if (!mounted || !PushNotificationService.consumeNotificationTap()) return;
    final p = Provider.of<FarmProvider>(context, listen: false);
    unawaited(p.fetchNotifications());
    if (_notificationInboxOpen) return;
    _notificationInboxOpen = true;
    final Widget destination = p.currentRole == 'TECHNICIAN'
        ? const TechnicianNotificationsScreen()
        : const AlertsTasksScreen();
    unawaited(
      Navigator.of(context)
          .push<void>(MaterialPageRoute(builder: (_) => destination))
          .whenComplete(() => _notificationInboxOpen = false),
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final alert = Provider.of<FarmProvider>(
      context,
      listen: false,
    ).commandAlert;
    if (identical(alert, _commandAlert)) return;
    _commandAlert?.removeListener(_showCommandAlert);
    _commandAlert = alert..addListener(_showCommandAlert);
  }

  @override
  void dispose() {
    PushNotificationService.incomingPushTick.removeListener(_onIncomingPush);
    _commandAlert?.removeListener(_showCommandAlert);
    super.dispose();
  }

  /// Lệnh điều khiển không được xác nhận: báo ngay trên màn đang mở, kể cả màn con nằm trên thanh điều hướng.
  void _showCommandAlert() {
    final message = _commandAlert?.value;
    if (message == null || !mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: const Color(0xFFDC2626),
        duration: const Duration(seconds: 10),
        showCloseIcon: true,
      ),
    );
  }

  /// Các tab đã mở ít nhất một lần. Tab chưa mở KHÔNG được dựng (trước đây IndexedStack dựng cả 5 tab ngay khi vào app:
  /// bản đồ GIS, trợ lý AI... đều tải dữ liệu và dựng lại theo mỗi lần đồng bộ dù người dùng chưa mở). Mở rồi thì giữ trạng thái.
  final Set<int> _visitedTabs = {0};

  // Owner screens (includes AI)
  static const List<Widget> _ownerScreens = [
    HomeScreen(),
    WorkManagementScreen(),
    GISMapScreen(),
    AiAssistantScreen(),
    ProfileScreen(),
  ];

  // Technician screens (No AI -> Alerts/Tasks)
  // Tab đầu là công việc của kỹ thuật viên nền tảng (tiếp nhận, khảo sát, lắp đặt), KHÔNG phải trang chủ theo dõi của chủ trang trại:
  // kỹ thuật viên không thuộc trang trại nào và backend không cho đọc telemetry/điều khiển của trang trại.
  static const List<Widget> _technicianScreens = [
    // Công việc: một danh sách, mỗi yêu cầu một thẻ; thao tác đổi theo tiến độ (trước cọc, đã cọc, sau hoàn tất).
    TechnicianWorkScreen(),
    TechnicianDevicesScreen(),
    TechnicianNotificationsScreen(),
    ProfileScreen(),
  ];

  // Farmer screens (No AI -> Tasks & Alerts)
  // Trang chủ Nông dân chuyển tab qua callback để các lối tắt (GIS, cảnh báo) dùng đúng thanh điều hướng.
  List<Widget> get _farmerScreens => [
    FarmerDashboardScreen(
      onSelectTab: (i) {
        setState(() => _currentIndex = i);
        GISMapScreen.isTabActive.value = i == 2;
        if (i == 2) GISMapScreen.refreshSignal.value++;
      },
    ),
    const CropProfilesScreen(),
    const GISMapScreen(),
    const AlertsTasksScreen(initialTab: 2),
    const ProfileScreen(),
  ];

  @override
  Widget build(BuildContext context) {
    final farmProvider = Provider.of<FarmProvider>(context);
    _visitedTabs.add(_currentIndex);
    final role = farmProvider.currentRole;
    final isFarmer = role == 'FARMER';
    final isTech = role == 'TECHNICIAN';
    final isOwner = !isFarmer && !isTech;
    final screens = isFarmer
        ? _farmerScreens
        : (isTech ? _technicianScreens : _ownerScreens);
    final safeIndex = _currentIndex.clamp(0, screens.length - 1);
    _visitedTabs.add(safeIndex);
    final unreadNotifications = farmProvider.unreadNotificationCount;
    final farmerInboxCount = farmProvider.unreadBellCount;

    return PopScope(
      canPop: safeIndex == 0,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) {
          setState(() => _currentIndex = 0);
          GISMapScreen.isTabActive.value = false;
        }
      },
      child: Scaffold(
        body: Column(
          children: [
            if (farmProvider.syncError != null)
              Semantics(
                liveRegion: true,
                child: Material(
                  color: const Color(0xFFFEF3C7),
                  child: SafeArea(
                    bottom: false,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 6,
                      ),
                      child: Row(
                        children: [
                          const Icon(
                            Icons.cloud_off,
                            size: 18,
                            color: Color(0xFF92400E),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              'Không đồng bộ được: ${farmProvider.syncError}',
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 12,
                                height: 1.35,
                                color: Color(0xFF92400E),
                              ),
                            ),
                          ),
                          TextButton(
                            onPressed: farmProvider.isLoadingApi
                                ? null
                                : farmProvider.fetchFromApi,
                            style: TextButton.styleFrom(
                              foregroundColor: const Color(0xFF92400E),
                            ),
                            child: const Text(
                              'Thử lại',
                              style: TextStyle(fontSize: 12.5),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            Expanded(
              child: IndexedStack(
                index: safeIndex,
                children: [
                  for (var i = 0; i < screens.length; i++)
                    _visitedTabs.contains(i)
                        ? screens[i]
                        : const SizedBox.shrink(),
                ],
              ),
            ),
          ],
        ),
        bottomNavigationBar: NavigationBar(
          selectedIndex: safeIndex,
          onDestinationSelected: (index) {
            AppHaptics.selection();
            setState(() => _currentIndex = index);
            // Owner & Farmer đều đặt tab Bản Đồ ở vị trí 2: bật đồng bộ sống 5s và làm mới ngay khi chuyển vào.
            final mapActive = !isTech && index == 2;
            GISMapScreen.isTabActive.value = mapActive;
            if (mapActive) {
              GISMapScreen.refreshSignal.value++;
            }
          },
          labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
          destinations: isTech
              ? [
                  NavigationDestination(
                    icon: Icon(Icons.home_repair_service_outlined),
                    selectedIcon: Icon(
                      Icons.home_repair_service,
                      color: Color(0xFF0B5E56),
                    ),
                    label: 'Công Việc',
                  ),
                  NavigationDestination(
                    icon: Icon(Icons.monitor_heart_outlined),
                    selectedIcon: Icon(
                      Icons.monitor_heart,
                      color: Color(0xFF0B5E56),
                    ),
                    label: 'Thiết Bị',
                  ),
                  NavigationDestination(
                    icon: Badge(
                      isLabelVisible: unreadNotifications > 0,
                      label: Text(
                        unreadNotifications > 99
                            ? '99+'
                            : '$unreadNotifications',
                      ),
                      child: const Icon(Icons.notifications_outlined),
                    ),
                    selectedIcon: Badge(
                      isLabelVisible: unreadNotifications > 0,
                      label: Text(
                        unreadNotifications > 99
                            ? '99+'
                            : '$unreadNotifications',
                      ),
                      child: const Icon(
                        Icons.notifications,
                        color: AppColors.ink,
                      ),
                    ),
                    label: 'Thông Báo',
                  ),
                  const NavigationDestination(
                    icon: Icon(Icons.person_outline),
                    selectedIcon: Icon(Icons.person, color: Color(0xFF0B5E56)),
                    label: 'Hồ Sơ',
                  ),
                ]
              : [
                  NavigationDestination(
                    icon: Icon(
                      isFarmer
                          ? Icons.grass_outlined
                          : (isTech
                                ? Icons.precision_manufacturing_outlined
                                : Icons.dashboard_outlined),
                    ),
                    selectedIcon: Icon(
                      isFarmer
                          ? Icons.grass
                          : (isTech
                                ? Icons.precision_manufacturing
                                : Icons.dashboard),
                      color: const Color(0xFF0B5E56),
                    ),
                    label: isFarmer
                        ? 'Khu Vực'
                        : (isTech ? 'Khảo Sát' : 'Trang Trại'),
                  ),
                  NavigationDestination(
                    icon: Icon(
                      isTech
                          ? Icons.monitor_heart_outlined
                          : (isOwner
                                ? Icons.assignment_ind_outlined
                                : Icons.eco_outlined),
                    ),
                    selectedIcon: Icon(
                      isTech
                          ? Icons.monitor_heart
                          : (isOwner ? Icons.assignment_ind : Icons.eco),
                      color: const Color(0xFF0B5E56),
                    ),
                    label: isTech
                        ? 'Thiết Bị'
                        : (isOwner ? 'Công Việc' : 'Cây Trồng'),
                  ),
                  const NavigationDestination(
                    icon: Icon(Icons.map_outlined),
                    selectedIcon: Icon(Icons.map, color: Color(0xFF0B5E56)),
                    label: 'Bản Đồ',
                  ),
                  NavigationDestination(
                    icon: isOwner
                        ? const Icon(Icons.psychology_outlined)
                        : isTech
                        ? const Icon(Icons.home_repair_service_outlined)
                        : Badge(
                            isLabelVisible: farmerInboxCount > 0,
                            label: Text(
                              farmerInboxCount > 99
                                  ? '99+'
                                  : '$farmerInboxCount',
                            ),
                            child: const Icon(Icons.assignment_outlined),
                          ),
                    selectedIcon: isOwner
                        ? const Icon(Icons.psychology, color: AppColors.ink)
                        : isTech
                        ? const Icon(
                            Icons.home_repair_service,
                            color: AppColors.ink,
                          )
                        : Badge(
                            isLabelVisible: farmerInboxCount > 0,
                            label: Text(
                              farmerInboxCount > 99
                                  ? '99+'
                                  : '$farmerInboxCount',
                            ),
                            child: const Icon(
                              Icons.assignment,
                              color: AppColors.ink,
                            ),
                          ),
                    label: isOwner
                        ? 'Trợ Lý AI'
                        : (isTech ? 'Công Việc' : 'Tác Vụ'),
                  ),
                  const NavigationDestination(
                    icon: Icon(Icons.person_outline),
                    selectedIcon: Icon(Icons.person, color: Color(0xFF0B5E56)),
                    label: 'Hồ Sơ',
                  ),
                ],
        ),
      ),
    );
  }
}
