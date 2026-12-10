// Chủ trang trại xem kết quả công việc: mở từ thông báo, danh sách tự làm mới, ảnh thu nhỏ không méo.
import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:smartfarm_mobile/core/providers/farm_provider.dart';
import 'package:smartfarm_mobile/core/services/api_service.dart';
import 'package:smartfarm_mobile/features/tasks/alerts_tasks_screen.dart';
import 'package:smartfarm_mobile/features/tasks/notification_navigation.dart';
import 'package:smartfarm_mobile/features/tasks/task_detail_screen.dart';
import 'package:smartfarm_mobile/features/tasks/widgets/task_auto_refresh.dart';

const _photo = 'https://res.cloudinary.com/demo/image/upload/v1/tasks/a.jpg';

Map<String, dynamic> _taskJson({
  String status = 'CompletedPendingReview',
  List<String> images = const [_photo],
}) => {
  'id': 't1',
  'title': 'Kiểm tra vòi phun',
  'status': status,
  'createdAtUtc': '2026-11-29T01:00:00Z',
  'assignments': [
    {
      'farmerId': 'u2',
      'farmerName': 'Nguyễn Văn Nông',
      'status': status,
      'progressPercent': status == 'InProgress' ? 40 : 100,
      if (status != 'InProgress') 'result': 'Đã thay 2 vòi phun',
      if (images.isNotEmpty) 'imageUrls': images,
    },
  ],
};

/// Công việc theo từng trang trại trên "máy chủ".
final _server = <String, List<Map<String, dynamic>>>{};
final _calls = <http.Request>[];
Completer<void>? _holdTasks;
bool _tasksFail = false;

final _inbox = <Map<String, dynamic>>[];
Completer<void>? _holdNotifications;

Map<String, dynamic> _notificationJson(String id, String title) => {
  'notificationId': id,
  'type': 'Task',
  'title': title,
  'message': 'Đang chờ bạn duyệt.',
  'targetUrl': '/owner/tasks?taskId=t1',
  'createdAtUtc': '2026-11-29T01:00:00Z',
};

Iterable<http.Request> _notificationReads() => _calls.where(
  (r) => r.method == 'GET' && r.url.path == '/api/v1/notifications',
);

http.Response _json(Object body, [int code = 200]) => http.Response.bytes(
  utf8.encode(jsonEncode(body)),
  code,
  headers: {'content-type': 'application/json; charset=utf-8'},
);

