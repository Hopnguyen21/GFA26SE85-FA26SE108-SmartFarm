part of '../mini_gis_map_picker.dart';

/// Ngón tay rung trong khoảng này (px) vẫn tính là chạm, không dời đỉnh.
const double _dragDeadZone = 4;

/// Kéo đỉnh: giành cử chỉ NGAY khi ngón tay chạm vào đỉnh. Nếu chờ như GestureDetector thường (36px) thì
/// cuộn của form / kéo đóng bottom sheet (18px) và kéo bản đồ giành mất, đỉnh không bao giờ di chuyển được.
class _VertexDragRecognizer extends PanGestureRecognizer {
  @override
  void addAllowedPointer(PointerDownEvent event) {
    super.addAllowedPointer(event);
    resolve(GestureDisposition.accepted);
  }
}

/// Kéo cả ô: chỉ giành cử chỉ khi ngón tay đã di chuyển một chút (trước ngưỡng cuộn của trang),
/// nên cú chạm trong ô vẫn tới được bản đồ.
class _BodyDragRecognizer extends PanGestureRecognizer {
  Offset? _down;

  @override
  void addAllowedPointer(PointerDownEvent event) {
    _down = event.position;
    super.addAllowedPointer(event);
  }

  @override
  void handleEvent(PointerEvent event) {
    super.handleEvent(event);
    final down = _down;
    if (event is PointerMoveEvent &&
        down != null &&
        (event.position - down).distance > _dragDeadZone) {
      _down = null;
      resolve(GestureDisposition.accepted);
    }
  }
}

extension _MiniGISMapPickerStateInteraction on _MiniGISMapPickerState {
  void _notifyArea() {
    final area = _calculateApproxAreaM2(_polygonPoints);
    widget.onAreaCalculated?.call(area);
  }

  /// Cảm ứng kéo trực tiếp để di chuyển toàn bộ ô thửa đất
  void _onPolygonBodyDragUpdate(DragUpdateDetails details) {
    if (_polygonPoints.isEmpty) return;
    final dGeo = _screenOffsetToLatLngDelta(details.delta);
    _rebuild(() {
      _polygonPoints = _shiftPolygon(
        _polygonPoints,
        dGeo.latitude,
        dGeo.longitude,
      );
      _selectedVertexIndex = null;
    });
    widget.onPolygonChanged?.call(_polygonPoints);
    _notifyArea();
  }

  /// Thêm đỉnh mới vào vị trí cạnh gần nhất của polygon
  void _insertPointIntoPolygon(LatLng newPoint) {
    if (_polygonPoints.length < 3) {
      _rebuild(() {
        _polygonPoints.add(newPoint);
      });
      widget.onPolygonChanged?.call(_polygonPoints);
      _notifyArea();
      return;
    }

    // Tìm cạnh gần nhất để chèn điểm vào giữa 2 đỉnh đó
    int bestIndex = 0;
    double minDistance = double.infinity;

    for (int i = 0; i < _polygonPoints.length; i++) {
      final p1 = _polygonPoints[i];
      final p2 = _polygonPoints[(i + 1) % _polygonPoints.length];

      // Khoảng cách từ newPoint đến đoạn thẳng (p1, p2)
      final d = _distToSegment(newPoint, p1, p2);
      if (d < minDistance) {
        minDistance = d;
        bestIndex = i + 1;
      }
    }

    AppHaptics.light();
    _rebuild(() {
      _polygonPoints.insert(bestIndex, newPoint);
      _selectedVertexIndex = bestIndex;
    });
    widget.onPolygonChanged?.call(_polygonPoints);
    _notifyArea();
  }

  int? _nearestVertex(Offset localPosition, {required double radius}) {
    final camera = _mapController.camera;
    int? nearest;
    var distanceSquared = radius * radius;
    for (var index = 0; index < _polygonPoints.length; index++) {
      final position = camera.latLngToScreenOffset(_polygonPoints[index]);
      final distance = (position - localPosition).distanceSquared;
      if (distance < distanceSquared) {
        nearest = index;
        distanceSquared = distance;
      }
    }
    return nearest;
  }

