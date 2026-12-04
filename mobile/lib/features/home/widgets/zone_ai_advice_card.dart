import 'package:flutter/material.dart';
import '../../../core/services/api_service.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/ai_text.dart';
import '../../../core/widgets/auto_refresh.dart';
import '../../ai/ai_screen.dart';

/// Khuyến nghị AI **còn hiệu lực** mới nhất của Zone đang chọn, lấy từ backend (GET /zones/{id}/ai/history), như thẻ
/// trên web. Tải lại khi thẻ hiện ra (kể cả lúc quay lại từ màn AI), khi mở lại ứng dụng và mỗi 30 giây.
/// Không có nội dung cố định: không có khuyến nghị còn hiệu lực thì mời hỏi AI; lỗi thì báo lỗi.
class ZoneAiAdviceCard extends StatefulWidget {
  final String zoneId;
  final String zoneName;
  const ZoneAiAdviceCard({
    super.key,
    required this.zoneId,
    required this.zoneName,
  });

  @override
  State<ZoneAiAdviceCard> createState() => _ZoneAiAdviceCardState();
}

class _ZoneAiAdviceCardState extends State<ZoneAiAdviceCard> {
  /// Lịch sử tải được gần nhất của Zone; null khi chưa tải được lần nào.
  List<Map<String, dynamic>>? _history;
  bool _failed = false;

  /// Zone đang có yêu cầu bay, để lượt định kỳ không gửi chồng.
  String? _loadingZoneId;

  Future<void> _refresh() async {
    final zoneId = widget.zoneId;
    if (_loadingZoneId == zoneId) return;
    _loadingZoneId = zoneId;
    try {
      final history = await AiApi.getAiHistory(zoneId);
      // Phản hồi về trễ sau khi đã đổi Zone thì bỏ.
      if (!mounted || widget.zoneId != zoneId) return;
      setState(() {
        _history = history;
        _failed = false;
      });
    } catch (_) {
      // Lỗi tải nền giữ bản đã có; vẫn dựng lại để khuyến nghị vừa hết hạn được ẩn.
      if (mounted && widget.zoneId == zoneId) setState(() => _failed = true);
    } finally {
      if (_loadingZoneId == zoneId) _loadingZoneId = null;
    }
  }

  @override
  void didUpdateWidget(ZoneAiAdviceCard old) {
    super.didUpdateWidget(old);
    if (old.zoneId != widget.zoneId) {
      // Không giữ khuyến nghị của Zone cũ dưới tên Zone mới.
      _history = null;
      _failed = false;
      _refresh();
    }
  }

  /// Cùng điều kiện với web: có hành động đề xuất, trạng thái Ready, chưa hết hạn; lấy bản mới nhất.
  static Map<String, dynamic>? _activeOf(List<Map<String, dynamic>> history) {
    final now = DateTime.now().toUtc();
    bool usable(Map<String, dynamic> h) {
      final until = DateTime.tryParse('${h['validUntilUtc'] ?? ''}');
      return h['isActionable'] == true &&
          '${h['proposedAction'] ?? ''}'.isNotEmpty &&
          '${h['status'] ?? ''}'.toLowerCase() == 'ready' &&
          (until == null || until.isAfter(now));
    }

    DateTime when(Map<String, dynamic> h) =>
        DateTime.tryParse('${h['createdAtUtc'] ?? ''}') ?? DateTime(2000);
    final active = history.where(usable).toList()
      ..sort((a, b) => when(b).compareTo(when(a)));
    return active.firstOrNull;
  }

  String _ago(DateTime utc) {
    final d = DateTime.now().difference(utc.toLocal());
    if (d.inMinutes < 1) return 'vừa xong';
    if (d.inMinutes < 60) return '${d.inMinutes} phút trước';
    if (d.inHours < 24) return '${d.inHours} giờ trước';
    return '${d.inDays} ngày trước';
  }

  /// Giới hạn dữ liệu backend gửi kèm khuyến nghị (như web: nối bằng "; "); rỗng thì không hiện khung.
  String _limitations(Object? raw) => raw is List
      ? raw
            .map((x) => localizeAiMissingData(cleanTechnicalIds('${x ?? ''}')))
            .where((x) => x.isNotEmpty)
            .join('; ')
      : '';

