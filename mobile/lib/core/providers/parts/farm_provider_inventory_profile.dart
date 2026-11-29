part of '../farm_provider.dart';

extension FarmProviderInventoryProfile on FarmProvider {
  Future<String?> _inventoryCall(Future<void> Function() call) async {
    try {
      await call();
      await _loadInventoryAndRules();
      _notify();
      return null;
    } catch (e) {
      return userFacingError(e);
    }
  }

  Future<String?> addInventoryItem({
    required String materialName,
    required String category,
    required double quantity,
    required String unit,
    required double minimumStock,
  }) => _inventoryCall(
    () => TaskApi.createInventoryItem(_selectedFarmId, {
      'name': materialName,
      'materialType': switch (category) {
        'SEED' => 'Seed',
        'FERTILIZER' => 'Fertilizer',
        'PESTICIDE' => 'Pesticide',
        _ => 'Tool',
      },
      'unit': unit,
      'lowStockThreshold': minimumStock,
      'initialQuantity': quantity,
    }),
  );

  Future<String?> receiveStock(String itemId, double quantity) =>
      _inventoryCall(
        () => TaskApi.receiveInventory(_selectedFarmId, itemId, quantity),
      );

  Future<String?> issueStock(String itemId, double quantity, String zoneId) =>
      _inventoryCall(
        () => TaskApi.issueInventory(_selectedFarmId, itemId, quantity, zoneId),
      );

  /// Xóa toàn bộ dữ liệu phiên khi đăng xuất (Clean state on logout)
  void resetState() {
    _isApiConnected = false;
    _chatMessages.clear();
    _schedules.clear();
    _alerts.clear();
    _tasks.clear();
    _notifications.clear();
    _notificationsError = null;
    _telemetryMisses.clear();
    _telemetryOkAt.clear();
    _clearSeedData();
    _selectedFarmId = '';
    _syncError = null;
    _selectedFieldId = null;
    _selectedZoneIndex = 0;
    _notify();
  }

  /// Gắn ảnh đã tải lên vào hồ sơ. Chỉ trả true khi máy chủ trả về đúng ảnh đó.
  Future<bool> updateAvatar(String avatarUrl) async {
    // Đọc hồ sơ mới nhất để không ghi đè họ tên/số điện thoại bằng dữ liệu cũ trên máy.
    final current = await AccountApi.getMe();
    if (current == null) return false;
    final updated = await AccountApi.updateProfile(
      '${current['fullName'] ?? ''}',
      current['phone']?.toString(),
      avatarUrl: avatarUrl,
    );
    if (updated == null || updated['avatarUrl'] != avatarUrl) return false;
    _me = updated;
    _notify();
    return true;
  }

  Future<bool> updateProfile({required String fullName, String? phone}) async {
    final updated = await AccountApi.updateProfile(fullName, phone);
    if (updated != null) {
      _me = updated;
      _notify();
      return true;
    }
    return false;
  }
}