  void _selectVertex(int index) {
    if (_selectedVertexIndex == index) return;
    AppHaptics.selection();
    _rebuild(() => _selectedVertexIndex = index);
  }

  /// Bắt đầu kéo đỉnh: ghi nhận vị trí chạm ban đầu để di chuyển mượt mà không bị giật
  void _onVertexDragStart(int index, DragStartDetails details) {
    AppHaptics.selection();
    _isDraggingVertex = true;
    _vertexWasSelected = _selectedVertexIndex == index;
    _vertexPressOrigin = details.globalPosition;
    _vertexMoved = false;
    _selectedVertexIndex = index;
    try {
      final mapBox = _mapKey.currentContext?.findRenderObject() as RenderBox?;
      if (mapBox != null && index >= 0 && index < _polygonPoints.length) {
        final localTouch = mapBox.globalToLocal(details.globalPosition);
        final vertexScreen = _mapController.camera.latLngToScreenOffset(
          _polygonPoints[index],
        );
        _dragStartTouchOffset = localTouch - vertexScreen;
      } else {
        _dragStartTouchOffset = Offset.zero;
      }
    } catch (_) {
      _dragStartTouchOffset = Offset.zero;
    }
    _rebuild(() {});
  }

  /// Cảm ứng kéo trực tiếp một đỉnh cụ thể (#1..#4)
  void _onVertexDragUpdate(int index, DragUpdateDetails details) {
    if (index < 0 || index >= _polygonPoints.length) return;
    if (!_vertexMoved) {
      final origin = _vertexPressOrigin;
      if (origin != null &&
          (details.globalPosition - origin).distance < _dragDeadZone) {
        return;
      }
      _vertexMoved = true;
    }
    try {
      final mapBox = _mapKey.currentContext?.findRenderObject() as RenderBox?;
      if (mapBox != null) {
        final localTouch = mapBox.globalToLocal(details.globalPosition);
        final targetOffset =
            localTouch - (_dragStartTouchOffset ?? Offset.zero);
        final newLatLng = _mapController.camera.screenOffsetToLatLng(
          targetOffset,
        );
        _rebuild(() {
          _selectedVertexIndex = index;
          _polygonPoints[index] = newLatLng;
        });
        widget.onPolygonChanged?.call(_polygonPoints);
        _notifyArea();
        return;
      }
    } catch (_) {}

    // Fallback nếu không có RenderBox (như môi trường test không có màn hình)
    final dGeo = _screenOffsetToLatLngDelta(details.delta);
    _rebuild(() {
      _selectedVertexIndex = index;
      final p = _polygonPoints[index];
      _polygonPoints[index] = LatLng(
        p.latitude + dGeo.latitude,
        p.longitude + dGeo.longitude,
      );
    });
    widget.onPolygonChanged?.call(_polygonPoints);
    _notifyArea();
  }

  /// Kết thúc kéo đỉnh
  void _onVertexDragEnd() {
    if (!_isDraggingVertex) return;
    _dragStartTouchOffset = null;
    _vertexPressOrigin = null;
    _rebuild(() {
      _isDraggingVertex = false;
      // Chỉ chạm (không kéo) vào đỉnh đang chọn: bỏ chọn.
      if (!_vertexMoved && _vertexWasSelected) _selectedVertexIndex = null;
    });
    AppHaptics.light();
  }

