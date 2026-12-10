import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:smartfarm_mobile/core/models/models.dart';
import 'package:smartfarm_mobile/core/providers/farm_provider.dart';
import 'package:smartfarm_mobile/core/services/api_service.dart';
import 'package:smartfarm_mobile/features/irrigation/schedules_automation_screen.dart';

/// Form tạo AutoRule: số ngưỡng đang hiện trong ô phải đúng là số được gửi đi.
void main() {
  late List<Map<String, dynamic>> posts;
  final actuators = [
    for (final type in ['PUMP', 'FAN'])
      {
        'actuatorId': 'act-$type',
        'zoneId': 'z1',
        'name': type,
        'actuatorType': type,
      },
  ];

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    posts = [];
    ApiService.setClientForTesting(
      MockClient((r) async {
        if (r.method == 'POST') {
          posts.add(jsonDecode(r.body) as Map<String, dynamic>);
          return http.Response('{}', 201);
        }
        if (r.url.path == '/api/v1/zones/z1/actuators') {
          return http.Response(jsonEncode(actuators), 200);
        }
        return http.Response('[]', 200);
      }),
    );
    ApiService.setTokens(
      accessToken: 'token',
      refreshToken: 'refresh',
      email: 'owner@smartfarm.demo',
      role: 'FarmOwner',
    );
  });

  Finder thresholdField() => find.widgetWithText(TextFormField, 'Ngưỡng');

  String shownThreshold(WidgetTester t) => t
      .widget<EditableText>(
        find.descendant(
          of: thresholdField(),
          matching: find.byType(EditableText),
        ),
      )
      .controller
      .text;

  // Toán tử đang HIỂN THỊ trên dropdown (không phải biến của form).
  String? shownOperator(WidgetTester t) => t
      .state<FormFieldState<String>>(
        find.byWidgetPredicate(
          (w) =>
              w is DropdownButtonFormField<String> &&
              const ['<', '>', '<=', '>='].contains(w.initialValue),
        ),
      )
      .value;

  Future<FarmProvider> openForm(WidgetTester t) async {
    t.view.physicalSize = const Size(500, 1600);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final p = FarmProvider();
    await t.pump(const Duration(milliseconds: 100));
    p.setSelectedFarmIdForTesting('farm-1');
    p.setZonesForTesting([
      ZoneModel.fromJson(
        {'zoneId': 'z1', 'name': 'Zone 1'},
        farmId: 'farm-1',
        fieldId: 'field-1',
      ),
    ]);
    p.setActuatorsForTesting(actuators.map(ActuatorModel.fromJson).toList());
    await t.pumpWidget(
      ChangeNotifierProvider.value(
        value: p,
        child: const MaterialApp(home: SchedulesAutomationScreen()),
      ),
    );
    await t.pump(const Duration(milliseconds: 100));
    await t.tap(find.byType(FloatingActionButton));
    await t.pumpAndSettle();
    if (find.text('Thiết lập luật tự động mới').evaluate().isEmpty) {
      await t.tap(find.text('Thêm luật tự động (Nếu – Thì)'));
      await t.pumpAndSettle();
    }
    return p;
  }

  Future<void> pickParameter(WidgetTester t, String from, String to) async {
    await t.tap(find.text(from).last);
    await t.pumpAndSettle();
    await t.tap(find.text(to).last);
    await t.pumpAndSettle();
  }

  Future<void> submit(WidgetTester t) async {
    final button = find.text('Kích hoạt luật tự động');
    await t.ensureVisible(button);
    await t.tap(button);
    await t.pumpAndSettle();
  }

  Future<void> close(WidgetTester t, FarmProvider p) async {
    await t.pumpWidget(const SizedBox());
    p.dispose();
    await t.pump(const Duration(seconds: 60));
  }

  testWidgets('đổi chỉ số: ô ngưỡng và toán tử hiện đúng giá trị sẽ gửi', (
    t,
  ) async {
    final p = await openForm(t);
    expect(shownThreshold(t), '60');

    var current = 'Độ ẩm đất';
    for (final (name, value, op) in [
      ('Nhiệt độ', '30', '>'),
      ('Độ ẩm khí', '75', '>'),
      ('Ánh sáng', '500', '<'),
      ('Độ ẩm đất', '60', '<'),
      ('Nhiệt độ', '30', '>'),
    ]) {
      await pickParameter(t, current, name);
      current = name;
      expect(shownThreshold(t), value, reason: name);
      expect(shownOperator(t), op, reason: name);
    }

    await submit(t);
    expect(posts, hasLength(1));
    expect(posts.single['parameterCode'], 'Temperature');
    expect(posts.single['threshold'], 30);
    expect(posts.single['operator'], 'GreaterThan');
    await close(t, p);
  });

  testWidgets('số có dấu phẩy được gửi đúng', (t) async {
    final p = await openForm(t);
    await t.enterText(thresholdField(), '30,5');
    await submit(t);
    expect(posts.single['threshold'], 30.5);
    await close(t, p);
  });

  testWidgets('ô trống hoặc không phải số: báo lỗi, không gửi', (t) async {
    final p = await openForm(t);
    for (final bad in ['', 'abc', '1.2.3', 'NaN']) {
      await t.enterText(thresholdField(), bad);
      await submit(t);
      expect(find.text('Nhập một số'), findsOneWidget, reason: '"$bad"');
      expect(posts, isEmpty, reason: '"$bad"');
    }

    await t.enterText(thresholdField(), '45');
    await t.pump();
    expect(find.text('Nhập một số'), findsNothing);
    await submit(t);
    expect(posts.single['threshold'], 45);
    await close(t, p);
  });
}
