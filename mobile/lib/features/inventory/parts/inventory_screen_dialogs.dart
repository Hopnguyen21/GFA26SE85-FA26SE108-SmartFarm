part of '../inventory_screen.dart';

extension _InventoryScreenStateDialogs on _InventoryScreenState {
  /// Số thực người dùng gõ; chấp nhận dấu phẩy kiểu Việt (1,5). null khi không phải số hữu hạn.
  double? _parseQty(String raw) {
    final v = double.tryParse(raw.trim().replaceAll(',', '.'));
    return v != null && v.isFinite ? v : null;
  }

  void _showAdjustStockModal(
    BuildContext context,
    FarmProvider provider,
    MaterialInventoryModel item,
  ) {
    var busy = false;
    final qtyCtrl = TextEditingController(
      text: item.quantity.toStringAsFixed(
        item.quantity.truncateToDouble() == item.quantity ? 0 : 1,
      ),
    );

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.of(ctx).viewInsets.bottom),
        child: Container(
          decoration: const BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
          ),
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    'Điều Chỉnh Số Lượng Tồn',
                    style: const TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 16,
                      color: Color(0xFF0F172A),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Đóng',
                    icon: const Icon(Icons.close, size: 20),
                    onPressed: () => Navigator.pop(ctx),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                item.materialName,
                style: const TextStyle(fontSize: 12, color: Color(0xFF64748B)),
              ),
              const SizedBox(height: 16),
              TextField(
                controller: qtyCtrl,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                decoration: InputDecoration(
                  labelText: 'Số lượng tồn mới (${item.unit})',
                  hintText: 'Nhập số lượng thực tế trong kho',
                  suffixText: item.unit,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
              ),
              const SizedBox(height: 16),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton.icon(
                  onPressed: () async {
                    if (busy)
                      return; // chặn bấm đúp: mỗi lần bấm là một dòng trong sổ kho
                    final messenger = ScaffoldMessenger.of(context);
                    final newQty = _parseQty(qtyCtrl.text);
                    if (newQty == null || newQty < 0) {
                      messenger.showSnackBar(
                        const SnackBar(
                          content: Text(
                            'Nhập số lượng tồn là một số không âm (ví dụ 12 hoặc 1,5).',
                          ),
                        ),
                      );
                      return;
                    }
                    final diff = newQty - item.quantity;
                    if (diff == 0) {
                      Navigator.pop(ctx);
                      return;
                    }
                    if (diff > 0 && provider.currentRole != 'OWNER') {
                      if (messenger.mounted) {
                        messenger.showSnackBar(
                          const SnackBar(
                            content: Text(
                              'Chỉ Chủ trang trại mới có quyền nhập thêm vật tư vào kho.',
                            ),
                          ),
                        );
                      }
                      return;
                    }
                    busy = true;
                    try {
                      String? error;
                      if (diff > 0) {
                        error = await provider.receiveStock(
                          item.inventoryId,
                          diff,
                        );
                      } else {
                        // Xuất kho phải ghi rõ Zone sử dụng để giữ lịch sử.
                        final farmZones = provider.allZones
                            .where((z) => z.farmId == provider.selectedFarmId)
                            .toList();
                        if (farmZones.isEmpty) {
                          if (messenger.mounted) {
                            messenger.showSnackBar(
                              const SnackBar(
                                content: Text(
                                  'Trang trại chưa có phân khu (Zone) nào để xuất vật tư.',
                                ),
                              ),
                            );
                          }
                          return;
                        }
                        final zoneId = await showDialog<String>(
                          context: ctx,
                          builder: (dCtx) => SimpleDialog(
                            title: const Text(
                              'Xuất cho Zone nào?',
                              style: TextStyle(fontSize: 15),
                            ),
                            children: [
                              // Chỉ Zone của trang trại đang chọn: sổ kho thuộc từng trang trại, Zone trang trại khác sẽ bị backend từ chối.
                              for (final z in farmZones)
                                SimpleDialogOption(
                                  onPressed: () =>
                                      Navigator.pop(dCtx, z.zoneId),
                                  child: Text(z.name),
                                ),
                            ],
                          ),
                        );
                        if (zoneId == null) return;
                        List<TaskModel> tasks = const [];
                        try {
                          tasks = await TaskApi.getTasks(
                            provider.selectedFarmId,
                          );
                        } catch (_) {
                          // Không chặn xuất dùng chung cho khu vực nếu tải danh sách công việc thất bại.
                        }
                        if (!ctx.mounted) return;
                        const closedTaskStatuses = {
                          'Cancelled',
                          'Failed',
                          'Declined',
                        };
                        final targetZoneLower = zoneId.toLowerCase();
                        final seasonTasks = tasks.where(
                          (task) =>
                              task.zoneId?.toLowerCase() == targetZoneLower &&
                              task.plantingSeasonId != null &&
                              !task.isCompleted &&
                              !closedTaskStatuses.contains(task.status),
                        );
                        final taskId = await showDialog<String>(
                          context: ctx,
                          builder: (dialogContext) => SimpleDialog(
                            title: const Text('Công việc sử dụng vật tư'),
                            children: [
                              for (final task in seasonTasks)
                                SimpleDialogOption(
                                  onPressed: () =>
                                      Navigator.pop(dialogContext, task.taskId),
                                  child: Text(
                                    '${task.title}'
                                    '${task.taskType == 'Other' ? '' : ' (${farmTaskTypeLabels[task.taskType] ?? task.taskType})'}'
                                    ' · ${task.plantingSeasonName ?? 'Mùa vụ'}',
                                  ),
                                ),
                              SimpleDialogOption(
                                onPressed: () =>
                                    Navigator.pop(dialogContext, ''),
                                child: const Text(
                                  'Xuất dùng chung cho khu vực',
                                ),
                              ),
                            ],
                          ),
                        );
                        if (taskId == null) return;
                        error = await provider.issueStock(
                          item.inventoryId,
                          -diff,
                          zoneId,
                          taskId: taskId.isEmpty ? null : taskId,
                        );
                      }
                      if (error != null) {
                        if (messenger.mounted) {
                          messenger.showSnackBar(
                            SnackBar(content: Text(error)),
                          );
                        }
                        return;
                      }
                      if (ctx.mounted) Navigator.pop(ctx);
                      if (messenger.mounted) {
                        messenger.showSnackBar(
                          SnackBar(
                            content: Text(
                              'Đã cập nhật tồn kho: $newQty ${item.unit}',
                            ),
                          ),
                        );
                      }
                    } catch (error) {
                      if (messenger.mounted) {
                        messenger.showSnackBar(
                          SnackBar(content: Text(userFacingError(error))),
                        );
                      }
                    } finally {
                      busy = false;
                    }
                  },
                  icon: const Icon(Icons.check, size: 18),
                  label: const Text(
                    'XÁC NHẬN CẬP NHẬT TỒN KHO',
                    style: TextStyle(fontWeight: FontWeight.bold),
                  ),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF047857),
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    ).then((_) => disposeControllersLater([qtyCtrl]));
  }

  void _showAddMaterialModal(BuildContext context, FarmProvider provider) {
    final nameCtrl = TextEditingController();
    final qtyCtrl = TextEditingController(text: '100');
    final unitCtrl = TextEditingController(text: 'kg');
    final minStockCtrl = TextEditingController(text: '20');
    String selectedCat = 'FERTILIZER';
    var adding = false;

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) => Padding(
          padding: EdgeInsets.only(
            bottom: MediaQuery.of(ctx).viewInsets.bottom,
          ),
          child: Container(
            decoration: const BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
            ),
            padding: const EdgeInsets.all(20),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text(
                        'Nhập Thêm Vật Tư Mới Vào Kho',
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 16,
                          color: Color(0xFF0F172A),
                        ),
                      ),
                      IconButton(
                        tooltip: 'Đóng',
                        icon: const Icon(Icons.close, size: 20),
                        onPressed: () => Navigator.pop(ctx),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: nameCtrl,
                    decoration: InputDecoration(
                      labelText: 'Tên vật tư nông nghiệp *',
                      hintText:
                          'Ví dụ: Phân bón Kali Clorua, Hạt giống Ớt chuông...',
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: DropdownButtonFormField<String>(
                          initialValue: selectedCat,
                          decoration: InputDecoration(
                            labelText: 'Phân loại',
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(10),
                            ),
                          ),
                          items: const [
                            DropdownMenuItem(
                              value: 'FERTILIZER',
                              child: Text(
                                'Phân Bón',
                                style: TextStyle(fontSize: 12),
                              ),
                            ),
                            DropdownMenuItem(
                              value: 'SEED',
                              child: Text(
                                'Hạt Giống',
                                style: TextStyle(fontSize: 12),
                              ),
                            ),
                            DropdownMenuItem(
                              value: 'PESTICIDE',
                              child: Text(
                                'Thuốc Sinh Học',
                                style: TextStyle(fontSize: 12),
                              ),
                            ),
                            DropdownMenuItem(
                              value: 'EQUIPMENT',
                              child: Text(
                                'Vật Tư & Tưới',
                                style: TextStyle(fontSize: 12),
                              ),
                            ),
                            DropdownMenuItem(
                              value: 'GROWING_MEDIUM',
                              child: Text(
                                'Giá Thể',
                                style: TextStyle(fontSize: 12),
                              ),
                            ),
                            DropdownMenuItem(
                              value: 'OTHER',
                              child: Text(
                                'Khác',
                                style: TextStyle(fontSize: 12),
                              ),
                            ),
                          ],
                          onChanged: (val) => setModalState(
                            () => selectedCat = val ?? 'FERTILIZER',
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: qtyCtrl,
                          keyboardType: const TextInputType.numberWithOptions(
                            decimal: true,
                          ),
                          decoration: InputDecoration(
                            labelText: 'Số lượng nhập',
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(10),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: TextField(
                          controller: unitCtrl,
                          decoration: InputDecoration(
                            labelText: 'Đơn vị tính (kg, lít, cuộn)',
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(10),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: minStockCtrl,
                          keyboardType: const TextInputType.numberWithOptions(
                            decimal: true,
                          ),
                          decoration: InputDecoration(
                            labelText: 'Mức tồn tối thiểu',
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(10),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 20),
                  SizedBox(
                    width: double.infinity,
                    child: ElevatedButton.icon(
                      onPressed: () async {
                        if (adding) return; // chặn bấm đúp (tạo trùng vật tư)
                        final name = nameCtrl.text.trim();
                        if (name.isEmpty) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(
                              content: Text('Vui lòng nhập tên vật tư'),
                            ),
                          );
                          return;
                        }
                        // Số sai (chữ, âm) phải báo lỗi, không được lặng lẽ đổi thành 0 rồi vẫn tạo vật tư.
                        final qty = _parseQty(qtyCtrl.text);
                        final minStock = _parseQty(minStockCtrl.text);
                        if (qty == null ||
                            qty < 0 ||
                            minStock == null ||
                            minStock < 0) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(
                              content: Text(
                                'Số lượng nhập và mức tồn tối thiểu phải là số không âm (ví dụ 100 hoặc 1,5).',
                              ),
                            ),
                          );
                          return;
                        }
                        final messenger = ScaffoldMessenger.of(context);
                        adding = true;
                        final String? error;
                        try {
                          error = await provider.addInventoryItem(
                            materialName: name,
                            category: selectedCat,
                            quantity: qty,
                            unit: unitCtrl.text.trim(),
                            minimumStock: minStock,
                          );
                        } finally {
                          adding = false;
                        }
                        if (error != null) {
                          if (messenger.mounted) {
                            messenger.showSnackBar(
                              SnackBar(content: Text(error)),
                            );
                          }
                          return;
                        }
                        if (ctx.mounted) Navigator.pop(ctx);
                        if (messenger.mounted) {
                          messenger.showSnackBar(
                            SnackBar(
                              content: Text('Đã thêm "$name" vào kho vật tư'),
                            ),
                          );
                        }
                      },
                      icon: const Icon(Icons.add, size: 18),
                      label: const Text(
                        'LƯU VẬT TƯ VÀO KHO',
                        style: TextStyle(fontWeight: FontWeight.bold),
                      ),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF047857),
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(vertical: 14),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    ).then(
      (_) =>
          disposeControllersLater([nameCtrl, qtyCtrl, unitCtrl, minStockCtrl]),
    );
  }

  void _showStockInsModal(BuildContext context, FarmProvider provider) {
    final farmId = provider.selectedFarmId;
    final farmName = provider.farms
            .where((f) => f.farmId.toLowerCase() == farmId.toLowerCase())
            .firstOrNull
            ?.name ??
        'Trang trại hiện tại';
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _StockInsHistorySheet(farmId: farmId, farmName: farmName),
    );
  }
}

