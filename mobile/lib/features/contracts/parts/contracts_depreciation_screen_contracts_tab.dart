part of '../contracts_depreciation_screen.dart';

extension _ContractsDepreciationScreenStateContractsTab
    on _ContractsDepreciationScreenState {
  // ─────────────────────────────────────────
  // TAB 1: Danh sách Hợp đồng thuê Zone
  // ─────────────────────────────────────────
  Widget _buildContractsTab(FarmProvider provider, bool isOwner) {
    final split = splitCurrentAndHistoricalContracts(_contracts);
    final filtered = switch (_contractStatusFilter) {
      'ACTIVE' => _contracts.where((c) => c.isActive).toList(),
      'EXPIRING' => _contracts.where((c) => c.isExpiringSoon).toList(),
      'HISTORY' => split.historical,
      _ => _contracts,
    };

    final totalContractValue = _contracts
        .where((c) => c.isActive)
        .fold<double>(0, (sum, item) => sum + item.totalContractValueVnd);
    final totalDeposit = _contracts
        .where((c) => c.isActive)
        .fold<double>(0, (sum, item) => sum + item.depositVnd);

    return RefreshIndicator(
      onRefresh: _loadData,
      color: const Color(0xFF10B981),
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 80),
        children: [
          // Phân biệt với cọc/nghiệm thu của yêu cầu dịch vụ kỹ thuật (nằm ở "Yêu cầu & Hợp đồng").
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            margin: const EdgeInsets.only(bottom: 14),
            decoration: BoxDecoration(
              color: const Color(0xFFF0F9FF),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: const Color(0xFFBAE6FD)),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Icon(
                  Icons.info_outline,
                  size: 16,
                  color: Color(0xFF0369A1),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Hợp đồng của từng Zone (đang hiệu lực và đã kết thúc). Cọc ${BusinessParametersStore.current.depositLabel} / nghiệm thu ${BusinessParametersStore.current.remainingLabel} của báo giá lắp đặt nằm ở "Yêu cầu & Hợp đồng".',
                    style: const TextStyle(
                      fontSize: 12,
                      color: Color(0xFF0369A1),
                      height: 1.4,
                    ),
                  ),
                ),
              ],
            ),
          ), // Metrics Cards
          Row(
            children: [
              Expanded(
                child: _buildMetricCard(
                  title: 'Tổng Giá Trị HĐ',
                  value: currencyFormat.format(totalContractValue),
                  icon: Icons.payments_outlined,
                  iconColor: const Color(0xFF047857),
                  subText:
                      '${_contracts.where((c) => c.isActive).length} hợp đồng hoạt động',
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _buildMetricCard(
                  title: 'Tổng Tiền Đặt Cọc',
                  value: currencyFormat.format(totalDeposit),
                  icon: Icons.savings_outlined,
                  iconColor: const Color(0xFF0284C7),
                  subText:
                      'Đặt cọc ${BusinessParametersStore.current.depositLabel} giá trị hợp đồng',
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),

          // Filters row
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                _buildFilterChip(
                  'Tất cả (${_contracts.length})',
                  _contractStatusFilter == 'ALL',
                  () {
                    _rebuild(() => _contractStatusFilter = 'ALL');
                  },
                ),
                const SizedBox(width: 8),
                _buildFilterChip(
                  'Đang hiệu lực (${_contracts.where((c) => c.isActive).length})',
                  _contractStatusFilter == 'ACTIVE',
                  () {
                    _rebuild(() => _contractStatusFilter = 'ACTIVE');
                  },
                ),
                const SizedBox(width: 8),
                _buildFilterChip(
                  'Sắp hết hạn (${_contracts.where((c) => c.isExpiringSoon).length})',
                  _contractStatusFilter == 'EXPIRING',
                  () {
                    _rebuild(() => _contractStatusFilter = 'EXPIRING');
                  },
                ),
                const SizedBox(width: 8),
                _buildFilterChip(
                  'Lịch sử cũ (${split.historical.length})',
                  _contractStatusFilter == 'HISTORY',
                  () {
                    _rebuild(() => _contractStatusFilter = 'HISTORY');
                  },
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),

          if (filtered.isEmpty)
            _buildEmptyState(
              _contractStatusFilter == 'HISTORY'
                  ? 'Chưa có hợp đồng cũ nào trong lịch sử.'
                  : 'Không tìm thấy hợp đồng nào phù hợp bộ lọc.',
              Icons.assignment_late_outlined,
            )
          else if (_contractStatusFilter == 'ALL') ...[
            _buildContractSectionHeader(
              icon: Icons.verified_outlined,
              title: 'Hợp đồng hiện tại',
              count: split.current.length,
              color: const Color(0xFF047857),
              bgColor: const Color(0xFFECFDF5),
            ),
            ..._buildGroupedContractCards(split.current, isOwner),
            const SizedBox(height: 8),
            _buildContractSectionHeader(
              icon: Icons.history_rounded,
              title: 'Lịch sử hợp đồng cũ',
              count: split.historical.length,
              color: const Color(0xFF475569),
              bgColor: const Color(0xFFF1F5F9),
            ),
            if (split.historical.isEmpty)
              Container(
                padding: const EdgeInsets.all(14),
                margin: const EdgeInsets.only(bottom: 12),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: const Color(0xFFE2E8F0)),
                ),
                child: const Text(
                  'Chưa có hợp đồng cũ nào trong lịch sử. Hợp đồng sau khi hết hạn hoặc thay thế sẽ tự động lưu tại đây.',
                  style: TextStyle(
                    fontSize: 12,
                    color: Color(0xFF64748B),
                    height: 1.4,
                  ),
                ),
              )
            else
              ..._buildGroupedContractCards(split.historical, isOwner),
          ] else
            ..._buildGroupedContractCards(filtered, isOwner),
          const SizedBox(height: 70),
        ],
      ),
    );
  }

  Widget _buildContractSectionHeader({
    required IconData icon,
    required String title,
    required int count,
    required Color color,
    required Color bgColor,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(
        children: [
          Icon(icon, size: 17, color: color),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              title,
              style: TextStyle(
                fontSize: 13.5,
                fontWeight: FontWeight.w800,
                color: color,
              ),
            ),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
            decoration: BoxDecoration(
              color: bgColor,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: color.withValues(alpha: 0.25)),
            ),
            child: Text(
              '$count hợp đồng',
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w700,
                color: color,
              ),
            ),
          ),
        ],
      ),
    );
  }

  List<Widget> _buildGroupedContractCards(
    List<ZoneContractModel> items,
    bool isOwner,
  ) {
    return [
      for (final g in groupContractsWithSupplements(items)) ...[
        _buildContractCard(g.main, isOwner),
        if (g.supplements.isNotEmpty)
          Padding(
            key: ValueKey('supplements-${g.main.id}'),
            padding: const EdgeInsets.only(left: 18),
            child: Container(
              padding: const EdgeInsets.only(left: 10),
              decoration: const BoxDecoration(
                border: Border(
                  left: BorderSide(color: Color(0xFFA7F3D0), width: 2),
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: Text(
                      'Hợp đồng bổ sung của ${g.main.contractNumber} (${g.supplements.length})',
                      style: const TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                        color: Color(0xFF047857),
                      ),
                    ),
                  ),
                  for (final s in g.supplements) _buildContractCard(s, isOwner),
                ],
              ),
            ),
          ),
      ],
    ];
  }

  String _formatDateVN(String raw) {
    final d = DateTime.tryParse(raw);
    if (d == null) return raw;
    return '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year}';
  }

  Widget _buildContractCard(ZoneContractModel contract, bool isOwner) {
    final isExpired =
        !contract.isPendingAcceptance &&
        (contract.status == 'Expired' ||
            (contract.isActive && contract.daysRemaining < 0));
    Color statusBg = const Color(0xFFECFDF5);
    Color statusColor = const Color(0xFF047857);
    if (contract.isPendingAcceptance) {
      statusBg = const Color(0xFFE0F2FE);
      statusColor = const Color(0xFF0284C7);
    } else if (isExpired) {
      statusBg = const Color(0xFFFEF2F2);
      statusColor = const Color(0xFFDC2626);
    } else if (!contract.isActive) {
      statusBg = const Color(0xFFF1F5F9);
      statusColor = const Color(0xFF64748B);
    } else if (contract.isExpiringSoon) {
      statusBg = const Color(0xFFFEF3C7);
      statusColor = const Color(0xFFD97706);
    }

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: contract.isExpiringSoon
              ? const Color(0xFFF59E0B)
              : const Color(0xFFE2E8F0),
          width: contract.isExpiringSoon ? 1.5 : 1,
        ),
        boxShadow: [
          BoxShadow(
            color: contract.isExpiringSoon
                ? const Color(0xFFF59E0B).withValues(alpha: 0.12)
                : Colors.black.withValues(alpha: 0.03),
            blurRadius: contract.isExpiringSoon ? 10 : 6,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          onTap: () => _showContractDetailsModal(contract),
          borderRadius: BorderRadius.circular(16),
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0xFF0B5E56),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        contract.contractNumber,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 11,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                    Text(
                      contract.zoneName,
                      style: const TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 13,
                        color: Color(0xFF0F172A),
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: statusBg,
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        contract.statusText,
                        style: TextStyle(
                          color: statusColor,
                          fontSize: 11,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),

                // Lessee info
                Row(
                  children: [
                    const Icon(
                      Icons.person_outline,
                      size: 15,
                      color: Color(0xFF64748B),
                    ),
                    const SizedBox(width: 4),
                    Expanded(
                      child: Text(
                        'Bên ký: ${contract.lesseeName}'
                        '${contract.lesseePhone != null && contract.lesseePhone!.isNotEmpty ? ' (${contract.lesseePhone})' : ''}',
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: Color(0xFF334155),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),

                if ((contract.contractPackageName ?? '').isNotEmpty) ...[
                  Row(
                    children: [
                      const Icon(
                        Icons.card_membership_outlined,
                        size: 14,
                        color: Color(0xFF047857),
                      ),
                      const SizedBox(width: 4),
                      Expanded(
                        child: Text(
                          contract.isCustomPackage
                              ? 'Gói: ${contract.contractPackageName} (Riêng)'
                              : 'Gói: ${contract.contractPackageName}',
                          style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: Color(0xFF047857),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                ],

                // Financial & dates row
                Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  spacing: 16,
                  runSpacing: 8,
                  children: [
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          contract.monthlyRentVnd > 0
                              ? 'Giá trị / tháng'
                              : 'Tổng giá trị HĐ',
                          style: const TextStyle(
                            fontSize: 11,
                            color: Color(0xFF64748B),
                          ),
                        ),
                        Text(
                          currencyFormat.format(
                            contract.monthlyRentVnd > 0
                                ? contract.monthlyRentVnd
                                : contract.totalContractValueVnd,
                          ),
                          style: const TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.bold,
                            color: Color(0xFF047857),
                          ),
                        ),
                      ],
                    ),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Tiền đặt cọc',
                          style: TextStyle(
                            fontSize: 11,
                            color: Color(0xFF64748B),
                          ),
                        ),
                        Text(
                          currencyFormat.format(contract.depositVnd),
                          style: const TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.bold,
                            color: Color(0xFF0284C7),
                          ),
                        ),
                      ],
                    ),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Thời hạn hợp đồng',
                          style: TextStyle(
                            fontSize: 11,
                            color: Color(0xFF64748B),
                          ),
                        ),
                        Text(
                          contract.isPendingAcceptance
                              ? 'Tính từ ngày nghiệm thu (${contract.warrantyMonths} tháng)'
                              : '${_formatDateVN(contract.startDate)} ➔ ${_formatDateVN(contract.endDate)}',
                          style: const TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),

                if (contract.isInEffect() || contract.isLapsed()) ...[
                  const Divider(height: 18),
                  Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: 8,
                    runSpacing: 6,
                    children: [
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            contract.isExpiringSoon
                                ? Icons.warning_amber_rounded
                                : Icons.schedule,
                            size: 14,
                            color: contract.isExpiringSoon
                                ? const Color(0xFFD97706)
                                : const Color(0xFF64748B),
                          ),
                          const SizedBox(width: 4),
                          Text(
                            contract.isPendingAcceptance
                                ? 'Chờ nghiệm thu'
                                : contract.daysRemaining > 0
                                ? 'Còn ${contract.daysRemaining} ngày'
                                : 'Đã đến hạn hợp đồng',
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.bold,
                              color: contract.isPendingAcceptance
                                  ? const Color(0xFF0284C7)
                                  : contract.isExpiringSoon
                                  ? const Color(0xFFD97706)
                                  : const Color(0xFF64748B),
                            ),
                          ),
                        ],
                      ),
                      if (isOwner && !contract.isPendingAcceptance)
                        Wrap(
                          spacing: 8,
                          runSpacing: 4,
                          children: [
                            OutlinedButton.icon(
                              onPressed: () =>
                                  _showRenewContractDialog(contract),
                              icon: Icon(
                                contract.canRenewPackage
                                    ? Icons.autorenew
                                    : Icons.sensors,
                                size: 14,
                                color: const Color(0xFF047857),
                              ),
                              label: Text(
                                contract.canRenewPackage
                                    ? 'Gia hạn gói'
                                    : 'Tạo yêu cầu mới',
                                style: const TextStyle(
                                  fontSize: 11,
                                  color: Color(0xFF047857),
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                              style: OutlinedButton.styleFrom(
                                side: const BorderSide(
                                  color: Color(0xFF047857),
                                ),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 4,
                                ),
                              ),
                            ),
                            if (contract.isInEffect())
                              OutlinedButton.icon(
                                onPressed: () => _openSupportForm(
                                  contract.zoneId,
                                  expansionContractNumber:
                                      contract.contractNumber,
                                ),
                                icon: const Icon(
                                  Icons.add_circle_outline,
                                  size: 16,
                                ),
                                label: const Text('Yêu cầu mở rộng'),
                              ),
                          ],
                        ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
