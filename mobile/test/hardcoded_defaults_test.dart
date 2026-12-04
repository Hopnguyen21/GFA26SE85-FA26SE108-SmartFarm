import 'package:flutter_test/flutter_test.dart';
import 'package:smartfarm_mobile/core/models/models.dart';

/// Thiếu dữ liệu thì để trống, không thay bằng con số hay nội dung dựng sẵn.
void main() {
  test('khuyến nghị thiếu độ tin cậy, căn cứ, loại: không tự đặt nội dung', () {
    final r = AiRecCard.fromJson({'recommendationId': 'r1', 'summary': 'Tưới'});
    expect(r.confidence, isNull);
    expect(r.reasoning, isEmpty);
    expect(r.type, 'Khuyến nghị AI');
  });

  test('độ tin cậy và giới hạn dữ liệu của backend được giữ nguyên', () {
    final r = AiRecCard.fromJson({
      'confidence': 0.72,
      'limitations': ['Thiếu dữ liệu pH'],
    });
    expect(r.confidence, 72);
    expect(r.reasoning, contains('pH'));
  });

  test('nút duyệt chỉ ghi thời lượng có thật', () {
    String label(int? seconds) => AiRecCard.fromJson({
      'proposedAction': 'TurnOn',
      'proposedDurationSeconds': seconds,
    }).approveLabel(deviceType: 'IrrigationPump');
    expect(label(null), 'Duyệt bật bơm');
    expect(label(30), 'Duyệt bật bơm (30s)');
    expect(label(600), 'Duyệt bật bơm (10p)');
  });

  test('lịch dưới một phút không bị ghi thành 15 phút', () {
    final s = ScheduleModel.fromJson({
      'scheduleId': 's1',
      'cronExpression': '30 6 * * *',
      'durationSeconds': 30,
    });
    expect((s.durationMinutes, s.durationSeconds), (1, 30));
  });

  test('thiết bị không có tên không bị gọi là bơm nhỏ giọt', () {
    final a = ActuatorModel.fromJson({
      'actuatorId': 'a1',
      'actuatorType': 'IrrigationPump',
    });
    expect(a.name, 'Thiết bị chấp hành');
  });
}
