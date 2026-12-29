import 'dart:async';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../core/providers/farm_provider.dart';
import '../../core/models/models.dart' show BusinessParameters, ZoneModel;
import '../../core/models/iot_deployment.dart' show deploymentStatusLabels;
import '../devices/widgets/deployment_progress_bar.dart'
    show deploymentStatusColor;
import 'quotation_editor.dart' show formatMoney;
import '../../core/services/api_service.dart';
import '../../core/services/app_role.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/state_views.dart';
import '../../core/widgets/page_bar.dart';
import '../../core/utils/paging.dart';
import '../devices/deployment_screens.dart' show DeploymentRequestDetailScreen;
import '../devices/widgets/install_progress_card.dart';
import 'acceptance_report.dart';
import 'acceptance_report_flow.dart';
import 'node_placement_logic.dart';
import 'node_placement_screen.dart';
import 'placed_nodes_screen.dart';
import 'install_flow_stepper.dart';
import 'support_requests_screen.dart' show QuotationPanel;
import 'service_board_logic.dart';
import '../../core/utils/user_error.dart';
import '../../core/utils/description_photos.dart';
import '../../core/widgets/photo_strip.dart';
import '../zones/widgets/zone_replacement_history_section.dart';

const Map<String, String> serviceStatusLabels = {
  'Open': 'Mới tạo',
  'Assigned': 'Đã giao',
  'InProgress': 'Đang xử lý',
  'Diagnosed': 'Đã chẩn đoán',
  'WorkCompleted': 'Đã sửa xong',
  'Verified': 'Đã kiểm tra kết nối',
  'Resolved': 'Đã giải quyết',
  'Closed': 'Đã đóng',
  'Cancelled': 'Đã hủy',
};
const _statusByIndex = [
  'Open',
  'Assigned',
  'InProgress',
  'Diagnosed',
  'WorkCompleted',
  'Verified',
  'Resolved',
  'Closed',
  'Cancelled',
];
const _resolutionByIndex = ['Maintenance', 'Repair', 'Replacement'];

/// Màu nhãn trạng thái yêu cầu bảo trì: việc chờ nhận (vàng), đang làm (xanh dương), đã xong việc (xanh lá), đã đóng (xám).
Color serviceStatusColor(String status) => switch (status) {
  'Open' || 'Assigned' => AppColors.warning,
  'InProgress' || 'Diagnosed' => AppColors.info,
  'WorkCompleted' || 'Verified' => AppColors.primaryDark,
  _ => AppColors.textMuted,
};
const Map<String, String> resolutionLabels = {
  'Maintenance': 'Bảo trì',
  'Repair': 'Sửa chữa',
  'Replacement': 'Thay thế thiết bị',
};

const Map<String, String> _failureCodeLabels = {
  'SENSOR_OFFLINE': 'Cảm biến mất kết nối',
  'SENSOR_INACCURATE': 'Cảm biến đo sai',
  'ACTUATOR_FAULT': 'Thiết bị chấp hành lỗi',
  'GATEWAY_OFFLINE': 'Bộ trung tâm mất kết nối',
  'POWER_ISSUE': 'Sự cố nguồn điện',
  'REPLACEMENT': 'Bảo trì thiết bị',
  'MAINTENANCE': 'Bảo trì định kỳ',
  'MAINTENANCE_PREVENTIVE': 'Bảo trì định kỳ',
  'OTHER': 'Sự cố khác',
};

/// Backend có thể trả enum dạng chuỗi hoặc số; chuẩn hoá về tên.
String enumName(dynamic v, List<String> byIndex) {
  if (v is int && v >= 0 && v < byIndex.length) return byIndex[v];
  return '${v ?? ''}';
}

String serviceStatusOf(Map<String, dynamic> r) =>
    enumName(r['status'], _statusByIndex);
String resolutionOf(Map<String, dynamic> r) =>
    enumName(r['resolutionAction'], _resolutionByIndex);

/// Danh sách yêu cầu dịch vụ được giao cho Kỹ thuật viên: lắp đặt mới và bảo trì/sửa chữa (backend lọc theo người dùng).
/// Có ô tóm tắt, lọc, tìm kiếm, sắp theo mức khẩn; với yêu cầu lắp đặt còn hiện giai đoạn báo giá/hợp đồng và số node đã chấm.
class TechnicianMaintenanceScreen extends StatefulWidget {
  /// [embedded]: chỉ vẽ nội dung (không Scaffold/AppBar) để đặt trong tab của màn Dịch vụ.
  final bool embedded;
  const TechnicianMaintenanceScreen({super.key, this.embedded = false});

  @override
  State<TechnicianMaintenanceScreen> createState() =>
      _TechnicianMaintenanceScreenState();
}

