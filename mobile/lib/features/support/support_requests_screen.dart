import '../../core/theme/app_theme.dart';
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import '../../core/services/photo_upload.dart';
import '../../core/services/recoverable_photo_picker.dart';
import '../../core/utils/description_photos.dart';
import '../../core/widgets/photo_strip.dart';
import 'quotation_editor.dart';
import 'acceptance_report.dart';
import 'acceptance_report_flow.dart';
import 'estimate_snapshot_dialog.dart';
import 'package:provider/provider.dart';
import '../../core/models/models.dart';
import '../../core/providers/farm_provider.dart';
import '../../core/models/iot_deployment.dart';
import '../../core/services/api_service.dart';
import '../../core/services/app_role.dart';
import '../../core/widgets/paged_list.dart';
import '../../core/widgets/state_views.dart';
import 'service_board_logic.dart';
import 'service_request_payos_sheet.dart';
import '../../core/utils/user_error.dart';
import 'technician_maintenance_screen.dart'
    show serviceStatusLabels, serviceStatusColor, serviceStatusOf;

/// Nội dung form đang soạn: giữ lại khi chưa gửi được (chạm ra ngoài, lỗi mạng, bị chặn...). Bấm "Huỷ" thì bỏ.
class _SupportDraft {
  final String zoneId;
  final String? deploymentId;
  final String type;
  final String code;
  final String title;
  final String description;
  final List<String> photos;

  /// Ảnh chưa tải lên được.
  final List<PreparedPhoto> pending;
  const _SupportDraft({
    required this.zoneId,
    required this.deploymentId,
    required this.type,
    required this.code,
    required this.title,
    required this.description,
    required this.photos,
    required this.pending,
  });
}

/// Hỗ trợ kỹ thuật cho Farm Owner: danh sách và tạo yêu cầu bảo trì thiết bị
/// (GET /api/v1/service-requests, POST /api/v1/farms/{farmId}/service-requests).
///
/// Mở từ Zone Detail: truyền [zone] để chỉ hiển thị yêu cầu CỦA Zone đó và khóa form tạo vào đúng Zone (không chọn được Zone khác).
/// Mở từ Trang chủ/Hồ sơ (không có [zone]): màn tổng hợp toàn Farm. Khác với yêu cầu triển khai IoT, hợp đồng và khấu hao.
class SupportRequestsScreen extends StatefulWidget {
  final ZoneModel? zone;
  final bool openCreateForm;
  final String? maintenanceDevice;
  final String? maintenanceDeviceId;
  final String? expansionContractNumber;
  final VoidCallback? onRequestCreated;
  const SupportRequestsScreen({
    super.key,
    this.zone,
    this.openCreateForm = false,
    this.maintenanceDevice,
    this.maintenanceDeviceId,
    this.expansionContractNumber,
    this.onRequestCreated,
  });

  @override
  State<SupportRequestsScreen> createState() => _SupportRequestsScreenState();
}

class _SupportRequestsScreenState extends State<SupportRequestsScreen> {
  List<Map<String, dynamic>> _requests = [];
  int _gen = 0; // đổi sau mỗi lần tải để thẻ đọc lại báo giá/triển khai
  bool _loading = true;
  String? _error;
  _SupportDraft? _draft;
  String _statusFilter = 'ALL'; // ALL | ACTIVE | CLOSED

  static const _failureCodes = kServiceFailureCodes;

  /// Các mã sự cố cụ thể (chỉ dùng khi loại yêu cầu là Bảo trì).
  static const _incidentCodes = <String>[
    'SENSOR_OFFLINE',
    'SENSOR_INACCURATE',
    'ACTUATOR_FAULT',
    'GATEWAY_OFFLINE',
    'OTHER',
  ];

