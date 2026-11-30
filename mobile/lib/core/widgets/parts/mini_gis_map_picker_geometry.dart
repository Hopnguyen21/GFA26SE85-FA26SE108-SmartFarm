part of '../mini_gis_map_picker.dart';

extension _MiniGISMapPickerStateGeometry on _MiniGISMapPickerState {
  List<LatLng> _generateDefaultBox(LatLng center, {double scale = 1.0}) {
    if (widget.level == 'ZONE' &&
        widget.parentPolygon != null &&
        widget.parentPolygon!.length >= 3) {
      // Ưu tiên ô nằm trọn trong thửa đất, không chồng Zone đã có và không vượt diện tích còn trống.
      final suggested = suggestZoneBox(
        parent: widget.parentPolygon!,
        others: [
          for (final z in _otherPolygons)
            if (z['polygon'] case final List<LatLng> pts) pts,
        ],
        maxAreaM2: widget.maxDefaultAreaM2,
      );
      if (suggested != null) return suggested;

      // Thửa đất không còn chỗ trống phù hợp: vẫn đặt một ô nhỏ quanh tâm để người dùng tự chỉnh (bản đồ sẽ cảnh báo).
      double minLat = double.infinity, maxLat = -double.infinity;
      double minLng = double.infinity, maxLng = -double.infinity;
      for (final p in widget.parentPolygon!) {
        if (p.latitude < minLat) minLat = p.latitude;
        if (p.latitude > maxLat) maxLat = p.latitude;
        if (p.longitude < minLng) minLng = p.longitude;
        if (p.longitude > maxLng) maxLng = p.longitude;
      }
      // Không ép kích thước tối thiểu: ô tối thiểu cũ (~66×86 m) lớn hơn cả thửa đất nhỏ nên luôn thò ra ngoài.
      final double latHalfSpan = math.min((maxLat - minLat) * 0.1, 0.0008);
      final double lngHalfSpan = math.min((maxLng - minLng) * 0.1, 0.0010);
      return [
        LatLng(center.latitude + latHalfSpan, center.longitude - lngHalfSpan),
        LatLng(center.latitude + latHalfSpan, center.longitude + lngHalfSpan),
        LatLng(center.latitude - latHalfSpan, center.longitude + lngHalfSpan),
        LatLng(center.latitude - latHalfSpan, center.longitude - lngHalfSpan),
      ];
    }

    final double baseLatDelta = widget.level == 'FARM'
        ? 0.0018
        : widget.level == 'FIELD'
        ? 0.0010
        : 0.0004;
    final double baseLngDelta = widget.level == 'FARM'
        ? 0.0025
        : widget.level == 'FIELD'
        ? 0.0014
        : 0.0005;

    final double latDelta = baseLatDelta * scale;
    final double lngDelta = baseLngDelta * scale;

    List<LatLng> boxAt(LatLng c) => [
      LatLng(c.latitude + latDelta, c.longitude - lngDelta), // #1 Tây Bắc
      LatLng(c.latitude + latDelta, c.longitude + lngDelta), // #2 Đông Bắc
      LatLng(c.latitude - latDelta, c.longitude + lngDelta), // #3 Đông Nam
      LatLng(c.latitude - latDelta, c.longitude - lngDelta), // #4 Tây Nam
    ];
    bool free(List<LatLng> box) => _otherPolygons.every((z) {
      final pts = z['polygon'] as List<LatLng>?;
      return pts == null || !_doPolygonsOverlap(box, pts);
    });

    // Thửa đất mới: ô ở tâm trang trại mà đè lên thửa đã có thì dời dần ra quanh đó tới chỗ trống gần nhất.
    if (widget.level == 'FIELD' && !free(boxAt(center))) {
      for (var ring = 1; ring <= 12; ring++) {
        for (var y = -ring; y <= ring; y++) {
          for (var x = -ring; x <= ring; x++) {
            if (math.max(x.abs(), y.abs()) != ring) continue;
            final box = boxAt(
              LatLng(
                center.latitude + y * latDelta * 1.2,
                center.longitude + x * lngDelta * 1.2,
              ),
            );
            if (free(box)) return box;
          }
        }
      }
    }

    return [
      LatLng(
        center.latitude + latDelta,
        center.longitude - lngDelta,
      ), // #1 Tây Bắc
      LatLng(
        center.latitude + latDelta,
        center.longitude + lngDelta,
      ), // #2 Đông Bắc
      LatLng(
        center.latitude - latDelta,
        center.longitude + lngDelta,
      ), // #3 Đông Nam
      LatLng(
        center.latitude - latDelta,
        center.longitude - lngDelta,
      ), // #4 Tây Nam
    ];
  }

  /// Diện tích Thửa đất mẹ để hiển thị ("25.426 m²"); null khi không có thửa mẹ.
  String? get _parentAreaText {
    final parent = widget.parentPolygon;
    if (parent == null || parent.length < 3) return null;
    final stored = widget.parentAreaM2;
    final area = stored != null && stored > 0
        ? stored
        : _calculateApproxAreaM2(parent);
    return '${_formatAreaM2(area)} m²';
  }

