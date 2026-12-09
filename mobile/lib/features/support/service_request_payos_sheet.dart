import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../core/services/api_service.dart';
import '../../core/utils/haptics.dart';
import '../../core/utils/user_error.dart';
import 'quotation_editor.dart' show formatMoney;

/// Bảng thanh toán PayOS (VietQR thật) cho đợt cọc 30% (`DEPOSIT_30`) hoặc nghiệm thu 70% (`FINAL_70`).
/// Trả về mã tham chiếu giao dịch đã được PayOS xác nhận `PAID` (hoặc `null` nếu người dùng đóng).
Future<String?> showServiceRequestPayOSSheet(
  BuildContext context, {
  required String serviceRequestId,
  required String stage,
  required String title,
  required double amount,
}) => showModalBottomSheet<String>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  backgroundColor: Colors.transparent,
  builder: (_) => _ServiceRequestPayOSSheet(
    serviceRequestId: serviceRequestId,
    stage: stage,
    title: title,
    amount: amount,
  ),
);

class _ServiceRequestPayOSSheet extends StatefulWidget {
  final String serviceRequestId;
  final String stage;
  final String title;
  final double amount;

  const _ServiceRequestPayOSSheet({
    required this.serviceRequestId,
    required this.stage,
    required this.title,
    required this.amount,
  });

  @override
  State<_ServiceRequestPayOSSheet> createState() =>
      _ServiceRequestPayOSSheetState();
}

