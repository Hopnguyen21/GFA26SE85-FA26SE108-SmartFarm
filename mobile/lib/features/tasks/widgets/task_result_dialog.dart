import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../../../core/models/models.dart';
import '../../../core/providers/farm_provider.dart';
import '../../../core/services/offline_task_draft_service.dart';
import '../../../core/services/pending_photo_store.dart';
import '../../../core/services/photo_upload.dart';
import '../../../core/services/recoverable_photo_picker.dart';
import '../../../core/utils/haptics.dart';
import '../../../core/utils/user_error.dart';
import '../../../core/widgets/photo_strip.dart';
import '../../zones/widgets/record_yield_dialog.dart' show harvestQualityGrades;

/// Số ảnh tối đa cho một kết quả công việc (khớp giới hạn của máy chủ).
const kMaxTaskPhotos = 10;

/// Ảnh chưa tải lên được. [id] null khi không ghi được ra máy (chỉ giữ trong bộ nhớ).
class _PendingPhoto {
  final String? id;
  final PreparedPhoto photo;
  const _PendingPhoto(this.id, this.photo);
}

class TaskResultDialog extends StatefulWidget {
  final TaskModel task;
  final FarmProvider provider;
  const TaskResultDialog({
    super.key,
    required this.task,
    required this.provider,
  });

  @override
  State<TaskResultDialog> createState() => _TaskResultDialogState();
}

class _TaskResultDialogState extends State<TaskResultDialog> {
  late final TextEditingController _ctrl;
  // Việc thu hoạch: số kg đã hái được ghi thành một đợt thu hoạch của vụ.
  final _kgCtrl = TextEditingController();
  String? _harvestGrade;
  bool get _isHarvest =>
      widget.task.taskType == 'Harvesting' &&
      (widget.task.plantingSeasonId ?? '').isNotEmpty;
  bool _submitting = false;
  bool _uploadingImage = false;
  final List<String> _imageUrls = [];
  final List<_PendingPhoto> _pending = [];
  String? _localError;
  bool _hasDraftRestored = false;
  bool _draftLoaded = false;
  bool _closing = false;

  String get _photoOwner => 'task:${widget.task.taskId}';
  bool get _isFull => _imageUrls.length + _pending.length >= kMaxTaskPhotos;

  @override
  void initState() {
    super.initState();
    _ctrl = TextEditingController();
    _restore();
  }

  /// Nạp bản nháp rồi gắn lại ảnh bị gián đoạn (nếu app bị đóng khi đang chụp/chọn ảnh cho công việc này).
  Future<void> _restore() async {
    await _checkOfflineDraft();
    if (!mounted) return;
    _draftLoaded = true;
    await _addPhoto(() => RecoverablePhotoPicker.recover(_photoOwner));
  }

  /// Lưu nội dung đang nhập; đã xoá hết thì xoá luôn bản nháp cũ.
  Future<void> _saveDraft() async {
    final text = _ctrl.text.trim();
    final pendingIds = [for (final item in _pending) ?item.id];
    try {
      if (text.isNotEmpty || _imageUrls.isNotEmpty || pendingIds.isNotEmpty) {
        await OfflineTaskDraftService.saveDraft(
          taskId: widget.task.taskId,
          result: text,
          imageUrls: List.of(_imageUrls),
          pendingPhotos: pendingIds,
        );
      } else if (_draftLoaded) {
        await OfflineTaskDraftService.clearDraft(widget.task.taskId);
      }
    } catch (_) {}
  }

