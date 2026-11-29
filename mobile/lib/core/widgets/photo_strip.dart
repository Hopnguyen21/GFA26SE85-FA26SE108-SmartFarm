import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../utils/description_photos.dart';

const double _size = 64;

/// Dải ảnh thu nhỏ cuộn ngang: ảnh đã tải lên và ảnh đang chờ tải.
///
/// Không dùng ListView vì dải này nằm trong AlertDialog, nơi đo kích thước nội tại.
class PhotoStrip extends StatelessWidget {
  final List<String> urls;

  /// Ảnh chưa tải lên được, hiển thị từ dữ liệu trên máy.
  final List<Uint8List> pending;

  /// null: không cho gỡ ảnh.
  final ValueChanged<int>? onRemove;
  final ValueChanged<int>? onRemovePending;

  const PhotoStrip({
    super.key,
    required this.urls,
    this.pending = const [],
    this.onRemove,
    this.onRemovePending,
  });

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    scrollDirection: Axis.horizontal,
    child: Row(
      spacing: 8,
      children: [
        for (final (index, url) in urls.indexed)
          _Thumbnail(
            onRemove: onRemove == null ? null : () => onRemove!(index),
            child: GestureDetector(
              onTap: () => showPhotoGallery(
                context,
                urls,
                initialIndex: index,
                title: 'Xem lại ảnh đính kèm',
              ),
              child: Image.network(
                url,
                width: _size,
                height: _size,
                // Chỉ giới hạn một chiều khi giải mã để ảnh không bị méo.
                cacheWidth: 256,
                fit: BoxFit.cover,
                errorBuilder: (_, _, _) => const _BrokenThumbnail(),
              ),
            ),
          ),
        for (final (index, bytes) in pending.indexed)
          _Thumbnail(
            key: ValueKey('pending-photo-$index'),
            onRemove: onRemovePending == null
                ? null
                : () => onRemovePending!(index),
            child: Stack(
              alignment: Alignment.center,
              children: [
                Image.memory(
                  bytes,
                  width: _size,
                  height: _size,
                  cacheWidth: 256,
                  fit: BoxFit.cover,
                  errorBuilder: (_, _, _) => const _BrokenThumbnail(),
                ),
                Container(
                  width: _size,
                  height: _size,
                  color: Colors.black38,
                  child: const Icon(
                    Icons.cloud_off_rounded,
                    color: Colors.white,
                    semanticLabel: 'Ảnh chưa tải lên',
                  ),
                ),
              ],
            ),
          ),
      ],
    ),
  );
}

class _Thumbnail extends StatelessWidget {
  final Widget child;
  final VoidCallback? onRemove;
  const _Thumbnail({super.key, required this.child, this.onRemove});

  @override
  Widget build(BuildContext context) => Stack(
    children: [
      ClipRRect(borderRadius: BorderRadius.circular(8), child: child),
      if (onRemove != null)
        Positioned(
          top: 2,
          right: 2,
          child: GestureDetector(
            onTap: onRemove,
            child: Container(
              padding: const EdgeInsets.all(2),
              decoration: const BoxDecoration(
                color: Colors.black54,
                shape: BoxShape.circle,
              ),
              child: const Icon(
                Icons.close_rounded,
                size: 14,
                color: Colors.white,
              ),
            ),
          ),
        ),
    ],
  );
}

class _BrokenThumbnail extends StatelessWidget {
  const _BrokenThumbnail();

  @override
  Widget build(BuildContext context) => Container(
    width: _size,
    height: _size,
    color: const Color(0xFFE2E8F0),
    child: const Icon(
      Icons.broken_image_rounded,
      size: 24,
      color: Color(0xFF94A3B8),
    ),
  );
}

/// Mô tả của yêu cầu hỗ trợ/triển khai: phần chữ, kèm ảnh bấm xem được thay cho link.
class DescriptionWithPhotos extends StatelessWidget {
  final String description;
  final TextStyle? style;
  const DescriptionWithPhotos(this.description, {super.key, this.style});

  @override
  Widget build(BuildContext context) {
    final parts = splitPhotos(description);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(parts.text, style: style),
        if (parts.photos.isNotEmpty) ...[
          const SizedBox(height: 8),
          PhotoStrip(urls: parts.photos),
        ],
      ],
    );
  }
}

/// Xem ảnh cỡ lớn, phóng to/thu nhỏ được.
Future<void> showPhotoPreview(
  BuildContext context,
  String url,
) => showPhotoGallery(context, [url], title: 'Xem lại ảnh đính kèm');

/// Mở thư viện xem danh sách ảnh minh chứng (hỗ trợ chuyển ảnh, zoom, copy link).
Future<void> showPhotoGallery(
  BuildContext context,
  List<String> urls, {
  int initialIndex = 0,
  String title = 'Ảnh minh chứng thực địa',
}) {
  if (urls.isEmpty) return Future.value();
  return showDialog<void>(
    context: context,
    builder: (ctx) => _PhotoGalleryDialog(
      urls: urls,
      initialIndex: initialIndex,
      title: title,
    ),
  );
}

class _PhotoGalleryDialog extends StatefulWidget {
  final List<String> urls;
  final int initialIndex;
  final String title;

