part of '../contracts_depreciation_screen.dart';

extension _ContractsDepreciationScreenStateActions
    on _ContractsDepreciationScreenState {
  /// Zone thuộc trang trại đang xem (bộ lọc farm của màn hình, mặc định trang trại đang chọn).
  List<ZoneModel> _farmZones(FarmProvider provider) {
    // Ngữ cảnh Zone: chỉ Zone đang xem, không chọn được Zone khác.
    final locked = widget.lockedZone;
    if (locked != null) return [locked];
    final farmId = _selectedFarmId ?? provider.selectedFarmId;
    return provider.allZones.where((z) => z.farmId == farmId).toList();
  }

  Future<void> _showContractDetailsModal(ZoneContractModel contract) async {
    final changed = await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (_) => ZoneContractDetailScreen(contract: contract),
      ),
    );
    if (changed == true && mounted) _loadData();
  }

  Future<void> _showRenewContractDialog(ZoneContractModel contract) async {
    if (contract.canRenewPackage) {
      await showContractRenewalInfo(context, contract);
      if (mounted) await _loadData();
      return;
    }
    final provider = context.read<FarmProvider>();
    final zone = provider.allZones
        .where((z) => z.zoneId == contract.zoneId)
        .firstOrNull;
    if (zone == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Không xác định được Zone của hợp đồng.')),
      );
      return;
    }
    await Navigator.push<void>(
      context,
      MaterialPageRoute(
        builder: (_) => DeploymentRequestSendScreen(zoneId: zone.zoneId),
      ),
    );
    if (mounted) _loadData();
  }

  Future<void> _showCreateContractDialog(FarmProvider provider) async {
    if (!provider.canManageFarmStructure) return;
    final zone =
        widget.lockedZone ??
        _farmZones(
          provider,
        ).where((z) => z.zoneId == _selectedZoneId).firstOrNull ??
        _farmZones(provider).firstOrNull;
    if (zone == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Trang trại chưa có phân khu (Zone) để triển khai IoT.',
          ),
        ),
      );
      return;
    }
    await Navigator.push<void>(
      context,
      MaterialPageRoute(
        builder: (_) => DeploymentRequestSendScreen(zoneId: zone.zoneId),
      ),
    );
    if (mounted) _loadData();
  }

  Future<void> _showCreateDepreciationDialog(FarmProvider provider) async {
    final zones = _farmZones(provider);
    if (zones.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Trang trại chưa có Zone để trích khấu hao.'),
        ),
      );
      return;
    }
    // Danh sách đang hiện chỉ của Zone đang lọc; sheet cho chọn mọi Zone nên cần hồ sơ của cả trang trại.
    var existing = _depreciations;
    try {
      existing = await ContractApi.getDeviceDepreciations(
        farmId: _selectedFarmId,
      );
    } catch (_) {
      // Không tải được thì dùng danh sách đang có; máy chủ vẫn chặn trùng.
    }
    if (!mounted) return;
    final ok = await showCreateDepreciationSheet(
      context,
      zones: zones,
      deviceIdsWithDepreciation: existing.map((d) => d.deviceId).toSet(),
      initialZoneId: _selectedZoneId,
    );
    if (ok != true || !mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Đã thêm hồ sơ khấu hao.'),
        backgroundColor: Color(0xFF047857),
      ),
    );
    _loadData();
  }

  ZoneModel? _zoneForAction(String? zoneId) {
    final locked = widget.lockedZone;
    if (locked != null) return locked.zoneId == zoneId ? locked : null;
    final provider = context.read<FarmProvider>();
    return provider.allZones.where((zone) => zone.zoneId == zoneId).firstOrNull;
  }

  Future<void> _openSupportForm(
    String zoneId, {
    DeviceDepreciationModel? device,
    String? expansionContractNumber,
  }) async {
    final zone = _zoneForAction(zoneId);
    if (zone == null) return;
    final deviceLabel = device == null
        ? null
        : [
            device.deviceName,
            if (device.hardwareAddress.isNotEmpty) device.hardwareAddress,
          ].join(' · ');
    await Navigator.push<void>(
      context,
      MaterialPageRoute(
        builder: (_) => SupportRequestsScreen(
          zone: zone,
          openCreateForm: true,
          maintenanceDevice: deviceLabel,
          maintenanceDeviceId: device?.deviceId,
          expansionContractNumber: expansionContractNumber,
        ),
      ),
    );
    if (mounted) _loadData();
  }

  void _openIotEstimate(ZoneModel zone) {
    openZoneIotEstimate(context, zone);
  }
}
