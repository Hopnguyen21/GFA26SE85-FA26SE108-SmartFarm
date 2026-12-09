import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart' hide Path;
import 'package:provider/provider.dart';
import '../../core/models/models.dart';
import '../../core/providers/farm_provider.dart';
import '../../core/services/api_service.dart';
import '../../core/services/offline_gis_cache_service.dart';
import '../../core/widgets/mini_gis_map_picker.dart';
import '../../core/utils/haptics.dart';
import '../zones/zone_detail_screen.dart';

/// Bản đồ GIS hiển thị ranh giới Thửa đất/Zone THẬT lấy từ backend (không có dữ liệu mẫu).
/// Node đã chấm toạ độ được vẽ từ GET /zones/{id}/devices/map-locations (mất mạng thì dùng bản lưu đệm, có ghi chú).
class GISMapScreen extends StatefulWidget {
  const GISMapScreen({super.key});

  @override
  State<GISMapScreen> createState() => _GISMapScreenState();
}

class _GISMapScreenState extends State<GISMapScreen> {
  final MapController _mapController = MapController();
  String _mapType = 'osm';
  String? _selectedZoneId;
  String? _selectedFieldId;

  static const LatLng _fallbackCenter = LatLng(16.0, 106.0);

  // Node thiết bị đã chấm toạ độ (GET /zones/{id}/devices/map-locations) của mọi Zone có ranh giới.
  List<MapNodeMarker> _nodes = const [];
  String _nodesKey = '';
  bool _nodesFailed = false;

  @override
  void dispose() {
    _mapController.dispose();
    super.dispose();
  }

  /// Tải node khi danh sách Zone có ranh giới đổi; lỗi/không có quyền thì bản đồ vẫn hiện ranh giới, chỉ báo "chưa tải được node".
  void _syncNodes(List<ZoneModel> zones) {
    final key = zones.map((z) => z.zoneId).join(',');
    if (key == _nodesKey) return;
    _nodesKey = key;
    () async {
      var failed = false;
      final results = await Future.wait(
        zones.map((z) async {
          try {
            final locs = await FarmApi.getDeviceMapLocations(z.zoneId);
            if (locs.isNotEmpty) {
              await OfflineGisCacheService.cacheZoneNodes(z.zoneId, locs);
            }
            return locs;
          } catch (_) {
            failed = true;
            final cached = await OfflineGisCacheService.getCachedZoneNodes(
              z.zoneId,
            );
            if (cached != null && cached.isNotEmpty) {
              return cached;
            }
            return const <Map<String, dynamic>>[];
          }
        }),
      );
      final all = <MapNodeMarker>[];
      for (final rows in results) {
        for (final r in rows) {
          final m = MapNodeMarker.fromJson(r);
          if (m != null) all.add(m);
        }
      }
      if (mounted && key == _nodesKey) {
        setState(() {
          _nodes = all;
          _nodesFailed = failed;
        });
      }
    }();
  }

  String _tileUrl() {
    switch (_mapType) {
      case 'satellite':
        return 'https://mt1.google.com/vt/lyrs=y&x={x}&y={y}&z={z}';
      case 'street':
        return 'https://mt1.google.com/vt/lyrs=m&x={x}&y={y}&z={z}';
      default:
        return 'https://tile.openstreetmap.org/{z}/{x}/{y}.png';
    }
  }

  bool _inPolygon(LatLng p, List<LatLng> poly) {
    var inside = false;
    for (int i = 0, j = poly.length - 1; i < poly.length; j = i++) {
      if (((poly[i].latitude > p.latitude) !=
              (poly[j].latitude > p.latitude)) &&
          (p.longitude <
              (poly[j].longitude - poly[i].longitude) *
                      (p.latitude - poly[i].latitude) /
                      (poly[j].latitude - poly[i].latitude) +
                  poly[i].longitude)) {
        inside = !inside;
      }
    }
    return inside;
  }

  /// Mọi đỉnh của Field/Zone có ranh giới hợp lệ của Trang trại hiện tại, dùng để căn khung bản đồ ôm trọn toàn bộ.
  List<LatLng> _allPoints(FarmProvider p) {
    final farmId = p.currentFarm.farmId;
    final fList = farmId.isNotEmpty
        ? p.fields.where((f) => f.farmId == farmId)
        : p.fields;
    final zList = farmId.isNotEmpty
        ? p.allZones.where((z) => z.farmId == farmId)
        : p.allZones;
    return [...fList.map((f) => f.polygon), ...zList.map((z) => z.polygon)]
        .whereType<List<LatLng>>()
        .where((x) => x.length >= 3)
        .expand((x) => x)
        .toList();
  }

  /// Tâm bản đồ: toạ độ trang trại nếu có, nếu không thì tâm đa giác đầu tiên của trang trại, cuối cùng là toàn quốc.
  (LatLng, double) _initialView(FarmProvider p) {
    final farm = p.currentFarm;
    final farmId = farm.farmId;
    final fList = farmId.isNotEmpty
        ? p.fields.where((f) => f.farmId == farmId)
        : p.fields;
    final zList = farmId.isNotEmpty
        ? p.allZones.where((z) => z.farmId == farmId)
        : p.allZones;
    final allPolys = [
      ...fList.map((f) => f.polygon),
      ...zList.map((z) => z.polygon),
    ].whereType<List<LatLng>>().where((x) => x.isNotEmpty).toList();
    if (allPolys.isNotEmpty) {
      final pts = allPolys.expand((x) => x).toList();
      final lat =
          pts.map((e) => e.latitude).reduce((a, b) => a + b) / pts.length;
      final lng =
          pts.map((e) => e.longitude).reduce((a, b) => a + b) / pts.length;
      return (LatLng(lat, lng), 16);
    }
    if (farm.latitude != 0 || farm.longitude != 0)
      return (LatLng(farm.latitude, farm.longitude), 15);
    return (_fallbackCenter, 5);
  }

  /// Tâm polygon để đặt nhãn.
  LatLng _centroid(List<LatLng> pts) {
    final lat = pts.map((e) => e.latitude).reduce((a, b) => a + b) / pts.length;
    final lng =
        pts.map((e) => e.longitude).reduce((a, b) => a + b) / pts.length;
    return LatLng(lat, lng);
  }

