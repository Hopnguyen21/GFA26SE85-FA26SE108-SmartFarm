part of '../ai_screen.dart';

extension _AiAssistantScreenStateMessages on _AiAssistantScreenState {
  Widget _botAvatar({bool pulse = false}) => Container(
    width: 32,
    height: 32,
    decoration: const BoxDecoration(color: _kAiGreen, shape: BoxShape.circle),
    child: Icon(
      Icons.smart_toy,
      color: Colors.white.withValues(alpha: pulse ? 0.7 : 1),
      size: 18,
    ),
  );

  Widget _buildMessage(ChatMessageModel msg, FarmProvider provider) {
    final width = MediaQuery.of(context).size.width;
    final isWarn = msg.id.startsWith('ai-warn') || msg.id.startsWith('ai-err');
    return Row(
      mainAxisAlignment: msg.isUser
          ? MainAxisAlignment.end
          : MainAxisAlignment.start,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (!msg.isUser) ...[
          isWarn
              ? Container(
                  width: 32,
                  height: 32,
                  decoration: const BoxDecoration(
                    color: Color(0xFFF59E0B),
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(
                    Icons.warning_amber_rounded,
                    color: Colors.white,
                    size: 18,
                  ),
                )
              : _botAvatar(),
          const SizedBox(width: 8),
        ],
        Flexible(
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: width * 0.88),
            child: GestureDetector(
              onLongPress: () {
                final cleaned = cleanTechnicalIds(msg.text);
                if (cleaned.isNotEmpty) {
                  Clipboard.setData(ClipboardData(text: cleaned));
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text('Đã sao chép nội dung tin nhắn'),
                      duration: Duration(seconds: 2),
                    ),
                  );
                }
              },
              child: Container(
                padding: msg.isUser
                    ? const EdgeInsets.symmetric(horizontal: 14, vertical: 10)
                    : const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: msg.isUser
                      ? _kAiGreen
                      : isWarn
                      ? const Color(0xFFFFFBEB)
                      : Colors.white,
                  borderRadius: BorderRadius.circular(16).copyWith(
                    bottomRight: msg.isUser ? const Radius.circular(4) : null,
                    bottomLeft: !msg.isUser ? const Radius.circular(4) : null,
                  ),
                  border: Border.all(
                    color: msg.isUser
                        ? Colors.transparent
                        : isWarn
                        ? const Color(0xFFFDE68A)
                        : const Color(0xFFE2E8F0),
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text.rich(
                      TextSpan(
                        children: parseAiMarkdownSpans(
                          cleanTechnicalIds(msg.text),
                          TextStyle(
                            fontSize: 14,
                            color: msg.isUser
                                ? Colors.white
                                : isWarn
                                ? const Color(0xFF92400E)
                                : const Color(0xFF1E293B),
                            height: 1.45,
                          ),
                        ),
                      ),
                    ),
                    if (msg.recommendation != null)
                      _recCard(provider, msg.recommendation!),
                    if (!msg.isUser &&
                        msg.sources != null &&
                        msg.sources!.isNotEmpty)
                      _RagSourcesAccordion(sources: msg.sources!),
                    if (!msg.isUser) _payloadButton(context, msg),
                    const SizedBox(height: 4),
                    Align(
                      alignment: Alignment.bottomRight,
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (!msg.isUser)
                            Tooltip(
                              message: 'Sao chép nội dung tư vấn',
                              child: Material(
                                type: MaterialType.transparency,
                                child: InkWell(
                                  onTap: () {
                                    Clipboard.setData(
                                      ClipboardData(
                                        text: cleanTechnicalIds(msg.text),
                                      ),
                                    );
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      const SnackBar(
                                        content: Text(
                                          'Đã sao chép nội dung tư vấn',
                                        ),
                                        duration: Duration(seconds: 2),
                                      ),
                                    );
                                  },
                                  borderRadius: BorderRadius.circular(6),
                                  child: const Padding(
                                    padding: EdgeInsets.symmetric(
                                      horizontal: 6,
                                      vertical: 4,
                                    ),
                                    child: Icon(
                                      Icons.copy_rounded,
                                      size: 14,
                                      color: Color(0xFF64748B),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          Text(
                            msg.time,
                            style: TextStyle(
                              fontSize: 11.5,
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                              color: msg.isUser
                                  ? const Color(0xFFECFDF5)
                                  : const Color(0xFF64748B),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  /// Khối trạng thái thay cho nút duyệt khi khuyến nghị đã được quyết định, hết hạn hoặc không còn hiệu lực.
  Widget? _decisionStatus(AiRecCard rec) {
    Widget chip(IconData icon, String text, Color bg, Color fg, Color border) =>
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: border),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 14, color: fg),
              const SizedBox(width: 5),
              Flexible(
                child: Text(
                  text,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: fg,
                  ),
                ),
              ),
            ],
          ),
        );

    if (rec.status == 'ACCEPTED') {
      final c = rec.commandStatus;
      // Chưa biết trạng thái lệnh (vd. khôi phục từ lịch sử) thì nói thật, không khẳng định thiết bị đã chạy.
      final label = c == null
          ? 'Đã duyệt; chưa tải trạng thái lệnh'
          : (aiCommandLabels[c] ?? c);
      return switch (c) {
        'Failed' || 'Cancelled' || 'TimedOut' => chip(
          Icons.cancel_outlined,
          label,
          const Color(0xFFFFF1F2),
          const Color(0xFFBE123C),
          const Color(0xFFFECDD3),
        ),
        'Pending' || 'Unverified' => chip(
          Icons.schedule,
          label,
          const Color(0xFFFFFBEB),
          const Color(0xFFB45309),
          const Color(0xFFFDE68A),
        ),
        'Sent' => chip(
          Icons.sync,
          label,
          const Color(0xFFF0F9FF),
          const Color(0xFF0369A1),
          const Color(0xFFBAE6FD),
        ),
        'Acknowledged' => chip(
          Icons.check_circle_outline,
          label,
          const Color(0xFFD1FAE5),
          const Color(0xFF065F46),
          const Color(0xFF6EE7B7),
        ),
        _ => chip(
          Icons.check_circle_outline,
          label,
          const Color(0xFFF1F5F9),
          const Color(0xFF475569),
          const Color(0xFFE2E8F0),
        ),
      };
    }
    if (rec.status == 'REJECTED') {
      return chip(
        Icons.cancel_outlined,
        'Đã từ chối khuyến nghị',
        const Color(0xFFFFF1F2),
        const Color(0xFFBE123C),
        const Color(0xFFFECDD3),
      );
    }
    if (rec.isExpired || rec.status == 'EXPIRED') {
      return chip(
        Icons.schedule,
        'Khuyến nghị đã hết hạn',
        const Color(0xFFF1F5F9),
        const Color(0xFF64748B),
        const Color(0xFFE2E8F0),
      );
    }
    if (rec.status != 'READY') {
      return chip(
        Icons.info_outline,
        'Khuyến nghị không còn hiệu lực',
        const Color(0xFFF1F5F9),
        const Color(0xFF64748B),
        const Color(0xFFE2E8F0),
      );
    }
    return null;
  }

  /// Thiết bị của khuyến nghị: loại gốc lấy từ bối cảnh AI, tên và cổng relay lấy từ danh sách thiết bị của Zone.
  ({String? type, String? name}) _targetOf(
    FarmProvider provider,
    AiRecCard rec,
  ) {
    final id = rec.actuatorId?.toLowerCase();
    if (id == null || id.isEmpty) return (type: null, name: null);
    final fromContext =
        ((_aiContext?['actuators'] as List<dynamic>?) ?? const [])
            .whereType<Map>()
            .where((a) => '${a['actuatorId']}'.toLowerCase() == id)
            .firstOrNull;
    final device = provider.actuators
        .where((a) => a.actuatorId.toLowerCase() == id)
        .firstOrNull;
    // Danh sách thiết bị gộp phun sương vào VALVE nên loại đó không đủ để gọi tên khi thiếu bối cảnh.
    final listed = device?.actuatorType == 'VALVE'
        ? null
        : device?.actuatorType;
    final channel = device?.relayChannel ?? 0;
    return (
      type: fromContext?['actuatorType']?.toString() ?? listed,
      name: device == null
          ? null
          : '${device.name}${channel > 0 ? ' · cổng $channel' : ''}',
    );
  }

  String _actionText(FarmProvider provider, AiRecCard rec) {
    final target = _targetOf(provider, rec);
    return rec.actionLabel(deviceType: target.type, deviceName: target.name);
  }

  /// Nút Bỏ qua / Duyệt; Owner có quyền điều khiển Zone mới thấy, người khác thấy lý do bị khóa.
  Widget _decisionButtons(FarmProvider provider, AiRecCard rec) {
    final status = _decisionStatus(rec);
    if (status != null) return status;
    if (provider.currentRole != 'OWNER' ||
        !provider.canControlZone(provider.currentZone.zoneId)) {
      return const Text(
        'Chỉ Chủ trang trại có quyền điều khiển thiết bị mới có thể duyệt khuyến nghị này.',
        style: TextStyle(fontSize: 12, color: Color(0xFFB45309)),
      );
    }
    final target = _targetOf(provider, rec);
    return Wrap(
      spacing: 8,
      runSpacing: 6,
      alignment: WrapAlignment.end,
      children: [
        OutlinedButton.icon(
          onPressed: rec.busy ? null : () => _reject(provider, rec),
          style: OutlinedButton.styleFrom(
            foregroundColor: const Color(0xFF475569),
          ),
          icon: const Icon(Icons.cancel_outlined, size: 14),
          label: const Text('Bỏ qua', style: TextStyle(fontSize: 12)),
        ),
        FilledButton.icon(
          onPressed: rec.busy ? null : () => _approve(provider, rec),
          style: FilledButton.styleFrom(
            backgroundColor: const Color(0xFF047857),
          ),
          icon: rec.busy
              ? const SizedBox(
                  width: 13,
                  height: 13,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: Colors.white,
                  ),
                )
              : const Icon(Icons.check_circle_outline, size: 14),
          label: Text(
            rec.busy
                ? 'Đang gửi...'
                : rec.approveLabel(
                    deviceType: target.type,
                    deviceName: target.name,
                  ),
            style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold),
          ),
        ),
      ],
    );
  }

  /// Thẻ "Đề xuất giải pháp" nằm trong tin nhắn AI.
  /// Nút "Dữ liệu AI đã dùng" dưới câu trả lời có kèm dữ liệu backend gửi cho AI (cảm biến, ngưỡng, RAG, prompt).
  Widget _payloadButton(BuildContext context, ChatMessageModel msg) {
    final snap = AiPayloadSnapshot.tryParse(msg.contextSnapshotJson);
    if (snap == null || snap.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Align(
        alignment: Alignment.centerLeft,
        child: TextButton.icon(
          key: ValueKey('ai-payload-${msg.id}'),
          style: TextButton.styleFrom(
            visualDensity: VisualDensity.compact,
            padding: const EdgeInsets.symmetric(horizontal: 8),
            foregroundColor: const Color(0xFF047857),
            backgroundColor: const Color(0xFFECFDF5),
          ),
          onPressed: () => AiPayloadSheet.show(context, snap),
          icon: const Icon(Icons.terminal, size: 14),
          label: Text(
            'Dữ liệu AI đã dùng · ${snap.summary}',
            style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600),
          ),
        ),
      ),
    );
  }

  Widget _recCard(FarmProvider provider, AiRecCard rec) {
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(top: 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xFFECFDF5),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFA7F3D0)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 24,
                height: 24,
                decoration: BoxDecoration(
                  color: const Color(0xFF047857),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: const Icon(
                  Icons.auto_awesome,
                  size: 13,
                  color: Colors.white,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'ĐỀ XUẤT GIẢI PHÁP',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.bold,
                        letterSpacing: 0.5,
                        color: Color(0xFF065F46),
                      ),
                    ),
                    Text(
                      rec.title,
                      style: const TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.bold,
                        color: Color(0xFF0F172A),
                      ),
                    ),
                  ],
                ),
              ),
              if (rec.confidence != null) const SizedBox(width: 6),
              if (rec.confidence != null)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: const Color(0xFFD1FAE5),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: const Color(0xFFA7F3D0)),
                  ),
                  child: Text(
                    '${rec.confidence}% Tin cậy',
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: Color(0xFF065F46),
                    ),
                  ),
                ),
            ],
          ),
          if (rec.proposedAction != null) ...[
            const SizedBox(height: 8),
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: const Color(0xFFD1FAE5),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: const Color(0xFF6EE7B7)),
              ),
              child: Row(
                children: [
                  const Icon(Icons.memory, size: 16, color: Color(0xFF047857)),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'HÀNH ĐỘNG ĐỀ XUẤT',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.bold,
                            color: Color(0xFF065F46),
                          ),
                        ),
                        Text(
                          _actionText(provider, rec),
                          style: const TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.bold,
                            color: Color(0xFF0F172A),
                          ),
                        ),
                      ],
                    ),
                  ),
                  Flexible(
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(6),
                        border: Border.all(color: const Color(0xFFA7F3D0)),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(
                            Icons.timer_outlined,
                            size: 13,
                            color: Color(0xFF065F46),
                          ),
                          const SizedBox(width: 4),
                          Flexible(
                            child: Text(
                              rec.durationSeconds != null
                                  ? (rec.durationSeconds! < 60
                                        ? '${rec.durationSeconds} giây'
                                        : '${rec.minutes} phút (${rec.durationSeconds}s)')
                                  : 'Theo chu kỳ',
                              style: const TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.bold,
                                color: Color(0xFF065F46),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
          if (rec.text.isNotEmpty) ...[
            const SizedBox(height: 8),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.85),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: const Color(0xFFD1FAE5)),
              ),
              child: Text(
                rec.text,
                style: const TextStyle(
                  fontSize: 12,
                  height: 1.4,
                  color: Color(0xFF334155),
                ),
              ),
            ),
          ],
          if (rec.reasoning.isNotEmpty) ...[
            const SizedBox(height: 8),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: const Color(0xFFF8FAFC),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: const Color(0xFFE2E8F0)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Row(
                    children: [
                      Icon(
                        Icons.shield_outlined,
                        size: 12,
                        color: Color(0xFF047857),
                      ),
                      SizedBox(width: 4),
                      Flexible(
                        child: Text(
                          'Căn cứ kỹ thuật & Lưu ý:',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: Color(0xFF334155),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 2),
                  Text(
                    rec.reasoning,
                    style: const TextStyle(
                      fontSize: 12,
                      height: 1.4,
                      color: Color(0xFF475569),
                    ),
                  ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 10),
          const Text(
            'Xác nhận để kích hoạt thiết bị',
            style: TextStyle(
              fontSize: 12,
              fontStyle: FontStyle.italic,
              color: Color(0xFF64748B),
            ),
          ),
          const SizedBox(height: 6),
          _decisionButtons(provider, rec),
        ],
      ),
    );
  }

  /// Thẻ gọn trong hàng đợi duyệt.
  Widget _queueCard(FarmProvider provider, AiRecCard rec) {
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFA7F3D0)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Flexible(
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: const Color(0xFFECFDF5),
                    borderRadius: BorderRadius.circular(5),
                    border: Border.all(color: const Color(0xFFA7F3D0)),
                  ),
                  child: Text(
                    switch (rec.type.toUpperCase()) {
                      'IRRIGATION' || 'WATERING' => 'TƯỚI NƯỚC',
                      'VENTILATION' ||
                      'COOLING' ||
                      'FAN' => 'THÔNG GIÓ / LÀM MÁT',
                      'LIGHTING' || 'GROW_LIGHT' => 'CHIẾU SÁNG',
                      'CLIMATE' || 'ENVIRONMENT' => 'VI KHÍ HẬU',
                      'MISTING' || 'HUMIDITY' => 'PHUN SƯƠNG',
                      _ => 'KHUYẾN NGHỊ AI',
                    },
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.bold,
                      color: Color(0xFF065F46),
                    ),
                  ),
                ),
              ),
              const Spacer(),
              if (rec.confidence != null)
                Text(
                  '${rec.confidence}% Tin cậy',
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.bold,
                    color: Color(0xFF047857),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            rec.title,
            style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.bold),
          ),
          if (rec.text.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Text(
                rec.text,
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 12,
                  height: 1.35,
                  color: Color(0xFF475569),
                ),
              ),
            ),
          if (rec.reasoning.isNotEmpty)
            Container(
              width: double.infinity,
              margin: const EdgeInsets.only(top: 6),
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: const Color(0xFFF8FAFC),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: const Color(0xFFE2E8F0)),
              ),
              child: Text(
                'Căn cứ: ${rec.reasoning}',
                style: const TextStyle(fontSize: 12, color: Color(0xFF475569)),
              ),
            ),
          // Hàng đợi cũng nêu rõ thiết bị nào sẽ chạy trước khi bấm duyệt.
          if (rec.proposedAction != null)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                'Hành động: ${_actionText(provider, rec)}',
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.bold,
                  color: Color(0xFF065F46),
                ),
              ),
            ),
          const SizedBox(height: 8),
          _decisionButtons(provider, rec),
        ],
      ),
    );
  }

  Widget _buildTypingIndicator() {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        _botAvatar(pulse: true),
        const SizedBox(width: 8),
        Flexible(
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(
                16,
              ).copyWith(bottomLeft: const Radius.circular(4)),
              border: Border.all(color: const Color(0xFFE2E8F0)),
            ),
            child: const Text(
              'AI đang đối chiếu dữ liệu cảm biến & quy chuẩn VietGAP...',
              style: TextStyle(fontSize: 12.5, color: Color(0xFF64748B)),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildInputBar(FarmProvider provider) {
    return Container(
      padding: const EdgeInsets.fromLTRB(10, 8, 10, 6),
      decoration: const BoxDecoration(
        color: Colors.white,
        border: Border(top: BorderSide(color: Color(0xFFE2E8F0))),
      ),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _controller,
                    enabled: !_isTyping,
                    style: const TextStyle(fontSize: 14),
                    // Enter / phím "Gửi" trên bàn phím gửi câu hỏi như web; câu dài vẫn xuống dòng trong tối đa 4 dòng.
                    minLines: 1,
                    maxLines: 4,
                    keyboardType: TextInputType.text,
                    textInputAction: TextInputAction.send,
                    decoration: InputDecoration(
                      hintText: 'Nhập câu hỏi cho AI…',
                      hintStyle: const TextStyle(
                        fontSize: 13,
                        color: Color(0xFF64748B),
                      ),
                      filled: true,
                      fillColor: const Color(0xFFF8FAFC),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(22),
                        borderSide: const BorderSide(color: Color(0xFFE2E8F0)),
                      ),
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(22),
                        borderSide: const BorderSide(color: Color(0xFFE2E8F0)),
                      ),
                      focusedBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(22),
                        borderSide: const BorderSide(
                          color: _kAiGreen,
                          width: 1.5,
                        ),
                      ),
                      isDense: true,
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 12,
                      ),
                    ),
                    onSubmitted: (v) => _sendMessage(provider, v),
                  ),
                ),
                const SizedBox(width: 8),
                ValueListenableBuilder<TextEditingValue>(
                  valueListenable: _controller,
                  builder: (context, draft, _) => FilledButton(
                    style: FilledButton.styleFrom(
                      backgroundColor: _kAiGreen,
                      foregroundColor: Colors.white,
                      minimumSize: const Size(52, 48),
                      padding: const EdgeInsets.symmetric(horizontal: 14),
                    ),
                    onPressed: _isTyping || draft.text.trim().isEmpty
                        ? null
                        : () => _sendMessage(provider, draft.text),
                    child: const Text('Gửi'),
                  ),
                ),
              ],
            ),
            if (MediaQuery.viewInsetsOf(context).bottom == 0)
              const SizedBox(height: 6),
            if (MediaQuery.viewInsetsOf(context).bottom == 0)
              const Row(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: EdgeInsets.only(top: 2),
                    child: Icon(
                      Icons.lock_outline,
                      size: 11,
                      color: Color(0xFF047857),
                    ),
                  ),
                  SizedBox(width: 4),
                  Flexible(
                    child: Text(
                      'Chỉ gửi thông tin kỹ thuật. Tránh gửi dữ liệu cá nhân.',
                      style: TextStyle(fontSize: 12, color: Color(0xFF64748B)),
                    ),
                  ),
                ],
              ),
          ],
        ),
      ),
    );
  }
}