  @override
  void initState() {
    super.initState();
    _load();
    if (widget.openCreateForm) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _canCreate) _create();
      });
    }
  }

  bool get _canCreate =>
      ApiService.appRole == AppRole.farmOwner ||
      (!ApiService.isAuthenticated &&
          context.read<FarmProvider>().currentRole == 'OWNER');

  Future<void> _load() async {
    if (!mounted) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final all = await SupportApi.getServiceRequests();
      final zone = widget.zone;
      final list = zone == null
          ? all
          : [
              for (final r in all)
                if ('${r['zoneId']}'.toLowerCase() == zone.zoneId.toLowerCase())
                  r,
            ];
      if (mounted)
        setState(() {
          _requests = list;
          _gen++;
        });
    } catch (e) {
      if (mounted) setState(() => _error = userFacingError(e));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  String _zoneNameOf(Map<String, dynamic> r) {
    final id = '${r['zoneId'] ?? ''}'.toLowerCase();
    final z = Provider.of<FarmProvider>(
      context,
      listen: false,
    ).allZones.where((z) => z.zoneId.toLowerCase() == id).firstOrNull;
    return z == null ? '' : '${z.name} · ${z.farmName}';
  }

  bool _creating = false;

  Future<void> _create() async {
    if (!_canCreate || _creating) return;
    _creating = true;
    try {
      await _createInternal();
    } finally {
      _creating = false;
    }
  }

  Future<void> _createInternal() async {
    final locked = widget.zone;
    final zones = locked != null
        ? [locked]
        : Provider.of<FarmProvider>(context, listen: false).allZones;
    if (zones.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Chưa có khu vực (Zone) nào để tạo yêu cầu.'),
        ),
      );
      return;
    }
    final saved = zones.any((z) => z.zoneId == _draft?.zoneId) ? _draft : null;
    var zoneId = saved?.zoneId ?? zones.first.zoneId;
    String? deploymentId;
    List<DeploymentRequest> deployments = [];
    try {
      deployments = await DeploymentApi.getOwnerDeploymentRequests();
    } catch (_) {
      // Không tải được danh sách: vẫn tạo được yêu cầu không liên kết.
    }
    if (!mounted) return;
    if (deployments.any(
      (d) => d.zoneId == zoneId && d.requestId == saved?.deploymentId,
    )) {
      deploymentId = saved!.deploymentId;
    }
    final device = widget.maintenanceDevice;
    var type = saved?.type ?? (device == null ? 'INSTALLATION' : 'MAINTENANCE');
    var code = saved?.code ?? (device == null ? _incidentCodes.first : 'OTHER');
    String zoneNameOf(String id) =>
        zones.where((z) => z.zoneId == id).firstOrNull?.name ??
        zones.first.name;
    final contractNumber = widget.expansionContractNumber;
    String defaultTitle(String name) => contractNumber != null
        ? 'Yêu cầu mở rộng hợp đồng cho $name'
        : 'Khảo sát & báo giá thiết bị IoT cho $name';
    String defaultDescription(String name) => contractNumber != null
        ? 'Đề nghị khảo sát và báo giá mở rộng hợp đồng $contractNumber cho Zone $name.'
        : 'Đề nghị khảo sát và thống nhất thiết bị cần lắp đặt/bổ sung cho $name.';
    final title = TextEditingController(
      text:
          saved?.title ??
          (device == null
              ? defaultTitle(zoneNameOf(zoneId))
              : 'Kiểm tra và bảo trì thiết bị $device'),
    );
    final description = TextEditingController(
      text:
          saved?.description ??
          (device == null
              ? defaultDescription(zoneNameOf(zoneId))
              : 'Đề nghị kiểm tra tình trạng và tư vấn bảo trì, sửa chữa thiết bị $device.'),
    );
    // Dùng chung với bản nháp: ảnh tải xong sau khi hộp thoại đã đóng vẫn không mất.
    final photos = saved?.photos ?? <String>[];
    final pending = saved?.pending ?? <PreparedPhoto>[];
    // Backend chỉ có failureCode + description: tiêu đề đưa vào đầu mô tả để kỹ thuật viên thấy, link ảnh ở cuối.
    String composed() => composeWithPhotos(
      '${title.text.trim()}\n\n${description.text.trim()}',
      photos,
    );
    String? photoError;
    var isUploadingImage = false;
    var recoveryChecked = false;
    final photoOwner = 'support:${locked?.zoneId ?? 'all'}';
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setLocal) {
          // Khoá nút "Gửi" khi đang xử lý ảnh, để ảnh không bị gửi thiếu.
          Future<void> runPhotoTask(Future<void> Function() task) async {
            if (isUploadingImage) return;
            setLocal(() {
              isUploadingImage = true;
              photoError = null;
            });
            try {
              await task();
            } catch (e) {
              photoError = 'Tải ảnh thất bại: ${userFacingError(e)}';
            } finally {
              if (context.mounted) {
                setLocal(() => isUploadingImage = false);
              }
            }
          }

          Future<void> attachPhoto(Future<XFile?> Function() source) =>
              runPhotoTask(() async {
                final file = await source();
                if (file == null) return;
                final photo = await PreparedPhoto.fromFile(file);
                try {
                  photos.add(await photo.upload('service_requests'));
                } catch (_) {
                  pending.add(photo);
                  rethrow;
                }
              });

          Future<void> retryPending() => runPhotoTask(() async {
            while (pending.isNotEmpty) {
              final photo = pending.first;
              photos.add(await photo.upload('service_requests'));
              pending.remove(photo);
            }
          });

          Future<void> pickOrCapturePhoto(bool isCamera) => attachPhoto(
            () => RecoverablePhotoPicker.pick(
              owner: photoOwner,
              source: isCamera ? ImageSource.camera : ImageSource.gallery,
            ),
          );

          if (!recoveryChecked) {
            recoveryChecked = true;
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (context.mounted) {
                attachPhoto(() => RecoverablePhotoPicker.recover(photoOwner));
              }
            });
          }

          // Yêu cầu lắp đặt mới lưu vào ghi chú triển khai (1000 ký tự); còn lại là mô tả phiếu (2000).
          final limit = type == 'INSTALLATION' && deploymentId == null
              ? 1000
              : 2000;
          final length = composed().length;
          final tooLong = length > limit;

          // Đang tải ảnh thì không đóng bằng cách chạm ra ngoài/nút Back, tránh mở lại và gửi khi ảnh chưa tới.
          return PopScope(
            canPop: !isUploadingImage,
            child: AlertDialog(
              insetPadding: const EdgeInsets.symmetric(
                horizontal: 12,
                vertical: 20,
              ),
              constraints: const BoxConstraints(maxWidth: 600),
              contentPadding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
              title: const Text('Tạo yêu cầu hỗ trợ'),
              content: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  spacing: 10,
                  children: [
                    if (locked != null)
                      Align(
                        alignment: Alignment.centerLeft,
                        child: Text(
                          '${locked.farmName} · ${locked.name}',
                          style: const TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      )
                    else
                      DropdownButtonFormField<String>(
                        initialValue: zoneId,
                        isExpanded: true,
                        decoration: const InputDecoration(labelText: 'Khu vực'),
                        items: [
                          for (final z in zones)
                            DropdownMenuItem(
                              value: z.zoneId,
                              child: Text(
                                '${z.farmName} · ${z.name}',
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                        ],
                        onChanged: (v) => setLocal(() {
                          final oldName = zoneNameOf(zoneId);
                          zoneId = v ?? zoneId;
                          // Nội dung gợi ý chưa bị sửa thì đổi theo Zone mới chọn.
                          if (title.text == defaultTitle(oldName)) {
                            title.text = defaultTitle(zoneNameOf(zoneId));
                          }
                          if (description.text == defaultDescription(oldName)) {
                            description.text = defaultDescription(
                              zoneNameOf(zoneId),
                            );
                          }
                          deploymentId = null;
                        }),
                      ),
                    DropdownButtonFormField<String?>(
                      key: ValueKey('dep-$zoneId'),
                      initialValue: deploymentId,
                      isExpanded: true,
                      decoration: const InputDecoration(
                        labelText: 'Liên kết yêu cầu triển khai (tuỳ chọn)',
                      ),
                      items: [
                        const DropdownMenuItem<String?>(
                          value: null,
                          child: Text('Không liên kết'),
                        ),
                        for (final (i, d)
                            in deployments
                                .where((d) => d.zoneId == zoneId)
                                .indexed)
                          DropdownMenuItem<String?>(
                            value: d.requestId,
                            child: Text(
                              'Yêu cầu lắp đặt IoT ${i + 1} · ${deploymentStatusLabels[d.status] ?? d.status}',
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                      ],
                      onChanged: (v) => setLocal(() => deploymentId = v),
                    ),
                    DropdownButtonFormField<String>(
                      key: ValueKey('type-$zoneId'),
                      initialValue: type,
                      isExpanded: true,
                      decoration: const InputDecoration(
                        labelText: 'Loại yêu cầu *',
                      ),
                      items: [
                        DropdownMenuItem(
                          value: 'INSTALLATION',

                          child: Text(
                            'Lắp đặt / bổ sung thiết bị',
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        const DropdownMenuItem(
                          value: 'MAINTENANCE',
                          child: Text('Bảo trì & sửa chữa thiết bị'),
                        ),
                      ],
                      onChanged: (v) => setLocal(() => type = v ?? type),
                    ),
                    if (type == 'MAINTENANCE')
                      DropdownButtonFormField<String>(
                        initialValue: code,
                        isExpanded: true,
                        decoration: const InputDecoration(
                          labelText: 'Loại sự cố',
                        ),
                        items: [
                          for (final k in _incidentCodes)
                            DropdownMenuItem(
                              value: k,
                              child: Text(_failureCodes[k]!),
                            ),
                        ],
                        onChanged: (v) => setLocal(() => code = v ?? code),
                      ),
                    TextField(
                      controller: title,
                      onChanged: (_) => setLocal(() {}),
                      maxLength: 150,
                      decoration: const InputDecoration(
                        labelText: 'Tiêu đề yêu cầu *',
                      ),
                    ),
                    TextField(
                      controller: description,
                      onChanged: (_) => setLocal(() {}),
                      maxLines: 3,
                      decoration: const InputDecoration(
                        labelText: 'Mô tả chi tiết *',
                      ),
                    ),
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      children: [
                        OutlinedButton.icon(
                          style: OutlinedButton.styleFrom(
                            foregroundColor: const Color(0xFF0F766E),
                            side: const BorderSide(color: Color(0xFF0F766E)),
                          ),
                          onPressed: isUploadingImage
                              ? null
                              : () => pickOrCapturePhoto(true),
                          icon: isUploadingImage
                              ? const SizedBox(
                                  width: 14,
                                  height: 14,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                  ),
                                )
                              : const Icon(
                                  Icons.photo_camera_outlined,
                                  size: 16,
                                ),
                          label: const Text(
                            'Chụp ảnh',
                            style: TextStyle(fontSize: 12),
                          ),
                        ),
                        OutlinedButton.icon(
                          style: OutlinedButton.styleFrom(
                            foregroundColor: const Color(0xFF0F766E),
                            side: const BorderSide(color: Color(0xFF0F766E)),
                          ),
                          onPressed: isUploadingImage
                              ? null
                              : () => pickOrCapturePhoto(false),
                          icon: const Icon(
                            Icons.add_photo_alternate_outlined,
                            size: 16,
                          ),
                          label: const Text(
                            'Chọn ảnh',
                            style: TextStyle(fontSize: 12),
                          ),
                        ),
                      ],
                    ),
                    if (photos.isNotEmpty || pending.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: Align(
                          alignment: Alignment.centerLeft,
                          child: PhotoStrip(
                            urls: photos,
                            pending: [for (final photo in pending) photo.bytes],
                            onRemove: isUploadingImage
                                ? null
                                : (i) => setLocal(() => photos.removeAt(i)),
                            onRemovePending: isUploadingImage
                                ? null
                                : (i) => setLocal(() => pending.removeAt(i)),
                          ),
                        ),
                      ),
                    if (pending.isNotEmpty)
                      Wrap(
                        spacing: 8,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(
                            '${pending.length} ảnh chưa tải lên: thử lại hoặc xoá trước khi gửi',
                            style: const TextStyle(
                              fontSize: 12,
                              color: Color(0xFF92400E),
                            ),
                          ),
                          TextButton.icon(
                            onPressed: isUploadingImage ? null : retryPending,
                            icon: const Icon(
                              Icons.cloud_upload_outlined,
                              size: 16,
                            ),
                            label: const Text('Thử tải lại'),
                          ),
                        ],
                      ),
                    if (photoError != null)
                      Text(
                        photoError!,
                        style: const TextStyle(
                          fontSize: 12,
                          color: Color(0xFFDC2626),
                        ),
                      ),
                    if (tooLong)
                      Text(
                        'Nội dung quá dài: $length/$limit ký tự (tính cả link ảnh). Hãy rút gọn mô tả hoặc bỏ bớt ảnh.',
                        style: const TextStyle(
                          fontSize: 12,
                          color: Color(0xFFDC2626),
                        ),
                      ),
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: isUploadingImage
                      ? null
                      : () => Navigator.pop(context, false),
                  child: const Text('Huỷ'),
                ),
                FilledButton(
                  onPressed: isUploadingImage || pending.isNotEmpty || tooLong
                      ? null
                      : () => Navigator.pop(context, true),
                  child: Text(isUploadingImage ? 'Đang tải ảnh...' : 'Gửi'),
                ),
              ],
            ),
          );
        },
      ),
    );
    final bodyText = description.text.trim();
    final titleText = title.text.trim();
    if (ok == false) {
      _draft = null;
      return;
    }
    final draft = _SupportDraft(
      zoneId: zoneId,
      deploymentId: deploymentId,
      type: type,
      code: code,
      title: title.text,
      description: description.text,
      photos: photos,
      pending: pending,
    );
    _draft = draft;
    // Không dispose controller ở đây: hộp thoại đã pop nhưng hiệu ứng đóng vẫn dựng lại ô nhập; dispose sớm gây lỗi
    // "Assertion failed ... _dependents.isEmpty" (màn đỏ). Controller nhỏ, tự được thu gom.
    if (ok != true || !mounted) return;
    if (titleText.isEmpty || bodyText.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Cần nhập tiêu đề và mô tả chi tiết.')),
      );
      return;
    }
    final text = composed();
    var sent = false;
    _draft = null; // đang gửi; khôi phục ở finally nếu không thành công
    try {
      // Lắp đặt / bổ sung thiết bị mà KHÔNG liên kết một yêu cầu triển khai có sẵn: tạo YÊU CẦU TRIỂN KHAI MỚI cho Zone (đi đủ luồng
      // khảo sát → báo giá → ký cọc → gắn Node). Không tạo phiếu rời: backend sẽ gắn phiếu vào đợt cũ đã hoàn tất và đánh dấu thiết bị
      // đang chạy là cần bảo trì, rồi không gắn Node được vì đợt cũ không còn ở trạng thái đang lắp đặt.
      if (type == 'INSTALLATION' && deploymentId == null) {
        final running = deployments.where(
          (d) => d.zoneId == zoneId && deploymentRequestIsRunning(d.status),
        );
        if (running.isNotEmpty) {
          if (!mounted) return;
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text(
                'Zone này đang có một yêu cầu lắp đặt chưa hoàn tất. Chờ kỹ thuật viên hoàn tất lắp đặt rồi mới yêu cầu mua thêm thiết bị.',
              ),
            ),
          );
          return;
        }
        // Hợp đồng dịch vụ của Zone phải còn hạn (Zone chưa có hợp đồng nào thì là lần lắp đầu, không chặn).
        // Không tải được danh sách hợp đồng thì không chặn: backend vẫn là nơi quyết định yêu cầu có hợp lệ không.
        try {
          final contracts = await ContractApi.getZoneContracts(zoneId: zoneId);
          final blocked = zoneContractBlockReason(contracts, DateTime.now());
          if (blocked != null) {
            if (!mounted) return;
            ScaffoldMessenger.of(
              context,
            ).showSnackBar(SnackBar(content: Text(blocked)));
            return;
          }
        } catch (_) {}
        await DeploymentApi.submitDeploymentRequestWithEstimate(
          zoneId,
          notes: text,
        );
        sent = true;
        widget.onRequestCreated?.call();
        await _load();
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text(
                'Đã gửi yêu cầu lắp đặt mới. Kỹ thuật viên sẽ khảo sát và lập báo giá.',
              ),
            ),
          );
        }
        return;
      }
      // Bảo trì chỉ nhận khi hợp đồng dịch vụ của Zone còn hạn (backend cũng kiểm tra; đây là báo sớm trước khi gửi).
      if (type == 'MAINTENANCE') {
        try {
          final contracts = await ContractApi.getZoneContracts(zoneId: zoneId);
          final blocked = zoneContractBlockReason(
            contracts,
            DateTime.now(),
            action: 'gửi yêu cầu bảo trì',
          );
          if (blocked != null) {
            if (!mounted) return;
            ScaffoldMessenger.of(
              context,
            ).showSnackBar(SnackBar(content: Text(blocked)));
            return;
          }
        } catch (_) {}
      }
      final farmId =
          zones.where((z) => z.zoneId == zoneId).firstOrNull?.farmId ??
          zones.first.farmId;
      // Bảo trì: Zone có nhiều thiết bị thì phải chọn thiết bị cần bảo trì (backend không đoán thiết bị nữa).
      String? deviceId;
      if (type == 'MAINTENANCE' && zoneId == widget.zone?.zoneId) {
        deviceId = widget.maintenanceDeviceId;
      }
      if (type == 'MAINTENANCE' && deviceId == null) {
        List<Map<String, dynamic>> zoneDevices = const [];
        try {
          zoneDevices = await SupportApi.listZoneDevices(zoneId);
        } catch (_) {}
        if (zoneDevices.length > 1) {
          if (!mounted) return;
          deviceId = await showDialog<String>(
            context: context,
            builder: (ctx) => SimpleDialog(
              title: const Text('Chọn thiết bị cần bảo trì'),
              children: [
                for (final d in zoneDevices)
                  SimpleDialogOption(
                    key: ValueKey('maint-device-${d['deviceId']}'),
                    onPressed: () => Navigator.pop(ctx, '${d['deviceId']}'),
                    child: Text(
                      '${d['hardwareAddress']} · ${displayDeviceType('${d['deviceType'] ?? ''}')} · ${displayDeviceStatus('${d['status'] ?? ''}')}',
                    ),
                  ),
              ],
            ),
          );
          if (deviceId == null) return;
        }
      }
      await SupportApi.createServiceRequest(
        farmId: farmId,
        zoneId: zoneId,
        failureCode: type == 'INSTALLATION' ? 'NEW_INSTALL' : code,
        description: text,
        deploymentRequestId: deploymentId,
        deviceId: deviceId,
      );
      sent = true;
      widget.onRequestCreated?.call();
      if (mounted) await _load();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Tạo yêu cầu thất bại: ${userFacingError(e)}'),
          ),
        );
      }
    } finally {
      if (!sent) _draft = draft;
    }
  }

  @override
  Widget build(BuildContext context) {
    final canCreate = _canCreate;
    return Scaffold(
      backgroundColor: AppColors.farmCanvas,
      appBar: AppBar(
        backgroundColor: AppColors.farmCanvas,
        foregroundColor: AppColors.ink,
        title: Text(
          widget.zone == null
              ? 'Hỗ trợ kỹ thuật'
              : 'Hỗ trợ kỹ thuật · ${widget.zone!.name}',
          style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold),
        ),
        actions: [
          if (canCreate)
            IconButton(
              icon: const Icon(Icons.add_circle_outline),
              tooltip: 'Tạo yêu cầu',
              onPressed: _create,
            ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: _load,
        child: _loading
            ? const Center(child: CircularProgressIndicator())
            : _error != null
            ? ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                children: [
                  Padding(
                    padding: const EdgeInsets.all(24),
                    child: Text('Không tải được yêu cầu: $_error'),
                  ),
                ],
              )
            : _requests.isEmpty
            ? ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                children: [
                  Padding(
                    padding: const EdgeInsets.only(top: 48),
                    child: AppEmptyState(
                      icon: Icons.support_agent_outlined,
                      message: widget.zone == null
                          ? (canCreate
                                ? 'Chưa có yêu cầu hỗ trợ nào.\nGửi yêu cầu để kỹ thuật viên lắp đặt hoặc bảo trì thiết bị.'
                                : 'Chưa có yêu cầu hỗ trợ nào.')
                          : (canCreate
                                ? 'Zone này chưa có yêu cầu hỗ trợ nào.\nGửi yêu cầu để kỹ thuật viên lắp đặt hoặc bảo trì thiết bị.'
                                : 'Zone này chưa có yêu cầu hỗ trợ nào.'),
                      actionLabel: canCreate ? 'Gửi yêu cầu hỗ trợ' : null,
                      onAction: canCreate ? _create : null,
                    ),
                  ),
                ],
              )
            : Builder(
                builder: (_) {
                  final activeCount = _requests
                      .where((r) => !isClosedStatus(serviceStatusOf(r)))
                      .length;
                  final closedCount = _requests.length - activeCount;
                  final filtered = switch (_statusFilter) {
                    'ACTIVE' =>
                      _requests
                          .where((r) => !isClosedStatus(serviceStatusOf(r)))
                          .toList(),
                    'CLOSED' =>
                      _requests
                          .where((r) => isClosedStatus(serviceStatusOf(r)))
                          .toList(),
                    _ => _requests,
                  };
                  final sorted = sortNewestFirst(filtered, (r) {
                    final own = parseTime(r['createdAtUtc']);
                    if (own != null) return own;
                    final h = r['history'];
                    return h is List && h.isNotEmpty && h.first is Map
                        ? parseTime((h.first as Map)['createdAtUtc'])
                        : null;
                  });
                  final filterItems = [
                    ('ALL', 'Tất cả (${_requests.length})'),
                    ('ACTIVE', 'Đang xử lý ($activeCount)'),
                    ('CLOSED', 'Đã đóng ($closedCount)'),
                  ];
                  return Column(
                    children: [
                      Container(
                        width: double.infinity,
                        color: Colors.white,
                        padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
                        child: SingleChildScrollView(
                          scrollDirection: Axis.horizontal,
                          child: Row(
                            children: [
                              for (final (code, label) in filterItems)
                                Padding(
                                  padding: const EdgeInsets.only(right: 6),
                                  child: ChoiceChip(
                                    key: Key('support_filter_$code'),
                                    label: Text(
                                      label,
                                      style: TextStyle(
                                        fontSize: 11.5,
                                        fontWeight: FontWeight.w700,
                                        color: _statusFilter == code
                                            ? Colors.white
                                            : const Color(0xFF334155),
                                      ),
                                    ),
                                    selected: _statusFilter == code,
                                    selectedColor: const Color(0xFF0B5E56),
                                    checkmarkColor: Colors.white,
                                    backgroundColor: const Color(0xFFF1F5F9),
                                    side: BorderSide(
                                      color: _statusFilter == code
                                          ? const Color(0xFF0B5E56)
                                          : const Color(0xFFE2E8F0),
                                    ),
                                    visualDensity: VisualDensity.compact,
                                    onSelected: (_) =>
                                        setState(() => _statusFilter = code),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ),
                      const Divider(height: 1, color: Color(0xFFE2E8F0)),
                      Expanded(
                        child: sorted.isEmpty
                            ? ListView(
                                physics: const AlwaysScrollableScrollPhysics(),
                                children: const [
                                  Padding(
                                    padding: EdgeInsets.only(top: 48),
                                    child: AppEmptyState(
                                      icon: Icons.filter_list_off_outlined,
                                      message:
                                          'Không có yêu cầu nào khớp bộ lọc hiện tại.',
                                    ),
                                  ),
                                ],
                              )
                            : PagedList<Map<String, dynamic>>(
                                padding: const EdgeInsets.all(12),
                                items: sorted,
                                itemGap: 10,
                                itemBuilder: (context, r) {
                                  return OwnerRequestCard(
                                    key: ValueKey('${r['id']}-$_gen'),
                                    request: r,
                                    zoneName: _zoneNameOf(r),
                                    zone: widget.zone,
                                    onChanged: _load,
                                  );
                                },
                              ),
                      ),
                    ],
                  );
                },
              ),
      ),
    );
  }
}

const Map<String, String> kServiceFailureCodes = {
  'SENSOR_OFFLINE': 'Cảm biến mất kết nối',
  'SENSOR_INACCURATE': 'Cảm biến đo sai',
  'ACTUATOR_FAULT': 'Thiết bị chấp hành lỗi',
  'GATEWAY_OFFLINE': 'Gateway mất kết nối',
  'OTHER': 'Sự cố khác',
  'INSTALLATION': 'Lắp đặt thiết bị mới',
  'NEW_INSTALL': 'Lắp đặt thiết bị mới',
  'MAINTENANCE': 'Bảo trì & sửa chữa thiết bị',
};

/// Báo giá và trạng thái triển khai của một phiếu, đọc từ backend. [known] = false khi không phải phiếu lắp đặt đang mở
/// hoặc khi đọc lỗi: khi đó không suy đoán việc tiếp theo.
class OwnerRequestInfo {
  final bool known;
  final Quotation? quote;
  final String? depStatus;

  /// Trạng thái báo giá hiệu lực = báo giá kết hợp cờ cọc/nghiệm thu trên phiếu (xem [effectiveQuotationStatus]).
  final String? status;
  const OwnerRequestInfo({
    this.known = false,
    this.quote,
    this.depStatus,
    this.status,
  });

  ({String text, bool needsAction})? get next => !known
      ? null
      : ownerNextAction(
          quotationStatus: status ?? quote?.status,
          deploymentStatus: depStatus,
          closed: false,
          depositLabel: quote?.depositLabel,
          remainingLabel: quote?.remainingLabel,
        );
}

Future<OwnerRequestInfo> loadOwnerRequestInfo(Map<String, dynamic> r) async {
  if (serviceKindOf(r) != ServiceKind.installation ||
      isClosedStatus(serviceStatusOf(r))) {
    return const OwnerRequestInfo();
  }
  final id = '${r['id']}';
  Quotation? q;
  try {
    q = await SupportApi.getQuotation(id);
  } catch (_) {
    return const OwnerRequestInfo();
  }
  String? dep;
  final depId = '${r['deploymentRequestId'] ?? ''}';
  if (depId.isNotEmpty) {
    try {
      final d = await DeploymentApi.getDeploymentRequest(
        depId,
        technician: false,
      );
      if (d.zoneId == '${r['zoneId']}') dep = d.status;
    } catch (_) {}
  }
  return OwnerRequestInfo(
    known: true,
    quote: q,
    depStatus: dep,
    status: effectiveQuotationStatus(q?.status, r),
  );
}

/// Mở chi tiết phiếu của Owner: mô tả, chẩn đoán, hợp đồng (ký + cọc 30%, nghiệm thu + 70%) và lịch sử.
/// [onChanged] gọi khi đóng chi tiết để nơi gọi tải lại trạng thái.
Future<void> showServiceRequestDetail(
  BuildContext context,
  Map<String, dynamic> r, {
  VoidCallback? onChanged,
  ZoneModel? zone,
}) async {
  final isInstall = serviceKindOf(r) == ServiceKind.installation;
  final status = serviceStatusOf(r);
  await Navigator.push<void>(
    context,
    MaterialPageRoute(
      builder: (context) => Scaffold(
        backgroundColor: AppColors.farmCanvas,
        appBar: AppBar(
          backgroundColor: AppColors.farmCanvas,
          foregroundColor: AppColors.ink,
          title: Text(
            isInstall ? 'Hợp đồng & thanh toán' : 'Chi tiết yêu cầu bảo trì',
            style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
          ),
        ),
        body: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: const Color(0xFFE2E8F0)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: isInstall
                              ? const Color(0xFFECFDF5)
                              : const Color(0xFFFFFBEB),
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(
                            color: isInstall
                                ? const Color(0xFFA7F3D0)
                                : const Color(0xFFFDE68A),
                          ),
                        ),
                        child: Text(
                          isInstall
                              ? 'Lắp đặt thiết bị mới'
                              : 'Bảo trì & Sửa chữa',
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w700,
                            color: isInstall
                                ? const Color(0xFF065F46)
                                : const Color(0xFF92400E),
                          ),
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: serviceStatusColor(status)
                              .withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(
                            color: serviceStatusColor(status)
                                .withValues(alpha: 0.35),
                          ),
                        ),
                        child: Text(
                          serviceStatusLabels[status] ?? status,
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w700,
                            color: serviceStatusColor(status),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Text(
                    kServiceFailureCodes[r['failureCode']] ??
                        '${r['failureCode']}',
                    style: const TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w800,
                      color: Color(0xFF0F172A),
                    ),
                  ),
                  if (zone != null ||
                      '${r['zoneName'] ?? ''}'.trim().isNotEmpty) ...[
                    const SizedBox(height: 6),
                    Row(
                      children: [
                        const Icon(
                          Icons.location_on_outlined,
                          size: 15,
                          color: Color(0xFF64748B),
                        ),
                        const SizedBox(width: 4),
                        Expanded(
                          child: Text(
                            zone?.name ?? '${r['zoneName'] ?? ''}',
                            style: const TextStyle(
                              fontSize: 13,
                              color: Color(0xFF475569),
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                  if ('${r['description'] ?? ''}'.trim().isNotEmpty) ...[
                    const SizedBox(height: 10),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: const Color(0xFFF8FAFC),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: const Color(0xFFE2E8F0)),
                      ),
                      child: DescriptionWithPhotos('${r['description'] ?? ''}'),
                    ),
                  ],
                ],
              ),
            ),
            if (!isInstall) ...[
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: const Color(0xFFE2E8F0)),
                ),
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
                        Text(
                          'Tiến độ xử lý bảo trì & sửa chữa',
                          style: TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w800,
                            color: Color(0xFF0F172A),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    Builder(
                      builder: (_) {
                        const steps = [
                          'Tiếp nhận',
                          'Chẩn đoán',
                          'Sửa chữa',
                          'Hoàn thành',
                        ];
                        final idx = switch (status) {
                          'Assigned' => 0,
                          'InProgress' => 1,
                          'Diagnosed' => 2,
                          'WorkCompleted' || 'Verified' => 3,
                          'Closed' || 'Resolved' => 4,
                          _ => -1,
                        };
                        return Row(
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
                                          width: 26,
                                          height: 26,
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
                                                  size: 15,
                                                  color: Colors.white,
                                                )
                                              : Text(
                                                  '${i + 1}',
                                                  style: TextStyle(
                                                    fontSize: 11.5,
                                                    fontWeight: FontWeight.w700,
                                                    color: idx == i
                                                        ? Colors.white
                                                        : const Color(
                                                            0xFF64748B,
                                                          ),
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
                                        fontSize: 11.5,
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
                        );
                      },
                    ),
                    const SizedBox(height: 12),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 8,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0xFFECFDF5),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: const Color(0xFFA7F3D0)),
                      ),
                      child: const Row(
                        children: [
                          Icon(
                            Icons.verified_user_outlined,
                            size: 16,
                            color: Color(0xFF059669),
                          ),
                          SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              'Bảo trì trong phạm vi hợp đồng IoT · Không phát sinh thanh toán',
                              style: TextStyle(
                                fontSize: 12,
                                color: Color(0xFF065F46),
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ],
            if ('${r['inspectionNotes'] ?? ''}'.trim().isNotEmpty ||
                '${r['diagnosis'] ?? ''}'.trim().isNotEmpty ||
                '${r['workPerformed'] ?? ''}'.trim().isNotEmpty) ...[
              const SizedBox(height: 12),
              Builder(
                builder: (_) {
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
                        'Đã xử lý',
                        work,
                      ),
                  ];
                  return Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: const Color(0xFFE2E8F0)),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Kết quả xử lý từ Kỹ thuật viên',
                          style: TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w800,
                            color: Color(0xFF0F172A),
                          ),
                        ),
                        const SizedBox(height: 10),
                        for (var i = 0; i < rows.length; i++) ...[
                          if (i > 0)
                            const Divider(height: 18, color: Color(0xFFF1F5F9)),
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Padding(
                                padding: const EdgeInsets.only(top: 2),
                                child: Icon(
                                  rows[i].$1,
                                  size: 16,
                                  color: rows[i].$2,
                                ),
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
                  );
                },
              ),
            ],
            if (isInstall) ...[
              const Divider(height: 24),
              QuotationPanel(
                serviceRequestId: '${r['id']}',
                deploymentRequestId: r['deploymentRequestId']?.toString(),
                zone: zone,
                farmName: zone?.farmName,
                zoneName: zone?.name,
                onChanged: onChanged,
              ),
            ],
          ],
        ),
      ),
    ),
  );
  onChanged?.call();
}