  /// Vị trí đặt các nhãn được vẽ (khoá `z:zoneId`, `f:fieldId`) sao cho không nhãn nào đè lên nhãn khác.
  /// Khi chọn 1 Zone hoặc 1 Thửa đất: chỉ hiện nhãn của đối tượng đang chọn để bản đồ luôn thoáng.
  /// Nhãn Thửa đất (tên + diện tích) bị Zone che ở tâm thì dời về phía một đỉnh còn trống.
  Map<String, LatLng> _visibleLabels(
    MapCamera camera,
    List<ZoneModel> zones,
    List<FieldModel> fields,
  ) {
    final shown = <String, LatLng>{};
    final kept = <Rect>[];

    void place(String id, List<LatLng> anchors, double width, double height) {
      for (final anchor in anchors) {
        final box = Rect.fromCenter(
          center: camera.latLngToScreenOffset(anchor),
          width: width + 20,
          height: height + 12,
        );
        if (kept.any(box.overlaps)) continue;
        kept.add(box);
        shown[id] = anchor;
        return;
      }
    }

    // Nếu đang chọn Zone: Ưu tiên đặt nhãn Zone được chọn trước với kích thước nổi bật
    if (_selectedZoneId != null) {
      final selected = zones.where((z) => z.zoneId == _selectedZoneId).toList();
      if (selected.isNotEmpty && selected.first.polygon != null && selected.first.polygon!.isNotEmpty) {
        place('z:${selected.first.zoneId}', [_centroid(selected.first.polygon!)], 96, 20);
      }
      // Khi chọn: vẫn cho phép các zone khác hiển thị nhãn nếu không bị đè/trùng toạ độ
      for (final z in zones) {
        if (z.zoneId == _selectedZoneId || z.polygon == null || z.polygon!.isEmpty) continue;
        place('z:${z.zoneId}', [_centroid(z.polygon!)], 68, 16);
      }
    } else if (_selectedFieldId != null) {
      final selected = fields.where((f) => f.fieldId == _selectedFieldId).toList();
      if (selected.isNotEmpty && selected.first.polygon != null && selected.first.polygon!.isNotEmpty) {
        place('f:${selected.first.fieldId}', [_centroid(selected.first.polygon!)], 110, 30);
      }
    } else {
      // Khi chưa chọn: Đặt nhãn Zone với khoảng cách an toàn, tránh chồng chéo
      for (final z in zones) {
        if (z.polygon == null || z.polygon!.isEmpty) continue;
        place('z:${z.zoneId}', [_centroid(z.polygon!)], 68, 16);
      }
      for (final f in fields) {
        if (f.polygon == null || f.polygon!.isEmpty) continue;
        final c = _centroid(f.polygon!);
        final corners = [...f.polygon!]
          ..sort((a, b) => a.latitude.compareTo(b.latitude));
        place(
          'f:${f.fieldId}',
          [
            c,
            for (final v in corners)
              LatLng(
                c.latitude + (v.latitude - c.latitude) * 0.65,
                c.longitude + (v.longitude - c.longitude) * 0.65,
              ),
          ],
          110,
          30,
        );
      }
    }

    return shown;
  }

  /// 10607.72 → "10.608 m²"; chưa có số liệu thì "—".
  String _areaText(double areaM2) => areaM2 > 0
      ? '${areaM2.round().toString().replaceAllMapped(RegExp(r'\B(?=(\d{3})+(?!\d))'), (_) => '.')} m²'
      : '—';

  /// Thửa đất nhỏ nhất chứa điểm chạm (các thửa có thể lồng/chồng nhau).
  FieldModel? _fieldAt(LatLng point, List<FieldModel> fields) {
    final hits = fields.where((f) => _inPolygon(point, f.polygon!)).toList()
      ..sort((a, b) => a.areaM2.compareTo(b.areaM2));
    return hits.isEmpty ? null : hits.first;
  }

  void _fitAll(List<LatLng> allPoints, LatLng fallbackCenter) {
    AppHaptics.light();
    try {
      if (allPoints.length >= 3) {
        _mapController.fitCamera(
          CameraFit.coordinates(
            coordinates: allPoints,
            padding: const EdgeInsets.all(56),
            maxZoom: 18,
          ),
        );
      } else {
        _mapController.move(fallbackCenter, 15);
      }
    } catch (_) {}
  }

  void _zoomIn() {
    AppHaptics.light();
    try {
      _mapController.move(
        _mapController.camera.center,
        _mapController.camera.zoom + 1,
      );
    } catch (_) {}
  }

  void _zoomOut() {
    AppHaptics.light();
    try {
      _mapController.move(
        _mapController.camera.center,
        _mapController.camera.zoom - 1,
      );
    } catch (_) {}
  }

