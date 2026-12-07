part of '../api_service.dart';

/// Cổng thanh toán trực tuyến tự động PayOS / VietQR (`/api/v1/payments/payos`).
abstract final class PaymentApi {
  /// Khởi tạo liên kết thanh toán và mã VietQR cho một hóa đơn
  static Future<PayOSPaymentLinkModel> createBillPayment(
    String billId, {
    double? amount,
    String? returnUrl,
    String? cancelUrl,
  }) async {
    final resp = await ApiService._postWithAuth(
      '${ApiService.baseUrl}/api/v1/payments/payos/create-bill-payment/$billId',
      {
        if (amount != null && amount > 0) 'amount': amount,
        'returnUrl': ?returnUrl,
        'cancelUrl': ?cancelUrl,
      },
    );

    if (resp == null || resp.statusCode != 200) {
      throw Exception(ApiService._apiErrorMessage(resp));
    }

    final data =
        jsonDecode(utf8.decode(resp.bodyBytes)) as Map<String, dynamic>;
    final resultData = data['value'] is Map
        ? data['value'] as Map<String, dynamic>
        : data;
    return PayOSPaymentLinkModel.fromJson(resultData);
  }

  /// Khởi tạo liên kết thanh toán và mã VietQR PayOS thật cho cọc 30% (`DEPOSIT_30`) hoặc nghiệm thu 70% (`FINAL_70`).
  static Future<PayOSPaymentLinkModel> createServiceRequestPayment(
    String serviceRequestId, {
    required String stage,
    String? returnUrl,
    String? cancelUrl,
  }) async {
    final resp = await ApiService._postWithAuth(
      '${ApiService.baseUrl}/api/v1/payments/payos/create-service-request-payment/$serviceRequestId',
      {
        'stage': stage,
        'returnUrl': ?returnUrl,
        'cancelUrl': ?cancelUrl,
      },
    );

    if (resp == null || resp.statusCode != 200) {
      throw Exception(ApiService._apiErrorMessage(resp));
    }

    final data =
        jsonDecode(utf8.decode(resp.bodyBytes)) as Map<String, dynamic>;
    final resultData = data['value'] is Map
        ? data['value'] as Map<String, dynamic>
        : data;
    return PayOSPaymentLinkModel.fromJson(resultData);
  }

  /// Kiểm tra trạng thái thanh toán từ PayOS theo orderCode (tự động đồng bộ hóa đơn)
  static Future<PayOSPaymentStatusModel> checkPayOSStatus(int orderCode) async {
    final resp = await ApiService._getWithAuth(
      '${ApiService.baseUrl}/api/v1/payments/payos/check-status/$orderCode',
    );

    if (resp == null || resp.statusCode != 200) {
      throw Exception(ApiService._apiErrorMessage(resp));
    }

    final data =
        jsonDecode(utf8.decode(resp.bodyBytes)) as Map<String, dynamic>;
    final resultData = data['value'] is Map
        ? data['value'] as Map<String, dynamic>
        : data;
    return PayOSPaymentStatusModel.fromJson(resultData);
  }

  /// Yêu cầu backend kiểm tra lại trạng thái giao dịch với PayOS.
  static Future<PayOSPaymentStatusModel> confirmManualPayOS(
    int orderCode,
  ) async {
    final resp = await ApiService._postWithAuth(
      '${ApiService.baseUrl}/api/v1/payments/payos/confirm-manual/$orderCode',
      {},
    );

    if (resp == null || resp.statusCode != 200) {
      throw Exception(ApiService._apiErrorMessage(resp));
    }

    final data =
        jsonDecode(utf8.decode(resp.bodyBytes)) as Map<String, dynamic>;
    final resultData = data['value'] is Map
        ? data['value'] as Map<String, dynamic>
        : data;
    return PayOSPaymentStatusModel.fromJson(resultData);
  }

  /// Lấy danh sách lịch sử giao dịch PayOS theo hóa đơn
  static Future<List<PayOSTransactionModel>> getTransactions(
    String billId,
  ) async {
    final resp = await ApiService._getWithAuth(
      '${ApiService.baseUrl}/api/v1/payments/payos/transactions/$billId',
    );

    if (resp == null || resp.statusCode != 200) {
      throw Exception(ApiService._apiErrorMessage(resp));
    }

    final raw = jsonDecode(utf8.decode(resp.bodyBytes));
    final List list = raw is List
        ? raw
        : (raw is Map && raw['value'] is List ? raw['value'] as List : []);
    return list
        .whereType<Map<String, dynamic>>()
        .map(PayOSTransactionModel.fromJson)
        .toList();
  }
}
