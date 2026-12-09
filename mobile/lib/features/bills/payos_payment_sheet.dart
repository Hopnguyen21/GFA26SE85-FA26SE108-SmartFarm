import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../core/models/models.dart';
import '../../core/services/api_service.dart';
import '../../core/utils/haptics.dart';
import '../../core/utils/money_input.dart';
import '../../core/utils/user_error.dart';
import '../../core/utils/vietqr.dart';
import '../support/quotation_editor.dart' show formatMoney;

/// Bảng thanh toán trực tuyến quét mã VietQR qua cổng PayOS (`/api/v1/payments/payos`).
class PayOSPaymentSheet extends StatefulWidget {
  final BillModel bill;
  final VoidCallback? onPaymentSuccess;

  const PayOSPaymentSheet({
    super.key,
    required this.bill,
    this.onPaymentSuccess,
  });

  @override
  State<PayOSPaymentSheet> createState() => _PayOSPaymentSheetState();
}

class _PayOSPaymentSheetState extends State<PayOSPaymentSheet>
    with WidgetsBindingObserver {
  late final TextEditingController _amountController;
  bool _loading = false;
  bool _checking = false;
  bool _manualConfirming = false;
  String? _error;
  PayOSPaymentLinkModel? _paymentData;
  bool _isSuccess = false;

  /// Liên kết đang xem đã bị PayOS đóng: 'CANCELLED' hoặc 'EXPIRED'.
  String? _closedStatus;

  /// Mã giao dịch PayOS đã nhận tiền nhưng chưa ghi được vào hóa đơn: không được trả thêm.
  int? _reviewOrderCode;

  /// Giao dịch còn đang chờ của hóa đơn (tạo trước đó), cho phép mở lại.
  PayOSTransactionModel? _pendingTransaction;
  Timer? _pollingTimer;
  bool _pollInFlight = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    final defaultAmount = widget.bill.remainingAmount > 0
        ? widget.bill.remainingAmount
        : widget.bill.amount;
    _amountController = TextEditingController(
      text: defaultAmount.round().toString(),
    );
    _loadExisting();
  }

  /// Giao dịch cũ của hóa đơn quyết định được làm gì tiếp. Không tải được thì vẫn cho tạo mã, máy chủ sẽ kiểm tra.
  Future<void> _loadExisting() async {
    try {
      final list = await PaymentApi.getTransactions(widget.bill.id);
      if (!mounted || _paymentData != null) return;
      setState(() {
        _pendingTransaction = list.where((t) => t.isPending).firstOrNull;
        _reviewOrderCode = list
            .where((t) => t.status.toUpperCase() == 'REQUIRES_REVIEW')
            .firstOrNull
            ?.orderCode;
      });
      final pending = _pendingTransaction;
      if (pending != null && _reviewOrderCode == null) {
        await _settlePending(pending);
      }
    } catch (_) {}
  }

  /// Giao dịch ghi là đang chờ có thể đã trả xong (app bị đóng lúc đang ở app ngân hàng, webhook chưa về),
  /// nên hỏi lại PayOS ngay. Chỉ đổi màn khi giao dịch đã kết thúc.
  Future<void> _settlePending(PayOSTransactionModel pending) async {
    final result = await PaymentApi.checkPayOSStatus(pending.orderCode);
    // Người dùng đã bấm tạo hoặc mở lại mã trong lúc chờ thì để luồng đó lo.
    if (!mounted || _paymentData != null || _loading) return;
    const ended = {'CANCELLED', 'EXPIRED', 'REQUIRES_REVIEW'};
    if (!result.isSuccess && !ended.contains(result.status.toUpperCase())) {
      return;
    }
    _paymentData = _linkOf(pending);
    _applyStatus(result);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _amountController.dispose();
    _pollingTimer?.cancel();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Khi người dùng từ ứng dụng ngân hàng quay lại app, kiểm tra ngay trạng thái giao dịch
    if (state == AppLifecycleState.resumed) _poll();
  }

  /// Mã cũ đòi nhiều hơn số còn nợ (ví dụ đã thu tiền mặt một phần): trả theo mã đó sẽ thừa tiền.
  bool _exceedsDebt(double amount) =>
      amount > widget.bill.remainingAmount + 0.5;

  bool get _waiting =>
      _paymentData != null &&
      !_isSuccess &&
      _closedStatus == null &&
      _reviewOrderCode == null;

  void _startPolling() {
    _pollingTimer?.cancel();
    // Tự động kiểm tra trạng thái mỗi 3.5 giây
    _pollingTimer = Timer.periodic(
      const Duration(milliseconds: 3500),
      (_) => _poll(),
    );
  }

  Future<void> _poll() async {
    // Lần kiểm tra trước chưa xong (mạng chậm) thì bỏ lượt này, tránh các yêu cầu chồng nhau cùng báo thành công.
    if (!mounted || !_waiting || _pollInFlight) return;
    _pollInFlight = true;
    try {
      _applyStatus(await PaymentApi.checkPayOSStatus(_paymentData!.orderCode));
    } catch (_) {
      // Bỏ qua lỗi mạng tạm thời trong vòng lặp thăm dò
    } finally {
      _pollInFlight = false;
    }
  }

  /// Cập nhật màn theo kết quả của PayOS. Trả về true khi giao dịch đã kết thúc (không còn chờ).
  bool _applyStatus(PayOSPaymentStatusModel result) {
    final current = _paymentData;
    if (!mounted || current == null) return true;
    // Kết quả đến muộn của một mã đã bỏ thì không áp vào mã đang xem.
    if (result.orderCode != 0 && result.orderCode != current.orderCode) {
      return false;
    }
    if (result.isSuccess) {
      _handleSuccess();
      return true;
    }
    final status = result.status.toUpperCase();
    final closed = status == 'CANCELLED' || status == 'EXPIRED';
    // Đóng mà vẫn có tiền vào cũng phải đối soát, không được mời trả lại.
    if (status == 'REQUIRES_REVIEW' || (closed && result.amountPaid > 0)) {
      _pollingTimer?.cancel();
      setState(() {
        _reviewOrderCode = current.orderCode;
        _error = null;
      });
      return true;
    }
    if (closed) {
      _pollingTimer?.cancel();
      setState(() {
        _closedStatus = status;
        _error = null;
      });
      return true;
    }
    return false;
  }

  void _handleSuccess() {
    // Idempotent: thăm dò tự động và nút kiểm tra tay có thể cùng thành công, nhưng onPaymentSuccess chỉ được gọi một lần.
    if (_isSuccess) return;
    _pollingTimer?.cancel();
    setState(() {
      _isSuccess = true;
      _error = null;
    });
    widget.onPaymentSuccess?.call();
  }

  /// Mở lại mã của một giao dịch đang chờ (để trả tiếp, hoặc huỷ trên trang PayOS).
  void _resume(PayOSTransactionModel transaction) {
    setState(() {
      _error = null;
      _paymentData = _linkOf(transaction);
    });
    _startPolling();
    _poll();
  }

  PayOSPaymentLinkModel _linkOf(PayOSTransactionModel transaction) =>
      PayOSPaymentLinkModel(
        orderCode: transaction.orderCode,
        amount: transaction.amount,
        description: transaction.description,
        status: transaction.status,
        checkoutUrl: transaction.checkoutUrl ?? '',
        qrCode: transaction.qrCode,
        bankAccountNumber: transaction.bankAccountNumber,
        bankAccountName: transaction.bankAccountName,
        bankName: transaction.bankName,
        billId: widget.bill.id,
        billCode: widget.bill.billCode,
      );

  void _startOver() {
    _pollingTimer?.cancel();
    setState(() {
      _paymentData = null;
      _closedStatus = null;
      _pendingTransaction = null;
      _error = null;
    });
    _loadExisting();
  }

  Future<void> _createPaymentLink() async {
    if (widget.bill.remainingAmount <= 0) {
      setState(() => _error = 'Hóa đơn này đã hoàn tất thanh toán.');
      return;
    }
    final raw = widget.bill.isRenewal
        ? widget.bill.remainingAmount
        : parseMoney(_amountController.text);
    if (raw == null) {
      setState(
        () => _error =
            'Số tiền phải là số đồng nguyên, ví dụ 500000 hoặc 500.000.',
      );
      return;
    }
    if (raw <= 0) {
      setState(() => _error = 'Số tiền thanh toán phải lớn hơn 0 đ.');
      return;
    }
    if (raw > widget.bill.remainingAmount + 0.5) {
      setState(
        () => _error =
            'Số tiền thanh toán không được vượt quá số còn lại (${formatMoney(widget.bill.remainingAmount)}).',
      );
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final res = await PaymentApi.createBillPayment(
        widget.bill.id,
        amount: raw,
      );
      if (!mounted) return;
      setState(() {
        _paymentData = res;
        _loading = false;
      });
      _startPolling();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = userFacingError(e);
        _loading = false;
      });
      // Thường do còn giao dịch đang chờ: tải lại để hiện nút mở lại.
      await _loadExisting();
    }
  }

  Future<void> _manualCheck() async {
    if (_paymentData == null) return;
    setState(() {
      _checking = true;
      _error = null;
    });
    try {
      final res = await PaymentApi.checkPayOSStatus(_paymentData!.orderCode);
      if (!mounted) return;
      final ended = _applyStatus(res);
      setState(() {
        _checking = false;
        if (!ended) {
          _error =
              'Hệ thống chưa ghi nhận tiền về tài khoản. Vui lòng thử lại sau giây lát.';
        }
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _checking = false;
        _error = userFacingError(e);
      });
    }
  }

  Future<void> _confirmManualPayment() async {
    if (_paymentData == null) return;
    setState(() {
      _manualConfirming = true;
      _error = null;
    });
    try {
      final res = await PaymentApi.confirmManualPayOS(_paymentData!.orderCode);
      if (!mounted) return;
      final ended = _applyStatus(res);
      setState(() {
        _manualConfirming = false;
        if (!ended) {
          _error =
              'Hệ thống chưa thể xác nhận thanh toán tự động. Vui lòng thử lại.';
        }
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _manualConfirming = false;
        _error = userFacingError(e);
      });
    }
  }

  Future<void> _openPayOSLink() async {
    final url = _paymentData?.checkoutUrl;
    if (url == null || url.isEmpty) return;
    var opened = false;
    try {
      // Không hỏi canLaunchUrl trước: kết quả của launchUrl mới là sự thật, và lỗi phải được báo cho người dùng.
      opened = await launchUrl(
        Uri.parse(url),
        mode: LaunchMode.externalApplication,
      );
    } catch (_) {}
    if (!mounted) return;
    setState(
      () => _error = opened
          ? null
          : 'Không mở được trang PayOS trên máy này. Hãy quét mã QR hoặc chuyển khoản theo thông tin bên trên.',
    );
  }

  void _copy(String text, String label) {
    AppHaptics.light();
    Clipboard.setData(ClipboardData(text: text));
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('Đã sao chép $label: $text'),
        duration: const Duration(seconds: 2),
        backgroundColor: const Color(0xFF047857),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: const BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      child: SafeArea(
        top: false,
        child: SingleChildScrollView(
          padding: EdgeInsets.only(
            left: 16,
            right: 16,
            top: 6,
            bottom: MediaQuery.of(context).viewInsets.bottom + 16,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Drag handle
              Center(
                child: Container(
                  margin: const EdgeInsets.only(top: 4, bottom: 12),
                  width: 38,
                  height: 4,
                  decoration: BoxDecoration(
                    color: const Color(0xFFCBD5E1),
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),

              // Header
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: const Color(0xFF047857).withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: const Icon(
                      Icons.qr_code_scanner_rounded,
                      color: Color(0xFF047857),
                      size: 22,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Wrap(
                          spacing: 6,
                          runSpacing: 2,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            const Text(
                              'Thanh toán PayOS (VietQR)',
                              style: TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.bold,
                                color: Color(0xFF0F172A),
                              ),
                            ),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 6,
                                vertical: 2,
                              ),
                              decoration: BoxDecoration(
                                color: const Color(0xFFECFDF5),
                                borderRadius: BorderRadius.circular(6),
                                border: Border.all(
                                  color: const Color(0xFFA7F3D0),
                                ),
                              ),
                              child: const Text(
                                'Tự động 24/7',
                                style: TextStyle(
                                  fontSize: 10,
                                  fontWeight: FontWeight.bold,
                                  color: Color(0xFF047857),
                                ),
                              ),
                            ),
                          ],
                        ),
                        Text(
                          'Hóa đơn #${widget.bill.billCode} · ${widget.bill.lesseeName}',
                          style: const TextStyle(
                            fontSize: 12,
                            color: Color(0xFF64748B),
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    icon: const Icon(
                      Icons.close_rounded,
                      size: 20,
                      color: Color(0xFF64748B),
                    ),
                    tooltip: 'Đóng',
                    onPressed: () => Navigator.pop(context),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              const Divider(),

              if (_isSuccess)
                _buildSuccessView()
              else if (_reviewOrderCode != null)
                _buildReviewView()
              else if (_closedStatus != null)
                _buildClosedView()
              else if (_paymentData == null)
                _buildAmountFormView()
              else
                _buildQrPaymentView(),
            ],
          ),
        ),
      ),
    );
  }

  /// Bước 1: Xác nhận số tiền & Tạo liên kết thanh toán
  Widget _buildAmountFormView() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Summary box
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: const Color(0xFFF8FAFC),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: const Color(0xFFE2E8F0)),
          ),
          child: Column(
            children: [
              _summaryRow(
                'Tổng tiền hóa đơn:',
                formatMoney(widget.bill.amount),
              ),
              const SizedBox(height: 6),
              _summaryRow(
                'Đã thanh toán:',
                formatMoney(widget.bill.paidAmount),
                color: const Color(0xFF047857),
              ),
              const Divider(height: 14),
              _summaryRow(
                'Còn lại cần thanh toán:',
                formatMoney(widget.bill.remainingAmount),
                color: const Color(0xFFD97706),
                bold: true,
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),

        if (_pendingTransaction case final pending?) ...[
          _noticeBox(
            _exceedsDebt(pending.amount)
                ? 'Giao dịch cũ #${pending.orderCode} đòi ${formatMoney(pending.amount)}, nhiều hơn số còn nợ. Đừng chuyển tiền theo mã đó: mở lại để huỷ trên trang PayOS rồi tạo mã mới.'
                : 'Hóa đơn đang có giao dịch chờ thanh toán ${formatMoney(pending.amount)} (mã #${pending.orderCode}). Muốn đổi số tiền: mở lại giao dịch này, huỷ trên trang PayOS rồi bấm "Kiểm tra ngay".',
          ),
          const SizedBox(height: 8),
          SizedBox(
            width: double.infinity,
            child: OutlinedButton.icon(
              onPressed: _loading ? null : () => _resume(pending),
              icon: const Icon(Icons.restore_rounded, size: 18),
              label: const Text('Mở lại giao dịch đang chờ'),
            ),
          ),
          const SizedBox(height: 14),
        ],

        const Text(
          'Số tiền thanh toán qua PayOS (VNĐ):',
          style: TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.bold,
            color: Color(0xFF334155),
          ),
        ),
        const SizedBox(height: 6),
        TextField(
          controller: _amountController,
          readOnly: widget.bill.isRenewal,
          keyboardType: TextInputType.number,
          style: const TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.bold,
            color: Color(0xFF0F172A),
          ),
          decoration: InputDecoration(
            isDense: true,
            suffixText: 'VNĐ',
            suffixStyle: const TextStyle(
              fontWeight: FontWeight.bold,
              color: Color(0xFF64748B),
            ),
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 14,
              vertical: 12,
            ),
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
          ),
        ),
        const SizedBox(height: 4),
        if (widget.bill.isRenewal)
          const Text('Hóa đơn gia hạn thanh toán toàn bộ trong một lần.')
        else
          Align(
            alignment: Alignment.centerRight,
            child: TextButton(
              onPressed: () {
                setState(() {
                  _amountController.text = widget.bill.remainingAmount
                      .round()
                      .toString();
                });
              },
              child: Text(
                'Thanh toán hết còn lại (${formatMoney(widget.bill.remainingAmount)})',
                style: const TextStyle(
                  fontSize: 12,
                  color: Color(0xFF047857),
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ),

        if (widget.bill.remainingAmount <= 0) ...[
          const SizedBox(height: 8),
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: const Color(0xFFECFDF5),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: const Color(0xFFA7F3D0)),
            ),
            child: const Row(
              children: [
                Icon(
                  Icons.check_circle_outline_rounded,
                  size: 18,
                  color: Color(0xFF047857),
                ),
                SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Hóa đơn này đã được thanh toán đầy đủ.',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: Color(0xFF047857),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],

        if (_error != null) ...[
          const SizedBox(height: 8),
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: const Color(0xFFFFF1F2),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: const Color(0xFFFECDD3)),
            ),
            child: Row(
              children: [
                const Icon(
                  Icons.error_outline,
                  size: 18,
                  color: Color(0xFFE11D48),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    _error!,
                    style: const TextStyle(
                      fontSize: 12,
                      color: Color(0xFFBE123C),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],

        const SizedBox(height: 12),
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: const Color(0xFFECFDF5),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: const Color(0xFFA7F3D0)),
          ),
          child: const Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(Icons.shield_outlined, size: 18, color: Color(0xFF047857)),
              SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Hệ thống tạo mã VietQR theo chuẩn Napas247. Bạn có thể mở bất kỳ ứng dụng ngân hàng nào (Vietcombank, MB, Techcombank, VPBank, MoMo...) để quét mã thanh toán 24/7.',
                  style: TextStyle(
                    fontSize: 11.5,
                    color: Color(0xFF065F46),
                    height: 1.3,
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),

        SizedBox(
          width: double.infinity,
          height: 48,
          child: FilledButton.icon(
            style: FilledButton.styleFrom(
              backgroundColor: const Color(0xFF047857),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
              ),
            ),
            onPressed: (_loading || widget.bill.remainingAmount <= 0)
                ? null
                : _createPaymentLink,
            icon: _loading
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: Colors.white,
                    ),
                  )
                : const Icon(Icons.qr_code_rounded, size: 20),
            label: Text(
              _loading ? 'Đang tạo mã VietQR...' : 'Tạo mã QR thanh toán',
              style: const TextStyle(fontSize: 14, fontWeight: FontWeight.bold),
            ),
          ),
        ),
      ],
    );
  }

  /// Bước 2: Hiển thị VietQR & Thông tin chuyển khoản
  Widget _buildQrPaymentView() {
    final data = _paymentData!;
    final qrPayload = data.qrCode?.trim() ?? '';
    // Lấy đúng nội dung ghi trong mã QR để người chuyển tay không ghi sai.
    final transferContent =
        vietQrTransferContent(qrPayload) ?? data.description;
    final stale =
        _exceedsDebt(data.amount) ||
        (widget.bill.isRenewal && data.amount < widget.bill.remainingAmount);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (stale)
          _noticeBox(
            'Mã này đòi ${formatMoney(data.amount)} trong khi ${widget.bill.isRenewal ? 'cần trả đủ' : 'chỉ còn nợ'} ${formatMoney(widget.bill.remainingAmount)}. KHÔNG chuyển tiền: mở link PayOS, huỷ trên trang đó rồi bấm "Kiểm tra ngay".',
            icon: Icons.warning_amber_rounded,
          )
        else
          _noticeBox(
            'Đang chờ PayOS xác nhận khoản chuyển của bạn...',
            icon: Icons.hourglass_top_rounded,
          ),
        const SizedBox(height: 14),

        if (!stale) ...[
          // QR Code Container
          Center(
            child: Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: const Color(0xFFE2E8F0)),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.04),
                    blurRadius: 8,
                    offset: const Offset(0, 2),
                  ),
                ],
              ),
              child: Column(
                children: [
                  if (qrPayload.isNotEmpty) ...[
                    QrImageView(
                      data: qrPayload,
                      size: 220,
                      padding: const EdgeInsets.all(20),
                      backgroundColor: Colors.white,
                      semanticsLabel: 'Mã VietQR thanh toán',
                      errorStateBuilder: (_, _) => const Text(
                        'Không đọc được mã QR. Hãy mở link PayOS.',
                      ),
                    ),
                    const Text(
                      'Dùng ứng dụng ngân hàng để quét mã VietQR',
                      textAlign: TextAlign.center,
                      style: TextStyle(fontWeight: FontWeight.w600),
                    ),
                  ] else
                    const Text('PayOS chưa trả mã QR. Hãy mở link PayOS.'),
                ],
              ),
            ),
          ),
          const SizedBox(height: 14),

          // Transfer details
          _copyItem(
            'Ngân hàng thụ hưởng',
            data.bankName ?? '—',
            isHeader: true,
          ),
          const SizedBox(height: 6),
          _copyItem(
            'Số tài khoản',
            data.bankAccountNumber ?? '—',
            copyText: data.bankAccountNumber,
          ),
          const SizedBox(height: 6),
          _copyItem(
            'Chủ tài khoản',
            data.bankAccountName ?? '—',
            copyText: data.bankAccountName,
          ),
          const SizedBox(height: 6),
          _copyItem(
            'Số tiền',
            formatMoney(data.amount),
            copyText: data.amount.round().toString(),
            highlight: true,
          ),
          const SizedBox(height: 6),
          _copyItem(
            'Nội dung chuyển khoản (bắt buộc)',
            transferContent,
            copyText: transferContent,
            isDesc: true,
          ),
          const SizedBox(height: 8),
          const Text(
            'Muốn huỷ hoặc đổi số tiền: mở link PayOS, huỷ trên trang đó rồi quay lại bấm "Kiểm tra ngay".',
            style: TextStyle(fontSize: 11.5, color: Color(0xFF64748B)),
          ),
        ],

        if (_error != null) ...[
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: const Color(0xFFFFF1F2),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: const Color(0xFFFECDD3)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Icon(
                      Icons.error_outline,
                      size: 18,
                      color: Color(0xFFE11D48),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        _error!,
                        style: const TextStyle(
                          fontSize: 12,
                          color: Color(0xFFBE123C),
                          height: 1.3,
                        ),
                      ),
                    ),
                  ],
                ),
                const Divider(height: 16, color: Color(0xFFFECDD3)),
                Row(
                  children: [
                    const Expanded(
                      child: Text(
                        'Bạn đã chuyển tiền qua ngân hàng rồi?',
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                          color: Color(0xFF9F1239),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    FilledButton.icon(
                      style: FilledButton.styleFrom(
                        backgroundColor: const Color(0xFF047857),
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 8,
                        ),
                        visualDensity: VisualDensity.compact,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(8),
                        ),
                      ),
                      onPressed: _manualConfirming
                          ? null
                          : _confirmManualPayment,
                      icon: _manualConfirming
                          ? const SizedBox(
                              width: 12,
                              height: 12,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: Colors.white,
                              ),
                            )
                          : const Icon(
                              Icons.check_circle_outline_rounded,
                              size: 14,
                            ),
                      label: Text(
                        _manualConfirming ? 'Đang xác nhận...' : 'Kiểm tra lại',
                        style: const TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],

        const SizedBox(height: 16),
        Row(
          children: [
            Expanded(
              child: OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size(0, 44),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
                onPressed: _openPayOSLink,
                icon: const Icon(Icons.open_in_new_rounded, size: 16),
                label: const Text(
                  'Mở link PayOS',
                  style: TextStyle(fontSize: 12.5),
                ),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: FilledButton.icon(
                style: FilledButton.styleFrom(
                  backgroundColor: const Color(0xFF047857),
                  minimumSize: const Size(0, 44),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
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
                    : const Icon(Icons.sync_rounded, size: 16),
                label: Text(
                  _checking ? 'Đang kiểm tra...' : 'Kiểm tra ngay',
                  style: const TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _noticeBox(String text, {IconData icon = Icons.info_outline}) =>
      Container(
        width: double.infinity,
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: const Color(0xFFFEF3C7),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: const Color(0xFFFDE68A)),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, size: 18, color: const Color(0xFFB45309)),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                text,
                style: const TextStyle(
                  fontSize: 12.5,
                  height: 1.35,
                  color: Color(0xFF92400E),
                ),
              ),
            ),
          ],
        ),
      );

  Widget _buildReviewView() => Padding(
    padding: const EdgeInsets.symmetric(vertical: 12),
    child: Column(
      children: [
        _noticeBox(
          'PayOS đã ghi nhận tiền cho giao dịch #$_reviewOrderCode nhưng hệ thống chưa cộng được vào hóa đơn. KHÔNG chuyển tiền thêm: hãy liên hệ quản trị viên để đối soát.',
          icon: Icons.warning_amber_rounded,
        ),
        const SizedBox(height: 16),
        SizedBox(
          width: double.infinity,
          child: FilledButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Đã hiểu'),
          ),
        ),
      ],
    ),
  );

  Widget _buildClosedView() => Padding(
    padding: const EdgeInsets.symmetric(vertical: 12),
    child: Column(
      children: [
        _noticeBox(
          _closedStatus == 'EXPIRED'
              ? 'Liên kết thanh toán đã hết hạn. Đừng chuyển tiền theo mã cũ.'
              : 'Liên kết thanh toán đã bị huỷ. Đừng chuyển tiền theo mã cũ.',
        ),
        const SizedBox(height: 16),
        SizedBox(
          width: double.infinity,
          child: FilledButton.icon(
            onPressed: _startOver,
            icon: const Icon(Icons.qr_code_rounded, size: 18),
            label: const Text('Tạo mã mới'),
          ),
        ),
      ],
    ),
  );

  /// Bước 3: Thông báo thanh toán thành công
  Widget _buildSuccessView() {
    final paid = _paymentData?.amount ?? widget.bill.amount;
    final hasRemaining = paid < widget.bill.remainingAmount;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 24),
      child: Column(
        children: [
          Container(
            width: 64,
            height: 64,
            decoration: const BoxDecoration(
              color: Color(0xFFECFDF5),
              shape: BoxShape.circle,
            ),
            child: const Icon(
              Icons.check_circle_rounded,
              size: 40,
              color: Color(0xFF047857),
            ),
          ),
          const SizedBox(height: 14),
          Text(
            hasRemaining
                ? 'Đã ghi nhận thanh toán một phần'
                : 'Thanh toán thành công qua PayOS',
            style: const TextStyle(
              fontSize: 17,
              fontWeight: FontWeight.bold,
              color: Color(0xFF0F172A),
            ),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 6),
          Text(
            'Đã ghi nhận ${formatMoney(paid)} vào hóa đơn #${widget.bill.billCode}.',
            style: const TextStyle(fontSize: 13, color: Color(0xFF475569)),
            textAlign: TextAlign.center,
          ),
          if (hasRemaining)
            const Padding(
              padding: EdgeInsets.only(top: 8),
              child: Text(
                'Xem số tiền còn phải trả trên hóa đơn.',
                textAlign: TextAlign.center,
              ),
            ),
          const SizedBox(height: 20),
          SizedBox(
            width: double.infinity,
            height: 44,
            child: FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: const Color(0xFF047857),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
              onPressed: () => Navigator.pop(context, true),
              child: const Text(
                'Xong',
                style: TextStyle(fontWeight: FontWeight.bold),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _summaryRow(
    String label,
    String value, {
    Color? color,
    bool bold = false,
  }) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Flexible(
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 12.5, color: Color(0xFF64748B)),
          ),
        ),
        const SizedBox(width: 8),
        Flexible(
          child: Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.end,
            style: TextStyle(
              fontSize: bold ? 14 : 12.5,
              fontWeight: bold ? FontWeight.w800 : FontWeight.bold,
              color: color ?? const Color(0xFF0F172A),
            ),
          ),
        ),
      ],
    );
  }

  Widget _copyItem(
    String title,
    String content, {
    String? copyText,
    bool isHeader = false,
    bool highlight = false,
    bool isDesc = false,
  }) {
    final bgColor = isDesc
        ? const Color(0xFFFFFBEB)
        : highlight
        ? const Color(0xFFECFDF5)
        : const Color(0xFFF8FAFC);
    final borderColor = isDesc
        ? const Color(0xFFFDE68A)
        : highlight
        ? const Color(0xFFA7F3D0)
        : const Color(0xFFE2E8F0);

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: bgColor,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: borderColor),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title.toUpperCase(),
                  style: TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.w700,
                    color: isDesc
                        ? const Color(0xFFB45309)
                        : highlight
                        ? const Color(0xFF047857)
                        : const Color(0xFF64748B),
                    letterSpacing: 0.4,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  content,
                  style: TextStyle(
                    fontSize: 13,
                    fontFamily: (copyText != null && !isHeader)
                        ? 'monospace'
                        : null,
                    fontWeight: FontWeight.bold,
                    color: highlight
                        ? const Color(0xFF047857)
                        : const Color(0xFF0F172A),
                  ),
                ),
              ],
            ),
          ),
          if (copyText != null)
            IconButton(
              icon: const Icon(
                Icons.copy_rounded,
                size: 18,
                color: Color(0xFF64748B),
              ),
              tooltip: 'Sao chép',
              onPressed: () => _copy(copyText, title),
            ),
        ],
      ),
    );
  }
}
