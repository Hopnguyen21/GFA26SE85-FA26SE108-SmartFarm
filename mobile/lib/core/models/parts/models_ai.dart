part of '../models.dart';

/// Thẻ khuyến nghị của AI (khuyến nghị có thể duyệt để bật/tắt thiết bị), khớp `toRecommendationCard` trên web.
/// Trạng thái là chữ HOA từ backend: READY, ACCEPTED, REJECTED, EXPIRED, SUPERSEDED...
class AiRecCard {
  final String id;
  final String title;
  final String text;
  final String reasoning;

  /// Độ tin cậy (%) do backend trả; null khi không có, giao diện không tự đặt con số.
  final int? confidence;
  final String type;
  final String? proposedAction;

  /// Mã thiết bị chấp hành mà khuyến nghị sẽ điều khiển khi được duyệt.
  final String? actuatorId;
  final int? durationSeconds;
  final DateTime? validUntilUtc;
  String status;

  /// Trạng thái lệnh điều khiển sau khi duyệt (Pending/Sent/Acknowledged/Failed/TimedOut/Cancelled); null = chưa biết.
  String? commandStatus;
  String? commandId;

  /// Đang gửi quyết định lên máy chủ.
  bool busy = false;

  AiRecCard({
    required this.id,
    required this.title,
    required this.text,
    required this.reasoning,
    required this.confidence,
    required this.type,
    required this.status,
    this.proposedAction,
    this.actuatorId,
    this.durationSeconds,
    this.validUntilUtc,
    this.commandStatus,
    this.commandId,
  });

  factory AiRecCard.fromJson(Map<String, dynamic> raw) {
    final conf = raw['confidence'] is num
        ? (raw['confidence'] as num) * 100
        : (raw['confidenceScore'] is num
              ? ((raw['confidenceScore'] as num) > 1
                    ? (raw['confidenceScore'] as num)
                    : (raw['confidenceScore'] as num) * 100)
              : null);
    final limitations = raw['limitations'];
    final reasoning = limitations is List
        ? limitations.join('; ')
        : (raw['reasoning']?.toString() ?? '');
    return AiRecCard(
      id: raw['recommendationId']?.toString() ?? raw['id']?.toString() ?? '',
      title: cleanTechnicalIds(
        raw['summary']?.toString() ??
            raw['title']?.toString() ??
            'Khuyến nghị Vi khí hậu',
      ),
      text: localizeAiMissingData(
        cleanTechnicalIds(
          raw['details']?.toString() ??
              raw['summary']?.toString() ??
              raw['recommendationText']?.toString() ??
              '',
        ),
      ),
      reasoning: localizeAiMissingData(cleanTechnicalIds(reasoning)),
      confidence: conf?.round(),
      type: raw['recommendationType']?.toString() ?? 'Khuyến nghị AI',
      status: (raw['status']?.toString() ?? 'READY').toUpperCase(),
      proposedAction: raw['proposedAction']?.toString(),
      actuatorId: raw['proposedActuatorId']?.toString(),
      durationSeconds: (raw['proposedDurationSeconds'] as num?)?.toInt(),
      validUntilUtc: DateTime.tryParse(raw['validUntilUtc']?.toString() ?? ''),
      commandStatus: raw['commandStatus']?.toString(),
    );
  }

  bool get isExpired =>
      validUntilUtc != null && !validUntilUtc!.isAfter(DateTime.now().toUtc());

  /// Còn chờ Owner duyệt (hiện nút Bỏ qua / Duyệt, nằm trong hàng đợi).
  bool get isPending => status == 'READY' && !isExpired;

  int get minutes =>
      durationSeconds != null ? (durationSeconds! / 60).round() : 0;

  /// Hành động đề xuất kèm đúng thiết bị: ưu tiên tên thiết bị, không có thì gọi theo loại.
  String actionLabel({String? deviceType, String? deviceName}) {
    final target = deviceName ?? aiDeviceNoun(deviceType);
    return switch (proposedAction) {
      'TurnOn' => 'Bật $target',
      'TurnOff' => 'Tắt $target',
      final a? => a,
      null => 'Điều khiển thiết bị',
    };
  }

  /// Chữ trên nút duyệt, gọi đúng loại thiết bị sẽ được điều khiển.
  String approveLabel({String? deviceType, String? deviceName}) {
    final noun = deviceName ?? aiDeviceNoun(deviceType);
    // Chỉ ghi thời lượng khi đề xuất có thời lượng thật; dưới một phút ghi bằng giây.
    final seconds = durationSeconds;
    final time = seconds == null
        ? ''
        : ' (${seconds < 60 ? '${seconds}s' : '${minutes}p'})';
    return switch (proposedAction) {
      'TurnOn' => 'Duyệt bật $noun$time',
      'TurnOff' => 'Duyệt tắt $noun',
      _ =>
        'Duyệt ${actionLabel(deviceType: deviceType, deviceName: deviceName)}',
    };
  }
}

/// Loại thiết bị chấp hành (IrrigationPump, VentilationFan, MistSprayer, Valve, GrowLight...) thành tên gọi ngắn.
/// Không biết loại thì gọi là "thiết bị", không đoán là bơm.
String aiDeviceNoun(String? actuatorType) {
  final type = (actuatorType ?? '').toLowerCase();
  if (type.contains('pump')) return 'bơm';
  if (type.contains('fan')) return 'quạt';
  if (type.contains('mist')) return 'phun sương';
  if (type.contains('valve')) return 'van';
  if (type.contains('light')) return 'đèn';
  return 'thiết bị';
}

class ChatMessageModel {
  final String id;
  final String text;
  final bool isUser;
  final String time;

  /// Khuyến nghị có thể duyệt gắn kèm câu trả lời (null nếu chỉ là tư vấn).
  final AiRecCard? recommendation;

  /// Tài liệu VietGAP được trích dẫn (mỗi phần tử là Map từ backend hoặc chuỗi tiêu đề).
  final List<dynamic>? sources;

  /// Dữ liệu backend đã gửi cho AI (prompt, cảm biến, ngưỡng, đoạn RAG) dạng JSON.
  final String? contextSnapshotJson;

  ChatMessageModel({
    required this.id,
    required this.text,
    required this.isUser,
    required this.time,
    this.recommendation,
    this.sources,
    this.contextSnapshotJson,
  });
}
