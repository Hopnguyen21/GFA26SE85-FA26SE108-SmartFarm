import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../../core/models/models.dart';
import '../../../core/services/api_service.dart';
import '../../../core/utils/user_error.dart';
import '../../../core/widgets/section_card.dart';
import '../../contracts/contracts_depreciation_screen.dart';
import '../../contracts/zone_contract_actions.dart';
import '../../support/support_requests_screen.dart';

class ZoneDepreciationSection extends StatefulWidget {
  const ZoneDepreciationSection({
    super.key,
    required this.zone,
    this.onSupportRequestCreated,
  });

  final ZoneModel zone;
  final VoidCallback? onSupportRequestCreated;

  @override
  State<ZoneDepreciationSection> createState() =>
      _ZoneDepreciationSectionState();
}

class _ZoneDepreciationSectionState extends State<ZoneDepreciationSection> {
  final _currency = NumberFormat.currency(
    locale: 'vi_VN',
    symbol: '₫',
    decimalDigits: 0,
  );
  late Future<List<DeviceDepreciationModel>> _records = _load();

  Future<List<DeviceDepreciationModel>> _load() async {
    final zoneId = widget.zone.zoneId;
    final records = await ContractApi.getDeviceDepreciations(zoneId: zoneId);
    return records
        .where((record) => record.zoneId.toLowerCase() == zoneId.toLowerCase())
        .toList();
  }

  void _refresh() => setState(() {
    _records = _load();
  });

  Future<void> _openManagement() async {
    await Navigator.push<void>(
      context,
      MaterialPageRoute(
        builder: (_) => ContractsDepreciationScreen(
          lockedZone: widget.zone,
          initialTabIndex: 1,
        ),
      ),
    );
    if (mounted) _refresh();
  }

  void _requestMaintenance(DeviceDepreciationModel device) {
    Navigator.push<void>(
      context,
      MaterialPageRoute(
        builder: (_) => SupportRequestsScreen(
          zone: widget.zone,
          openCreateForm: true,
          maintenanceDevice: [
            device.deviceName,
            if (device.hardwareAddress.isNotEmpty) device.hardwareAddress,
          ].join(' · '),
          maintenanceDeviceId: device.deviceId,
          onRequestCreated: widget.onSupportRequestCreated,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return SectionCard(
      title: 'Tuổi thọ & khấu hao thiết bị',
      icon: Icons.memory_outlined,
      trailing: IconButton(
        tooltip: 'Tải lại khấu hao',
        onPressed: _refresh,
        icon: const Icon(Icons.refresh, size: 20),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          FutureBuilder<List<DeviceDepreciationModel>>(
            future: _records,
            builder: (context, snapshot) {
              if (snapshot.connectionState != ConnectionState.done) {
                return const LinearProgressIndicator(minHeight: 2);
              }
              if (snapshot.hasError) {
                return Text(
                  'Không tải được khấu hao. ${userFacingError(snapshot.error!)}',
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                );
              }
              final records = snapshot.data!;
              if (records.isEmpty) {
                return const Text('Zone chưa có hồ sơ khấu hao.');
              }
              return Column(
                children: [
                  for (final device in records) _buildDevice(context, device),
                ],
              );
            },
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(minimumSize: const Size(0, 48)),
                onPressed: _openManagement,
                icon: const Icon(Icons.list_alt_outlined, size: 18),
                label: const Text('Quản lý hồ sơ khấu hao'),
              ),
              TextButton.icon(
                style: TextButton.styleFrom(minimumSize: const Size(0, 48)),
                onPressed: () => openZoneIotEstimate(context, widget.zone),
                icon: const Icon(Icons.hub_outlined, size: 18),
                label: const Text('Dự toán mạng tổ ong'),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildDevice(BuildContext context, DeviceDepreciationModel device) {
    final theme = Theme.of(context);
    final remaining = device.remainingMonths > 0
        ? 'Còn ${device.remainingMonths} tháng khấu hao'
        : 'Đã trích hết khấu hao';

    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 4),
      decoration: BoxDecoration(
        color: const Color(0xFFF8FAFC),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            device.deviceName,
            style: theme.textTheme.titleSmall?.copyWith(
              fontWeight: FontWeight.bold,
            ),
          ),
          if (device.hardwareAddress.isNotEmpty &&
              !device.deviceName.contains(device.hardwareAddress))
            Text(device.hardwareAddress, style: theme.textTheme.bodySmall),
          const SizedBox(height: 10),
          Text(remaining, style: theme.textTheme.bodySmall),
          const SizedBox(height: 6),
          LinearProgressIndicator(
            value: device.progressPercentage,
            semanticsLabel: 'Tiến độ khấu hao',
            borderRadius: BorderRadius.circular(8),
          ),
          const SizedBox(height: 10),
          Text(
            'Giá trị còn lại ${_currency.format(device.currentBookValueVnd)}',
            style: theme.textTheme.bodyMedium?.copyWith(
              fontWeight: FontWeight.bold,
            ),
          ),
          TextButton.icon(
            style: TextButton.styleFrom(minimumSize: const Size(0, 48)),
            onPressed: device.deviceId.isEmpty
                ? null
                : () => _requestMaintenance(device),
            icon: const Icon(Icons.build_outlined, size: 16),
            label: const Text('Yêu cầu bảo trì / thay thế'),
          ),
        ],
      ),
    );
  }
}