class _StockInsHistorySheet extends StatefulWidget {
  const _StockInsHistorySheet({required this.farmId, required this.farmName});

  final String farmId;
  final String farmName;

  @override
  State<_StockInsHistorySheet> createState() => _StockInsHistorySheetState();
}

class _StockInsHistorySheetState extends State<_StockInsHistorySheet> {
  static const int _pageSize = 8;

  bool _loading = true;
  String? _error;
  List<Map<String, dynamic>> _items = const [];
  int _page = 1;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final list = await TaskApi.getStockIns(widget.farmId);
      if (!mounted) return;
      setState(() {
        _items = list;
        _page = 1;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = userFacingError(e);
        _loading = false;
      });
    }
  }

  String _formatVnd(double amount) {
    final raw = amount.toStringAsFixed(0).replaceAllMapped(
      RegExp(r'(\d{1,3})(?=(\d{3})+(?!\d))'),
      (m) => '${m[1]}.',
    );
    return '$raw đ';
  }

  String? _formatCreatedAt(Object? value) {
    final raw = value?.toString();
    if (raw == null || raw.isEmpty) return null;
    final dt = DateTime.tryParse(raw)?.toLocal();
    if (dt == null) return null;
    final d = dt.day.toString().padLeft(2, '0');
    final m = dt.month.toString().padLeft(2, '0');
    final h = dt.hour.toString().padLeft(2, '0');
    final min = dt.minute.toString().padLeft(2, '0');
    return '$d/$m/${dt.year} $h:$min';
  }

  ({String label, Color bg, Color fg}) _statusBadge(Map<String, dynamic> item) {
    final raw = (item['statusText'] ?? item['status'] ?? '')
        .toString()
        .trim()
        .toLowerCase();
    return switch (raw) {
      'completed' || '3' => (
        label: 'Đã hoàn thành',
        bg: const Color(0xFFDCFCE7),
        fg: const Color(0xFF15803D),
      ),
      'approved' || '2' => (
        label: 'Đã duyệt',
        bg: const Color(0xFFDBEAFE),
        fg: const Color(0xFF1D4ED8),
      ),
      'pending' || '1' => (
        label: 'Chờ duyệt',
        bg: const Color(0xFFFEF3C7),
        fg: const Color(0xFFB45309),
      ),
      'cancelled' || 'canceled' || '4' => (
        label: 'Đã hủy',
        bg: const Color(0xFFFEE2E2),
        fg: const Color(0xFFB91C1C),
      ),
      'draft' || '0' => (
        label: 'Bản nháp',
        bg: const Color(0xFFF1F5F9),
        fg: const Color(0xFF475569),
      ),
      _ => (
        label: (item['statusText'] ?? item['status'] ?? 'Đã hoàn thành')
            .toString(),
        bg: const Color(0xFFDCFCE7),
        fg: const Color(0xFF15803D),
      ),
    };
  }

  @override
  Widget build(BuildContext context) {
    final totalPages = _items.isEmpty
        ? 1
        : (_items.length + _pageSize - 1) ~/ _pageSize;
    final safePage = _page.clamp(1, totalPages);
    final startIdx = (safePage - 1) * _pageSize;
    final endIdx = (startIdx + _pageSize).clamp(0, _items.length);
    final paged = _items.sublist(startIdx, endIdx);

    return SafeArea(
      top: false,
      child: Container(
        height: MediaQuery.sizeOf(context).height * 0.8,
        decoration: const BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: Container(
                width: 38,
                height: 4,
                margin: const EdgeInsets.only(top: 10, bottom: 8),
                decoration: BoxDecoration(
                  color: const Color(0xFFCBD5E1),
                  borderRadius: BorderRadius.circular(999),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 4, 8, 12),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      color: const Color(0xFFECFDF5),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: const Color(0xFFA7F3D0)),
                    ),
                    child: const Icon(
                      Icons.receipt_long_rounded,
                      color: Color(0xFF047857),
                      size: 20,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Phiếu Nhập Kho & Lịch Sử',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontWeight: FontWeight.w800,
                            fontSize: 16,
                            color: Color(0xFF0F172A),
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          widget.farmName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: Color(0xFF047857),
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: 'Tải lại',
                    onPressed: _loading ? null : _load,
                    icon: const Icon(
                      Icons.refresh_rounded,
                      size: 20,
                      color: Color(0xFF475569),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Đóng',
                    onPressed: () => Navigator.pop(context),
                    icon: const Icon(
                      Icons.close_rounded,
                      size: 20,
                      color: Color(0xFF475569),
                    ),
                  ),
                ],
              ),
            ),
            const Divider(height: 1, color: Color(0xFFE2E8F0)),
            Expanded(
              child: _loading
                  ? const Center(
                      child: CircularProgressIndicator(
                        color: Color(0xFF047857),
                      ),
                    )
                  : _error != null
                  ? Center(
                      child: SingleChildScrollView(
                        padding: const EdgeInsets.all(24),
                        child: Container(
                          padding: const EdgeInsets.all(18),
                          decoration: BoxDecoration(
                            color: const Color(0xFFFEF2F2),
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(color: const Color(0xFFFECACA)),
                          ),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(
                                Icons.error_outline_rounded,
                                color: Color(0xFFDC2626),
                                size: 32,
                              ),
                              const SizedBox(height: 8),
                              Text(
                                'Không tải được phiếu nhập kho: $_error',
                                textAlign: TextAlign.center,
                                style: const TextStyle(
                                  color: Color(0xFF991B1B),
                                  fontSize: 13,
                                ),
                              ),
                              const SizedBox(height: 12),
                              FilledButton.icon(
                                onPressed: _load,
                                style: FilledButton.styleFrom(
                                  backgroundColor: const Color(0xFF047857),
                                  minimumSize: const Size(0, 44),
                                ),
                                icon: const Icon(
                                  Icons.refresh_rounded,
                                  size: 18,
                                ),
                                label: const Text('Thử lại'),
                              ),
                            ],
                          ),
                        ),
                      ),
                    )
                  : _items.isEmpty
                  ? RefreshIndicator(
                      color: const Color(0xFF047857),
                      onRefresh: _load,
                      child: SingleChildScrollView(
                        physics: const AlwaysScrollableScrollPhysics(),
                        padding: const EdgeInsets.fromLTRB(24, 48, 24, 24),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Container(
                              width: 64,
                              height: 64,
                              decoration: const BoxDecoration(
                                color: Color(0xFFF1F5F9),
                                shape: BoxShape.circle,
                              ),
                              child: const Icon(
                                Icons.inventory_2_outlined,
                                size: 30,
                                color: Color(0xFF64748B),
                              ),
                            ),
                            const SizedBox(height: 14),
                            const Text(
                              'Chưa có phiếu nhập kho nào',
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w700,
                                color: Color(0xFF0F172A),
                              ),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              'Trang trại "${widget.farmName}" chưa có phiếu nhập kho nào. Nếu bạn nhập tồn trực tiếp trên từng vật tư, số lượng đã được cộng ngay vào kho hiện tại.',
                              textAlign: TextAlign.center,
                              style: const TextStyle(
                                fontSize: 12.5,
                                color: Color(0xFF64748B),
                                height: 1.45,
                              ),
                            ),
                            const SizedBox(height: 16),
                            OutlinedButton.icon(
                              onPressed: _load,
                              style: OutlinedButton.styleFrom(
                                foregroundColor: const Color(0xFF047857),
                                side: const BorderSide(
                                  color: Color(0xFFA7F3D0),
                                ),
                                minimumSize: const Size(0, 44),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(12),
                                ),
                              ),
                              icon: const Icon(Icons.refresh_rounded, size: 16),
                              label: const Text('Làm mới danh sách'),
                            ),
                          ],
                        ),
                      ),
                    )
                  : RefreshIndicator(
                      color: const Color(0xFF047857),
                      onRefresh: _load,
                      child: ListView.separated(
                        physics: const AlwaysScrollableScrollPhysics(),
                        padding: const EdgeInsets.fromLTRB(16, 14, 16, 20),
                        itemCount:
                            paged.length + (_items.length > _pageSize ? 1 : 0),
                        separatorBuilder: (_, _) => const SizedBox(height: 10),
                        itemBuilder: (_, index) {
                          if (index == paged.length) {
                            return ListPaginationBar(
                              page: safePage,
                              pageSize: _pageSize,
                              totalItems: _items.length,
                              itemLabel: 'phiếu nhập',
                              onPageChanged: (p) => setState(() => _page = p),
                            );
                          }
                          final item = paged[index];
                          final code =
                              item['stockInCode']?.toString() ?? 'PNK';
                          final supplier =
                              item['supplierName']?.toString() ?? 'Nội bộ';
                          final badge = _statusBadge(item);
                          final totalAmount =
                              (item['totalAmount'] as num?)?.toDouble() ?? 0;
                          final details = (item['details'] as List?) ?? [];
                          final createdAt = _formatCreatedAt(
                            item['createdAtUtc'],
                          );
                          final notes = (item['notes']?.toString() ?? '').trim();

                          return Container(
                            padding: const EdgeInsets.all(14),
                            decoration: BoxDecoration(
                              color: Colors.white,
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(
                                color: const Color(0xFFE2E8F0),
                              ),
                              boxShadow: [
                                BoxShadow(
                                  color: const Color(
                                    0xFF0F172A,
                                  ).withValues(alpha: 0.03),
                                  blurRadius: 6,
                                  offset: const Offset(0, 2),
                                ),
                              ],
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Expanded(
                                      child: Text(
                                        code,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                          fontWeight: FontWeight.w800,
                                          fontSize: 14,
                                          color: Color(0xFF0F766E),
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 9,
                                        vertical: 3.5,
                                      ),
                                      decoration: BoxDecoration(
                                        color: badge.bg,
                                        borderRadius: BorderRadius.circular(
                                          999,
                                        ),
                                      ),
                                      child: Text(
                                        badge.label,
                                        style: TextStyle(
                                          fontSize: 11,
                                          fontWeight: FontWeight.w700,
                                          color: badge.fg,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 6),
                                Row(
                                  children: [
                                    const Icon(
                                      Icons.business_outlined,
                                      size: 14,
                                      color: Color(0xFF64748B),
                                    ),
                                    const SizedBox(width: 5),
                                    Expanded(
                                      child: Text(
                                        supplier,
                                        style: const TextStyle(
                                          fontSize: 12.5,
                                          fontWeight: FontWeight.w600,
                                          color: Color(0xFF1E293B),
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                                if (createdAt != null || totalAmount > 0) ...[
                                  const SizedBox(height: 6),
                                  Wrap(
                                    spacing: 12,
                                    runSpacing: 4,
                                    crossAxisAlignment:
                                        WrapCrossAlignment.center,
                                    children: [
                                      if (createdAt != null)
                                        Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            const Icon(
                                              Icons.schedule_rounded,
                                              size: 13,
                                              color: Color(0xFF64748B),
                                            ),
                                            const SizedBox(width: 4),
                                            Text(
                                              createdAt,
                                              style: const TextStyle(
                                                fontSize: 11.5,
                                                color: Color(0xFF64748B),
                                                fontFeatures: [
                                                  FontFeature.tabularFigures(),
                                                ],
                                              ),
                                            ),
                                          ],
                                        ),
                                      if (totalAmount > 0)
                                        Text(
                                          'Tổng: ${_formatVnd(totalAmount)}',
                                          style: const TextStyle(
                                            fontSize: 12.5,
                                            fontWeight: FontWeight.w700,
                                            color: Color(0xFF047857),
                                            fontFeatures: [
                                              FontFeature.tabularFigures(),
                                            ],
                                          ),
                                        ),
                                    ],
                                  ),
                                ],
                                if (notes.isNotEmpty) ...[
                                  const SizedBox(height: 6),
                                  Text(
                                    notes,
                                    style: const TextStyle(
                                      fontSize: 12,
                                      color: Color(0xFF475569),
                                      height: 1.35,
                                    ),
                                  ),
                                ],
                                if (details.isNotEmpty) ...[
                                  const Divider(
                                    height: 16,
                                    color: Color(0xFFF1F5F9),
                                  ),
                                  Text(
                                    'Chi tiết hàng nhập (${details.length} mục):',
                                    style: const TextStyle(
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w700,
                                      color: Color(0xFF475569),
                                    ),
                                  ),
                                  const SizedBox(height: 4),
                                  for (final d in details)
                                    Padding(
                                      padding: const EdgeInsets.symmetric(
                                        vertical: 2.5,
                                      ),
                                      child: Row(
                                        children: [
                                          Expanded(
                                            child: Text(
                                              '• ${d['itemName'] ?? ''}',
                                              style: const TextStyle(
                                                fontSize: 12,
                                                color: Color(0xFF334155),
                                              ),
                                            ),
                                          ),
                                          const SizedBox(width: 8),
                                          Text(
                                            '${d['quantity'] ?? 0} ${d['unit'] ?? ''}',
                                            style: const TextStyle(
                                              fontSize: 12,
                                              fontWeight: FontWeight.w700,
                                              color: Color(0xFF0F766E),
                                              fontFeatures: [
                                                FontFeature.tabularFigures(),
                                              ],
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                ],
                              ],
                            ),
                          );
                        },
                      ),
                    ),
            ),
          ],
        ),
      ),
    );
  }
}
