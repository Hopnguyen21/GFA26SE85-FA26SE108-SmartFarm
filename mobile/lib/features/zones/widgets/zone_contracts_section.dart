import 'package:flutter/material.dart';
import '../../../core/widgets/section_card.dart';
import '../../../core/models/models.dart';
import '../../../core/services/api_service.dart';
import '../../contracts/zone_contract_forms.dart';
import '../../contracts/zone_contract_actions.dart';
import '../../contracts/zone_contract_logic.dart';
import '../../support/support_requests_screen.dart';
import '../../support/service_board_logic.dart';
import '../../support/technician_maintenance_screen.dart' show serviceStatusOf;
import '../../../core/utils/user_error.dart';
import '../honeycomb_estimate.dart' show formatVnd;

const _ink = Color(0xFF0F172A);
const _muted = Color(0xFF64748B);
const _brandGreen = Color(0xFF047857);

/// Hợp đồng của Zone đang mở (gộp `GET /zones/{zoneId}/contracts` và báo giá đã ký/cọc từ `/service-requests`
/// theo đúng logic Web `FarmsPage.tsx` + `zoneContractService.getAllContracts`).
class ZoneContractsSection extends StatefulWidget {
  final ZoneModel zone;
  final bool canManage;
  final bool showSupportAction;
  final VoidCallback? onSupportRequestCreated;
  const ZoneContractsSection({
    super.key,
    required this.zone,
    required this.canManage,
    this.showSupportAction = true,
    this.onSupportRequestCreated,
  });

  @override
  State<ZoneContractsSection> createState() => _ZoneContractsSectionState();
}

class _ZoneContractsSectionState extends State<ZoneContractsSection> {
  bool _loading = true;
  String? _error;
  List<ZoneContractModel> _contracts = [];
  List<ServiceQuotationEntry> _quotations = [];
  bool _quotesLoadFailed = false;
  int _loadVersion = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(ZoneContractsSection old) {
    super.didUpdateWidget(old);
    if (old.zone.zoneId != widget.zone.zoneId) _load();
  }

