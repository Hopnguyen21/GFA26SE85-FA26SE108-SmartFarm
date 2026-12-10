import '../../core/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../core/models/models.dart';
import '../../core/providers/farm_provider.dart';
import '../../core/services/api_service.dart';
import '../../core/utils/haptics.dart';
import 'zone_access_logic.dart';
import '../../core/utils/user_error.dart';

/// Quản lý nhân công theo Farm: mời Farmer đã có tài khoản, theo dõi lời mời, cấp quyền Zone.
/// Mọi dữ liệu đi qua API; ứng dụng không tự tạo tài khoản hay mật khẩu nhân công.
class WorkforceScreen extends StatefulWidget {
  final String? initialFarmId;

  /// true = nhúng trong màn khác (tab Công việc): không vẽ AppBar riêng.
  final bool embedded;
  const WorkforceScreen({super.key, this.initialFarmId, this.embedded = false});

  @override
  State<WorkforceScreen> createState() => _WorkforceScreenState();
}

class _WorkforceScreenState extends State<WorkforceScreen> {
  List<Map<String, dynamic>> _invitations = [];

  /// Trang trại mà danh sách lời mời đang hiển thị thuộc về.
  String _invitationsFarmId = '';
  bool _busy = false;
  String? _error;
  final Set<String> _expandedWorkers = {};

