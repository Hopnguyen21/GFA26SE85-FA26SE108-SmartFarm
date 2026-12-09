part of '../api_service.dart';

/// Trợ lý AI nông học theo Zone.
abstract final class AiApi {
  // ─── 12. AI Ask ────────────────────────────────────────────────────────
  /// Gửi câu hỏi đến AI Advisory. Trả về phản hồi gốc của backend (summary, details, sources, recommendationId...)
  /// hoặc lý do lỗi do backend trả về (chờ tối đa 90s cho LLM Gemini, như web).
  static Future<({Map<String, dynamic>? data, String? error})> askAi({
    required String zoneId,
    required String prompt,
    String? conversationId,
  }) async {
    try {
      final resp = await ApiService._postWithAuth(
        '${ApiService.baseUrl}/api/v1/zones/$zoneId/ai/ask',
        {'question': prompt, 'conversationId': ?conversationId},
        timeout: const Duration(seconds: 90),
      );
      if (resp != null && (resp.statusCode == 200 || resp.statusCode == 201)) {
        final data = jsonDecode(utf8.decode(resp.bodyBytes));
        if (data is Map<String, dynamic>) return (data: data, error: null);
      }
      return (data: null, error: ApiService._apiErrorMessage(resp));
    } catch (e) {
      return (data: null, error: userFacingError(e));
    }
  }

  // ─── 12.5. AI Context ─────────────────────────────────────────────────
  /// Lấy toàn bộ bối cảnh AI của một Zone (Cây trồng, hồ sơ VietGAP, giai đoạn sinh trưởng, telemetry realtime, thời tiết)
  static Future<Map<String, dynamic>?> getAiContext(String zoneId) async {
    try {
      final resp = await ApiService._getWithAuth(
        '${ApiService.baseUrl}/api/v1/zones/$zoneId/ai/context',
        timeout: const Duration(seconds: 30),
      );
      if (resp != null && resp.statusCode == 200) {
        return jsonDecode(utf8.decode(resp.bodyBytes)) as Map<String, dynamic>;
      }
    } catch (_) {}
    return null;
  }

  // ─── 13. AI History ──────────────────────────────────────────────────
  /// Lấy lịch sử hội thoại và khuyến nghị AI của một Zone. NÉM lỗi khi không tải được.
  static Future<List<Map<String, dynamic>>> getAiHistory(String zoneId) async {
    final data = ApiService._decodeUtf8OrThrow(
      await ApiService._getWithAuth(
        '${ApiService.baseUrl}/api/v1/zones/$zoneId/ai/history',
      ),
    );
    final list = data is Map ? data['recommendations'] : data;
    return list is List
        ? ApiService._asMapList(list)
        : <Map<String, dynamic>>[];
  }

  static Future<List<Map<String, dynamic>>> listConversations(
    String zoneId,
  ) async => ApiService._asMapList(
    ApiService._decodeUtf8OrThrow(
      await ApiService._getWithAuth(
        '${ApiService.baseUrl}/api/v1/zones/$zoneId/ai/conversations',
      ),
    ),
  );

  static Future<String> createConversation(
    String zoneId, {
    String? title,
  }) async {
    final trimmed = title?.trim();
    final data = ApiService._decodeUtf8OrThrow(
      await ApiService._postWithAuth(
        '${ApiService.baseUrl}/api/v1/zones/$zoneId/ai/conversations',
        {if (trimmed != null && trimmed.isNotEmpty) 'title': trimmed},
      ),
    );
    final id = data is Map ? data['id']?.toString() : null;
    if (id == null || id.isEmpty)
      throw const FormatException('Thiếu mã hội thoại AI.');
    return id;
  }

  static Future<List<Map<String, dynamic>>> getConversationMessages(
    String zoneId,
    String id,
  ) async {
    final data = ApiService._decodeUtf8OrThrow(
      await ApiService._getWithAuth(
        '${ApiService.baseUrl}/api/v1/zones/$zoneId/ai/conversations/$id',
      ),
    );
    return ApiService._asMapList(data is Map ? data['recommendations'] : data);
  }

  static Future<void> archiveConversation(String zoneId, String id) async {
    ApiService._decodeOrThrow(
      await ApiService._deleteWithAuth(
        '${ApiService.baseUrl}/api/v1/zones/$zoneId/ai/conversations/$id',
      ),
      ok: const {204},
    );
  }

  // ─── 14. Apply AI Recommendation ───────────────────────────────────────
  /// Phê duyệt khuyến nghị AI → backend sẽ chạy safety check và kích hoạt lệnh
  static Future<Map<String, dynamic>> applyAiRecommendation({
    required String zoneId,
    required String recommendationId,
    String decision = 'Accepted',
    String? reason,
  }) async {
    try {
      final resp = await ApiService._postWithAuth(
        '${ApiService.baseUrl}/api/v1/zones/$zoneId/ai/apply-recommendation',
        {
          'recommendationId': recommendationId,
          'decision': decision,
          'reason': ?reason,
        },
      );
      if (resp == null) {
        return {'success': false, 'message': 'Không thể kết nối máy chủ'};
      }
      if (resp.statusCode == 200 || resp.statusCode == 202) {
        final body = jsonDecode(utf8.decode(resp.bodyBytes));
        final command = body is Map<String, dynamic> ? body['command'] : null;
        final commandStatus = command is Map<String, dynamic>
            ? command['status']?.toString()
            : null;
        final commandId = command is Map<String, dynamic>
            ? (command['commandId'] ?? command['id'])?.toString()
            : null;
        return {
          'success': true,
          'commandStatus': commandStatus,
          'commandId': commandId,
        };
      }
      if (resp.statusCode == 404) {
        return {
          'success': false,
          'message':
              'Không tìm thấy khuyến nghị này trong Zone đang chọn. Chọn lại Zone để tải danh sách mới.',
        };
      }
      // Lý do thật do backend gửi (mất quyền, dữ liệu không hợp lệ, bị chặn an toàn...); 409 là bị chặn/đã quyết định.
      return {
        'success': false,
        if (resp.statusCode == 409) 'blocked': true,
        'message': ApiService._apiErrorMessage(resp),
      };
    } catch (e) {
      return {'success': false, 'message': 'Lỗi mạng: ${userFacingError(e)}'};
    }
  }

  // ─── 14.5. Clear AI History ───────────────────────────────────────────
  /// Xóa lịch sử tư vấn AI hiển thị của một Zone (API catalog #88)
  static Future<bool> clearAiHistory(String zoneId) async {
    try {
      final resp = await ApiService._deleteWithAuth(
        '${ApiService.baseUrl}/api/v1/zones/$zoneId/ai/history',
      );
      return resp != null && (resp.statusCode == 200 || resp.statusCode == 204);
    } catch (_) {
      return false;
    }
  }
}
