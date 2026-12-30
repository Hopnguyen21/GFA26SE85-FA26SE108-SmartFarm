part of '../zone_detail_screen.dart';

extension _ZoneDetailScreenStateDevices on _ZoneDetailScreenState {
  // ─── Tab 2: Thiết bị ─────────────────────────────────────────
  Widget _buildDevicesTab(
    BuildContext context,
    FarmProvider provider,
    List<ActuatorModel> actuators,
  ) {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Node sensors header
          const Text(
            'TRẠM SENSOR NODE LORA',
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.bold,
              color: Color(0xFF64748B),
              letterSpacing: 0.8,
            ),
          ),
          const SizedBox(height: 10),
          ZoneNodeSummaryCard(
            zoneId: widget.zone.zoneId,
            zoneName: widget.zone.name,
            // Kỹ thuật viên chỉ chấm/sửa vị trí node qua màn Gắn Node của phiếu lắp đặt (có cổng phiếu xuất kho đã duyệt);
            // ở đây chỉ Owner được sửa toạ độ trực tiếp.
            canEditLocations: provider.currentRole == 'OWNER',
          ),

          const SizedBox(height: 20),

          // Actuators
          Wrap(
            spacing: 8,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              const Text(
                'ĐIỀU KHIỂN RƠ-LE BƠM/QUẠT',
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.bold,
                  color: Color(0xFF64748B),
                  letterSpacing: 0.8,
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 8,
                  vertical: 2.5,
                ),
                decoration: BoxDecoration(
                  color: const Color(0xFFECFDF5),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: const Color(0xFFA7F3D0)),
                ),
                child: Text(
                  relaySummary(actuators),
                  style: const TextStyle(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w700,
                    color: Color(0xFF047857),
                  ),
                ),
              ),
              Text(
                provider.canControlZone(widget.zone.zoneId)
                    ? (provider.currentRole == 'OWNER'
                          ? 'Toàn quyền'
                          : 'Được điều khiển')
                    : 'Chỉ xem',
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  color: provider.canControlZone(widget.zone.zoneId)
                      ? const Color(0xFF047857)
                      : const Color(0xFF64748B),
                ),
              ),
            ],
          ),
          if (!provider.canControlZone(widget.zone.zoneId))
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                provider.currentRole == 'FARMER'
                    ? 'Bạn chưa được chủ trang trại cấp quyền điều khiển thiết bị tại Zone này nên chỉ xem được trạng thái.'
                    : 'Vai trò của bạn không có quyền ra lệnh điều khiển thiết bị; chỉ xem trạng thái.',
                style: const TextStyle(
                  fontSize: 11,
                  color: Color(0xFF64748B),
                  height: 1.35,
                ),
              ),
            ),
          const SizedBox(height: 6),

          if (actuators.isNotEmpty) ...[
            EmergencyStopButton(
              zoneId: widget.zone.zoneId,
              zoneName: widget.zone.name,
            ),
            if (actuators.any((a) => a.emergencyLocked)) ...[
              const SizedBox(height: 8),
              _buildEmergencyLockBanner(context, provider, actuators),
            ],
            const SizedBox(height: 8),
          ],

          if (provider.currentRole != 'TECHNICIAN') ...[
            Row(
              children: [
                Expanded(
                  child: _toolButton(
                    Icons.history_rounded,
                    'Lịch sử điều khiển',
                    () => Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) =>
                            ActuatorHistoryScreen(zone: widget.zone),
                      ),
                    ),
                  ),
                ),
                if (provider.currentRole == 'OWNER') ...[
                  const SizedBox(width: 8),
                  Expanded(
                    child: _toolButton(
                      Icons.event_repeat_rounded,
                      'Lịch tưới & đồng bộ',
                      () => Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => ZoneIrrigationPage(zone: widget.zone),
                        ),
                      ),
                    ),
                  ),
                ],
              ],
            ),
            const SizedBox(height: 12),
          ],

          if (actuators.isEmpty &&
              provider.actuatorErrorFor(widget.zone.zoneId) != null)
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: const Color(0xFFFEF2F2),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: const Color(0xFFFECACA)),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      'Không tải được thiết bị của Zone: ${provider.actuatorErrorFor(widget.zone.zoneId)}',
                      style: const TextStyle(
                        color: Color(0xFFB91C1C),
                        fontSize: 12,
                      ),
                    ),
                  ),
                  TextButton(
                    onPressed: () => provider.refreshCurrentZoneActuators(
                      zoneId: widget.zone.zoneId,
                    ),
                    child: const Text('Thử lại'),
                  ),
                ],
              ),
            )
          else if (actuators.isEmpty)
            Container(
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                color: const Color(0xFFF8FAFC),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: const Color(0xFFE2E8F0),
                  style: BorderStyle.solid,
                ),
              ),
              child: const Center(
                child: Column(
                  children: [
                    Icon(
                      Icons.device_unknown_outlined,
                      size: 36,
                      color: Color(0xFF94A3B8),
                    ),
                    SizedBox(height: 8),
                    Text(
                      'Chưa có thiết bị chấp hành nào được gán vào Zone này.',
                      style: TextStyle(color: Color(0xFF94A3B8), fontSize: 12),
                      textAlign: TextAlign.center,
                    ),
                  ],
                ),
              ),
            )
          else
            ...actuators.map(
              (act) => _buildActuatorCard(context, provider, act),
            ),

          const SizedBox(height: 20),

          // Safety rule banner
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: const Color(0xFFFFF7ED),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: const Color(0xFFFED7AA)),
            ),
            child: const Row(
              children: [
                Icon(Icons.shield_outlined, color: Color(0xFFD97706), size: 22),
                SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Giới hạn an toàn do máy chủ quyết định',
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 12,
                          color: Color(0xFF92400E),
                        ),
                      ),
                      SizedBox(height: 3),
                      Text(
                        'Thời lượng tối đa, khóa an toàn (interlock), hoãn do mưa và dữ liệu cảm biến quá cũ đều do máy chủ kiểm tra. Ứng dụng chỉ báo lệnh thành công khi thiết bị phản hồi; nếu bị từ chối sẽ hiện đúng lý do của máy chủ.',
                        style: TextStyle(
                          fontSize: 11,
                          color: Color(0xFFB45309),
                          height: 1.4,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          if (provider.currentRole != 'FARMER') ...[
            const SizedBox(height: 16),
            ZoneReplacementHistorySection(zoneId: widget.zone.zoneId),
          ],
          const SizedBox(height: 112),
        ],
      ),
    );
  }

  ({IconData icon, Color color, Color bg}) _actuatorVisual(ActuatorModel act) {
    final t = act.actuatorType.toUpperCase();
    final n = act.name.toLowerCase();
    if (t.contains('FAN') || n.contains('fan') || n.contains('quạt')) {
      return (
        icon: Icons.air_rounded,
        color: const Color(0xFF0D9488),
        bg: const Color(0xFFF0FDFA),
      );
    }
    if (t.contains('VALVE') || n.contains('valve') || n.contains('van')) {
      return (
        icon: Icons.tune_rounded,
        color: const Color(0xFF0891B2),
        bg: const Color(0xFFECFEFF),
      );
    }
    if (t.contains('LIGHT') || n.contains('light') || n.contains('đèn')) {
      return (
        icon: Icons.wb_sunny_rounded,
        color: const Color(0xFFD97706),
        bg: const Color(0xFFFFFBEB),
      );
    }
    if (t.contains('PUMP') ||
        t.contains('WATER') ||
        n.contains('bơm') ||
        n.contains('pump')) {
      return (
        icon: Icons.water_drop_rounded,
        color: const Color(0xFF0284C7),
        bg: const Color(0xFFF0F9FF),
      );
    }
    return (
      icon: Icons.electrical_services_rounded,
      color: const Color(0xFF475569),
      bg: const Color(0xFFF1F5F9),
    );
  }

  Widget _buildActuatorCard(
    BuildContext context,
    FarmProvider provider,
    ActuatorModel act,
  ) {
    final visual = _actuatorVisual(act);

    final place = actuatorPlaceLabel(
      act,
      provider.actuators.where((x) => x.zoneId == act.zoneId),
    );
    final notReady = actuatorNotReadyReason(act);
    final problem = provider.actuatorProblemFor(act.actuatorId);
    // Cần chú ý (cam): chưa sẵn sàng, chờ ACK, chưa xác minh được, hoặc lệnh gần nhất không được xác nhận.
    final attention =
        notReady != null ||
        act.awaitingAck ||
        act.statusUnverified ||
        problem != null;

    return AnimatedContainer(
      duration: const Duration(milliseconds: 180),
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: act.isRunning ? const Color(0xFFF0FDF4) : Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: act.isRunning
              ? const Color(0xFF10B981)
              : const Color(0xFFE2E8F0),
          width: act.isRunning ? 1.5 : 1,
        ),
        boxShadow: [
          BoxShadow(
            color: act.isRunning
                ? const Color(0xFF10B981).withValues(alpha: 0.1)
                : const Color(0xFF0F172A).withValues(alpha: 0.03),
            blurRadius: 8,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Row(
        children: [
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              color: act.isRunning ? const Color(0xFFD1FAE5) : visual.bg,
              borderRadius: BorderRadius.circular(11),
              border: Border.all(
                color: act.isRunning
                    ? const Color(0xFF6EE7B7)
                    : visual.color.withValues(alpha: 0.22),
              ),
            ),
            child: Icon(
              visual.icon,
              color: act.isRunning ? const Color(0xFF047857) : visual.color,
              size: 20,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  act.name,
                  style: const TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 13,
                    color: Color(0xFF0F172A),
                    height: 1.2,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                if (place != null || act.nodeCode.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Text(
                      place != null && act.nodeCode.isNotEmpty
                          ? '$place · Node ${act.nodeCode}'
                          : (place ?? 'Thuộc Node: ${act.nodeCode}'),
                      style: const TextStyle(
                        fontSize: 11,
                        color: Color(0xFF64748B),
                        height: 1.2,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Row(
                    children: [
                      Container(
                        width: 6,
                        height: 6,
                        decoration: BoxDecoration(
                          color: attention
                              ? const Color(0xFFD97706)
                              : (act.isRunning
                                    ? const Color(0xFF10B981)
                                    : const Color(0xFF94A3B8)),
                          shape: BoxShape.circle,
                        ),
                      ),
                      const SizedBox(width: 5),
                      Expanded(
                        child: Text(
                          notReady ?? _actuatorStatusText(act, problem),
                          style: TextStyle(
                            fontSize: 11,
                            color: act.emergencyLocked
                                ? const Color(0xFFB91C1C)
                                : (attention && !act.awaitingAck
                                      ? const Color(0xFFD97706)
                                      : (act.isRunning
                                            ? const Color(0xFF047857)
                                            : const Color(0xFF64748B))),
                            fontWeight: act.isRunning || act.emergencyLocked
                                ? FontWeight.w700
                                : FontWeight.w500,
                            height: 1.2,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ),
                ),
                if (act.hasActiveAutomationHold && !act.emergencyLocked)
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Wrap(
                      spacing: 8,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          'Tạm giữ tự động đến ${_formatLocalHm(act.automationHoldUntilUtc!)}',
                          style: const TextStyle(
                            fontSize: 11,
                            color: Color(0xFFB45309),
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        if (provider.canControlZone(act.zoneId) &&
                            act.pendingAction?.toLowerCase() != 'turnoff')
                          InkWell(
                            borderRadius: BorderRadius.circular(6),
                            onTap: () async {
                              final messenger = ScaffoldMessenger.of(context);
                              final err = await provider.resumeAutomation(
                                act.zoneId,
                                act.actuatorId,
                              );
                              if (!context.mounted) return;
                              messenger.showSnackBar(
                                SnackBar(
                                  content: Text(
                                    err ??
                                        'Đã khôi phục tự động hóa cho ${act.name}.',
                                  ),
                                  backgroundColor: err == null
                                      ? const Color(0xFF047857)
                                      : const Color(0xFFDC2626),
                                ),
                              );
                            },
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 3,
                              ),
                              decoration: BoxDecoration(
                                color: const Color(0xFFECFDF5),
                                borderRadius: BorderRadius.circular(6),
                                border: Border.all(
                                  color: const Color(0xFF6EE7B7),
                                ),
                              ),
                              child: const Text(
                                'Quay lại tự động',
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w700,
                                  color: Color(0xFF047857),
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          // Không có quyền / đang chờ tắt / đang khóa E-Stop khi OFF: vô hiệu hóa công tắc để tránh 409.
          Switch.adaptive(
            materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
            value: act.isRunning,
            activeThumbColor: const Color(0xFF0B5E56),
            onChanged:
                provider.canControlZone(act.zoneId) &&
                    notReady == null &&
                    act.pendingAction?.toLowerCase() != 'turnoff' &&
                    !(act.emergencyLocked && !act.mayBeRunning)
                ? (_) {
                    HapticFeedback.mediumImpact();
                    toggleActuatorWithFeedback(
                      context,
                      provider,
                      act.actuatorId,
                    );
                  }
                : null,
          ),
        ],
      ),
    );
  }

  String _actuatorStatusText(ActuatorModel act, String? problem) {
    final pending = act.pendingAction?.toLowerCase();
    if (act.emergencyLocked) {
      final stopStatus = act.emergencyStopStatus?.toLowerCase() ?? '';
      if (stopStatus == 'sent' ||
          stopStatus == 'pending' ||
          pending == 'turnoff') {
        return 'Khóa dừng khẩn cấp — đang chờ xác nhận dừng';
      }
      if (stopStatus == 'acknowledged' || stopStatus == 'cancelled') {
        return 'Khóa dừng khẩn cấp — đã xác nhận dừng';
      }
      return 'Đang khóa dừng khẩn cấp';
    }
    if (pending == 'turnon') return 'Đã gửi lệnh — chờ xác nhận bật';
    if (pending == 'turnoff') return 'Đã gửi lệnh — chờ xác nhận tắt';
    if (act.awaitingAck) return 'Đã gửi lệnh — chờ gateway xác nhận';
    if (act.statusUnverified) return 'Chưa xác minh được — có thể đang bật';
    if (problem != null) return 'Lệnh chưa được xác nhận — kiểm tra thiết bị';
    if (act.isRunning) {
      final sourceLabel = switch (act.activeSource?.toLowerCase()) {
        'manual' => 'Thủ công',
        'schedule' => 'Theo lịch',
        'autorule' => 'Tự động',
        'airecommendation' => 'AI',
        _ => null,
      };
      final suffix = sourceLabel == null ? '' : ' ($sourceLabel)';
      return 'Đang bật$suffix — còn ${act.remainingMinutes} phút';
    }
    return 'Đang tắt';
  }

  String _formatLocalHm(DateTime utc) {
    final local = utc.toLocal();
    final hh = local.hour.toString().padLeft(2, '0');
    final mm = local.minute.toString().padLeft(2, '0');
    return '$hh:$mm';
  }

  Widget _buildEmergencyLockBanner(
    BuildContext context,
    FarmProvider provider,
    List<ActuatorModel> actuators,
  ) {
    final locked = actuators.where((a) => a.emergencyLocked).toList();
    final confirmed = locked
        .where(
          (a) => const {
            'cancelled',
            'acknowledged',
          }.contains(a.emergencyStopStatus?.toLowerCase()),
        )
        .length;
    final isOwner = provider.currentRole == 'OWNER';
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xFFFEF2F2),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFFFECACA)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(
                Icons.lock_outline_rounded,
                color: Color(0xFFDC2626),
                size: 18,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Đang khóa dừng khẩn cấp · Đã xác nhận dừng $confirmed/${locked.length} thiết bị',
                  style: const TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    color: Color(0xFF991B1B),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            isOwner
                ? 'Tất cả lệnh bật, lịch tưới và quy tắc tự động đang tạm khóa cho đến khi bạn cho phép vận hành lại.'
                : 'Tất cả thiết bị và tự động hóa đang tạm khóa. Liên hệ Chủ trang trại để mở khóa vận hành.',
            style: const TextStyle(
              fontSize: 11.5,
              color: Color(0xFF7F1D1D),
              height: 1.35,
            ),
          ),
          if (isOwner) ...[
            const SizedBox(height: 10),
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                style: FilledButton.styleFrom(
                  backgroundColor: const Color(0xFF047857),
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
                icon: const Icon(Icons.lock_open_rounded, size: 17),
                label: const Text(
                  'Cho phép vận hành lại',
                  style: TextStyle(fontWeight: FontWeight.w700),
                ),
                onPressed: () async {
                  final messenger = ScaffoldMessenger.of(context);
                  try {
                    await provider.resumeOperations(zoneId: widget.zone.zoneId);
                    if (!context.mounted) return;
                    messenger.showSnackBar(
                      const SnackBar(
                        content: Text('Đã mở khóa vận hành lại cho khu vực.'),
                        backgroundColor: Color(0xFF047857),
                      ),
                    );
                  } catch (e) {
                    if (!context.mounted) return;
                    messenger.showSnackBar(
                      SnackBar(
                        content: Text(userFacingError(e)),
                        backgroundColor: const Color(0xFFDC2626),
                      ),
                    );
                  }
                },
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _toolButton(IconData icon, String label, VoidCallback onTap) {
    return OutlinedButton.icon(
      onPressed: onTap,
      style: OutlinedButton.styleFrom(
        backgroundColor: const Color(0xFFECFDF5),
        foregroundColor: const Color(0xFF0B5E56),
        side: const BorderSide(color: Color(0xFFA7F3D0)),
        minimumSize: const Size(0, 40),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
      icon: Icon(icon, size: 17, color: const Color(0xFF047857)),
      label: Text(
        label,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(
          fontSize: 11.5,
          fontWeight: FontWeight.w700,
          color: Color(0xFF0B5E56),
        ),
      ),
    );
  }

  // ─── Tab 5: Hợp đồng & Hỗ trợ kỹ thuật (Owner/Technician) ───
  Widget _buildContractsSupportTab(ZoneModel zone, FarmProvider provider) {
    final isOwner = provider.canManageFarmStructure;
    final contracts = ZoneContractsSection(
      key: ValueKey('contracts_${zone.zoneId}'),
      zone: zone,
      canManage: isOwner,
      showSupportAction: false,
      onSupportRequestCreated: _refreshZoneSupport,
    );
    final support = ZoneSupportSection(
      key: ValueKey('support_${zone.zoneId}'),
      zone: zone,
      canCreate: isOwner,
      refreshVersion: _supportRefreshVersion,
    );
    final depreciation = isOwner
        ? ZoneDepreciationSection(
            key: ValueKey('depreciation_${zone.zoneId}'),
            zone: zone,
            onSupportRequestCreated: _refreshZoneSupport,
          )
        : null;

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1120),
          child: LayoutBuilder(
            builder: (context, constraints) {
              if (constraints.maxWidth < 780) {
                return Column(children: [contracts, support, ?depreciation]);
              }
              return Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(child: Column(children: [contracts, ?depreciation])),
                  const SizedBox(width: 16),
                  Expanded(child: support),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}
