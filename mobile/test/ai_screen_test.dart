import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:smartfarm_mobile/core/models/models.dart';
import 'package:smartfarm_mobile/core/providers/farm_provider.dart';
import 'package:smartfarm_mobile/core/services/api_service.dart';
import 'package:smartfarm_mobile/core/utils/ai_text.dart';
import 'package:smartfarm_mobile/features/ai/ai_screen.dart';

http.Response _json(Object body, [int code = 200]) => http.Response.bytes(
  utf8.encode(jsonEncode(body)),
  code,
  headers: {'content-type': 'application/json; charset=utf-8'},
);

const _guid = '3f2504e0-4f89-11d3-9a0c-0305e82c3301';

Map<String, dynamic> _rec({String status = 'Ready'}) => {
  'recommendationId': 'r1',
  'question': 'Có cần tưới không?',
  'summary': 'Nên tưới nhẹ',
  'details': 'Độ ẩm đất thấp, nên bật bơm (ActuatorId: $_guid) trong 5 phút.',
  'isActionable': true,
  'proposedAction': 'TurnOn',
  'proposedActuatorId': 'a1',
  'proposedDurationSeconds': 300,
  'confidence': 0.9,
  'status': status,
  'validUntilUtc': DateTime.now()
      .toUtc()
      .add(const Duration(minutes: 10))
      .toIso8601String(),
  'createdAtUtc': '2026-11-14T01:00:00Z',
  'limitations': ['Chỉ có một trạm đo'],
  'sources': [
    {
      'title': 'TCVN 11892-1',
      'standardCode': 'TCVN 11892-1:2017',
      'similarity': 0.82,
      'contentSnippet': 'Tưới đủ ẩm theo giai đoạn sinh trưởng.',
    },
  ],
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final posts = <Map<String, dynamic>>[];
  var history = <Map<String, dynamic>>[];
  var applyCode = 200;
  Map<String, dynamic>? applyProblem;
  var applyCommandStatus = 'Sent';
  var logStatus = 'Acknowledged';
  var askBody = <String, dynamic>{
    'recommendationId': 'r2',
    'summary': 'Trời nắng, giữ lịch tưới hiện tại.',
    'isActionable': false,
  };
  var askCode = 201;
  var askDelay = Duration.zero;
  var conversationDelay = Duration.zero;
  List<Map<String, dynamic>>? zoneDevices;
  var actuatorType = 'IrrigationPump';

  Future<http.Response> handler(http.Request r) async {
    final p = r.url.path;
    if (p == '/api/v1/zones/z1/ai/conversations') {
      return r.method == 'POST'
          ? _json({'id': 'new-chat'}, 201)
          : _json([
              {'id': 'saved-chat', 'title': 'Vụ cà chua'},
            ]);
    }
    if (p == '/api/v1/zones/z1/ai/conversations/saved-chat') {
      if (r.method == 'DELETE') {
        posts.add({'path': p, 'method': 'DELETE'});
        return http.Response('', 204);
      }
      if (conversationDelay > Duration.zero) {
        await Future<void>.delayed(conversationDelay);
      }
      return _json({
        'recommendations': [
          {
            'question': 'Câu hỏi thứ nhất',
            'summary': 'Phản hồi thứ nhất',
            'createdAtUtc': '2026-12-01T01:01:00Z',
          },
          {
            'question': 'Câu hỏi thứ hai',
            'summary': 'Phản hồi thứ hai',
            'createdAtUtc': '2026-12-01T01:00:00Z',
          },
        ],
      });
    }
    if (p == '/api/v1/zones/z1/ai/context') {
      return _json({
        'zoneName': 'Zone 1',
        'zoneDevices': ?zoneDevices,
        'actuators': [
          {'actuatorId': 'A1', 'actuatorType': actuatorType},
        ],
        'cropName': 'Cà chua',
        'growthStageName': 'Ra hoa',
        'seasonAgeDays': 12,
        'telemetry': [
          {
            'parameterCode': 'SoilMoisture',
            'value': 41.5,
            'unit': '%',
            'isFresh': true,
          },
          {
            'parameterCode': 'Ec',
            'value': 1.4,
            'unit': 'mS/cm',
            'isFresh': false,
          },
        ],
        'requirements': [
          {'parameterCode': 'SoilMoisture', 'minValue': 60, 'maxValue': 80},
        ],
        'weather': {
          'available': true,
          'rainProbabilityNext6HoursMaxPercent': 20,
        },
      });
    }
    if (p == '/api/v1/zones/z1/ai/history' && r.method == 'GET') {
      return _json(history);
    }
    if (p == '/api/v1/zones/z1/ai/ask') {
      posts.add({'path': p, ...jsonDecode(r.body) as Map<String, dynamic>});
      if (askDelay > Duration.zero) await Future<void>.delayed(askDelay);
      if (askCode != 201)
        return _json({'detail': 'AI tạm thời quá tải.'}, askCode);
      return _json(askBody, askCode);
    }
    if (p == '/api/v1/zones/z1/ai/apply-recommendation') {
      final b = jsonDecode(r.body) as Map<String, dynamic>;
      posts.add({'path': p, ...b});
      if (applyProblem != null) return _json(applyProblem!, applyCode);
      if (applyCode == 409) {
        return _json({'detail': 'Độ ẩm đất đang cao, không nên tưới.'}, 409);
      }
      if (b['decision'] == 'Rejected') return _json({'status': 'Rejected'});
      return _json({
        'command': {'commandId': 'c1', 'status': applyCommandStatus},
      }, 202);
    }
    if (p == '/api/v1/zones/z1/actuators/history') {
      return _json({
        'commands': [
          {'commandId': 'c1', 'status': logStatus},
        ],
      });
    }
    return http.Response('', 404);
  }

  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
    ApiService.setTokens(
      accessToken: 't',
      refreshToken: 'r',
      email: 'o@b.c',
      role: 'FarmOwner',
    );
    // Khởi tạo trạng thái đăng nhập của ApiService trong vùng MockClient như các test khác.
    await http.runWithClient(
      () => AiApi.getAiContext('z1'),
      () => MockClient(handler),
    );
  });

  setUp(() {
    posts.clear();
    history = [_rec()];
    applyCode = 200;
    applyProblem = null;
    applyCommandStatus = 'Sent';
    logStatus = 'Acknowledged';
    askCode = 201;
    askDelay = Duration.zero;
    conversationDelay = Duration.zero;
    zoneDevices = null;
    actuatorType = 'IrrigationPump';
  });

  FarmProvider provider() {
    final p = FarmProvider();
    p.switchRole('OWNER');
    p.setSelectedFarmIdForTesting('f1');
    p.setZonesForTesting([
      ZoneModel(
        zoneId: 'z1',
        farmId: 'f1',
        farmName: 'Trại A',
        name: 'Zone 1',
        currentCrop: 'Cà chua',
        currentStage: 'Ra hoa',
        areaM2: 100,
        currentSoilMoisture: 40,
        currentTemp: 25,
        currentHumidity: 60,
        currentLux: 0,
      ),
    ]);
    return p;
  }

  Future<void> run(
    WidgetTester t,
    Future<void> Function(FarmProvider p) body, {
    Size size = const Size(500, 2600),
  }) async {
    t.view.physicalSize = size;
    t.view.devicePixelRatio = 1.0;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    final p = provider();
    await http.runWithClient(() async {
      await t.pumpWidget(
        ChangeNotifierProvider<FarmProvider>.value(
          value: p,
          child: const MaterialApp(home: AiAssistantScreen()),
        ),
      );
      await t.pump();
      await t.pump(const Duration(milliseconds: 50));
      await body(p);
      // Gỡ widget để hủy Timer định kỳ/poll trước khi kết thúc test.
      await t.pumpWidget(const SizedBox());
      await t.pump(const Duration(seconds: 6));
    }, () => MockClient(handler));
    p.dispose();
  }

  test('cleanTechnicalIds bỏ GUID kỹ thuật khỏi câu trả lời', () {
    expect(
      cleanTechnicalIds('Bật bơm (ActuatorId: $_guid) trong 5 phút.'),
      'Bật bơm trong 5 phút.',
    );
    expect(cleanTechnicalIds(null), '');
  });

  test('localizeAiMissingData việt hóa danh sách dữ liệu thiếu của backend', () {
    expect(
      localizeAiMissingData(
        'Thiếu thông tin: active planting season, planting season crop matching the Zone crop, crop, growth profile, growth stage, fresh telemetry, weather.',
      ),
      'Thiếu thông tin: vụ trồng đang canh tác, vụ trồng đúng với cây của Zone, cây trồng, hồ sơ sinh trưởng, giai đoạn sinh trưởng, số đo cảm biến mới, dữ liệu thời tiết.',
    );
    // Các dòng "giới hạn" được nối bằng dấu chấm phẩy; tên lạ giữ nguyên.
    expect(
      localizeAiMissingData(
        'Thiếu hoặc chưa cập nhật: fresh telemetry; Thiếu hoặc chưa cập nhật: soil map',
      ),
      'Thiếu hoặc chưa cập nhật: số đo cảm biến mới; Thiếu hoặc chưa cập nhật: soil map',
    );
    // Ngoài hai cụm mở đầu đó thì không đụng vào nội dung.
    const other = 'Cây crop weather: fresh telemetry';
    expect(localizeAiMissingData(other), other);
  });

  testWidgets(
    'câu trả lời thiếu dữ liệu: hiện tiếng Việt, không lộ "fresh telemetry"',
    (t) async {
      history = [
        {
          'recommendationId': 'r3',
          'question': 'Có cần tưới nước hiện tại không?',
          'details':
              'Chưa có số đo cảm biến mới cho Zone này. Thiếu thông tin: fresh telemetry.',
          'isActionable': false,
          'status': 'InsufficientData',
        },
      ];
      await run(t, (p) async {
        expect(
          find.textContaining('Thiếu thông tin: số đo cảm biến mới.'),
          findsOneWidget,
        );
        expect(find.textContaining('fresh telemetry'), findsNothing);
      });
    },
  );

  test('parseAiMarkdownSpans tách chữ in đậm và code inline', () {
    const style = TextStyle(fontSize: 14, color: Colors.black);
    final spans = parseAiMarkdownSpans(
      'Theo chuẩn VietGAP, **độ ẩm đất** cần duy trì ở `60-80%`.',
      style,
    );
    expect(spans.length, 5);
    expect((spans[0] as TextSpan).text, 'Theo chuẩn VietGAP, ');
    expect((spans[1] as TextSpan).text, 'độ ẩm đất');
    expect((spans[1] as TextSpan).style?.fontWeight, FontWeight.bold);
    expect((spans[2] as TextSpan).text, ' cần duy trì ở ');
    expect((spans[3] as TextSpan).text, '60-80%');
    expect((spans[3] as TextSpan).style?.fontFamily, 'monospace');
    expect((spans[4] as TextSpan).text, '.');
  });

  testWidgets(
    'cửa sổ rộng 353 và rất thấp (633/565/480px như log web): không tràn',
    (t) async {
      for (final h in [633.0, 565.0, 480.0]) {
        await run(t, (p) async {
          expect(t.takeException(), isNull, reason: 'cao ${h}px');
        }, size: Size(353, h + 56));
      }
    },
  );

  testWidgets('cửa sổ thấp (621px): ẩn gợi ý nhanh, khung chat không bị tràn', (
    t,
  ) async {
    await run(t, (p) async {
      expect(t.takeException(), isNull);
      expect(find.text('Thời tiết'), findsNothing);
    }, size: const Size(400, 621));
  });

  testWidgets(
    'bối cảnh AI: số trạm đo chỉ đếm node cảm biến trong zoneDevices',
    (t) async {
      const rest = '1 thông số có số đo mới · Thời tiết';
      zoneDevices = [
        {'deviceType': 'SensorNode'},
        {'deviceType': 'ActuatorNode'},
        {'deviceType': 'SensorNode'},
      ];
      await run(t, (p) async {
        expect(find.text('2 trạm đo · $rest'), findsOneWidget);
      });
      // Zone không có node cảm biến: hiện đúng 0, không tự nâng thành 1.
      zoneDevices = [
        {'deviceType': 'ActuatorNode'},
      ];
      await run(t, (p) async {
        expect(find.text('0 trạm đo · $rest'), findsOneWidget);
      });
      zoneDevices = [];
      await run(t, (p) async {
        expect(find.text('0 trạm đo · $rest'), findsOneWidget);
      });
      // API không gửi danh sách thiết bị: không nêu số trạm.
      zoneDevices = null;
      await run(t, (p) async {
        expect(find.text(rest), findsOneWidget);
      });
    },
  );

  testWidgets(
    'câu trả lời có dữ liệu backend gửi AI: nút mở bảng "Dữ liệu AI đã dùng"',
    (t) async {
      history = [
        {
          ..._rec(),
          'contextSnapshotJson': jsonEncode({
            'Prompt': '<context/>',
            'Context': {
              'Telemetry': [
                {'ParameterCode': 'SOIL_MOISTURE', 'Value': 40, 'Unit': '%'},
              ],
            },
          }),
        },
      ];
      await run(t, (p) async {
        final btn = find.textContaining('Dữ liệu AI đã dùng');
        expect(btn, findsOneWidget);
        expect(
          find.textContaining('1 cảm biến · 0 ngưỡng VietGAP · 0 tài liệu RAG'),
          findsOneWidget,
        );
        await t.tap(btn);
        await t.pump();
        await t.pump(const Duration(milliseconds: 400));
        expect(find.text('Cảm biến (1)'), findsOneWidget);
        expect(find.text('40 %'), findsOneWidget);
      });
    },
  );

  testWidgets('câu trả lời không có dữ liệu ngữ cảnh: không hiện nút', (
    t,
  ) async {
    await run(t, (p) async {
      expect(find.textContaining('Dữ liệu AI đã dùng'), findsNothing);
    });
  });

  testWidgets('lịch sử: thẻ đề xuất, hàng đợi và nút duyệt như web', (t) async {
    await run(t, (p) async {
      expect(find.text('Trợ lý AI Nông học'), findsOneWidget);
      expect(find.textContaining('Cà chua • Ra hoa (Ngày 12)'), findsOneWidget);
      expect(find.text('Có cần tưới không?'), findsOneWidget);
      expect(find.text('ĐỀ XUẤT GIẢI PHÁP'), findsOneWidget);
      expect(find.text('90% Tin cậy'), findsOneWidget);
      expect(find.text('Bật bơm'), findsOneWidget);
      expect(find.textContaining('5 phút (300s)'), findsOneWidget);
      expect(find.text('Bỏ qua'), findsOneWidget);
      expect(find.text('Duyệt bật bơm (5p)'), findsOneWidget);
      // Mã GUID kỹ thuật bị loại khỏi nội dung hiển thị.
      expect(find.textContaining(_guid), findsNothing);
      // Hàng đợi có 1 khuyến nghị.
      expect(find.text('Khuyến nghị cần duyệt'), findsOneWidget);
      expect(find.text('1'), findsOneWidget);
      // Gợi ý nhanh luôn hiện.
      expect(find.text('Gợi ý nhanh:'), findsOneWidget);
      expect(find.textContaining('Nhu cầu tưới'), findsOneWidget);
    });
  });

  testWidgets('bỏ qua: gửi Rejected kèm lý do, thẻ chuyển sang đã từ chối', (
    t,
  ) async {
    await run(t, (p) async {
      await t.tap(find.text('Bỏ qua'));
      await t.pump();
      await t.pump(const Duration(milliseconds: 50));
      final body = posts.firstWhere((x) => x['decision'] == 'Rejected');
      expect(body['recommendationId'], 'r1');
      expect(body['reason'], 'Từ chối bởi chủ trang trại');
      expect(find.text('Đã từ chối khuyến nghị'), findsOneWidget);
      expect(find.text('Duyệt bật bơm (5p)'), findsNothing);
    });
  });

  testWidgets(
    'duyệt: hiện trạng thái lệnh thật, sau đó cập nhật từ nhật ký thiết bị',
    (t) async {
      await run(t, (p) async {
        await t.tap(find.text('Duyệt bật bơm (5p)'));
        await t.pump();
        await t.pump(const Duration(milliseconds: 50));
        expect(
          posts.any(
            (x) => x['decision'] == 'Accepted' && x['recommendationId'] == 'r1',
          ),
          isTrue,
        );
        expect(find.text('Đã gửi lệnh, chờ thiết bị xác nhận'), findsOneWidget);
        // Sau 2,5 giây hỏi lại nhật ký lệnh: thiết bị xác nhận.
        await t.pump(const Duration(milliseconds: 2600));
        await t.pump(const Duration(milliseconds: 50));
        expect(find.text('Thiết bị đã xác nhận lệnh'), findsOneWidget);
      });
    },
  );

  testWidgets('hết lượt kiểm tra mà lệnh vẫn chờ: báo chưa xác minh', (
    t,
  ) async {
    logStatus = 'Sent';
    await run(t, (p) async {
      await t.tap(find.text('Duyệt bật bơm (5p)'));
      await t.pump();
      await t.pump(const Duration(milliseconds: 50));
      expect(find.text('Đã gửi lệnh, chờ thiết bị xác nhận'), findsOneWidget);
      await t.pump(const Duration(seconds: 51));
      await t.pump(const Duration(milliseconds: 50));
      expect(find.textContaining('Chưa xác minh được lệnh'), findsOneWidget);
    });
  });

  testWidgets(
    'duyệt bị chặn an toàn (409): báo lý do thật, không báo đã chạy',
    (t) async {
      applyCode = 409;
      await run(t, (p) async {
        await t.tap(find.text('Duyệt bật bơm (5p)'));
        await t.pump();
        await t.pump(const Duration(milliseconds: 50));
        expect(
          find.textContaining('Hệ thống từ chối: Độ ẩm đất đang cao'),
          findsOneWidget,
        );
        expect(find.text('Thiết bị đã xác nhận lệnh'), findsNothing);
      });
    },
  );

  for (final (code, problem, expected) in <(int, Map<String, dynamic>, String)>[
    (
      403,
      {'title': 'Access forbidden', 'detail': 'Access is forbidden.'},
      'Tài khoản của bạn không có quyền thực hiện thao tác này.',
    ),
    (
      400,
      {
        'title': 'Validation failed',
        'detail': 'One or more validation errors occurred.',
        'errors': {
          'durationSeconds': ['Thời lượng vượt giới hạn thiết bị.'],
        },
      },
      'Thời lượng vượt giới hạn thiết bị.',
    ),
    (
      500,
      <String, dynamic>{},
      'Máy chủ đang gặp lỗi (HTTP 500). Vui lòng thử lại sau.',
    ),
    (
      409,
      {'detail': 'Recommendation has expired; request a new analysis.'},
      'Hệ thống từ chối: Khuyến nghị đã hết hạn.',
    ),
  ]) {
    testWidgets('duyệt bị từ chối ($code): hiện lý do thật', (t) async {
      applyCode = code;
      applyProblem = problem;
      await run(t, (p) async {
        await t.tap(find.text('Duyệt bật bơm (5p)'));
        await t.pump();
        await t.pump(const Duration(milliseconds: 50));
        final said = p.chatMessages.last.text;
        expect(said, startsWith('⚠️ Chưa thể duyệt khuyến nghị: '));
        expect(said, contains(expected));
        expect(said, isNot(contains('Lỗi máy chủ (')));
        expect(find.text('Thiết bị đã xác nhận lệnh'), findsNothing);
      });
    });
  }

  test('aiDeviceNoun: gọi đúng loại, không biết thì không đoán là bơm', () {
    expect(
      {
        for (final type in [
          'IrrigationPump',
          'WaterPump',
          'VentilationFan',
          'MistSprayer',
          'IrrigationValve',
          'GrowLight',
          'GROW_LIGHT',
          'Heater',
          null,
        ])
          '$type': aiDeviceNoun(type),
      },
      {
        'IrrigationPump': 'bơm',
        'WaterPump': 'bơm',
        'VentilationFan': 'quạt',
        'MistSprayer': 'phun sương',
        'IrrigationValve': 'van',
        'GrowLight': 'đèn',
        'GROW_LIGHT': 'đèn',
        'Heater': 'thiết bị',
        'null': 'thiết bị',
      },
    );
  });

  for (final (type, noun) in const [
    ('VentilationFan', 'quạt'),
    ('MistSprayer', 'phun sương'),
    ('Valve', 'van'),
  ]) {
    testWidgets('đề xuất điều khiển $noun: không ghi là bơm', (t) async {
      actuatorType = type;
      await run(t, (p) async {
        expect(find.text('Duyệt bật $noun (5p)'), findsOneWidget);
        expect(find.text('Bật $noun'), findsOneWidget);
        expect(find.textContaining('Duyệt bật bơm'), findsNothing);
      });
    });
  }

  testWidgets('nêu tên thiết bị và cổng ở thẻ đề xuất lẫn hàng đợi', (t) async {
    actuatorType = 'VentilationFan';
    await run(t, (p) async {
      p.setActuatorsForTesting([
        ActuatorModel.fromJson({
          'actuatorId': 'a1',
          'zoneId': 'z1',
          'name': 'Quạt thông gió mái',
          'actuatorType': 'VentilationFan',
          'relayChannel': 2,
        }),
      ], apiConnected: false);
      await t.pump();
      expect(find.text('Bật Quạt thông gió mái · cổng 2'), findsOneWidget);

      await t.tap(find.text('Khuyến nghị cần duyệt'));
      await t.pump();
      await t.pump(const Duration(milliseconds: 300));
      expect(
        find.text('Hành động: Bật Quạt thông gió mái · cổng 2'),
        findsOneWidget,
      );
      expect(
        find.text('Duyệt bật Quạt thông gió mái · cổng 2 (5p)'),
        findsNWidgets(2),
      );
      expect(t.takeException(), isNull);
    });
  });

  testWidgets('thiết bị đề xuất không có trong Zone: gọi là "thiết bị"', (
    t,
  ) async {
    history = [
      {..._rec(), 'proposedActuatorId': 'khong-con'},
    ];
    await run(t, (p) async {
      expect(find.text('Duyệt bật thiết bị (5p)'), findsOneWidget);
      expect(find.text('Bật thiết bị'), findsOneWidget);
    });
  });

  testWidgets('đề xuất tắt: nút và hành động ghi "tắt" đúng thiết bị', (
    t,
  ) async {
    actuatorType = 'VentilationFan';
    history = [
      {..._rec(), 'proposedAction': 'TurnOff'},
    ];
    await run(t, (p) async {
      expect(find.text('Duyệt tắt quạt'), findsOneWidget);
      expect(find.text('Tắt quạt'), findsOneWidget);
    });
  });

  testWidgets(
    'khuyến nghị đã duyệt trong lịch sử: không khẳng định thiết bị đã chạy',
    (t) async {
      history = [_rec(status: 'Accepted')];
      await run(t, (p) async {
        expect(find.text('Đã duyệt; chưa tải trạng thái lệnh'), findsOneWidget);
        expect(find.text('Duyệt bật bơm (5p)'), findsNothing);
        // Đã quyết định nên không còn trong hàng đợi.
        expect(find.text('1'), findsNothing);
      });
    },
  );

  testWidgets('backend không trả độ tin cậy: không hiện 85% dựng sẵn', (
    t,
  ) async {
    history = [_rec()..remove('confidence')];
    await run(t, (p) async {
      expect(find.text('ĐỀ XUẤT GIẢI PHÁP'), findsOneWidget);
      expect(find.textContaining('Tin cậy'), findsNothing);
      await t.tap(find.text('Khuyến nghị cần duyệt'));
      await t.pump();
      expect(find.textContaining('Tin cậy'), findsNothing);
      expect(t.takeException(), isNull);
    });
  });

  testWidgets('khuyến nghị hết hạn: không ghi cứng thời hạn 15 phút', (
    t,
  ) async {
    history = [_rec(status: 'Expired')];
    await run(t, (p) async {
      expect(find.text('Khuyến nghị đã hết hạn'), findsOneWidget);
      expect(find.textContaining('(15p)'), findsNothing);
    });
  });

  testWidgets('mở hội thoại theo đúng thứ tự API và gửi đúng hội thoại mới', (
    t,
  ) async {
    history.add({
      'conversationId': 'archived-chat',
      'question': 'Câu hỏi đã ẩn',
      'summary': 'Nội dung hội thoại đã ẩn',
    });
    await run(t, (p) async {
      expect(
        p.chatMessages.any((message) => message.text == 'Câu hỏi đã ẩn'),
        isFalse,
      );
      Future<void> choose(String action) async {
        await t.tap(find.byTooltip('Hội thoại AI'));
        await t.pumpAndSettle();
        await t.tap(find.text(action));
        await t.pumpAndSettle();
      }

      await choose('Lịch sử hội thoại');
      await t.tap(find.text('Vụ cà chua'));
      await t.pumpAndSettle();
      expect(p.chatMessages.where((m) => m.isUser).map((m) => m.text), [
        'Câu hỏi thứ nhất',
        'Câu hỏi thứ hai',
      ]);
      await choose('Xóa lịch sử Zone');
      await t.tap(find.text('Xác nhận xóa'));
      await t.pumpAndSettle();
      expect(
        posts.any(
          (r) =>
              r['path'].toString().endsWith('/saved-chat') &&
              r['method'] == 'DELETE',
        ),
        isTrue,
      );

      await choose('Cuộc trò chuyện mới');
      await t.enterText(find.byType(TextField), 'Bắt đầu hội thoại mới');
      await t.testTextInput.receiveAction(TextInputAction.send);
      await t.pumpAndSettle();
      expect(posts.last['conversationId'], 'new-chat');
    });
  });

  testWidgets('lịch sử trả về muộn không ghi đè hội thoại mới', (t) async {
    conversationDelay = const Duration(seconds: 3);
    await run(t, (p) async {
      await t.tap(find.byTooltip('Hội thoại AI'));
      await t.pumpAndSettle();
      await t.tap(find.text('Lịch sử hội thoại'));
      await t.pumpAndSettle();
      await t.tap(find.text('Vụ cà chua'));
      await t.pump();
      await t.pump(const Duration(milliseconds: 400));
      await t.tap(find.byTooltip('Hội thoại AI'));
      await t.pump();
      await t.pump(const Duration(milliseconds: 400));
      await t.tap(find.text('Cuộc trò chuyện mới'));
      await t.pump();
      await t.pump(const Duration(milliseconds: 400));
      await t.pump(const Duration(seconds: 3));
      await t.pumpAndSettle();
      expect(p.chatMessages.where((m) => m.isUser), isEmpty);
    });
  });

  testWidgets('Enter / phím "Gửi" trên bàn phím gửi câu hỏi như web', (
    t,
  ) async {
    await run(t, (p) async {
      final field = t.widget<TextField>(find.byType(TextField));
      expect(field.textInputAction, TextInputAction.send);
      expect(field.keyboardType, TextInputType.text);

      await t.enterText(find.byType(TextField), 'Có cần tưới không?');
      await t.testTextInput.receiveAction(TextInputAction.send);
      await t.pump();
      await t.pump(const Duration(milliseconds: 50));
      expect(posts.map((x) => x['question']), ['Có cần tưới không?']);
      expect(field.controller!.text, isEmpty);
    });
  });

  testWidgets('câu hỏi dài vẫn xuống dòng, tối đa 4 dòng, không tràn', (
    t,
  ) async {
    await run(t, (p) async {
      final before = t.getSize(find.byType(TextField)).height;
      await t.enterText(find.byType(TextField), 'Có cần tưới không? ' * 40);
      await t.pump();
      final after = t.getSize(find.byType(TextField)).height;
      expect(after, greaterThan(before));
      expect(after, lessThan(before * 4));
      expect(t.takeException(), isNull);
    }, size: const Size(360, 800));
  });

  testWidgets('AI trả lời sau 75 giây vẫn nhận được (chờ 90 giây như web)', (
    t,
  ) async {
    askDelay = const Duration(seconds: 75);
    await run(t, (p) async {
      await t.enterText(find.byType(TextField), 'Hỏi chậm');
      await t.testTextInput.receiveAction(TextInputAction.send);
      await t.pump();
      await t.pump(const Duration(seconds: 61));
      expect(p.chatMessages.last.text, 'Hỏi chậm');
      await t.pump(const Duration(seconds: 15));
      await t.pump(const Duration(milliseconds: 300));
      expect(p.chatMessages.last.text, 'Trời nắng, giữ lịch tưới hiện tại.');
    });
  });

  testWidgets('AI quá 90 giây thì báo quá thời gian chờ', (t) async {
    askDelay = const Duration(seconds: 100);
    await run(t, (p) async {
      await t.enterText(find.byType(TextField), 'Hỏi quá chậm');
      await t.testTextInput.receiveAction(TextInputAction.send);
      await t.pump();
      await t.pump(const Duration(seconds: 89));
      expect(p.chatMessages.last.text, 'Hỏi quá chậm');
      await t.pump(const Duration(seconds: 2));
      await t.pump(const Duration(milliseconds: 300));
      expect(p.chatMessages.last.text, contains('quá thời gian chờ'));
      // Cho phản hồi giả đến muộn kết thúc để không còn Timer treo.
      await t.pump(const Duration(seconds: 15));
    });
  });

  testWidgets('gợi ý nhanh gửi câu hỏi đầy đủ; lỗi backend hiện đúng lý do', (
    t,
  ) async {
    await run(t, (p) async {
      await t.ensureVisible(find.text('Thời tiết'));
      await t.tap(find.text('Thời tiết'));
      await t.pump();
      await t.pump(const Duration(milliseconds: 50));
      final q = posts.firstWhere((x) => x['path'] == '/api/v1/zones/z1/ai/ask');
      expect(
        q['question'],
        'Thời tiết dự báo tiếp theo có thích hợp cho sự phát triển của cây không?',
      );
      expect(find.textContaining('giữ lịch tưới hiện tại'), findsOneWidget);

      askCode = 503;
      await t.ensureVisible(find.text('Lịch tưới'));
      await t.tap(find.text('Lịch tưới'));
      await t.pump();
      await t.pump(const Duration(milliseconds: 50));
      expect(find.text('AI tạm thời quá tải.'), findsOneWidget);
    });
  });

  testWidgets('gửi lỗi giữ lại câu hỏi để gửi lại mà không lặp tin', (t) async {
    await run(t, (provider) async {
      const question = 'Độ ẩm đất mới nhất là bao nhiêu?';
      askCode = 503;
      final input = find.byType(TextField);
      await t.enterText(input, question);
      await t.testTextInput.receiveAction(TextInputAction.send);
      await t.pumpAndSettle();
      expect(t.widget<TextField>(input).controller!.text, question);
      expect(
        provider.chatMessages.where(
          (message) => message.isUser && message.text == question,
        ),
        isEmpty,
      );
      askCode = 200;
      await t.tap(find.widgetWithText(FilledButton, 'Gửi'));
      await t.pumpAndSettle();
      expect(
        provider.chatMessages.where(
          (message) => message.isUser && message.text == question,
        ),
        hasLength(1),
      );
      expect(t.widget<TextField>(input).controller!.text, isEmpty);
    });
  });

  testWidgets('tài liệu VietGAP tham chiếu mở ra trích đoạn', (t) async {
    await run(t, (p) async {
      expect(find.text('Tài liệu VietGAP tham chiếu (1):'), findsOneWidget);
      await t.tap(find.text('Tài liệu VietGAP tham chiếu (1):'));
      await t.pump();
      expect(find.text('TCVN 11892-1:2017'), findsOneWidget);
      expect(find.text('82% khớp'), findsOneWidget);
      await t.tap(find.text('Xem trích đoạn tri thức'));
      await t.pump();
      expect(
        find.text('Tưới đủ ẩm theo giai đoạn sinh trưởng.'),
        findsOneWidget,
      );
    });
  });
  testWidgets(
    'màn hình hẹp 320px không tràn bố cục (kể cả khi mở hết các khối)',
    (t) async {
      t.view.physicalSize = const Size(320, 900);
      t.view.devicePixelRatio = 1.0;
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      final p = provider();
      await http.runWithClient(() async {
        await t.pumpWidget(
          ChangeNotifierProvider<FarmProvider>.value(
            value: p,
            child: const MaterialApp(home: AiAssistantScreen()),
          ),
        );
        await t.pump();
        await t.pump(const Duration(milliseconds: 50));
        await t.tap(find.text('Khuyến nghị cần duyệt'));
        await t.pump();
        await t.tap(find.textContaining('thông số có số đo mới'));
        await t.pump();
        expect(t.takeException(), isNull);
        await t.pumpWidget(const SizedBox());
        await t.pump(const Duration(seconds: 6));
      }, () => MockClient(handler));
      p.dispose();
    },
  );
  testWidgets(
    'hàng đợi rỗng khi mở: thẻ thông báo gọn theo nội dung, không giãn hết 40% chiều cao',
    (t) async {
      history = [];
      t.view.physicalSize = const Size(390, 844);
      t.view.devicePixelRatio = 1.0;
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      final p = provider();
      await http.runWithClient(() async {
        await t.pumpWidget(
          ChangeNotifierProvider<FarmProvider>.value(
            value: p,
            child: const MaterialApp(home: AiAssistantScreen()),
          ),
        );
        await t.pump();
        await t.pump(const Duration(milliseconds: 50));
        await t.tap(find.text('Khuyến nghị cần duyệt'));
        await t.pump();
        final card = find.ancestor(
          of: find.text('Chưa có khuyến nghị mới cần duyệt'),
          matching: find.byType(Container),
        );
        expect(t.getSize(card.first).height, lessThan(250));
        await t.pumpWidget(const SizedBox());
        await t.pump(const Duration(seconds: 6));
      }, () => MockClient(handler));
      p.dispose();
    },
  );
  testWidgets(
    'vùng chạm: mọi nút thao tác cao tối thiểu 44dp, chữ không nhỏ hơn 11',
    (t) async {
      await run(t, (p) async {
        Size sz(Finder f) => t.getSize(f.first);
        expect(
          sz(find.widgetWithText(OutlinedButton, 'Bỏ qua')).height,
          greaterThanOrEqualTo(44),
        );
        expect(
          sz(find.widgetWithText(FilledButton, 'Duyệt bật bơm (5p)')).height,
          greaterThanOrEqualTo(44),
        );
        expect(sz(find.byType(ActionChip)).height, greaterThanOrEqualTo(44));
        for (final label in [
          'Khuyến nghị cần duyệt',
          'Tài liệu VietGAP tham chiếu (1):',
        ]) {
          final tile = find.ancestor(
            of: find.text(label),
            matching: find.byType(InkWell),
          );
          expect(sz(tile).height, greaterThanOrEqualTo(40), reason: label);
        }
        // Không còn chữ nhỏ hơn 11 trong màn hình.
        for (final w in t.widgetList<Text>(find.byType(Text))) {
          final size = w.style?.fontSize;
          if (size != null)
            expect(size, greaterThanOrEqualTo(11), reason: w.data);
        }
      });
    },
  );
}
