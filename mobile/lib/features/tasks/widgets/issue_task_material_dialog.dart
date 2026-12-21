import 'package:flutter/material.dart';
import '../../../core/models/models.dart';
import '../../../core/providers/farm_provider.dart';
import '../../../core/services/api_service.dart';
import '../../../core/utils/haptics.dart';
import '../../../core/utils/user_error.dart';

/// Hộp thoại xuất vật tư gắn trực tiếp với công việc (dùng cho Nông dân & Chủ trang trại).
class IssueTaskMaterialDialog extends StatefulWidget {
  final TaskModel task;
  final FarmProvider provider;

  const IssueTaskMaterialDialog({
    super.key,
    required this.task,
    required this.provider,
  });

  @override
  State<IssueTaskMaterialDialog> createState() =>
      _IssueTaskMaterialDialogState();
}

class _IssueTaskMaterialDialogState extends State<IssueTaskMaterialDialog> {
  final _qtyController = TextEditingController();
  List<MaterialInventoryModel> _items = const [];
  String? _selectedItemId;
  bool _loading = true;
  bool _saving = false;
  String? _loadError;
  String? _qtyError;
  String? _submitError;

  MaterialInventoryModel? get _selectedItem {
    for (final item in _items) {
      if (item.inventoryId == _selectedItemId) return item;
    }
    return null;
  }

  double? get _parsedQty {
    final raw = _qtyController.text.trim().replaceAll(',', '.');
    if (raw.isEmpty) return null;
    final v = double.tryParse(raw);
    return (v != null && v.isFinite) ? v : null;
  }

  String _formatQty(double v) => v == v.roundToDouble()
      ? v.toStringAsFixed(0)
      : v.toStringAsFixed(2).replaceFirst(RegExp(r'\.?0+$'), '');

  List<double> _quickAmounts(MaterialInventoryModel item) {
    const candidates = [0.5, 1.0, 2.0, 5.0, 10.0];
    return [
      for (final c in candidates)
        if (c <= item.quantity) c,
    ];
  }

  String? _validateQtyText(String raw, MaterialInventoryModel? item) {
    final trimmed = raw.trim().replaceAll(',', '.');
    if (trimmed.isEmpty) return null;
    final qty = double.tryParse(trimmed);
    if (qty == null || !qty.isFinite || qty <= 0) {
      return 'Nhập số lượng lớn hơn 0.';
    }
    if (item != null && qty > item.quantity) {
      return 'Vượt tồn kho (${_formatQty(item.quantity)} ${item.unit}).';
    }
    return null;
  }

  @override
  void initState() {
    super.initState();
    _loadInventory();
  }

  @override
  void dispose() {
    _qtyController.dispose();
    super.dispose();
  }

  Future<void> _loadInventory() async {
    final farmId = widget.provider.selectedFarmId;
    if (farmId.isEmpty) {
      setState(() {
        _loading = false;
        _loadError = 'Chưa xác định trang trại để tải danh sách vật tư.';
      });
      return;
    }
    setState(() {
      _loading = true;
      _loadError = null;
      _submitError = null;
    });
    try {
      final all = await TaskApi.getInventory(farmId);
      if (!mounted) return;
      final available = all.where((e) => e.quantity > 0).toList();
      setState(() {
        _items = available;
        _selectedItemId = available.isNotEmpty
            ? available.first.inventoryId
            : null;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _loadError = userFacingError(e);
      });
    }
  }

  Future<void> _submit() async {
    final item = _selectedItem;
    final zoneId = widget.task.zoneId ?? '';
    if (item == null || zoneId.isEmpty || _saving) return;

    final raw = _qtyController.text.trim().replaceAll(',', '.');
    if (raw.isEmpty) {
      setState(() => _qtyError = 'Vui lòng nhập số lượng cần xuất.');
      return;
    }
    final inlineErr = _validateQtyText(raw, item);
    if (inlineErr != null) {
      setState(() => _qtyError = inlineErr);
      return;
    }
    final qty = double.parse(raw);

    setState(() {
      _saving = true;
      _qtyError = null;
      _submitError = null;
    });
    final error = await widget.provider.issueStock(
      item.inventoryId,
      qty,
      zoneId,
      taskId: widget.task.taskId,
    );
    if (!mounted) return;
    if (error != null) {
      AppHaptics.warning();
      setState(() {
        _saving = false;
        _submitError = error;
      });
      return;
    }
    AppHaptics.success();
    Navigator.of(context).pop(true);
  }

