part of '../zone_contract_forms.dart';

// ═══════════════════════════════════════════════════════════════════════════
// Gia hạn gói dịch vụ của Zone (chỉ Chủ trang trại)
// ═══════════════════════════════════════════════════════════════════════════
/// Owner xem giá gia hạn gói đang dùng rồi lập hóa đơn; thời hạn chỉ được cộng
/// sau khi hóa đơn được thanh toán đủ. Giá, số tháng và chiết khấu do backend tính.
Future<void> showRenewalSheet(
  BuildContext context,
  ZoneContractModel contract,
) async {
  if (context.read<FarmProvider>().currentRole != 'OWNER') {
    _snack(context, 'Chỉ chủ trang trại mới gia hạn được.', error: true);
    return;
  }
  final billCode = await showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (_) => _RenewSheet(contract: contract),
  );
  if (billCode != null && context.mounted) {
    await Navigator.push<void>(
      context,
      MaterialPageRoute(
        builder: (_) =>
            BillsScreen(initialBillCode: billCode.isEmpty ? null : billCode),
      ),
    );
  }
}

class _RenewSheet extends StatefulWidget {
  final ZoneContractModel contract;
  const _RenewSheet({required this.contract});
  @override
  State<_RenewSheet> createState() => _RenewSheetState();
}

class _RenewSheetState extends State<_RenewSheet> {
  List<Map<String, dynamic>>? _packages;
  String? _selectedPackageId;
  String? _error;
  String? _submitError;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  String _pkgId(Map<String, dynamic> p) =>
      '${p['id'] ?? p['contractPackageId'] ?? ''}'.trim();

  Future<void> _load() async {
    setState(() => _error = null);
    try {
      final list = await ContractApi.getContractPackages(activeOnly: true);
      if (!mounted) return;
      final firstId = list.isNotEmpty ? _pkgId(list.first) : null;
      setState(() {
        _packages = list;
        _selectedPackageId = (firstId != null && firstId.isNotEmpty)
            ? firstId
            : null;
      });
    } catch (e) {
      if (mounted) setState(() => _error = _err(e));
    }
  }

  Map<String, dynamic>? get _selectedPackage {
    final list = _packages;
    final id = _selectedPackageId;
    if (list == null || id == null) return null;
    for (final p in list) {
      if (_pkgId(p) == id) return p;
    }
    return list.isNotEmpty ? list.first : null;
  }

  DateTime _proposedEndDate(int months) {
    final today = DateUtils.dateOnly(DateTime.now());
    final currentEnd = DateTime.tryParse(widget.contract.endDate);
    final base = currentEnd != null && !currentEnd.isBefore(today)
        ? currentEnd
        : today;
    return DateTime(base.year, base.month + months, base.day);
  }

  Future<void> _createBill() async {
    final pkgId = _selectedPackageId;
    if (_busy || pkgId == null || pkgId.isEmpty) return;
    setState(() {
      _busy = true;
      _submitError = null;
    });
    try {
      final res = await ContractApi.requestPackageRenewal(
        widget.contract.id,
        contractPackageId: pkgId,
      );
      final bill = res['bill'] is Map<String, dynamic>
          ? res['bill'] as Map<String, dynamic>
          : res;
      if (mounted) Navigator.pop(context, bill['billCode']?.toString() ?? '');
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _submitError = _err(e);
      });
    }
  }

  String _date(Object? value) {
    final date = value is DateTime ? value : DateTime.tryParse('$value');
    return date == null ? '$value' : _dmy.format(date);
  }

  List<Widget> _details(
    List<Map<String, dynamic>> packages,
    Map<String, dynamic> pkg,
  ) {
    final months = ((pkg['durationMonths'] as num?) ?? 12).toInt();
    final price = (pkg['price'] as num?) ?? 0;
    final proposedEnd = _proposedEndDate(months);
    return [
      SectionCard(
        title: 'Gói và thời hạn',
        icon: Icons.event_repeat_outlined,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 8,
          children: [
            DropdownButtonFormField<String>(
              initialValue: _selectedPackageId,
              isExpanded: true,
              decoration: const InputDecoration(
                labelText: 'Chọn gói gia hạn',
                border: OutlineInputBorder(),
                isDense: true,
              ),
              items: [
                for (final p in packages)
                  if (_pkgId(p).isNotEmpty)
                    DropdownMenuItem(
                      value: _pkgId(p),
                      child: Text(
                        '${p['packageName'] ?? p['name'] ?? 'Gói dịch vụ'} (${p['durationMonths'] ?? 12} tháng)',
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
              ],
              onChanged: _busy
                  ? null
                  : (v) => setState(() => _selectedPackageId = v),
            ),
            Text('Thời hạn cộng thêm: $months tháng'),
            Text('Hết hạn hiện tại: ${_date(widget.contract.endDate)}'),
            Text('Hạn mới dự kiến: ${_date(proposedEnd)}'),
          ],
        ),
      ),
      SectionCard(
        title: 'Chi phí gia hạn',
        icon: Icons.receipt_long_outlined,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 8,
          children: [
            TotalBar(
              label: 'Giá gói niêm yết',
              value: _vnd.format(price),
            ),
          ],
        ),
      ),
      const Text(
        'Hệ thống sẽ tự áp dụng ưu đãi gia hạn (nếu có) khi lập hóa đơn. Hạn mới được cập nhật sau khi thanh toán đủ.',
      ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final packages = _packages;
    final selected = _selectedPackage;
    return SafeArea(
      top: false,
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              'Gia hạn gói dịch vụ',
              style: Theme.of(context).textTheme.titleLarge,
            ),
            Text('Hợp đồng #${widget.contract.contractNumber}'),
            const SizedBox(height: 12),
            if (packages != null && selected != null) ...[
              ..._details(packages, selected),
              if (_submitError != null)
                Semantics(
                  liveRegion: true,
                  child: Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(
                      _submitError!,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                  ),
                ),
              const SizedBox(height: 12),
              FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: const Color(0xFF047857),
                  minimumSize: const Size.fromHeight(48),
                ),
                onPressed: _busy ? null : _createBill,
                child: _busy
                    ? const Text('Đang lập hóa đơn…')
                    : const Text('Lập hóa đơn và thanh toán'),
              ),
            ] else if (packages != null && packages.isEmpty) ...[
              const Text(
                'Hiện chưa có gói dịch vụ nào đang hoạt động để gia hạn.',
                style: TextStyle(color: Color(0xFFDC2626)),
              ),
            ] else if (_error != null) ...[
              Text(_error!, style: const TextStyle(color: Color(0xFFDC2626))),
              TextButton(onPressed: _load, child: const Text('Thử lại')),
            ] else
              const LinearProgressIndicator(
                semanticsLabel: 'Đang tải danh sách gói gia hạn',
              ),
            TextButton(
              onPressed: _busy ? null : () => Navigator.pop(context),
              child: const Text('Đóng'),
            ),
          ],
        ),
      ),
    );
  }
}
