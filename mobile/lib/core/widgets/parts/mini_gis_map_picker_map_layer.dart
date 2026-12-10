part of '../mini_gis_map_picker.dart';

extension _MiniGISMapPickerStateMapLayer on _MiniGISMapPickerState {
  /// Các vùng khác có nhãn không đè lên nhau: duyệt lần lượt, bỏ nhãn nào có tâm (trên màn hình) nằm trong hộp 140×24 của nhãn đã giữ.
  /// Vùng bị ẩn nhãn vẫn được vẽ đường viền; phóng to thì nhãn tự hiện khi đủ chỗ.
  List<Map<String, dynamic>> _nonOverlappingLabelZones(MapCamera camera) {
    final kept = <Offset>[];
    final result = <Map<String, dynamic>>[];
    for (final z in _otherPolygons) {
      final pts = z['polygon'] as List<LatLng>?;
      if (pts == null || pts.length < 3) continue;
      final c = camera.latLngToScreenOffset(
        _MiniGISMapPickerState._calculateCentroid(pts),
      );
      final clash = kept.any(
        (o) => (o.dx - c.dx).abs() < 140 && (o.dy - c.dy).abs() < 24,
      );
      if (clash) continue;
      kept.add(c);
      result.add(z);
    }
    return result;
  }

  /// Ranh giới truyền sẵn nhưng quá nhỏ ở zoom mở đầu (cạnh dài < ~90px): các đỉnh #1…#4 chồng lên nhau, không thao tác được.
  bool _isTinyOnScreen() {
    final lats = _polygonPoints.map((e) => e.latitude);
    final lngs = _polygonPoints.map((e) => e.longitude);
    final dLat = lats.reduce(math.max) - lats.reduce(math.min);
    final dLng = lngs.reduce(math.max) - lngs.reduce(math.min);
    final latRad = _polygonPoints.first.latitude * math.pi / 180.0;
    final metersPerPixel =
        156543.03392 * math.cos(latRad) / math.pow(2, widget.initialZoom);
    final longestMeters = math.max(
      dLat * 110540.0,
      dLng * 111320.0 * math.cos(latRad),
    );
    return longestMeters / metersPerPixel < 90;
  }

  CameraFit? _boundaryCameraFit() {
    // 1. Khi tạo/sửa Zone có Thửa đất mẹ (Field) hoặc có các Zone khác trong cùng Thửa đất:
    // Căn khung BẮT BUỘC phải ôm trọn toàn bộ: Thửa đất mẹ + Các Zone đã có + Vùng Zone mới!
    // Tránh zoom quá gần (zoom 20) làm ranh giới Thửa đất và các Zone khác bị văng ra ngoài mép màn hình.
    if (widget.level == 'ZONE' &&
        widget.parentPolygon != null &&
        widget.parentPolygon!.length >= 3) {
      final allPointsToFrame = <LatLng>[
        ...widget.parentPolygon!,
        for (final z in _otherPolygons)
          if (z['polygon'] is List<LatLng>) ...(z['polygon'] as List<LatLng>),
        ..._polygonPoints,
      ];
      return CameraFit.coordinates(
        coordinates: allPointsToFrame,
        padding: const EdgeInsets.fromLTRB(36, 48, 36, 48),
        maxZoom: 18.0,
      );
    }

    // 2. Nếu có ranh giới mẹ ở cấp khác (vd. vẽ Field trong ranh giới Nông trại):
    if (widget.parentPolygon != null && widget.parentPolygon!.length >= 3) {
      final allPointsToFrame = <LatLng>[
        ...widget.parentPolygon!,
        ..._polygonPoints,
      ];
      return CameraFit.coordinates(
        coordinates: allPointsToFrame,
        padding: const EdgeInsets.fromLTRB(36, 48, 36, 48),
        maxZoom: 18.0,
      );
    }

    // 3. Nếu có các vùng khác (otherPolygons) cần tránh đè:
    if (_otherPolygons.isNotEmpty) {
      final allPointsToFrame = <LatLng>[
        for (final z in _otherPolygons)
          if (z['polygon'] is List<LatLng>) ...(z['polygon'] as List<LatLng>),
        ..._polygonPoints,
      ];
      if (allPointsToFrame.isNotEmpty) {
        return CameraFit.coordinates(
          coordinates: allPointsToFrame,
          padding: const EdgeInsets.fromLTRB(36, 48, 36, 48),
          maxZoom: 18.0,
        );
      }
    }

    // 4. Ô mặc định độc lập:
    if (widget.level != 'FARM' &&
        !widget.isReadOnly &&
        _polygonPoints.length >= 3 &&
        (widget.initialPolygon == null || _isTinyOnScreen())) {
      return CameraFit.coordinates(
        coordinates: _polygonPoints,
        padding: const EdgeInsets.fromLTRB(50, 60, 50, 60),
        maxZoom: 19.5,
      );
    }
    if ((!widget.isReadOnly && !widget.fitBoundaryOnOpen) ||
        (_polygonPoints.length < 3 && widget.nodeMarkers.isEmpty)) {
      return null;
    }
    return CameraFit.coordinates(
      coordinates: [
        ..._polygonPoints,
        for (final node in widget.nodeMarkers) node.point,
      ],
      padding: const EdgeInsets.fromLTRB(28, 44, 52, 44),
      maxZoom: 19,
    );
  }

