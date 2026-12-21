part of '../api_service.dart';

/// Hợp đồng thuê Zone và khấu hao thiết bị.
abstract final class ContractApi {
  // ─── 17. Zone Contracts (Quản lý Hợp đồng thuê Zone) ──────────────────
  /// Lấy danh sách hợp đồng (có thể lọc theo farmId hoặc zoneId)
  static Future<List<ZoneContractModel>> getZoneContracts({
    String? farmId,
    String? zoneId,
  }) async {
    String url = '${ApiService.baseUrl}/api/v1/zone-contracts';
    if (zoneId != null) {
      url = '${ApiService.baseUrl}/api/v1/zones/$zoneId/contracts';
    } else if (farmId != null) {
      url = '${ApiService.baseUrl}/api/v1/farms/$farmId/zone-contracts';
    }
    return [
      for (final m in ApiService._listOf(
        ApiService._decodeUtf8OrThrow(await ApiService._getWithAuth(url)),
      ))
        ZoneContractModel.fromJson(m),
    ];
  }

  /// Xem chi tiết một hợp đồng (kèm thiết bị, lịch sử gia hạn, VAT/chiết khấu).
  static Future<ZoneContractModel> getZoneContractById(
    String contractId,
  ) async => ZoneContractModel.fromJson(
    ApiService._decodeUtf8OrThrow(
          await ApiService._getWithAuth(
            '${ApiService.baseUrl}/api/v1/zone-contracts/$contractId',
          ),
        )
        as Map<String, dynamic>,
  );

  /// Tạo hợp đồng mới cho Zone. Ném Exception với thông báo của backend khi bị từ chối.
  static Future<ZoneContractModel> createZoneContract(
    String zoneId,
    Map<String, dynamic> data,
  ) async => ZoneContractModel.fromJson(
    ApiService._decodeUtf8OrThrow(
          await ApiService._postWithAuth(
            '${ApiService.baseUrl}/api/v1/zones/$zoneId/contracts',
            data,
          ),
        )
        as Map<String, dynamic>,
  );

  /// Danh sách gói dịch vụ hợp đồng (dùng khi gia hạn gói cho Zone).
  static Future<List<Map<String, dynamic>>> getContractPackages({
    bool activeOnly = true,
  }) async {
    final url =
        '${ApiService.baseUrl}/api/v1/contract-packages?activeOnly=$activeOnly';
    return [
      for (final m in ApiService._listOf(
        ApiService._decodeUtf8OrThrow(await ApiService._getWithAuth(url)),
      ))
        Map<String, dynamic>.from(m),
    ];
  }

  /// Yêu cầu gia hạn gói dịch vụ (POST /zone-contracts/{id}/renew-package): lập hóa đơn thanh toán,
  /// thời hạn hợp đồng chỉ được cộng sau khi hóa đơn được thanh toán đủ.
  static Future<Map<String, dynamic>> requestPackageRenewal(
    String contractId, {
    required String contractPackageId,
    String? notes,
    String? paymentMethod,
  }) async =>
      ApiService._decodeUtf8OrThrow(
            await ApiService._postWithAuth(
              '${ApiService.baseUrl}/api/v1/zone-contracts/$contractId/renew-package',
              <String, dynamic>{
                'contractPackageId': contractPackageId,
                'notes': ?notes,
                'paymentMethod': ?paymentMethod,
              },
            ),
          )
          as Map<String, dynamic>;

  /// Cảnh báo hợp đồng sắp hết hạn (mặc định dùng cấu hình contract.expiry_warning_days trên server).
  static Future<List<ExpiringContractAlertModel>> getExpiringContracts({
    String? farmId,
    String? zoneId,
    int? daysThreshold,
  }) async {
    final params = <String>[
      if (daysThreshold != null && daysThreshold > 0)
        'daysThreshold=$daysThreshold',
      if (farmId != null) 'farmId=$farmId',
      if (zoneId != null) 'zoneId=$zoneId',
    ];
    final query = params.isEmpty ? '' : '?${params.join('&')}';
    final url = '${ApiService.baseUrl}/api/v1/zone-contracts/expiring$query';
    return [
      for (final m in ApiService._listOf(
        ApiService._decodeUtf8OrThrow(await ApiService._getWithAuth(url)),
      ))
        ExpiringContractAlertModel.fromJson(m),
    ];
  }

