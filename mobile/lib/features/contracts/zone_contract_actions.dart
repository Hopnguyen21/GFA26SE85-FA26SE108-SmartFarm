import 'package:flutter/material.dart';
import '../../core/models/models.dart';
import 'zone_contract_forms.dart';
import '../zones/honeycomb_estimate.dart' show convexHullPerimeterM;
import '../zones/widgets/zone_iot_plan_tab.dart';

Future<void> showContractRenewalInfo(
  BuildContext context,
  ZoneContractModel contract,
) async {
  await showRenewalSheet(context, contract);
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
