import 'package:flutter/material.dart';

/// Thanh phân trang gọn cho danh sách nhiều dữ liệu trên Mobile.
/// Tự ẩn khi [totalItems] <= [pageSize], nút đạt tối thiểu 44dp và không tràn ở 320px/1.3×.
class ListPaginationBar extends StatelessWidget {
  const ListPaginationBar({
    super.key,
    required this.page,
    required this.pageSize,
    required this.totalItems,
    required this.onPageChanged,
    this.itemLabel = 'mục',
  });

  /// Trang hiện tại (bắt đầu từ 1).
  final int page;
  final int pageSize;
  final int totalItems;
  final ValueChanged<int> onPageChanged;
  final String itemLabel;

  @override
  Widget build(BuildContext context) {
    if (totalItems <= pageSize) return const SizedBox.shrink();
    final totalPages = (totalItems + pageSize - 1) ~/ pageSize;
    final safePage = page.clamp(1, totalPages);
    final start = (safePage - 1) * pageSize + 1;
    final end = (safePage * pageSize).clamp(1, totalItems);

    return Padding(
      padding: const EdgeInsets.only(top: 10, bottom: 4),
      child: Column(
        children: [
          Text(
            'Hiển thị $start–$end / $totalItems $itemLabel',
            style: const TextStyle(
              fontSize: 12,
              color: Color(0xFF64748B),
              fontFeatures: [FontFeature.tabularFigures()],
            ),
          ),
          const SizedBox(height: 8),
          Wrap(
            alignment: WrapAlignment.center,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 10,
            runSpacing: 8,
            children: [
              OutlinedButton.icon(
                onPressed: safePage > 1
                    ? () => onPageChanged(safePage - 1)
                    : null,
                style: OutlinedButton.styleFrom(
                  foregroundColor: const Color(0xFF0F172A),
                  side: const BorderSide(color: Color(0xFFE2E8F0)),
                  minimumSize: const Size(0, 44),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
                icon: const Icon(Icons.chevron_left_rounded, size: 18),
                label: const Text('Trước'),
              ),
              Text(
                'Trang $safePage / $totalPages',
                style: const TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                  color: Color(0xFF334155),
                  fontFeatures: [FontFeature.tabularFigures()],
                ),
              ),
              OutlinedButton.icon(
                onPressed: safePage < totalPages
                    ? () => onPageChanged(safePage + 1)
                    : null,
                style: OutlinedButton.styleFrom(
                  foregroundColor: const Color(0xFF0F172A),
                  side: const BorderSide(color: Color(0xFFE2E8F0)),
                  minimumSize: const Size(0, 44),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
                iconAlignment: IconAlignment.end,
                icon: const Icon(Icons.chevron_right_rounded, size: 18),
                label: const Text('Sau'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