  /// Kích thước (px màn hình) của khung bao ranh giới hiện tại; null khi bản đồ chưa sẵn sàng.
  Size? _polygonPixelExtent() {
    if (_polygonPoints.length < 3) return null;
    try {
      final cam = _mapController.camera;
      var minX = double.infinity, minY = double.infinity;
      var maxX = -double.infinity, maxY = -double.infinity;
      for (final pt in _polygonPoints) {
        final o = cam.latLngToScreenOffset(pt);
        if (o.dx < minX) minX = o.dx;
        if (o.dx > maxX) maxX = o.dx;
        if (o.dy < minY) minY = o.dy;
        if (o.dy > maxY) maxY = o.dy;
      }
      return Size(maxX - minX, maxY - minY);
    } catch (_) {
      return null;
    }
  }

  /// Vùng chạm kéo cả ô: cố định 140px làm ô nhỏ (vài chục px) bị nuốt hết cú chạm, không kéo được bản đồ hay chọn đỉnh.
  /// Co theo kích thước ô thật trên màn hình (60% cạnh ngắn, 36–140px) để phần rìa ô vẫn kéo được bản đồ.
  double _bodyHitSize() {
    final ext = _polygonPixelExtent();
    if (ext == null) return 140;
    final shortest = ext.width < ext.height ? ext.width : ext.height;
    return (shortest * 0.6).clamp(36.0, 140.0).toDouble();
  }