  Future<void> _load() async {
    final zoneId = widget.zone.zoneId;
    final version = ++_loadVersion;
    final quotesFuture = _loadServiceQuotations(zoneId);
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final all = await ContractApi.getZoneContracts(zoneId: zoneId);
      final (quotes, failed) = await quotesFuture;
      if (!mounted || version != _loadVersion) return;
      setState(() {
        _quotations = quotes;
        _quotesLoadFailed = failed;
        _contracts = [
          for (final c in all)
            if (c.zoneId.toLowerCase() == zoneId.toLowerCase()) c,
        ];
        _loading = false;
      });
    } catch (e) {
      if (!mounted || version != _loadVersion) return;
      setState(() {
        _error = userFacingError(e);
        _loading = false;
      });
    }
  }

  Future<(List<ServiceQuotationEntry>, bool)> _loadServiceQuotations(
    String zoneId,
  ) async {
    final list = <ServiceQuotationEntry>[];
    var failed = false;
    try {
      final requests = await SupportApi.getServiceRequests();
      final matches = requests.where(
        (r) =>
            '${r['zoneId']}'.toLowerCase() == zoneId.toLowerCase() &&
            (r['id']?.toString().trim().isNotEmpty ?? false),
      );
      final results = await Future.wait(
        matches.map((request) async {
          try {
            final quote = await SupportApi.getQuotation('${request['id']}');
            if (quote == null) return null;
            final requestStatus = serviceStatusOf(request);
            final quoteStatus = effectiveQuotationStatus(quote.status, request);
            final isSigned =
                const {
                  'Confirmed',
                  'SignedByOwner',
                  'DepositPaid',
                  'Completed',
                }.contains(quoteStatus) ||
                request['isContractSigned'] == true ||
                request['isDepositPaid'] == true ||
                request['isFullyPaid'] == true;
            if (isSigned) return (request: request, quote: quote);
            // Báo giá chưa ký chỉ hiển thị nếu phiếu lắp đặt chưa đóng.
            final isInstallation =
                serviceKindOf(request) == ServiceKind.installation;
            if (isInstallation &&
                !isClosedStatus(requestStatus) &&
                quoteStatus == 'SentToOwner') {
              return (request: request, quote: quote);
            }
          } catch (_) {
            failed = true;
          }
          return null;
        }),
      );
      list.addAll(results.nonNulls);
      list.sort(
        (a, b) => (b.quote.createdAtUtc?.millisecondsSinceEpoch ?? 0).compareTo(
          a.quote.createdAtUtc?.millisecondsSinceEpoch ?? 0,
        ),
      );
    } catch (_) {
      failed = true;
    }
    return (list, failed);
  }

  Future<void> _create({ZoneContractModel? expansionContract}) async {
    await Navigator.push<void>(
      context,
      MaterialPageRoute(
        builder: (_) => SupportRequestsScreen(
          zone: widget.zone,
          openCreateForm: expansionContract != null,
          expansionContractNumber: expansionContract?.contractNumber,
          onRequestCreated: widget.onSupportRequestCreated,
        ),
      ),
    );
    if (mounted) await _load();
  }

  String _fmtDate(String raw) {
    final d = DateTime.tryParse(raw);
    if (d == null) return raw.isEmpty ? '—' : raw;
    return '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year}';
  }

  ({String label, Color color, Color bg}) _statusStyle(
    ZoneContractModel c, {
    required bool isHistorical,
  }) {
    final st = c.status.toLowerCase();
    if (isHistorical) {
      if (st == 'expired' || c.daysRemaining < 0) {
        return (
          label: 'ĐÃ HẾT HẠN',
          color: const Color(0xFFDC2626),
          bg: const Color(0xFFFEF2F2),
        );
      }
      if (st == 'terminated') {
        return (
          label: 'ĐÃ THANH LÝ',
          color: const Color(0xFF475569),
          bg: const Color(0xFFF1F5F9),
        );
      }
      // Hợp đồng cũ chưa hết ngày nhưng đã bị thay thế bởi hợp đồng mới hơn.
      return (
        label: 'ĐÃ THAY THẾ',
        color: const Color(0xFF475569),
        bg: const Color(0xFFF1F5F9),
      );
    }
    if (c.isPendingAcceptance) {
      return (
        label: 'CHỜ NGHIỆM THU (ĐÃ CỌC)',
        color: const Color(0xFF0284C7),
        bg: const Color(0xFFE0F2FE),
      );
    }
    if (st == 'expired') {
      return (
        label: 'ĐÃ HẾT HẠN',
        color: const Color(0xFFDC2626),
        bg: const Color(0xFFFEF2F2),
      );
    }
    if (st == 'expiringsoon') {
      return (
        label: c.statusText.trim().isNotEmpty
            ? c.statusText.trim()
            : 'SẮP HẾT HẠN',
        color: const Color(0xFFD97706),
        bg: const Color(0xFFFEF3C7),
      );
    }
    return (
      label: c.statusText.trim().isNotEmpty
          ? c.statusText.trim()
          : 'ĐANG HOẠT ĐỘNG',
      color: _brandGreen,
      bg: const Color(0xFFECFDF5),
    );
  }

  Widget _buildActiveContractCard(
    BuildContext context,
    ZoneContractModel c, {
    required bool fromQuotation,
  }) {
    final badge = _statusStyle(c, isHistorical: false);
    final months = contractDurationMonths(c.startDate, c.endDate);
    final crop = (c.cropType?.trim().isNotEmpty == true)
        ? c.cropType!.trim()
        : (widget.zone.currentCrop.trim().isNotEmpty
              ? widget.zone.currentCrop.trim()
              : 'Chưa ghi nhận');
    final depositPct = c.totalContractValueVnd > 0 && c.depositVnd > 0
        ? (c.depositVnd / c.totalContractValueVnd * 100).round()
        : BusinessParameters.active.depositPercent.round();
    final areaText = widget.zone.areaM2 > 0
        ? '${widget.zone.areaM2.toStringAsFixed(0)} m²'
        : null;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        InkWell(
          onTap: () async {
            await Navigator.push(
              context,
              MaterialPageRoute(
                builder: (_) => ZoneContractDetailScreen(
                  contract: c,
                  reloadFromApi: !fromQuotation,
                ),
              ),
            );
            if (mounted) await _load();
          },
          borderRadius: BorderRadius.circular(14),
          child: Container(
            margin: const EdgeInsets.only(top: 8),
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: const Color(0xFFF8FAFC),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: badge.color.withValues(alpha: 0.35),
                width: 1.2,
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Wrap(
                        spacing: 8,
                        runSpacing: 6,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(
                            c.contractNumber,
                            style: const TextStyle(
                              fontWeight: FontWeight.w800,
                              fontSize: 15,
                              color: _ink,
                            ),
                          ),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 3,
                            ),
                            decoration: BoxDecoration(
                              color: badge.bg,
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(
                                color: badge.color.withValues(alpha: 0.3),
                              ),
                            ),
                            child: Text(
                              badge.label,
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w800,
                                color: badge.color,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const Icon(Icons.chevron_right, size: 20, color: _muted),
                  ],
                ),
                const SizedBox(height: 10),
                _metaLine(
                  Icons.person_outline,
                  'Bên thuê: ${c.lesseeName}'
                  '${(c.lesseePhone ?? '').trim().isNotEmpty ? ' · ${c.lesseePhone}' : ''}',
                ),
                const SizedBox(height: 4),
                _metaLine(
                  Icons.calendar_today_outlined,
                  c.isPendingAcceptance
                      ? 'Tính từ ngày nghiệm thu · ${c.warrantyMonths} tháng'
                      : '${_fmtDate(c.startDate)} → ${_fmtDate(c.endDate)}'
                            '${months != null ? ' · $months tháng' : ''}',
                ),
                const SizedBox(height: 2),
                Padding(
                  padding: const EdgeInsets.only(left: 20),
                  child: Text(
                    c.isPendingAcceptance
                        ? 'Mốc hiệu lực & bảo hành bắt đầu từ ngày nghiệm thu'
                        : c.daysRemaining >= 0
                        ? 'Còn ${c.daysRemaining} ngày hiệu lực'
                        : 'Đã quá hạn ${c.daysRemaining.abs()} ngày',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: badge.color,
                    ),
                  ),
                ),
                const SizedBox(height: 4),
                _metaLine(
                  Icons.eco_outlined,
                  '$crop${areaText != null ? ' · $areaText' : ''}',
                ),
                if ((c.contractPackageName ?? '').isNotEmpty) ...[
                  const SizedBox(height: 4),
                  _metaLine(
                    Icons.card_membership_outlined,
                    'Gói: ${c.contractPackageName}',
                    color: _brandGreen,
                  ),
                ],
                const Divider(height: 18),
                Row(
                  children: [
                    Expanded(
                      child: Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: const Color(0xFFEEF2FF),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              'Tổng thanh toán',
                              style: TextStyle(
                                fontSize: 11,
                                color: Color(0xFF4338CA),
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              formatVnd(c.totalContractValueVnd),
                              style: const TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w800,
                                color: Color(0xFF1E1B4B),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: const Color(0xFFECFDF5),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Tạm ứng ($depositPct%)',
                              style: const TextStyle(
                                fontSize: 11,
                                color: _brandGreen,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              formatVnd(c.depositVnd),
                              style: const TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w800,
                                color: Color(0xFF064E3B),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
                if (c.equipment.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  const Text(
                    'Thiết bị đi kèm hợp đồng',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: _ink,
                    ),
                  ),
                  const SizedBox(height: 4),
                  for (final item in c.equipment)
                    Text(
                      '• ${item.quantity} × ${item.name}',
                      style: const TextStyle(fontSize: 12.5, color: _muted),
                    ),
                ],
                const SizedBox(height: 10),
                const Text(
                  'Chi tiết đầy đủ →',
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 12.5,
                    color: _brandGreen,
                  ),
                ),
              ],
            ),
          ),
        ),
        if (widget.canManage)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                if (c.canRenewPackage && !fromQuotation)
                  OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size(0, 44),
                    ),
                    onPressed: () async {
                      await showContractRenewalInfo(context, c);
                      if (mounted) await _load();
                    },
                    icon: const Icon(Icons.autorenew_rounded, size: 16),
                    label: const Text('Gia hạn gói'),
                  )
                else
                  OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size(0, 44),
                    ),
                    onPressed: () => _create(expansionContract: c),
                    icon: const Icon(Icons.autorenew_rounded, size: 16),
                    label: const Text('Gia hạn hợp đồng'),
                  ),
                TextButton.icon(
                  style: TextButton.styleFrom(minimumSize: const Size(0, 44)),
                  onPressed: () => _create(expansionContract: c),
                  icon: const Icon(Icons.add_circle_outline, size: 16),
                  label: const Text('Yêu cầu mở rộng'),
                ),
              ],
            ),
          ),
      ],
    );
  }

  Widget _buildHistoricalCard(BuildContext context, ZoneContractModel c) {
    final badge = _statusStyle(c, isHistorical: true);
    final months = contractDurationMonths(c.startDate, c.endDate);
    return InkWell(
      onTap: () async {
        await Navigator.push(
          context,
          MaterialPageRoute(
            builder: (_) => ZoneContractDetailScreen(contract: c),
          ),
        );
        if (mounted) await _load();
      },
      borderRadius: BorderRadius.circular(12),
      child: Container(
        margin: const EdgeInsets.only(top: 8),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: const Color(0xFFF8FAFC),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: const Color(0xFFE2E8F0)),
        ),
        child: Row(
          children: [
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
                          fontWeight: FontWeight.bold,
                          fontSize: 14,
                          color: Color(0xFF4338CA),
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 7,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: badge.bg,
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          badge.label,
                          style: TextStyle(
                            fontSize: 10.5,
                            fontWeight: FontWeight.w700,
                            color: badge.color,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '${_fmtDate(c.startDate)} → ${_fmtDate(c.endDate)}'
                    '${months != null ? ' ($months tháng)' : ''}'
                    '${c.lesseeName.isNotEmpty ? ' · ${c.lesseeName}' : ''}',
                    style: const TextStyle(fontSize: 12.5, color: _muted),
                  ),
                  if ((c.cropType ?? '').trim().isNotEmpty)
                    Text(
                      c.cropType!.trim(),
                      style: const TextStyle(fontSize: 12, color: _muted),
                    ),
                  const SizedBox(height: 6),
                  Text(
                    '${formatVnd(c.totalContractValueVnd)} · Xem HĐ cũ',
                    style: const TextStyle(
                      fontWeight: FontWeight.w700,
                      fontSize: 12.5,
                      color: _ink,
                    ),
                  ),
                ],
              ),
            ),
            const Icon(Icons.chevron_right, size: 18, color: _muted),
          ],
        ),
      ),
    );
  }

  Widget _metaLine(IconData icon, String text, {Color color = _muted}) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Padding(
        padding: const EdgeInsets.only(top: 1),
        child: Icon(icon, size: 15, color: color),
      ),
      const SizedBox(width: 6),
      Expanded(
        child: Text(
          text,
          style: TextStyle(
            fontSize: 12.5,
            color: color,
            fontWeight: color == _muted ? FontWeight.w500 : FontWeight.w600,
          ),
        ),
      ),
    ],
  );

  @override
  Widget build(BuildContext context) {
    final resolved = resolveZoneContractsSection(
      contracts: _contracts,
      serviceQuotations: _quotations,
      zone: widget.zone,
    );
    final active = resolved.active;
    final history = resolved.historical;
    final pendingQuotes = resolved.pendingQuotes;

    return SectionCard(
      title: 'Hợp đồng của Zone',
      icon: Icons.assignment_outlined,
      trailing: IconButton(
        tooltip: 'Tải lại hợp đồng',
        onPressed: _loading ? null : _load,
        icon: const Icon(Icons.refresh, size: 20),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (_loading)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 12),
              child: LinearProgressIndicator(minHeight: 2),
            )
          else if (_error != null)
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Không tải được hợp đồng: $_error',
                    style: const TextStyle(
                      fontSize: 12,
                      color: Color(0xFFB91C1C),
                    ),
                  ),
                ),
                TextButton(onPressed: _load, child: const Text('Thử lại')),
              ],
            )
          else ...[
            if (_quotesLoadFailed)
              const Padding(
                padding: EdgeInsets.only(bottom: 6),
                child: Text(
                  'Chưa tải đủ hồ sơ báo giá.',
                  style: TextStyle(fontSize: 12, color: _muted),
                ),
              ),
            if (active == null && pendingQuotes.isEmpty && history.isEmpty) ...[
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Text(
                  widget.canManage
                      ? 'Zone chưa có hợp đồng. Mở tab Triển khai IoT để xem điều kiện và gửi yêu cầu khảo sát, báo giá và lập hợp đồng.'
                      : 'Zone chưa có hợp đồng.',
                  style: const TextStyle(fontSize: 12, color: _muted),
                ),
              ),
              const Padding(
                padding: EdgeInsets.only(top: 10),
                child: Text(
                  'Lịch sử hợp đồng',
                  style: TextStyle(fontWeight: FontWeight.w800, fontSize: 13.5),
                ),
              ),
              const Padding(
                padding: EdgeInsets.only(top: 4),
                child: Text(
                  'Chưa có hợp đồng cũ được ghi nhận cho Zone này.',
                  style: TextStyle(fontSize: 12, color: _muted),
                ),
              ),
            ] else ...[
              if (active != null) ...[
                const Text(
                  'Hợp đồng đang áp dụng',
                  style: TextStyle(fontWeight: FontWeight.w800, fontSize: 13.5),
                ),
                _buildActiveContractCard(
                  context,
                  active,
                  fromQuotation: resolved.activeIsFromQuotation,
                ),
              ] else
                const Text(
                  'Zone hiện chưa có hợp đồng đang áp dụng.',
                  style: TextStyle(fontSize: 12.5, color: _muted),
                ),
              if (pendingQuotes.isNotEmpty) ...[
                const Padding(
                  padding: EdgeInsets.only(top: 14, bottom: 2),
                  child: Text(
                    'Báo giá / yêu cầu đang xử lý',
                    style: TextStyle(
                      fontWeight: FontWeight.w800,
                      fontSize: 13.5,
                    ),
                  ),
                ),
                for (final entry in pendingQuotes)
                  Material(
                    type: MaterialType.transparency,
                    child: ListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text(quotationContractCode(entry.quote)),
                      subtitle: Text(
                        'Chờ ký và tạm ứng · ${formatVnd(entry.quote.totalAmount)}',
                      ),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () async {
                        await showServiceRequestDetail(
                          context,
                          entry.request,
                          zone: widget.zone,
                        );
                        if (mounted) await _load();
                      },
                    ),
                  ),
              ],
              Padding(
                padding: const EdgeInsets.only(top: 14),
                child: Row(
                  children: [
                    const Expanded(
                      child: Text(
                        'Lịch sử hợp đồng',
                        style: TextStyle(
                          fontWeight: FontWeight.w800,
                          fontSize: 13.5,
                        ),
                      ),
                    ),
                    if (history.isNotEmpty)
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: const Color(0xFFF1F5F9),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(
                          '${history.length} hợp đồng cũ',
                          style: const TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            color: Color(0xFF475569),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              if (history.isEmpty)
                const Padding(
                  padding: EdgeInsets.only(top: 4),
                  child: Text(
                    'Chưa có hợp đồng cũ được ghi nhận cho Zone này.',
                    style: TextStyle(fontSize: 12, color: _muted),
                  ),
                )
              else
                for (final h in history) _buildHistoricalCard(context, h),
            ],
          ],
          if (widget.canManage && widget.showSupportAction)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: _brandGreen,
                    side: const BorderSide(color: _brandGreen),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                    minimumSize: const Size.fromHeight(44),
                  ),
                  onPressed: _loading ? null : _create,
                  icon: const Icon(Icons.add, size: 18),
                  label: const Text('Gửi yêu cầu hỗ trợ kỹ thuật'),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
