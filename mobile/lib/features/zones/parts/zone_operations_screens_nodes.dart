part of '../zone_operations_screens.dart';

// ═══════════════════════════════════════════════════════════════════════════
// 2. Node trong Zone: số đo theo từng node + vị trí GIS (sửa hàng loạt cho Owner/KTV)
// ═══════════════════════════════════════════════════════════════════════════
class ZoneNodesScreen extends StatelessWidget {
  final String zoneId;
  final String zoneName;

  /// Cho phép sửa toạ độ (Owner/Technician). Farmer chỉ xem.
  final bool canEditLocations;
  final String? deploymentRequestId;
  final String? serviceRequestId;

  const ZoneNodesScreen({
    super.key,
    required this.zoneId,
    required this.zoneName,
    this.canEditLocations = false,
    this.deploymentRequestId,
    this.serviceRequestId,
  });

  static const _paramVi = {
    'SoilMoisture': 'Độ ẩm đất',
    'Temperature': 'Nhiệt độ',
    'AirHumidity': 'Độ ẩm KK',
    'LightIntensity': 'Ánh sáng',
    'Ph': 'pH',
    'Ec': 'EC',
  };

  /// Số đo mới nhất (chỉ Owner/Nhân công được đọc) là tùy chọn: kỹ thuật viên bị chặn route này nhưng vẫn phải thấy và
  /// sửa được toạ độ node. Vị trí node lỗi thì vẫn báo lỗi như cũ.
  Future<(List<Map<String, dynamic>>, List<Map<String, dynamic>>, bool)>
  _load() async {
    var telemetryOk = true;
    final results = await Future.wait<List<Map<String, dynamic>>>([
      FarmApi.getLatestTelemetryByDevice(zoneId).catchError((Object _) {
        telemetryOk = false;
        return <Map<String, dynamic>>[];
      }),
      FarmApi.getDeviceMapLocations(zoneId),
    ]);
    return (results[0], results[1], telemetryOk);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.farmCanvas,
      appBar: AppBar(
        title: Text(
          'Thiết bị khu vực',
          style: const TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.bold,
            color: AppColors.ink,
          ),
        ),
        backgroundColor: AppColors.farmCanvas,
        foregroundColor: AppColors.ink,
        elevation: 0,
      ),
      body:
          _AsyncList<
            (List<Map<String, dynamic>>, List<Map<String, dynamic>>, bool)
          >(
            refreshInterval: const Duration(seconds: 5),
            key: ValueKey(zoneId),
            load: _load,
            builder: (context, data, reload) {
              final (devices, locations, telemetryOk) = data;
              final locById = {
                for (final l in locations) '${l['deviceId']}'.toLowerCase(): l,
              };
              final ids = <String>{
                ...devices.map((d) => '${d['deviceId']}'.toLowerCase()),
                ...locById.keys,
              }.toList();
              if (ids.isEmpty)
                return _empty(
                  'Khu vực chưa có thiết bị được gán.',
                  Icons.sensors_off,
                );
              final devById = {
                for (final d in devices) '${d['deviceId']}'.toLowerCase(): d,
              };
              return ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  Text(
                    zoneName,
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  const SizedBox(height: 12),
                  if (!telemetryOk)
                    const Padding(
                      padding: EdgeInsets.only(bottom: 12),
                      child: Text(
                        'Không tải được số đo thiết bị. Danh sách và vị trí vẫn có thể xem.',
                        style: TextStyle(
                          fontSize: 12,
                          color: _muted,
                          height: 1.4,
                        ),
                      ),
                    ),
                  if (canEditLocations)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: OutlinedButton.icon(
                        icon: const Icon(Icons.edit_location_alt_outlined),
                        label: const Text('Cập nhật toạ độ các node'),
                        onPressed: () async {
                          final saved = await Navigator.push<bool>(
                            context,
                            MaterialPageRoute(
                              builder: (_) => _EditNodeLocationsScreen(
                                zoneId: zoneId,
                                // Gồm cả node chưa có toạ độ để nhập lần đầu.
                                locations: [
                                  ...locations,
                                  for (final d in devices)
                                    if (!locById.containsKey(
                                      '${d['deviceId']}'.toLowerCase(),
                                    ))
                                      d,
                                ],
                                deploymentRequestId: deploymentRequestId,
                                serviceRequestId: serviceRequestId,
                              ),
                            ),
                          );
                          if (saved == true) await reload();
                        },
                      ),
                    ),
                  for (final id in ids) _nodeCard(devById[id], locById[id]),
                ],
              );
            },
          ),
    );
  }

  Widget _nodeCard(Map<String, dynamic>? d, Map<String, dynamic>? loc) {
    final addr = d?['hardwareAddress'] ?? loc?['hardwareAddress'] ?? '—';
    final type = d?['deviceType'] ?? loc?['deviceType'] ?? '';
    final status = '${loc?['status'] ?? d?['status'] ?? ''}';
    final battery = d?['batteryLevel'] ?? loc?['batteryLevel'];
    final rssi = d?['rssi'] ?? loc?['rssi'];
    final metrics = (d?['metrics'] as List? ?? const []).cast<Map>();
    final lat = (loc?['latitude'] as num?)?.toDouble();
    final lng = (loc?['longitude'] as num?)?.toDouble();
    final sensor = type == 'SensorNode';
    final actuator = type == 'ActuatorNode';
    final title = loc?['deviceName']?.toString().trim();
    final name = title == null || title.isEmpty ? '$addr' : title;
    final (statusText, statusColor, statusBackground) = switch (status
        .toLowerCase()) {
      'online' => (
        'Đang kết nối',
        const Color(0xFF065F46),
        const Color(0xFFECFDF5),
      ),
      'offline' => (
        'Mất kết nối',
        const Color(0xFF991B1B),
        const Color(0xFFFEF2F2),
      ),
      'maintenancerequired' => (
        'Cần bảo trì',
        const Color(0xFF92400E),
        const Color(0xFFFFFBEB),
      ),
      _ => ('Chưa rõ kết nối', _muted, const Color(0xFFF1F5F9)),
    };
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(actuator ? Icons.tune : Icons.sensors, color: _green),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  name,
                  style: const TextStyle(
                    color: _ink,
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            [
              sensor
                  ? 'Node cảm biến'
                  : actuator
                  ? 'Node điều khiển'
                  : 'Thiết bị',
              if (name != '$addr' && addr != '—') '$addr',
            ].join(' · '),
            style: const TextStyle(fontSize: 12, color: _muted),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 10,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              DecoratedBox(
                decoration: BoxDecoration(
                  color: statusBackground,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 4,
                  ),
                  child: Text(
                    statusText,
                    style: TextStyle(
                      color: statusColor,
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
              if (battery != null)
                Text(
                  'Pin $battery%',
                  style: const TextStyle(fontSize: 12, color: _muted),
                ),
              if (rssi != null)
                Text(
                  'Tín hiệu $rssi dBm',
                  style: const TextStyle(fontSize: 12, color: _muted),
                ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              const Icon(Icons.location_on_outlined, size: 16, color: _muted),
              const SizedBox(width: 4),
              Expanded(
                child: Text(
                  lat != null && lng != null
                      ? '${lat.toStringAsFixed(6)}, ${lng.toStringAsFixed(6)}'
                      : 'Chưa có tọa độ',
                  style: const TextStyle(fontSize: 12, color: _muted),
                ),
              ),
            ],
          ),
          if (metrics.isNotEmpty) ...[
            const Divider(height: 20),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final m in metrics)
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 5,
                    ),
                    decoration: BoxDecoration(
                      color: m['isFresh'] == true
                          ? const Color(0xFFECFDF5)
                          : const Color(0xFFFFFBEB),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      '${_paramVi['${m['parameterCode']}'] ?? m['parameterCode']}: ${m['value']} ${m['unit'] ?? ''}'
                      '${m['isFresh'] == false ? ' · Số đo cũ' : ''}',
                      style: const TextStyle(fontSize: 12, color: _ink),
                    ),
                  ),
              ],
            ),
          ] else if (sensor && d != null)
            const Padding(
              padding: EdgeInsets.only(top: 8),
              child: Text(
                'Chưa có số đo.',
                style: TextStyle(fontSize: 12, color: _muted),
              ),
            ),
        ],
      ),
    );
  }
}