  List<Widget> _mapLayerSection(BuildContext context, double currentHeight) {
    return [
      FlutterMap(
        key: _mapKey,
        mapController: _mapController,
        options: MapOptions(
          initialCenter: _currentCenter,
          initialZoom: widget.initialZoom,
          initialCameraFit: _boundaryCameraFit(),
          minZoom: 9.0,
          maxZoom: 20.0,
          onMapReady: _fitAllBoundaries,
          interactionOptions: InteractionOptions(
            flags: _isDraggingVertex
                ? (InteractiveFlag.all &
                      ~InteractiveFlag.drag &
                      ~InteractiveFlag.pinchMove)
                : InteractiveFlag.all,
          ),
          onTap: _onMapTapped,
          onPositionChanged: _onPositionChanged,
        ),
        children: [
          TileLayer(
            key: ValueKey(_mapType),
            urlTemplate: _getTileUrl(),
            userAgentPackageName: 'com.smartfarm.mobile',
            maxZoom: 20,
          ),
          if (widget.parentPolygon != null &&
              widget.parentPolygon!.length >= 3) ...[
            PolygonLayer(
              simplificationTolerance: 0,
              polygonCulling: false,
              polygons: [
                Polygon(
                  points: widget.parentPolygon!,
                  color: Colors.white.withValues(alpha: 0.12),
                  borderColor: Colors.white,
                  borderStrokeWidth: 2.5,
                ),
              ],
            ),
            PolylineLayer(
              simplificationTolerance: 0,
              polylines: [
                Polyline(
                  points: [
                    ...widget.parentPolygon!,
                    widget.parentPolygon!.first,
                  ],
                  strokeWidth: 4.8,
                  color: Colors.black.withValues(alpha: 0.35),
                  strokeJoin: StrokeJoin.round,
                  strokeCap: StrokeCap.round,
                ),
                Polyline(
                  points: [
                    ...widget.parentPolygon!,
                    widget.parentPolygon!.first,
                  ],
                  strokeWidth: 2.5,
                  color: Colors.white,
                  strokeJoin: StrokeJoin.round,
                  strokeCap: StrokeCap.round,
                ),
              ],
            ),
            Builder(
              builder: (ctx) {
                final centroid = _MiniGISMapPickerState._calculateCentroid(
                  widget.parentPolygon!,
                );
                return MarkerLayer(
                  markers: [
                    Marker(
                      point: centroid,
                      width: 120,
                      height: 20,
                      alignment: Alignment.center,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 5,
                          vertical: 1.5,
                        ),
                        decoration: BoxDecoration(
                          color: const Color(
                            0xFF0F172A,
                          ).withValues(alpha: 0.85),
                          borderRadius: BorderRadius.circular(4),
                          border: Border.all(
                            color: Colors.white.withValues(alpha: 0.9),
                            width: 0.8,
                          ),
                          boxShadow: [
                            BoxShadow(
                              color: Colors.black.withValues(alpha: 0.25),
                              blurRadius: 3,
                            ),
                          ],
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            const Icon(
                              Icons.terrain_outlined,
                              size: 11,
                              color: Colors.white,
                            ),
                            const SizedBox(width: 4),
                            Flexible(
                              child: Text(
                                widget.parentLabel ?? 'Thửa đất (Field)',
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 9.0,
                                  fontWeight: FontWeight.w700,
                                ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                );
              },
            ),
          ],

          // Các Vùng đã có (Zone mẹ hoặc Field khác trên cùng Farm)
          if (_otherPolygons.isNotEmpty) ...[
            PolygonLayer(
              simplificationTolerance: 0,
              polygonCulling: false,
              polygons: _otherPolygons
                  .where((z) {
                    final pts = z['polygon'] as List<LatLng>?;
                    return pts != null && pts.length >= 3;
                  })
                  .map((z) {
                    final pts = z['polygon'] as List<LatLng>;
                    return Polygon(
                      points: pts,
                      color: const Color(0xFF0284C7).withValues(alpha: 0.18),
                      borderColor: const Color(0xFF38BDF8),
                      borderStrokeWidth: 2.2,
                    );
                  })
                  .toList(),
            ),
            PolylineLayer(
              simplificationTolerance: 0,
              polylines: _otherPolygons
                  .where((z) {
                    final pts = z['polygon'] as List<LatLng>?;
                    return pts != null && pts.length >= 3;
                  })
                  .expand((z) {
                    final pts = z['polygon'] as List<LatLng>;
                    return [
                      Polyline(
                        points: [...pts, pts.first],
                        strokeWidth: 4.0,
                        color: Colors.black.withValues(alpha: 0.35),
                        strokeJoin: StrokeJoin.round,
                        strokeCap: StrokeCap.round,
                      ),
                      Polyline(
                        points: [...pts, pts.first],
                        strokeWidth: 2.2,
                        color: const Color(0xFF38BDF8),
                        strokeJoin: StrokeJoin.round,
                        strokeCap: StrokeCap.round,
                      ),
                    ];
                  })
                  .toList(),
            ),
          ],

          // Nhãn tên các Vùng đã có — chỉ vẽ các nhãn không chồng nhau (tính theo vị trí trên màn hình, cập nhật khi zoom/kéo)
          if (_otherPolygons.isNotEmpty)
            Builder(
              builder: (labelCtx) => MarkerLayer(
                markers: _nonOverlappingLabelZones(MapCamera.of(labelCtx))
                    .where((z) {
                      final pts = z['polygon'] as List<LatLng>?;
                      return pts != null && pts.length >= 3;
                    })
                    .map((z) {
                      final pts = z['polygon'] as List<LatLng>;
                      final centroid =
                          _MiniGISMapPickerState._calculateCentroid(pts);
                      final name = z['name']?.toString() ?? 'Vùng đất';
                      final isFieldLevel = widget.level == 'FIELD';
                      return Marker(
                        point: centroid,
                        width: 100,
                        height: 20,
                        alignment: Alignment.center,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 5,
                            vertical: 1.5,
                          ),
                          decoration: BoxDecoration(
                            color: isFieldLevel
                                ? const Color(
                                    0xFF0C4A6E,
                                  ).withValues(alpha: 0.85)
                                : const Color(
                                    0xFF0B5E56,
                                  ).withValues(alpha: 0.85),
                            borderRadius: BorderRadius.circular(4),
                            border: Border.all(
                              color: isFieldLevel
                                  ? const Color(0xFF38BDF8)
                                  : const Color(0xFF34D399),
                              width: 0.8,
                            ),
                          ),
                          child: Text(
                            name,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 9.0,
                              fontWeight: FontWeight.w600,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            textAlign: TextAlign.center,
                          ),
                        ),
                      );
                    })
                    .toList(),
              ),
            ),

          // Polygon ranh giới hiện tại (Màu sắc: BÁO ĐỎ khi tự cắt chéo hoặc vượt ranh giới)
          if (_polygonPoints.length >= 3)
            PolygonLayer(
              key: ValueKey(
                'gis-boundary-polygon-${_polygonPoints.length}-$_isPolygonInvalid',
              ),
              simplificationTolerance: 0,
              polygonCulling: false,
              polygons: [
                Polygon(
                  points: List<LatLng>.from(_polygonPoints),
                  color: _isPolygonInvalid
                      ? const Color(0xFFEF4444).withValues(alpha: 0.38)
                      : const Color(0xFF10B981).withValues(alpha: 0.35),
                  borderColor: _isPolygonInvalid
                      ? const Color(0xFFDC2626)
                      : const Color(0xFF059669),
                  borderStrokeWidth: _isPolygonInvalid ? 3.8 : 3.2,
                ),
              ],
            ),
          // Đường viền nối các đỉnh ranh giới (PolylineLayer chuẩn native của FlutterMap)
          if (_polygonPoints.length >= 2)
            PolylineLayer(
              key: const ValueKey('gis-boundary-outline'),
              simplificationTolerance: 0,
              cullingMargin: null,
              polylines: [
                // Viền bóng lót ngoài (White Halo Casing) giúp đường viền nổi bật tuyệt đối trên ảnh vệ tinh & mọi nền
                Polyline(
                  points: _polygonPoints.length >= 3
                      ? [..._polygonPoints, _polygonPoints.first]
                      : List<LatLng>.from(_polygonPoints),
                  strokeWidth: 6.0,
                  color: Colors.white,
                  strokeJoin: StrokeJoin.round,
                  strokeCap: StrokeCap.round,
                ),
                // Đường nét viền chính màu xanh ngọc bích rực rỡ chuẩn Web (hoặc đỏ cảnh báo)
                Polyline(
                  points: _polygonPoints.length >= 3
                      ? [..._polygonPoints, _polygonPoints.first]
                      : List<LatLng>.from(_polygonPoints),
                  strokeWidth: _isPolygonInvalid ? 3.8 : 3.5,
                  color: _isPolygonInvalid
                      ? const Color(0xFFDC2626)
                      : const Color(0xFF10B981),
                  strokeJoin: StrokeJoin.round,
                  strokeCap: StrokeCap.round,
                ),
              ],
            ),
          // Lớp vẽ trực tiếp (Direct Canvas Vector) đảm bảo 100% ranh giới Thửa đất mẹ,
          // các Zone đã có và Zone mới luôn hiển thị sắc nét trên cả Flutter Web và Mobile mà không bị culling hay lỗi renderer.
          Builder(
            builder: (boundaryContext) {
              final camera = MapCamera.of(boundaryContext);
              if (camera.size.isEmpty ||
                  !camera.size.width.isFinite ||
                  !camera.size.height.isFinite ||
                  camera.size.width <= 0 ||
                  camera.size.height <= 0) {
                return const SizedBox.shrink();
              }

              List<Offset>? parentOffsets;
              if (widget.parentPolygon != null &&
                  widget.parentPolygon!.length >= 3) {
                parentOffsets = widget.parentPolygon!
                    .map(camera.latLngToScreenOffset)
                    .where((o) => o.dx.isFinite && o.dy.isFinite)
                    .toList(growable: false);
              }

              final otherOffsets = <List<Offset>>[];
              for (final z in _otherPolygons) {
                final pts = z['polygon'] as List<LatLng>?;
                if (pts != null && pts.length >= 3) {
                  final offsets = pts
                      .map(camera.latLngToScreenOffset)
                      .where((o) => o.dx.isFinite && o.dy.isFinite)
                      .toList(growable: false);
                  if (offsets.length >= 3) {
                    otherOffsets.add(offsets);
                  }
                }
              }

              List<Offset>? currentOffsets;
              if (_polygonPoints.length >= 2) {
                currentOffsets = _polygonPoints
                    .map(camera.latLngToScreenOffset)
                    .where((o) => o.dx.isFinite && o.dy.isFinite)
                    .toList(growable: false);
              }

              if ((parentOffsets == null || parentOffsets.length < 3) &&
                  otherOffsets.isEmpty &&
                  (currentOffsets == null || currentOffsets.length < 2)) {
                return const SizedBox.shrink();
              }

              return SizedBox(
                width: camera.size.width,
                height: camera.size.height,
                child: IgnorePointer(
                  child: CustomPaint(
                    size: camera.size,
                    painter: _GisBoundaryPainter(
                      points: currentOffsets ?? const [],
                      isInvalid: _isPolygonInvalid,
                      parentPoints: parentOffsets,
                      otherPolygonsPoints: otherOffsets,
                    ),
                  ),
                ),
              );
            },
          ),
          // Marker ghim trên bản đồ (Nếu ở FIELD sẽ cố định chính xác tại tọa độ của Farm)
          if (widget.level == 'FIELD')
            MarkerLayer(
              markers: [
                Marker(
                  point: widget.initialCenter,
                  width: _MiniGISMapPickerState._pinSize,
                  height: _MiniGISMapPickerState._pinSize,
                  alignment: Alignment.topCenter,
                  child: Transform.translate(
                    offset: const Offset(
                      0,
                      -(_MiniGISMapPickerState._pinSize / 2) +
                          _MiniGISMapPickerState._pinTipInset,
                    ),
                    child: Stack(
                      alignment: Alignment.center,
                      children: [
                        Positioned(
                          bottom: _MiniGISMapPickerState._pinTipInset - 2,
                          child: Container(
                            width: 10,
                            height: 4,
                            decoration: BoxDecoration(
                              color: Colors.black.withValues(alpha: 0.35),
                              borderRadius: BorderRadius.circular(10),
                            ),
                          ),
                        ),
                        const Icon(
                          Icons.location_on_rounded,
                          size: _MiniGISMapPickerState._pinSize,
                          color: Color(0xFF0284C7),
                        ),
                        const Positioned(
                          top: 10.75,
                          child: CircleAvatar(
                            radius: 5,
                            backgroundColor: Colors.white,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),

          // Vùng cảm ứng kéo trực tiếp ranh giới
          if (!widget.isReadOnly && _polygonPoints.length >= 3)
            MarkerLayer(
              markers: [
                // Vùng cảm ứng kéo rộng để vuốt ở giữa ô dễ dàng trên mobile (trong suốt, không hiển thị chấm tròn)
                Marker(
                  point: _getPolygonCentroid(),
                  width: _bodyHitSize(),
                  height: _bodyHitSize(),
                  alignment: Alignment.center,
                  child: RawGestureDetector(
                    behavior: HitTestBehavior.translucent,
                    gestures: {
                      _BodyDragRecognizer:
                          GestureRecognizerFactoryWithHandlers<
                            _BodyDragRecognizer
                          >(_BodyDragRecognizer.new, (r) {
                            r.onStart = (_) => AppHaptics.light();
                            r.onUpdate = _onPolygonBodyDragUpdate;
                          }),
                    },
                    child: const SizedBox.expand(),
                  ),
                ),
              ],
            ),

          // Marker các đỉnh ranh giới (#1, #2, #3...) có thể chạm & kéo trực tiếp (chỉ khi được phép sửa)
          if (!widget.isReadOnly && _polygonPoints.isNotEmpty)
            MarkerLayer(
              markers: List.generate(_polygonPoints.length, (idx) {
                final pt = _polygonPoints[idx];
                final isSelected = _selectedVertexIndex == idx;
                final isInvalid = _isVertexInvalid(pt);
                final isBeingDragged = _isDraggingVertex && isSelected;

                return Marker(
                  point: pt,
                  width: 72,
                  height: 72,
                  alignment: Alignment.center,
                  child: RawGestureDetector(
                    behavior: HitTestBehavior.opaque,
                    gestures: {
                      _VertexDragRecognizer:
                          GestureRecognizerFactoryWithHandlers<
                            _VertexDragRecognizer
                          >(_VertexDragRecognizer.new, (r) {
                            r.onStart = (d) => _onVertexDragStart(idx, d);
                            r.onUpdate = (d) => _onVertexDragUpdate(idx, d);
                            r.onEnd = (_) => _onVertexDragEnd();
                            r.onCancel = _onVertexDragEnd;
                          }),
                    },
                    child: Stack(
                      alignment: Alignment.center,
                      clipBehavior: Clip.none,
                      children: [
                        // Vùng nhận cảm ứng ngón tay 72x72px rộng rãi, chống trượt
                        Container(
                          width: 72,
                          height: 72,
                          color: Colors.transparent,
                        ),
                        // Vòng halo phát sáng xung quanh khi đang chọn hoặc đang kéo
                        if (isSelected || isBeingDragged)
                          Container(
                            width: 38,
                            height: 38,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color:
                                  (isInvalid
                                          ? const Color(0xFFEF4444)
                                          : const Color(0xFF10B981))
                                      .withValues(alpha: 0.25),
                              border: Border.all(
                                color: isInvalid
                                    ? const Color(
                                        0xFFEF4444,
                                      ).withValues(alpha: 0.6)
                                    : const Color(
                                        0xFF34D399,
                                      ).withValues(alpha: 0.8),
                                width: 1.5,
                              ),
                            ),
                          ),
                        // Điểm chấm tròn vertex
                        Container(
                          width: (isSelected || isInvalid) ? 22 : 17,
                          height: (isSelected || isInvalid) ? 22 : 17,
                          decoration: BoxDecoration(
                            color: isInvalid
                                ? const Color(0xFFEF4444)
                                : isSelected
                                ? const Color(0xFF059669)
                                : const Color(0xFF10B981),
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: Colors.white,
                              width: (isSelected || isInvalid) ? 2.8 : 2.2,
                            ),
                            boxShadow: [
                              BoxShadow(
                                color: isInvalid
                                    ? const Color(
                                        0xFFEF4444,
                                      ).withValues(alpha: 0.6)
                                    : Colors.black.withValues(alpha: 0.4),
                                blurRadius: isInvalid ? 8 : 6,
                                offset: const Offset(0, 1.5),
                              ),
                            ],
                          ),
                        ),
                        // Nhãn Pill: #1, #2, #3, #4
                        Positioned(
                          top: (isSelected || isBeingDragged) ? 4 : 8,
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 1.5,
                            ),
                            decoration: BoxDecoration(
                              color: isInvalid
                                  ? const Color(0xFFDC2626)
                                  : isSelected
                                  ? const Color(0xFF047857)
                                  : const Color(0xFF047857),
                              borderRadius: BorderRadius.circular(4),
                              border: Border.all(
                                color: isInvalid
                                    ? const Color(0xFFFEE2E2)
                                    : isSelected
                                    ? Colors.white
                                    : const Color(0x6634D399),
                                width: isSelected ? 1.2 : 0.8,
                              ),
                              boxShadow: [
                                BoxShadow(
                                  color: Colors.black.withValues(alpha: 0.35),
                                  blurRadius: 4,
                                  offset: const Offset(0, 1),
                                ),
                              ],
                            ),
                            child: Text(
                              '#${idx + 1}${isInvalid ? ' ⚠️' : ''}',
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 10.5,
                                fontWeight: FontWeight.bold,
                                fontFamily: 'monospace',
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              }),
            ),

          // Node thiết bị đã chấm toạ độ (cảm biến xanh dương, van/bơm cam; offline xám). Chạm để xem chi tiết Node.
          if (widget.nodeMarkers.isNotEmpty)
            MarkerLayer(
              markers: [
                for (final n in widget.nodeMarkers)
                  Marker(
                    point: n.point,
                    width: 36,
                    height: 36,
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () {
                        if (widget.onNodeTap != null) {
                          widget.onNodeTap!(n);
                        } else {
                          _showNodeInfoSheet(n);
                        }
                      },
                      child: Center(
                        child: Container(
                          key: const Key('gis_node_marker'),
                          width: 28,
                          height: 28,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color:
                                n.status.toLowerCase() == 'online' ||
                                    n.status.isEmpty
                                ? const Color(0xFF059669)
                                : const Color(0xFF64748B),
                            // Node nằm ngoài ranh giới Zone: viền đỏ để dễ thấy toạ độ sai.
                            border: Border.all(
                              color:
                                  _polygonPoints.length >= 3 &&
                                      !pointInPolygon(n.point, _polygonPoints)
                                  ? const Color(0xFFDC2626)
                                  : Colors.white,
                              width: 2,
                            ),
                            boxShadow: [
                              BoxShadow(
                                color: Colors.black.withValues(alpha: 0.35),
                                blurRadius: 4,
                              ),
                            ],
                          ),
                          child: Icon(
                            n.type == 'ActuatorNode'
                                ? Icons.water_drop
                                : Icons.sensors,
                            size: 14,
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
    ];
  }

  void _showNodeInfoSheet(MapNodeMarker n) {
    AppHaptics.light();
    final isOnline = n.status.toLowerCase() == 'online';
    final isActuator = n.type == 'ActuatorNode';
    final outside =
        _polygonPoints.length >= 3 && !pointInPolygon(n.point, _polygonPoints);
    final accent = isOnline || n.status.isEmpty
        ? const Color(0xFF059669)
        : const Color(0xFF64748B);
    showModalBottomSheet<void>(
      context: context,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 14, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(
                    color: const Color(0xFFCBD5E1),
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  Container(
                    width: 42,
                    height: 42,
                    decoration: BoxDecoration(
                      color: accent.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Icon(
                      isActuator ? Icons.water_drop : Icons.sensors,
                      color: accent,
                      size: 22,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          n.label,
                          style: const TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.bold,
                            color: Color(0xFF0F172A),
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          displayDeviceType(n.type),
                          style: const TextStyle(
                            fontSize: 12,
                            color: Color(0xFF64748B),
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (n.status.isNotEmpty)
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: isOnline
                            ? const Color(0xFFECFDF5)
                            : const Color(0xFFF1F5F9),
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(
                          color: isOnline
                              ? const Color(0xFFA7F3D0)
                              : const Color(0xFFE2E8F0),
                        ),
                      ),
                      child: Text(
                        displayDeviceStatus(n.status),
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                          color: isOnline
                              ? const Color(0xFF047857)
                              : const Color(0xFF64748B),
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 14),
              const Divider(height: 1, color: Color(0xFFE2E8F0)),
              const SizedBox(height: 12),
              if (n.hardwareAddress.isNotEmpty && n.hardwareAddress != n.label)
                _nodeInfoRow('Mã phần cứng', n.hardwareAddress),
              _nodeInfoRow(
                'Tọa độ GPS',
                '${n.point.latitude.toStringAsFixed(6)}, ${n.point.longitude.toStringAsFixed(6)}',
              ),
              _nodeInfoRow(
                'Vị trí so với ranh giới',
                outside ? 'Ngoài ranh giới Zone' : 'Trong ranh giới Zone',
                valueColor: outside
                    ? const Color(0xFFDC2626)
                    : const Color(0xFF047857),
              ),
              if (n.batteryPercent != null)
                _nodeInfoRow('Pin', '${n.batteryPercent}%'),
              if (n.rssiDbm != null)
                _nodeInfoRow('Tín hiệu LoRa (RSSI)', '${n.rssiDbm} dBm'),
              if (n.installationNotes.isNotEmpty)
                _nodeInfoRow('Ghi chú lắp đặt', n.installationNotes),
            ],
          ),
        ),
      ),
    );
  }

  Widget _nodeInfoRow(String label, String value, {Color? valueColor}) =>
      Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: 140,
              child: Text(
                label,
                style: const TextStyle(
                  fontSize: 12.5,
                  color: Color(0xFF64748B),
                ),
              ),
            ),
            Expanded(
              child: Text(
                value,
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  color: valueColor ?? const Color(0xFF0F172A),
                ),
              ),
            ),
          ],
        ),
      );
}

class _GisBoundaryPainter extends CustomPainter {
  const _GisBoundaryPainter({
    required this.points,
    required this.isInvalid,
    this.parentPoints,
    this.otherPolygonsPoints = const [],
  });

  final List<Offset> points;
  final bool isInvalid;
  final List<Offset>? parentPoints;
  final List<List<Offset>> otherPolygonsPoints;

  @override
  void paint(Canvas canvas, Size size) {
    // 1. Vẽ Ranh giới Thửa đất mẹ (Field) — Màu TRẮNG nổi bật với halo đen tương phản cao
    if (parentPoints != null && parentPoints!.length >= 3) {
      final path = Path()
        ..moveTo(parentPoints!.first.dx, parentPoints!.first.dy);
      for (int i = 1; i < parentPoints!.length; i++) {
        path.lineTo(parentPoints![i].dx, parentPoints![i].dy);
      }
      path.close();

      // Tô nền trắng mờ
      final fillPaint = Paint()
        ..style = PaintingStyle.fill
        ..color = Colors.white.withValues(alpha: 0.12);
      canvas.drawPath(path, fillPaint);

      // Halo bóng đen ngoài viền trắng
      final haloStroke = Paint()
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..color = Colors.black.withValues(alpha: 0.45)
        ..strokeWidth = 4.8;
      canvas.drawPath(path, haloStroke);

      // Viền trắng sắc nét
      final strokePaint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..color = Colors.white
        ..strokeWidth = 2.5;
      canvas.drawPath(path, strokePaint);
    }

    // 2. Vẽ Các Zone đã có trong cùng Thửa đất — Màu XANH DƯƠNG / CYAN nổi bật
    for (final poly in otherPolygonsPoints) {
      if (poly.length >= 3) {
        final path = Path()..moveTo(poly.first.dx, poly.first.dy);
        for (int i = 1; i < poly.length; i++) {
          path.lineTo(poly[i].dx, poly[i].dy);
        }
        path.close();

        // Tô nền xanh dương mờ
        final fillPaint = Paint()
          ..style = PaintingStyle.fill
          ..color = const Color(0xFF0284C7).withValues(alpha: 0.18);
        canvas.drawPath(path, fillPaint);

        // Halo bóng đen
        final haloStroke = Paint()
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round
          ..color = Colors.black.withValues(alpha: 0.40)
          ..strokeWidth = 4.0;
        canvas.drawPath(path, haloStroke);

        // Viền xanh cyan
        final strokePaint = Paint()
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round
          ..color = const Color(0xFF38BDF8)
          ..strokeWidth = 2.2;
        canvas.drawPath(path, strokePaint);
      }
    }

    // 3. Vẽ Ranh giới Zone hiện tại đang chỉnh/vẽ — Màu XANH LÁ (hoặc ĐỎ khi vi phạm)
    if (points.length >= 2) {
      final closed = points.length >= 3;

      // Xây dựng path bằng moveTo/lineTo thủ công thay vì addPolygon
      // để tương thích 100% với HTML5 Canvas2D, WebGL và Impeller mà không bị rụng nét trên Web.
      final path = Path();
      path.moveTo(points.first.dx, points.first.dy);
      for (int i = 1; i < points.length; i++) {
        path.lineTo(points[i].dx, points[i].dy);
      }
      if (closed) {
        path.close();
      }

      final color = isInvalid
          ? const Color(0xFFDC2626)
          : const Color(0xFF10B981);

      // Tô nền polygon bán trong suốt
      if (closed) {
        final fillPaint = Paint()
          ..style = PaintingStyle.fill
          ..color =
              (isInvalid ? const Color(0xFFEF4444) : const Color(0xFF10B981))
                  .withValues(alpha: 0.35);
        canvas.drawPath(path, fillPaint);
      }

      // Viền trắng phát sáng lót ngoài (Halo Casing 6.0px) giúp đường viền nổi bật trên mọi nền
      final haloStroke = Paint()
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..color = Colors.white
        ..strokeWidth = 6.0;
      canvas.drawPath(path, haloStroke);

      // Viền màu chính nối từng cặp đỉnh (#1 -> #2 -> #3 -> #4 -> #1)
      final mainStroke = Paint()
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..color = color
        ..strokeWidth = isInvalid ? 3.8 : 3.5;
      canvas.drawPath(path, mainStroke);
    }
  }

  @override
  bool shouldRepaint(_GisBoundaryPainter oldDelegate) => true;
}