Iterable<http.Request> _taskReads([String farm = 'f1']) => _calls.where(
  (r) => r.method == 'GET' && r.url.path == '/api/v1/farms/$farm/tasks',
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late FarmProvider provider;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
    _server
      ..clear()
      ..addAll({
        'f1': [_taskJson()],
        'f2': [],
      });
    _calls.clear();
    _holdTasks = null;
    _tasksFail = false;
    _holdNotifications = null;
    _inbox
      ..clear()
      ..add(_notificationJson('n1', 'Farmer nộp kết quả'));
    ApiService.setTokens(accessToken: 'test-token', role: 'FarmOwner');
    ApiService.setClientForTesting(
      MockClient((request) async {
        _calls.add(request);
        final path = request.url.path;
        if (path == '/api/v1/farms') {
          return _json([
            {'farmId': 'f1', 'name': 'Trang trại A'},
            {'farmId': 'f2', 'name': 'Trang trại B'},
          ]);
        }
        if (path == '/api/v1/notifications') {
          final snapshot = List.of(_inbox);
          await _holdNotifications?.future;
          return _json(snapshot);
        }
        if (path.startsWith('/api/v1/notifications/') &&
            request.method == 'DELETE') {
          _inbox.removeWhere((n) => path.endsWith('/${n['notificationId']}'));
          return http.Response('', 204);
        }
        final tasks = RegExp(
          r'^/api/v1/farms/(\w+)/tasks(/t1)?$',
        ).firstMatch(path);
        if (tasks != null) {
          final farm = tasks.group(1)!;
          if (request.method == 'PUT') {
            _server[farm] = [_taskJson(status: 'Approved')];
            return _json(_server[farm]!.single);
          }
          if (_tasksFail) return _json({'detail': 'Máy chủ bận.'}, 500);
          final snapshot = List.of(_server[farm] ?? const []);
          await _holdTasks?.future;
          return _json(snapshot);
        }
        if (request.method == 'GET' &&
            (path.endsWith('s') || path.contains('/zones'))) {
          return _json([]);
        }
        return _json({'detail': 'Không có trong bài test.'}, 404);
      }),
    );
  });

  tearDown(() {
    ApiService.setTokens();
    ApiService.resetClientForTesting();
  });

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 15; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  Future<void> pump(WidgetTester tester, Widget home) async {
    tester.view.physicalSize = const Size(420, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    provider = FarmProvider()..switchRole('OWNER');
    await tester.pumpWidget(
      ChangeNotifierProvider.value(
        value: provider,
        child: MaterialApp(home: home),
      ),
    );
    await settle(tester);
  }

  Future<void> finish(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 20));
    provider.dispose();
  }

  group('Mở từ thông báo', () {
    test('thông báo công việc dành cho Owner và Farmer, đọc được mã', () {
      for (final role in ['OWNER', 'FARMER']) {
        expect(
          notificationDestination(type: 'Task', referenceId: 'x', role: role),
          NotificationDestination.task,
        );
      }
      expect(
        notificationDestination(
          type: 'Task',
          referenceId: 'x',
          role: 'TECHNICIAN',
        ),
        NotificationDestination.none,
      );
      expect(taskIdFromTargetUrl('/owner/tasks?taskId=abc-1'), 'abc-1');
      expect(taskIdFromTargetUrl('/farmer/tasks'), isNull);
      expect(taskIdFromTargetUrl(null), isNull);
    });

    testWidgets('chạm "Farmer nộp kết quả" mở công việc có ảnh', (
      tester,
    ) async {
      await pump(tester, const AlertsTasksScreen());
      await tester.tap(find.text('Farmer nộp kết quả'));
      await settle(tester);

      expect(find.byType(TaskDetailScreen), findsOneWidget);
      expect(find.text('Kết quả: Đã thay 2 vòi phun'), findsOneWidget);
      expect(find.text('Ảnh minh chứng (1 ảnh):'), findsOneWidget);
      expect(find.text('Duyệt kết quả'), findsOneWidget);
      await finish(tester);
    });

    testWidgets('công việc ở trang trại khác: chuyển sang đó rồi duyệt được', (
      tester,
    ) async {
      _server
        ..['f1'] = []
        ..['f2'] = [_taskJson()];
      await pump(tester, const TaskDetailScreen(taskId: 't1'));

      expect(provider.selectedFarmId, 'f2');
      expect(find.textContaining('trang trại "Trang trại B"'), findsOneWidget);
      expect(find.text('Kết quả: Đã thay 2 vòi phun'), findsOneWidget);

      await tester.tap(find.text('Duyệt kết quả'));
      await settle(tester);

      final approval = _calls.singleWhere((r) => r.method == 'PUT');
      expect(approval.url.path, '/api/v1/farms/f2/tasks/t1');
      expect(find.text('Duyệt kết quả'), findsNothing);
      await finish(tester);
    });

    testWidgets('không còn công việc: nói rõ và cho thử lại', (tester) async {
      _server['f1'] = [];
      await pump(tester, const TaskDetailScreen(taskId: 't1'));
      expect(find.textContaining('Không tìm thấy công việc'), findsOneWidget);
      expect(provider.selectedFarmId, 'f1');

      _server['f1'] = [_taskJson()];
      await tester.tap(find.text('Thử lại'));
      await settle(tester);

      expect(find.text('Kết quả: Đã thay 2 vòi phun'), findsOneWidget);
      await finish(tester);
    });

    testWidgets('lỗi máy chủ: hiện lý do, không nói là công việc đã mất', (
      tester,
    ) async {
      _tasksFail = true;
      await pump(tester, const TaskDetailScreen(taskId: 't1'));

      expect(find.textContaining('Không tải được công việc'), findsOneWidget);
      expect(find.textContaining('Không tìm thấy công việc'), findsNothing);
      await finish(tester);
    });
  });

  group('Danh sách tự làm mới', () {
    setUp(() => _server['f1'] = [_taskJson(status: 'InProgress', images: [])]);

    testWidgets('kết quả mới hiện ra sau chu kỳ mà không cần kéo', (
      tester,
    ) async {
      await pump(tester, const Scaffold(body: TasksTabView()));
      expect(find.text('Kết quả: Đã thay 2 vòi phun'), findsNothing);

      _server['f1'] = [_taskJson()];
      await tester.pump(TaskAutoRefresh.interval);
      await settle(tester);

      expect(find.text('Kết quả: Đã thay 2 vòi phun'), findsOneWidget);
      expect(find.text('Ảnh minh chứng (1 ảnh):'), findsOneWidget);
      await finish(tester);
    });

    testWidgets('tab đang ẩn không hỏi máy chủ; mở ra thì tải ngay', (
      tester,
    ) async {
      final index = ValueNotifier(1);
      await pump(
        tester,
        Scaffold(
          body: ValueListenableBuilder<int>(
            valueListenable: index,
            builder: (_, value, _) => IndexedStack(
              index: value,
              children: const [TasksTabView(), SizedBox()],
            ),
          ),
        ),
      );
      final before = _taskReads().length;
      await tester.pump(TaskAutoRefresh.interval);
      await settle(tester);
      expect(_taskReads().length, before);

      _server['f1'] = [_taskJson()];
      index.value = 0;
      await settle(tester);

      expect(_taskReads().length, before + 1);
      expect(find.text('Kết quả: Đã thay 2 vòi phun'), findsOneWidget);
      await finish(tester);
    });

    testWidgets('lần tải nền cũ không ghi đè thao tác vừa thực hiện', (
      tester,
    ) async {
      _server['f1'] = [_taskJson()];
      await pump(tester, const Scaffold(body: TasksTabView()));
      _holdTasks = Completer<void>();
      final slow = provider.refreshTasks();
      await tester.pump();

      await tester.tap(find.text('Duyệt kết quả'));
      await settle(tester);
      _holdTasks!.complete();
      await slow;
      await settle(tester);

      expect(provider.tasks.single.status, 'Approved');
      await finish(tester);
    });

    testWidgets('dữ liệu không đổi thì không dựng lại; lỗi thì giữ danh sách', (
      tester,
    ) async {
      _server['f1'] = [_taskJson()];
      await pump(tester, const Scaffold(body: TasksTabView()));
      var changes = 0;
      void count() => changes++;
      provider.addListener(count);

      expect(await provider.refreshTasks(), isNull);
      expect(changes, 0);

      _tasksFail = true;
      expect(await provider.refreshTasks(), isNotNull);
      expect(provider.tasks, hasLength(1));
      provider.removeListener(count);
      await finish(tester);
    });

    testWidgets('lần tải mới cập nhật liên kết Zone dù tên không đổi', (
      tester,
    ) async {
      _server['f1'] = [
        {..._taskJson(), 'zoneId': 'z-old', 'zoneName': 'Cùng tên'},
      ];
      await pump(tester, const Scaffold(body: TasksTabView()));
      expect(provider.tasks.single.zoneId, 'z-old');
      _server['f1'] = [
        {..._taskJson(), 'zoneId': 'z-new', 'zoneName': 'Cùng tên'},
      ];
      expect(await provider.refreshTasks(), isNull);
      expect(provider.tasks.single.zoneId, 'z-new');
      await finish(tester);
    });
  });

  testWidgets('ảnh thu nhỏ chỉ giới hạn một chiều khi giải mã', (tester) async {
    await pump(tester, const Scaffold(body: TasksTabView()));

    final images = tester.widgetList<Image>(find.byType(Image)).toList();
    expect(images, isNotEmpty);
    for (final image in images) {
      expect((image.image as ResizeImage).height, isNull);
    }
    await finish(tester);
  });

  group('Thông báo tự làm mới', () {
    const idle = Scaffold(body: Text('trang khác'));

    /// Đủ hai chu kỳ hỏi thông báo (mỗi 5 giây), trong hạn 10 giây của F-15.
    Future<void> oneCycle(WidgetTester tester) async {
      for (var i = 0; i < 2; i++) {
        await tester.pump(const Duration(seconds: 5));
      }
      await settle(tester);
    }

    testWidgets('Owner thấy thông báo mới trong 10 giây dù đang ở màn khác', (
      tester,
    ) async {
      await pump(tester, idle);
      expect(provider.unreadNotificationCount, 1);

      _inbox.add(_notificationJson('n2', 'Farmer báo không hoàn thành'));
      await oneCycle(tester);

      expect(provider.unreadNotificationCount, 2);
      await finish(tester);
    });

    testWidgets('Farmer cũng thấy thông báo mới theo chu kỳ', (tester) async {
      ApiService.setTokens(accessToken: 'test-token', role: 'Farmer');
      await pump(tester, idle);

      _inbox.add(_notificationJson('n2', 'Bạn được giao việc mới'));
      await oneCycle(tester);

      expect(provider.notifications, hasLength(2));
      await finish(tester);
    });

    testWidgets('quay lại ứng dụng thì lấy thông báo ngay', (tester) async {
      await pump(tester, idle);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await tester.pump();
      _inbox.add(_notificationJson('n2', 'Thông báo mới'));
      final before = _notificationReads().length;

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await settle(tester);

      expect(_notificationReads().length, before + 1);
      expect(provider.notifications, hasLength(2));
      await finish(tester);
    });

    testWidgets('mở tab Thông báo thì tải ngay, không chờ chu kỳ', (
      tester,
    ) async {
      await pump(tester, const AlertsTasksScreen(initialTab: 2));
      _inbox.add(_notificationJson('n2', 'Vừa gửi tới'));

      await tester.tap(find.text('Thông Báo'));
      await settle(tester);

      expect(find.text('Vừa gửi tới'), findsOneWidget);
      await finish(tester);
    });

    testWidgets('dữ liệu không đổi thì không dựng lại giao diện', (
      tester,
    ) async {
      await pump(tester, idle);
      var changes = 0;
      void count() => changes++;
      provider.addListener(count);

      await provider.fetchNotifications();
      expect(changes, 0);

      _inbox.add(_notificationJson('n2', 'Thông báo mới'));
      await provider.fetchNotifications();
      expect(changes, 1);
      provider.removeListener(count);
      await finish(tester);
    });

    testWidgets('lần tải cũ không làm thông báo đã xoá hiện lại', (
      tester,
    ) async {
      await pump(tester, idle);
      _holdNotifications = Completer<void>();
      final slow = provider.fetchNotifications();
      await tester.pump();

      await provider.deleteNotification('n1');
      _holdNotifications!.complete();
      await slow;
      await settle(tester);

      expect(provider.notifications, isEmpty);
      await finish(tester);
    });
  });
}
