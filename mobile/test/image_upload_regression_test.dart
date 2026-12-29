// Hồi quy cho phần gửi ảnh: hộp thoại nộp kết quả, yêu cầu hỗ trợ, ảnh đại diện và khôi phục ảnh trên Android.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show PlatformException;
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
// ignore: depend_on_referenced_packages
import 'package:image_picker_platform_interface/image_picker_platform_interface.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:smartfarm_mobile/core/models/models.dart';
import 'package:smartfarm_mobile/core/providers/farm_provider.dart';
import 'package:smartfarm_mobile/core/services/api_service.dart';
import 'package:smartfarm_mobile/core/services/offline_task_draft_service.dart';
import 'package:smartfarm_mobile/core/services/pending_photo_store.dart';
import 'package:smartfarm_mobile/core/services/recoverable_photo_picker.dart';
import 'package:smartfarm_mobile/core/utils/description_photos.dart';
import 'package:smartfarm_mobile/core/utils/user_error.dart';
import 'package:smartfarm_mobile/core/widgets/photo_strip.dart';
import 'package:smartfarm_mobile/features/profile/profile_screen.dart';
import 'package:smartfarm_mobile/features/support/support_requests_screen.dart';
import 'package:smartfarm_mobile/features/tasks/widgets/task_result_dialog.dart';

const _photoUrl = 'https://res.cloudinary.com/demo/image/upload/p.jpg';

class _FakePicker extends ImagePickerPlatform {
  XFile? lost;
  int lostCalls = 0;
  String? markerDuringPick;

  XFile get _photo =>
      XFile.fromData(Uint8List.fromList([1, 2, 3]), path: 'proof.jpg');

  @override
  Future<XFile?> getImageFromSource({
    required ImageSource source,
    ImagePickerOptions options = const ImagePickerOptions(),
  }) async {
    markerDuringPick = (await SharedPreferences.getInstance()).getString(
      RecoverablePhotoPicker.prefsKey,
    );
    return _photo;
  }

  @override
  Future<LostDataResponse> getLostData() async {
    lostCalls++;
    final file = lost;
    lost = null;
    return file == null
        ? LostDataResponse.empty()
        : LostDataResponse(file: file, type: RetrieveType.image);
  }
}

final _calls = <http.Request>[];
Completer<http.Response>? _pendingUpload;
bool _serverKeepsAvatar = true;
bool _offline = false;
bool _acceptTaskUpdate = false;

http.Response _json(Object body, [int code = 200]) => http.Response.bytes(
  utf8.encode(jsonEncode(body)),
  code,
  headers: {'content-type': 'application/json; charset=utf-8'},
);

http.Response _uploaded() => _json({'secureUrl': _photoUrl});

Iterable<http.Request> get _uploads =>
    _calls.where((r) => r.url.path.endsWith('/media/upload'));

