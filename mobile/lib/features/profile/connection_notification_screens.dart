import '../../core/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:provider/provider.dart';
import '../../core/models/iot_deployment.dart';
import '../../core/providers/farm_provider.dart';
import '../../core/services/api_service.dart';
import '../../core/services/push_notification_service.dart';
import '../../core/utils/user_error.dart';

class GatewayMqttState {
  final IotGateway gateway;
  final bool? connected; // null = không lấy được
  final String? error;
  final DateTime checkedAt;
  GatewayMqttState(this.gateway, this.connected, this.error, this.checkedAt);
}

/// Trạng thái MQTT lấy từ backend (GET /gateways/{id}/mqtt-status). App không kết nối trực tiếp tới broker.
class MqttStatusScreen extends StatefulWidget {
  const MqttStatusScreen({super.key});

  @override
  State<MqttStatusScreen> createState() => _MqttStatusScreenState();
}

class _MqttStatusScreenState extends State<MqttStatusScreen> {
  List<GatewayMqttState> _states = [];
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _load();
    });
  }

  Future<void> _load() async {
    final provider = Provider.of<FarmProvider>(context, listen: false);
    if (provider.currentRole != 'OWNER' &&
        provider.currentRole != 'TECHNICIAN') {
      setState(() {
        _loading = false;
        _error =
            'Bạn không có quyền xem trạng thái MQTT (Yêu cầu tài khoản Chủ trang trại hoặc Kỹ thuật viên).';
      });
      return;
    }
    final farmId = provider.selectedFarmId.isNotEmpty
        ? provider.selectedFarmId
        : (provider.farms.isNotEmpty ? provider.farms.first.farmId : '');
    if (farmId.isEmpty) {
      setState(() {
        _loading = false;
        _error = provider.currentRole == 'TECHNICIAN'
            ? 'Chưa có trang trại được phân công để kiểm tra MQTT. Bạn có thể kiểm tra trực tiếp từng Gateway trong mục Công cụ Gateway.'
            : 'Chưa chọn trang trại.';
      });
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final gateways = await DeploymentApi.getFarmGateways(farmId);
      final states = await Future.wait(
        gateways.map((g) async {
          try {
            final r = await SupportApi.getGatewayMqttStatus(g.gatewayId);
            return GatewayMqttState(
              g,
              r['mqttConnected'] == true,
              null,
              DateTime.now(),
            );
          } catch (e) {
            final msg = userFacingError(e);
            final is403 =
                msg.contains('403') || msg.toLowerCase().contains('forbidden');
            return GatewayMqttState(
              g,
              null,
              is403 ? 'Tài khoản không có quyền xem trạng thái kết nối này.' : msg,
              DateTime.now(),
            );
          }
        }),
      );
      if (mounted) setState(() => _states = states);
    } catch (e) {
      if (mounted) {
        final msg = userFacingError(e);
        final is403 =
            msg.contains('403') || msg.toLowerCase().contains('forbidden');
        setState(
          () => _error = is403
              ? 'Bạn không có quyền xem trạng thái kết nối thiết bị (chỉ dành cho Chủ trang trại hoặc Kỹ thuật viên).'
              : msg,
        );
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  String _hhmmss(DateTime t) =>
      '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}:${t.second.toString().padLeft(2, '0')}';

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.farmCanvas,
      appBar: AppBar(
        backgroundColor: AppColors.farmCanvas,
        foregroundColor: AppColors.ink,
        elevation: 0,
        title: const Text(
          'Trạng Thái Kết Nối Thiết Bị',
          style: TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.bold,
            color: AppColors.ink,
          ),
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh),
            tooltip: 'Làm mới',
            onPressed: _loading ? null : _load,
          ),
        ],
      ),
      body: _loading
          ? const Center(
              child: CircularProgressIndicator(color: Color(0xFF10B981)),
            )
          : _error != null
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      _error!,
                      textAlign: TextAlign.center,
                      style: const TextStyle(color: Color(0xFFDC2626)),
                    ),
                    const SizedBox(height: 12),
                    OutlinedButton(
                      onPressed: _load,
                      child: const Text('Thử lại'),
                    ),
                  ],
                ),
              ),
            )
          : RefreshIndicator(
              onRefresh: _load,
              child: _states.isEmpty
                  ? ListView(
                      physics: const AlwaysScrollableScrollPhysics(),
                      children: const [
                        SizedBox(height: 120),
                        Center(
                          child: Text('Trang trại này chưa có gateway nào.'),
                        ),
                      ],
                    )
                  : ListView.separated(
                      physics: const AlwaysScrollableScrollPhysics(),
                      padding: const EdgeInsets.all(16),
                      itemCount: _states.length,
                      separatorBuilder: (_, _) => const SizedBox(height: 10),
                      itemBuilder: (_, i) {
                        final s = _states[i];
                        final (label, color) = s.connected == null
                            ? ('Không xác định', const Color(0xFFD97706))
                            : s.connected!
                            ? ('Đang kết nối', const Color(0xFF047857))
                            : ('Mất kết nối', const Color(0xFFDC2626));
                        return Container(
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(
                              color: color.withValues(alpha: 0.3),
                              width: 1,
                            ),
                            boxShadow: [
                              BoxShadow(
                                color: Colors.black.withValues(alpha: 0.03),
                                blurRadius: 8,
                                offset: const Offset(0, 2),
                              ),
                            ],
                          ),
                          child: Padding(
                            padding: const EdgeInsets.all(14),
                            child: Row(
                              children: [
                                Container(
                                  width: 40,
                                  height: 40,
                                  decoration: BoxDecoration(
                                    color: color.withValues(alpha: 0.1),
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                  child: Icon(
                                    Icons.wifi,
                                    color: color,
                                    size: 20,
                                  ),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        s.gateway.gatewaySerial.isEmpty
                                            ? s.gateway.macAddress
                                            : s.gateway.gatewaySerial,
                                        style: const TextStyle(
                                          fontWeight: FontWeight.bold,
                                          fontSize: 14,
                                          color: Color(0xFF0F172A),
                                        ),
                                      ),
                                      const SizedBox(height: 3),
                                      Text(
                                        '${s.error ?? label} · cập nhật ${_hhmmss(s.checkedAt)}',
                                        style: const TextStyle(
                                          fontSize: 11.5,
                                          color: Color(0xFF64748B),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                    vertical: 3,
                                  ),
                                  decoration: BoxDecoration(
                                    color: color.withValues(alpha: 0.1),
                                    borderRadius: BorderRadius.circular(8),
                                    border: Border.all(
                                      color: color.withValues(alpha: 0.3),
                                      width: 0.8,
                                    ),
                                  ),
                                  child: Text(
                                    label,
                                    style: TextStyle(
                                      color: color,
                                      fontWeight: FontWeight.bold,
                                      fontSize: 11,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
            ),
    );
  }
}

/// Cài đặt thông báo. Backend hiện chỉ có hộp thư thông báo trong ứng dụng; chưa có dịch vụ Push/SMS
/// và chưa có API lưu tuỳ chọn, nên các tuỳ chọn đó được hiển thị là chưa khả dụng (không giả lập đã bật).
class NotificationSettingsScreen extends StatelessWidget {
  const NotificationSettingsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.farmCanvas,
      appBar: AppBar(
        backgroundColor: AppColors.farmCanvas,
        foregroundColor: AppColors.ink,
        elevation: 0,
        title: const Text(
          'Cài Đặt Thông Báo',
          style: TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.bold,
            color: AppColors.ink,
          ),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Container(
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
              children: const [
                ListTile(
                  leading: CircleAvatar(
                    backgroundColor: Color(0xFFECFDF5),
                    child: Icon(
                      Icons.notifications_active,
                      color: Color(0xFF047857),
                      size: 20,
                    ),
                  ),
                  title: Text(
                    'Thông báo trong ứng dụng',
                    style: TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 13.5,
                    ),
                  ),
                  subtitle: Text(
                    'Đang hoạt động: nhận từ máy chủ (mục Cảnh báo & Thông báo).',
                    style: TextStyle(fontSize: 11.5),
                  ),
                ),
                Divider(height: 1, indent: 16, endIndent: 16),
                _PushNotificationToggleTile(),
                Divider(height: 1, indent: 16, endIndent: 16),
                _TestNotificationTile(),
              ],
            ),
          ),
          const SizedBox(height: 14),
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: 4),
            child: Text(
              'Ghi chú hệ thống: Tuỳ chọn thông báo thời gian thực được đồng bộ trực tiếp từ máy chủ SmartFarm Core.',
              style: TextStyle(
                fontSize: 11.5,
                color: Color(0xFF64748B),
                height: 1.4,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _PushNotificationToggleTile extends StatefulWidget {
  const _PushNotificationToggleTile();

  @override
  State<_PushNotificationToggleTile> createState() =>
      _PushNotificationToggleTileState();
}

class _PushNotificationToggleTileState
    extends State<_PushNotificationToggleTile> {
  bool _enabled = true;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    PushNotificationService.isPushEnabled().then((v) {
      if (mounted) setState(() => _enabled = v);
    });
  }

  @override
  Widget build(BuildContext context) {
    return ListTile(
      leading: CircleAvatar(
        backgroundColor: _enabled
            ? const Color(0xFFECFDF5)
            : const Color(0xFFF1F5F9),
        child: Icon(
          Icons.notifications_active_outlined,
          color: _enabled ? const Color(0xFF047857) : const Color(0xFF64748B),
          size: 20,
        ),
      ),
      title: const Text(
        'Thông báo trên thanh trạng thái',
        style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13.5),
      ),
      subtitle: Text(
        _enabled
            ? (!kIsWeb && defaultTargetPlatform == TargetPlatform.android
                  ? 'Đang bật. Android kiểm tra thông báo khi khóa màn hình hoặc chạy nền nếu hệ điều hành cho phép.'
                  : 'Đang bật. Thông báo được kiểm tra khi ứng dụng đang mở.')
            : 'Đang tắt: chỉ xem thông báo trong mục Chuông của ứng dụng.',
        style: const TextStyle(fontSize: 11.5),
      ),
      trailing: Switch(
        value: _enabled,
        onChanged: _busy
            ? null
            : (v) async {
                setState(() {
                  _enabled = v;
                  _busy = true;
                });
                await PushNotificationService.setPushEnabled(v);
                if (mounted) setState(() => _busy = false);
              },
      ),
    );
  }
}

class _TestNotificationTile extends StatelessWidget {
  const _TestNotificationTile();

  @override
  Widget build(BuildContext context) {
    return Material(
      type: MaterialType.transparency,
      child: ListTile(
        leading: const CircleAvatar(
          backgroundColor: Color(0xFFEFF6FF),
          child: Icon(
            Icons.notification_add_outlined,
            color: Color(0xFF2563EB),
            size: 20,
          ),
        ),
        title: const Text(
          'Gửi thông báo thử nghiệm',
          style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13.5),
        ),
        subtitle: const Text(
          'Kiểm tra nhanh quyền & kênh thông báo trên thanh trạng thái.',
          style: TextStyle(fontSize: 11.5),
        ),
        trailing: const Icon(Icons.chevron_right, color: Color(0xFF94A3B8)),
        onTap: () async {
          final sent = await PushNotificationService.showLocalAlert(
            title: 'Kiểm tra thông báo SmartFarm',
            body:
                'Thông báo cảnh báo trên thanh trạng thái đang hoạt động bình thường.',
          );
          if (context.mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text(
                  sent
                      ? 'Đã gửi yêu cầu hiển thị thông báo thử.'
                      : 'Không gửi được thông báo thử. Hãy kiểm tra quyền thông báo của ứng dụng.',
                ),
                duration: const Duration(seconds: 2),
              ),
            );
          }
        },
      ),
    );
  }
}
