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
  Map<String, dynamic>? _quote;
  String? _error;
  String? _submitError;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _error = null);
    try {
      final quote = await ContractApi.getRenewalQuote(widget.contract.id);
      if (mounted) setState(() => _quote = quote);
    } catch (e) {
      if (mounted) setState(() => _error = _err(e));
    }
  }

  Future<void> _createBill() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _submitError = null;
    });
    try {
      final bill = _quote?['billId'] == null
          ? await ContractApi.createRenewalBill(widget.contract.id)
          : _quote!;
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
    final date = DateTime.tryParse('$value');
    return date == null ? '$value' : _dmy.format(date);
  }

  List<Widget> _details(Map<String, dynamic> q) {
    final discount = (q['discountPercent'] as num?) ?? 0;
    return [
      SectionCard(
        title: 'Gói và thời hạn',
        icon: Icons.event_repeat_outlined,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 6,
          children: [
            Text('Gói đang dùng: ${q['packageName']}'),
            Text('Thời hạn cộng thêm: ${q['months']} tháng'),
            Text('Hết hạn hiện tại: ${_date(q['currentEndDate'])}'),
            if (q['billId'] == null)
              Text('Hạn mới nếu trả hôm nay: ${_date(q['newEndDate'])}'),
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
            if (q['billId'] == null) ...[
              Text('Giá gói: ${_vnd.format((q['packagePrice'] as num?) ?? 0)}'),
              if (discount > 0)
                Text(
                  'Chiết khấu: ${BusinessParameters.fmt(discount.toDouble())}%',
                ),
            ],
            TotalBar(
              label: q['billId'] == null
                  ? 'Số tiền thanh toán'
                  : 'Giá trị hóa đơn',
              value: _vnd.format((q['amount'] as num?) ?? 0),
            ),
          ],
        ),
      ),
      if (q['billCode'] != null)
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Text('Hóa đơn ${q['billCode']} đang chờ thanh toán.'),
        ),
      const Text(
        'Thanh toán toàn bộ số tiền trong một lần. Hạn mới được cập nhật sau khi hệ thống xác nhận đã thu đủ.',
      ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final quote = _quote;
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
            if (quote != null) ...[
              ..._details(quote),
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
                    ? const Text('Đang mở hóa đơn…')
                    : Text(
                        quote['billId'] == null
                            ? 'Lập hóa đơn và thanh toán'
                            : 'Mở hóa đơn đang chờ',
                      ),
              ),
            ] else if (_error != null) ...[
              Text(_error!, style: const TextStyle(color: Color(0xFFDC2626))),
              TextButton(onPressed: _load, child: const Text('Thử lại')),
            ] else
              const LinearProgressIndicator(
                semanticsLabel: 'Đang tải dự toán gia hạn',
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