  // ─── 18. Device Depreciations (Khấu hao thiết bị) ─────────────────────
  /// Lấy danh sách khấu hao thiết bị theo Zone hoặc Farm
  static Future<List<DeviceDepreciationModel>> getDeviceDepreciations({
    String? zoneId,
    String? farmId,
  }) async {
    final String url;
    if (zoneId != null) {
      url = '${ApiService.baseUrl}/api/v1/zones/$zoneId/depreciations';
    } else if (farmId != null) {
      url = '${ApiService.baseUrl}/api/v1/farms/$farmId/depreciations';
    } else {
      return [];
    }
    return [
      for (final m in ApiService._listOf(
        ApiService._decodeUtf8OrThrow(await ApiService._getWithAuth(url)),
      ))
        DeviceDepreciationModel.fromJson(m),
    ];
  }

  /// Tạo hồ sơ khấu hao cho một thiết bị THẬT trong Zone (backend từ chối thiết bị ngoài Zone hoặc đã có hồ sơ).
  static Future<DeviceDepreciationModel> createDeviceDepreciation(
    String zoneId,
    Map<String, dynamic> data,
  ) async => DeviceDepreciationModel.fromJson(
    ApiService._decodeUtf8OrThrow(
          await ApiService._postWithAuth(
            '${ApiService.baseUrl}/api/v1/zones/$zoneId/depreciations',
            data,
          ),
        )
        as Map<String, dynamic>,
  );

  // ─── 19. Discount Codes (Mã giảm giá & Ưu đãi hợp đồng) ──────────────
  /// Lấy danh sách mã giảm giá đang hoạt động
  static Future<List<Map<String, dynamic>>> getDiscountCodes({
    bool activeOnly = true,
  }) async {
    final url =
        '${ApiService.baseUrl}/api/v1/discount-codes?activeOnly=$activeOnly';
    return [
      for (final m in ApiService._listOf(
        ApiService._decodeUtf8OrThrow(await ApiService._getWithAuth(url)),
      ))
        Map<String, dynamic>.from(m),
    ];
  }

  /// Kiểm tra tính hợp lệ của mã giảm giá với giá trị hợp đồng
  static Future<Map<String, dynamic>> validateDiscountCode({
    required String code,
    required double contractAmount,
  }) async {
    final url = '${ApiService.baseUrl}/api/v1/discount-codes/validate';
    final res = ApiService._decodeUtf8OrThrow(
      await ApiService._postWithAuth(url, {
        'code': code.trim().toUpperCase(),
        'contractAmount': contractAmount,
      }),
    );
    return Map<String, dynamic>.from(res as Map);
  }

  /// Tự động tìm mã giảm giá tối ưu nhất cho giá trị hợp đồng
  static Future<Map<String, dynamic>?> getBestDiscount(
    double contractAmount,
  ) async {
    final url =
        '${ApiService.baseUrl}/api/v1/discount-codes/best-applicable?contractAmount=$contractAmount';
    final res = ApiService._decodeUtf8OrThrow(
      await ApiService._getWithAuth(url),
    );
    if (res is Map) return Map<String, dynamic>.from(res);
    return null;
  }
}

/// Tham số nghiệp vụ hiện hành, giữ trong bộ nhớ; màn hình gọi [refresh] khi mở để lấy giá trị Admin vừa đổi.
abstract final class BusinessParametersStore {
  static BusinessParameters current = BusinessParameters.fallback;
  static DateTime? _lastRefresh;

  /// Lấy tham số từ server. Gọi lại trong vòng 1 phút thì dùng giá trị đang có (tránh mỗi lần làm mới màn hình lại gọi mạng);
  /// [force] bỏ qua khoảng nghỉ này.
  static Future<BusinessParameters> refresh({bool force = false}) async {
    final last = _lastRefresh;
    if (!force &&
        last != null &&
        DateTime.now().difference(last) < const Duration(minutes: 1)) {
      return current;
    }
    try {
      current = BusinessParameters.fromJson(
        ApiService._decodeUtf8OrThrow(
              await ApiService._getWithAuth(
                '${ApiService.baseUrl}/api/v1/platform/business-parameters',
              ),
            )
            as Map<String, dynamic>,
      );
      _lastRefresh = DateTime.now();
    } catch (_) {
      // Giữ giá trị gần nhất (hoặc mặc định) khi không gọi được server.
    }
    BusinessParameters.active = current;
    return current;
  }
}
