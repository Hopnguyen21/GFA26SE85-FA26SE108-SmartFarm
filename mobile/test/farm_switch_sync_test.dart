import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:smartfarm_mobile/core/providers/farm_provider.dart';
import 'package:smartfarm_mobile/core/services/api_service.dart';

/// Đổi trang trại khi lượt đồng bộ trước chưa xong: dữ liệu trang trại cũ không được hiện dưới trang trại mới.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  http.Response json(Object body, [int status = 200]) => http.Response(
    jsonEncode(body),
    status,
    headers: {'content-type': 'application/json; charset=utf-8'},
  );

  // Đường dẫn bị giữ lại cho tới khi test cho trả lời.
  late Map<String, Completer<void>> held;
  late Set<String> failing;
  late List<String> calls;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    held = {};
    failing = {};
    calls = [];
    ApiService.setClientForTesting(
      MockClient((r) async {
        final path = r.url.path;
        calls.add(path);
        await held[path]?.future;
        if (failing.contains(path)) return json({'detail': 'lỗi'}, 500);
        if (path == '/api/v1/users/me') return json({'userId': 'u1'});
        if (path == '/api/v1/farms') {
          return json([
            {'farmId': 'farm-a', 'name': 'Trại A'},
            {'farmId': 'farm-b', 'name': 'Trại B'},
          ]);
        }
        for (final farm in ['a', 'b']) {
          if (path == '/api/v1/farms/farm-$farm/fields') {
            return json([
              {'fieldId': 'field-$farm', 'name': 'Lô $farm'},
            ]);
          }
          if (path == '/api/v1/fields/field-$farm/zones') {
            return json([
              {'zoneId': 'zone-$farm', 'name': 'Zone $farm'},
            ]);
          }
        }
        if (path.endsWith('/weather')) return json({}, 404);
        return json([]);
      }),
    );
    ApiService.setTokens(
      accessToken: 'token',
      refreshToken: 'refresh',
      email: 'owner@smartfarm.demo',
      role: 'FarmOwner',
    );
  });

  Future<void> pause() =>
      Future<void>.delayed(const Duration(milliseconds: 50));

  List<String> shownZones(FarmProvider p) => [
    for (final z in p.zones) z.zoneId,
  ];

  const zonesA = '/api/v1/fields/field-a/zones';
  const fieldsB = '/api/v1/farms/farm-b/fields';

  test('đổi trang trại ngay khi đang tải: trang trại mới được tải', () async {
    held[zonesA] = Completer<void>();
    final p = FarmProvider();
    final first = p.fetchFromApi();
    await pause();

    p.selectFarm('farm-b');
    await pause();
    expect(shownZones(p), ['zone-b']);

    // Lượt của trang trại A về muộn: không ghi đè.
    held[zonesA]!.complete();
    await first;
    await pause();
    expect(p.selectedFarmId, 'farm-b');
    expect(shownZones(p), ['zone-b']);
    expect(p.currentZone.farmName, 'Trại B');
    expect(p.fieldsForCurrentFarm.map((f) => f.fieldId), ['field-b']);
    expect(p.isLoadingApi, isFalse);
    p.dispose();
  });

  test('nơi đang chờ lượt cũ được chờ tới khi lượt mới xong', () async {
    held[zonesA] = Completer<void>();
    held[fieldsB] = Completer<void>();
    final p = FarmProvider();
    final first = p.fetchFromApi();
    var done = false;
    unawaited(first.then((_) => done = true));
    await pause();

    p.selectFarm('farm-b');
    held[zonesA]!.complete();
    await pause();
    expect(done, isFalse);
    expect(shownZones(p), isEmpty);
    expect(p.isLoadingApi, isTrue);

    held[fieldsB]!.complete();
    await first;
    expect(shownZones(p), ['zone-b']);
    expect(p.isLoadingApi, isFalse);
    p.dispose();
  });

  test(
    'tải Thửa đất trang trại mới lỗi: không lấy Zone trang trại cũ',
    () async {
      final p = FarmProvider();
      await p.fetchFromApi();
      expect(shownZones(p), ['zone-a']);

      failing.add(fieldsB);
      calls.clear();
      p.selectFarm('farm-b');
      await pause();

      expect(shownZones(p), isEmpty);
      expect(calls, isNot(contains(zonesA)));
      expect(p.structureError, isNotNull);
      p.dispose();
    },
  );

  test('đăng xuất khi đang tải: kết quả phiên cũ không được ghi lại', () async {
    held[zonesA] = Completer<void>();
    final p = FarmProvider();
    final first = p.fetchFromApi();
    await pause();

    p.resetState();
    held[zonesA]!.complete();
    await first;
    await pause();

    expect(p.selectedFarmId, isEmpty);
    expect(p.zones, isEmpty);
    expect(p.isLoadingApi, isFalse);
    p.dispose();
  });

  test(
    'hai lần gọi sát nhau cùng trang trại vẫn dùng chung một lượt',
    () async {
      final p = FarmProvider();
      await Future.wait([p.fetchFromApi(), p.fetchFromApi()]);

      expect(calls.where((c) => c == '/api/v1/farms'), hasLength(1));
      expect(shownZones(p), ['zone-a']);
      p.dispose();
    },
  );
}
