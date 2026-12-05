import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/models/iot_deployment.dart';
import '../../core/services/api_service.dart';
import '../../core/utils/user_error.dart';

const _statusLabels = {
  'HardwarePreparation': 'Đang chuẩn bị',
  'FirmwarePrepared': 'Đã ghi nhận firmware',
  'IdentityVerified': 'Đã xác minh định danh',
  'ConnectivityVerified': 'Đã kiểm tra kết nối',
  'ReadyForDeployment': 'Sẵn sàng triển khai',
  'Faulty': 'Thiết bị lỗi',
  'Maintenance': 'Đang bảo trì',
};

class HardwarePreparationTab extends StatefulWidget {
  const HardwarePreparationTab({super.key});

  @override
  State<HardwarePreparationTab> createState() => _HardwarePreparationTabState();
}

class _HardwarePreparationTabState extends State<HardwarePreparationTab> {
  List<Map<String, dynamic>> _stock = [];
  List<Map<String, dynamic>> _sessions = [];
  List<FirmwareRelease> _releases = [];
  bool _busy = false;
  String? _error;
  String _query = '';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final (stock, sessions, releases) = await (
        DeploymentApi.getTechnicianSpareParts(),
        DeploymentApi.listHardwarePreparations(),
        DeploymentApi.listApprovedFirmwareReleases(),
      ).wait;
      if (!mounted) return;
      setState(() {
        _stock = stock;
        _sessions = sessions;
        _releases = releases;
      });
    } catch (e) {
      if (mounted) setState(() => _error = userFacingError(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _open(
    Map<String, dynamic> item,
    Map<String, dynamic>? existing,
  ) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final session =
          existing ??
          await DeploymentApi.startHardwarePreparation('${item['id']}');
      if (!mounted) return;
      await Navigator.of(context).push<void>(
        MaterialPageRoute(
          builder: (_) => _PreparationDetail(
            item: item,
            initialSession: session,
            releases: _releases,
          ),
        ),
      );
      if (mounted) await _load();
    } catch (e) {
      if (mounted) setState(() => _error = userFacingError(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final query = _query.trim().toLowerCase();
    final items = _stock.where((item) {
      final category = '${item['category'] ?? item['deviceType'] ?? ''}'
          .toLowerCase();
      if (!category.contains('gateway') && !category.contains('node'))
        return false;
      return [
        item['name'],
        item['code'],
        item['serialNumber'],
        item['macAddress'],
      ].whereType<Object>().join(' ').toLowerCase().contains(query);
    });
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(16),
        children: [
          TextField(
            onChanged: (query) => setState(() => _query = query),
            decoration: const InputDecoration(
              labelText: 'Tìm theo tên, mã, serial hoặc MAC',
              prefixIcon: Icon(Icons.search),
            ),
          ),
          const SizedBox(height: 12),
          if (_busy) const LinearProgressIndicator(),
          if (_error case final error?) ...[
            Text(error),
            TextButton(
              onPressed: _busy ? null : _load,
              child: const Text('Thử lại'),
            ),
          ],
          if (!_busy && _error == null && items.isEmpty)
            const Text('Không tìm thấy Gateway hoặc Node trong kho được giao.'),
          for (final item in items)
            Builder(
              builder: (context) {
                final session = _sessions
                    .where((row) => row['hardwareItemId'] == item['id'])
                    .firstOrNull;
                final status = session?['status']?.toString();
                return Card(
                  child: ListTile(
                    title: Text('${item['name'] ?? 'Thiết bị'}'),
                    subtitle: Text(
                      '${item['serialNumber'] ?? item['macAddress'] ?? item['code'] ?? ''}\n${_statusLabels[status] ?? status ?? 'Chưa bắt đầu'}',
                    ),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: _busy ? null : () => _open(item, session),
                  ),
                );
              },
            ),
        ],
      ),
    );
  }
}

class _PreparationDetail extends StatefulWidget {
  final Map<String, dynamic> item;
  final Map<String, dynamic> initialSession;
  final List<FirmwareRelease> releases;

  const _PreparationDetail({
    required this.item,
    required this.initialSession,
    required this.releases,
  });

  @override
  State<_PreparationDetail> createState() => _PreparationDetailState();
}

class _PreparationDetailState extends State<_PreparationDetail> {
  late Map<String, dynamic> _session = widget.initialSession;
  FirmwareRelease? _release;
  bool _busy = false;
  String? _error;
  String get _id => '${_session['id']}';
  bool get _gateway =>
      '${_session['deviceType']}'.toLowerCase().contains('gateway');

  Future<void> _run(Future<void> Function() action) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await action();
    } catch (e) {
      if (mounted) setState(() => _error = userFacingError(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _advance(String status, {String? nodeId}) async {
    final updated = await DeploymentApi.advanceHardwarePreparation(
      _id,
      status,
      nodeId: nodeId,
    );
    if (mounted) setState(() => _session = updated);
  }

  Future<Map<String, dynamic>> _verifiedEnrollment() async {
    final data = await DeploymentApi.getGatewayEnrollmentByHardware(
      '${_session['hardwareItemId']}',
    );
    if (data == null || data['handshakeVerifiedAtUtc'] == null) {
      throw StateError(
        'Chưa nhận được handshake từ Gateway. Kiểm tra kết nối và thử lại.',
      );
    }
    return data;
  }

  Future<void> _recordFirmware(FirmwareRelease release) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Xác nhận đã nạp firmware?'),
        content: Text(
          'Phiên bản ${release.version}. Chỉ xác nhận sau khi đã nạp thành công qua USB.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Hủy'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Xác nhận'),
          ),
        ],
      ),
    );
    if (!mounted || confirmed != true) return;
    await _run(() async {
      final history = await DeploymentApi.listFirmwareInstallations(_id);
      if (!history.any(
        (row) =>
            row['firmwareReleaseId'] == release.id &&
            row['result'] == 'Succeeded',
      )) {
        await DeploymentApi.recordFirmwareInstallation(
          _id,
          firmwareReleaseId: release.id,
        );
      }
      await _advance('FirmwarePrepared');
    });
  }

  @override
  Widget build(BuildContext context) {
    final status = '${_session['status']}';
    final releases = widget.releases.where((release) {
      final target = release.hardwareTarget.toLowerCase();
      return _gateway
          ? target.contains('esp32') && target.contains('gateway')
          : target.contains('nano') || target.contains('node');
    });
    final release = _release;
    final step = switch (status) {
      'HardwarePreparation' => (1, 'Nạp firmware qua USB'),
      'FirmwarePrepared' => (2, 'Xác minh định danh'),
      'IdentityVerified' when _gateway => (3, 'Kiểm tra kết nối'),
      'IdentityVerified' => (3, 'Hoàn tất chuẩn bị Node'),
      'ConnectivityVerified' => (4, 'Hoàn tất chuẩn bị Gateway'),
      _ => null,
    };
    final stepCount = _gateway ? 4 : 3;
    final identifier =
        widget.item['serialNumber'] ??
        widget.item['macAddress'] ??
        widget.item['code'];
    return Scaffold(
      appBar: AppBar(title: const Text('Chuẩn bị phần cứng')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '${widget.item['name'] ?? 'Thiết bị'}',
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                  if (identifier != null) Text('$identifier'),
                  const SizedBox(height: 8),
                  Text(_statusLabels[status] ?? status),
                  if (step != null) ...[
                    const SizedBox(height: 12),
                    Text(
                      'Bước ${step.$1}/$stepCount · ${step.$2}',
                      style: Theme.of(context).textTheme.titleSmall,
                    ),
                    const SizedBox(height: 8),
                    LinearProgressIndicator(
                      value: (step.$1 - 1) / stepCount,
                      semanticsLabel: 'Tiến độ chuẩn bị phần cứng',
                    ),
                  ],
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),
          if (_busy) const LinearProgressIndicator(),
          if (_error case final error?)
            Text(
              error,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          if (status == 'HardwarePreparation') ...[
            const Text(
              'Chọn firmware đã duyệt và nạp qua USB trước khi ghi nhận.',
            ),
            const SizedBox(height: 8),
            if (releases.isEmpty)
              const Text('Chưa có firmware đã duyệt phù hợp với thiết bị này.')
            else
              DropdownButtonFormField<FirmwareRelease>(
                isExpanded: true,
                initialValue: release,
                decoration: const InputDecoration(
                  labelText: 'Phiên bản firmware',
                ),
                items: [
                  for (final item in releases)
                    DropdownMenuItem(
                      value: item,
                      child: Text(
                        '${item.version} · ${item.hardwareTarget}',
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                ],
                onChanged: _busy
                    ? null
                    : (item) => setState(() => _release = item),
              ),
            if (release != null) ...[
              if (release.artifactUrl.isNotEmpty)
                OutlinedButton.icon(
                  onPressed: _busy
                      ? null
                      : () => _run(() async {
                          final url = Uri.parse(
                            ApiService.baseUrl,
                          ).resolve(release.artifactUrl);
                          if (!(url.isScheme('https') ||
                                  url.isScheme('http')) ||
                              !await launchUrl(
                                url,
                                mode: LaunchMode.externalApplication,
                              )) {
                            throw StateError(
                              'Không mở được đường dẫn tải firmware.',
                            );
                          }
                        }),
                  icon: const Icon(Icons.download_outlined),
                  label: const Text('Tải firmware'),
                ),
              FilledButton(
                onPressed: _busy ? null : () => _recordFirmware(release),
                child: const Text('Ghi nhận đã nạp firmware'),
              ),
            ],
          ],
          if (status == 'FirmwarePrepared')
            FilledButton(
              onPressed: _busy
                  ? null
                  : () => _run(() async {
                      if (_gateway) await _verifiedEnrollment();
                      final nodeId =
                          _session['nodeId'] ??
                          widget.item['code'] ??
                          widget.item['serialNumber'];
                      await _advance(
                        'IdentityVerified',
                        nodeId: _gateway ? null : nodeId?.toString(),
                      );
                    }),
              child: Text(
                _gateway
                    ? 'Kiểm tra handshake Gateway'
                    : 'Xác nhận định danh Node',
              ),
            ),
          if (status == 'IdentityVerified' && _gateway)
            FilledButton(
              onPressed: _busy
                  ? null
                  : () => _run(() async {
                      final data = await _verifiedEnrollment();
                      await DeploymentApi.recordHardwareConnectivityCheck(
                        _id,
                        passed: true,
                        evidence:
                            'Bootstrap handshake OK · MAC=${data['macAddress']} · Chip ID=${data['chipId']}',
                      );
                      await _advance('ConnectivityVerified');
                    }),
              child: const Text('Ghi nhận kiểm tra kết nối'),
            ),
          if (status == 'ConnectivityVerified' ||
              (status == 'IdentityVerified' && !_gateway))
            FilledButton(
              onPressed: _busy
                  ? null
                  : () => _run(() => _advance('ReadyForDeployment')),
              child: const Text('Sẵn sàng triển khai'),
            ),
        ],
      ),
    );
  }
}