  void _showFarmSelector(BuildContext context, FarmProvider provider) {
    AppHaptics.light();
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (ctx) => Container(
        padding: EdgeInsets.fromLTRB(
          16,
          16,
          16,
          16 + MediaQuery.of(ctx).padding.bottom,
        ),
        decoration: const BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Center(
              child: Container(
                width: 36,
                height: 4,
                margin: const EdgeInsets.only(bottom: 12),
                decoration: BoxDecoration(
                  color: const Color(0xFFCBD5E1),
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 4, vertical: 4),
              child: Text(
                'Chọn Trang Trại Hiển Thị',
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.bold,
                  color: Color(0xFF0F172A),
                ),
              ),
            ),
            const SizedBox(height: 8),
            Flexible(
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    for (final f in provider.farms)
                      ListTile(
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 8,
                        ),
                        leading: Icon(
                          Icons.eco,
                          color: f.farmId == provider.currentFarm.farmId
                              ? const Color(0xFF10B981)
                              : const Color(0xFF94A3B8),
                        ),
                        title: Text(
                          f.name,
                          style: TextStyle(
                            fontWeight: f.farmId == provider.currentFarm.farmId
                                ? FontWeight.bold
                                : FontWeight.normal,
                            color: const Color(0xFF0F172A),
                          ),
                        ),
                        subtitle: Text(
                          f.address.isNotEmpty ? f.address : 'Chưa có địa chỉ',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 12,
                            color: Color(0xFF64748B),
                          ),
                        ),
                        trailing: f.farmId == provider.currentFarm.farmId
                            ? const Icon(Icons.check, color: Color(0xFF10B981))
                            : null,
                        onTap: () {
                          Navigator.pop(ctx);
                          if (f.farmId != provider.currentFarm.farmId) {
                            AppHaptics.selection();
                            provider.selectFarm(f.farmId);
                            setState(() {
                              _selectedZoneId = null;
                              _selectedFieldId = null;
                              _nodes = const [];
                              _nodesFailed = false;
                              _nodesKey = '';
                            });
                          }
                        },
                      ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _showNodeDetailSheet(BuildContext context, MapNodeMarker node) {
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (ctx) => Container(
        padding: EdgeInsets.fromLTRB(
          18,
          16,
          18,
          16 + MediaQuery.of(ctx).padding.bottom,
        ),
        decoration: const BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Center(
              child: Container(
                width: 36,
                height: 4,
                margin: const EdgeInsets.only(bottom: 14),
                decoration: BoxDecoration(
                  color: const Color(0xFFCBD5E1),
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color:
                        (node.status.toLowerCase() == 'online'
                                ? const Color(0xFF059669)
                                : const Color(0xFF64748B))
                            .withValues(alpha: 0.15),
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    node.type == 'ActuatorNode'
                        ? Icons.water_drop
                        : Icons.sensors,
                    color: node.status.toLowerCase() == 'online'
                        ? const Color(0xFF059669)
                        : const Color(0xFF64748B),
                    size: 22,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        node.label,
                        style: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.bold,
                          color: Color(0xFF0F172A),
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        node.type == 'ActuatorNode'
                            ? 'Trạm điều khiển rơ-le / van'
                            : 'Trạm cảm biến vi khí hậu',
                        style: const TextStyle(
                          fontSize: 12,
                          color: Color(0xFF64748B),
                        ),
                      ),
                    ],
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: node.status.toLowerCase() == 'online'
                        ? const Color(0xFFD1FAE5)
                        : const Color(0xFFF1F5F9),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text(
                    switch (node.status.toLowerCase()) {
                      'online' => 'Trực tuyến',
                      'offline' => 'Mất kết nối',
                      'provisioned' => 'Đã cấp phát',
                      'decommissioned' => 'Đã ngừng dùng',
                      '' => 'Chưa rõ',
                      _ => node.status,
                    },
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.bold,
                      color: node.status.toLowerCase() == 'online'
                          ? const Color(0xFF065F46)
                          : const Color(0xFF64748B),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: const Color(0xFFF8FAFC),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: const Color(0xFFE2E8F0)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Toạ độ định vị trên bản đồ:',
                    style: TextStyle(fontSize: 11, color: Color(0xFF64748B)),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '${node.point.latitude.toStringAsFixed(6)}, ${node.point.longitude.toStringAsFixed(6)}',
                    style: const TextStyle(
                      fontSize: 13,
                      fontFamily: 'monospace',
                      fontWeight: FontWeight.bold,
                      color: Color(0xFF334155),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildLayerPills() {
    const types = [
      ('osm', 'OSM'),
      ('street', 'Đường phố'),
      ('satellite', 'Vệ tinh'),
    ];
    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.95),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: const Color(0xFFCBD5E1)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.08),
            blurRadius: 8,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final (id, label) in types)
            InkWell(
              onTap: () {
                if (_mapType != id) {
                  AppHaptics.selection();
                  setState(() => _mapType = id);
                }
              },
              borderRadius: BorderRadius.circular(16),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 180),
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 5,
                ),
                decoration: BoxDecoration(
                  color: _mapType == id
                      ? const Color(0xFF047857)
                      : Colors.transparent,
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Text(
                  label,
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: _mapType == id
                        ? FontWeight.bold
                        : FontWeight.w500,
                    color: _mapType == id
                        ? Colors.white
                        : const Color(0xFF334155),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildFloatingMapTools(List<LatLng> allPoints, LatLng center) {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.95),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFE2E8F0)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.1),
            blurRadius: 8,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          IconButton(
            icon: const Icon(Icons.add, size: 20, color: Color(0xFF0F172A)),
            tooltip: 'Phóng to',
            onPressed: _zoomIn,
          ),
          const Divider(height: 1, indent: 6, endIndent: 6),
          IconButton(
            icon: const Icon(Icons.remove, size: 20, color: Color(0xFF0F172A)),
            tooltip: 'Thu nhỏ',
            onPressed: _zoomOut,
          ),
          const Divider(height: 1, indent: 6, endIndent: 6),
          IconButton(
            icon: const Icon(
              Icons.my_location,
              size: 18,
              color: Color(0xFF047857),
            ),
            tooltip: 'Căn giữa trang trại',
            onPressed: () => _fitAll(allPoints, center),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final provider = Provider.of<FarmProvider>(context);
    final (center, zoom) = _initialView(provider);
    final allPoints = _allPoints(provider);
    final loadError = provider.structureError ?? provider.syncError;
    final farmId = provider.currentFarm.farmId;
    final curFields = farmId.isNotEmpty
        ? provider.fields.where((f) => f.farmId == farmId).toList()
        : provider.fields;
    final curZones = farmId.isNotEmpty
        ? provider.allZones.where((z) => z.farmId == farmId).toList()
        : provider.allZones;

    final zones = curZones
        .where((z) => z.polygon != null && z.polygon!.length >= 3)
        .toList();
    final fields = curFields
        .where((f) => f.polygon != null && f.polygon!.length >= 3)
        .toList();
    _syncNodes(zones);
    ZoneModel? selected;
    for (final z in curZones) {
      if (z.zoneId == _selectedZoneId) selected = z;
    }
    FieldModel? selectedField;
    for (final f in curFields) {
      if (f.fieldId == _selectedFieldId) selectedField = f;
    }
    final hasSelection = selected != null || selectedField != null;
    final hasGeometry = zones.isNotEmpty || fields.isNotEmpty;

    // Các Field/Zone tồn tại nhưng chưa có ranh giới của đúng Trang trại này
    final fieldsNoGeo = curFields
        .where(
          (f) =>
              (f.polygon == null || f.polygon!.length < 3) &&
              f.boundaryProblem == null,
        )
        .toList();
    final zonesNoGeo = curZones
        .where(
          (z) =>
              (z.polygon == null || z.polygon!.length < 3) &&
              z.boundaryProblem == null,
        )
        .toList();
    // Có dữ liệu ranh giới nhưng không đọc được: lỗi dữ liệu hình học, không phải "chưa vẽ".
    final invalidGeo = <String>[
      for (final f in curFields)
        if (f.boundaryProblem != null)
          'Thửa đất "${f.name}": ${f.boundaryProblem}',
      for (final z in curZones)
        if (z.boundaryProblem != null) 'Zone "${z.name}": ${z.boundaryProblem}',
    ];
    final hasMissingGeo = fieldsNoGeo.isNotEmpty || zonesNoGeo.isNotEmpty;
    // Kỹ thuật viên chỉ thấy trang trại có yêu cầu được giao và không đọc được số đo cảm biến của trang trại.
    final isTech = provider.currentRole == 'TECHNICIAN';
    final techNoAssignment =
        isTech &&
        !provider.isLoadingApi &&
        loadError == null &&
        provider.allZones.isEmpty &&
        provider.fields.isEmpty;
    final hasTopBanner =
        provider.isLoadingApi ||
        loadError != null ||
        invalidGeo.isNotEmpty ||
        (hasGeometry && hasMissingGeo) ||
        techNoAssignment ||
        (!hasGeometry && !techNoAssignment);

    return Scaffold(
      appBar: AppBar(
        backgroundColor: const Color(0xFF0B5E56),
        iconTheme: const IconThemeData(color: Colors.white),
        title: provider.farms.length > 1
            ? InkWell(
                onTap: () => _showFarmSelector(context, provider),
                borderRadius: BorderRadius.circular(8),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Flexible(
                        child: Text(
                          provider.currentFarm.farmId.isEmpty
                              ? 'Bản đồ GIS'
                              : provider.currentFarm.name,
                          style: const TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.bold,
                            color: Colors.white,
                          ),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      const SizedBox(width: 4),
                      const Icon(Icons.arrow_drop_down, color: Colors.white70),
                    ],
                  ),
                ),
              )
            : Text(
                provider.currentFarm.farmId.isEmpty
                    ? 'Bản đồ GIS'
                    : provider.currentFarm.name,
                style: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.bold,
                  color: Colors.white,
                ),
                overflow: TextOverflow.ellipsis,
              ),
        actions: [
          IconButton(
            icon: const Icon(Icons.my_location, color: Colors.white),
            tooltip: 'Căn giữa trang trại',
            onPressed: () => _fitAll(allPoints, center),
          ),
          PopupMenuButton<String>(
            icon: const Icon(Icons.layers, color: Colors.white),
            tooltip: 'Loại bản đồ',
            onSelected: (v) {
              AppHaptics.selection();
              setState(() => _mapType = v);
            },
            itemBuilder: (_) => const [
              PopupMenuItem(value: 'satellite', child: Text('Vệ tinh')),
              PopupMenuItem(value: 'street', child: Text('Đường phố')),
              PopupMenuItem(value: 'osm', child: Text('Bản đồ mở (OSM)')),
            ],
          ),
        ],
      ),
      body: Stack(
        children: [
          RepaintBoundary(
            child: FlutterMap(
              key: ValueKey(
                '${center.latitude},${center.longitude},$zoom,${allPoints.length}',
              ),
              mapController: _mapController,
              options: MapOptions(
                initialCenter: center,
                initialZoom: zoom,
                // Có ranh giới thì ôm trọn toàn bộ Field/Zone thay vì zoom cố định (trang trại lớn không bị lệch khỏi màn hình).
                initialCameraFit: allPoints.length >= 3
                    ? CameraFit.coordinates(
                        coordinates: allPoints,
                        padding: const EdgeInsets.all(56),
                        maxZoom: 18,
                      )
                    : null,
                minZoom: 3,
                maxZoom: 19,
                onTap: (_, point) {
                  for (final z in zones) {
                    if (_inPolygon(point, z.polygon!)) {
                      setState(() {
                        _selectedZoneId = z.zoneId;
                        _selectedFieldId = null;
                      });
                      return;
                    }
                  }
                  // Chạm vùng Thửa đất ngoài mọi Zone: xem tên và diện tích thửa; chạm ra ngoài: bỏ chọn.
                  final field = _fieldAt(point, fields);
                  setState(() {
                    _selectedZoneId = null;
                    _selectedFieldId = field?.fieldId;
                  });
                },
              ),
              children: [
                TileLayer(
                  key: ValueKey(_mapType),
                  urlTemplate: _tileUrl(),
                  userAgentPackageName: 'com.smartfarm.mobile',
                  maxZoom: 20,
                ),
                // ── Lớp vẽ trực tiếp ranh giới Field & Zone (Direct Canvas Vector) ─────────
                // Sử dụng CustomPainter đọc toạ độ pixel từ MapCamera, vẽ trực tiếp qua Skia/Impeller
                // Đảm bảo 100% ranh giới luôn hiển thị rõ nét trên ảnh vệ tinh và mọi mức zoom,
                // hoàn toàn không bị ảnh hưởng bởi lỗi culling hay renderer của plugin bên thứ ba.
                Builder(
                  builder: (boundaryCtx) {
                    final camera = MapCamera.of(boundaryCtx);
                    if (camera.size.isEmpty ||
                        !camera.size.width.isFinite ||
                        !camera.size.height.isFinite ||
                        camera.size.width <= 0 ||
                        camera.size.height <= 0) {
                      return const SizedBox.shrink();
                    }

                    final fieldOffsets = <List<Offset>>[];
                    final validFieldIds = <String>[];
                    for (final f in fields) {
                      final offsets = f.polygon!
                          .map(camera.latLngToScreenOffset)
                          .where((o) => o.dx.isFinite && o.dy.isFinite)
                          .toList(growable: false);
                      if (offsets.length >= 3) {
                        fieldOffsets.add(offsets);
                        validFieldIds.add(f.fieldId);
                      }
                    }

                    final zoneOffsets = <List<Offset>>[];
                    final validZoneIds = <String>[];
                    for (final z in zones) {
                      final offsets = z.polygon!
                          .map(camera.latLngToScreenOffset)
                          .where((o) => o.dx.isFinite && o.dy.isFinite)
                          .toList(growable: false);
                      if (offsets.length >= 3) {
                        zoneOffsets.add(offsets);
                        validZoneIds.add(z.zoneId);
                      }
                    }

                    return SizedBox(
                      width: camera.size.width,
                      height: camera.size.height,
                      child: IgnorePointer(
                        child: CustomPaint(
                          size: camera.size,
                          painter: _GisMapBoundaryPainter(
                            fieldPolygons: fieldOffsets,
                            fieldIds: validFieldIds,
                            selectedFieldId: _selectedFieldId,
                            zonePolygons: zoneOffsets,
                            zoneIds: validZoneIds,
                            selectedZoneId: _selectedZoneId,
                          ),
                        ),
                      ),
                    );
                  },
                ),
                // Nhãn Thửa đất và Zone: chỉ vẽ các nhãn không đè lên nhau (tính lại khi kéo/zoom)
                Builder(
                  builder: (labelCtx) {
                    final shown = _visibleLabels(
                      MapCamera.of(labelCtx),
                      zones,
                      fields,
                    );
                    return MarkerLayer(
                      markers: [
                        for (final f in fields)
                          if (shown.containsKey('f:${f.fieldId}'))
                            Marker(
                              point: shown['f:${f.fieldId}']!,
                              width: 110,
                              height: 30,
                              child: GestureDetector(
                                behavior: HitTestBehavior.opaque,
                                onTap: () {
                                  AppHaptics.selection();
                                  setState(() {
                                    _selectedFieldId = f.fieldId;
                                    _selectedZoneId = null;
                                  });
                                },
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 5,
                                  ),
                                  decoration: BoxDecoration(
                                    color: f.fieldId == _selectedFieldId
                                        ? const Color(0xFF0F172A).withValues(alpha: 0.95)
                                        : const Color(0xFF0F172A).withValues(alpha: 0.85),
                                    borderRadius: BorderRadius.circular(5),
                                    border: Border.all(
                                      color: f.fieldId == _selectedFieldId
                                          ? const Color(0xFF38BDF8)
                                          : Colors.white.withValues(alpha: 0.9),
                                      width: f.fieldId == _selectedFieldId ? 1.6 : 0.8,
                                    ),
                                    boxShadow: [
                                      BoxShadow(
                                        color: f.fieldId == _selectedFieldId
                                            ? const Color(0xFF0284C7).withValues(alpha: 0.45)
                                            : Colors.black.withValues(alpha: 0.2),
                                        blurRadius: f.fieldId == _selectedFieldId ? 8 : 4,
                                        offset: const Offset(0, 1.5),
                                      ),
                                    ],
                                  ),
                                  // Co chữ vừa khung khi cỡ chữ hệ thống lớn thay vì tràn khỏi nhãn.
                                  child: FittedBox(
                                    fit: BoxFit.scaleDown,
                                    child: Column(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        ConstrainedBox(
                                          constraints: const BoxConstraints(
                                            maxWidth: 100,
                                          ),
                                          child: Text(
                                            f.name,
                                            style: const TextStyle(
                                              color: Colors.white,
                                              fontSize: 9.0,
                                              fontWeight: FontWeight.bold,
                                            ),
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                          ),
                                        ),
                                        Text(
                                          _areaText(f.areaM2),
                                          style: const TextStyle(
                                            color: Color(0xFFA7F3D0),
                                            fontSize: 9.0,
                                            fontWeight: FontWeight.w700,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            ),
                        // Nhãn Zone (nhãn màu trắng nhỏ gọn, thanh lịch; khi chọn hiển thị viền xanh ngọc nổi bật)
                        for (final z in zones)
                          if (shown.containsKey('z:${z.zoneId}'))
                            Marker(
                              point: shown['z:${z.zoneId}']!,
                              width: z.zoneId == _selectedZoneId ? 96 : 68,
                              height: z.zoneId == _selectedZoneId ? 22 : 17,
                              child: GestureDetector(
                                behavior: HitTestBehavior.opaque,
                                onTap: () {
                                  AppHaptics.selection();
                                  setState(() {
                                    _selectedZoneId = z.zoneId;
                                    _selectedFieldId = null;
                                  });
                                },
                                child: Container(
                                  padding: EdgeInsets.symmetric(
                                    horizontal: z.zoneId == _selectedZoneId
                                        ? 6
                                        : 4,
                                    vertical: z.zoneId == _selectedZoneId
                                        ? 2
                                        : 1,
                                  ),
                                  decoration: BoxDecoration(
                                    color: z.zoneId == _selectedZoneId
                                        ? Colors.white
                                        : Colors.white.withValues(alpha: 0.94),
                                    borderRadius: BorderRadius.circular(
                                      z.zoneId == _selectedZoneId ? 6 : 4,
                                    ),
                                    border: Border.all(
                                      color: z.zoneId == _selectedZoneId
                                          ? const Color(0xFF059669)
                                          : const Color(0xFFCBD5E1),
                                      width: z.zoneId == _selectedZoneId
                                          ? 1.6
                                          : 0.8,
                                    ),
                                    boxShadow: [
                                      BoxShadow(
                                        color: z.zoneId == _selectedZoneId
                                            ? const Color(0xFF059669).withValues(alpha: 0.25)
                                            : Colors.black.withValues(alpha: 0.10),
                                        blurRadius: z.zoneId == _selectedZoneId
                                            ? 5
                                            : 2.5,
                                        offset: const Offset(0, 1),
                                      ),
                                    ],
                                  ),
                                  child: Center(
                                    child: Text(
                                      z.name,
                                      style: TextStyle(
                                        color: z.zoneId == _selectedZoneId
                                            ? const Color(0xFF065F46)
                                            : const Color(0xFF1E293B),
                                        fontSize: z.zoneId == _selectedZoneId
                                            ? 8.5
                                            : 7.5,
                                        fontWeight: z.zoneId == _selectedZoneId
                                            ? FontWeight.w700
                                            : FontWeight.w600,
                                      ),
                                      overflow: TextOverflow.ellipsis,
                                      textAlign: TextAlign.center,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                      ],
                    );
                  },
                ),
                // Node cảm biến/chấp hành đã chấm toạ độ: xanh = Online, xám = Offline/chưa rõ
                MarkerLayer(
                  markers: [
                    for (final n in _nodes)
                      Marker(
                        point: n.point,
                        width: 32,
                        height: 32,
                        child: GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: () {
                            AppHaptics.light();
                            _showNodeDetailSheet(context, n);
                          },
                          child: Tooltip(
                            message:
                                '${n.label}${n.status.isEmpty ? '' : ' · ${displayDeviceStatus(n.status)}'}',
                            child: Container(
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: n.status.toLowerCase() == 'online'
                                    ? const Color(0xFF059669)
                                    : const Color(0xFF64748B),
                                border: Border.all(
                                  color: Colors.white,
                                  width: 2,
                                ),
                                boxShadow: [
                                  BoxShadow(
                                    color: Colors.black.withValues(alpha: 0.25),
                                    blurRadius: 4,
                                    offset: const Offset(0, 2),
                                  ),
                                ],
                              ),
                              child: Icon(
                                n.type == 'ActuatorNode'
                                    ? Icons.water_drop
                                    : Icons.sensors,
                                size: 16,
                                color: Colors.white,
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ),

          // ── Cụm chọn lớp bản đồ nổi (OSM / Đường phố / Vệ tinh) ────────────
          Positioned(
            right: 14,
            top: hasTopBanner ? 88 : 14,
            child: _buildLayerPills(),
          ),

          // ── Cụm công cụ bản đồ nổi (Zoom In / Out / Fit) ──────────────────
          Positioned(
            right: 14,
            bottom:
                (selected != null
                    ? 240
                    : selectedField != null
                    ? 150
                    : 65) +
                MediaQuery.of(context).padding.bottom,
            child: _buildFloatingMapTools(allPoints, center),
          ),

          // ── Chú giải node ─────────────────────────────────────────────────
          if (hasGeometry && !hasSelection && (_nodes.isNotEmpty || _nodesFailed))
            Positioned(
              left: 14,
              right: 72,
              bottom: 14 + MediaQuery.of(context).padding.bottom,
              child: Align(
                alignment: Alignment.bottomLeft,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.95),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: const Color(0xFFCBD5E1)),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.08),
                        blurRadius: 6,
                        offset: const Offset(0, 2),
                      ),
                    ],
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        _nodesFailed
                            ? Icons.cloud_off_outlined
                            : Icons.sensors,
                        size: 14,
                        color: _nodesFailed
                            ? const Color(0xFFDC2626)
                            : const Color(0xFF059669),
                      ),
                      const SizedBox(width: 6),
                      Flexible(
                        child: Text(
                          _nodesFailed && _nodes.isNotEmpty
                              ? 'Mất kết nối: đang hiện ${_nodes.length} node từ bản lưu trước (có thể đã cũ)'
                              : _nodesFailed
                              ? 'Chưa tải được vị trí node'
                              : '${_nodes.length} node trên bản đồ (xanh: Trực tuyến · xám: Ngoại tuyến)',
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w600,
                            color: Color(0xFF334155),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),

          // ── Trạng thái: Đang tải ──────────────────────────────────────────
          if (provider.isLoadingApi)
            Positioned(
              left: 16,
              right: 16,
              top: 16,
              child: _InfoCard(
                icon: Icons.sync,
                color: const Color(0xFF0284C7),
                text: 'Đang tải dữ liệu bản đồ…',
              ),
            ),

          // ── Trạng thái: Lỗi API ───────────────────────────────────────────
          if (!provider.isLoadingApi && loadError != null)
            Positioned(
              left: 16,
              right: 16,
              top: 16,
              child: _InfoCard(
                icon: Icons.cloud_off,
                color: Colors.red.shade700,
                text: hasGeometry
                    ? 'Lỗi tải dữ liệu, bản đồ có thể chưa đầy đủ: $loadError'
                    : 'Lỗi tải dữ liệu bản đồ: $loadError',
                onRetry: () {
                  // Xoá khoá để lần build sau tải lại cả toạ độ node (cùng danh sách Zone thì _syncNodes bỏ qua).
                  _nodesKey = '';
                  provider.fetchFromApi();
                },
              ),
            ),
          if (!provider.isLoadingApi &&
              loadError == null &&
              invalidGeo.isNotEmpty)
            Positioned(
              left: 16,
              right: 16,
              top: 16,
              child: _InfoCard(
                icon: Icons.report_problem_outlined,
                color: const Color(0xFFB45309),
                text:
                    'Dữ liệu ranh giới không hợp lệ (máy chủ đã trả nhưng không vẽ được):\n${invalidGeo.join('\n')}',
              ),
            ),

          // ── Trạng thái: Có ranh giới nhưng một số chưa có ─────────────────
          if (!provider.isLoadingApi &&
              loadError == null &&
              invalidGeo.isEmpty &&
              hasGeometry &&
              hasMissingGeo)
            Positioned(
              left: 16,
              right: 16,
              top: 16,
              child: _MissingGeoBanner(
                fieldsNoGeo: fieldsNoGeo,
                zonesNoGeo: zonesNoGeo,
              ),
            ),

          // ── Trạng thái: Không có ranh giới nào và không lỗi API ───────────
          if (techNoAssignment)
            const Positioned(
              left: 16,
              right: 16,
              top: 16,
              child: Card(
                child: Padding(
                  padding: EdgeInsets.all(16),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(Icons.map_outlined, color: Color(0xFF0284C7)),
                      SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          'Chưa có trang trại nào được giao cho bạn. '
                          'Tiếp nhận một yêu cầu ở tab Dịch Vụ (Yêu cầu triển khai) để xem vị trí lắp đặt trên bản đồ.',
                          style: TextStyle(fontSize: 13, height: 1.4),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          if (!provider.isLoadingApi &&
              loadError == null &&
              invalidGeo.isEmpty &&
              !hasGeometry &&
              !techNoAssignment)
            Positioned(
              left: 16,
              right: 16,
              top: 16,
              child: _NoGeometryCard(
                fieldsNoGeo: fieldsNoGeo,
                zonesNoGeo: zonesNoGeo,
              ),
            ),

          // ── Panel thông tin Thửa đất được chọn ─────────────────────────────
          if (selected == null && selectedField != null)
            Positioned(
              left: 14,
              right: 14,
              bottom: 14 + MediaQuery.of(context).padding.bottom,
              child: _FieldInfoPanel(
                name: selectedField.name,
                area: _areaText(selectedField.areaM2),
                zoneCount: curZones
                    .where((z) => z.fieldId == selectedField!.fieldId)
                    .length,
                zoneArea: _areaText(
                  curZones
                      .where((z) => z.fieldId == selectedField!.fieldId)
                      .fold<double>(0, (sum, z) => sum + z.areaM2),
                ),
                onClose: () {
                  AppHaptics.light();
                  setState(() => _selectedFieldId = null);
                },
              ),
            ),

          // ── Panel thông tin Zone được chọn ────────────────────────────────
          if (selected != null)
            Positioned(
              left: 14,
              right: 14,
              bottom: 14 + MediaQuery.of(context).padding.bottom,
              child: Container(
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(color: const Color(0xFFE2E8F0)),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.12),
                      blurRadius: 18,
                      offset: const Offset(0, 4),
                    ),
                  ],
                ),
                padding: const EdgeInsets.all(14),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.all(6),
                          decoration: BoxDecoration(
                            color: const Color(
                              0xFF047857,
                            ).withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: const Icon(
                            Icons.grid_view_rounded,
                            color: Color(0xFF047857),
                            size: 18,
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            selected.name,
                            style: const TextStyle(
                              fontWeight: FontWeight.w800,
                              fontSize: 15,
                              color: Color(0xFF0F172A),
                            ),
                          ),
                        ),
                        InkWell(
                          borderRadius: BorderRadius.circular(20),
                          onTap: () {
                            AppHaptics.light();
                            setState(() => _selectedZoneId = null);
                          },
                          child: const Padding(
                            padding: EdgeInsets.all(8),
                            child: Icon(
                              Icons.close,
                              size: 20,
                              color: Color(0xFF94A3B8),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 12,
                      runSpacing: 4,
                      children: [
                        Text(
                          'Thửa đất: ${selected.fieldName.isEmpty ? '—' : selected.fieldName}'
                          '${provider.fields.where((f) => f.fieldId == selected!.fieldId && f.areaM2 > 0).map((f) => ' (${_areaText(f.areaM2)})').join()}',
                          style: const TextStyle(
                            fontSize: 12,
                            color: Color(0xFF475569),
                          ),
                        ),
                        Text(
                          'Cây trồng: ${selected.currentCrop.trim().isEmpty ? '—' : selected.currentCrop}',
                          style: const TextStyle(
                            fontSize: 12,
                            color: Color(0xFF475569),
                          ),
                        ),
                        Text(
                          'Diện tích: ${selected.areaM2 > 0 ? '${selected.areaM2.toStringAsFixed(0)} m²' : '—'}',
                          style: const TextStyle(
                            fontSize: 12,
                            color: Color(0xFF475569),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    if (isTech)
                      const SizedBox.shrink()
                    else if (selected.telemetryIsFresh &&
                        (selected.isFresh('SoilMoisture') ||
                            selected.isFresh('Temperature') ||
                            selected.isFresh('AirHumidity') ||
                            selected.isFresh('LightIntensity')))
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 6,
                        ),
                        decoration: BoxDecoration(
                          color: const Color(0xFFF0FDF4),
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: const Color(0xFF86EFAC)),
                        ),
                        child: Row(
                          children: [
                            const Icon(
                              Icons.sensors,
                              size: 14,
                              color: Color(0xFF059669),
                            ),
                            const SizedBox(width: 6),
                            Expanded(
                              child: Text(
                                [
                                  if (selected.isFresh('SoilMoisture'))
                                    'Ẩm đất ${selected.currentSoilMoisture}%',
                                  if (selected.isFresh('Temperature'))
                                    '${selected.currentTemp}°C',
                                  if (selected.isFresh('AirHumidity'))
                                    'Ẩm KK ${selected.currentHumidity}%',
                                  if (selected.isFresh('LightIntensity'))
                                    '${selected.currentLux.toInt()} lx',
                                ].join(' · '),
                                style: const TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                  color: Color(0xFF065F46),
                                ),
                              ),
                            ),
                          ],
                        ),
                      )
                    else
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 6,
                        ),
                        decoration: BoxDecoration(
                          color: const Color(0xFFFEF3C7),
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: const Color(0xFFFCD34D)),
                        ),
                        child: const Row(
                          children: [
                            Icon(
                              Icons.sensors_off_outlined,
                              size: 14,
                              color: Color(0xFFB45309),
                            ),
                            SizedBox(width: 6),
                            Expanded(
                              child: Text(
                                'Chưa có số đo mới từ cảm biến.',
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                  color: Color(0xFF92400E),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    const SizedBox(height: 10),
                    SizedBox(
                      width: double.infinity,
                      child: FilledButton.icon(
                        style: FilledButton.styleFrom(
                          backgroundColor: const Color(0xFF047857),
                          foregroundColor: Colors.white,
                          minimumSize: const Size(0, 44),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                        onPressed: () {
                          AppHaptics.light();
                          Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (_) => ZoneDetailScreen(zone: selected!),
                            ),
                          );
                        },
                        icon: const Icon(Icons.arrow_forward, size: 16),
                        label: const Text(
                          'Xem chi tiết Zone',
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}

// ─────────────────────────── Helper Widgets ───────────────────────────────────

class _InfoCard extends StatelessWidget {
  final IconData icon;
  final Color color;
  final String text;
  final VoidCallback? onRetry;
  const _InfoCard({
    required this.icon,
    required this.color,
    required this.text,
    this.onRetry,
  });

  @override
  Widget build(BuildContext context) {
    return Card(
      elevation: 2,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: const BorderSide(color: Color(0xFFE2E8F0)),
      ),
      shadowColor: Colors.black26,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        child: Row(
          children: [
            Icon(icon, color: color, size: 18),
            const SizedBox(width: 8),
            Expanded(child: Text(text, style: const TextStyle(fontSize: 12))),
            if (onRetry != null)
              TextButton(onPressed: onRetry, child: const Text('Tải lại')),
          ],
        ),
      ),
    );
  }
}

/// Thẻ thông tin Thửa đất đang chọn: tên, diện tích, số Zone và phần diện tích Zone đã dùng.
class _FieldInfoPanel extends StatelessWidget {
  final String name;
  final String area;
  final int zoneCount;
  final String zoneArea;
  final VoidCallback onClose;
  const _FieldInfoPanel({
    required this.name,
    required this.area,
    required this.zoneCount,
    required this.zoneArea,
    required this.onClose,
  });

  @override
  Widget build(BuildContext context) {
    const detail = TextStyle(fontSize: 12, color: Color(0xFF475569));
    return Card(
      key: const ValueKey('gis-field-panel'),
      elevation: 4,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 8, 6, 14),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(
                  Icons.landscape_outlined,
                  size: 18,
                  color: Color(0xFF0284C7),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    name,
                    style: const TextStyle(
                      fontWeight: FontWeight.w800,
                      fontSize: 15,
                      color: Color(0xFF0F172A),
                    ),
                  ),
                ),
                IconButton(
                  tooltip: 'Đóng',
                  icon: const Icon(
                    Icons.close,
                    size: 20,
                    color: Color(0xFF94A3B8),
                  ),
                  onPressed: onClose,
                ),
              ],
            ),
            Text(
              'Diện tích thửa đất: $area',
              style: const TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w700,
                color: Color(0xFF047857),
              ),
            ),
            const SizedBox(height: 4),
            Text(
              zoneCount == 0
                  ? 'Chưa có Zone nào trên thửa đất này.'
                  : '$zoneCount Zone · tổng diện tích Zone: $zoneArea',
              style: detail,
            ),
          ],
        ),
      ),
    );
  }
}

/// Banner cảnh báo khi một số Field/Zone chưa có ranh giới (nhưng có cái khác đã có).
class _MissingGeoBanner extends StatelessWidget {
  final List<FieldModel> fieldsNoGeo;
  final List<ZoneModel> zonesNoGeo;
  const _MissingGeoBanner({
    required this.fieldsNoGeo,
    required this.zonesNoGeo,
  });

  @override
  Widget build(BuildContext context) {
    return Card(
      elevation: 2,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: const BorderSide(color: Color(0xFFE2E8F0)),
      ),
      shadowColor: Colors.black26,
      child: Padding(
        padding: const EdgeInsets.all(10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                const Icon(
                  Icons.info_outline,
                  color: Color(0xFFB45309),
                  size: 16,
                ),
                const SizedBox(width: 6),
                const Text(
                  'Chưa có ranh giới:',
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold),
                ),
              ],
            ),
            const SizedBox(height: 4),
            ...fieldsNoGeo.map(
              (f) => Text(
                '• Thửa đất: ${f.name}',
                style: const TextStyle(fontSize: 11, color: Color(0xFF78350F)),
              ),
            ),
            ..._zoneLinks(context, zonesNoGeo, const Color(0xFF78350F)),
            const SizedBox(height: 4),
            const Text(
              'Chạm vào tên Zone để mở chi tiết và vẽ ranh giới (chủ trang trại). Thửa đất chưa có ranh giới: app chưa có chức năng vẽ, cần bổ sung trên web.',
              style: TextStyle(fontSize: 11, color: Color(0xFF6B7280)),
            ),
          ],
        ),
      ),
    );
  }
}

/// Card khi không có ranh giới nào.
class _NoGeometryCard extends StatelessWidget {
  final List<FieldModel> fieldsNoGeo;
  final List<ZoneModel> zonesNoGeo;
  const _NoGeometryCard({required this.fieldsNoGeo, required this.zonesNoGeo});

  @override
  Widget build(BuildContext context) {
    final hasItems = fieldsNoGeo.isNotEmpty || zonesNoGeo.isNotEmpty;
    return Card(
      elevation: 2,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: const BorderSide(color: Color(0xFFE2E8F0)),
      ),
      shadowColor: Colors.black26,
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                const Icon(
                  Icons.map_outlined,
                  color: Color(0xFF6B7280),
                  size: 16,
                ),
                const SizedBox(width: 6),
                const Expanded(
                  child: Text(
                    'Chưa có ranh giới nào được vẽ.',
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold),
                  ),
                ),
              ],
            ),
            if (hasItems) ...[
              const SizedBox(height: 6),
              ...fieldsNoGeo.map(
                (f) => Text(
                  '• Thửa đất: ${f.name}',
                  style: const TextStyle(
                    fontSize: 11,
                    color: Color(0xFF6B7280),
                  ),
                ),
              ),
              ..._zoneLinks(context, zonesNoGeo, const Color(0xFF6B7280)),
              const SizedBox(height: 6),
              const Text(
                'Chạm vào tên Zone để mở chi tiết và vẽ ranh giới (chủ trang trại). Thửa đất chưa có ranh giới: app chưa có chức năng vẽ, cần bổ sung trên web.',
                style: TextStyle(fontSize: 11, color: Color(0xFF6B7280)),
              ),
            ] else
              const Text(
                'Trang trại chưa có Thửa đất hoặc Zone nào.',
                style: TextStyle(fontSize: 11, color: Color(0xFF6B7280)),
              ),
          ],
        ),
      ),
    );
  }
}

/// Zone chưa có ranh giới: chạm để mở chi tiết Zone (nơi có nút "Vẽ ranh giới" cho chủ trang trại).
List<Widget> _zoneLinks(
  BuildContext context,
  List<ZoneModel> zones,
  Color color,
) {
  return [
    for (final z in zones)
      InkWell(
        onTap: () {
          // Mở theo zoneId: màn chi tiết tự tra Zone theo ID trong provider.
          Navigator.push(
            context,
            MaterialPageRoute(builder: (_) => ZoneDetailScreen(zone: z)),
          );
        },
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 3),
          child: Text(
            '• Zone: ${z.name}  ›',
            style: TextStyle(
              fontSize: 11,
              color: color,
              decoration: TextDecoration.underline,
            ),
          ),
        ),
      ),
  ];
}

/// Lớp vẽ ranh giới Thửa đất & Vùng canh tác trực tiếp lên canvas bằng Skia / Impeller.
/// Sử dụng toạ độ màn hình (screen pixels) chuyển đổi từ MapCamera, loại bỏ hoàn toàn các lỗi culling,
/// biến mất viền nét đứt hoặc chìm màu trên ảnh vệ tinh của các widget bản đồ thông thường.
class _GisMapBoundaryPainter extends CustomPainter {
  final List<List<Offset>> fieldPolygons;
  final String? selectedFieldId;
  final List<String> fieldIds;
  final List<List<Offset>> zonePolygons;
  final String? selectedZoneId;
  final List<String> zoneIds;