  /// Đóng hộp thoại (nút "Quay lại" hoặc nút Back của máy): luôn lưu nháp; ảnh đang tải thì hỏi trước.
  Future<void> _close() async {
    if (_submitting || _closing) return;
    _closing = true;
    try {
      if (_uploadingImage) {
        final leave = await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: const Text('Ảnh đang tải lên'),
            content: const Text(
              'Thoát bây giờ thì ảnh đang tải sẽ không được đính kèm. Mô tả và các ảnh đã tải xong vẫn được lưu nháp.',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('Chờ tải xong'),
              ),
              TextButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text('Vẫn thoát'),
              ),
            ],
          ),
        );
        if (leave != true || !mounted) return;
      }
      // Không chờ ghi xong: việc đóng hộp thoại không được phụ thuộc vào bộ nhớ thiết bị.
      _saveDraft().ignore();
      if (mounted) Navigator.pop(context, false);
    } finally {
      _closing = false;
    }
  }

  Future<void> _checkOfflineDraft() async {
    final draft = await OfflineTaskDraftService.getDraft(widget.task.taskId);
    if (draft == null) return;
    final pending = <_PendingPhoto>[];
    for (final id in draft.pendingPhotos) {
      final bytes = await PendingPhotoStore.read(id);
      if (bytes == null) continue;
      pending.add(
        _PendingPhoto(
          id,
          PreparedPhoto(
            fileName: PendingPhotoStore.fileNameOf(id),
            bytes: bytes,
          ),
        ),
      );
    }
    if (!mounted) return;
    setState(() {
      if (draft.result.isNotEmpty) _ctrl.text = draft.result;
      _imageUrls.addAll(draft.imageUrls);
      _pending.addAll(pending);
      _hasDraftRestored = true;
    });
  }

  @override
  void dispose() {
    _ctrl.dispose();
    _kgCtrl.dispose();
    super.dispose();
  }

  Future<void> _pickAndUploadImage({
    bool camera = false,
  }) => _addPhoto(() async {
    // Lưu mô tả trước khi rời app sang camera/thư viện, phòng khi Android đóng app.
    await _saveDraft();
    return RecoverablePhotoPicker.pick(
      owner: _photoOwner,
      source: camera ? ImageSource.camera : ImageSource.gallery,
    );
  });

  Future<void> _addPhoto(Future<XFile?> Function() source) async {
    if (_uploadingImage || _submitting || _isFull) return;
    setState(() {
      _uploadingImage = true;
      _localError = null;
    });
    try {
      final file = await source();
      if (!mounted || file == null) return;
      final photo = await PreparedPhoto.fromFile(file);
      if (!mounted) return;
      try {
        final url = await photo.upload('tasks');
        if (mounted) setState(() => _imageUrls.add(url));
      } catch (error) {
        if (mounted) await _keepForRetry(photo, error);
      }
    } catch (error) {
      if (mounted) {
        setState(
          () => _localError = 'Không thể thêm ảnh: ${userFacingError(error)}',
        );
      }
    } finally {
      if (mounted) setState(() => _uploadingImage = false);
    }
  }

  /// Tải lên thất bại (mất mạng...): giữ ảnh trên máy và ghi vào bản nháp để thử lại.
  Future<void> _keepForRetry(PreparedPhoto photo, Object error) async {
    String? id;
    try {
      id = await PendingPhotoStore.save(photo.fileName, photo.bytes);
    } catch (_) {}
    if (!mounted) return;
    setState(() {
      _pending.add(_PendingPhoto(id, photo));
      _localError =
          'Chưa tải được ảnh: ${userFacingError(error)} Ảnh vẫn được giữ, bấm "Thử tải lại" khi có mạng.';
    });
    await _saveDraft();
  }

  /// Tải lần lượt các ảnh đang chờ. Dừng ở ảnh lỗi đầu tiên và trả về lỗi đó; null khi đã tải hết.
  Future<Object?> _uploadPending() async {
    while (mounted && _pending.isNotEmpty) {
      final item = _pending.first;
      try {
        final url = await item.photo.upload('tasks');
        if (!mounted) return null;
        setState(() {
          _pending.remove(item);
          _imageUrls.add(url);
        });
      } catch (error) {
        return error;
      }
      // Ghi nháp trước rồi mới xoá tệp: bị đóng giữa chừng cũng không mất ảnh.
      await _saveDraft();
      if (item.id != null) await PendingPhotoStore.delete(item.id!);
    }
    return null;
  }

  Future<void> _retryPending() async {
    if (_uploadingImage || _submitting) return;
    setState(() {
      _uploadingImage = true;
      _localError = null;
    });
    final error = await _uploadPending();
    if (!mounted) return;
    setState(() {
      _uploadingImage = false;
      if (error != null) {
        _localError = 'Chưa tải được ảnh: ${userFacingError(error)}';
      }
    });
  }

  Future<void> _removePending(int index) async {
    final item = _pending[index];
    setState(() => _pending.removeAt(index));
    await _saveDraft();
    if (item.id != null) await PendingPhotoStore.delete(item.id!);
  }

  Future<void> _submit() async {
    if (_submitting || _uploadingImage) return;
    final text = _ctrl.text.trim();
    if (text.isEmpty) {
      setState(() => _localError = 'Vui lòng nhập mô tả kết quả đã làm.');
      return;
    }
    final kgText = _kgCtrl.text.trim().replaceAll(',', '.');
    final kg = kgText.isEmpty ? null : double.tryParse(kgText);
    if (_isHarvest &&
        kgText.isNotEmpty &&
        (kg == null || !kg.isFinite || kg < 0.01 || kg > 999999999)) {
      setState(
        () => _localError =
            'Số kg thu hoạch phải từ 0,01 đến 999.999.999 kg (bỏ trống nếu chưa cân).',
      );
      return;
    }
    setState(() {
      _submitting = true;
      _localError = null;
    });
    // Không nộp thiếu ảnh: ảnh đang chờ phải tải lên xong (hoặc được người dùng xoá).
    final uploadError = await _uploadPending();
    if (!mounted) return;
    if (uploadError != null) {
      await _saveDraft();
      if (!mounted) return;
      AppHaptics.warning();
      setState(() {
        _submitting = false;
        _localError =
            'Còn ${_pending.length} ảnh chưa tải lên được: ${userFacingError(uploadError)} Thử lại khi có mạng, hoặc xoá ảnh đó rồi nộp.';
      });
      return;
    }
    final error = await widget.provider.performTaskAction(
      widget.task.taskId,
      'Complete',
      result: text,
      imageUrls: _imageUrls.isNotEmpty ? _imageUrls : null,
      harvestedKg: _isHarvest ? kg : null,
      harvestQualityGrade: _isHarvest && kg != null ? _harvestGrade : null,
    );
    if (!mounted) return;
    if (error == null) {
      try {
        await OfflineTaskDraftService.clearDraft(widget.task.taskId);
      } catch (_) {}
      AppHaptics.success();
      if (!mounted) return;
      Navigator.pop(context, true);
    } else {
      await _saveDraft();
      if (!mounted) return;
      AppHaptics.warning();
      setState(() {
        _submitting = false;
        _localError = 'Không thể gửi: $error. Đã lưu bản nháp vào thiết bị.';
      });
    }
  }

  bool get _canUseCamera {
    try {
      return ImagePicker().supportsImageSource(ImageSource.camera);
    } catch (_) {
      return false;
    }
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _close();
      },
      child: _buildDialog(context),
    );
  }

  Widget _buildDialog(BuildContext context) {
    return AlertDialog(
      title: const Text(
        'Nộp Kết Quả Công Việc Thực Địa',
        style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
      ),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (_hasDraftRestored)
              Container(
                margin: const EdgeInsets.only(bottom: 10),
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 6,
                ),
                decoration: BoxDecoration(
                  color: const Color(0xFFFEF3C7),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: const Color(0xFFFDE68A)),
                ),
                child: Row(
                  children: [
                    const Icon(
                      Icons.offline_pin_rounded,
                      size: 16,
                      color: Color(0xFF92400E),
                    ),
                    const SizedBox(width: 6),
                    const Expanded(
                      child: Text(
                        'Đã nạp lại bản nháp chưa gửi trước đó trên thiết bị.',
                        style: TextStyle(
                          fontSize: 11,
                          color: Color(0xFF92400E),
                        ),
                      ),
                    ),
                    GestureDetector(
                      onTap: () async {
                        if (_submitting || _uploadingImage) return;
                        await OfflineTaskDraftService.clearDraft(
                          widget.task.taskId,
                        );
                        if (mounted) {
                          setState(() {
                            _ctrl.clear();
                            _imageUrls.clear();
                            // Xoá cả tệp ảnh chờ tải của bản nháp bị bỏ.
                            for (final p in _pending) {
                              if (p.id != null) {
                                PendingPhotoStore.delete(p.id!).ignore();
                              }
                            }
                            _pending.clear();
                            _hasDraftRestored = false;
                          });
                        }
                      },
                      child: const Padding(
                        padding: EdgeInsets.symmetric(horizontal: 4),
                        child: Text(
                          'Xóa nháp',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.bold,
                            color: Color(0xFFB45309),
                            decoration: TextDecoration.underline,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: const Color(0xFFECFDF5),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: const Color(0xFFA7F3D0)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    widget.task.title,
                    style: const TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 12.5,
                    ),
                  ),
                  Text(
                    (widget.task.description ?? '').isNotEmpty
                        ? widget.task.description!
                        : 'Kiểm tra và thực hiện công việc được giao tại khu vực.',
                    style: const TextStyle(
                      fontSize: 12,
                      color: Color(0xFF065F46),
                    ),
                  ),
                  Text(
                    widget.task.zoneName,
                    style: const TextStyle(
                      fontSize: 12,
                      color: Color(0xFF047857),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 10),
            const Text(
              'Mô tả kết quả đã làm *',
              style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 4),
            TextField(
              controller: _ctrl,
              maxLines: 3,
              decoration: const InputDecoration(
                hintText:
                    'Ví dụ: Đã kiểm tra xong toàn bộ đầu vòi phun sương, vệ sinh 1 vòi nghẹt, cây phát triển đồng đều...',
                hintStyle: TextStyle(fontSize: 12),
                border: OutlineInputBorder(),
              ),
            ),
            if (_isHarvest) ...[
              const SizedBox(height: 10),
              TextField(
                key: const Key('task_harvest_kg'),
                controller: _kgCtrl,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                decoration: const InputDecoration(
                  labelText: 'Số kg đã thu hoạch',
                  helperText:
                      'Được cộng vào sản lượng của vụ. Bỏ trống nếu chưa cân.',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 8),
              DropdownButtonFormField<String>(
                isExpanded: true,
                initialValue: _harvestGrade,
                decoration: const InputDecoration(
                  labelText: 'Phân loại chất lượng',
                  border: OutlineInputBorder(),
                ),
                items: [
                  for (final g in harvestQualityGrades)
                    DropdownMenuItem(
                      value: g,
                      child: Text(
                        g,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 13),
                      ),
                    ),
                ],
                onChanged: (v) => setState(() => _harvestGrade = v),
              ),
            ],
            const SizedBox(height: 10),
            const Text(
              'Ảnh minh chứng',
              style: TextStyle(fontWeight: FontWeight.bold),
            ),
            Wrap(
              spacing: 8,
              children: [
                if (_canUseCamera)
                  OutlinedButton.icon(
                    onPressed: _submitting || _uploadingImage || _isFull
                        ? null
                        : () => _pickAndUploadImage(camera: true),
                    icon: const Icon(Icons.photo_camera_outlined),
                    label: const Text('Chụp ảnh'),
                  ),
                OutlinedButton.icon(
                  onPressed: _submitting || _uploadingImage || _isFull
                      ? null
                      : () => _pickAndUploadImage(),
                  icon: const Icon(Icons.add_photo_alternate_outlined),
                  label: const Text('Chọn ảnh'),
                ),
              ],
            ),
            if (_uploadingImage) const LinearProgressIndicator(),
            if (_imageUrls.isNotEmpty || _pending.isNotEmpty) ...[
              const SizedBox(height: 6),
              PhotoStrip(
                urls: _imageUrls,
                pending: [for (final item in _pending) item.photo.bytes],
                onRemove: _submitting || _uploadingImage
                    ? null
                    : (index) => setState(() => _imageUrls.removeAt(index)),
                onRemovePending: _submitting || _uploadingImage
                    ? null
                    : _removePending,
              ),
            ],
            if (_pending.isNotEmpty)
              Wrap(
                spacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(
                    '${_pending.length} ảnh chưa tải lên',
                    style: const TextStyle(
                      fontSize: 11,
                      color: Color(0xFF92400E),
                    ),
                  ),
                  TextButton.icon(
                    onPressed: _submitting || _uploadingImage
                        ? null
                        : _retryPending,
                    icon: const Icon(Icons.cloud_upload_outlined, size: 16),
                    label: const Text('Thử tải lại'),
                  ),
                ],
              ),
            if (_isFull)
              const Text(
                'Đã đủ $kMaxTaskPhotos ảnh.',
                style: TextStyle(fontSize: 11, color: Color(0xFF64748B)),
              ),
            if (_localError != null) ...[
              const SizedBox(height: 6),
              Text(
                _localError!,
                style: const TextStyle(fontSize: 11, color: Color(0xFFDC2626)),
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _submitting ? null : _close,
          child: const Text('Quay lại'),
        ),
        FilledButton(
          style: FilledButton.styleFrom(
            backgroundColor: const Color(0xFF047857),
          ),
          onPressed: _submitting || _uploadingImage ? null : _submit,
          child: Text(_submitting ? 'Đang gửi...' : 'Nộp kết quả'),
        ),
      ],
    );
  }
}