class _ServiceRequestPayOSSheetState extends State<_ServiceRequestPayOSSheet>
    with WidgetsBindingObserver {
  PayOSPaymentLinkModel? _link;
  bool _loading = true;
  bool _checking = false;
  bool _pollInFlight = false;
  bool _done = false;
  String? _closedStatus; // 'CANCELLED' | 'EXPIRED'
  int? _reviewOrderCode; // 'REQUIRES_REVIEW' — chặn tạo mã mới tránh trả trùng
  String? _error;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _createLink();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _timer?.cancel();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _poll();
  }

  bool get _waiting =>
      _link != null &&
      !_done &&
      _closedStatus == null &&
      _reviewOrderCode == null;

  Future<void> _createLink() async {
    _timer?.cancel();
    setState(() {
      _loading = true;
      _error = null;
      _closedStatus = null;
      _reviewOrderCode = null;
    });
    try {
      final link = await PaymentApi.createServiceRequestPayment(
        widget.serviceRequestId,
        stage: widget.stage,
      );
      if (!mounted) return;
      // Nếu giao dịch trước đã được PayOS xác nhận PAID (vd app bị đóng lúc đang chuyển khoản), hoàn tất ngay.
      if (link.status.toUpperCase() == 'PAID') {
        _done = true;
        AppHaptics.success();
        Navigator.pop(context, 'PAYOS-${link.orderCode}');
        return;
      }
      setState(() {
        _link = link;
        _loading = false;
      });
      _timer = Timer.periodic(
        const Duration(milliseconds: 3500),
        (_) => _poll(),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = userFacingError(e);
        _loading = false;
      });
    }
  }

  Future<void> _poll() async {
    final link = _link;
    if (!mounted || !_waiting || link == null || _pollInFlight) return;
    _pollInFlight = true;
    try {
      final res = await PaymentApi.checkPayOSStatus(link.orderCode);
      if (!mounted || _done) return;
      _handleStatus(res, link);
    } catch (_) {
    } finally {
      _pollInFlight = false;
    }
  }

  Future<void> _manualCheck() async {
    final link = _link;
    if (_checking || !_waiting || link == null) return;
    setState(() {
      _checking = true;
      _error = null;
    });
    try {
      final res = await PaymentApi.confirmManualPayOS(link.orderCode);
      if (!mounted || _done) return;
      if (!_handleStatus(res, link)) {
        setState(() {
          _error =
              'PayOS chưa ghi nhận đã nhận đủ tiền (trạng thái: ${payOSStatusLabel(res.status)}). Vui lòng thử lại sau ít giây.';
        });
      }
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = userFacingError(e));
    } finally {
      if (mounted) setState(() => _checking = false);
    }
  }

  bool _handleStatus(
    PayOSPaymentStatusModel res,
    PayOSPaymentLinkModel link,
  ) {
    if (res.isSuccess) {
      _done = true;
      _timer?.cancel();
      AppHaptics.success();
      final ref = (res.reference != null && res.reference!.trim().isNotEmpty)
          ? res.reference!.trim()
          : 'PAYOS-${link.orderCode}';
      Navigator.pop(context, ref);
      return true;
    }
    final status = res.status.toUpperCase();
    final closed = status == 'CANCELLED' || status == 'EXPIRED';
    if (status == 'REQUIRES_REVIEW' || (closed && res.amountPaid > 0)) {
      _timer?.cancel();
      setState(() {
        _reviewOrderCode = link.orderCode;
        _error =
            'Giao dịch #${link.orderCode} đã ghi nhận chuyển khoản nhưng chưa khớp số tiền. Không tạo mã mới; hãy liên hệ quản trị viên để đối soát.';
      });
      return true;
    }
    if (closed) {
      _timer?.cancel();
      setState(() {
        _closedStatus = status;
        _error = status == 'CANCELLED'
            ? 'Liên kết thanh toán đã bị hủy. Bấm "Tạo mã VietQR mới" để thanh toán lại.'
            : 'Mã QR đã hết hạn. Bấm "Tạo mã VietQR mới" để tạo mã mới.';
      });
      return true;
    }
    return false;
  }

  Future<void> _copy(String label, String value) async {
    await Clipboard.setData(ClipboardData(text: value));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('Đã sao chép $label'),
        duration: const Duration(seconds: 1),
      ),
    );
  }

  Future<void> _openCheckoutUrl(String url) async {
    final uri = Uri.tryParse(url);
    if (uri == null) return;
    await launchUrl(uri, mode: LaunchMode.externalApplication);
  }

  @override
  Widget build(BuildContext context) {
    final link = _link;
    return Container(
      decoration: const BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      padding: EdgeInsets.fromLTRB(
        16,
        12,
        16,
        MediaQuery.of(context).padding.bottom + 16,
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: Container(
                width: 40,
                height: 4,
                margin: const EdgeInsets.only(bottom: 12),
                decoration: BoxDecoration(
                  color: const Color(0xFFCBD5E1),
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            Row(
              children: [
                const Icon(Icons.qr_code_2_rounded, color: Color(0xFF047857)),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        widget.title,
                        style: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      Text(
                        'PayOS VietQR · ${formatMoney(widget.amount)}',
                        style: const TextStyle(
                          fontSize: 12.5,
                          color: Color(0xFF047857),
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: 'Đóng',
                  onPressed: () => Navigator.pop(context),
                  icon: const Icon(Icons.close),
                ),
              ],
            ),
            const Divider(height: 20),
            if (_loading)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 36),
                child: Column(
                  children: [
                    CircularProgressIndicator(color: Color(0xFF047857)),
                    SizedBox(height: 12),
                    Text(
                      'Đang tạo mã VietQR PayOS...',
                      style: TextStyle(color: Color(0xFF475569)),
                    ),
                  ],
                ),
              )
            else if (link == null) ...[
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: const Color(0xFFFEF2F2),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: const Color(0xFFFECACA)),
                ),
                child: Text(
                  _error ?? 'Không tạo được mã thanh toán PayOS.',
                  style: const TextStyle(
                    fontSize: 13,
                    color: Color(0xFF991B1B),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              FilledButton.icon(
                onPressed: _createLink,
                icon: const Icon(Icons.refresh),
                label: const Text('Thử lại'),
              ),
            ] else ...[
              if (_waiting) ...[
                if (link.qrCode != null && link.qrCode!.trim().isNotEmpty)
                  Center(
                    child: Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(color: const Color(0xFFD1FAE5)),
                      ),
                      child: QrImageView(
                        data: link.qrCode!,
                        version: QrVersions.auto,
                        size: 210,
                      ),
                    ),
                  ),
                const SizedBox(height: 10),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: const Color(0xFFECFDF5),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: const Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      SizedBox(
                        width: 12,
                        height: 12,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Color(0xFF047857),
                        ),
                      ),
                      SizedBox(width: 8),
                      Flexible(
                        child: Text(
                          'Đang tự động đối soát với PayOS mỗi 3,5 giây...',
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
                const SizedBox(height: 12),
                _infoRow(
                  'Ngân hàng',
                  link.bankName ?? link.bankBin ?? 'PayOS',
                ),
                if (link.bankAccountNumber != null &&
                    link.bankAccountNumber!.isNotEmpty)
                  _infoRow(
                    'Số tài khoản',
                    link.bankAccountNumber!,
                    onCopy: () => _copy('số tài khoản', link.bankAccountNumber!),
                  ),
                if (link.bankAccountName != null &&
                    link.bankAccountName!.isNotEmpty)
                  _infoRow('Chủ tài khoản', link.bankAccountName!),
                _infoRow(
                  'Số tiền',
                  formatMoney(link.amount),
                  onCopy: () => _copy('số tiền', '${link.amount.round()}'),
                ),
                _infoRow(
                  'Nội dung CK',
                  link.description,
                  onCopy: () => _copy('nội dung chuyển khoản', link.description),
                ),
              ],
              if (_error != null) ...[
                const SizedBox(height: 10),
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: const Color(0xFFFEF2F2),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: const Color(0xFFFECACA)),
                  ),
                  child: Text(
                    _error!,
                    style: const TextStyle(
                      fontSize: 12.5,
                      color: Color(0xFF991B1B),
                    ),
                  ),
                ),
              ],
              const SizedBox(height: 14),
              if (_closedStatus != null)
                FilledButton.icon(
                  style: FilledButton.styleFrom(
                    backgroundColor: const Color(0xFF047857),
                  ),
                  onPressed: _createLink,
                  icon: const Icon(Icons.refresh, size: 18),
                  label: const Text('Tạo mã VietQR mới'),
                )
              else if (_waiting) ...[
                if (link.checkoutUrl.isNotEmpty)
                  OutlinedButton.icon(
                    onPressed: () => _openCheckoutUrl(link.checkoutUrl),
                    icon: const Icon(Icons.open_in_new, size: 18),
                    label: const Text('Mở trang thanh toán PayOS'),
                  ),
                const SizedBox(height: 8),
                FilledButton.icon(
                  style: FilledButton.styleFrom(
                    backgroundColor: const Color(0xFF047857),
                  ),
                  onPressed: _checking ? null : _manualCheck,
                  icon: _checking
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        )
                      : const Icon(Icons.verified_outlined, size: 18),
                  label: Text(
                    _checking
                        ? 'Đang đối soát với PayOS...'
                        : 'Tôi đã chuyển khoản — Kiểm tra ngay',
                  ),
                ),
              ],
            ],
          ],
        ),
      ),
    );
  }

  Widget _infoRow(String label, String value, {VoidCallback? onCopy}) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          SizedBox(
            width: 104,
            child: Text(
              label,
              style: const TextStyle(fontSize: 12.5, color: Color(0xFF64748B)),
            ),
          ),
          Expanded(
            child: Text(
              value,
              style: const TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w700,
                color: Color(0xFF0F172A),
              ),
            ),
          ),
          if (onCopy != null)
            IconButton(
              tooltip: 'Sao chép $label',
              visualDensity: VisualDensity.compact,
              onPressed: onCopy,
              icon: const Icon(Icons.copy_rounded, size: 16),
            ),
        ],
      ),
    );
  }
}
