import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smartfarm_mobile/core/widgets/wheel_time_picker.dart';

void main() {
  testWidgets(
    'showWheelTimePicker: chọn mốc giờ nhanh và bấm Xong trả đúng TimeOfDay',
    (tester) async {
      TimeOfDay? result;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (ctx) => ElevatedButton(
                onPressed: () async {
                  result = await showWheelTimePicker(
                    ctx,
                    initialTime: const TimeOfDay(hour: 16, minute: 0),
                  );
                },
                child: const Text('Mở chọn giờ'),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Mở chọn giờ'));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('wheel_hour_picker')), findsOneWidget);
      expect(find.byKey(const Key('wheel_minute_picker')), findsOneWidget);
      expect(find.byKey(const Key('wheel_time_preview')), findsOneWidget);
      expect(
        tester.widget<Text>(find.byKey(const Key('wheel_time_preview'))).data,
        '16:00',
      );

      // Chạm mốc nhanh 07:30 -> preview đổi sang 07:30
      await tester.tap(find.text('07:30'));
      await tester.pumpAndSettle();
      expect(
        tester.widget<Text>(find.byKey(const Key('wheel_time_preview'))).data,
        '07:30',
      );

      // Bấm Xong -> trả TimeOfDay(7, 30)
      await tester.tap(find.byKey(const Key('wheel_time_confirm')));
      await tester.pumpAndSettle();
      expect(result, const TimeOfDay(hour: 7, minute: 30));
    },
  );
}
