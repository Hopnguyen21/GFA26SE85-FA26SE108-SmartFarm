import '../../core/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../core/providers/farm_provider.dart';
import '../../core/models/models.dart';
import 'device_health_loader.dart';
import 'widgets/device_actions_sheet.dart';
import '../../core/utils/user_error.dart';

/// Tình trạng thiết bị IoT (gateway & node) theo dữ liệu thật của backend.
/// Phát hiện lỗi theo thời gian im lặng (last seen + timeout), không đếm gói rớt vì LoRa mất gói là bình thường.
class DeviceHealthScreen extends StatefulWidget {
  final bool embedded;
  const DeviceHealthScreen({super.key, this.embedded = false});

  @override
  State<DeviceHealthScreen> createState() => _DeviceHealthScreenState();
}

class _DeviceHealthScreenState extends State<DeviceHealthScreen> {
  Future<List<DeviceHealthModel>>? _future;
  final ScrollController _scrollController = ScrollController();
  int _currentPage = 1;
  String _statusFilter = 'ALL'; // ALL | OFFLINE | WARNING | ONLINE
  static const int _pageSize = 10;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _reload();
    });
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  Future<void> _reload() async {
    final f = loadDeviceHealth(context.read<FarmProvider>());
    setState(() {
      _future = f;
    });
    try {
      await f;
    } catch (_) {
      // Lỗi được hiển thị bởi FutureBuilder.
    }
  }

  void _goToPage(int page) {
    setState(() {
      _currentPage = page;
    });
    if (_scrollController.hasClients) {
      _scrollController.animateTo(
        0,
        duration: const Duration(milliseconds: 250),
        curve: Curves.easeOut,
      );
    }
  }

  List<int> _generatePageNumbers(int current, int total) {
    if (total <= 5) {
      return [for (var i = 1; i <= total; i++) i];
    }
    final pages = <int>{};
    pages.add(1);
    pages.add(total);
    pages.add(current);
    if (current > 1) pages.add(current - 1);
    if (current < total) pages.add(current + 1);

    final sorted = pages.toList()..sort();
    final result = <int>[];
    for (var i = 0; i < sorted.length; i++) {
      if (i > 0 && sorted[i] - sorted[i - 1] > 1) {
        result.add(-1); // Dấu "..."
      }
      result.add(sorted[i]);
    }
    return result;
  }

  Widget _buildPaginationControls(
    int currentPage,
    int totalPages,
    int totalCount,
    int fromItem,
    int toItem,
  ) {
    return Column(
      children: [
        Text(
          'Hiển thị $fromItem – $toItem trong tổng số $totalCount thiết bị',
          style: const TextStyle(
            fontSize: 11.5,
            color: Color(0xFF64748B),
            fontWeight: FontWeight.w500,
          ),
        ),
        const SizedBox(height: 10),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            // Nút Trang trước
            IconButton(
              tooltip: 'Trang trước',
              icon: const Icon(Icons.chevron_left_rounded),
              onPressed: currentPage > 1
                  ? () => _goToPage(currentPage - 1)
                  : null,
              style: IconButton.styleFrom(
                backgroundColor: Colors.white,
                foregroundColor: const Color(0xFF0F172A),
                disabledBackgroundColor: const Color(0xFFF1F5F9),
                disabledForegroundColor: const Color(0xFF94A3B8),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(8),
                  side: const BorderSide(color: Color(0xFFE2E8F0)),
                ),
              ),
            ),
            const SizedBox(width: 8),

            // Các nút số trang
            ..._generatePageNumbers(currentPage, totalPages).map((p) {
              if (p == -1) {
                return const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 4),
                  child: Text(
                    '…',
                    style: TextStyle(
                      color: Color(0xFF94A3B8),
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                );
              }
              final isCurrent = p == currentPage;
              return Padding(
                padding: const EdgeInsets.symmetric(horizontal: 3),
                child: SizedBox(
                  width: 38,
                  height: 38,
                  child: FilledButton(
                    onPressed: isCurrent ? null : () => _goToPage(p),
                    style: FilledButton.styleFrom(
                      padding: EdgeInsets.zero,
                      backgroundColor: isCurrent
                          ? const Color(0xFF047857)
                          : Colors.white,
                      foregroundColor: isCurrent
                          ? Colors.white
                          : const Color(0xFF334155),
                      disabledBackgroundColor: const Color(0xFF047857),
                      disabledForegroundColor: Colors.white,
                      elevation: 0,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(8),
                        side: BorderSide(
                          color: isCurrent
                              ? const Color(0xFF047857)
                              : const Color(0xFFE2E8F0),
                        ),
                      ),
                    ),
                    child: Text(
                      '$p',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: isCurrent
                            ? FontWeight.bold
                            : FontWeight.w600,
                      ),
                    ),
                  ),
                ),
              );
            }),

            const SizedBox(width: 8),
            // Nút Trang sau
            IconButton(
              tooltip: 'Trang sau',
              icon: const Icon(Icons.chevron_right_rounded),
              onPressed: currentPage < totalPages
                  ? () => _goToPage(currentPage + 1)
                  : null,
              style: IconButton.styleFrom(
                backgroundColor: Colors.white,
                foregroundColor: const Color(0xFF0F172A),
                disabledBackgroundColor: const Color(0xFFF1F5F9),
                disabledForegroundColor: const Color(0xFF94A3B8),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(8),
                  side: const BorderSide(color: Color(0xFFE2E8F0)),
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final body = FutureBuilder<List<DeviceHealthModel>>(
      future: _future,
      builder: (context, snap) {
        if (_future == null || snap.connectionState != ConnectionState.done) {
          return const Center(
            child: CircularProgressIndicator(color: Color(0xFF10B981)),
          );
        }
        if (snap.hasError) {
          return Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(
                    Icons.cloud_off,
                    size: 36,
                    color: Color(0xFF94A3B8),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Không tải được tình trạng thiết bị: ${userFacingError(snap.error!)}',
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: Color(0xFF64748B)),
                  ),
                  TextButton(onPressed: _reload, child: const Text('Thử lại')),
                ],
              ),
            ),
          );
        }
        final allDevices = snap.data!;
        final online = allDevices
            .where((d) => d.healthStatus == 'ONLINE')
            .length;
        final warning = allDevices
            .where((d) => d.healthStatus == 'WARNING')
            .length;
        final offline = allDevices
            .where((d) => d.healthStatus == 'OFFLINE')
            .length;

        final devices = _statusFilter == 'ALL'
            ? allDevices
            : allDevices
                  .where((d) => d.healthStatus == _statusFilter)
                  .toList();
        final totalCount = devices.length;
        final totalPages = (totalCount / _pageSize).ceil().clamp(1, 9999);
        final currentPage = _currentPage.clamp(1, totalPages);
        final startIndex = (currentPage - 1) * _pageSize;
        final endIndex = (startIndex + _pageSize).clamp(0, totalCount);
        final pagedDevices = devices.isEmpty
            ? <DeviceHealthModel>[]
            : devices.sublist(startIndex, endIndex);

        void toggleFilter(String next) {
          setState(() {
            _statusFilter = _statusFilter == next ? 'ALL' : next;
            _currentPage = 1;
          });
        }

        return RefreshIndicator(
          onRefresh: _reload,
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            controller: _scrollController,
            padding: const EdgeInsets.all(16),
            children: [
              Row(
                children: [
                  Expanded(
                    child: _summaryCard(
                      'TRỰC TUYẾN',
                      online,
                      const Color(0xFF047857),
                      const Color(0xFFECFDF5),
                      Icons.wifi,
                      selected: _statusFilter == 'ONLINE',
                      onTap: () => toggleFilter('ONLINE'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: _summaryCard(
                      'CẢNH BÁO',
                      warning,
                      const Color(0xFFD97706),
                      const Color(0xFFFFFBEB),
                      Icons.signal_wifi_statusbar_connected_no_internet_4,
                      selected: _statusFilter == 'WARNING',
                      onTap: () => toggleFilter('WARNING'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: _summaryCard(
                      'NGOẠI TUYẾN',
                      offline,
                      const Color(0xFFDC2626),
                      const Color(0xFFFEF2F2),
                      Icons.wifi_off,
                      selected: _statusFilter == 'OFFLINE',
                      onTap: () => toggleFilter('OFFLINE'),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    for (final entry in <(String, String)>[
                      ('ALL', 'Tất cả (${allDevices.length})'),
                      ('OFFLINE', 'Ngoại tuyến ($offline)'),
                      ('WARNING', 'Cảnh báo ($warning)'),
                      ('ONLINE', 'Trực tuyến ($online)'),
                    ])
                      Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: ChoiceChip(
                          label: Text(
                            entry.$2,
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: _statusFilter == entry.$1
                                  ? FontWeight.bold
                                  : FontWeight.w500,
                            ),
                          ),
                          selected: _statusFilter == entry.$1,
                          selectedColor: const Color(0xFFD1FAE5),
                          onSelected: (_) => setState(() {
                            _statusFilter = entry.$1;
                            _currentPage = 1;
                          }),
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: const Color(0xFFF0F9FF),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: const Color(0xFFBAE6FD)),
                ),
                child: const Text(
                  'Trạng thái tính theo thời điểm nhận dữ liệu gần nhất so với chu kỳ gửi của từng thiết bị:\n'
                  '• ≤ 3× chu kỳ → TRỰC TUYẾN\n'
                  '• 3–12× chu kỳ → CẢNH BÁO (mất sóng tạm thời)\n'
                  '• > 12× chu kỳ hoặc chưa từng nhận dữ liệu → NGOẠI TUYẾN (cần kiểm tra thực địa)',
                  style: TextStyle(
                    fontSize: 11,
                    color: Color(0xFF0369A1),
                    height: 1.5,
                  ),
                ),
              ),
              const SizedBox(height: 16),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(
                    child: Text(
                      'DANH SÁCH THIẾT BỊ ($totalCount)',
                      style: const TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.bold,
                        color: Color(0xFF64748B),
                        letterSpacing: 0.5,
                      ),
                    ),
                  ),
                  if (totalPages > 1)
                    Text(
                      'Trang $currentPage / $totalPages',
                      style: const TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        color: Color(0xFF047857),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 10),
              if (devices.isEmpty)
                Padding(
                  padding: const EdgeInsets.all(24),
                  child: Text(
                    allDevices.isEmpty
                        ? 'Chưa có gateway hoặc node nào được lắp đặt.'
                        : 'Không có thiết bị nào ở trạng thái đang lọc.',
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: Color(0xFF64748B)),
                  ),
                ),
              ...pagedDevices.map(
                (device) => _DeviceCard(
                  device: device,
                  canManage:
                      device.deviceId != null &&
                      context.read<FarmProvider>().currentRole == 'TECHNICIAN',
                  onChanged: _reload,
                ),
              ),
              if (totalPages > 1) ...[
                const SizedBox(height: 16),
                _buildPaginationControls(
                  currentPage,
                  totalPages,
                  totalCount,
                  startIndex + 1,
                  endIndex,
                ),
                const SizedBox(height: 24),
              ],
            ],
          ),
        );
      },
    );

    if (widget.embedded) {
      return body;
    }

    return Scaffold(
      backgroundColor: AppColors.farmCanvas,
      appBar: AppBar(
        backgroundColor: AppColors.farmCanvas,
        foregroundColor: AppColors.ink,
        elevation: 0,
        title: const Text(
          'Sức Khỏe Thiết Bị IoT',
          style: TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.bold,
            color: AppColors.ink,
          ),
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh, color: AppColors.ink),
            onPressed: _reload,
            tooltip: 'Tải lại từ máy chủ',
          ),
        ],
      ),
      body: body,
    );
  }

  Widget _summaryCard(
    String label,
    int count,
    Color color,
    Color bgColor,
    IconData icon, {
    bool selected = false,
    VoidCallback? onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(16),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 12),
        decoration: BoxDecoration(
          color: bgColor,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: selected ? color : color.withValues(alpha: 0.3),
            width: selected ? 2 : 1,
          ),
          boxShadow: [
            BoxShadow(
              color: color.withValues(alpha: selected ? 0.16 : 0.08),
              blurRadius: 8,
              offset: const Offset(0, 2),
            ),
          ],
        ),
        child: Column(
          children: [
            Container(
              padding: const EdgeInsets.all(6),
              decoration: BoxDecoration(
                color: color.withValues(alpha: 0.12),
                shape: BoxShape.circle,
              ),
              child: Icon(icon, color: color, size: 18),
            ),
            const SizedBox(height: 6),
            Text(
              '$count',
              style: TextStyle(
                fontSize: 22,
                fontWeight: FontWeight.w800,
                color: color,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              label,
              style: TextStyle(
                fontSize: 11,
                color: color,
                fontWeight: FontWeight.bold,
                letterSpacing: 0.3,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _DeviceCard extends StatelessWidget {
  final DeviceHealthModel device;
  final bool
  canManage; // chỉ kỹ thuật viên và chỉ node (gateway không có thao tác này)
  final VoidCallback onChanged;

  const _DeviceCard({
    required this.device,
    this.canManage = false,
    required this.onChanged,
  });

  Color get _statusColor {
    switch (device.healthStatus) {
      case 'ONLINE':
        return const Color(0xFF047857);
      case 'WARNING':
        return const Color(0xFFD97706);
      default:
        return const Color(0xFFDC2626);
    }
  }

  Color get _statusBgColor {
    switch (device.healthStatus) {
      case 'ONLINE':
        return const Color(0xFFECFDF5);
      case 'WARNING':
        return const Color(0xFFFFFBEB);
      default:
        return const Color(0xFFFEF2F2);
    }
  }

  IconData get _deviceIcon {
    switch (device.type) {
      case 'GATEWAY':
        return Icons.router;
      case 'SENSOR_NODE':
        return Icons.sensors;
      default:
        return Icons.electrical_services;
    }
  }

  Color get _batteryColor {
    final pct = device.batteryPercent;
    if (pct == null) return const Color(0xFF64748B);
    if (pct > 60) return const Color(0xFF047857);
    if (pct > 25) return const Color(0xFFD97706);
    return const Color(0xFFDC2626);
  }

  String get _timeoutExplanation {
    final seen = device.lastSeenAt;
    if (seen == null) return 'Chưa nhận được dữ liệu nào từ thiết bị này.';
    final gapSecs = DateTime.now().difference(seen).inSeconds;
    final warningThreshold = device.expectedIntervalSeconds * 3;
    final criticalThreshold = device.expectedIntervalSeconds * 12;
    switch (device.healthStatus) {
      case 'ONLINE':
        return 'Còn ${warningThreshold - gapSecs}s nữa đến ngưỡng cảnh báo';
      case 'WARNING':
        return 'Mất tín hiệu ${device.lastSeenText} (cảnh báo > ${warningThreshold}s, nghiêm trọng > ${criticalThreshold}s)';
      default:
        return 'Mất liên lạc ${device.lastSeenText} – cần kiểm tra thực địa.';
    }
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: device.healthStatus == 'ONLINE'
              ? const Color(0xFFE2E8F0)
              : _statusColor.withValues(alpha: 0.4),
          width: device.healthStatus == 'ONLINE' ? 1 : 1.5,
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.02),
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
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: _statusBgColor,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(_deviceIcon, color: _statusColor, size: 20),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      device.name,
                      style: const TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 13,
                        color: Color(0xFF0F172A),
                      ),
                    ),
                    Text(
                      device.nodeId,
                      style: const TextStyle(
                        fontSize: 11,
                        color: Color(0xFF64748B),
                        fontFamily: 'monospace',
                      ),
                    ),
                  ],
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color: _statusBgColor,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  switch (device.healthStatus) {
                    'ONLINE' => 'Trực tuyến',
                    'WARNING' => 'Cảnh báo',
                    _ => 'Ngoại tuyến',
                  },
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.bold,
                    color: _statusColor,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 16,
            runSpacing: 8,
            children: [
              _stat(Icons.access_time, 'Lần cuối', device.lastSeenText),
              _stat(
                Icons.signal_cellular_alt,
                'RSSI',
                device.signalRssi == null
                    ? '—'
                    : '${device.signalRssi!.toInt()} dBm',
              ),
              _stat(
                Icons.battery_full,
                'Pin',
                device.batteryPercent == null
                    ? '—'
                    : '${device.batteryPercent}%',
                valueColor: _batteryColor,
              ),
              _stat(
                Icons.timer,
                'Chu kỳ',
                '${device.expectedIntervalSeconds}s',
              ),
              if (device.loraAddress != null)
                _stat(
                  Icons.settings_input_antenna_rounded,
                  'LoRa',
                  '#${device.loraAddress}',
                  valueColor: const Color(0xFF0369A1),
                ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            _timeoutExplanation,
            style: TextStyle(fontSize: 11, color: _statusColor),
          ),
          if (canManage)
            Align(
              alignment: Alignment.centerRight,
              child: TextButton.icon(
                onPressed: () => showDeviceActionsSheet(
                  context,
                  device,
                  onChanged: onChanged,
                ),
                icon: const Icon(Icons.tune, size: 18),
                label: const Text('Thao tác kỹ thuật'),
              ),
            ),
        ],
      ),
    );
  }

  Widget _stat(IconData icon, String label, String value, {Color? valueColor}) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 13, color: const Color(0xFF94A3B8)),
        const SizedBox(width: 4),
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              label,
              style: const TextStyle(fontSize: 11, color: Color(0xFF64748B)),
            ),
            Text(
              value,
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.bold,
                color: valueColor ?? const Color(0xFF0F172A),
              ),
            ),
          ],
        ),
      ],
    );
  }
}
