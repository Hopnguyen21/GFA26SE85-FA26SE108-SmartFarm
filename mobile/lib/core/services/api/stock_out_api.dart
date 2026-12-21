part of '../api_service.dart';

/// Phiếu xuất kho theo Farm (`/api/v1/farms/{farmId}/stock-outs`): kỹ thuật viên tạo và gửi duyệt phiếu xuất thiết bị theo hợp đồng lắp đặt,
/// Admin duyệt (trên web). Chỉ Admin và kỹ thuật viên gọi được các API này.
/// Máy chủ cũ không có API này (404 không kèm `detail`): lời gọi danh sách báo rõ máy chủ không hỗ trợ thay vì coi là rỗng.
abstract final class StockOutApi {
  static Future<List<Map<String, dynamic>>> getFarmStockOuts(
    String farmId,
  ) async {
    final resp = await ApiService._getWithAuth(
      '${ApiService.baseUrl}/api/v1/farms/$farmId/stock-outs',
    );
    _requireStockVoucherApi(resp, 'phiếu xuất kho');
    return ApiService._asMapList(ApiService._decodeUtf8OrThrow(resp));
  }

  /// Tạo phiếu ở trạng thái Draft. [details]: `{inventoryItemId, quantity, notes}` (id thiết bị phần cứng trong kho nền tảng).
  static Future<Map<String, dynamic>> create(
    String farmId, {
    required String? zoneId,
    required String notes,
    required List<Map<String, dynamic>> details,
    String? serviceRequestId,
  }) async => Map<String, dynamic>.from(
    ApiService._decodeUtf8OrThrow(
          await ApiService._postWithAuth(
            '${ApiService.baseUrl}/api/v1/farms/$farmId/stock-outs',
            {
              'zoneId': zoneId,
              'notes': notes,
              'details': details,
              'serviceRequestId': ?serviceRequestId,
            },
          ),
        )
        as Map,
  );

  /// Xóa phiếu (backend chỉ cho khi Bản nháp hoặc Đã hủy).
  static Future<void> delete(String farmId, String stockOutId) async {
    ApiService._decodeOrThrow(
      await ApiService._deleteWithAuth(
        '${ApiService.baseUrl}/api/v1/farms/$farmId/stock-outs/$stockOutId',
      ),
      ok: const {200, 204},
    );
  }

  /// Đổi trạng thái: `Pending` = gửi Admin duyệt. (Duyệt/Hoàn thành là việc của Admin trên web, app không gọi.)
  static Future<Map<String, dynamic>> setStatus(
    String farmId,
    String stockOutId,
    String status, {
    String? notes,
  }) async => Map<String, dynamic>.from(
    ApiService._decodeUtf8OrThrow(
          await ApiService._putWithAuth(
            '${ApiService.baseUrl}/api/v1/farms/$farmId/stock-outs/$stockOutId/status',
            {'status': status, 'notes': ?notes},
          ),
        )
        as Map,
  );
}

/// Đường dẫn không tồn tại trả 404 không có `detail`: đó là "máy chủ không hỗ trợ", không phải danh sách rỗng.
/// 404 có `detail` là máy chủ trả lời thật (vd. không thấy trang trại) và được báo như lỗi thường.
void _requireStockVoucherApi(http.Response? resp, String what) {
  if (resp == null || resp.statusCode != 404) return;
  Object? detail;
  try {
    detail = (jsonDecode(utf8.decode(resp.bodyBytes)) as Map)['detail'];
  } catch (_) {}
  if (detail == null) {
    throw Exception(
      'Máy chủ hiện không hỗ trợ $what. Hãy liên hệ quản trị viên.',
    );
  }
}
