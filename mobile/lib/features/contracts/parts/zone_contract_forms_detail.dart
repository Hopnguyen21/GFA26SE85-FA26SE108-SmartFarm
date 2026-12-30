part of '../zone_contract_forms.dart';

// ═══════════════════════════════════════════════════════════════════════════
// Chi tiết hợp đồng (tải lại từ backend để có thiết bị, gia hạn, VAT/chiết khấu)
// ═══════════════════════════════════════════════════════════════════════════
class ZoneContractDetailScreen extends StatefulWidget {
  final ZoneContractModel contract;
  final bool reloadFromApi;

  const ZoneContractDetailScreen({
    super.key,
    required this.contract,
    this.reloadFromApi = true,
  });

  @override
  State<ZoneContractDetailScreen> createState() =>
      _ZoneContractDetailScreenState();
}

class _ZoneContractDetailScreenState extends State<ZoneContractDetailScreen> {
  late ZoneContractModel _c = widget.contract;
  late bool _loading = widget.reloadFromApi;
  bool _changed = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    if (widget.reloadFromApi) _reload();
  }

  Future<void> _reload() async {
    if (!widget.reloadFromApi) {
      if (mounted) setState(() => _loading = false);
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final fresh = await ContractApi.getZoneContractById(_c.id);
      if (mounted) setState(() => _c = fresh);
    } catch (e) {
      if (mounted) setState(() => _error = _err(e));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Widget _row(String l, String v, {bool bold = false, Color? color}) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 4),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Text(
            l,
            style: const TextStyle(fontSize: 13, color: Color(0xFF64748B)),
          ),
        ),
        const SizedBox(width: 8),
        Flexible(
          child: Text(
            v,
            textAlign: TextAlign.right,
            style: TextStyle(
              fontSize: 13,
              fontWeight: bold ? FontWeight.bold : FontWeight.w600,
              color: color,
            ),
          ),
        ),
      ],
    ),
  );

  String _d(String raw) {
    final d = DateTime.tryParse(raw);
    return d == null ? raw : _dmy.format(d.toLocal());
  }

  static const _categoryLabel = <String, String>{
    'GATEWAY': 'Gateway',
    'SOIL_SENSOR': 'Cảm biến đất',
    'AIR_SENSOR': 'Cảm biến khí hậu',
    'SENSOR_NODE': 'Cảm biến',
    'ACTUATOR_NODE': 'Node điều khiển',
    'VALVE': 'Van điều khiển',
    'PUMP': 'Máy bơm',
    'ACCESSORY': 'Phụ kiện',
    'SERVICE': 'Dịch vụ',
  };

  /// Thẻ có tiêu đề như các khối của web (nền nhạt, viền, tiêu đề có đường kẻ).
  Widget _card(
    IconData icon,
    String title,
    List<Widget> children, {
    String? trailing,
    bool white = false,
  }) => Container(
    width: double.infinity,
    margin: const EdgeInsets.only(top: 12),
    padding: const EdgeInsets.all(12),
    decoration: BoxDecoration(
      color: white ? Colors.white : const Color(0xFFF8FAFC),
      borderRadius: BorderRadius.circular(12),
      border: Border.all(color: const Color(0xFFE2E8F0)),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(icon, size: 16, color: const Color(0xFF047857)),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                title,
                style: const TextStyle(
                  fontWeight: FontWeight.w800,
                  fontSize: 13.5,
                ),
              ),
            ),
            if (trailing != null)
              Flexible(
                child: Text(
                  trailing,
                  textAlign: TextAlign.right,
                  style: const TextStyle(fontSize: 12, color: Colors.black45),
                ),
              ),
          ],
        ),
        const Divider(height: 14),
        ...children,
      ],
    ),
  );

  Widget _statusBanner(ZoneContractModel c) {
    final pendingAcc = c.isPendingAcceptance;
    final ended = c.status == 'Renewed' || c.status == 'Terminated';
    final expired =
        !pendingAcc && !ended && (c.daysRemaining < 0 || c.status == 'Expired');
    final warningDays = BusinessParameters.active.contractExpiryWarningDays
        .round();
    final soon =
        !pendingAcc && !ended && !expired && c.daysRemaining <= warningDays;
    final color = pendingAcc
        ? const Color(0xFF0284C7)
        : ended
        ? const Color(0xFF64748B)
        : expired
        ? const Color(0xFFE11D48)
        : soon
        ? const Color(0xFFD97706)
        : const Color(0xFF047857);
    final label = c.statusText.isNotEmpty
        ? c.statusText
        : pendingAcc
        ? 'Chờ nghiệm thu (đã cọc)'
        : expired
        ? 'Đã hết hạn'
        : soon
        ? 'Sắp hết hạn'
        : 'Còn hiệu lực';
    final message = pendingAcc
        ? 'Hợp đồng đã đặt cọc, đang chờ nghiệm thu bàn giao. Mốc thời hạn hợp đồng và bảo hành thiết bị sẽ bắt đầu tính từ ngày nghiệm thu.'
        : ended
        ? (c.status == 'Renewed'
              ? 'Hợp đồng này đã được tái ký / gia hạn bằng hợp đồng khác, không còn là hợp đồng hiện hành.'
              : 'Hợp đồng này đã được thanh lý / chấm dứt.')
        : expired
        ? 'Hợp đồng này đã hết hạn hiệu lực. Cần gia hạn hoặc thanh lý/tái ký mới.'
        : soon
        ? 'Hợp đồng sắp hết hạn trong ${c.daysRemaining} ngày tới. Khuyến nghị gia hạn ngay!'
        : 'Hợp đồng đang có hiệu lực sử dụng, còn ${c.daysRemaining} ngày.';
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: color.withValues(alpha: 0.45)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              color: color,
              borderRadius: BorderRadius.circular(12),
            ),
            child: const Icon(Icons.description, color: Colors.white),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      c.contractNumber,
                      style: const TextStyle(
                        fontWeight: FontWeight.w800,
                        fontSize: 15,
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: color.withValues(alpha: 0.2),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        label,
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w800,
                          color: color,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  message,
                  style: const TextStyle(
                    fontSize: 12.5,
                    color: Color(0xFF64748B),
                    height: 1.35,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  List<Widget> _paymentRows(ZoneContractModel c) {
    final total = c.totalContractValueVnd;
    final deposit = c.depositVnd;
    final hasAmounts = total > 0 && deposit >= 0 && deposit <= total;
    final percent = NumberFormat('0.##', 'vi_VN');
    final depositPct = hasAmounts ? deposit / total * 100 : null;
    final vatLabel = c.vatPercent > 0
        ? 'Thuế VAT (${percent.format(c.vatPercent)}%)'
        : 'Thuế VAT';
    final afterDiscount = (c.subtotalVnd > 0)
        ? (c.subtotalVnd - c.discountVnd).clamp(0.0, double.infinity)
        : 0.0;
    return [
      if (c.monthlyRentVnd > 0)
        _row('Đơn giá thuê tháng', '${_vnd.format(c.monthlyRentVnd)}/tháng'),
      if (c.subtotalVnd > 0)
        _row('Giá gốc trước CK', _vnd.format(c.subtotalVnd)),
      if (c.discountVnd > 0 || c.discountPercent > 0) ...[
        _row(
          c.discountPercent > 0
              ? 'Chiết khấu (${percent.format(c.discountPercent)}%)'
              : 'Chiết khấu',
          c.discountVnd > 0 ? '-${_vnd.format(c.discountVnd)}' : '0 đ',
          color: const Color(0xFF047857),
        ),
        if (afterDiscount > 0)
          _row('Sau chiết khấu', _vnd.format(afterDiscount)),
      ],
      _row(
        vatLabel,
        c.vatAmountVnd > 0
            ? '${_vnd.format(c.vatAmountVnd)}\nĐã gồm trong tổng'
            : _vnd.format(c.vatAmountVnd),
      ),
      _row(
        'Tổng giá trị hợp đồng',
        total > 0 ? _vnd.format(total) : 'Chưa ghi nhận',
        bold: true,
      ),
      _paymentLine(
        depositPct == null
            ? 'Tạm ứng khi ký'
            : 'Tạm ứng khi ký (${percent.format(depositPct)}%)',
        _vnd.format(deposit),
        const Color(0xFFFFFBEB),
        const Color(0xFFFDE68A),
      ),
      _paymentLine(
        depositPct == null
            ? 'Giá trị sau tạm ứng'
            : 'Giá trị sau tạm ứng (${percent.format(100 - depositPct)}%)',
        hasAmounts ? _vnd.format(total - deposit) : 'Chưa xác định',
        const Color(0xFFF8FAFC),
        const Color(0xFFE2E8F0),
      ),
    ];
  }

  Widget _paymentLine(String label, String value, Color bg, Color border) =>
      Container(
        margin: const EdgeInsets.only(top: 6),
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: border),
        ),
        child: _row(label, value, bold: true),
      );

  Widget _equipmentRow(ZoneContractEquipmentModel e) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 5),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                e.name,
                style: const TextStyle(
                  fontWeight: FontWeight.w700,
                  fontSize: 13.5,
                ),
              ),
              Text(
                _categoryLabel[e.category] ?? e.category,
                style: const TextStyle(fontSize: 12, color: Color(0xFF64748B)),
              ),
            ],
          ),
        ),
        const SizedBox(width: 8),
        Column(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Text(
              '${e.quantity} ${e.unit}',
              style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
            ),
            Text(
              _vnd.format(e.unitPrice),
              style: const TextStyle(fontSize: 12, color: Color(0xFF64748B)),
            ),
          ],
        ),
      ],
    ),
  );

  List<Widget> _buildSpecialTermsAndNotes(ZoneContractModel c) {
    final widgets = <Widget>[];
    final rawTerms = (c.specialTerms ?? '').trim();
    final rawNotes = (c.notes ?? '').trim();

    if (rawTerms.isNotEmpty) {
      final segments = rawTerms
          .split('|')
          .map((s) => s.trim())
          .where((s) => s.isNotEmpty)
          .toList();

      String? acceptedHighlight;
      String? pendingHighlight;
      final clauses = <String>[];

      for (final seg in segments) {
        if (seg.contains('Nghiệm thu bàn giao ngày')) {
          acceptedHighlight = seg;
        } else {
          // Tách câu mốc tạm tính ở cuối đoạn nếu có để không lặp khi đã nghiệm thu
          final pendingIdx = seg.indexOf('Thời hạn hợp đồng (');
          if (pendingIdx >= 0 &&
              seg.contains('bắt đầu tính từ ngày nghiệm thu bàn giao')) {
            final before = seg.substring(0, pendingIdx).trim();
            final pendingPart = seg.substring(pendingIdx).trim();
            if (before.isNotEmpty) clauses.add(before);
            pendingHighlight ??= pendingPart;
          } else {
            clauses.add(seg);
          }
        }
      }

      if (acceptedHighlight != null) {
        widgets.add(
          _termsCallout(
            icon: Icons.verified_outlined,
            title: 'Hiệu lực hợp đồng & bảo hành đã chốt',
            body: acceptedHighlight,
            color: const Color(0xFF047857),
            bg: const Color(0xFFECFDF5),
            border: const Color(0xFFA7F3D0),
          ),
        );
      } else if (pendingHighlight != null) {
        widgets.add(
          _termsCallout(
            icon: Icons.schedule_outlined,
            title: 'Mốc hiệu lực & bảo hành',
            body: pendingHighlight,
            color: const Color(0xFF0369A1),
            bg: const Color(0xFFF0F9FF),
            border: const Color(0xFFBAE6FD),
          ),
        );
      }

      if (clauses.isNotEmpty) {
        if (widgets.isNotEmpty) widgets.add(const SizedBox(height: 10));
        for (var i = 0; i < clauses.length; i++) {
          final text = clauses[i];
          if (i > 0) widgets.add(const SizedBox(height: 6));
          final colonIdx = text.indexOf(':');
          final hasShortLabel = colonIdx > 0 && colonIdx <= 28;
          if (segments.length == 1 && !hasShortLabel) {
            widgets.add(
              Text(
                text,
                style: const TextStyle(
                  fontSize: 13,
                  color: Color(0xFF1E293B),
                  height: 1.45,
                ),
              ),
            );
          } else {
            widgets.add(
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: 6,
                    height: 6,
                    margin: const EdgeInsets.only(top: 6, right: 8),
                    decoration: const BoxDecoration(
                      color: Color(0xFF047857),
                      shape: BoxShape.circle,
                    ),
                  ),
                  Expanded(
                    child: hasShortLabel
                        ? Text.rich(
                            TextSpan(
                              children: [
                                TextSpan(
                                  text: '${text.substring(0, colonIdx + 1)} ',
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w700,
                                    color: Color(0xFF0F172A),
                                  ),
                                ),
                                TextSpan(
                                  text: text.substring(colonIdx + 1).trim(),
                                  style: const TextStyle(
                                    color: Color(0xFF334155),
                                  ),
                                ),
                              ],
                            ),
                            style: const TextStyle(fontSize: 13, height: 1.45),
                          )
                        : Text(
                            text,
                            style: const TextStyle(
                              fontSize: 13,
                              color: Color(0xFF334155),
                              height: 1.45,
                            ),
                          ),
                  ),
                ],
              ),
            );
          }
        }
      }
    }

    if (rawNotes.isNotEmpty) {
      final tags = <String>[];
      var cleaned = rawNotes.replaceAllMapped(RegExp(r'\[([^\]]+)\]'), (m) {
        final content = (m.group(1) ?? '').trim();
        if (content.isNotEmpty) {
          final isDuplicatePackage =
              content.toLowerCase().startsWith('gói duy trì:') &&
              (c.contractPackageName ?? '').isNotEmpty;
          if (!isDuplicatePackage) {
            tags.add(
              content.replaceFirst(
                RegExp(r'^Hợp đồng ký từ\s*', caseSensitive: false),
                '',
              ),
            );
          }
        }
        return '';
      });
      cleaned = cleaned
          .replaceAll(RegExp(r'\s*\.\s*\.$'), '.')
          .replaceAll(RegExp(r'\s{2,}'), ' ')
          .trim();

      if (tags.isNotEmpty || cleaned.isNotEmpty) {
        if (widgets.isNotEmpty) {
          widgets.add(const Divider(height: 20, color: Color(0xFFE2E8F0)));
        }
        if (tags.isNotEmpty) {
          widgets.add(
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final tag in tags)
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: const Color(0xFFF1F5F9),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: const Color(0xFFCBD5E1)),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(
                          Icons.link_rounded,
                          size: 13,
                          color: Color(0xFF475569),
                        ),
                        const SizedBox(width: 4),
                        Flexible(
                          child: Text(
                            tag,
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
              ],
            ),
          );
        }
        if (cleaned.isNotEmpty) {
          if (tags.isNotEmpty) widgets.add(const SizedBox(height: 8));
          widgets.add(
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: const Color(0xFFF8FAFC),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: const Color(0xFFE2E8F0)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Ghi chú thêm',
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                      color: Color(0xFF64748B),
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    cleaned,
                    style: const TextStyle(
                      fontSize: 13,
                      color: Color(0xFF334155),
                      height: 1.45,
                    ),
                  ),
                ],
              ),
            ),
          );
        }
      }
    }

    return widgets;
  }

  Widget _termsCallout({
    required IconData icon,
    required String title,
    required String body,
    required Color color,
    required Color bg,
    required Color border,
  }) => Container(
    width: double.infinity,
    padding: const EdgeInsets.all(10),
    decoration: BoxDecoration(
      color: bg,
      borderRadius: BorderRadius.circular(10),
      border: Border.all(color: border),
    ),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 17, color: color),
        const SizedBox(width: 8),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w800,
                  color: color,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                body,
                style: const TextStyle(
                  fontSize: 12.5,
                  color: Color(0xFF1E293B),
                  height: 1.4,
                ),
              ),
            ],
          ),
        ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    final c = _c;
    final renewals = [...c.renewals]
      ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    final totalDevices = c.equipment.fold<int>(0, (s, e) => s + e.quantity);
    var isOwner = false;
    try {
      isOwner = context.watch<FarmProvider>().currentRole == 'OWNER';
    } catch (_) {
      isOwner = false;
    }
    final canRenew = isOwner && c.canRenewPackage;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) Navigator.pop(context, _changed);
      },
      child: Scaffold(
        backgroundColor: AppColors.farmCanvas,
        appBar: AppBar(
          backgroundColor: AppColors.farmCanvas,
          foregroundColor: AppColors.ink,
          elevation: 0,
          title: Text(
            'Chi tiết hợp đồng #${c.contractNumber}',
            style: const TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.bold,
              color: AppColors.ink,
            ),
          ),
          actions: [
            IconButton(
              tooltip: 'Tải lại',
              onPressed: _loading ? null : _reload,
              icon: const Icon(Icons.refresh, color: AppColors.ink),
            ),
          ],
        ),
        body: RefreshIndicator(
          onRefresh: _reload,
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
            children: [
              if (_loading) const LinearProgressIndicator(minHeight: 2),
              if (_error != null)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Text(
                    'Không tải lại được chi tiết: $_error',
                    style: const TextStyle(
                      color: Color(0xFFDC2626),
                      fontSize: 13,
                    ),
                  ),
                ),
              _statusBanner(c),
              if (canRenew)
                Padding(
                  padding: const EdgeInsets.only(top: 10),
                  child: SizedBox(
                    width: double.infinity,
                    child: FilledButton.icon(
                      style: FilledButton.styleFrom(
                        backgroundColor: const Color(0xFFD97706),
                        minimumSize: const Size.fromHeight(44),
                      ),
                      onPressed: () async {
                        await showRenewalSheet(context, c);
                        if (!mounted) return;
                        _changed = true;
                        await _reload();
                      },
                      icon: const Icon(Icons.autorenew_rounded, size: 18),
                      label: const Text(
                        'Gia hạn gói dịch vụ',
                        style: TextStyle(fontWeight: FontWeight.bold),
                      ),
                    ),
                  ),
                ),
              _card(Icons.sell_outlined, 'Thông tin Vị trí & Cây trồng', [
                _row('Trang trại (Farm)', c.farmName),
                _row('Phân khu (Zone)', c.zoneName),
                if ((c.contractPackageName ?? '').isNotEmpty)
                  _row(
                    'Gói hợp đồng',
                    c.isCustomPackage
                        ? '${c.contractPackageName} · Riêng khách hàng'
                        : c.contractPackageName!,
                    color: const Color(0xFF047857),
                  ),
                _row(
                  'Cây trồng áp dụng',
                  (c.cropType ?? '').trim().isEmpty
                      ? 'Chưa ghi nhận'
                      : c.cropType!,
                  color: const Color(0xFF047857),
                ),
                _row(
                  'Ngày bắt đầu',
                  c.isPendingAcceptance ? 'Chờ nghiệm thu' : _d(c.startDate),
                ),
                _row(
                  'Ngày kết thúc',
                  c.isPendingAcceptance
                      ? 'Tính sau khi nghiệm thu'
                      : _d(c.endDate),
                  bold: true,
                ),
                _row(
                  'Bảo hành (${c.warrantyMonths} tháng)',
                  (c.warrantyStartDate != null && c.warrantyEndDate != null)
                      ? '${_d(c.warrantyStartDate!)} → ${_d(c.warrantyEndDate!)}'
                      : 'Bắt đầu từ ngày nghiệm thu',
                  color: const Color(0xFF047857),
                  bold: true,
                ),
                if (c.parentContractNumber != null)
                  _row(
                    'Tái ký từ HĐ trước',
                    c.parentContractNumber!,
                    color: const Color(0xFF4338CA),
                    bold: true,
                  ),
              ]),
              _card(
                Icons.person_outline,
                'Thông tin Khách hàng (Chủ trang trại)',
                [
                  _row('Khách hàng', c.lesseeName, bold: true),
                  _row('Số điện thoại', c.lesseePhone ?? '—'),
                  _row('Số CCCD / MST', c.lesseeIdentityNumber ?? '—'),
                  _row('Địa chỉ liên hệ', c.lesseeAddress ?? '—'),
                  _row(
                    'Ngày ký kết',
                    c.signedAtUtc != null
                        ? _d(c.signedAtUtc!)
                        : 'Chưa ghi nhận',
                  ),
                ],
              ),
              _card(
                Icons.payments_outlined,
                'Bảng tính giá trị hợp đồng & thanh toán',
                white: true,
                _paymentRows(c),
              ),
              _card(
                Icons.memory,
                'Thiết bị theo hợp đồng',
                white: true,
                trailing: c.equipment.isEmpty
                    ? null
                    : '${c.equipment.length} loại · tổng $totalDevices thiết bị',
                [
                  if (c.equipment.isEmpty)
                    const Text(
                      'Hợp đồng này chưa ghi nhận danh mục thiết bị.',
                      style: TextStyle(fontSize: 13, color: Color(0xFF64748B)),
                    ),
                  for (final e in c.equipment) _equipmentRow(e),
                ],
              ),
              if (renewals.isNotEmpty || (!_loading && _error == null))
                _card(Icons.history, 'Lịch sử gia hạn', [
                  if (renewals.isEmpty) const Text('Chưa có lần gia hạn nào.'),
                  for (final (index, renewal) in renewals.indexed) ...[
                    if (index > 0) const Divider(),
                    _row('Ngày gia hạn', _d(renewal.createdAt), bold: true),
                    _row('Hạn mới', _d(renewal.newEndDate)),
                    _row(
                      'Giá trị gia hạn',
                      _vnd.format(renewal.renewalValueVnd),
                    ),
                    if ((renewal.notes ?? '').trim().isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: Text(
                          renewal.notes!.trim(),
                          style: const TextStyle(
                            fontSize: 12.5,
                            color: Color(0xFF64748B),
                            height: 1.35,
                          ),
                        ),
                      ),
                  ],
                ]),
              if ((c.specialTerms ?? '').trim().isNotEmpty ||
                  (c.notes ?? '').trim().isNotEmpty)
                _card(
                  Icons.gavel_outlined,
                  'Điều khoản đặc biệt & Ghi chú',
                  white: true,
                  _buildSpecialTermsAndNotes(c),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