  const _PhotoGalleryDialog({
    required this.urls,
    this.initialIndex = 0,
    required this.title,
  });

  @override
  State<_PhotoGalleryDialog> createState() => _PhotoGalleryDialogState();
}

class _PhotoGalleryDialogState extends State<_PhotoGalleryDialog> {
  late int _currentIndex;
  late final PageController _pageController;

  @override
  void initState() {
    super.initState();
    _currentIndex = widget.initialIndex.clamp(0, widget.urls.length - 1);
    _pageController = PageController(initialPage: _currentIndex);
  }

  @override
  void dispose() {
    _pageController.dispose();
    super.dispose();
  }

  void _goTo(int page) {
    if (page < 0 || page >= widget.urls.length) return;
    _pageController.animateToPage(
      page,
      duration: const Duration(milliseconds: 250),
      curve: Curves.easeInOut,
    );
  }

  Future<void> _copyCurrentUrl() async {
    final url = widget.urls[_currentIndex];
    await Clipboard.setData(ClipboardData(text: url));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Đã sao chép liên kết ảnh vào bộ nhớ tạm.'),
        duration: Duration(seconds: 2),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final count = widget.urls.length;

    return Dialog(
      backgroundColor: const Color(0xFF0F172A),
      elevation: 0,
      shadowColor: Colors.transparent,
      surfaceTintColor: Colors.transparent,
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      clipBehavior: Clip.antiAlias,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxHeight: 620, maxWidth: 600),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // Top Bar
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
              child: Row(
                children: [
                  const Icon(
                    Icons.photo_library_outlined,
                    color: Colors.white70,
                    size: 18,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      count > 1
                          ? '${widget.title} (${_currentIndex + 1}/$count)'
                          : widget.title,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 14,
                        fontWeight: FontWeight.bold,
                      ),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  IconButton(
                    icon: const Icon(
                      Icons.copy_rounded,
                      color: Colors.white70,
                      size: 18,
                    ),
                    onPressed: _copyCurrentUrl,
                    tooltip: 'Sao chép link ảnh',
                  ),
                  IconButton(
                    icon: const Icon(
                      Icons.close_rounded,
                      color: Colors.white,
                      size: 22,
                    ),
                    onPressed: () => Navigator.pop(context),
                    tooltip: 'Đóng',
                  ),
                ],
              ),
            ),
            const Divider(height: 1, color: Colors.white24),

            // Image Area
            Flexible(
              child: count == 1
                  ? _buildImage(widget.urls[0])
                  : PageView.builder(
                      controller: _pageController,
                      itemCount: count,
                      onPageChanged: (idx) =>
                          setState(() => _currentIndex = idx),
                      itemBuilder: (ctx, idx) =>
                          _buildImage(widget.urls[idx]),
                    ),
            ),

            // Bottom Navigation Bar (khi có nhiều hơn 1 ảnh)
            if (count > 1) ...[
              const Divider(height: 1, color: Colors.white24),
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 6,
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    TextButton.icon(
                      onPressed: _currentIndex > 0
                          ? () => _goTo(_currentIndex - 1)
                          : null,
                      icon: const Icon(Icons.chevron_left_rounded, size: 18),
                      label: const Text('Trước'),
                      style: TextButton.styleFrom(
                        foregroundColor: Colors.white,
                        disabledForegroundColor: Colors.white24,
                      ),
                    ),
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        for (int i = 0; i < count; i++)
                          GestureDetector(
                            onTap: () => _goTo(i),
                            child: Container(
                              margin: const EdgeInsets.symmetric(
                                horizontal: 3,
                              ),
                              width: i == _currentIndex ? 16 : 6,
                              height: 6,
                              decoration: BoxDecoration(
                                color: i == _currentIndex
                                    ? const Color(0xFF10B981)
                                    : Colors.white24,
                                borderRadius: BorderRadius.circular(3),
                              ),
                            ),
                          ),
                      ],
                    ),
                    TextButton.icon(
                      onPressed: _currentIndex < count - 1
                          ? () => _goTo(_currentIndex + 1)
                          : null,
                      icon: const Icon(Icons.chevron_right_rounded, size: 18),
                      label: const Text('Tiếp'),
                      style: TextButton.styleFrom(
                        foregroundColor: Colors.white,
                        disabledForegroundColor: Colors.white24,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildImage(String url) {
    return InteractiveViewer(
      minScale: 0.5,
      maxScale: 4.0,
      child: Center(
        child: Image.network(
          url,
          fit: BoxFit.contain,
          loadingBuilder: (context, child, progress) {
            if (progress == null) return child;
            return const Padding(
              padding: EdgeInsets.all(48),
              child: Center(
                child: CircularProgressIndicator(
                  color: Colors.white,
                  strokeWidth: 3,
                ),
              ),
            );
          },
          errorBuilder: (_, _, _) => const Padding(
            padding: EdgeInsets.symmetric(horizontal: 24, vertical: 40),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.broken_image_rounded,
                  size: 48,
                  color: Color(0xFF94A3B8),
                ),
                SizedBox(height: 12),
                Text(
                  'Không thể tải ảnh minh chứng',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 14,
                    fontWeight: FontWeight.bold,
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
