part of '../mini_gis_map_picker.dart';

extension _MiniGISMapPickerStateOverlays on _MiniGISMapPickerState {
  List<Widget> _topOverlaysSection(BuildContext context, double currentHeight) {
    return [
      // Ghim cố định ở tâm màn hình (chỉ hiện khi định vị Farm, ẩn ở FIELD & ZONE để không vướng ô ranh giới)
      if (widget.level == 'FARM')
        Center(
          child: IgnorePointer(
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
                    color: Color(0xFFEA4335),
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
        ),

      // Top-Left Realtime HUD Info Badge (4 đỉnh | Diện tích m² chuẩn web - chỉ cho FIELD/ZONE)
      if (widget.level != 'FARM')
        Positioned(
          // Nằm dưới hàng nút chọn loại bản đồ: cùng hàng thì ô diện tích bị che mất trên màn hẹp.
          top: 42,
          left: 8,
          // Ô chỉ để đọc: chạm/kéo xuyên qua để đỉnh nằm dưới ô vẫn thao tác được.
          child: IgnorePointer(
            child: Container(
              key: const ValueKey('gis-area-chip'),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(
                color: _isPolygonInvalid
                    ? const Color(0xFFDC2626)
                    : Colors.white.withValues(alpha: 0.95),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(
                  color: _isPolygonInvalid
                      ? const Color(0xFFB91C1C)
                      : const Color(0xFFCBD5E1),
                  width: 1,
                ),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.08),
                    blurRadius: 6,
                    offset: const Offset(0, 2),
                  ),
                ],
              ),
              child: _areaChipContent(
                _polygonPoints.length >= 3
                    ? Text(
                        '${_polygonPoints.length} đỉnh · Diện tích: ${_formatAreaM2(_calculateApproxAreaM2(_polygonPoints))} m²',
                        style: TextStyle(
                          color: _isPolygonInvalid
                              ? Colors.white
                              : const Color(0xFF047857),
                          fontWeight: FontWeight.bold,
                          fontSize: 12,
                        ),
                      )
                    : Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(
                            Icons.grid_view_rounded,
                            size: 13,
                            color: Color(0xFF047857),
                          ),
                          const SizedBox(width: 5),
                          ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 160),
                            child: Text(
                              'Cần ít nhất 3 đỉnh (đang có ${_polygonPoints.length})',
                              style: const TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                                color: Color(0xFF0F172A),
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ],
                      ),
              ),
            ),
          ),
        ),

      // Với FARM: hiển thị địa danh tại vị trí ghim
      if (widget.level == 'FARM')
        Positioned(
          top: 8,
          left: 8,
          child: Container(
            key: const ValueKey('gis-farm-address-chip'),
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.95),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: const Color(0xFFCBD5E1), width: 1),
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
                const Icon(
                  Icons.location_on,
                  size: 13,
                  color: Color(0xFF047857),
                ),
                const SizedBox(width: 5),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 160),
                  child: Text(
                    _displayPlaceName,
                    style: const TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      color: Color(0xFF0F172A),
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
          ),
        ),

      // Top-Right Map Mode Pill (OSM / Đường phố / Vệ tinh chuẩn web GISLocationPicker)
      Positioned(
        top: 8,
        right: 8,
        child: Container(
          padding: const EdgeInsets.all(2.5),
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: 0.95),
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: const Color(0xFFCBD5E1), width: 1),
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
              _buildMapTypeTab('osm', 'OSM'),
              _buildMapTypeTab('street', 'Đường phố'),
              _buildMapTypeTab('satellite', 'Vệ tinh'),
            ],
          ),
        ),
      ),
    ];
  }

  /// Ô số liệu góc trên: vùng đang vẽ, và dòng diện tích Thửa đất mẹ khi vẽ Zone.
  Widget _areaChipContent(Widget current) {
    final parentArea = _parentAreaText;
    if (parentArea == null) return current;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        current,
        const SizedBox(height: 2),
        Text(
          'Thửa đất: $parentArea',
          key: const ValueKey('gis-parent-area'),
          style: TextStyle(
            color: _isPolygonInvalid ? Colors.white : const Color(0xFF0369A1),
            fontWeight: FontWeight.w700,
            fontSize: 11,
          ),
        ),
      ],
    );
  }

  Widget _buildMapTypeTab(String type, String label) {
    final isActive = _mapType == type;
    return GestureDetector(
      onTap: () {
        AppHaptics.selection();
        _rebuild(() => _mapType = type);
      },
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        decoration: BoxDecoration(
          color: isActive ? const Color(0xFF047857) : Colors.transparent,
          borderRadius: BorderRadius.circular(5),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 11,
            fontWeight: isActive ? FontWeight.bold : FontWeight.w500,
            color: isActive ? Colors.white : const Color(0xFF334155),
          ),
        ),
      ),
    );
  }

  /// 27112 → "27.112" (dấu chấm ngăn nhóm nghìn, theo cách đọc số của Việt Nam).
  String _formatAreaM2(double v) => v.round().toString().replaceAllMapped(
    RegExp(r'\B(?=(\d{3})+(?!\d))'),
    (_) => '.',
  );

  List<Widget> _bottomOverlaysSection() {
    return [
      // Floating Controls (Bottom-Right): Nút zoom, GPS & Nút "Mở rộng Map" xanh lá chuẩn Web
      Positioned(
        bottom: 24,
        right: 8,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            // Cụm nút công cụ nhỏ (GPS, Zoom +/-)
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (!_isLockedCenter && !widget.isReadOnly) ...[
                  Material(
                    color: Colors.white.withValues(alpha: 0.95),
                    borderRadius: BorderRadius.circular(8),
                    elevation: 2,
                    child: InkWell(
                      borderRadius: BorderRadius.circular(8),
                      onTap: () {
                        AppHaptics.light();
                        _openLocationSearch();
                      },
                      child: const SizedBox(
                        width: 44,
                        height: 44,
                        child: Icon(
                          Icons.search,
                          size: 18,
                          color: Color(0xFF0F172A),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 5),
                ],
                Material(
                  color: Colors.white.withValues(alpha: 0.95),
                  borderRadius: BorderRadius.circular(8),
                  elevation: 2,
                  child: InkWell(
                    borderRadius: BorderRadius.circular(8),
                    onTap: () {
                      AppHaptics.selection();
                      final fit = _boundaryCameraFit();
                      if (fit != null) {
                        _mapController.fitCamera(fit);
                      } else {
                        _moveTo(widget.initialCenter, zoom: widget.initialZoom);
                      }
                    },
                    child: const SizedBox(
                      width: 44,
                      height: 44,
                      child: Icon(
                        Icons.gps_fixed_rounded,
                        size: 18,
                        color: Color(0xFF1A73E8),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 5),
                Material(
                  color: Colors.white.withValues(alpha: 0.95),
                  borderRadius: BorderRadius.circular(8),
                  elevation: 2,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      InkWell(
                        borderRadius: const BorderRadius.horizontal(
                          left: Radius.circular(8),
                        ),
                        onTap: () {
                          AppHaptics.light();
                          try {
                            final nextZoom = (_mapController.camera.zoom + 1.0)
                                .clamp(9.0, 20.0);
                            _mapController.move(
                              _mapController.camera.center,
                              nextZoom,
                            );
                          } catch (_) {}
                        },
                        child: const SizedBox(
                          width: 44,
                          height: 44,
                          child: Icon(
                            Icons.add,
                            size: 18,
                            color: Colors.black87,
                          ),
                        ),
                      ),
                      Container(
                        width: 1,
                        height: 20,
                        color: const Color(0xFFE2E8F0),
                      ),
                      InkWell(
                        borderRadius: const BorderRadius.horizontal(
                          right: Radius.circular(8),
                        ),
                        onTap: () {
                          AppHaptics.light();
                          try {
                            final nextZoom = (_mapController.camera.zoom - 1.0)
                                .clamp(9.0, 20.0);
                            _mapController.move(
                              _mapController.camera.center,
                              nextZoom,
                            );
                          } catch (_) {}
                        },
                        child: const SizedBox(
                          width: 44,
                          height: 44,
                          child: Icon(
                            Icons.remove,
                            size: 18,
                            color: Colors.black87,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            // Nút "Mở rộng Map" xanh lá chuẩn Web Image 3
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () {
                AppHaptics.light();
                _rebuild(() {
                  _isExpanded = !_isExpanded;
                });
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  if (mounted) _fitAllBoundaries();
                });
              },
              child: Container(
                constraints: const BoxConstraints(minHeight: 44),
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 7.5,
                ),
                decoration: BoxDecoration(
                  color: const Color(0xFF047857),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                    color: const Color(0xFF34D399).withValues(alpha: 0.9),
                    width: 1,
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: const Color(0xFF047857).withValues(alpha: 0.35),
                      blurRadius: 8,
                      offset: const Offset(0, 2),
                    ),
                  ],
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      _isExpanded
                          ? Icons.close_fullscreen_rounded
                          : Icons.open_in_full_rounded,
                      size: 14,
                      color: Colors.white,
                    ),
                    const SizedBox(width: 5),
                    Text(
                      _isExpanded ? 'Thu nhỏ' : 'Mở rộng bản đồ',
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 12,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),

      // Attribution Leaflet / OpenStreetMap chuẩn web GISLocationPicker
      Positioned(
        bottom: 3,
        right: 8,
        child: IgnorePointer(
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.8),
              borderRadius: BorderRadius.circular(3),
            ),
            // Ghi nguồn đúng lớp bản đồ đang hiện: OSM hay ô bản đồ Google (Đường phố / Vệ tinh).
            child: Text(
              _mapType == 'osm'
                  ? '© OpenStreetMap contributors'
                  : 'Dữ liệu bản đồ © Google',
              style: const TextStyle(
                fontSize: 8.5,
                color: Color(0xFF64748B),
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
        ),
      ),
    ];
  }

  List<Widget> _mapFooter() {
    // Đè lên vùng khác (Thửa đất / Zone) hoặc, ở cấp ZONE, đỉnh ra ngoài Thửa đất: hiện thanh cảnh báo đỏ.
    final overlapName = widget.isReadOnly ? null : _validity().overlap;
    final showOutsideWarning =
        overlapName != null ||
        (!widget.isReadOnly &&
            widget.level == 'ZONE' &&
            _hasPointOutsideParent);
    return [
      if (!widget.isReadOnly &&
          widget.level == 'ZONE' &&
          (widget.parentPolygon?.length ?? 0) >= 3)
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Wrap(
            key: const ValueKey('gis-legend'),
            spacing: 12,
            runSpacing: 6,
            children: [
              _legendItem('Thửa đất mẹ', Colors.white, const Color(0xFF64748B)),
              if (_otherPolygons.isNotEmpty)
                _legendItem(
                  'Zone khác',
                  const Color(0xFFBAE6FD),
                  const Color(0xFF0284C7),
                ),
              _legendItem(
                'Hiện tại (ZONE)',
                _isPolygonInvalid
                    ? const Color(0xFFEF4444)
                    : const Color(0xFF10B981),
              ),
            ],
          ),
        ),
      if (widget.isReadOnly ||
          _selectedVertexIndex != null ||
          showOutsideWarning)
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 200),
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            decoration: BoxDecoration(
              color: showOutsideWarning
                  ? const Color(0xFFDC2626) // Cảnh báo đỏ nổi bật
                  : Colors.black.withValues(alpha: 0.85),
              borderRadius: BorderRadius.circular(6),
              boxShadow: [
                BoxShadow(
                  color: showOutsideWarning
                      ? Colors.red.withValues(alpha: 0.5)
                      : Colors.black.withValues(alpha: 0.25),
                  blurRadius: 6,
                  offset: const Offset(0, 1),
                ),
              ],
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  widget.isReadOnly
                      ? Icons.lock_outline_rounded
                      : (showOutsideWarning
                            ? Icons.warning_amber_rounded
                            : Icons.touch_app_rounded),
                  size: 13,
                  color: widget.isReadOnly
                      ? const Color(0xFF38BDF8)
                      : Colors.white,
                ),
                const SizedBox(width: 5),
                Expanded(
                  child: Text(
                    widget.isReadOnly
                        ? 'Ranh giới GIS đang khóa cố định • Bấm "Sửa GIS" để điều chỉnh'
                        : (overlapName != null
                              ? 'CẢNH BÁO: Đang chồng đè lên "$overlapName"! Vui lòng điều chỉnh lại.'
                              : showOutsideWarning
                              ? 'CẢNH BÁO: Đỉnh đang nằm ngoài Thửa đất! Vui lòng kéo lại vào trong.'
                              : (_selectedVertexIndex != null
                                    ? 'Đang chọn đỉnh #${_selectedVertexIndex! + 1}: Chạm điểm mới trên bản đồ hoặc kéo đỉnh ➔'
                                    : 'Chạm 1 đỉnh để chọn • Chạm điểm mới để dời • Kéo đĩa giữa để di chuyển ô')),
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 11,
                      fontWeight: showOutsideWarning
                          ? FontWeight.bold
                          : FontWeight.w500,
                    ),
                  ),
                ),
                if (!widget.isReadOnly &&
                    _selectedVertexIndex != null &&
                    _polygonPoints.length > 3) ...[
                  const SizedBox(width: 4),
                  InkWell(
                    onTap: _deleteSelectedVertex,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 5,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0xFFEF4444),
                        borderRadius: BorderRadius.circular(4),
                      ),
                      child: const Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.delete_outline,
                            size: 10,
                            color: Colors.white,
                          ),
                          SizedBox(width: 2),
                          Text(
                            'Xóa đỉnh',
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: 11,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
                if (!widget.isReadOnly && _selectedVertexIndex != null) ...[
                  const SizedBox(width: 4),
                  InkWell(
                    onTap: () => _rebuild(() => _selectedVertexIndex = null),
                    child: Container(
                      padding: const EdgeInsets.all(2),
                      decoration: BoxDecoration(
                        color: Colors.white24,
                        borderRadius: BorderRadius.circular(4),
                      ),
                      child: const Icon(
                        Icons.close,
                        size: 11,
                        color: Colors.white,
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
    ];
  }

  Widget _legendItem(String label, Color fill, [Color? border]) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Container(
        width: 12,
        height: 12,
        decoration: BoxDecoration(
          color: fill,
          border: border == null ? null : Border.all(color: border),
          borderRadius: BorderRadius.circular(3),
        ),
      ),
      const SizedBox(width: 5),
      Text(
        label,
        style: const TextStyle(fontSize: 11, color: Color(0xFF334155)),
      ),
    ],
  );
}