/// Thẻ yêu cầu của Owner: loại, trạng thái dịch vụ, giai đoạn hợp đồng và việc đang chờ chính Owner.
/// Tự đọc báo giá/triển khai từ backend; bấm vào để xem hợp đồng và ký/thanh toán.
class OwnerRequestCard extends StatefulWidget {
  final Map<String, dynamic> request;
  final String zoneName;
  final ZoneModel? zone;

  /// Gọi sau khi Owner đóng chi tiết (có thể đã ký/thanh toán) để danh sách tải lại.
  final VoidCallback? onChanged;
  const OwnerRequestCard({
    super.key,
    required this.request,
    this.zoneName = '',
    this.zone,
    this.onChanged,
  });

  @override
  State<OwnerRequestCard> createState() => _OwnerRequestCardState();
}

class _OwnerRequestCardState extends State<OwnerRequestCard> {
  OwnerRequestInfo _info = const OwnerRequestInfo();

  @override
  void initState() {
    super.initState();
    _reload();
  }

  Future<void> _reload() async {
    final info = await loadOwnerRequestInfo(widget.request);
    if (mounted) setState(() => _info = info);
  }

  Widget _badge(String text, Color color) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
    decoration: BoxDecoration(
      color: color.withValues(alpha: 0.1),
      borderRadius: BorderRadius.circular(6),
      border: Border.all(color: color.withValues(alpha: 0.25)),
    ),
    child: Text(
      text,
      style: TextStyle(
        fontSize: 11.5,
        fontWeight: FontWeight.bold,
        color: color,
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final r = widget.request;
    final status = serviceStatusOf(r);
    final install = serviceKindOf(r) == ServiceKind.installation;
    final closed = isClosedStatus(status);
    final q = _info.quote;
    final next = closed ? (text: 'Đã đóng', needsAction: false) : _info.next;
    final desc = descriptionSummary('${r['description'] ?? ''}');
    // Phiếu bảo trì lấy tên loại sự cố làm tiêu đề, mô tả hiện bên dưới; phiếu lắp đặt dùng câu đầu của mô tả.
    final title = install
        ? serviceTitle(r)
        : (kServiceFailureCodes['${r['failureCode']}'] ?? serviceTitle(r));
    final accentColor = closed
        ? const Color(0xFF94A3B8)
        : (next?.needsAction == true
              ? const Color(0xFFF59E0B)
              : serviceStatusColor(status));
    return Container(
      margin: EdgeInsets.zero,
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: next?.needsAction == true
              ? const Color(0xFFFCD34D)
              : const Color(0xFFE2E8F0),
        ),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF0F172A).withValues(alpha: 0.03),
            blurRadius: 8,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      clipBehavior: Clip.antiAlias,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: () async {
            await showServiceRequestDetail(
              context,
              r,
              zone: widget.zone,
              onChanged: () {
                _reload();
                widget.onChanged?.call();
              },
            );
          },
          child: IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Container(width: 4, color: accentColor),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(
                              child: Wrap(
                                spacing: 6,
                                runSpacing: 5,
                                children: [
                                  _badge(
                                    install
                                        ? 'Lắp đặt thiết bị mới'
                                        : 'Bảo trì / sửa chữa',
                                    install
                                        ? const Color(0xFF0369A1)
                                        : const Color(0xFFD97706),
                                  ),
                                  _badge(
                                    'Dịch vụ: ${serviceStatusLabels[status] ?? status}',
                                    serviceStatusColor(status),
                                  ),
                                  if (_info.known)
                                    _badge(
                                      contractStageLabel(
                                        _info.status ?? q?.status,
                                        depositLabel: q?.depositLabel,
                                      ),
                                      const Color(0xFF475569),
                                    ),
                                ],
                              ),
                            ),
                            const Icon(
                              Icons.chevron_right_rounded,
                              size: 20,
                              color: Color(0xFF94A3B8),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Text(
                          title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 14.5,
                            fontWeight: FontWeight.w800,
                            color: Color(0xFF0F172A),
                            height: 1.25,
                          ),
                        ),
                        if (widget.zoneName.isNotEmpty)
                          Padding(
                            padding: const EdgeInsets.only(top: 5),
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Padding(
                                  padding: EdgeInsets.only(top: 1.5),
                                  child: Icon(
                                    Icons.place_outlined,
                                    size: 14,
                                    color: Color(0xFF0B5E56),
                                  ),
                                ),
                                const SizedBox(width: 4),
                                Expanded(
                                  child: Text(
                                    widget.zoneName,
                                    style: const TextStyle(
                                      fontSize: 12.5,
                                      fontWeight: FontWeight.w600,
                                      color: Color(0xFF334155),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        if (desc.isNotEmpty &&
                            desc != title &&
                            desc != '$title.')
                          Padding(
                            padding: const EdgeInsets.only(top: 4),
                            child: Text(
                              desc,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 12.5,
                                color: Color(0xFF64748B),
                              ),
                            ),
                          ),
                        if (q != null && _info.known)
                          Container(
                            margin: const EdgeInsets.only(top: 8),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 9,
                              vertical: 6,
                            ),
                            decoration: BoxDecoration(
                              color: const Color(0xFFF8FAFC),
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(
                                color: const Color(0xFFE2E8F0),
                              ),
                            ),
                            child: Row(
                              children: [
                                const Icon(
                                  Icons.receipt_long_outlined,
                                  size: 14,
                                  color: Color(0xFF0B5E56),
                                ),
                                const SizedBox(width: 6),
                                Expanded(
                                  child: Text(
                                    'Tổng HĐ: ${formatMoney(q.totalAmount)} · Cọc ${q.depositLabel}: ${formatMoney(q.deposit30)}',
                                    style: const TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w700,
                                      color: Color(0xFF0F172A),
                                      fontFeatures: [
                                        FontFeature.tabularFigures(),
                                      ],
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        if (next != null)
                          Container(
                            width: double.infinity,
                            margin: const EdgeInsets.only(top: 8),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 8,
                            ),
                            decoration: BoxDecoration(
                              color: next.needsAction
                                  ? const Color(0xFFFEF3C7)
                                  : closed
                                  ? const Color(0xFFF8FAFC)
                                  : const Color(0xFFF0F9FF),
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(
                                color: next.needsAction
                                    ? const Color(0xFFF59E0B)
                                    : closed
                                    ? const Color(0xFFE2E8F0)
                                    : const Color(0xFFBAE6FD),
                              ),
                            ),
                            child: Row(
                              children: [
                                Icon(
                                  next.needsAction
                                      ? Icons.pending_actions_rounded
                                      : closed
                                      ? Icons.check_circle_outline_rounded
                                      : Icons.engineering_outlined,
                                  size: 16,
                                  color: next.needsAction
                                      ? const Color(0xFFB45309)
                                      : closed
                                      ? const Color(0xFF64748B)
                                      : const Color(0xFF0369A1),
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    next.needsAction
                                        ? '${next.text} · bấm để xem hợp đồng'
                                        : next.text,
                                    style: TextStyle(
                                      fontSize: 12.5,
                                      fontWeight: FontWeight.w700,
                                      color: next.needsAction
                                          ? const Color(0xFF92400E)
                                          : closed
                                          ? const Color(0xFF475569)
                                          : const Color(0xFF0369A1),
                                    ),
                                  ),
                                ),
                                if (next.needsAction)
                                  const Icon(
                                    Icons.chevron_right,
                                    size: 18,
                                    color: Color(0xFFB45309),
                                  ),
                              ],
                            ),
                          ),
                      ],
                    ),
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

/// Thông báo trên bảng điều khiển Zone: có phiếu đang chờ chính Owner (ký hợp đồng, cọc, nghiệm thu) thì hiện dải
/// cảnh báo; bấm vào mở thẳng hợp đồng của phiếu đó. Không có việc chờ thì không hiện gì.
class ZonePendingActionsBanner extends StatefulWidget {
  final ZoneModel zone;
  const ZonePendingActionsBanner({super.key, required this.zone});

  @override
  State<ZonePendingActionsBanner> createState() =>
      _ZonePendingActionsBannerState();
}

class _ZonePendingActionsBannerState extends State<ZonePendingActionsBanner> {
  final List<({Map<String, dynamic> request, String text})> _pending = [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(ZonePendingActionsBanner old) {
    super.didUpdateWidget(old);
    if (old.zone.zoneId != widget.zone.zoneId) _load();
  }

  Future<void> _load() async {
    final zoneId = widget.zone.zoneId.toLowerCase();
    try {
      final all = await SupportApi.getServiceRequests();
      final mine = [
        for (final r in all)
          if ('${r['zoneId']}'.toLowerCase() == zoneId) r,
      ];
      final infos = await Future.wait([
        for (final r in mine) loadOwnerRequestInfo(r),
      ]);
      final out = <({Map<String, dynamic> request, String text})>[];
      for (var i = 0; i < mine.length; i++) {
        final n = infos[i].next;
        if (n != null && n.needsAction) {
          out.add((request: mine[i], text: n.text));
        }
      }
      if (!mounted || widget.zone.zoneId.toLowerCase() != zoneId) return;
      setState(() {
        _pending
          ..clear()
          ..addAll(out);
      });
    } catch (_) {
      // Thông báo là phụ: lỗi mạng thì không chặn màn Zone.
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_pending.isEmpty) return const SizedBox.shrink();
    final first = _pending.first;
    return Material(
      color: const Color(0xFFFEF3C7),
      child: InkWell(
        onTap: () => showServiceRequestDetail(
          context,
          first.request,
          zone: widget.zone,
          onChanged: _load,
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          child: Row(
            children: [
              const Icon(
                Icons.notifications_active,
                size: 18,
                color: Color(0xFFB45309),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  _pending.length == 1
                      ? first.text
                      : '${_pending.length} yêu cầu đang chờ bạn · ${first.text}',
                  style: const TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                    color: Color(0xFF92400E),
                  ),
                ),
              ),
              const Text(
                'Xem hợp đồng',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w800,
                  color: Color(0xFF92400E),
                ),
              ),
              const Icon(
                Icons.chevron_right,
                size: 18,
                color: Color(0xFF92400E),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Báo giá & hợp đồng lắp đặt của một service request. Owner xem, ký hợp đồng + cọc 30%, ký nghiệm thu + 70%;
/// kỹ thuật viên được giao lập báo giá. Trạng thái chỉ lấy từ backend (SentToOwner → SignedByOwner → Completed).
class QuotationPanel extends StatefulWidget {
  final String serviceRequestId;
  final String? deploymentRequestId;

  /// Trang trại và phân khu hiện ở khung đầu bảng báo giá (null nếu không biết).
  final String? farmName;
  final String? zoneName;

  /// Gọi sau khi tạo/sửa báo giá hoặc ký xong để màn chứa panel tải lại trạng thái hợp đồng.
  final VoidCallback? onChanged;

  /// Zone của phiếu (nếu biết): khi Owner chưa lưu dự toán, tính "Thiết bị đề xuất" theo diện tích Zone thay cho bảng trống.
  final ZoneModel? zone;
  const QuotationPanel({
    super.key,
    required this.serviceRequestId,
    this.deploymentRequestId,
    this.farmName,
    this.zoneName,
    this.onChanged,
    this.zone,
  });

  @override
  State<QuotationPanel> createState() => _QuotationPanelState();
}

class _QuotationPanelState extends State<QuotationPanel> {
  Quotation? _quotation;
  DeploymentRequest? _deploymentRequest;
  bool _loading = true;
  bool _busy = false;
  int? _nodeCount;
  AcceptanceReport?
  _report; // biên bản nghiệm thu KTV lập (Owner xem trước khi ký)
  String? _ownerName;
  String? _error;
  ServicePayment? _lastPayment;
  String?
  _deploymentStatus; // trạng thái yêu cầu triển khai liên kết, lấy từ backend

  /// Nhãn tỷ lệ theo CHÍNH báo giá này (đã chốt khi cọc), không theo cấu hình hiện hành.
  String get _dep =>
      _quotation?.depositLabel ?? BusinessParameters.active.depositLabel;
  String get _rem =>
      _quotation?.remainingLabel ?? BusinessParameters.active.remainingLabel;

  bool get _isOwner =>
      ApiService.appRole == AppRole.farmOwner ||
      (!ApiService.isAuthenticated &&
          context.read<FarmProvider>().currentRole == 'OWNER');

  /// Tiêu đề hợp đồng: kèm tên Zone/nông trại (không hiện mã nội bộ của phiếu).
  String get _contractTitle {
    final where = [
      if ((widget.zoneName ?? '').trim().isNotEmpty) widget.zoneName!.trim(),
      if ((widget.farmName ?? '').trim().isNotEmpty) widget.farmName!.trim(),
    ].join(' · ');
    return where.isEmpty
        ? 'Hợp đồng lắp đặt IoT'
        : 'Hợp đồng lắp đặt IoT · $where';
  }

  /// Mở bảng hợp đồng ở chế độ chỉ xem (đã ký hoặc đã cọc nên không sửa được).
  Future<void> _viewLocked() async {
    final q = _quotation;
    if (q == null) return;
    await Navigator.push<void>(
      context,
      MaterialPageRoute(
        builder: (_) => QuotationEditor(
          initial: q,
          estimateSnapshotJson: _deploymentRequest?.estimateSnapshotJson,
          contractTitle: _contractTitle,
          farmName: widget.farmName,
          zoneName: widget.zoneName,
          readOnly: true,
        ),
      ),
    );
  }

  bool get _isTechnician =>
      ApiService.appRole == AppRole.platformTechnician ||
      (!ApiService.isAuthenticated &&
          context.read<FarmProvider>().currentRole == 'TECHNICIAN');

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    if (!mounted) return;
    final isOwner = _isOwner;
    final isTech = _isTechnician;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      // Không chặn việc tải báo giá: nhãn tỷ lệ lấy từ chính báo giá, tham số chung chỉ là dự phòng (có khoảng nghỉ 1 phút).
      unawaited(BusinessParametersStore.refresh());
      final q = await SupportApi.getQuotation(widget.serviceRequestId);
      if (!mounted) return;
      String? depStatus;
      String ktvNote = '';
      final depId = widget.deploymentRequestId;
      DeploymentRequest? depReq;
      if ((isOwner || isTech) && depId != null && depId.isNotEmpty) {
        try {
          final deployment = await DeploymentApi.getDeploymentRequest(
            depId,
            technician: !isOwner,
          );
          if (!mounted) return;
          final service = await SupportApi.getServiceRequest(
            widget.serviceRequestId,
          );
          if (!mounted) return;
          if (deployment.farmId == service['farmId'] &&
              deployment.zoneId == service['zoneId']) {
            depReq = deployment;
            depStatus = deployment.status;
            ktvNote =
                deployment.history
                    .where((h) => h.decisionType == 'DeploymentCompleted')
                    .map((h) => h.notes ?? '')
                    .lastOrNull ??
                '';
          }
        } catch (_) {}
      }
      String? ownerName;
      if (isOwner) {
        try {
          final me = await AccountApi.getMe();
          if (!mounted) return;
          final n = '${me?['fullName'] ?? ''}'.trim();
          if (n.isNotEmpty) ownerName = n;
        } catch (_) {}
      }
      int? nodes;
      if (isOwner) {
        try {
          var zoneId = widget.zone?.zoneId ?? '';
          if (zoneId.isEmpty) {
            zoneId =
                '${(await SupportApi.getServiceRequest(widget.serviceRequestId))['zoneId'] ?? ''}';
            if (!mounted) return;
          }
          if (zoneId.isNotEmpty) {
            nodes = (await FarmApi.getDeviceMapLocations(zoneId)).length;
            if (!mounted) return;
          }
        } catch (_) {}
      }
      AcceptanceReport? report;
      if (isOwner && (depStatus == 'Completed' || q?.status == 'Completed')) {
        report = await _loadReport(ktvNote);
      }
      if (mounted) {
        setState(() {
          _report = report;
          _quotation = q;
          _deploymentStatus = depStatus;
          _deploymentRequest = depReq;
          _nodeCount = nodes;
          if (ownerName != null) {
            _ownerName = ownerName;
            if (_signer30.text == 'Chủ Trang Trại') _signer30.text = ownerName;
            if (_signer70.text == 'Chủ Trang Trại') _signer70.text = ownerName;
          }
        });
      }
    } catch (e) {
      if (mounted) setState(() => _error = userFacingError(e));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  /// Biên bản nghiệm thu cho Owner: Zone/farm/field + Node đã gắn (kèm vị trí, kết nối) + ghi chú KTV. Lỗi tải → null.
  Future<AcceptanceReport?> _loadReport(String note) async {
    try {
      final service = await SupportApi.getServiceRequest(
        widget.serviceRequestId,
      );
      return await loadAcceptanceReport(
        farmId: widget.zone?.farmId ?? '${service['farmId'] ?? ''}',
        zoneId: widget.zone?.zoneId ?? '${service['zoneId'] ?? ''}',
        zone: widget.zone,
        note: note,
      );
    } catch (_) {
      return null;
    }
  }

  String _money(double v) {
    final s = v.round().toString();
    final b = StringBuffer();
    for (var i = 0; i < s.length; i++) {
      if (i > 0 && (s.length - i) % 3 == 0) b.write('.');
      b.write(s[i]);
    }
    return '$b đ';
  }

  Map<String, String> get _statusText => <String, String>{
    'SentToOwner': 'Chờ chủ trang trại ký hợp đồng',
    'SignedByOwner': 'Đã ký hợp đồng, đã khai báo cọc $_dep',
    'Completed': 'Đã nghiệm thu, đã khai báo trả $_rem còn lại',
  };

  void _snack(String message) => ScaffoldMessenger.of(
    context,
  ).showSnackBar(SnackBar(content: Text(message)));

  /// Chuyển khoản / Tiền mặt do Chủ trang trại khai báo: máy chủ chưa đối chiếu với ngân hàng.
  final _signer30 = TextEditingController(text: 'Chủ Trang Trại');
  final _signer70 = TextEditingController(text: 'Chủ Trang Trại');
  final _acceptanceNotes = TextEditingController();
  final _reference30 = TextEditingController();
  final _reference70 = TextEditingController();
  String _method30 = 'BANK_TRANSFER';
  String _method70 = 'BANK_TRANSFER';
  bool _agreed = false;

  /// Owner đã xem biên bản và BẤM XÁC NHẬN NGHIỆM THU (bước của app trước khi mở thanh toán phần còn lại; backend ký nghiệm thu và
  /// thanh toán trong một lệnh). Nhớ theo yêu cầu trong phiên làm việc.
  static final Set<String> _acceptanceConfirmedIds = {};
  bool get _acceptanceConfirmed =>
      _acceptanceConfirmedIds.contains(widget.serviceRequestId);
  String? _signError;
  String? _okMessage;
  ServicePayment? _receipt30;
  ServicePayment? _receipt70;

  @override
  void dispose() {
    _signer30.dispose();
    _signer70.dispose();
    _acceptanceNotes.dispose();
    _reference30.dispose();
    _reference70.dispose();
    super.dispose();
  }

  Future<void> _payWithPayOS({required bool deposit}) async {
    final q = _quotation;
    if (q == null || _busy) return;
    if (deposit && !_agreed) {
      setState(
        () => _signError =
            'Vui lòng tích đồng ý điều khoản trước khi thanh toán PayOS.',
      );
      return;
    }
    if (!deposit && !_acceptanceConfirmed) {
      setState(
        () => _signError =
            'Hãy xem biên bản và bấm "Xác nhận nghiệm thu" trước khi thanh toán.',
      );
      return;
    }
    final signer = (deposit ? _signer30 : _signer70).text.trim();
    if (signer.isEmpty) {
      setState(() => _signError = 'Cần nhập họ tên người ký.');
      return;
    }
    setState(() => _signError = null);
    final ref = await showServiceRequestPayOSSheet(
      context,
      serviceRequestId: widget.serviceRequestId,
      stage: deposit ? 'DEPOSIT_30' : 'FINAL_70',
      title: deposit
          ? 'Thanh toán cọc $_dep qua PayOS'
          : 'Thanh toán quyết toán $_rem qua PayOS',
      amount: deposit ? q.deposit30 : q.remaining70,
    );
    if (!mounted || ref == null || ref.trim().isEmpty) return;
    setState(() {
      if (deposit) {
        _method30 = 'BANK_TRANSFER';
        _reference30.text = ref.trim();
      } else {
        _method70 = 'BANK_TRANSFER';
        _reference70.text = ref.trim();
      }
    });
    await _sign(deposit: deposit);
  }

  Future<void> _sign({required bool deposit}) async {
    if (_busy) return;
    if (!deposit && !_acceptanceConfirmed) {
      setState(
        () => _signError =
            'Hãy xem biên bản và bấm "Xác nhận nghiệm thu" trước khi thanh toán.',
      );
      return;
    }
    final signer = (deposit ? _signer30 : _signer70).text.trim();
    final method = deposit ? _method30 : _method70;
    if (signer.isEmpty) {
      setState(() => _signError = 'Cần nhập họ tên người ký.');
      return;
    }
    // Mã giao dịch phải là mã thật người dùng có (sao kê, phiếu thu); app không tự sinh.
    final reference = (deposit ? _reference30 : _reference70).text.trim();
    if (reference.isEmpty) {
      setState(
        () => _signError = method == 'CASH'
            ? 'Cần nhập số phiếu thu của khoản tiền mặt đã nộp.'
            : 'Cần nhập mã giao dịch ngân hàng của khoản đã chuyển.',
      );
      return;
    }
    setState(() {
      _busy = true;
      _signError = null;
      _okMessage = null;
    });
    try {
      final payment = deposit
          ? await SupportApi.signContractAndPayDeposit(
              widget.serviceRequestId,
              signerFullName: signer,
              paymentMethod: method,
              transactionReference: reference,
              expectedDepositAmount: _quotation?.deposit30,
            )
          : await SupportApi.signAcceptanceAndPayFinal(
              widget.serviceRequestId,
              signerFullName: signer,
              paymentMethod: method,
              transactionReference: reference,
              notes: _acceptanceNotes.text.trim().isEmpty
                  ? null
                  : _acceptanceNotes.text.trim(),
            );
      _lastPayment = payment;
      if (deposit) {
        _receipt30 = payment;
      } else {
        _receipt70 = payment;
      }
      _okMessage = deposit
          ? 'Đã ký hợp đồng và lưu khai báo tạm ứng $_dep (chưa đối chiếu với ngân hàng). Kỹ thuật viên có thể vào thực địa lắp đặt.'
          : 'Đã ký nghiệm thu và lưu khai báo thanh toán $_rem (chưa đối chiếu với ngân hàng).';
      await _load();
      widget.onChanged?.call();
      if (mounted) await _showReceipt(payment);
    } catch (e) {
      if (mounted)
        setState(
          () => _signError = 'Không ghi nhận được: ${userFacingError(e)}',
        );
      // Có thể do Admin vừa đổi tỷ lệ cọc (409): tải lại báo giá để Owner thấy số tiền mới trước khi ký lại.
      if (mounted && deposit) await _load();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _showReceipt(ServicePayment p) {
    final deposit = p.paymentStage.toUpperCase().contains('30');
    Widget row(String l, String v, {bool strong = false}) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 96,
            child: Text(
              l,
              style: const TextStyle(fontSize: 13, color: Color(0xFF64748B)),
            ),
          ),
          Expanded(
            child: Text(
              v,
              style: TextStyle(
                fontSize: strong ? 15 : 12.5,
                fontWeight: strong ? FontWeight.w800 : FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
    return showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text(
          'Phiếu khai báo thanh toán',
          style: TextStyle(fontSize: 17),
        ),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              row(
                'Giai đoạn',
                deposit
                    ? 'Tạm ứng $_dep khi ký hợp đồng'
                    : 'Thanh toán $_rem khi nghiệm thu',
              ),
              row('Số tiền', _money(p.amount), strong: true),
              row(
                'Phương thức',
                p.paymentMethod == 'CASH'
                    ? 'Tiền mặt'
                    : (p.paymentMethod.toUpperCase().contains('PAYOS') ||
                          p.paymentMethod.toUpperCase().contains('VIETQR'))
                    ? 'PayOS (VietQR Napas 24/7)'
                    : p.paymentMethod == 'BANK_TRANSFER'
                    ? 'Chuyển khoản ngân hàng'
                    : p.paymentMethod,
              ),
              row('Mã giao dịch', p.transactionReference ?? '—'),
              row('Người ký', p.signerFullName),
              row(
                'Thời gian',
                DateTime.tryParse(p.paidAtUtc ?? '') == null
                    ? '—'
                    : formatContractDate(DateTime.parse(p.paidAtUtc!)),
              ),
              row('Trạng thái', 'Đã khai báo, chưa đối chiếu ngân hàng'),
              const SizedBox(height: 8),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 8,
                ),
                decoration: BoxDecoration(
                  color: const Color(0xFFFEF3C7),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: const Color(0xFFFDE68A)),
                ),
                child: const Row(
                  children: [
                    Icon(
                      Icons.info_outline,
                      size: 18,
                      color: Color(0xFFB45309),
                    ),
                    SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Đây là thông tin do người ký khai báo, không phải xác nhận của ngân hàng.',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: Color(0xFF92400E),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        actions: [
          FilledButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Đóng'),
          ),
        ],
      ),
    );
  }

  Widget _sectionCard(
    Color c,
    String title,
    List<Widget> children, {
    String? badge,
  }) => Container(
    width: double.infinity,
    margin: const EdgeInsets.only(top: 12),
    padding: const EdgeInsets.all(12),
    decoration: BoxDecoration(
      color: c.withValues(alpha: 0.07),
      borderRadius: BorderRadius.circular(12),
      border: Border.all(color: c.withValues(alpha: 0.5)),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (badge == null)
          Text(
            title,
            style: TextStyle(
              fontWeight: FontWeight.w800,
              fontSize: 14.5,
              color: c,
            ),
          )
        else
          _sectionHeader(title, badge, const Color(0xFF64748B)),
        const SizedBox(height: 8),
        ...children,
      ],
    ),
  );

  Widget _paymentForm({
    required TextEditingController signer,
    required TextEditingController reference,
    required String method,
    required ValueChanged<String> onMethod,
    String signerLabel = 'Họ tên người ký',
  }) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      TextField(
        controller: signer,
        textCapitalization: TextCapitalization.words,
        decoration: InputDecoration(labelText: signerLabel, isDense: true),
      ),
      const SizedBox(height: 10),
      SegmentedButton<String>(
        showSelectedIcon: false,
        segments: const [
          ButtonSegment(value: 'BANK_TRANSFER', label: Text('Chuyển khoản')),
          ButtonSegment(value: 'CASH', label: Text('Tiền mặt')),
        ],
        selected: {method},
        onSelectionChanged: (s) => setState(() => onMethod(s.first)),
      ),
      if (method == 'BANK_TRANSFER')
        Container(
          width: double.infinity,
          margin: const EdgeInsets.only(top: 8),
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: const Color(0xFFE2E8F0)),
          ),
          child: const Text(
            'Chuyển khoản vào tài khoản do SmartFarm cung cấp rồi nhập mã giao dịch của ngân hàng. Ứng dụng không tự kiểm tra tiền đã về.',
            style: TextStyle(fontSize: 13, height: 1.4),
          ),
        ),
      const SizedBox(height: 10),
      TextField(
        key: const ValueKey('payment-reference'),
        controller: reference,
        maxLength: 100,
        decoration: InputDecoration(
          labelText: method == 'CASH'
              ? 'Số phiếu thu *'
              : 'Mã giao dịch ngân hàng *',
          counterText: '',
          isDense: true,
        ),
      ),
    ],
  );

  Widget _errorBox() => _signError == null
      ? const SizedBox.shrink()
      : Container(
          width: double.infinity,
          margin: const EdgeInsets.only(top: 8),
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: const Color(0xFFFEF2F2),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: const Color(0xFFFECACA)),
          ),
          child: Text(
            _signError!,
            style: const TextStyle(fontSize: 13, color: Color(0xFFB91C1C)),
          ),
        );

  Widget _receiptButton(ServicePayment? p) => p == null
      ? const SizedBox.shrink()
      : Padding(
          padding: const EdgeInsets.only(top: 8),
          child: OutlinedButton.icon(
            onPressed: () => _showReceipt(p),
            icon: const Icon(Icons.receipt_long_outlined, size: 18),
            label: const Text('Xem phiếu khai báo'),
          ),
        );

  List<String> get _terms => [
    'Điều 1. Phạm vi: nhà thầu cung cấp và lắp đặt thiết bị IoT theo danh mục hợp đồng.',
    'Điều 2. Thanh toán: tạm ứng $_dep khi ký hợp đồng, $_rem còn lại khi nghiệm thu.',
    'Điều 3. Bảo hành theo điều khoản ghi trong hợp đồng.',
    'Điều 4. Hợp đồng có hiệu lực khi Chủ trang trại ký và thanh toán tạm ứng.',
  ];

  /// Tiêu đề từng mục kèm nhãn trạng thái bên phải, như web.
  Widget _sectionHeader(String title, String badge, Color badgeColor) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Expanded(
        child: Text(
          title,
          style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13.5),
        ),
      ),
      const SizedBox(width: 8),
      Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration: BoxDecoration(
          color: badgeColor,
          borderRadius: BorderRadius.circular(6),
        ),
        child: Text(
          badge,
          style: const TextStyle(
            color: Colors.white,
            fontSize: 11,
            fontWeight: FontWeight.w800,
          ),
        ),
      ),
    ],
  );