class _EditNodeLocationsScreen extends StatefulWidget {
  final String zoneId;
  final List<Map<String, dynamic>> locations;
  final String? deploymentRequestId;
  final String? serviceRequestId;
  const _EditNodeLocationsScreen({
    required this.zoneId,
    required this.locations,
    this.deploymentRequestId,
    this.serviceRequestId,
  });
  @override
  State<_EditNodeLocationsScreen> createState() =>
      _EditNodeLocationsScreenState();
}

class _EditNodeLocationsScreenState extends State<_EditNodeLocationsScreen> {
  late final List<
    (Map<String, dynamic>, TextEditingController, TextEditingController)
  >
  _rows = [
    for (final l in widget.locations)
      (
        l,
        TextEditingController(text: l['latitude']?.toString() ?? ''),
        TextEditingController(text: l['longitude']?.toString() ?? ''),
      ),
  ];
  bool _saving = false;

  @override
  void dispose() {
    for (final r in _rows) {
      r.$2.dispose();
      r.$3.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    final nodes = <Map<String, dynamic>>[];
    for (final (l, latC, lngC) in _rows) {
      if (latC.text.trim().isEmpty && lngC.text.trim().isEmpty) continue;
      final lat = double.tryParse(latC.text.trim().replaceAll(',', '.'));
      final lng = double.tryParse(lngC.text.trim().replaceAll(',', '.'));
      if (lat == null || lng == null || lat.abs() > 90 || lng.abs() > 180) {
        _toast(
          context,
          'Toạ độ của ${l['hardwareAddress']} không hợp lệ.',
          error: true,
        );
        return;
      }
      nodes.add({
        'deviceId': l['deviceId'],
        'latitude': lat,
        'longitude': lng,
        'batteryLevel': l['batteryLevel'],
        'rssi': l['rssi'],
        'hardwareAddress': l['hardwareAddress'],
        'deviceType': l['deviceType'],
        'deviceName': l['deviceName'],
        'locationSource': 'MobileManual',
      });
    }
    if (nodes.isEmpty) {
      _toast(context, 'Chưa nhập toạ độ cho node nào.', error: true);
      return;
    }
    setState(() => _saving = true);
    try {
      // Backend chỉ kiểm tra toạ độ hợp lệ, không kiểm tra nằm trong Zone: app phải chặn node ngoài ranh giới
      // (giống màn chấm node). Zone chưa có ranh giới thì không có gì để so.
      final polygon = (await FarmApi.getZone(widget.zoneId)).polygon;
      if (polygon != null && polygon.length >= 3) {
        final outside = [
          for (final n in nodes)
            if (!pointInPolygon(
              LatLng(
                (n['latitude'] as num).toDouble(),
                (n['longitude'] as num).toDouble(),
              ),
              polygon,
            ))
              '${n['deviceName'] ?? n['hardwareAddress']}',
        ];
        if (outside.isNotEmpty) {
          if (mounted) {
            _toast(
              context,
              'Toạ độ nằm ngoài ranh giới Zone: ${outside.join(', ')}. Hãy chọn điểm bên trong Zone.',
              error: true,
            );
          }
          return;
        }
      }
      await FarmApi.updateDeviceLocations(
        widget.zoneId,
        nodes,
        deploymentRequestId: widget.deploymentRequestId,
        serviceRequestId: widget.serviceRequestId,
      );
      if (!mounted) return;
      _toast(context, 'Đã lưu toạ độ ${nodes.length} node.');
      Navigator.pop(context, true);
    } catch (e) {
      if (mounted) _toast(context, _err(e), error: true);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Toạ độ node', style: TextStyle(fontSize: 15)),
      ),
      body: _rows.isEmpty
          ? const Center(
              child: Text(
                'Không có node nào để cập nhật.',
                style: TextStyle(color: _muted),
              ),
            )
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                for (final (l, latC, lngC) in _rows)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${l['deviceName'] ?? l['hardwareAddress']}',
                          style: const TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 13,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Row(
                          children: [
                            Expanded(
                              child: TextField(
                                controller: latC,
                                keyboardType:
                                    const TextInputType.numberWithOptions(
                                      decimal: true,
                                      signed: true,
                                    ),
                                decoration: const InputDecoration(
                                  labelText: 'Vĩ độ',
                                  isDense: true,
                                  border: OutlineInputBorder(),
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: TextField(
                                controller: lngC,
                                keyboardType:
                                    const TextInputType.numberWithOptions(
                                      decimal: true,
                                      signed: true,
                                    ),
                                decoration: const InputDecoration(
                                  labelText: 'Kinh độ',
                                  isDense: true,
                                  border: OutlineInputBorder(),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
              ],
            ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: FilledButton(
            onPressed: _saving || _rows.isEmpty ? null : _save,
            child: _saving
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: Colors.white,
                    ),
                  )
                : const Text('Lưu toạ độ'),
          ),
        ),
      ),
    );
  }
}