  /// Di chuyển ghim tới điểm bất kỳ (tap / recenter) và lấy địa chỉ ngay.
  void _moveTo(LatLng point, {double? zoom}) {
    if (_isLockedCenter) {
      // Khi ở chế độ FIELD: Ghim và Polygon bị khóa cố định theo Farm, chỉ cho phép zoom hoặc ngắm nhìn
      try {
        _mapController.move(
          widget.initialCenter,
          zoom ?? _mapController.camera.zoom,
        );
      } catch (_) {}
      return;
    }
    _debounceTimer?.cancel();
    final dLat = point.latitude - _currentCenter.latitude;
    final dLng = point.longitude - _currentCenter.longitude;
    _rebuild(() {
      _currentCenter = point;
      _polygonPoints = _shiftPolygon(_polygonPoints, dLat, dLng);
    });
    _coordNotifier.value = point;
    try {
      _mapController.move(point, zoom ?? _mapController.camera.zoom);
    } catch (_) {}
    widget.onCenterChanged?.call(point);
    widget.onPolygonChanged?.call(_polygonPoints);
    _resolveAddress(point);
  }

  void _onMapTapped(TapPosition tapPosition, LatLng point) {
    if (widget.isReadOnly) return;
    if (widget.level == 'FIELD' || widget.level == 'ZONE') {
      // 1. Chạm thông minh: nếu chạm gần bất kỳ đỉnh nào (bán kính 42px trên màn hình), chọn đỉnh đó
      // Giúp ngón tay chạm dễ dàng mà không bị trượt vào bên trong làm dời ô hay ra ngoài làm thêm đỉnh nhầm!
      try {
        final screenTap = _mapController.camera.latLngToScreenOffset(point);
        final closestVertex = _nearestVertex(screenTap, radius: 24);
        if (closestVertex != null) {
          _selectVertex(closestVertex);
          return;
        }
      } catch (_) {}

      // 2. Nếu đang chọn một đỉnh (#1, #2, #3...): Chạm bất kỳ đâu trên bản đồ để di chuyển đỉnh đó tới vị trí mới
      if (_selectedVertexIndex != null) {
        final idx = _selectedVertexIndex!;
        if (idx >= 0 && idx < _polygonPoints.length) {
          // Kiểm tra vi phạm ranh giới mẹ nếu có
          if (widget.parentPolygon != null &&
              widget.parentPolygon!.length >= 3 &&
              !_isPointInsidePolygon(point, widget.parentPolygon!)) {
            AppHaptics.warning();
            ScaffoldMessenger.of(context).hideCurrentSnackBar();
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: const Row(
                  children: [
                    Icon(Icons.info_outline, color: Colors.white, size: 18),
                    SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Vị trí ngoài ranh giới Thửa đất (Field). Vui lòng chọn bên trong!',
                        style: TextStyle(fontSize: 12),
                      ),
                    ),
                  ],
                ),
                backgroundColor: const Color(0xFFEF4444),
                duration: const Duration(seconds: 2),
                behavior: SnackBarBehavior.floating,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
            );
            return;
          }

          if (_isVertexInsideAnyOtherZone(point)) {
            AppHaptics.warning();
            ScaffoldMessenger.of(context).hideCurrentSnackBar();
            final typeName = widget.level == 'FIELD'
                ? 'Thửa đất khác'
                : 'Nhà màng khác';
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Row(
                  children: [
                    const Icon(
                      Icons.warning_amber_rounded,
                      color: Colors.white,
                      size: 18,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Vị trí này đã thuộc $typeName! Vui lòng chọn khoảng trống.',
                        style: const TextStyle(fontSize: 12),
                      ),
                    ),
                  ],
                ),
                backgroundColor: const Color(0xFFEF4444),
                duration: const Duration(seconds: 2),
                behavior: SnackBarBehavior.floating,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
            );
            return;
          }

          AppHaptics.selection();
          _rebuild(() {
            _polygonPoints[idx] = point;
          });
          widget.onPolygonChanged?.call(_polygonPoints);
          _notifyArea();
          return;
        }
      }

      final isInside = _isPointInsidePolygon(point, _polygonPoints);
      if (!isInside) {
        // Nếu có ranh giới mẹ (Field) và điểm ấn nằm ngoài Field, nhắc người dùng
        if (widget.parentPolygon != null &&
            widget.parentPolygon!.length >= 3 &&
            !_isPointInsidePolygon(point, widget.parentPolygon!)) {
          AppHaptics.warning();
          ScaffoldMessenger.of(context).hideCurrentSnackBar();
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: const Row(
                children: [
                  Icon(Icons.info_outline, color: Colors.white, size: 18),
                  SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Vị trí ngoài ranh giới Thửa đất (Field). Vui lòng chọn bên trong!',
                      style: TextStyle(fontSize: 12),
                    ),
                  ),
                ],
              ),
              backgroundColor: const Color(0xFFEF4444),
              duration: const Duration(seconds: 2),
              behavior: SnackBarBehavior.floating,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
              ),
            ),
          );
          return;
        }

        // Kiểm tra xem vị trí chạm có đè lên Vùng khác đã có không
        if (_isVertexInsideAnyOtherZone(point)) {
          AppHaptics.warning();
          ScaffoldMessenger.of(context).hideCurrentSnackBar();
          final typeName = widget.level == 'FIELD'
              ? 'Thửa đất khác'
              : 'Nhà màng khác';
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Row(
                children: [
                  const Icon(
                    Icons.warning_amber_rounded,
                    color: Colors.white,
                    size: 18,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Vị trí này đã thuộc $typeName! Vui lòng chọn khoảng trống.',
                      style: const TextStyle(fontSize: 12),
                    ),
                  ),
                ],
              ),
              backgroundColor: const Color(0xFFEF4444),
              duration: const Duration(seconds: 2),
              behavior: SnackBarBehavior.floating,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
              ),
            ),
          );
          return;
        }

        // Ấn ở ngoài -> Thêm điểm đỉnh mới vào ranh giới thửa đất
        _insertPointIntoPolygon(point);
      } else {
        // Ấn ở trong -> Di chuyển ô cũ tới vị trí mới
        final centroid = _getPolygonCentroid();
        final dLat = point.latitude - centroid.latitude;
        final dLng = point.longitude - centroid.longitude;
        AppHaptics.light();
        _rebuild(() {
          _polygonPoints = _shiftPolygon(_polygonPoints, dLat, dLng);
          _selectedVertexIndex = null;
        });
        widget.onPolygonChanged?.call(_polygonPoints);
        _notifyArea();
      }
      return;
    }
    if (_isLockedCenter) return; // Không cho phép đổi tâm Field
    _moveTo(point);
  }

  void _onPositionChanged(MapCamera camera, bool hasGesture) {
    // Nếu ở chế độ FIELD: Khóa cứng tâm vào initialCenter của Farm
    if (_isLockedCenter || widget.isReadOnly || widget.fitBoundaryOnOpen)
      return;

    // Chỉ xử lý khi người dùng kéo/zoom. Di chuyển bằng code (_moveTo) đã tự xử lý.
    if (!hasGesture) return;

    final c = camera.center;
    final dLat = c.latitude - _currentCenter.latitude;
    final dLng = c.longitude - _currentCenter.longitude;
    _currentCenter = c;
    _coordNotifier.value = c;
    _rebuild(() => _polygonPoints = _shiftPolygon(_polygonPoints, dLat, dLng));
    widget.onCenterChanged?.call(c);

    // Vô hiệu response cũ ngay lập tức, báo "đang lấy" một lần
    _debounceTimer?.cancel();
    _requestId++;
    if (!_addressPending) {
      _addressPending = true;
      widget.onAddressLoading?.call();
    }

    // Reverse-geocoding goes through the shared public Nominatim provider; wait until the user stops moving the map.
    _debounceTimer = Timer(const Duration(milliseconds: 1000), () {
      if (!mounted) return;
      widget.onPolygonChanged?.call(_polygonPoints);
      _resolveAddress(_currentCenter); // luôn dùng tâm mới nhất
    });
  }
}