  /// Diện tích (m²) của polygon; chưa đủ 3 đỉnh thì 0 (không bịa một con số mặc định).
  double _calculateApproxAreaM2(List<LatLng> pts) =>
      polygonAreaM2(pts).roundToDouble();

  /// Tính tâm (centroid) của polygon hiện tại
  LatLng _getPolygonCentroid() {
    if (_polygonPoints.isEmpty) return _currentCenter;
    double sumLat = 0;
    double sumLng = 0;
    for (final p in _polygonPoints) {
      sumLat += p.latitude;
      sumLng += p.longitude;
    }
    return LatLng(
      sumLat / _polygonPoints.length,
      sumLng / _polygonPoints.length,
    );
  }

  /// Chuyển đổi độ lệch cảm ứng màn hình (DragUpdateDetails.delta) sang độ lệch tọa độ LatLng
  LatLng _screenOffsetToLatLngDelta(Offset delta) {
    try {
      final zoom = _mapController.camera.zoom;
      final latRad = _currentCenter.latitude * math.pi / 180.0;
      // Số mét tương ứng 1 pixel theo chuẩn Web Mercator ở mức zoom hiện tại
      final metersPerPixel =
          156543.03392 * math.cos(latRad) / math.pow(2, zoom);
      // 1 độ vĩ độ ~ 110540 mét; 1 độ kinh độ ~ 111320 mét * cos(lat)
      final dLat = -delta.dy * metersPerPixel / 110540.0;
      final dLng = delta.dx * metersPerPixel / (111320.0 * math.cos(latRad));
      return LatLng(dLat, dLng);
    } catch (_) {
      return LatLng(-delta.dy * 0.000005, delta.dx * 0.000005);
    }
  }

  /// Kiểm tra 1 điểm có nằm bên trong đa giác hay không (Ray-casting Algorithm)
  bool _isPointInsidePolygon(LatLng point, List<LatLng> polygon) {
    if (polygon.length < 3) return false;
    final double px = point.longitude;
    final double py = point.latitude;
    bool inside = false;
    final int n = polygon.length;
    for (int i = 0, j = n - 1; i < n; j = i++) {
      final double xi = polygon[i].longitude;
      final double yi = polygon[i].latitude;
      final double xj = polygon[j].longitude;
      final double yj = polygon[j].latitude;

      final bool intersect =
          ((yi > py) != (yj > py)) &&
          (px < (xj - xi) * (py - yi) / (yj - yi) + xi);
      if (intersect) inside = !inside;
    }
    return inside;
  }

  /// Kiểm tra 2 đa giác có giao nhau / đè lên nhau không
  bool _doPolygonsOverlap(List<LatLng> polyA, List<LatLng> polyB) {
    return _MiniGISMapPickerState.polygonsOverlap(polyA, polyB);
  }

  /// Đỉnh có nằm hẳn trong một vùng đã có không (Thửa đất khác hoặc Zone khác); đặt trên đường biên để giáp ranh thì được.
  bool _isVertexInsideAnyOtherZone(LatLng vertex) {
    if (widget.level == 'FARM') return false;
    for (final z in _otherPolygons) {
      final pts = z['polygon'] as List<LatLng>?;
      if (pts != null && pts.length >= 3) {
        if (_MiniGISMapPickerState._strictlyInside(vertex, pts)) return true;
      }
    }
    return false;
  }

  /// Kiểm tra đỉnh có bị nằm ngoài viền của Thửa đất (Field) mẹ hoặc đè lên Zone khác hay không
  bool _isVertexOutsideParent(LatLng vertex) {
    if (widget.parentPolygon == null || widget.parentPolygon!.length < 3)
      return false;
    return !_isPointInsidePolygon(vertex, widget.parentPolygon!);
  }

  /// Kiểm tra xem đỉnh có bị vi phạm (ngoài Field hoặc đè vùng khác)
  bool _isVertexInvalid(LatLng vertex) {
    return _isVertexOutsideParent(vertex) ||
        _isVertexInsideAnyOtherZone(vertex);
  }

  /// Khoảng cách bình phương xấp xỉ từ điểm P tới đoạn thẳng AB
  double _distToSegment(LatLng p, LatLng a, LatLng b) {
    final double l2 =
        (b.latitude - a.latitude) * (b.latitude - a.latitude) +
        (b.longitude - a.longitude) * (b.longitude - a.longitude);
    if (l2 == 0) {
      return (p.latitude - a.latitude) * (p.latitude - a.latitude) +
          (p.longitude - a.longitude) * (p.longitude - a.longitude);
    }
    final double t =
        (((p.latitude - a.latitude) * (b.latitude - a.latitude) +
                    (p.longitude - a.longitude) * (b.longitude - a.longitude)) /
                l2)
            .clamp(0.0, 1.0);
    final double projLat = a.latitude + t * (b.latitude - a.latitude);
    final double projLng = a.longitude + t * (b.longitude - a.longitude);
    return (p.latitude - projLat) * (p.latitude - projLat) +
        (p.longitude - projLng) * (p.longitude - projLng);
  }
}
