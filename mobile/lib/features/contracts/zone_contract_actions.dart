import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import '../../core/models/models.dart';
import '../zones/honeycomb_estimate.dart' show convexHullPerimeterM;
import '../zones/widgets/zone_iot_plan_tab.dart';

Future<void> showContractRenewalInfo(
  BuildContext context,
  ZoneContractModel contract,
) async {
  final end = DateTime.tryParse(contract.endDate);
  final expiry = end == null
      ? contract.endDate
      : DateFormat('dd/MM/yyyy').format(end);
  final message =
      'Đề nghị gia hạn hợp đồng #${contract.contractNumber}, hết hạn ngày $expiry.';
  final copy = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: const Text('Thông tin gia hạn'),
      scrollable: true,
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Hợp đồng #${contract.contractNumber}',
            style: Theme.of(context).textTheme.titleSmall,
          ),
          const SizedBox(height: 4),
          Text('Hết hạn: $expiry'),
          const SizedBox(height: 12),
          const Text('Sao chép nội dung để gửi cho đơn vị cung cấp dịch vụ.'),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: const Text('Đóng'),
        ),
        FilledButton.icon(
          onPressed: () => Navigator.pop(context, true),
          icon: const Icon(Icons.copy_outlined),
          label: const Text('Sao chép nội dung'),
        ),
      ],
    ),
  );
  if (copy != true || !context.mounted) return;
  await Clipboard.setData(ClipboardData(text: message));
  if (!context.mounted) return;
  ScaffoldMessenger.of(context).showSnackBar(
    const SnackBar(content: Text('Đã sao chép nội dung gia hạn.')),
  );
}

void openZoneIotEstimate(BuildContext context, ZoneModel zone) {
  final polygon = zone.polygon;
  Navigator.push<void>(
    context,
    MaterialPageRoute(
      builder: (_) => Scaffold(
        appBar: AppBar(title: Text('Triển khai IoT · ${zone.name}')),
        body: ZoneIotPlanTab(
          zoneId: zone.zoneId,
          farmId: zone.farmId,
          zoneName: zone.name,
          areaM2: zone.areaM2,
          cropName: zone.currentCrop,
          perimeterM: polygon == null
              ? null
              : convexHullPerimeterM([
                  for (final point in polygon)
                    (lat: point.latitude, lng: point.longitude),
                ]),
        ),
      ),
    ),
  );
}