  String _message(Object e) => userFacingError(e);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      if (widget.initialFarmId != null && widget.initialFarmId!.isNotEmpty) {
        final provider = context.read<FarmProvider>();
        if (provider.selectedFarmId != widget.initialFarmId) {
          provider.selectFarm(widget.initialFarmId!);
          await provider.fetchFromApi();
        }
      }
      if (mounted) _loadInvitations();
    });
  }

  Future<void> _loadInvitations() async {
    if (!mounted) return;
    final farmId = context.read<FarmProvider>().selectedFarmId;
    if (farmId.isEmpty) return;
    if (farmId != _invitationsFarmId) {
      // Đổi trang trại: không để lời mời của trang trại cũ hiện dưới tên trang trại mới.
      setState(() {
        _invitationsFarmId = farmId;
        _invitations = [];
        _error = null;
      });
    }
    bool stale() =>
        !mounted || context.read<FarmProvider>().selectedFarmId != farmId;
    try {
      final items = await AccountApi.getFarmInvitations(farmId);
      if (!stale()) {
        setState(() {
          _invitations = items;
          _error = null;
        });
      }
    } catch (e) {
      if (!stale()) setState(() => _error = _message(e));
    }
  }

  Future<void> _run(Future<void> Function() action, String success) async {
    if (!mounted) return;
    setState(() => _busy = true);
    try {
      await action();
      if (mounted)
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(success)));
    } catch (e) {
      if (mounted) setState(() => _error = _message(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _invitationStatusBadge(String status) {
    final (label, bg, fg) = switch (status) {
      'Pending' => (
        'Chờ xác nhận',
        const Color(0xFFFEF3C7),
        const Color(0xFFB45309),
      ),
      'Accepted' => (
        'Đã nhận việc',
        const Color(0xFFD1FAE5),
        const Color(0xFF047857),
      ),
      'Cancelled' => (
        'Đã hủy',
        const Color(0xFFF1F5F9),
        const Color(0xFF64748B),
      ),
      'Declined' => (
        'Đã từ chối',
        const Color(0xFFFFE4E6),
        const Color(0xFFBE123C),
      ),
      'Expired' => (
        'Hết hạn',
        const Color(0xFFFFE4E6),
        const Color(0xFFBE123C),
      ),
      _ => (
        status.isEmpty ? 'Không rõ' : status,
        const Color(0xFFF1F5F9),
        const Color(0xFF475569),
      ),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2.5),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 10.5,
          fontWeight: FontWeight.bold,
          color: fg,
        ),
      ),
    );
  }

  Future<void> _invite(String farmId) async {
    AppHaptics.light();
    final ctrl = TextEditingController();
    final email = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Text(
          'Mời Nông dân vào trang trại',
          style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
        ),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          keyboardType: TextInputType.emailAddress,
          decoration: const InputDecoration(
            labelText: 'Email tài khoản Nông dân',
            hintText: 'nongdan@example.com',
            border: OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            style: TextButton.styleFrom(
              foregroundColor: const Color(0xFF64748B),
            ),
            child: const Text('Hủy'),
          ),
          ElevatedButton(
            onPressed: () {
              AppHaptics.light();
              Navigator.pop(ctx, ctrl.text.trim());
            },
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF047857),
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(8),
              ),
            ),
            child: const Text('Gửi lời mời'),
          ),
        ],
      ),
    );
    Future.delayed(const Duration(milliseconds: 500), ctrl.dispose);
    if (!mounted || email == null || email.isEmpty) return;
    await _run(() async {
      await AccountApi.inviteFarmer(farmId, email);
      await _loadInvitations();
    }, 'Đã gửi lời mời tới $email.');
  }

  Future<void> _editZones(FarmerModel farmer, List<ZoneModel> zones) async {
    final draft = <String, bool?>{
      for (final z in zones)
        z.zoneId: farmer.zoneAccess
            .where((a) => a.zoneId.toLowerCase() == z.zoneId.toLowerCase())
            .map((a) => a.canControl)
            .firstOrNull,
    };
    final saved = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => SafeArea(
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.of(ctx).size.height * 0.82,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Center(
                  child: Container(
                    width: 36,
                    height: 4,
                    margin: const EdgeInsets.only(top: 10, bottom: 10),
                    decoration: BoxDecoration(
                      color: const Color(0xFFCBD5E1),
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Quyền Zone của ${farmer.name}',
                        style: const TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 16,
                          color: Color(0xFF0F172A),
                        ),
                      ),
                      if (farmer.email.isNotEmpty) ...[
                        const SizedBox(height: 2),
                        Text(
                          farmer.email,
                          style: const TextStyle(
                            fontSize: 12,
                            color: Color(0xFF64748B),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                const Divider(height: 1, color: Color(0xFFE2E8F0)),
                Flexible(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (zones.isEmpty)
                          const Padding(
                            padding: EdgeInsets.symmetric(vertical: 12),
                            child: Text('Trang trại này chưa có Zone.'),
                          ),
                        for (final z in zones) ...[
                          CheckboxListTile(
                            contentPadding: EdgeInsets.zero,
                            activeColor: const Color(0xFF0B5E56),
                            title: Text(
                              z.name,
                              style: const TextStyle(
                                fontSize: 13.5,
                                fontWeight: FontWeight.w600,
                                color: Color(0xFF0F172A),
                              ),
                            ),
                            subtitle: const Text(
                              'Xem dữ liệu & nhận việc',
                              style: TextStyle(
                                fontSize: 11.5,
                                color: Color(0xFF64748B),
                              ),
                            ),
                            value: draft[z.zoneId] != null,
                            onChanged: (v) => setLocal(
                              () => draft[z.zoneId] = v == true ? false : null,
                            ),
                          ),
                          if (draft[z.zoneId] != null)
                            SwitchListTile(
                              contentPadding: const EdgeInsets.only(left: 24),
                              activeThumbColor: const Color(0xFF0B5E56),
                              title: const Text(
                                'Điều khiển thiết bị',
                                style: TextStyle(
                                  fontSize: 12.5,
                                  color: Color(0xFF334155),
                                ),
                              ),
                              value: draft[z.zoneId] == true,
                              onChanged: (v) =>
                                  setLocal(() => draft[z.zoneId] = v),
                            ),
                        ],
                      ],
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                  child: SizedBox(
                    width: double.infinity,
                    height: 46,
                    child: ElevatedButton(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF0B5E56),
                        foregroundColor: Colors.white,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      onPressed: () => Navigator.pop(ctx, true),
                      child: const Text(
                        'Lưu quyền',
                        style: TextStyle(fontWeight: FontWeight.bold),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    if (saved != true || !mounted) return;
    final provider = context.read<FarmProvider>();
    await _run(() async {
      await AccountApi.updateFarmerZoneAccess(
        farmer.farmerId,
        mergeZoneAccessPayload(
          existing: [
            for (final a in farmer.zoneAccess)
              (zoneId: a.zoneId, canControl: a.canControl),
          ],
          editableZoneIds: {for (final z in zones) z.zoneId},
          draft: draft,
        ),
      );
      await provider.fetchFromApi();
    }, 'Đã cập nhật quyền Zone cho ${farmer.name}.');
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<FarmProvider>();
    if (provider.currentRole != 'OWNER') {
      return Scaffold(
        backgroundColor: AppColors.farmCanvas,
        appBar: widget.embedded
            ? null
            : AppBar(
                title: const Text(
                  'Quản lý Nhân công',
                  style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
                ),
              ),
        body: const Center(
          child: Text('Chỉ chủ trang trại được quản lý nhân công.'),
        ),
      );
    }
    final farmId = provider.selectedFarmId;
    if (farmId.isNotEmpty && farmId != _invitationsFarmId) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && context.read<FarmProvider>().selectedFarmId == farmId) {
          _loadInvitations();
        }
      });
    }
    final zones = provider.allZones.where((z) => z.farmId == farmId).toList();
    final members = provider.allFarmers
        .where((f) => f.farmId == farmId)
        .toList();

    return Scaffold(
      backgroundColor: AppColors.farmCanvas,
      appBar: widget.embedded
          ? null
          : AppBar(
              title: const Text(
                'Quản lý Nhân công',
                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
              ),
            ),
      floatingActionButton: provider.farms.isEmpty
          ? null
          : FloatingActionButton.extended(
              onPressed: _busy ? null : () => _invite(farmId),
              icon: const Icon(Icons.person_add_alt_1),
              label: const Text('Thêm nhân công'),
            ),
      body: RefreshIndicator(
        onRefresh: () async {
          await provider.fetchFromApi();
          await _loadInvitations();
        },
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 108),
          children: [
            if (provider.farms.isEmpty)
              const Text('Chưa có trang trại nào.')
            else
              DropdownButtonFormField<String>(
                key: ValueKey('workforce-farm-$farmId'),
                initialValue: provider.farms.any((f) => f.farmId == farmId)
                    ? farmId
                    : null,
                isExpanded: true,
                style: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  color: Color(0xFF0F172A),
                ),
                decoration: InputDecoration(
                  labelText: 'Nông trại',
                  labelStyle: const TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: Color(0xFF475569),
                  ),
                  filled: true,
                  fillColor: Colors.white,
                  prefixIcon: const Icon(
                    Icons.agriculture_outlined,
                    size: 20,
                    color: Color(0xFF0B5E56),
                  ),
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 12,
                  ),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                    borderSide: const BorderSide(color: Color(0xFFCBD5E1)),
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                    borderSide: const BorderSide(color: Color(0xFFCBD5E1)),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                    borderSide: const BorderSide(
                      color: Color(0xFF0B5E56),
                      width: 1.5,
                    ),
                  ),
                ),
                items: [
                  for (final f in provider.farms)
                    DropdownMenuItem(
                      value: f.farmId,
                      child: Text(f.name, overflow: TextOverflow.ellipsis),
                    ),
                ],
                onChanged: (v) async {
                  if (v == null) return;
                  provider.selectFarm(v);
                  await provider.fetchFromApi();
                  await _loadInvitations();
                },
              ),
            if (_error != null) ...[
              const SizedBox(height: 10),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 8,
                ),
                decoration: BoxDecoration(
                  color: const Color(0xFFFEF2F2),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: const Color(0xFFFECACA)),
                ),
                child: Text(
                  _error!,
                  style: const TextStyle(
                    color: Color(0xFFB91C1C),
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
            ],
            const SizedBox(height: 18),
            _sectionHeader(
              icon: Icons.groups_2_outlined,
              title: 'Nhân công',
              badgeText: '${members.length}',
            ),
            const SizedBox(height: 10),
            if (members.isEmpty)
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: const Color(0xFFE2E8F0)),
                ),
                child: const Text(
                  'Trang trại này chưa có nhân công. Mời Nông dân bằng email; họ xuất hiện ở đây sau khi chấp nhận.',
                  style: TextStyle(fontSize: 12.5, color: Color(0xFF64748B)),
                ),
              ),
            for (final m in members) _buildWorkerCard(m, zones),
            const SizedBox(height: 18),
            _sectionHeader(
              icon: Icons.mail_outline,
              title: 'Lời mời',
              badgeText:
                  '${_invitations.where((i) => i['status'] == 'Pending').length} đang chờ',
              highlightBadge: _invitations.any((i) => i['status'] == 'Pending'),
            ),
            const SizedBox(height: 10),
            if (_invitations.isEmpty)
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: const Color(0xFFE2E8F0)),
                ),
                child: const Text(
                  'Chưa có lời mời nào cho trang trại này.',
                  style: TextStyle(fontSize: 12.5, color: Color(0xFF64748B)),
                ),
              ),
            for (final inv in _invitations) _buildInvitationCard(inv),
          ],
        ),
      ),
    );
  }

  Widget _sectionHeader({
    required IconData icon,
    required String title,
    required String badgeText,
    bool highlightBadge = false,
  }) {
    return Row(
      children: [
        Icon(icon, size: 17, color: const Color(0xFF0B5E56)),
        const SizedBox(width: 6),
        Flexible(
          child: Text(
            title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w700,
              color: Color(0xFF0F172A),
            ),
          ),
        ),
        const SizedBox(width: 8),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2.5),
          decoration: BoxDecoration(
            color: highlightBadge
                ? const Color(0xFFFEF3C7)
                : const Color(0xFFE2E8F0),
            borderRadius: BorderRadius.circular(999),
          ),
          child: Text(
            badgeText,
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              color: highlightBadge
                  ? const Color(0xFFB45309)
                  : const Color(0xFF475569),
            ),
          ),
        ),
      ],
    );
  }

  String _initials(String name) {
    final parts = name
        .trim()
        .split(RegExp(r'\s+'))
        .where((p) => p.isNotEmpty)
        .toList();
    if (parts.isEmpty) return '?';
    if (parts.length == 1) return parts.first.substring(0, 1).toUpperCase();
    return (parts.first.substring(0, 1) + parts.last.substring(0, 1))
        .toUpperCase();
  }

  List<({String name, bool canControl})> _resolvedZones(
    FarmerModel m,
    List<ZoneModel> zones,
  ) {
    final seen = <String>{};
    final result = <({String name, bool canControl})>[];
    for (final a in m.zoneAccess) {
      final key = a.zoneId.toLowerCase();
      if (!seen.add(key)) continue;
      for (final z in zones) {
        if (z.zoneId.toLowerCase() == key) {
          result.add((name: z.name, canControl: a.canControl));
          break;
        }
      }
    }
    return result;
  }

  Widget _buildWorkerCard(FarmerModel m, List<ZoneModel> zones) {
    final assigned = _resolvedZones(m, zones);
    final controlCount = assigned.where((z) => z.canControl).length;
    final isExpanded = _expandedWorkers.contains(m.farmerId);
    const maxPreview = 3;
    final hiddenCount = assigned.length > maxPreview
        ? assigned.length - maxPreview
        : 0;
    final visibleZones = isExpanded || hiddenCount == 0
        ? assigned
        : assigned.take(maxPreview).toList();

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFE2E8F0)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.03),
            blurRadius: 8,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Tier 1: Identity + Quyền Zone button
          Row(
            children: [
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  color: const Color(0xFFECFDF5),
                  shape: BoxShape.circle,
                  border: Border.all(color: const Color(0xFFA7F3D0)),
                ),
                alignment: Alignment.center,
                child: Text(
                  _initials(m.name),
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w800,
                    color: Color(0xFF047857),
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      m.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 14.5,
                        color: Color(0xFF0F172A),
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      m.email,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 12,
                        color: Color(0xFF64748B),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  backgroundColor: const Color(0xFFECFDF5),
                  foregroundColor: const Color(0xFF047857),
                  side: const BorderSide(color: Color(0xFFA7F3D0)),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 6,
                  ),
                  minimumSize: const Size(0, 36),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
                onPressed: _busy ? null : () => _editZones(m, zones),
                icon: const Icon(Icons.tune, size: 15),
                label: const Text(
                  'Quyền Zone',
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                ),
              ),
            ],
          ),
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 10),
            child: Divider(height: 1, color: Color(0xFFF1F5F9)),
          ),
          // Tier 2: Full-width assigned zones chips
          if (assigned.isEmpty)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              decoration: BoxDecoration(
                color: const Color(0xFFFFFBEB),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: const Color(0xFFFDE68A)),
              ),
              child: const Row(
                children: [
                  Icon(Icons.info_outline, size: 15, color: Color(0xFFB45309)),
                  SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      'Chưa có quyền Zone nào, chưa thể được giao việc.',
                      style: TextStyle(
                        fontSize: 12,
                        color: Color(0xFF92400E),
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                ],
              ),
            )
          else ...[
            Row(
              children: [
                Text(
                  'Phụ trách ${assigned.length} khu vực',
                  style: const TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                    color: Color(0xFF475569),
                  ),
                ),
                if (controlCount > 0) ...[
                  const SizedBox(width: 6),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 1.5,
                    ),
                    decoration: BoxDecoration(
                      color: const Color(0xFFECFDF5),
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Text(
                      '$controlCount điều khiển',
                      style: const TextStyle(
                        fontSize: 10.5,
                        fontWeight: FontWeight.w700,
                        color: Color(0xFF047857),
                      ),
                    ),
                  ),
                ],
                const Spacer(),
                if (hiddenCount > 0)
                  InkWell(
                    borderRadius: BorderRadius.circular(6),
                    onTap: () => setState(() {
                      if (isExpanded) {
                        _expandedWorkers.remove(m.farmerId);
                      } else {
                        _expandedWorkers.add(m.farmerId);
                      }
                    }),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 4,
                        vertical: 2,
                      ),
                      child: Text(
                        isExpanded ? 'Thu gọn' : 'Xem tất cả',
                        style: const TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                          color: Color(0xFF0B5E56),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final z in visibleZones)
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: const Color(0xFFF8FAFC),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: const Color(0xFFE2E8F0)),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          width: 6,
                          height: 6,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: z.canControl
                                ? const Color(0xFF10B981)
                                : const Color(0xFF94A3B8),
                          ),
                        ),
                        const SizedBox(width: 5),
                        Flexible(
                          child: Text(
                            z.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w500,
                              color: Color(0xFF334155),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                if (!isExpanded && hiddenCount > 0)
                  InkWell(
                    borderRadius: BorderRadius.circular(8),
                    onTap: () =>
                        setState(() => _expandedWorkers.add(m.farmerId)),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0xFFECFDF5),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: const Color(0xFFA7F3D0)),
                      ),
                      child: Text(
                        '+$hiddenCount khu vực',
                        style: const TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                          color: Color(0xFF047857),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildInvitationCard(Map<String, dynamic> inv) {
    final status = inv['status']?.toString() ?? '';
    final (icon, iconBg, iconFg) = switch (status) {
      'Pending' => (
        Icons.mark_email_unread_outlined,
        const Color(0xFFFEF3C7),
        const Color(0xFFD97706),
      ),
      'Accepted' => (
        Icons.check_circle_outline,
        const Color(0xFFECFDF5),
        const Color(0xFF047857),
      ),
      'Declined' || 'Expired' => (
        Icons.error_outline,
        const Color(0xFFFFF1F2),
        const Color(0xFFBE123C),
      ),
      _ => (
        Icons.mail_outline,
        const Color(0xFFF1F5F9),
        const Color(0xFF64748B),
      ),
    };

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFFE2E8F0)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.02),
            blurRadius: 6,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Row(
        children: [
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(color: iconBg, shape: BoxShape.circle),
            child: Icon(icon, color: iconFg, size: 20),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  inv['email']?.toString() ?? '',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 13.5,
                    color: Color(0xFF0F172A),
                  ),
                ),
                const SizedBox(height: 5),
                _invitationStatusBadge(status),
              ],
            ),
          ),
          if (status == 'Pending') ...[
            const SizedBox(width: 4),
            IconButton(
              tooltip: 'Gửi lại',
              icon: const Icon(
                Icons.refresh,
                size: 20,
                color: Color(0xFF047857),
              ),
              onPressed: _busy
                  ? null
                  : () => _run(() async {
                      await AccountApi.invitationAction(
                        inv['id'].toString(),
                        'resend',
                      );
                      await _loadInvitations();
                    }, 'Đã gửi lại lời mời.'),
            ),
            IconButton(
              tooltip: 'Hủy',
              icon: const Icon(Icons.close, size: 20, color: Color(0xFFDC2626)),
              onPressed: _busy
                  ? null
                  : () => _run(() async {
                      await AccountApi.invitationAction(
                        inv['id'].toString(),
                        'cancel',
                      );
                      await _loadInvitations();
                    }, 'Đã hủy lời mời.'),
            ),
          ],
        ],
      ),
    );
  }
}