  @override
  Widget build(BuildContext context) => AutoRefresh(
    onRefresh: _refresh,
    interval: const Duration(seconds: 30),
    child: _card(context),
  );

  Widget _card(BuildContext context) {
    final history = _history;
    final loading = history == null && !_failed;
    final h = history == null ? null : _activeOf(history);
    final created = h == null
        ? null
        : DateTime.tryParse('${h['createdAtUtc'] ?? ''}');
    final summary = localizeAiMissingData(
      cleanTechnicalIds('${h?['summary'] ?? h?['details'] ?? ''}'.trim()),
    );
    // Backend gửi độ tin cậy 0..1; không có thì không tự đặt số.
    final confidence = h?['confidence'];
    final limitations = _limitations(h?['limitations']);
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.primarySoft,
        borderRadius: BorderRadius.circular(AppSpacing.radiusLg),
        border: Border.all(color: const Color(0xFFA7F3D0)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(
                Icons.psychology_outlined,
                color: AppColors.ink,
                size: 20,
              ),
              const SizedBox(width: AppSpacing.sm),
              const Expanded(
                child: Text(
                  'Trợ lý AI Nông học',
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.bold,
                    color: AppColors.ink,
                  ),
                ),
              ),
              if (created != null)
                Text(
                  _ago(created.toUtc()),
                  style: const TextStyle(
                    fontSize: 11,
                    color: AppColors.textMuted,
                  ),
                ),
            ],
          ),
          if (confidence is num) ...[
            const SizedBox(height: AppSpacing.sm),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: const Color(0xFF6EE7B7)),
              ),
              child: Text(
                'Độ tin cậy: ${(confidence * 100).round()}%',
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.bold,
                  color: Color(0xFF065F46),
                ),
              ),
            ),
          ],
          const SizedBox(height: AppSpacing.sm),
          if (loading)
            const LinearProgressIndicator(minHeight: 2)
          else if (history == null)
            const Text(
              'Không tải được khuyến nghị gần nhất.',
              style: TextStyle(fontSize: 13, color: AppColors.danger),
            )
          else if (h == null)
            const Text(
              'Chưa có khuyến nghị AI còn hiệu lực được lưu cho Zone này. Hỏi AI để nhận tư vấn theo số liệu cảm biến và tiêu chuẩn VietGAP.',
              style: TextStyle(
                fontSize: 13,
                color: AppColors.textMuted,
                height: 1.4,
              ),
            )
          else
            Text(
              summary,
              maxLines: 4,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 13,
                color: AppColors.text,
                height: 1.4,
              ),
            ),
          if (limitations.isNotEmpty) ...[
            const SizedBox(height: AppSpacing.sm),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: const Color(0xFFA7F3D0)),
              ),
              child: Text.rich(
                TextSpan(
                  text: 'Giới hạn dữ liệu: ',
                  style: const TextStyle(
                    fontWeight: FontWeight.bold,
                    color: AppColors.ink,
                  ),
                  children: [
                    TextSpan(
                      text: limitations,
                      style: const TextStyle(
                        fontWeight: FontWeight.normal,
                        color: AppColors.textMuted,
                      ),
                    ),
                  ],
                ),
                style: const TextStyle(fontSize: 12, height: 1.4),
              ),
            ),
          ],
          const SizedBox(height: AppSpacing.md),
          Row(
            children: [
              Expanded(
                child: h == null
                    ? const SizedBox.shrink()
                    : Text(
                        'Khu vực: ${widget.zoneName}',
                        style: const TextStyle(
                          fontSize: 12,
                          color: AppColors.textMuted,
                        ),
                      ),
              ),
              const SizedBox(width: AppSpacing.sm),
              FilledButton.icon(
                onPressed: () => Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (_) =>
                        AiAssistantScreen(initialZoneId: widget.zoneId),
                  ),
                ),
                icon: const Icon(Icons.chat_bubble_outline, size: 18),
                label: Text(h == null ? 'Hỏi AI' : 'Xem & hỏi thêm'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