final _task = TaskModel(
  taskId: 't1',
  title: 'Kiểm tra vòi phun',
  zoneName: 'Khu A',
  priority: 'Cao',
  dueDate: '30/11/2026',
  status: 'InProgress',
  assignments: const [],
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late _FakePicker picker;
  late FarmProvider provider;
  late Directory storage;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
    _calls.clear();
    _pendingUpload = null;
    _serverKeepsAvatar = true;
    _offline = false;
    _acceptTaskUpdate = false;
    storage = Directory.systemTemp.createTempSync('sf_pending_');
    PendingPhotoStore.rootDirectory = () async => storage;
    ImagePickerPlatform.instance = picker = _FakePicker();
    var me = <String, dynamic>{
      'userId': 'u1',
      'fullName': 'Nguyễn Văn Nông',
      'phone': '0900000000',
      'avatarUrl': null,
    };
    ApiService.setClientForTesting(
      MockClient((request) async {
        _calls.add(request);
        final path = request.url.path;
        if (path.endsWith('/media/upload')) {
          if (_offline) throw http.ClientException('Network is unreachable');
          return _pendingUpload?.future ?? Future.value(_uploaded());
        }
        if (path.endsWith('/users/me')) {
          if (request.method == 'PUT' && _serverKeepsAvatar) {
            me = {...me, ...jsonDecode(request.body) as Map<String, dynamic>};
          }
          return _json(me);
        }
        if (request.method == 'GET') return _json([]);
        if (_acceptTaskUpdate && path.endsWith('/tasks/t1')) {
          return _json({'id': 't1', 'title': 'Việc', 'status': 'InProgress'});
        }
        return _json({'detail': 'Máy chủ từ chối.'}, 400);
      }),
    );
  });

  tearDown(() {
    ApiService.resetClientForTesting();
    if (storage.existsSync()) storage.deleteSync(recursive: true);
  });

  List<File> storedPhotos() =>
      storage.listSync(recursive: true).whereType<File>().toList();

  /// FarmProvider có bộ đếm giờ định kỳ: phải huỷ trước khi bài test kết thúc.
  Future<void> finish(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 10));
    provider.dispose();
  }

  Future<void> openDialog(WidgetTester tester) async {
    provider = FarmProvider()..setSelectedFarmIdForTesting('f1');
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => showDialog<bool>(
                context: context,
                barrierDismissible: false,
                builder: (_) =>
                    TaskResultDialog(task: _task, provider: provider),
              ),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
  }

  /// Bắt đầu một lượt tải ảnh nhưng chưa cho máy chủ trả lời.
  Future<void> startSlowUpload(WidgetTester tester) async {
    _pendingUpload = Completer<http.Response>();
    await tester.tap(find.text('Chọn ảnh'));
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(_uploads, hasLength(1));
  }

  group('Hộp thoại nộp kết quả', () {
    testWidgets('đính kèm ảnh không làm vỡ bố cục', (tester) async {
      await openDialog(tester);
      await tester.tap(find.text('Chọn ảnh'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Chọn ảnh'));
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.byIcon(Icons.close_rounded), findsNWidgets(2));
      await finish(tester);
    });

    testWidgets('nút Back của máy lưu nháp cả mô tả và ảnh', (tester) async {
      await openDialog(tester);
      await tester.enterText(find.byType(TextField), 'Đã làm xong');
      await tester.tap(find.text('Chọn ảnh'));
      await tester.pumpAndSettle();
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();

      expect(find.byType(TaskResultDialog), findsNothing);
      final draft = await OfflineTaskDraftService.getDraft('t1');
      expect(draft!.result, 'Đã làm xong');
      expect(draft.imageUrls, [_photoUrl]);
      await finish(tester);
    });

    testWidgets('thoát khi ảnh đang tải: hỏi trước, chọn chờ thì giữ ảnh', (
      tester,
    ) async {
      await openDialog(tester);
      await startSlowUpload(tester);
      await tester.tap(find.text('Quay lại'));
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('Ảnh đang tải lên'), findsOneWidget);

      await tester.tap(find.text('Chờ tải xong'));
      await tester.pump(const Duration(milliseconds: 400));
      _pendingUpload!.complete(_uploaded());
      await tester.pumpAndSettle();

      expect(find.byType(TaskResultDialog), findsOneWidget);
      expect(find.byIcon(Icons.close_rounded), findsOneWidget);
      await finish(tester);
    });

    testWidgets('thoát khi ảnh đang tải: chọn vẫn thoát thì lưu mô tả', (
      tester,
    ) async {
      await openDialog(tester);
      await tester.enterText(find.byType(TextField), 'Mô tả dở');
      await startSlowUpload(tester);
      await tester.binding.handlePopRoute();
      await tester.pump(const Duration(milliseconds: 400));
      await tester.tap(find.text('Vẫn thoát'));
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump(const Duration(milliseconds: 400));
      _pendingUpload!.complete(_uploaded());
      await tester.pumpAndSettle();

      expect(find.byType(TaskResultDialog), findsNothing);
      expect(
        (await OfflineTaskDraftService.getDraft('t1'))!.result,
        'Mô tả dở',
      );
      await finish(tester);
    });

    testWidgets('xoá hết ảnh rồi quay lại thì bản nháp cũ bị xoá', (
      tester,
    ) async {
      await OfflineTaskDraftService.saveDraft(
        taskId: 't1',
        result: '',
        imageUrls: [_photoUrl],
      );
      await openDialog(tester);
      await tester.tap(find.byIcon(Icons.close_rounded));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Quay lại'));
      await tester.pumpAndSettle();

      expect(await OfflineTaskDraftService.getDraft('t1'), isNull);
      await finish(tester);
    });
  });

  group('Khôi phục ảnh khi Android đóng app', () {
    testWidgets('lưu mô tả và đánh dấu công việc trước khi mở thư viện', (
      tester,
    ) async {
      await openDialog(tester);
      await tester.enterText(find.byType(TextField), 'Trước khi chụp');
      await tester.tap(find.text('Chọn ảnh'));
      await tester.pumpAndSettle();

      expect(picker.markerDuringPick, 'task:t1');
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString(RecoverablePhotoPicker.prefsKey), isNull);
      expect(
        (await OfflineTaskDraftService.getDraft('t1'))!.result,
        'Trước khi chụp',
      );
      await finish(tester);
    });

    testWidgets('mở lại đúng công việc thì ảnh bị gián đoạn được tải lên', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues({
        RecoverablePhotoPicker.prefsKey: 'task:t1',
      });
      picker.lost = XFile.fromData(Uint8List.fromList([9]), path: 'lost.jpg');
      await openDialog(tester);

      expect(_uploads, hasLength(1));
      expect(find.byIcon(Icons.close_rounded), findsOneWidget);
      await finish(tester);
    });

    testWidgets('ảnh của công việc khác không bị gắn nhầm', (tester) async {
      SharedPreferences.setMockInitialValues({
        RecoverablePhotoPicker.prefsKey: 'task:other',
      });
      picker.lost = XFile.fromData(Uint8List.fromList([9]), path: 'lost.jpg');
      await openDialog(tester);

      expect(picker.lostCalls, 0);
      expect(_uploads, isEmpty);
      await finish(tester);
    });
  });

  group('Yêu cầu hỗ trợ', () {
    Future<void> openCreate(WidgetTester tester) async {
      tester.view.physicalSize = const Size(600, 2000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      provider = FarmProvider()..switchRole('OWNER');
      final zone = ZoneModel.fromJson(
        {'zoneId': 'z1', 'name': 'Nhà màng 1', 'areaM2': 100},
        farmId: 'f1',
        fieldId: 'fl1',
        farmName: 'Trang trại A',
      );
      await tester.pumpWidget(
        ChangeNotifierProvider.value(
          value: provider,
          child: MaterialApp(home: SupportRequestsScreen(zone: zone)),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Tạo yêu cầu'));
      await tester.pumpAndSettle();
    }

    testWidgets('khoá nút Gửi khi ảnh đang tải; gửi xong có link ảnh', (
      tester,
    ) async {
      await openCreate(tester);
      await startSlowUpload(tester);
      final sending = find.widgetWithText(FilledButton, 'Đang tải ảnh...');
      expect(tester.widget<FilledButton>(sending).onPressed, isNull);

      // Chạm ra ngoài lúc đang tải không đóng form.
      await tester.tapAt(const Offset(5, 5));
      await tester.pump(const Duration(milliseconds: 400));
      expect(sending, findsOneWidget);

      _pendingUpload!.complete(_uploaded());
      await tester.pumpAndSettle();
      await tester.tap(find.text('Gửi'));
      await tester.pumpAndSettle();

      final submit = _calls.singleWhere(
        (r) => r.method == 'POST' && r.url.path.endsWith('/service-requests'),
      );
      expect(submit.body, contains(_photoUrl));
      await finish(tester);
    });

    testWidgets('ảnh bị gián đoạn được gắn lại khi mở lại form', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues({
        RecoverablePhotoPicker.prefsKey: 'support:z1',
      });
      picker.lost = XFile.fromData(Uint8List.fromList([9]), path: 'lost.jpg');
      await openCreate(tester);

      expect(_uploads, hasLength(1));
      expect(find.byType(PhotoStrip), findsOneWidget);
      await finish(tester);
    });
  });

  group('Ảnh đại diện', () {
    Future<void> openProfile(WidgetTester tester) async {
      tester.view.physicalSize = const Size(600, 2000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      provider = FarmProvider()..switchRole('FARMER');
      await tester.pumpWidget(
        ChangeNotifierProvider.value(
          value: provider,
          child: const MaterialApp(home: ProfileScreen()),
        ),
      );
      await tester.pumpAndSettle();
    }

    Future<void> chooseFromGallery(WidgetTester tester) async {
      await tester.tap(find.byTooltip('Chạm để đổi ảnh đại diện'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Chọn từ thư viện'));
      await tester.pumpAndSettle();
    }

    testWidgets(
      'tải lên xong được lưu vào hồ sơ, giữ họ tên và số điện thoại',
      (tester) async {
        await openProfile(tester);
        await chooseFromGallery(tester);

        final put = _calls.singleWhere((r) => r.method == 'PUT');
        expect(jsonDecode(put.body), {
          'fullName': 'Nguyễn Văn Nông',
          'phone': '0900000000',
          'avatarUrl': _photoUrl,
        });
        expect(provider.me?['avatarUrl'], _photoUrl);
        expect(find.text('Đã cập nhật ảnh đại diện.'), findsOneWidget);
        await finish(tester);
      },
    );

    testWidgets('máy chủ không lưu ảnh thì không báo thành công', (
      tester,
    ) async {
      _serverKeepsAvatar = false;
      await openProfile(tester);
      await chooseFromGallery(tester);

      expect(find.text('Đã cập nhật ảnh đại diện.'), findsNothing);
      expect(find.textContaining('chưa lưu được vào hồ sơ'), findsOneWidget);
      await finish(tester);
    });

    testWidgets('ảnh bị gián đoạn được lưu khi mở lại Hồ sơ', (tester) async {
      SharedPreferences.setMockInitialValues({
        RecoverablePhotoPicker.prefsKey: 'avatar',
      });
      picker.lost = XFile.fromData(Uint8List.fromList([9]), path: 'lost.jpg');
      await openProfile(tester);

      expect(provider.me?['avatarUrl'], _photoUrl);
      await finish(tester);
    });
  });

  group('Mất mạng khi gửi ảnh', () {
    Future<void> pickWhileOffline(WidgetTester tester) async {
      _offline = true;
      await tester.tap(find.text('Chọn ảnh'));
      await tester.pumpAndSettle();
    }

    Iterable<http.Request> completions() => _calls.where(
      (r) => r.method == 'PUT' && r.url.path.endsWith('/tasks/t1'),
    );

    testWidgets('ảnh được giữ trên máy và còn nguyên khi mở lại', (
      tester,
    ) async {
      await openDialog(tester);
      await pickWhileOffline(tester);
      expect(find.text('1 ảnh chưa tải lên'), findsOneWidget);
      expect(storedPhotos(), hasLength(1));
      expect(
        (await OfflineTaskDraftService.getDraft('t1'))!.pendingPhotos,
        hasLength(1),
      );

      await tester.tap(find.text('Quay lại'));
      await tester.pumpAndSettle();
      await finish(tester);
      await openDialog(tester);

      expect(find.text('1 ảnh chưa tải lên'), findsOneWidget);
      expect(find.byIcon(Icons.cloud_off_rounded), findsOneWidget);
      await finish(tester);
    });

    testWidgets(
      'thử tải lại khi có mạng thì ảnh được đính kèm, tệp tạm bị xoá',
      (tester) async {
        await openDialog(tester);
        await pickWhileOffline(tester);
        _offline = false;
        await tester.ensureVisible(find.text('Thử tải lại'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Thử tải lại'));
        await tester.pumpAndSettle();

        expect(find.text('1 ảnh chưa tải lên'), findsNothing);
        expect(storedPhotos(), isEmpty);
        final draft = await OfflineTaskDraftService.getDraft('t1');
        expect(draft!.imageUrls, [_photoUrl]);
        expect(draft.pendingPhotos, isEmpty);
        await finish(tester);
      },
    );

    testWidgets('không nộp thiếu ảnh; có mạng lại thì nộp kèm ảnh', (
      tester,
    ) async {
      _acceptTaskUpdate = true;
      await openDialog(tester);
      await tester.enterText(find.byType(TextField), 'Xong việc');
      await pickWhileOffline(tester);
      await tester.tap(find.text('Nộp kết quả'));
      await tester.pumpAndSettle();

      expect(completions(), isEmpty);
      expect(
        find.textContaining('Còn 1 ảnh chưa tải lên được'),
        findsOneWidget,
      );

      _offline = false;
      await tester.tap(find.text('Nộp kết quả'));
      await tester.pumpAndSettle();

      expect(jsonDecode(completions().single.body)['imageUrls'], [_photoUrl]);
      expect(find.byType(TaskResultDialog), findsNothing);
      expect(await OfflineTaskDraftService.getDraft('t1'), isNull);
      expect(storedPhotos(), isEmpty);
      await finish(tester);
    });

    testWidgets('gỡ ảnh đang chờ thì xoá luôn tệp', (tester) async {
      await openDialog(tester);
      await pickWhileOffline(tester);
      await tester.tap(find.byIcon(Icons.close_rounded));
      await tester.pumpAndSettle();

      expect(storedPhotos(), isEmpty);
      expect(await OfflineTaskDraftService.getDraft('t1'), isNull);
      await finish(tester);
    });

    test('đăng xuất xoá cả ảnh đang chờ', () async {
      final id = await PendingPhotoStore.save(
        'anh thuc dia.jpg',
        Uint8List.fromList([1]),
      );
      expect(PendingPhotoStore.fileNameOf(id), 'anh_thuc_dia.jpg');
      expect(await PendingPhotoStore.read(id), [1]);

      await ApiService.clearUserLocalData();
      await pumpEventQueue();

      expect(await PendingPhotoStore.read(id), isNull);
    });

    testWidgets('đủ 10 ảnh thì không thêm được nữa', (tester) async {
      await OfflineTaskDraftService.saveDraft(
        taskId: 't1',
        result: '',
        imageUrls: List.filled(kMaxTaskPhotos, _photoUrl),
      );
      await openDialog(tester);

      final pick = find.widgetWithText(OutlinedButton, 'Chọn ảnh');
      expect(tester.widget<OutlinedButton>(pick).onPressed, isNull);
      expect(find.text('Đã đủ 10 ảnh.'), findsOneWidget);
      await finish(tester);
    });
  });

  group('Form yêu cầu hỗ trợ khi chưa gửi được', () {
    Future<void> openCreate(WidgetTester tester) async {
      await tester.tap(find.byTooltip('Tạo yêu cầu'));
      await tester.pumpAndSettle();
    }

    Future<void> openScreen(WidgetTester tester) async {
      tester.view.physicalSize = const Size(600, 2000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      provider = FarmProvider()..switchRole('OWNER');
      final zone = ZoneModel.fromJson(
        {'zoneId': 'z1', 'name': 'Nhà màng 1', 'areaM2': 100},
        farmId: 'f1',
        fieldId: 'fl1',
        farmName: 'Trang trại A',
      );
      await tester.pumpWidget(
        ChangeNotifierProvider.value(
          value: provider,
          child: MaterialApp(home: SupportRequestsScreen(zone: zone)),
        ),
      );
      await tester.pumpAndSettle();
      await openCreate(tester);
    }

    Finder descriptionField() =>
        find.widgetWithText(TextField, 'Mô tả chi tiết *');

    FilledButton sendButton(WidgetTester tester) =>
        tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'Gửi'));

    testWidgets('ảnh lỗi: chặn gửi đến khi thử lại thành công', (tester) async {
      await openScreen(tester);
      _offline = true;
      await tester.tap(find.text('Chọn ảnh'));
      await tester.pumpAndSettle();
      expect(sendButton(tester).onPressed, isNull);
      expect(find.textContaining('Tải ảnh thất bại'), findsOneWidget);

      _offline = false;
      await tester.tap(find.text('Thử tải lại'));
      await tester.pumpAndSettle();

      expect(sendButton(tester).onPressed, isNotNull);
      expect(find.textContaining('chưa tải lên'), findsNothing);
      await finish(tester);
    });

    testWidgets('quá giới hạn ký tự thì chặn gửi và nói rõ', (tester) async {
      await openScreen(tester);
      await tester.enterText(descriptionField(), 'a' * 2000);
      await tester.pump();

      expect(sendButton(tester).onPressed, isNull);
      expect(find.textContaining('/2000 ký tự'), findsOneWidget);
      await finish(tester);
    });

    testWidgets('máy chủ từ chối: mở lại vẫn còn nội dung và ảnh', (
      tester,
    ) async {
      await openScreen(tester);
      await tester.enterText(descriptionField(), 'Cảm biến ẩm đất hỏng');
      await tester.tap(find.text('Chọn ảnh'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Gửi'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Tạo yêu cầu thất bại'), findsOneWidget);

      await openCreate(tester);

      expect(find.text('Cảm biến ẩm đất hỏng'), findsOneWidget);
      expect(find.byType(PhotoStrip), findsOneWidget);
      await finish(tester);
    });

    testWidgets('chạm ra ngoài thì giữ nội dung, bấm Huỷ thì bỏ', (
      tester,
    ) async {
      await openScreen(tester);
      await tester.enterText(descriptionField(), 'Đang viết dở');
      await tester.tapAt(const Offset(5, 5));
      await tester.pumpAndSettle();
      await openCreate(tester);
      expect(find.text('Đang viết dở'), findsOneWidget);

      await tester.tap(find.text('Huỷ'));
      await tester.pumpAndSettle();
      await openCreate(tester);
      expect(find.text('Đang viết dở'), findsNothing);
      await finish(tester);
    });
  });

  group('Hiển thị ảnh và thông báo lỗi', () {
    test('tách link ảnh khỏi mô tả, giữ nguyên địa chỉ lạ', () {
      final description = composeWithPhotos('Tiêu đề\n\nVòi bị vỡ', [
        _photoUrl,
        _photoUrl,
      ]);
      final parts = splitPhotos(description);
      expect(parts.text, 'Tiêu đề\n\nVòi bị vỡ');
      expect(parts.photos, [_photoUrl, _photoUrl]);
      expect(descriptionSummary(description), endsWith('(2 ảnh đính kèm)'));

      const foreign = 'Ảnh hiện trường: https://tracker.example.com/a.jpg';
      expect(splitPhotos(foreign).photos, isEmpty);
      expect(splitPhotos(foreign).text, foreign);
    });

    testWidgets('mô tả hiện ảnh thu nhỏ, chỉ giới hạn một chiều khi giải mã', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: DescriptionWithPhotos(
              composeWithPhotos('Vòi bị vỡ', [_photoUrl]),
            ),
          ),
        ),
      );

      expect(find.text('Vòi bị vỡ'), findsOneWidget);
      expect(find.textContaining('res.cloudinary.com'), findsNothing);
      final image = tester.widget<Image>(find.byType(Image)).image;
      expect((image as ResizeImage).height, isNull);
    });

    test('từ chối quyền camera/ảnh có hướng dẫn tiếng Việt', () {
      for (final code in ['camera_access_denied', 'photo_access_denied']) {
        final message = userFacingError(PlatformException(code: code));
        expect(message, contains('Cài đặt của máy'));
        expect(message, isNot(contains('PlatformException')));
      }
    });
  });
}