  @override
  Widget build(BuildContext context) {
    final seasonName = (widget.task.plantingSeasonName ?? '').trim();
    final selected = _selectedItem;
    final parsedQty = _parsedQty;
    final remaining = (selected != null && parsedQty != null && parsedQty > 0)
        ? selected.quantity - parsedQty
        : null;
    final willBeLowStock =
        selected != null &&
        remaining != null &&
        remaining >= 0 &&
        remaining <= selected.minimumStock;
    final quickAmounts = selected != null
        ? _quickAmounts(selected)
        : const <double>[];

    return PopScope(
      canPop: !_saving,
      child: AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      titlePadding: const EdgeInsets.fromLTRB(20, 18, 20, 8),
      contentPadding: const EdgeInsets.fromLTRB(20, 6, 20, 12),
      actionsPadding: const EdgeInsets.fromLTRB(16, 4, 16, 14),
      title: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: const Color(0xFFECFDF5),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: const Color(0xFFA7F3D0)),
            ),
            child: const Icon(
              Icons.inventory_2_outlined,
              size: 18,
              color: Color(0xFF047857),
            ),
          ),
          const SizedBox(width: 10),
          const Expanded(
            child: Text(
              'Xuất vật tư cho công việc',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
            ),
          ),
        ],
      ),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(11),
              decoration: BoxDecoration(
                color: const Color(0xFFF8FAFC),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: const Color(0xFFE2E8F0)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    widget.task.title,
                    style: const TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.bold,
                      color: Color(0xFF0F172A),
                    ),
                  ),
                  if (seasonName.isNotEmpty) ...[
                    const SizedBox(height: 5),
                    Row(
                      children: [
                        const Icon(
                          Icons.eco_outlined,
                          size: 13,
                          color: Color(0xFF047857),
                        ),
                        const SizedBox(width: 4),
                        Expanded(
                          child: Text(
                            'Mùa vụ: $seasonName',
                            style: const TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: Color(0xFF047857),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 14),
            if (_loading)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 20),
                child: Column(
                  children: [
                    Center(
                      child: CircularProgressIndicator(
                        color: Color(0xFF047857),
                      ),
                    ),
                    SizedBox(height: 10),
                    Text(
                      'Đang tải danh sách vật tư trong kho...',
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 12.5, color: Color(0xFF64748B)),
                    ),
                  ],
                ),
              )
            else if (_loadError != null)
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: const Color(0xFFFEF2F2),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: const Color(0xFFFECACA)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _loadError!,
                      style: const TextStyle(
                        fontSize: 12.5,
                        color: Color(0xFFB91C1C),
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                    const SizedBox(height: 8),
                    OutlinedButton.icon(
                      onPressed: _loadInventory,
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size(0, 44),
                        foregroundColor: const Color(0xFF047857),
                      ),
                      icon: const Icon(Icons.refresh, size: 16),
                      label: const Text('Thử tải lại'),
                    ),
                  ],
                ),
              )
            else if (_items.isEmpty)
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: const Color(0xFFF8FAFC),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: const Color(0xFFE2E8F0)),
                ),
                child: const Text(
                  'Kho trang trại hiện không còn vật tư tồn để xuất.',
                  style: TextStyle(fontSize: 13, color: Color(0xFF475569)),
                ),
              )
            else ...[
              const Text(
                'Chọn vật tư',
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  color: Color(0xFF334155),
                ),
              ),
              const SizedBox(height: 6),
              DropdownButtonFormField<String>(
                initialValue: _selectedItemId,
                isExpanded: true,
                decoration: InputDecoration(
                  isDense: true,
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 12,
                  ),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
                items: [
                  for (final item in _items)
                    DropdownMenuItem(
                      value: item.inventoryId,
                      child: Text(
                        '${item.materialName} (tồn: ${_formatQty(item.quantity)} ${item.unit})',
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 13),
                      ),
                    ),
                ],
                onChanged: _saving
                    ? null
                    : (v) => setState(() {
                        _selectedItemId = v;
                        _submitError = null;
                        _qtyError = _validateQtyText(
                          _qtyController.text,
                          _selectedItem,
                        );
                      }),
              ),
              const SizedBox(height: 14),
              Text(
                selected != null
                    ? 'Số lượng xuất (${selected.unit})'
                    : 'Số lượng xuất',
                style: const TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  color: Color(0xFF334155),
                ),
              ),
              const SizedBox(height: 6),
              TextField(
                controller: _qtyController,
                enabled: !_saving,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                onChanged: (v) => setState(() {
                  _submitError = null;
                  _qtyError = _validateQtyText(v, selected);
                }),
                decoration: InputDecoration(
                  hintText: 'VD: 2.5',
                  suffixText: selected?.unit,
                  errorText: _qtyError,
                  isDense: true,
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 12,
                  ),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
              ),
              if (quickAmounts.isNotEmpty) ...[
                const SizedBox(height: 8),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final amount in quickAmounts)
                      ChoiceChip(
                        label: Text(
                          '${_formatQty(amount)} ${selected!.unit}',
                          style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            fontFeatures: [FontFeature.tabularFigures()],
                          ),
                        ),
                        selected: parsedQty == amount,
                        selectedColor: const Color(0xFFD1FAE5),
                        materialTapTargetSize: MaterialTapTargetSize.padded,
                        onSelected: _saving
                            ? null
                            : (_) {
                                _qtyController.text = _formatQty(amount);
                                setState(() {
                                  _qtyError = null;
                                  _submitError = null;
                                });
                              },
                      ),
                  ],
                ),
              ],
              if (selected != null) ...[
                const SizedBox(height: 10),
                Semantics(
                  liveRegion: true,
                  child: Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      color: willBeLowStock
                          ? const Color(0xFFFFFBEB)
                          : const Color(0xFFF0FDF4),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                        color: willBeLowStock
                            ? const Color(0xFFFDE68A)
                            : const Color(0xFFBBF7D0),
                      ),
                    ),
                    child: Row(
                      children: [
                        Icon(
                          willBeLowStock
                              ? Icons.warning_amber_rounded
                              : Icons.inventory_outlined,
                          size: 15,
                          color: willBeLowStock
                              ? const Color(0xFFB45309)
                              : const Color(0xFF047857),
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            remaining != null && remaining >= 0
                                ? 'Tồn: ${_formatQty(selected.quantity)} → Sau xuất: ${_formatQty(remaining)} ${selected.unit}${willBeLowStock ? ' (sắp hết)' : ''}'
                                : 'Tồn hiện tại: ${_formatQty(selected.quantity)} ${selected.unit}',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                              color: willBeLowStock
                                  ? const Color(0xFF92400E)
                                  : const Color(0xFF065F46),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ],
            if (_submitError != null) ...[
              const SizedBox(height: 10),
              Semantics(
                liveRegion: true,
                child: Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: const Color(0xFFFEF2F2),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: const Color(0xFFFECACA)),
                  ),
                  child: Text(
                    _submitError!,
                    style: const TextStyle(
                      fontSize: 12,
                      color: Color(0xFFB91C1C),
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _saving ? null : () => Navigator.of(context).pop(false),
          style: TextButton.styleFrom(minimumSize: const Size(0, 44)),
          child: const Text('Hủy'),
        ),
        FilledButton.icon(
          onPressed:
              (_loading ||
                  _saving ||
                  _selectedItem == null ||
                  _qtyError != null)
              ? null
              : _submit,
          style: FilledButton.styleFrom(
            backgroundColor: const Color(0xFF047857),
            minimumSize: const Size(0, 44),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(10),
            ),
          ),
          icon: _saving
              ? const SizedBox(
                  width: 14,
                  height: 14,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: Colors.white,
                  ),
                )
              : const Icon(Icons.check, size: 16),
          label: Text(_saving ? 'Đang xuất...' : 'Xác nhận xuất'),
        ),
      ],
      ),
    );
  }
}