class _TechnicianMaintenanceScreenState
    extends State<TechnicianMaintenanceScreen> {
  List<Map<String, dynamic>> _items = [];
  bool _loading = true;
  String? _error;
  ServiceFilter? _filter;
  final _search = TextEditingController();
  String _query = '';
  int _page = 0; // trang hiện tại của danh sách công việc (10 yêu cầu/trang)
  // Tải thêm cho yêu cầu lắp đặt chưa đóng. Chỉ hiện khi đã tải được: không điền số giả khi thiếu dữ liệu.
  final Map<String, int> _nodesByZone = {};
  final Map<String, String?> _quoteStatusById = {};
  final Map<String, double> _quoteTotalById = {};
  // Nhãn tỷ lệ cọc/còn lại của CHÍNH hợp đồng đó (đã chốt khi cọc), không theo cấu hình hiện hành.
  final Map<String, String> _quoteDepById = {};
  final Map<String, String> _quoteRemById = {};
  final Map<String, String> _depStatusById =
      {}; // chỉ khi liên kết đúng Farm/Zone

  bool get _isTech =>
      parseAppRole(ApiService.userRole) == AppRole.platformTechnician;

  @override
  void initState() {
    super.initState();
    if (_isTech) _load();
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      unawaited(
        BusinessParametersStore.refresh().then((_) {
          if (mounted) setState(() {});
        }),
      );
      final list = await SupportApi.getServiceRequests();
      if (mounted) setState(() => _items = list);
      unawaited(_loadExtras(list));
    } catch (e) {
      if (mounted) setState(() => _error = friendlyError(e));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  /// Số node đã chấm theo Zone và trạng thái báo giá cho các yêu cầu lắp đặt chưa đóng. Lỗi từng mục bị bỏ qua (mục đó không hiện).
  Future<void> _loadExtras(List<Map<String, dynamic>> items) async {
    final installs = [
      for (final r in items)
        if (serviceKindOf(r) == ServiceKind.installation &&
            !isClosedStatus(serviceStatusOf(r)))
          r,
    ];
    final zoneIds = {
      for (final r in installs)
        if ('${r['zoneId'] ?? ''}'.isNotEmpty) '${r['zoneId']}',
    };
    Future<void> nodes(String zoneId) async {
      try {
        final locs = await FarmApi.getDeviceMapLocations(zoneId);
        _nodesByZone[zoneId] = locs.length;
      } catch (_) {
        _nodesByZone.remove(zoneId);
      }
    }

    Future<void> quote(Map<String, dynamic> r) async {
      final id = '${r['id']}';
      try {
        final q = await SupportApi.getQuotation(id);
        _quoteTotalById.remove(id);
        _quoteDepById.remove(id);
        _quoteRemById.remove(id);
        _quoteStatusById[id] = effectiveQuotationStatus(q?.status, r);
        if (q != null) {
          _quoteTotalById[id] = q.totalAmount;
          _quoteDepById[id] = q.depositLabel;
          _quoteRemById[id] = q.remainingLabel;
        }
      } catch (_) {
        // Đọc báo giá lỗi: nếu phiếu có cờ đã cọc/nghiệm thu thì vẫn biết, ngược lại để trống (không đoán).
        _quoteStatusById.remove(id);
        _quoteTotalById.remove(id);
        _quoteDepById.remove(id);
        _quoteRemById.remove(id);
        final f = effectiveQuotationStatus(null, r);
        if (f != null) _quoteStatusById[id] = f;
      }
    }

    // Trạng thái triển khai gắn kèm, chỉ nhận khi cùng Farm/Zone với phiếu (giống cảnh báo liên kết sai trên web).
    Future<void> deployment(Map<String, dynamic> r) async {
      _depStatusById.remove('${r['id']}');
      final depId = '${r['deploymentRequestId'] ?? ''}';
      if (depId.isEmpty || depId.startsWith('00000000-')) return;
      try {
        final d = await DeploymentApi.getDeploymentRequest(
          depId,
          technician: true,
        );
        if (d.farmId == '${r['farmId'] ?? ''}' &&
            d.zoneId == '${r['zoneId'] ?? ''}') {
          _depStatusById['${r['id']}'] = d.status;
        }
      } catch (_) {}
    }

    await Future.wait([
      for (final z in zoneIds) nodes(z),
      for (final r in installs)
        if ('${r['id'] ?? ''}'.isNotEmpty) quote(r),
      for (final r in installs)
        if ('${r['id'] ?? ''}'.isNotEmpty) deployment(r),
    ]);
    if (mounted) setState(() {});
  }

  FarmProvider? _providerOrNull() {
    try {
      return Provider.of<FarmProvider>(context, listen: false);
    } catch (_) {
      return null;
    }
  }

  /// "Zone · Trang trại" nếu tìm được (kỹ thuật viên chỉ có Zone của trang trại được giao); không có thì null.
  String? _whereOf(Map<String, dynamic> r) {
    final named = serviceWhereOf(r);
    if (named != null) return named;
    final zoneId = '${r['zoneId'] ?? ''}'.toLowerCase();
    if (zoneId.isEmpty) return null;
    final p = _providerOrNull();
    final zone = p?.allZones
        .where((z) => z.zoneId.toLowerCase() == zoneId)
        .firstOrNull;
    if (zone == null) return null;
    return [
      zone.name,
      zone.farmName,
    ].where((s) => s.trim().isNotEmpty).join(' · ');
  }

  void _clearFilters() {
    _search.clear();
    setState(() {
      _filter = null;
      _query = '';
      _page = 0;
    });
  }

  Future<void> _open(Map<String, dynamic> r) async {
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => ServiceRequestDetailScreen(requestId: '${r['id']}'),
      ),
    );
    if (mounted) _load();
  }

  @override
  Widget build(BuildContext context) {
    if (!_isTech) {
      return Scaffold(
        appBar: AppBar(
          backgroundColor: AppColors.farmCanvas,
          foregroundColor: AppColors.ink,
          title: const Text(
            'Yêu cầu dịch vụ',
            style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
          ),
        ),
        body: const Center(child: Text('Chức năng dành cho Kỹ thuật viên.')),
      );
    }
    if (widget.embedded) {
      return ColoredBox(color: AppColors.surfaceMuted, child: _body());
    }
    return Scaffold(
      backgroundColor: AppColors.farmCanvas,
      appBar: AppBar(
        backgroundColor: AppColors.farmCanvas,
        foregroundColor: AppColors.ink,
        title: const Text(
          'Yêu cầu dịch vụ',
          style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh, color: AppColors.ink),
            tooltip: 'Làm mới',
            onPressed: _loading ? null : _load,
          ),
        ],
      ),
      body: _body(),
    );
  }

  Widget _body() {
    if (_loading && _items.isEmpty) {
      return const AppLoading(message: 'Đang tải yêu cầu...');
    }
    if (_error != null && _items.isEmpty) {
      return PullToRefresh(
        onRefresh: _load,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          children: [
            const SizedBox(height: 80),
            AppErrorState(message: _error!, onRetry: _load),
          ],
        ),
      );
    }

    final counts = serviceCounts(_items, serviceStatusOf);
    final visible = sortNewestFirst(
      serviceView(
        _items,
        statusOf: serviceStatusOf,
        filter: _filter,
        query: _query,
        nameOf: (r) => _whereOf(r) ?? '',
      ),
      _createdAt,
    );
    // Việc đã đóng là việc đã xong: mặc định không chiếm đầu danh sách. Chỉ hiện khi lọc "Đã đóng" hoặc khi đang tìm kiếm.
    final hideClosed = _filter == null && _query.trim().isEmpty;
    final open = hideClosed
        ? [
            for (final r in visible)
              if (!isClosedStatus(serviceStatusOf(r))) r,
          ]
        : visible;
    final hiddenClosed = visible.length - open.length;
    final shown = pageSlice(open, _page);
    final filtering = _filter != null || _query.trim().isNotEmpty;

    return PullToRefresh(
      onRefresh: _load,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(AppSpacing.md),
        children: [
          if (_error != null) _errorBanner(),
          if (_items.any((r) => serviceStatusOf(r) == 'Assigned'))
            _assignedAlertBanner(
              _items.where((r) => serviceStatusOf(r) == 'Assigned').toList(),
            ),
          _summary(counts),
          const SizedBox(height: AppSpacing.sm),
          TextField(
            controller: _search,
            textInputAction: TextInputAction.search,
            onChanged: (v) => setState(() {
              _query = v;
              _page = 0;
            }),
            decoration: InputDecoration(
              hintText: 'Tìm theo mô tả, mã lỗi, Zone, trang trại...',
              prefixIcon: const Icon(Icons.search, size: 20),
              suffixIcon: _query.isEmpty
                  ? null
                  : IconButton(
                      tooltip: 'Xóa tìm kiếm',
                      icon: const Icon(Icons.close, size: 18),
                      onPressed: () {
                        _search.clear();
                        setState(() {
                          _query = '';
                          _page = 0;
                        });
                      },
                    ),
              filled: true,
              fillColor: Colors.white,
            ),
          ),
          if (filtering && _items.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: AppSpacing.sm),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      'Hiển thị ${visible.length}/${_items.length} yêu cầu'
                      '${_filter == null ? '' : ' · ${_filter!.label}'}',
                      style: const TextStyle(
                        fontSize: 13,
                        color: AppColors.textMuted,
                      ),
                    ),
                  ),
                  TextButton(
                    onPressed: _clearFilters,
                    child: const Text('Bỏ lọc'),
                  ),
                ],
              ),
            ),
          const SizedBox(height: AppSpacing.sm),
          if (_items.isEmpty)
            const Padding(
              padding: EdgeInsets.only(top: 40),
              child: AppEmptyState(
                icon: Icons.build_circle_outlined,
                message:
                    'Chưa có công việc lắp đặt hoặc bảo trì nào được giao.\nKéo xuống để làm mới.',
              ),
            )
          else if (open.isEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 40),
              child: hiddenClosed > 0
                  ? AppEmptyState(
                      icon: Icons.task_alt_outlined,
                      message:
                          'Không còn việc nào đang làm.\nCó $hiddenClosed việc đã đóng.',
                      actionLabel: 'Xem việc đã đóng',
                      onAction: () => setState(() {
                        _filter = ServiceFilter.closed;
                        _page = 0;
                      }),
                    )
                  : AppEmptyState(
                      icon: Icons.search_off_outlined,
                      message: 'Không có yêu cầu phù hợp với bộ lọc.',
                      actionLabel: 'Bỏ lọc',
                      onAction: _clearFilters,
                    ),
            )
          else ...[
            for (final r in shown)
              Padding(
                padding: const EdgeInsets.only(bottom: AppSpacing.sm),
                child: _card(r),
              ),
            if (hiddenClosed > 0)
              Align(
                alignment: Alignment.center,
                child: TextButton.icon(
                  onPressed: () => setState(() {
                    _filter = ServiceFilter.closed;
                    _page = 0;
                  }),
                  icon: const Icon(Icons.lock_outline, size: 16),
                  label: Text('Đã ẩn $hiddenClosed việc đã đóng · Xem'),
                ),
              ),
          ],
          PageBar(
            page: _page,
            total: open.length,
            onPage: (p) => setState(() => _page = p),
          ),
          const SizedBox(height: 80),
        ],
      ),
    );
  }

  Widget _errorBanner() => Container(
    margin: const EdgeInsets.only(bottom: AppSpacing.md),
    padding: const EdgeInsets.all(AppSpacing.md),
    decoration: BoxDecoration(
      color: AppColors.dangerSoft,
      borderRadius: BorderRadius.circular(AppSpacing.radius),
      border: Border.all(color: AppColors.danger.withValues(alpha: 0.3)),
    ),
    child: Row(
      children: [
        const Icon(Icons.cloud_off_outlined, size: 18, color: AppColors.danger),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            'Chưa làm mới được: $_error',
            style: const TextStyle(fontSize: 13, color: AppColors.danger),
          ),
        ),
        TextButton(onPressed: _load, child: const Text('Thử lại')),
      ],
    ),
  );

  Widget _assignedAlertBanner(List<Map<String, dynamic>> assigned) {
    if (assigned.isEmpty) return const SizedBox.shrink();
    const blue = Color(0xFF0369A1);
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.md),
      child: OutlinedButton(
        onPressed: () => _open(assigned.first),
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(0, 44),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          foregroundColor: blue,
          backgroundColor: const Color(0xFFF0F9FF),
          side: const BorderSide(color: Color(0xFF7DD3FC)),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppSpacing.radius),
          ),
        ),
        child: Row(
          children: [
            const Icon(Icons.assignment_outlined, size: 18),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                '${assigned.length} yêu cầu chờ tiếp nhận',
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
            ),
            const SizedBox(width: 8),
            const Text('Xem'),
            const Icon(Icons.chevron_right, size: 18),
          ],
        ),
      ),
    );
  }

  Widget _summary(Map<ServiceFilter, int> counts) {
    Color colorOf(ServiceFilter f) => switch (f) {
      ServiceFilter.installation => AppColors.info,
      ServiceFilter.maintenance => AppColors.warning,
      ServiceFilter.ready => AppColors.primaryDark,
      ServiceFilter.closed => AppColors.textMuted,
    };
    IconData iconOf(ServiceFilter f) => switch (f) {
      ServiceFilter.installation => Icons.bolt_outlined,
      ServiceFilter.maintenance => Icons.build_outlined,
      ServiceFilter.ready => Icons.task_alt_outlined,
      ServiceFilter.closed => Icons.lock_outline,
    };
    // Chip lọc kèm số lượng, tự xuống dòng (luôn thấy đủ 4 bộ lọc, không phải cuộn ngang): gọn hơn 4 ô lớn xếp 2×2 (~160dp).
    return Wrap(
      spacing: AppSpacing.sm,
      runSpacing: 2,
      children: [
        for (final f in ServiceFilter.values)
          Builder(
            builder: (context) {
              final color = colorOf(f);
              final selected = _filter == f;
              return ChoiceChip(
                avatar: Icon(
                  iconOf(f),
                  size: 18,
                  color: selected ? Colors.white : color,
                ),
                label: Text('${f.label} · ${counts[f] ?? 0}'),
                labelStyle: TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w700,
                  color: selected ? Colors.white : AppColors.text,
                ),
                selected: selected,
                selectedColor: color,
                showCheckmark: false,
                backgroundColor: Colors.white,
                side: BorderSide(color: selected ? color : AppColors.border),
                onSelected: (_) => setState(() {
                  _filter = selected ? null : f;
                  _page = 0;
                }),
              );
            },
          ),
      ],
    );
  }

  Widget _badge(String text, Color color, {bool mono = false}) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
    decoration: BoxDecoration(
      color: color.withValues(alpha: 0.12),
      borderRadius: BorderRadius.circular(10),
    ),
    child: Text(
      text,
      style: TextStyle(
        fontSize: 12,
        fontWeight: FontWeight.bold,
        color: color,
        fontFamily: mono ? 'monospace' : null,
      ),
    ),
  );

  Widget _line(IconData icon, String text) => Padding(
    padding: const EdgeInsets.only(top: 4),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 14, color: AppColors.textFaint),
        const SizedBox(width: 6),
        Expanded(
          child: Text(
            text,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontSize: 13,
              color: AppColors.textMuted,
              height: 1.3,
            ),
          ),
        ),
      ],
    ),
  );

  /// Thời điểm tạo để sắp xếp (mới nhất trước): trường createdAtUtc của phiếu nếu có, không thì mục lịch sử đầu tiên.
  DateTime? _createdAt(Map<String, dynamic> r) {
    final own = parseTime(r['createdAtUtc']);
    if (own != null) return own;
    final h = r['history'];
    if (h is! List || h.isEmpty || h.first is! Map) return null;
    return parseTime((h.first as Map)['createdAtUtc']);
  }

  /// Ngày tạo lấy từ createdAtUtc của phiếu trước, sau đó mới fallback về mục lịch sử đầu tiên.
  String? _createdDate(Map<String, dynamic> r) {
    final dt = _createdAt(r)?.toLocal();
    if (dt == null) return null;
    return formatDate(dt);
  }

  Widget _card(Map<String, dynamic> r) {
    final status = serviceStatusOf(r);
    final kind = serviceKindOf(r);
    final installation = kind == ServiceKind.installation;
    final title = serviceTitle(r);
    final desc = descriptionSummary('${r['description'] ?? ''}');
    final where = _whereOf(r);
    final id = '${r['id'] ?? ''}';
    final nodes = _nodesByZone['${r['zoneId'] ?? ''}'];
    final closed = isClosedStatus(status);
    if (closed) {
      final sub = [?where, ?_createdDate(r)].join(' · ');
      return Card(
        margin: EdgeInsets.zero,
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => _open(r),
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.md,
              vertical: 10,
            ),
            child: Row(
              children: [
                Icon(
                  installation ? Icons.bolt_outlined : Icons.build_outlined,
                  size: 18,
                  color: AppColors.textMuted,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                          color: AppColors.text,
                        ),
                      ),
                      if (sub.isNotEmpty)
                        Text(
                          sub,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 12.5,
                            color: AppColors.textMuted,
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                _badge(
                  serviceStatusLabels[status] ?? status,
                  serviceStatusColor(status),
                ),
              ],
            ),
          ),
        ),
      );
    }
    return Card(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => _open(r),
        child: Container(
          decoration: BoxDecoration(
            border: Border(
              left: BorderSide(color: serviceStatusColor(status), width: 4),
            ),
          ),
          child: Padding(
            padding: const EdgeInsets.all(AppSpacing.md),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    _badge(
                      installation ? 'Lắp đặt mới' : 'Bảo trì / sửa chữa',
                      installation ? AppColors.info : AppColors.warning,
                    ),
                    _badge(
                      serviceStatusLabels[status] ?? status,
                      serviceStatusColor(status),
                    ),
                    if (installation && _depStatusById.containsKey(id))
                      _badge(
                        'Triển khai: ${deploymentStatusLabels[_depStatusById[id]] ?? _depStatusById[id]}',
                        deploymentStatusColor(_depStatusById[id]!),
                      ),
                    if (installation &&
                        !closed &&
                        _quoteStatusById.containsKey(id))
                      _badge(
                        contractStageLabel(
                          _quoteStatusById[id],
                          depositLabel: _quoteDepById[id],
                        ),
                        _stageColor(_quoteStatusById[id]),
                      ),
                    if (!installation && '${r['failureCode'] ?? ''}'.isNotEmpty)
                      _badge(
                        _failureCodeLabels['${r['failureCode']}'] ??
                            '${r['failureCode']}',
                        AppColors.textMuted,
                      ),
                  ],
                ),
                const SizedBox(height: 8),
                Text(
                  title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 15.5,
                    fontWeight: FontWeight.w800,
                    color: AppColors.text,
                  ),
                ),
                if (where != null) _line(Icons.place_outlined, where),
                if (desc.isNotEmpty && desc != '$title.' && desc != title)
                  _line(Icons.notes_outlined, desc),
                if (installation && !closed && nodes != null)
                  _line(
                    Icons.sensors_outlined,
                    '$nodes node đã chấm trên bản đồ',
                  ),
                if (installation && _quoteTotalById[id] != null)
                  _line(
                    Icons.payments_outlined,
                    'Tổng HĐ: ${formatMoney(_quoteTotalById[id]!)}',
                  ),
                if (_createdDate(r) != null)
                  _line(Icons.event_outlined, 'Ngày tạo: ${_createdDate(r)}'),
                // Chỉ hiện khi đã đọc được CẢ báo giá và triển khai gắn đúng Farm/Zone; thiếu dữ liệu thì không đoán bước.
                if (installation &&
                    (closed ||
                        (_quoteStatusById.containsKey(id) &&
                            _depStatusById.containsKey(id))))
                  Container(
                    width: double.infinity,
                    margin: const EdgeInsets.only(top: 10),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      color: AppColors.infoSoft,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                        color: AppColors.info.withValues(alpha: 0.25),
                      ),
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Padding(
                          padding: EdgeInsets.only(top: 1),
                          child: Icon(
                            Icons.arrow_forward,
                            size: 14,
                            color: AppColors.info,
                          ),
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            'Việc tiếp theo: ${installNextAction(serviceStatus: status, quotationStatus: _quoteStatusById[id], deploymentStatus: _depStatusById[id], closed: closed, depositLabel: _quoteDepById[id], remainingLabel: _quoteRemById[id])}',
                            style: const TextStyle(
                              fontSize: 13.5,
                              height: 1.3,
                              fontWeight: FontWeight.w700,
                              color: AppColors.info,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class ServiceRequestDetailScreen extends StatefulWidget {
  final String requestId;
  const ServiceRequestDetailScreen({super.key, required this.requestId});

  @override
  State<ServiceRequestDetailScreen> createState() =>
      _ServiceRequestDetailScreenState();
}

class _ServiceRequestDetailScreenState
    extends State<ServiceRequestDetailScreen> {
  Map<String, dynamic>? _req;
  bool _loading = true;
  bool _busy = false;
  String? _error;
  String?
  _depStatus; // trạng thái triển khai gắn kèm (null: chưa đọc được hoặc liên kết sai)
  String? _quoteStatus; // trạng thái báo giá (null: chưa có hoặc chưa tải được)
  String? _quoteDep; // nhãn tỷ lệ cọc của báo giá này
  String? _quoteRem;
  bool _quoteKnown = false;
  int? _nodes; // số node đã chấm trên bản đồ của Zone (null: không tải được)
  bool _surveyFeasible =
      false; // khảo sát thực địa đã có kết quả khả thi (mở phần xem/gửi hợp đồng)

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
      unawaited(
        BusinessParametersStore.refresh().then((_) {
          if (mounted) setState(() {});
        }),
      );
      final r = await SupportApi.getServiceRequest(widget.requestId);
      if (mounted) setState(() => _req = r);
      unawaited(_loadExtras(r));
    } catch (e) {
      if (mounted) setState(() => _error = userFacingError(e));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  /// Báo giá và số node đã chấm cho phiếu lắp đặt (phục vụ phần đầu trang); lỗi thì bỏ qua, không điền số giả.
  Future<void> _loadExtras(Map<String, dynamic> r) async {
    if (serviceKindOf(r) != ServiceKind.installation) return;
    // Dữ liệu cọc cũ không được giữ lại khi tải lại: khoá cho tới khi backend xác nhận lại (lỗi tải = vẫn khoá).
    if (mounted) {
      setState(() {
        _quoteStatus = null;
        _quoteKnown = false;
      });
    }
    final zoneId = '${r['zoneId'] ?? ''}';
    String? quote;
    String? depLabel;
    String? remLabel;
    var known = false;
    int? nodes;
    await Future.wait([
      () async {
        try {
          final qo = await SupportApi.getQuotation(widget.requestId);
          quote = effectiveQuotationStatus(qo?.status, r);
          depLabel = qo?.depositLabel;
          remLabel = qo?.remainingLabel;
          known = true;
        } catch (_) {
          quote = effectiveQuotationStatus(null, r);
          known = quote != null;
        }
      }(),
      () async {
        if (zoneId.isEmpty) return;
        try {
          nodes = (await FarmApi.getDeviceMapLocations(zoneId)).length;
        } catch (_) {}
      }(),
    ]);
    if (!mounted) return;
    setState(() {
      _quoteStatus = quote;
      _quoteDep = depLabel;
      _quoteRem = remLabel;
      _quoteKnown = known;
      _nodes = nodes;
    });
  }

  /// Zone của phiếu trong danh sách đã tải (null nếu không tìm được, ví dụ Zone ngoài phạm vi được giao).
  ZoneModel? _zoneOf(Map<String, dynamic> r) {
    final zoneId = '${r['zoneId'] ?? ''}'.toLowerCase();
    if (zoneId.isEmpty) return null;
    try {
      return Provider.of<FarmProvider>(
        context,
        listen: false,
      ).allZones.where((z) => z.zoneId.toLowerCase() == zoneId).firstOrNull;
    } catch (_) {
      return null;
    }
  }

  /// Phần hợp đồng mở khi khảo sát thực địa khả thi đã nộp, triển khai đã qua bước khảo sát, hoặc đã có báo giá (yêu cầu cũ).
  bool get _contractUnlocked =>
      _surveyFeasible ||
      const {
        'PlanConfirmed',
        'Installing',
        'Completed',
        'MaintenanceRequired',
      }.contains(_depStatus) ||
      (_quoteKnown && _quoteStatus != null && _quoteStatus != 'Draft');

  bool get _depositPaid => const {
    'SignedByOwner',
    'DepositPaid',
    'Completed',
  }.contains(_quoteStatus);

  /// Cổng "Gắn Node" dùng chung (thẻ, chi tiết, điều hướng, màn Gắn Node): chỉ theo hợp đồng/cọc do backend xác nhận,
  /// phiếu và triển khai chưa kết thúc, triển khai gắn đúng Farm/Zone. Không phụ thuộc Xác nhận kế hoạch/Đang lắp đặt.
  NodePlacementGate _gate(
    Map<String, dynamic> r, {
    String? quotationStatus,
    bool? quotationLoaded,
  }) {
    final depId = '${r['deploymentRequestId'] ?? ''}';
    return checkNodePlacement(
      serviceStatus: serviceStatusOf(r),
      quotationLoaded: quotationLoaded ?? _quoteKnown,
      quotationStatus: quotationStatus ?? _quoteStatus,
      depositLabel: _quoteDep,
      remainingLabel: _quoteRem,
      deploymentStatus: _depStatus,
      linkValid:
          _depStatus != null &&
          depId.isNotEmpty &&
          !depId.startsWith('00000000-0000-0000-'),
    );
  }

  /// Mở màn Gắn Node trên bản đồ GIS của Zone. Trước khi mở đọc LẠI hợp đồng/cọc từ backend: đọc lỗi thì không mở
  /// (không dùng quyền cũ). Sau khi quay về tải lại toàn bộ, không tự đẩy trạng thái triển khai nào.
  Future<void> _openNodes(Map<String, dynamic> r) async {
    String? freshStatus;
    var fresh = false;
    try {
      final fq = await SupportApi.getQuotation(widget.requestId);
      freshStatus = effectiveQuotationStatus(fq?.status, r);
      fresh = true;
    } catch (_) {
      // Đọc lại lỗi thì KHÔNG mở (đóng cổng): cờ trên danh sách phiếu có thể đã cũ nên không dùng làm căn cứ ở bước mở này.
      freshStatus = null;
      fresh = false;
    }
    if (!mounted) return;
    setState(() {
      _quoteStatus = freshStatus;
      _quoteKnown = fresh;
    });
    final gate = _gate(r, quotationStatus: freshStatus, quotationLoaded: fresh);
    if (!gate.allowed) {
      _snack(gate.message);
      return;
    }
    final zoneId = '${r['zoneId'] ?? ''}';
    final dep = '${r['deploymentRequestId'] ?? ''}';
    if (zoneId.isEmpty || dep.isEmpty) {
      _snack(
        'Phiếu chưa gắn Zone hoặc yêu cầu triển khai nên chưa gắn Node được.',
      );
      return;
    }
    final proceedToMap = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Row(
          children: [
            Icon(Icons.desktop_windows_outlined, color: Color(0xFF0284C7)),
            SizedBox(width: 8),
            Expanded(
              child: Text(
                'Gán Node trên Web Dashboard',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
              ),
            ),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Thao tác Gán Node và định vị tọa độ thiết bị trên bản đồ GIS phức tạp nên đã được khóa trên Mobile và chuyển sang thực hiện trên Web Dashboard.',
              style: TextStyle(fontSize: 13.5, height: 1.4),
            ),
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: const Color(0xFFF0F9FF),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: const Color(0xFFBAE6FD)),
              ),
              child: const Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(Icons.info_outline, size: 18, color: Color(0xFF0369A1)),
                  SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Vui lòng đăng nhập Web Portal Kỹ thuật viên (Zone Node Mapper) trên máy tính để gán và chấm tọa độ Node chính xác.',
                      style: TextStyle(
                        fontSize: 12,
                        color: Color(0xFF0369A1),
                        height: 1.35,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        actions: [
          if (zoneId.isNotEmpty)
            OutlinedButton(
              onPressed: () {
                Navigator.pop(ctx, false);
                _openPlacedNodes(r);
              },
              child: const Text('Xem danh sách Node'),
            ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, false),
            style: FilledButton.styleFrom(
              backgroundColor: const Color(0xFF0284C7),
            ),
            child: const Text('Đã hiểu (Làm trên Web)'),
          ),
        ],
      ),
    );
    if (proceedToMap != true || !mounted) return;
    await Navigator.push<void>(
      context,
      MaterialPageRoute(
        builder: (_) => NodePlacementScreen(
          serviceRequestId: widget.requestId,
          farmId: '${r['farmId'] ?? _zoneOf(r)?.farmId ?? ''}',
          zoneId: zoneId,
          deploymentRequestId: dep,
          zone: _zoneOf(r),
        ),
      ),
    );
    if (mounted) await _load();
  }

  /// Nút trong khung "Thao tác thực địa kỹ thuật": Gán Node GIS được thực hiện trên Web (nút Gán Node trên Mobile đã ẩn);
  /// nút "Bắt đầu lắp đặt" đã bỏ theo định hướng thao tác trên Web; công việc đã kết thúc thì không có nút nào.
  List<Widget> _fieldButtons(Map<String, dynamic> r) {
    final gate = _gate(r);
    final finished =
        gate.block == NodePlacementBlock.serviceFinished ||
        gate.block == NodePlacementBlock.deploymentFinished;
    return [
      if (gate.allowed) ...[
        // Nút "Gắn Node" đã ẩn trên Mobile theo yêu cầu; thay thế bằng ActionChip chỉ dẫn Web Dashboard (chạm để mở hướng dẫn).
        ActionChip(
          onPressed: () => _openNodes(r),
          backgroundColor: const Color(0xFFF0F9FF),
          side: const BorderSide(color: Color(0xFFBAE6FD)),
          avatar: const Icon(
            Icons.desktop_windows_outlined,
            size: 15,
            color: Color(0xFF0284C7),
          ),
          label: const Text(
            'Gán Node GIS thực hiện trên Web',
            style: TextStyle(
              color: Color(0xFF0369A1),
              fontSize: 12,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ] else if (!finished)
        Chip(
          backgroundColor: const Color(0xFFFFFBEB),
          side: const BorderSide(color: Color(0xFFFCD34D)),
          avatar: const Icon(
            Icons.lock_clock_outlined,
            size: 16,
            color: Color(0xFFD97706),
          ),
          label: Text(
            gate.block == NodePlacementBlock.unpaid
                ? 'Chờ Owner ký & cọc ${_quoteDep ?? BusinessParameters.active.depositLabel} mới gắn Node'
                : gate.message,
            style: const TextStyle(
              color: Color(0xFF92400E),
              fontSize: 12.5,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      // Đã bỏ nút "Bắt đầu lắp đặt" trên Mobile theo yêu cầu (chuyển sang quản lý trên Web).
      // Hoàn tất lắp đặt: chỉ khi backend báo triển khai đang "Đang lắp đặt" (backend còn kiểm tra thiết bị đã gán Zone + kết nối thành công).
      if (!finished && gate.allowed && _depStatus == 'Installing')
        FilledButton.icon(
          onPressed: _busy ? null : () => _completeInstall(r),
          style: FilledButton.styleFrom(
            backgroundColor: const Color(0xFF047857),
            foregroundColor: Colors.white,
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(8),
            ),
          ),
          icon: const Icon(Icons.task_alt, size: 16),
          label: const Text('Hoàn tất lắp đặt'),
        )
      else if (!finished &&
          gate.allowed &&
          _depStatus != null &&
          _depStatus != 'Completed')
        Chip(
          backgroundColor: const Color(0xFFF1F5F9),
          side: const BorderSide(color: Color(0xFFCBD5E1)),
          avatar: const Icon(
            Icons.lock_outline,
            size: 15,
            color: Color(0xFF64748B),
          ),
          label: Text(
            'Hoàn tất lắp đặt: cần ở trạng thái Đang lắp đặt (hiện: ${deploymentStatusLabels[_depStatus] ?? _depStatus})',
            style: const TextStyle(
              color: Color(0xFF475569),
              fontSize: 12,
              fontWeight: FontWeight.w500,
            ),
          ),
        ),
      if (_depStatus == 'Completed') ...[
        FilledButton.icon(
          onPressed: () => _openPlacedNodes(r),
          style: FilledButton.styleFrom(
            backgroundColor: const Color(0xFF0284C7),
            foregroundColor: Colors.white,
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(8),
            ),
          ),
          icon: const Icon(
            Icons.visibility_outlined,
            size: 16,
            color: Colors.white,
          ),
          label: Text(
            _nodes == null ? 'Xem Node' : 'Xem Node ($_nodes)',
            style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
          ),
        ),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
          decoration: BoxDecoration(
            color: const Color(0xFFECFDF5),
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: const Color(0xFFA7F3D0)),
          ),
          child: const Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.check_circle_outline,
                size: 15,
                color: Color(0xFF059669),
              ),
              SizedBox(width: 5),
              Flexible(
                child: Text(
                  'Đã hoàn tất · Chờ nghiệm thu',
                  style: TextStyle(
                    color: Color(0xFF065F46),
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                  ),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
        ),
      ] else if ((_nodes ?? 0) > 0)
        FilledButton.icon(
          onPressed: () => _openPlacedNodes(r),
          style: FilledButton.styleFrom(
            backgroundColor: const Color(0xFF0284C7),
            foregroundColor: Colors.white,
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(8),
            ),
          ),
          icon: const Icon(
            Icons.visibility_outlined,
            size: 16,
            color: Colors.white,
          ),
          label: Text(
            'Xem Node ($_nodes)',
            style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
          ),
        ),
    ];
  }

  /// Bấm "Hoàn tất lắp đặt": xác nhận rồi gọi backend; backend từ chối (thiết bị chưa gán Zone / chưa kiểm tra kết nối) thì hiện nguyên lý do.
  Future<void> _completeInstall(Map<String, dynamic> r) async {
    final depId = '${r['deploymentRequestId'] ?? ''}';
    if (depId.isEmpty || _busy) return;
    // KTV lập biên bản nghiệm thu từ dữ liệu thật của Zone + ghi chú, rồi mới hoàn tất (Owner xem lại biên bản).
    final zone = _zoneOf(r);
    // Khoá nút trong lúc nạp biên bản (không thì chạm hai lần mở hai bảng và có thể hoàn tất hai lần).
    setState(() => _busy = true);
    AcceptanceReport report;
    try {
      report =
          await loadAcceptanceReport(
            farmId: '${r['farmId'] ?? zone?.farmId ?? ''}',
            zoneId: '${r['zoneId'] ?? ''}',
            zone: zone,
          ) ??
          buildAcceptanceReport(
            farm: zone?.farmName,
            zone: zone?.name,
            areaM2: zone?.areaM2,
            devices: const [],
          );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
    if (!mounted) return;
    final note = await showAcceptanceReportSheet(
      context,
      report: report,
      remainingLabel: _quoteRem ?? BusinessParameters.active.remainingLabel,
    );
    if (note == null || !mounted) return;
    setState(() => _busy = true);
    try {
      final dep = await DeploymentApi.completeDeploymentRequest(
        depId,
        notes: note,
      );
      if (!mounted) return;
      setState(() => _depStatus = dep.status);
      _snack(
        'Đã hoàn tất lắp đặt. Owner có thể nghiệm thu và thanh toán ${_quoteRem ?? BusinessParameters.active.remainingLabel}.',
      );
      unawaited(_loadExtras(r));
    } catch (e) {
      final msg = userFacingError(e);
      final viMsg = msg.contains('Every planned Device must be assigned')
          ? 'Chưa đủ thiết bị hoặc chưa hoàn tất kiểm tra kết nối cho các node trong Zone. Vui lòng bấm "Gắn Node" để kiểm tra và lưu lại.'
          : msg;
      if (mounted) _snack(viMsg);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Mở màn xem các Node đã chấm trong Zone của phiếu và tình trạng của chúng (chỉ xem).
  Future<void> _openPlacedNodes(Map<String, dynamic> r) async {
    final zoneId = '${r['zoneId'] ?? ''}';
    if (zoneId.isEmpty) {
      _snack('Phiếu chưa gắn Zone nên chưa xem được Node.');
      return;
    }
    await Navigator.push<void>(
      context,
      MaterialPageRoute(
        builder: (_) => PlacedNodesScreen(
          zoneId: zoneId,
          farmId: '${r['farmId'] ?? _zoneOf(r)?.farmId ?? ''}',
          zone: _zoneOf(r),
        ),
      ),
    );
  }

  /// "Zone · Trang trại" nếu tìm được trong danh sách đã tải; không có thì null.
  String? _where(Map<String, dynamic> r) {
    final named = serviceWhereOf(r);
    if (named != null) return named;
    final zoneId = '${r['zoneId'] ?? ''}'.toLowerCase();
    if (zoneId.isEmpty) return null;
    try {
      final zone = Provider.of<FarmProvider>(
        context,
        listen: false,
      ).allZones.where((z) => z.zoneId.toLowerCase() == zoneId).firstOrNull;
      if (zone == null) return null;
      return [
        zone.name,
        zone.farmName,
      ].where((s) => s.trim().isNotEmpty).join(' · ');
    } catch (_) {
      return null;
    }
  }

  void _snack(String m) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));

  Future<void> _run(
    Future<Map<String, dynamic>> Function() call,
    String okMsg,
  ) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final r = await call();
      if (!mounted) return;
      setState(() => _req = r);
      _snack(okMsg);
    } catch (e) {
      final msg = userFacingError(e);
      final viMsg = msg.contains('Every planned Device must be assigned')
          ? 'Chưa đủ thiết bị hoặc chưa hoàn tất kiểm tra kết nối cho các node trong Zone. Vui lòng bấm "Gắn Node" để kiểm tra và lưu lại.'
          : msg;
      if (mounted) _snack(viMsg);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<Map<String, String>?> _form(
    String title,
    List<(String key, String label, bool required)> fields,
  ) async {
    final ctrls = {for (final f in fields) f.$1: TextEditingController()};
    String? err;
    final res = await showDialog<Map<String, String>>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          title: Text(title),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (final f in fields)
                  TextField(
                    controller: ctrls[f.$1],
                    maxLines: 3,
                    minLines: 1,
                    decoration: InputDecoration(labelText: f.$2),
                  ),
                if (err != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(
                      err!,
                      style: const TextStyle(color: Color(0xFFDC2626)),
                    ),
                  ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Huỷ'),
            ),
            FilledButton(
              onPressed: () {
                for (final f in fields) {
                  if (f.$3 && ctrls[f.$1]!.text.trim().isEmpty) {
                    setLocal(() => err = 'Vui lòng nhập: ${f.$2}');
                    return;
                  }
                }
                Navigator.pop(ctx, {
                  for (final e in ctrls.entries) e.key: e.value.text.trim(),
                });
              },
              child: const Text('Gửi'),
            ),
          ],
        ),
      ),
    );
    // Hộp thoại còn đang chạy hiệu ứng đóng nên chưa huỷ ô nhập ngay được.
    Future.delayed(const Duration(milliseconds: 500), () {
      for (final c in ctrls.values) {
        c.dispose();
      }
    });
    return res;
  }

  Future<void> _diagnose() async {
    final v = await _form('Chẩn đoán sự cố', [
      ('notes', 'Ghi chú kiểm tra', true),
      ('diag', 'Kết luận chẩn đoán', true),
    ]);
    if (v == null || !mounted) return;
    var action = 'Repair';
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          title: const Text('Hướng xử lý'),
          content: DropdownButtonFormField<String>(
            initialValue: action,
            items: [
              for (final e in resolutionLabels.entries)
                if (e.key != 'Replacement')
                  DropdownMenuItem(value: e.key, child: Text(e.value)),
            ],
            onChanged: (x) => setLocal(() => action = x ?? action),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Huỷ'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Xác nhận'),
            ),
          ],
        ),
      ),
    );
    if (ok != true || !mounted) return;
    await _run(
      () => SupportApi.serviceRequestAction(widget.requestId, 'diagnosis', {
        'inspectionNotes': v['notes'],
        'diagnosis': v['diag'],
        'resolutionAction': action,
      }),
      'Đã ghi nhận chẩn đoán.',
    );
  }

  Future<void> _recordWork() async {
    final v = await _form('Ghi nhận kết quả sửa chữa', [
      ('work', 'Công việc đã thực hiện', true),
    ]);
    if (v == null || !mounted) return;
    await _run(
      () => SupportApi.serviceRequestAction(widget.requestId, 'work', {
        'workPerformed': v['work'],
      }),
      'Đã ghi nhận công việc.',
    );
  }

  Future<void> _confirmClose() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: const Color(0xFFECFDF5),
                borderRadius: BorderRadius.circular(10),
              ),
              child: const Icon(
                Icons.task_alt_rounded,
                color: Color(0xFF059669),
                size: 20,
              ),
            ),
            const SizedBox(width: 10),
            const Expanded(
              child: Text(
                'Xác nhận đóng yêu cầu',
                style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
              ),
            ),
          ],
        ),
        content: const Text(
          'Xác nhận đã hoàn thành bảo trì, sửa chữa thiết bị?\n\nThiết bị sẽ tự động chuyển về trạng thái Online và hệ thống sẽ gửi thông báo hoàn thành cho Chủ trang trại.',
          style: TextStyle(
            fontSize: 14,
            height: 1.45,
            color: Color(0xFF334155),
          ),
        ),
        actionsPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            style: TextButton.styleFrom(minimumSize: const Size(0, 44)),
            child: const Text('Huỷ'),
          ),
          FilledButton.icon(
            onPressed: () => Navigator.pop(ctx, true),
            style: FilledButton.styleFrom(
              minimumSize: const Size(0, 44),
              backgroundColor: const Color(0xFF047857),
            ),
            icon: const Icon(Icons.check_rounded, size: 18),
            label: const Text('Xác nhận đóng'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    final st = _req == null ? '' : serviceStatusOf(_req!);
    await _run(() async {
      if (st == 'WorkCompleted') {
        await SupportApi.serviceRequestAction(
          widget.requestId,
          'connection-tests',
          {
            'succeeded': true,
            'observedAtUtc': DateTime.now().toUtc().toIso8601String(),
          },
        );
      }
      return SupportApi.serviceRequestAction(widget.requestId, 'close');
    }, 'Đã đóng yêu cầu và thông báo cho Chủ trang trại.');
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        backgroundColor: AppColors.farmCanvas,
        foregroundColor: AppColors.ink,
        title: Text(
          _req != null && serviceKindOf(_req!) == ServiceKind.installation
              ? 'Chi tiết lắp đặt'
              : 'Chi tiết yêu cầu',
          style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh, color: AppColors.ink),
            tooltip: 'Làm mới',
            onPressed: _loading || _busy ? null : _load,
          ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null || _req == null
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Text(
                  _error ?? 'Không có dữ liệu',
                  style: const TextStyle(color: Color(0xFFDC2626)),
                ),
              ),
            )
          : _body(_req!),
    );
  }

  Widget _body(Map<String, dynamic> r) {
    final st = serviceStatusOf(r);
    final res = resolutionOf(r);
    final isInstall = serviceKindOf(r) == ServiceKind.installation;
    final depId = '${r['deploymentRequestId'] ?? ''}';
    final actions = <Widget>[];
    void add(String label, IconData icon, VoidCallback f) => actions.add(
      SizedBox(
        width: double.infinity,
        height: 48,
        child: FilledButton.icon(
          onPressed: _busy ? null : f,
          style: FilledButton.styleFrom(
            backgroundColor: const Color(0xFF0B5E56),
            foregroundColor: Colors.white,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
            ),
          ),
          icon: Icon(icon, size: 18),
          label: Text(
            label,
            style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700),
          ),
        ),
      ),
    );
    // Phiếu lắp đặt không có thiết bị để chẩn đoán/kiểm tra/đóng: chỉ nhận việc ở đây, phần còn lại ở khối Tiến độ lắp đặt.
    switch (isInstall ? '' : st) {
      case 'Assigned':
        add(
          'Nhận việc',
          Icons.play_arrow_rounded,
          () => _run(
            () => SupportApi.serviceRequestAction(widget.requestId, 'accept'),
            'Đã nhận việc.',
          ),
        );
      case 'InProgress':
        add('Ghi chẩn đoán', Icons.medical_services_outlined, _diagnose);
      case 'Diagnosed':
        add('Ghi kết quả sửa chữa', Icons.build_circle_outlined, _recordWork);
      case 'WorkCompleted':
      case 'Verified':
        add('Đóng yêu cầu', Icons.task_alt_rounded, _confirmClose);
    }
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(16),
        children: [
          _header(r, st, res, isInstall),
          if (!isInstall && st != 'Cancelled') _maintenanceStepper(st),
          if (isInstall)
            InstallFlowStepper(
              quotationStatus: _quoteStatus,
              deploymentStatus: _depStatus,
              closed: isClosedStatus(st),
            ),
          if (isInstall &&
              depId.isNotEmpty &&
              depId != '00000000-0000-0000-0000-000000000000')
            InstallProgressCard(
              depositPaid: _depositPaid,
              // Việc tiếp theo chỉ hiện khi đã đọc được báo giá và triển khai (không đoán bước khi thiếu dữ liệu).
              headline:
                  (_quoteKnown && _depStatus != null) ||
                      isClosedStatus(serviceStatusOf(r))
                  ? installNextAction(
                      serviceStatus: serviceStatusOf(r),
                      quotationStatus: _quoteStatus,
                      deploymentStatus: _depStatus,
                      closed: isClosedStatus(serviceStatusOf(r)),
                      depositLabel: _quoteDep,
                      remainingLabel: _quoteRem,
                    )
                  : null,
              extraActions: _fieldButtons(r),
              deploymentRequestId: depId,
              farmId: '${r['farmId'] ?? ''}',
              zoneId: '${r['zoneId'] ?? ''}',
              serviceRequestId: widget.requestId,
              onStatus: (s) {
                if (mounted && s != _depStatus) setState(() => _depStatus = s);
              },
              onSurvey: (v) {
                if (mounted && v != _surveyFeasible) {
                  setState(() => _surveyFeasible = v);
                }
              },
              onOpenDetail: () => Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => DeploymentRequestDetailScreen(
                    requestId: depId,
                    technician: true,
                  ),
                ),
              ),
            ),
          // Khảo sát thực địa xong (khả thi) mới xem/lập/gửi hợp đồng; yêu cầu cũ đã có hợp đồng thì vẫn xem được.
          if (isInstall && !_contractUnlocked)
            Card(
              key: const ValueKey('survey-first'),
              margin: const EdgeInsets.symmetric(vertical: 8),
              child: const Padding(
                padding: EdgeInsets.all(14),
                child: Text(
                  'Hợp đồng & báo giá: cần tiếp nhận yêu cầu và lập BÁO CÁO KHẢO SÁT THỰC ĐỊA (kết luận khả thi) ở khung "Thao tác thực địa kỹ thuật" phía trên. Nộp xong mới hiện nút xem và xác nhận hợp đồng.',
                  style: TextStyle(fontSize: 13, height: 1.4),
                ),
              ),
            ),
          if (isInstall && _contractUnlocked)
            Card(
              margin: const EdgeInsets.symmetric(vertical: 8),
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: QuotationPanel(
                  serviceRequestId: widget.requestId,
                  deploymentRequestId: depId.isEmpty ? null : depId,
                  farmName:
                      _zoneOf(r)?.farmName ??
                      ('${r['farmName'] ?? ''}'.trim().isEmpty
                          ? null
                          : '${r['farmName']}'.trim()),
                  zoneName:
                      _zoneOf(r)?.name ??
                      ('${r['zoneName'] ?? ''}'.trim().isEmpty
                          ? null
                          : '${r['zoneName']}'.trim()),
                  onChanged: () => _loadExtras(r),
                  zone: _zoneOf(r),
                ),
              ),
            ),
          if ('${r['inspectionNotes'] ?? ''}'.trim().isNotEmpty ||
              '${r['diagnosis'] ?? ''}'.trim().isNotEmpty ||
              '${r['workPerformed'] ?? ''}'.trim().isNotEmpty)
            _notesCard(r),
          if (!isInstall && '${r['zoneId'] ?? ''}'.trim().isNotEmpty) ...[
            const SizedBox(height: 12),
            ZoneReplacementHistorySection(
              zoneId: '${r['zoneId'] ?? ''}'.trim(),
            ),
          ],
          const SizedBox(height: 14),
          if (_busy) const LinearProgressIndicator(),
          if (actions.isEmpty)
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: const Color(0xFFE2E8F0)),
              ),
              child: Row(
                children: [
                  const Icon(
                    Icons.info_outline_rounded,
                    size: 18,
                    color: Color(0xFF64748B),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      isInstall
                          ? 'Phiếu lắp đặt được đóng khi chủ trang trại ký nghiệm thu.'
                          : isClosedStatus(st)
                          ? 'Phiếu bảo trì đã hoàn thành và đóng thành công.'
                          : 'Không có thao tác khả dụng ở trạng thái này.',
                      style: const TextStyle(
                        fontSize: 13,
                        color: Color(0xFF475569),
                      ),
                    ),
                  ),
                ],
              ),
            )
          else
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: actions,
            ),
        ],
      ),
    );
  }

  Widget _maintenanceStepper(String st) {
    const steps = ['Tiếp nhận', 'Chẩn đoán', 'Sửa chữa', 'Hoàn thành'];
    final idx = switch (st) {
      'Assigned' => 0,
      'InProgress' => 1,
      'Diagnosed' => 2,
      'WorkCompleted' || 'Verified' => 3,
      'Closed' || 'Resolved' => 4,
      _ => -1,
    };
    if (idx < 0) return const SizedBox.shrink();
    return Card(
      elevation: 0,
      color: Colors.white,
      margin: const EdgeInsets.only(bottom: 12),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: const BorderSide(color: Color(0xFFE2E8F0)),
      ),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Row(
              children: [
                Icon(
                  Icons.timeline_rounded,
                  size: 16,
                  color: Color(0xFF0B5E56),
                ),
                SizedBox(width: 6),
                Flexible(
                  child: Text(
                    'Tiến độ xử lý bảo trì (4 bước)',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: Color(0xFF0F172A),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (var i = 0; i < steps.length; i++)
                  Expanded(
                    child: Column(
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: i == 0
                                  ? const SizedBox.shrink()
                                  : Container(
                                      height: 2,
                                      color: idx >= i
                                          ? const Color(0xFF10B981)
                                          : const Color(0xFFE2E8F0),
                                    ),
                            ),
                            Container(
                              width: 24,
                              height: 24,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: idx > i
                                    ? const Color(0xFF059669)
                                    : idx == i
                                    ? const Color(0xFFF59E0B)
                                    : const Color(0xFFF1F5F9),
                                border: Border.all(
                                  color: idx > i
                                      ? const Color(0xFF059669)
                                      : idx == i
                                      ? const Color(0xFFD97706)
                                      : const Color(0xFFCBD5E1),
                                ),
                              ),
                              alignment: Alignment.center,
                              child: idx > i
                                  ? const Icon(
                                      Icons.check_rounded,
                                      size: 14,
                                      color: Colors.white,
                                    )
                                  : Text(
                                      '${i + 1}',
                                      style: TextStyle(
                                        fontSize: 11,
                                        fontWeight: FontWeight.w700,
                                        color: idx == i
                                            ? Colors.white
                                            : const Color(0xFF64748B),
                                      ),
                                    ),
                            ),
                            Expanded(
                              child: i == steps.length - 1
                                  ? const SizedBox.shrink()
                                  : Container(
                                      height: 2,
                                      color: idx > i
                                          ? const Color(0xFF10B981)
                                          : const Color(0xFFE2E8F0),
                                    ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        Text(
                          steps[i],
                          textAlign: TextAlign.center,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: idx >= i
                                ? FontWeight.w700
                                : FontWeight.w500,
                            color: idx > i
                                ? const Color(0xFF065F46)
                                : idx == i
                                ? const Color(0xFF92400E)
                                : const Color(0xFF94A3B8),
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _notesCard(Map<String, dynamic> r) {
    final inspection = '${r['inspectionNotes'] ?? ''}'.trim();
    final diagnosis = '${r['diagnosis'] ?? ''}'.trim();
    final work = '${r['workPerformed'] ?? ''}'.trim();
    final same = inspection.isNotEmpty && inspection == diagnosis;
    final rows = <(IconData, Color, String, String)>[
      if (inspection.isNotEmpty && !same)
        (
          Icons.fact_check_outlined,
          const Color(0xFF475569),
          'Ghi chú kiểm tra',
          inspection,
        ),
      if (diagnosis.isNotEmpty)
        (
          Icons.medical_services_outlined,
          const Color(0xFF0284C7),
          same ? 'Kiểm tra & Chẩn đoán' : 'Chẩn đoán',
          diagnosis,
        ),
      if (work.isNotEmpty)
        (
          Icons.check_circle_outline_rounded,
          const Color(0xFF059669),
          'Công việc đã làm',
          work,
        ),
    ];
    return Card(
      elevation: 0,
      color: Colors.white,
      margin: const EdgeInsets.only(bottom: 4),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: const BorderSide(color: Color(0xFFE2E8F0)),
      ),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Ghi nhận kỹ thuật',
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w700,
                color: Color(0xFF0F172A),
              ),
            ),
            const SizedBox(height: 10),
            for (var i = 0; i < rows.length; i++) ...[
              if (i > 0) const Divider(height: 18, color: Color(0xFFF1F5F9)),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Icon(rows[i].$1, size: 16, color: rows[i].$2),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          rows[i].$3,
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w700,
                            color: rows[i].$2,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          rows[i].$4,
                          style: const TextStyle(
                            fontSize: 13.5,
                            color: Color(0xFF1E293B),
                            height: 1.4,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _pill(String text, Color color, {bool mono = false}) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
    decoration: BoxDecoration(
      color: color.withValues(alpha: 0.1),
      borderRadius: BorderRadius.circular(8),
      border: Border.all(color: color.withValues(alpha: 0.35)),
    ),
    child: Text(
      text,
      style: TextStyle(
        fontSize: 12.5,
        fontWeight: FontWeight.w700,
        color: color,
        fontFamily: mono ? 'monospace' : null,
      ),
    ),
  );

  /// Phần đầu trang giống thẻ yêu cầu trên web: loại yêu cầu, trạng thái dịch vụ, hợp đồng (lắp đặt), tiêu đề dễ đọc,
  /// nơi lắp đặt, số node đã chấm. Không hiện mã lỗi thô cho phiếu lắp đặt; không bịa số liệu khi chưa tải được.
  Widget _header(
    Map<String, dynamic> r,
    String st,
    String res,
    bool isInstall,
  ) {
    final where = _where(r);
    final title = serviceTitle(r);
    final description = '${r['description'] ?? ''}'.trim();
    final history = (r['history'] as List?) ?? const [];
    final ownCreated = '${r['createdAtUtc'] ?? ''}'.trim();
    final created = ownCreated.isNotEmpty
        ? ownCreated
        : (history.isNotEmpty && history.first is Map
              ? '${(history.first as Map)['createdAtUtc'] ?? ''}'
              : '');
    final createdDt = parseTime(created)?.toLocal();
    final createdDate = createdDt != null
        ? formatDate(createdDt)
        : (created.length >= 10 ? created.substring(0, 10) : '');
    Widget meta(IconData icon, String text) => Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.all(3.5),
            decoration: BoxDecoration(
              color: const Color(0xFFF1F5F9),
              borderRadius: BorderRadius.circular(6),
            ),
            child: Icon(icon, size: 14, color: const Color(0xFF64748B)),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              text,
              style: const TextStyle(
                fontSize: 13.5,
                color: Color(0xFF334155),
                height: 1.35,
              ),
            ),
          ),
        ],
      ),
    );
    return Card(
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: const BorderSide(color: Color(0xFFE2E8F0)),
      ),
      color: Colors.white,
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                _pill(
                  isInstall ? 'Lắp đặt thiết bị mới' : 'Bảo trì / sửa chữa',
                  isInstall ? AppColors.primaryDark : AppColors.warning,
                ),
                _pill(serviceStatusLabels[st] ?? st, serviceStatusColor(st)),
                if (isInstall && _quoteKnown)
                  _pill(
                    'Hợp đồng: ${contractStageLabel(_quoteStatus, depositLabel: _quoteDep)}',
                    _stageColor(_quoteStatus),
                  ),
                if (res.isNotEmpty)
                  _pill(resolutionLabels[res] ?? res, AppColors.info),
              ],
            ),
            const SizedBox(height: 12),
            Text(
              title,
              style: const TextStyle(
                fontWeight: FontWeight.w800,
                fontSize: 18,
                color: Color(0xFF0F172A),
                letterSpacing: -0.3,
              ),
            ),
            if (!isInstall && '${r['failureCode'] ?? ''}'.isNotEmpty) ...[
              const SizedBox(height: 6),
              _pill(
                _failureCodeLabels['${r['failureCode']}'] ??
                    '${r['failureCode']}',
                AppColors.textMuted,
              ),
            ],
            const SizedBox(height: 4),
            if (where != null) meta(Icons.location_on_outlined, where),
            if (isInstall && _nodes != null)
              meta(Icons.hub_outlined, '$_nodes node đã chấm trên bản đồ'),
            if (createdDate.isNotEmpty)
              meta(Icons.event_outlined, 'Ngày tạo: $createdDate'),
            if (description.isNotEmpty && description != title) ...[
              const SizedBox(height: 10),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: const Color(0xFFF8FAFC),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: const Color(0xFFE2E8F0)),
                ),
                child: DescriptionWithPhotos(
                  description,
                  style: const TextStyle(
                    fontSize: 13.5,
                    height: 1.4,
                    color: Color(0xFF475569),
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Màu giai đoạn hợp đồng như pill web: xám chưa tạo, cam chờ Owner cọc, xanh đã cọc/nghiệm thu.
Color _stageColor(String? s) => switch (s) {
  null || '' || 'Draft' => AppColors.textMuted,
  'Completed' || 'SignedByOwner' || 'DepositPaid' => AppColors.primaryDark,
  _ => AppColors.warning,
};