  _GisMapBoundaryPainter({
    required this.fieldPolygons,
    required this.fieldIds,
    this.selectedFieldId,
    required this.zonePolygons,
    required this.zoneIds,
    this.selectedZoneId,
  });

  @override
  void paint(Canvas canvas, Size size) {
    // 1. Vẽ các Thửa đất (Field): Nền xanh lam nhạt, viền nét đứt trắng kèm bóng viền đen chống chìm trên ảnh vệ tinh
    for (int idx = 0; idx < fieldPolygons.length; idx++) {
      final poly = fieldPolygons[idx];
      if (poly.length < 3) continue;
      final isSelected = idx < fieldIds.length && fieldIds[idx] == selectedFieldId;

      final path = Path()..moveTo(poly.first.dx, poly.first.dy);
      for (int i = 1; i < poly.length; i++) {
        path.lineTo(poly[i].dx, poly[i].dy);
      }
      path.close();

      // Tô nền Thửa đất
      final fillPaint = Paint()
        ..style = PaintingStyle.fill
        ..color = const Color(0xFF0284C7).withValues(alpha: isSelected ? 0.24 : 0.14);
      canvas.drawPath(path, fillPaint);

      // Viền bóng lót ngoài màu đen mờ giúp nổi bật trên mọi địa hình vệ tinh
      final haloPaint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..color = Colors.black.withValues(alpha: 0.50)
        ..strokeWidth = isSelected ? 6.2 : 4.6;
      _drawDashedPath(canvas, path, haloPaint, 8, 6);

      // Viền chính Thửa đất: nét đứt màu trắng (bóng đen lót dưới giữ viền thấy rõ trên cả nền sáng);
      // thửa đang chọn dùng nét dày hơn.
      final strokePaint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..color = Colors.white
        ..strokeWidth = isSelected ? 3.8 : 2.8;
      _drawDashedPath(canvas, path, strokePaint, 8, 6);
    }

    // 2. Vẽ các Vùng canh tác (Zone): Nền xanh ngọc bích, viền nét liền Emerald kèm viền bóng lót đen
    for (int idx = 0; idx < zonePolygons.length; idx++) {
      final poly = zonePolygons[idx];
      if (poly.length < 3) continue;
      final isSelected = idx < zoneIds.length && zoneIds[idx] == selectedZoneId;

      final path = Path()..moveTo(poly.first.dx, poly.first.dy);
      for (int i = 1; i < poly.length; i++) {
        path.lineTo(poly[i].dx, poly[i].dy);
      }
      path.close();

      // Tô nền Zone
      final fillPaint = Paint()
        ..style = PaintingStyle.fill
        ..color = const Color(0xFF10B981).withValues(alpha: isSelected ? 0.45 : 0.28);
      canvas.drawPath(path, fillPaint);

      // Viền bóng lót ngoài màu đen
      final haloPaint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..color = Colors.black.withValues(alpha: 0.50)
        ..strokeWidth = isSelected ? 6.5 : 4.4;
      canvas.drawPath(path, haloPaint);

      // Viền chính Zone (khi chọn hiển thị viền trắng phát sáng, khi bình thường hiển thị xanh ngọc lục bảo)
      final strokePaint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..color = isSelected ? const Color(0xFFFFFFFF) : const Color(0xFF10B981)
        ..strokeWidth = isSelected ? 3.8 : 2.6;
      canvas.drawPath(path, strokePaint);
    }
  }

  void _drawDashedPath(Canvas canvas, Path path, Paint paint, double dashWidth, double dashSpace) {
    for (final metric in path.computeMetrics()) {
      var distance = 0.0;
      while (distance < metric.length) {
        final end = (distance + dashWidth).clamp(0.0, metric.length);
        final extract = metric.extractPath(distance, end);
        canvas.drawPath(extract, paint);
        distance += dashWidth + dashSpace;
      }
    }
  }

  @override
  bool shouldRepaint(covariant _GisMapBoundaryPainter oldDelegate) => true;
}