  /// Khối "đã hoàn tất" như web: tiêu đề + nhãn khóa, bảng chi tiết giao dịch, nút khóa, dòng thông báo.
  /// Chi tiết giao dịch chỉ có khi vừa ký trong phiên này (backend không có API đọc lại khoản thanh toán), còn lại hiện "—".
  Widget _doneCard({
    required String title,
    required String lockChip,
    required String signerLabel,
    required String amountLabel,
    required double amount,
    required String timeLabel,
    required ServicePayment? receipt,
    required String lockedButton,
    required String footer,
  }) {
    const green = Color(0xFF047857);
    Widget cell(String l, String v, {bool strong = false}) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            l,
            style: const TextStyle(fontSize: 12, color: Color(0xFF64748B)),
          ),
          Text(
            v,
            style: TextStyle(
              fontSize: strong ? 14 : 13,
              fontWeight: FontWeight.w800,
              color: strong ? green : null,
            ),
          ),
        ],
      ),
    );
    final method = receipt == null
        ? '—'
        : (receipt.paymentMethod.toUpperCase().contains('PAYOS') ||
              receipt.paymentMethod.toUpperCase().contains('VIETQR'))
        ? 'VietQR Napas 24/7 (PayOS)'
        : receipt.paymentMethod == 'CASH'
        ? 'Tiền mặt'
        : 'Chuyển khoản (VietQR)';
    final when = DateTime.tryParse(receipt?.paidAtUtc ?? '');
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xFFECFDF5),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFF34D399), width: 1.6),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.check_circle, color: green, size: 20),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  title,
                  style: const TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: 13.5,
                    color: Color(0xFF065F46),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Wrap(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 3,
                ),
                decoration: BoxDecoration(
                  color: const Color(0xFFA7F3D0),
                  borderRadius: BorderRadius.circular(99),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.lock, size: 13, color: Color(0xFF0B5E56)),
                    const SizedBox(width: 4),
                    Text(
                      lockChip,
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
                        color: Color(0xFF0B5E56),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.85),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: const Color(0xFFA7F3D0)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                cell(signerLabel, receipt?.signerFullName ?? _ownerName ?? '—'),
                cell(amountLabel, _money(amount), strong: true),
                cell('Phương thức thanh toán', method),
                cell(
                  timeLabel,
                  receipt == null
                      ? '—'
                      : '${receipt.transactionReference ?? '—'}${when == null ? '' : ' (${formatContractDate(when)})'}',
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
            decoration: BoxDecoration(
              color: const Color(0xFFF1F5F9),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: const Color(0xFFCBD5E1)),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                const Icon(Icons.lock, size: 16, color: Color(0xFF94A3B8)),
                const SizedBox(width: 6),
                Flexible(
                  child: Text(
                    lockedButton,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      fontWeight: FontWeight.w800,
                      fontSize: 12,
                      color: Color(0xFF94A3B8),
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          Text(
            footer,
            style: const TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w600,
              color: Color(0xFF0B5E56),
              height: 1.35,
            ),
          ),
          _receiptButton(receipt),
        ],
      ),
    );
  }

  /// Mục 1 như web: ký hợp đồng + thanh toán tạm ứng 30%.
  Widget _ownerDepositSection(Quotation q) {
    final title = '1. Ký hợp đồng & tạm ứng $_dep';
    final paid = q.status != 'SentToOwner';
    if (paid) {
      return Container(
        margin: const EdgeInsets.only(top: 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _sectionHeader(title, 'Đã ký & cọc $_dep', const Color(0xFF047857)),
            const SizedBox(height: 8),
            _doneCard(
              title: 'ĐÃ KÝ HỢP ĐỒNG & KHAI BÁO CỌC $_dep',
              lockChip: 'Đã khóa thao tác',
              signerLabel: 'Đại diện ký:',
              amountLabel: 'Số tiền tạm ứng $_dep:',
              amount: q.deposit30,
              timeLabel: 'Mã GD / Thời gian:',
              receipt: _receipt30,
              lockedButton:
                  'ĐÃ KÝ HỢP ĐỒNG & KHAI BÁO CỌC $_dep (NÚT ĐÃ KHÓA HOÀN TOÀN)',
              footer:
                  'Hợp đồng & cọc đã hoàn tất. Kỹ thuật viên sẽ thực hiện Gán Node vào Zone trên Web Dashboard (thao tác bản đồ GIS được xử lý trên máy tính để đảm bảo độ chính xác).',
            ),
          ],
        ),
      );
    }
    final amber = const Color(0xFFD97706);
    return _sectionCard(amber, title, [
      _noteBox(
        'Tạm ứng $_dep · ${_money(q.deposit30)}',
        'Tổng giá trị lắp đặt ${_money(q.totalAmount)}. '
            'Quyết toán khi nghiệm thu $_rem · ${_money(q.remaining70)}.',
      ),
      const SizedBox(height: 8),
      _paymentForm(
        signer: _signer30,
        reference: _reference30,
        method: _method30,
        onMethod: (m) => _method30 = m,
        signerLabel: 'Họ tên người đại diện ký hợp đồng *',
      ),
      const SizedBox(height: 8),
      _noteBox(
        'Điều khoản hợp đồng',
        [
          ..._terms,
          if (q.contractTerms?.trim().isNotEmpty == true)
            q.contractTerms!.trim(),
        ].join('\n\n'),
      ),
      Material(
        type: MaterialType.transparency,
        child: CheckboxListTile(
          contentPadding: EdgeInsets.zero,
          controlAffinity: ListTileControlAffinity.leading,
          dense: true,
          value: _agreed,
          onChanged: (v) => setState(() => _agreed = v ?? false),
          title: const Text(
            'Tôi đã đọc và đồng ý với các điều khoản hợp đồng.',
            style: TextStyle(fontSize: 13.5),
          ),
        ),
      ),
      if (!_agreed)
        const Text(
          'Vui lòng tích đồng ý điều khoản để mở khóa nút ký hợp đồng.',
          style: TextStyle(fontSize: 12.5, color: Color(0xFF92400E)),
        ),
      _errorBox(),
      const SizedBox(height: 8),
      SizedBox(
        width: double.infinity,
        child: FilledButton.icon(
          style: FilledButton.styleFrom(
            backgroundColor: const Color(0xFF047857),
          ),
          onPressed: _busy || !_agreed
              ? null
              : () => _payWithPayOS(deposit: true),
          icon: const Icon(Icons.qr_code_2_rounded, size: 18),
          label: Text(
            'THANH TOÁN PAYOS (VIETQR) $_dep (${_money(q.deposit30)})',
            textAlign: TextAlign.center,
          ),
        ),
      ),
      const SizedBox(height: 8),
      SizedBox(
        width: double.infinity,
        child: OutlinedButton(
          onPressed: _busy || !_agreed ? null : () => _sign(deposit: true),
          child: Text(
            'KÝ HỢP ĐỒNG & KHAI BÁO ĐÃ CỌC $_dep (${_money(q.deposit30)})',
            textAlign: TextAlign.center,
          ),
        ),
      ),
    ], badge: 'Chờ ký');
  }

  /// Mục 2 như web: nghiệm thu + thanh toán 70% còn lại.
  Widget _ownerFinalSection(Quotation q) {
    final title = '2. Nghiệm thu & quyết toán $_rem';
    const green = Color(0xFF047857);
    final signed = q.status != 'SentToOwner';
    if (q.status != 'Completed' &&
        (!signed || _deploymentStatus != 'Completed')) {
      return _sectionCard(green, title, [
        Text(
          signed
              ? 'Mở khi kỹ thuật viên xác nhận hoàn tất lắp đặt.'
              : 'Mở sau khi ký hợp đồng, khai báo tạm ứng $_dep và hoàn tất lắp đặt.',
        ),
      ], badge: 'Đang khóa');
    }
    if (q.status == 'Completed') {
      return Container(
        margin: const EdgeInsets.only(top: 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _sectionHeader(
              title,
              'Đã Nghiệm thu 100%',
              const Color(0xFF047857),
            ),
            const SizedBox(height: 8),
            if (_report != null) ...[
              AcceptanceReportView(report: _report!),
              const SizedBox(height: 8),
            ],
            _doneCard(
              title: 'ĐÃ KÝ NGHIỆM THU & QUYẾT TOÁN 100% CÔNG TRÌNH',
              lockChip: 'Đã khóa hoàn tất',
              signerLabel: 'Đại diện nghiệm thu:',
              amountLabel: 'Số tiền thanh toán $_rem:',
              amount: q.remaining70,
              timeLabel: 'Mã GD / Thời gian nghiệm thu:',
              receipt: _receipt70,
              lockedButton: 'ĐÃ HOÀN TẤT NGHIỆM THU (NÚT ĐÃ KHÓA HOÀN TOÀN)',
              footer:
                  'Đã khai báo thanh toán đủ giá trị hợp đồng (${_money(q.totalAmount)}), chưa đối chiếu với ngân hàng. Thiết bị đã chuyển sang trạng thái Vận hành chính thức!',
            ),
          ],
        ),
      );
    }
    return _sectionCard(green, title, [
      if (_report != null) ...[
        AcceptanceReportView(report: _report!),
        const SizedBox(height: 8),
      ],
      ..._finalForm(q),
    ], badge: 'Chờ nghiệm thu');
  }

  /// Bước "Xác nhận nghiệm thu": Owner xem biên bản KTV lập (Node, vị trí, kết nối, ghi chú) rồi xác nhận; sau đó mới mở thanh toán phần còn lại.
  Widget _acceptanceConfirmCard() => Container(
    key: const ValueKey('acceptance-confirm-card'),
    width: double.infinity,
    padding: const EdgeInsets.all(12),
    decoration: BoxDecoration(
      color: const Color(0xFFECFDF5),
      borderRadius: BorderRadius.circular(12),
      border: Border.all(color: const Color(0xFFA7F3D0)),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'XÁC NHẬN NGHIỆM THU',
          style: TextStyle(fontWeight: FontWeight.w800, fontSize: 13),
        ),
        const SizedBox(height: 4),
        Text(
          'Kỹ thuật viên đã hoàn tất lắp đặt. Hãy xem Biên bản nghiệm thu phía trên (Node, vị trí, kết nối, ghi chú) rồi xác nhận nghiệm thu. Sau khi xác nhận mới mở bước thanh toán $_rem còn lại.',
          style: const TextStyle(fontSize: 12.5, height: 1.4),
        ),
        const SizedBox(height: 10),
        SizedBox(
          width: double.infinity,
          child: FilledButton.icon(
            key: const ValueKey('confirm-acceptance'),
            style: FilledButton.styleFrom(
              backgroundColor: const Color(0xFF047857),
            ),
            onPressed: _busy
                ? null
                : () => setState(() {
                    _acceptanceConfirmedIds.add(widget.serviceRequestId);
                    _signError = null;
                  }),
            icon: const Icon(Icons.fact_check_outlined, size: 18),
            label: const Text('XÁC NHẬN NGHIỆM THU'),
          ),
        ),
      ],
    ),
  );

  /// Form nghiệm thu khi đã cọc: tiến độ chấm node, số tiền 70%, người ký, phương thức, cảnh báo triển khai, nút ký.
  List<Widget> _finalForm(Quotation q) {
    final ready = _deploymentStatus == 'Completed';
    const green = Color(0xFF047857);
    return [
      Container(
        width: double.infinity,
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: const Color(0xFF34D399), width: 1.6),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              spacing: 8,
              runSpacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                const Text(
                  'Tiến độ chấm Node thực địa:',
                  style: TextStyle(fontWeight: FontWeight.w800, fontSize: 13),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: const Color(0xFFD1FAE5),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Text(
                    '${_nodeCount ?? 'Chưa tải'} Nodes đã chấm trên GIS Map (thực hiện trên Web)',
                    style: const TextStyle(
                      fontWeight: FontWeight.w800,
                      fontSize: 12.5,
                      color: Color(0xFF0B5E56),
                    ),
                  ),
                ),
              ],
            ),
            Container(
              width: double.infinity,
              margin: const EdgeInsets.only(top: 8),
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: const Color(0xFFF8FAFC),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: const Color(0xFFE2E8F0)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'SỐ TIỀN $_rem CÒN LẠI CẦN THANH TOÁN KHI NGHIỆM THU:',
                    style: TextStyle(
                      fontWeight: FontWeight.w800,
                      fontSize: 12.5,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    _money(q.remaining70),
                    style: const TextStyle(
                      fontWeight: FontWeight.w800,
                      fontSize: 16,
                      color: Color(0xFF0B5E56),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 10),
            if (ready && !_acceptanceConfirmed) _acceptanceConfirmCard(),
            if (!ready || _acceptanceConfirmed) ...[
              _paymentForm(
                signer: _signer70,
                reference: _reference70,
                method: _method70,
                onMethod: (m) => _method70 = m,
                signerLabel: 'Họ tên Người ký Biên bản Nghiệm thu *',
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _acceptanceNotes,
                maxLines: 2,
                decoration: const InputDecoration(
                  labelText: 'Ghi chú nghiệm thu (tuỳ chọn)',
                  hintText: 'Nhập ghi chú hoặc ý kiến bàn giao...',
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
              ),
            ],
            if (!ready)
              Container(
                width: double.infinity,
                margin: const EdgeInsets.only(top: 10),
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: const Color(0xFFFFFBEB),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: const Color(0xFFFDE68A)),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Icon(
                      Icons.error_outline,
                      size: 18,
                      color: Color(0xFFD97706),
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        'Tiến độ triển khai hiện tại: ${deploymentStatusLabels[_deploymentStatus ?? ''] ?? 'chưa xác định'}. Biên bản nghiệm thu sẽ mở sau khi Kỹ thuật viên hoàn tất lắp đặt & đo kiểm tra kết nối thiết bị.',
                        style: const TextStyle(
                          fontSize: 12.5,
                          color: Color(0xFF78350F),
                          height: 1.35,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            _errorBox(),
            const SizedBox(height: 10),
            if (!ready || _acceptanceConfirmed) ...[
              SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  style: FilledButton.styleFrom(
                    backgroundColor: green,
                    disabledBackgroundColor: const Color(0xFFCBD5E1),
                  ),
                  onPressed: _busy || !ready
                      ? null
                      : () => _payWithPayOS(deposit: false),
                  icon: const Icon(Icons.qr_code_2_rounded, size: 18),
                  label: Text(
                    'THANH TOÁN PAYOS (VIETQR) $_rem (${_money(q.remaining70)})',
                    textAlign: TextAlign.center,
                  ),
                ),
              ),
              const SizedBox(height: 8),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton(
                  onPressed: _busy || !ready
                      ? null
                      : () => _sign(deposit: false),
                  child: Text(
                    _busy
                        ? 'Đang xác nhận Ký Nghiệm thu & Ghi nhận $_rem...'
                        : 'KÝ NGHIỆM THU & KHAI BÁO ĐÃ TRẢ $_rem CÒN LẠI (${_money(q.remaining70)})',
                    textAlign: TextAlign.center,
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    ];
  }

  /// Khung tóm tắt hợp đồng như web: mã, số thiết bị, tổng, cọc 30% và trạng thái khóa.
  Future<void> _createQuotation() async {
    if (!_isTechnician ||
        _busy ||
        (_quotation != null && _quotation!.status != 'SentToOwner'))
      return;
    // Tải đề xuất cho cả hợp đồng mới và hợp đồng đang chỉnh sửa.
    var fromEstimate = const <QuotationItem>[];
    String? proposalError;
    String? proposalNote;
    setState(() => _busy = true);
    try {
      fromEstimate = await SupportApi.getQuotationEstimateDraft(
        widget.serviceRequestId,
      );
    } catch (error) {
      proposalError = userFacingError(error);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
    if (!mounted) return;
    final draft = await Navigator.push<QuotationDraft>(
      context,
      MaterialPageRoute(
        builder: (_) => QuotationEditor(
          initial: _quotation,
          serviceRequestId: widget.serviceRequestId,
          estimateItems: fromEstimate,
          proposalError: proposalError,
          proposalNote: proposalNote,
          estimateSnapshotJson: _deploymentRequest?.estimateSnapshotJson,
          contractTitle: _contractTitle,
          farmName: widget.farmName,
          zoneName: widget.zoneName,
          autoFillFromEstimate: false,
        ),
      ),
    );
    if (draft == null || !mounted) return;
    setState(() => _busy = true);
    try {
      await SupportApi.createQuotation(
        widget.serviceRequestId,
        items: draft.items,
        notes: draft.notes,
        contractTerms: draft.terms,
        discountCode: draft.discountCode,
        discountAmount: draft.discountAmount,
        discountPercent: draft.discountPercent,
        contractPackageId: draft.contractPackageId,
      );
      // Gửi hợp đồng cũng là xác nhận kế hoạch: tự đưa triển khai gắn với phiếu tới "Đã xác nhận kế hoạch".
      final depId = widget.deploymentRequestId;
      if (_isTechnician && depId != null && depId.isNotEmpty) {
        try {
          await DeploymentApi.autoConfirmPlan(depId);
        } catch (e) {
          if (mounted) {
            _snack(
              'Đã gửi hợp đồng nhưng chưa tự xác nhận được kế hoạch: ${userFacingError(e)}',
            );
          }
        }
      }
      await _load();
      widget.onChanged?.call();
    } catch (e) {
      if (mounted) _snack('Không lập được báo giá: ${userFacingError(e)}');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(8),
          child: CircularProgressIndicator(),
        ),
      );
    }
    if (_error != null) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Không tải được báo giá: $_error'),
          TextButton(onPressed: _load, child: const Text('Thử lại')),
        ],
      );
    }
    final q = _quotation;
    final signed = q != null && q.status != 'SentToOwner';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (q == null) ...[
          Row(
            children: [
              const Icon(
                Icons.description_outlined,
                size: 20,
                color: Color(0xFF047857),
              ),
              const SizedBox(width: 8),
              const Expanded(
                child: Text(
                  'Báo giá & hợp đồng lắp đặt',
                  style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16),
                ),
              ),
            ],
          ),
          Padding(
            padding: EdgeInsets.only(top: 4, bottom: 8),
            child: Text(
              'Cọc $_dep và nghiệm thu $_rem thuộc báo giá lắp đặt thiết bị của yêu cầu này, không liên quan hợp đồng của Zone.',
              style: TextStyle(
                fontSize: 12.5,
                color: Color(0xFF64748B),
                height: 1.35,
              ),
            ),
          ),
        ],
        if (_deploymentRequest?.estimateSnapshotJson != null &&
            _deploymentRequest!.estimateSnapshotJson!.isNotEmpty)
          Container(
            width: double.infinity,
            margin: const EdgeInsets.only(bottom: 10),
            child: OutlinedButton.icon(
              onPressed: () => EstimateSnapshotDialog.show(
                context,
                _deploymentRequest!.estimateSnapshotJson!,
              ),
              icon: const Icon(Icons.calculate_outlined, size: 18),
              label: const Text('Xem Dự toán Tổ ong (GIS Snapshot)'),
            ),
          ),
        if (q == null)
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(12),
            margin: const EdgeInsets.only(bottom: 8),
            decoration: BoxDecoration(
              color: const Color(0xFFF8FAFC),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: const Color(0xFFE2E8F0)),
            ),
            child: const Text(
              'Kỹ thuật viên sẽ khảo sát, trao đổi với Chủ trang trại và chọn sản phẩm cụ thể từ kho cùng số lượng thiết bị để lập hợp đồng.',
              style: TextStyle(color: Color(0xFF64748B), height: 1.4),
            ),
          ),
        if (q != null) ...[
          _contractPanel(q),
          if (q.notes?.isNotEmpty == true)
            _noteBox('Trao đổi / bổ sung', q.notes!),
          if ((!_isOwner || signed) &&
              q.contractTerms != null &&
              q.contractTerms!.isNotEmpty)
            _noteBox('Điều khoản', q.contractTerms!),
          if (q.status != 'SentToOwner')
            const Padding(
              padding: EdgeInsets.only(top: 8),
              child: Text(
                'Hợp đồng đã ký: danh mục thiết bị và báo giá không còn chỉnh sửa tại đây.',
                style: TextStyle(fontSize: 13, color: Color(0xFF64748B)),
              ),
            ),
          if (_lastPayment != null && !_isOwner)
            Container(
              width: double.infinity,
              margin: const EdgeInsets.only(top: 8),
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: const Color(0xFFECFDF5),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: const Color(0xFFA7F3D0)),
              ),
              child: Row(
                children: [
                  const Icon(
                    Icons.check_circle,
                    size: 18,
                    color: Color(0xFF047857),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      () {
                        final p = _lastPayment!;
                        final stageText =
                            p.paymentStage.toUpperCase().contains('30')
                            ? 'tạm ứng $_dep'
                            : 'thanh toán $_rem';
                        final statusText = switch (p.status.toLowerCase()) {
                          'declared' => 'Đã khai báo',
                          'pending' => 'Đang chờ xác nhận',
                          'confirmed' || 'paid' || 'completed' => 'Đã xác nhận',
                          'rejected' => 'Bị từ chối',
                          _ => p.status,
                        };
                        return 'Đã ghi nhận $stageText: ${_money(p.amount)} bởi ${p.signerFullName} ($statusText)';
                      }(),
                      style: const TextStyle(
                        fontSize: 13,
                        color: Color(0xFF065F46),
                      ),
                    ),
                  ),
                ],
              ),
            ),
        ],
        const SizedBox(height: 10),
        if (_isOwner && q != null) ...[
          if (_okMessage != null)
            Container(
              width: double.infinity,
              margin: const EdgeInsets.only(top: 6),
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: const Color(0xFFECFDF5),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: const Color(0xFFA7F3D0)),
              ),
              child: Text(
                _okMessage!,
                style: const TextStyle(
                  fontSize: 13,
                  color: Color(0xFF065F46),
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          _ownerDepositSection(q),
          _ownerFinalSection(q),
        ],
        if (_isTechnician && (q == null || q.status == 'SentToOwner'))
          SizedBox(
            width: double.infinity,
            child: OutlinedButton.icon(
              onPressed: _busy ? null : _createQuotation,
              icon: const Icon(Icons.edit_document, size: 18),
              label: Text(
                q == null
                    ? 'Soạn báo giá & hợp đồng'
                    : 'Xem / sửa báo giá & hợp đồng',
              ),
            ),
          ),
        if (_isTechnician && signed)
          SizedBox(
            width: double.infinity,
            child: OutlinedButton.icon(
              onPressed: _viewLocked,
              icon: const Icon(Icons.lock_outline, size: 18),
              label: const Text('Xem hợp đồng (đã khóa)'),
            ),
          ),
      ],
    );
  }

  /// Khối hợp đồng báo giá cùng bố cục web (SupportPage): tiêu đề + nhãn, bảng hạng mục, tổng và số tiền tạm ứng.
  Widget _contractPanel(Quotation q) {
    final signed = q.status != 'SentToOwner';
    // Owner đã có tiêu đề "1. …" và số tiền cọc ở khối ký bên dưới nên không lặp lại.
    final ownerUnsigned = _isOwner && !signed;
    final vatPct = q.subtotal > (q.packagePrice ?? 0)
        ? (q.vatAmount / (q.subtotal - (q.packagePrice ?? 0)) * 100).round()
        : (q.items.isNotEmpty ? q.items.first.vatPercent.round() : 0);
    const head = Color(0xFF451A03);
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xFFFFFBEB),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFFDE68A)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (!_isOwner) ...[
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Padding(
                  padding: EdgeInsets.only(top: 1),
                  child: Icon(
                    Icons.description_outlined,
                    size: 16,
                    color: Color(0xFFB45309),
                  ),
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    '1. HỢP ĐỒNG BÁO GIÁ THIẾT BỊ & THANH TOÁN TẠM ỨNG $_dep',
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 0.3,
                      color: head,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
              decoration: BoxDecoration(
                color: signed
                    ? const Color(0xFF047857)
                    : const Color(0xFFFDE68A),
                borderRadius: BorderRadius.circular(5),
              ),
              child: Text(
                signed
                    ? '✓ Đã Ký & Thanh toán $_dep'
                    : 'Cần Chủ trang trại Ký tên & Cọc $_dep',
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w800,
                  color: signed ? Colors.white : head,
                ),
              ),
            ),
          ],
          const SizedBox(height: 4),
          SelectableText(
            '${q.createdAtUtc != null ? 'Ngày lập: ${formatContractDate(q.createdAtUtc!)} • ' : ''}'
            'Trạng thái: ${_statusText[q.status] ?? q.status}',
            style: const TextStyle(fontSize: 10.5, color: Color(0xFF92400E)),
          ),
          const SizedBox(height: 8),
          Container(
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: const Color(0xFFFDE68A)),
            ),
            clipBehavior: Clip.antiAlias,
            child: _contractTable(q),
          ),
          if (q.contractPackageName != null) ...[
            const SizedBox(height: 8),
            Text(
              'Gói dịch vụ: ${q.contractPackageName} · ${_money(q.packagePrice ?? 0)} (không VAT)',
              style: const TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w700,
                color: head,
              ),
            ),
          ],
          const SizedBox(height: 8),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: const Color(0xFFFDE68A)),
            ),
            child: Column(
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Tổng cộng (gồm VAT $vatPct%):',
                        style: const TextStyle(
                          fontSize: 12.5,
                          color: Color(0xFF475569),
                        ),
                      ),
                    ),
                    Text(
                      _money(q.totalAmount),
                      style: const TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w800,
                        color: Color(0xFF0F172A),
                      ),
                    ),
                  ],
                ),
                if (!ownerUnsigned) ...[
                  const Divider(height: 14),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Text(
                          'SỐ TIỀN TẠM ỨNG $_dep ${signed ? 'ĐÃ KHAI BÁO' : 'CẦN THANH TOÁN'}:',
                          style: const TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w800,
                            color: Color(0xFF78350F),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        _money(q.deposit30),
                        style: const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w800,
                          color: Color(0xFFD97706),
                        ),
                      ),
                    ],
                  ),
                ],
                if (q.remaining70 > 0) ...[
                  const SizedBox(height: 4),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          'Còn lại $_rem khi nghiệm thu:',
                          style: const TextStyle(
                            fontSize: 12,
                            color: Color(0xFF0369A1),
                          ),
                        ),
                      ),
                      Text(
                        _money(q.remaining70),
                        style: const TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                          color: Color(0xFF0369A1),
                        ),
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// Bảng hạng mục của hợp đồng. Luôn vừa chiều ngang màn hình (không cuộn ngang): màn rộng đủ 7 cột như web,
  /// màn hẹp gộp "Mã hàng" thành dòng nhỏ dưới tên để các cột số còn đủ chỗ.
  Widget _contractTable(Quotation q) {
    const head = Color(0xFF451A03);
    return LayoutBuilder(
      builder: (context, c) {
        if (c.maxWidth < 560) return _compactItems(q);
        Widget cell(
          String t,
          int flex, {
          TextAlign align = TextAlign.left,
          FontWeight weight = FontWeight.w500,
          Color color = const Color(0xFF334155),
          String? top,
          String? sub,
        }) => Expanded(
          flex: flex,
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: 8, vertical: 8),
            child: Column(
              crossAxisAlignment: align == TextAlign.right
                  ? CrossAxisAlignment.end
                  : (align == TextAlign.center
                        ? CrossAxisAlignment.center
                        : CrossAxisAlignment.start),
              children: [
                if (top != null && top.isNotEmpty)
                  Text(
                    top,
                    style: const TextStyle(
                      fontSize: 10.5,
                      fontWeight: FontWeight.w800,
                      color: Color(0xFF64748B),
                    ),
                  ),
                Text(
                  t,
                  textAlign: align,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: weight,
                    color: color,
                  ),
                ),
                if (sub != null && sub.isNotEmpty)
                  Text(
                    sub,
                    style: const TextStyle(
                      fontSize: 10,
                      fontStyle: FontStyle.italic,
                      color: Color(0xFF64748B),
                    ),
                  ),
              ],
            ),
          ),
        );

        // Tỉ lệ cột: [mã, tên, ĐVT, đơn giá, VAT, SL, thành tiền].
        const f = [14, 30, 8, 15, 7, 6, 17];
        Widget headRow() => Container(
          color: const Color(0xFFFEF3C7),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              cell('Mã hàng', f[0], weight: FontWeight.w800, color: head),
              cell(
                'Tên sản phẩm / Thiết bị',
                f[1],
                weight: FontWeight.w800,
                color: head,
              ),
              cell(
                'ĐVT',
                f[2],
                align: TextAlign.center,
                weight: FontWeight.w800,
                color: head,
              ),
              cell(
                'Đơn giá (đ)',
                f[3],
                align: TextAlign.right,
                weight: FontWeight.w800,
                color: head,
              ),
              cell(
                'VAT',
                f[4],
                align: TextAlign.center,
                weight: FontWeight.w800,
                color: head,
              ),
              cell(
                'SL',
                f[5],
                align: TextAlign.center,
                weight: FontWeight.w800,
                color: head,
              ),
              cell(
                'Thành tiền (đ)',
                f[6],
                align: TextAlign.right,
                weight: FontWeight.w800,
                color: head,
              ),
            ],
          ),
        );
        Widget itemRow(QuotationItem i) => Container(
          decoration: const BoxDecoration(
            border: Border(top: BorderSide(color: Color(0xFFF1F5F9))),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              cell(
                i.code.toUpperCase().startsWith('PKG-') && i.code.length >= 20
                    ? 'Gói dịch vụ'
                    : i.code,
                f[0],
                weight: FontWeight.w800,
                color: const Color(0xFF0F172A),
              ),
              cell(
                i.name,
                f[1],
                weight: FontWeight.w600,
                color: const Color(0xFF1E293B),
                sub: i.notes,
              ),
              cell(
                i.unit,
                f[2],
                align: TextAlign.center,
                color: const Color(0xFF475569),
              ),
              cell(_money(i.unitPrice), f[3], align: TextAlign.right),
              cell(
                '${i.vatPercent.toStringAsFixed(0)}%',
                f[4],
                align: TextAlign.center,
                color: const Color(0xFF64748B),
              ),
              cell(
                '${i.quantity}',
                f[5],
                align: TextAlign.center,
                weight: FontWeight.w800,
              ),
              cell(
                _money(i.totalAmount),
                f[6],
                align: TextAlign.right,
                weight: FontWeight.w800,
                color: const Color(0xFF0B5E56),
              ),
            ],
          ),
        );
        return Column(
          children: [headRow(), for (final i in q.items) itemRow(i)],
        );
      },
    );
  }

  /// Màn hẹp (điện thoại): mỗi hạng mục hai dòng, không chia cột nên số tiền không bị bẻ dòng.
  /// Dòng 1: tên + thành tiền; dòng 2: mã · ĐVT · SL × đơn giá · VAT; dòng 3: ghi chú.
  Widget _compactItems(Quotation q) {
    const head = Color(0xFF451A03);
    Widget headRow() => Container(
      color: const Color(0xFFFEF3C7),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      child: const Row(
        children: [
          Expanded(
            child: Text(
              'Sản phẩm / Thiết bị',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w800,
                color: head,
              ),
            ),
          ),
          Text(
            'Thành tiền',
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w800,
              color: head,
            ),
          ),
        ],
      ),
    );
    Widget itemRow(QuotationItem i) => Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: const BoxDecoration(
        border: Border(top: BorderSide(color: Color(0xFFF1F5F9))),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Text(
                  i.name,
                  style: const TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    color: Color(0xFF1E293B),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Text(
                _money(i.totalAmount),
                style: const TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w800,
                  color: Color(0xFF0B5E56),
                ),
              ),
            ],
          ),
          const SizedBox(height: 2),
          Text(
            '${i.code.toUpperCase().startsWith('PKG-') && i.code.length >= 20 ? 'Gói dịch vụ' : i.code} · ${i.quantity} ${i.unit} × ${_money(i.unitPrice)} · VAT ${i.vatPercent.toStringAsFixed(0)}%',
            style: const TextStyle(fontSize: 11, color: Color(0xFF64748B)),
          ),
          if (i.notes?.isNotEmpty == true)
            Text(
              i.notes!,
              style: const TextStyle(
                fontSize: 10.5,
                fontStyle: FontStyle.italic,
                color: Color(0xFF64748B),
              ),
            ),
        ],
      ),
    );
    return Column(children: [headRow(), for (final i in q.items) itemRow(i)]);
  }

  Widget _noteBox(String title, String text) => Container(
    width: double.infinity,
    margin: const EdgeInsets.only(top: 8),
    padding: const EdgeInsets.all(10),
    decoration: BoxDecoration(
      color: const Color(0xFFF8FAFC),
      borderRadius: BorderRadius.circular(10),
      border: Border.all(color: const Color(0xFFE2E8F0)),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: const TextStyle(
            fontSize: 12.5,
            fontWeight: FontWeight.w700,
            color: Color(0xFF64748B),
          ),
        ),
        const SizedBox(height: 3),
        Text(text, style: const TextStyle(fontSize: 13.5, height: 1.35)),
      ],
    ),
  );
}
