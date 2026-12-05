import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../../core/models/models.dart';
import '../../../core/services/api_service.dart';
import '../../../core/utils/user_error.dart';
import '../../contracts/contracts_depreciation_screen.dart';
import '../../contracts/zone_contract_actions.dart';
import '../../support/support_requests_screen.dart';

class ZoneDepreciationSection extends StatefulWidget {
  const ZoneDepreciationSection({super.key, required this.zone});

  final ZoneModel zone;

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

  void _refresh() => setState(() => _records = _load());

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
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(
                  Icons.memory_outlined,
                  size: 18,
                  color: Color(0xFF047857),
                ),
                const SizedBox(width: 8),
                const Expanded(
                  child: Text(
                    'Tuổi thọ & khấu hao thiết bị',
                    style: TextStyle(fontWeight: FontWeight.bold),
                  ),
                ),
                IconButton(
                  tooltip: 'Tải lại khấu hao',
                  onPressed: _refresh,
                  icon: const Icon(Icons.refresh, size: 18),
                ),
              ],
            ),
            FutureBuilder<List<DeviceDepreciationModel>>(
              future: _records,
              builder: (context, snapshot) {
                if (snapshot.connectionState != ConnectionState.done) {
                  return const LinearProgressIndicator(minHeight: 2);
                }
                if (snapshot.hasError) {
                  return Text(
                    'Không tải được khấu hao. ${userFacingError(snapshot.error!)}',
                  );
                }
                final records = snapshot.data!;
                if (records.isEmpty)
                  return const Text('Zone chưa có hồ sơ khấu hao.');
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    for (final device in records) ...[
                      const Divider(),
                      Text(
                        device.deviceName,
                        style: const TextStyle(fontWeight: FontWeight.bold),
                      ),
                      if (device.hardwareAddress.isNotEmpty)
                        Text(device.hardwareAddress),
                      Text(
                        device.remainingMonths > 0
                            ? 'Còn ${device.remainingMonths} tháng khấu hao'
                            : 'Đã trích hết khấu hao',
                      ),
                      Text(
                        'Giá trị còn lại ${_currency.format(device.currentBookValueVnd)}',
                      ),
                      TextButton.icon(
                        onPressed: device.deviceId.isEmpty
                            ? null
                            : () => _requestMaintenance(device),
                        icon: const Icon(Icons.build_outlined, size: 16),
                        label: const Text('Yêu cầu bảo trì / thay thế'),
                      ),
                    ],
                  ],
                );
              },
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              children: [
                OutlinedButton(
                  onPressed: _openManagement,
                  child: const Text('Quản lý hồ sơ khấu hao'),
                ),
                OutlinedButton(
                  onPressed: () => openZoneIotEstimate(context, widget.zone),
                  child: const Text('Dự toán mạng tổ ong'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
