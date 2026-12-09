part of '../ai_screen.dart';

const String _kAiIntro =
    'Xin chào! Tôi là Trợ lý AI Nông học VietGAP. Tôi có thể hỗ trợ bạn theo dõi vi khí hậu, tưới tiêu và phát hiện sâu bệnh.';

extension _AiAssistantScreenStateActions on _AiAssistantScreenState {
  ChatMessageModel _intro() => ChatMessageModel(
    id: 'msg-01',
    text: _kAiIntro,
    isUser: false,
    time: 'Hôm nay',
  );

  /// Hàng đợi duyệt: các khuyến nghị còn hiệu lực và chưa được quyết định, mới nhất trước (như cột phải trên web).
  List<AiRecCard> _queueOf(FarmProvider provider) => [
    for (final m in provider.chatMessages.reversed)
      if (m.recommendation != null && m.recommendation!.isPending)
        m.recommendation!,
  ];

  /// Dựng tin nhắn AI từ phản hồi backend (hỏi mới hoặc lịch sử). Thẻ duyệt chỉ có khi khuyến nghị thực sự có hành động.
  ChatMessageModel _aiMessage(
    String id,
    Map<String, dynamic> h,
    String time, {
    bool requireRecommendationId = false,
  }) {
    final text = localizeAiMissingData(
      cleanTechnicalIds(
        h['details']?.toString() ??
            h['summary']?.toString() ??
            h['text']?.toString() ??
            h['answer']?.toString() ??
            'Mô hình AI Nông học đã ghi nhận yêu cầu.',
      ),
    );
    final recId = h['recommendationId']?.toString() ?? h['id']?.toString();
    final hasAction =
        h['isActionable'] == true &&
        h['proposedAction'] != null &&
        (!requireRecommendationId || (recId != null && recId.isNotEmpty));
    final sources = h['sources'] is List && (h['sources'] as List).isNotEmpty
        ? h['sources'] as List
        : null;
    return ChatMessageModel(
      id: id,
      text: text,
      isUser: false,
      time: time,
      recommendation: hasAction ? AiRecCard.fromJson(h) : null,
      sources: sources,
      contextSnapshotJson: h['contextSnapshotJson']?.toString(),
    );
  }

  Future<void> _loadDataForZone(FarmProvider provider, String zoneId) async {
    _dataZoneId = zoneId;
    final sequence = ++_historySequence;
    _conversationId = null;
    _isTyping = false;
    for (final t in _pollTimers) {
      t.cancel();
    }
    _pollTimers.clear();
    _rebuild(() {
      _isLoadingHistory = zoneId.isNotEmpty;
      _isLoadingContext = zoneId.isNotEmpty;
      _aiContext = null;
      _showQueue = false;
    });
    // Đổi Zone là bỏ ngay hội thoại và khuyến nghị của Zone cũ.
    provider.setChatMessages([_intro()]);
    if (zoneId.isEmpty) return;
    if (_showSensors) unawaited(_loadRainRules(zoneId));

    try {
      final results = await Future.wait<Object?>([
        AiApi.getAiContext(zoneId),
        // Lỗi lịch sử không được làm mất ngữ cảnh, và không được coi là "chưa từng hỏi AI".
        AiApi.getAiHistory(
          zoneId,
        ).then<Object?>((v) => v).catchError((Object _) => null),
      ]);
      if (!_isCurrentChat(provider, zoneId, sequence)) return;

      final ctx = results[0] as Map<String, dynamic>?;
      final loaded = results[1] as List<Map<String, dynamic>>?;
      // Named chats are opened through their own endpoint, which excludes archived chats.
      final history = [
        for (final turn in loaded ?? const <Map<String, dynamic>>[])
          if (turn['conversationId'] == null) turn,
      ];
      if (loaded == null) {
        provider.setChatMessages([
          _intro(),
          ChatMessageModel(
            id: 'hist-error',
            text:
                'Không tải được lịch sử khuyến nghị của Zone này. Chọn lại Zone để thử lại.',
            isUser: false,
            time: _formatTime(DateTime.now()),
          ),
        ]);
      }

      if (history.isNotEmpty) {
        history.sort(
          (a, b) => '${a['createdAtUtc'] ?? ''}'.compareTo(
            '${b['createdAtUtc'] ?? ''}',
          ),
        );
        _restoreMessages(provider, history);
      }

      _rebuild(() {
        _aiContext = ctx;
        _isLoadingHistory = false;
        _isLoadingContext = false;
      });
      _scrollToBottom();
    } catch (_) {
      if (_isCurrentChat(provider, zoneId, sequence)) {
        _rebuild(() {
          _isLoadingHistory = false;
          _isLoadingContext = false;
        });
      }
    }
  }

  bool _isCurrentChat(FarmProvider provider, String zoneId, int sequence) =>
      mounted &&
      provider.currentZone.zoneId == zoneId &&
      _historySequence == sequence;

  static const String _kNewConversationAction = '__new_conversation__';

  String? _formatConversationTime(dynamic updatedRaw, dynamic createdRaw) {
    final raw = (updatedRaw ?? createdRaw)?.toString();
    if (raw == null || raw.isEmpty) return null;
    final parsed = DateTime.tryParse(raw)?.toLocal();
    if (parsed == null) return null;
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final day = DateTime(parsed.year, parsed.month, parsed.day);
    final hh = parsed.hour.toString().padLeft(2, '0');
    final mm = parsed.minute.toString().padLeft(2, '0');
    if (day == today) return 'Hôm nay · $hh:$mm';
    if (day == today.subtract(const Duration(days: 1))) {
      return 'Hôm qua · $hh:$mm';
    }
    final dd = parsed.day.toString().padLeft(2, '0');
    final mo = parsed.month.toString().padLeft(2, '0');
    return '$dd/$mo · $hh:$mm';
  }

  Future<void> _showConversations(FarmProvider provider) async {
    final zoneId = provider.currentZone.zoneId;
    var future = AiApi.listConversations(zoneId);
    List<Map<String, dynamic>>? cachedItems;
    String? deletingId;

    final result = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (sheetContext) => StatefulBuilder(
        builder: (sheetContext, setSheetState) {
          Future<void> confirmArchive(Map<String, dynamic> chat) async {
            final targetId = chat['id']?.toString() ?? '';
            if (targetId.isEmpty || deletingId != null) return;
            final title = chat['title']?.toString().trim();
            final label = (title != null && title.isNotEmpty)
                ? title
                : 'Hội thoại AI';
            final confirmed = await showDialog<bool>(
              context: sheetContext,
              builder: (ctx) => AlertDialog(
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16),
                ),
                title: const Row(
                  children: [
                    Icon(
                      Icons.delete_outline_rounded,
                      color: AppColors.danger,
                      size: 22,
                    ),
                    SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Ẩn hội thoại này?',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ],
                ),
                content: Text(
                  'Hội thoại "$label" sẽ được ẩn khỏi danh sách. Dữ liệu kiểm toán vẫn được lưu trên máy chủ.',
                  style: const TextStyle(
                    fontSize: 13.5,
                    color: AppColors.textMuted,
                    height: 1.45,
                  ),
                ),
                actions: [
                  TextButton(
                    onPressed: () => Navigator.pop(ctx, false),
                    child: const Text(
                      'Hủy',
                      style: TextStyle(color: AppColors.textMuted),
                    ),
                  ),
                  FilledButton(
                    style: FilledButton.styleFrom(
                      backgroundColor: AppColors.danger,
                      foregroundColor: Colors.white,
                      minimumSize: const Size(0, 44),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                    onPressed: () => Navigator.pop(ctx, true),
                    child: const Text('Ẩn hội thoại'),
                  ),
                ],
              ),
            );
            if (confirmed != true || !sheetContext.mounted) return;
            setSheetState(() => deletingId = targetId);
            try {
              await AiApi.archiveConversation(zoneId, targetId);
              if (!sheetContext.mounted) return;
              HapticFeedback.lightImpact();
              setSheetState(() {
                deletingId = null;
                cachedItems = cachedItems
                    ?.where((item) => item['id']?.toString() != targetId)
                    .toList();
              });
              if (mounted &&
                  provider.currentZone.zoneId == zoneId &&
                  _conversationId == targetId) {
                _historySequence++;
                _conversationId = null;
                for (final t in _pollTimers) {
                  t.cancel();
                }
                _pollTimers.clear();
                _rebuild(() => _isTyping = false);
                provider.setChatMessages([_intro()]);
              }
            } catch (_) {
              if (!sheetContext.mounted) return;
              setSheetState(() => deletingId = null);
              if (mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(
                    content: Text(
                      'Không thể ẩn hội thoại lúc này. Vui lòng thử lại.',
                    ),
                    backgroundColor: AppColors.danger,
                  ),
                );
              }
            }
          }

          return Container(
            decoration: const BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
              boxShadow: [
                BoxShadow(
                  color: Color(0x1F0F172A),
                  blurRadius: 24,
                  offset: Offset(0, -6),
                ),
              ],
            ),
            child: SafeArea(
              top: false,
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  maxHeight: MediaQuery.sizeOf(sheetContext).height * 0.72,
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    // Drag handle
                    Padding(
                      padding: const EdgeInsets.only(top: 10, bottom: 6),
                      child: Container(
                        width: 38,
                        height: 4,
                        decoration: BoxDecoration(
                          color: AppColors.borderStrong,
                          borderRadius: BorderRadius.circular(999),
                        ),
                      ),
                    ),
                    // Sticky header
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 6, 16, 12),
                      child: Row(
                        children: [
                          Container(
                            width: 40,
                            height: 40,
                            decoration: BoxDecoration(
                              color: AppColors.primarySoft,
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: const Icon(
                              Icons.forum_outlined,
                              color: AppColors.primaryDark,
                              size: 20,
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    const Flexible(
                                      child: Text(
                                        'Lịch sử hội thoại',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontSize: 16.5,
                                          fontWeight: FontWeight.w800,
                                          color: AppColors.text,
                                          letterSpacing: -0.2,
                                        ),
                                      ),
                                    ),
                                    if (cachedItems != null &&
                                        cachedItems!.isNotEmpty) ...[
                                      const SizedBox(width: 8),
                                      Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 7,
                                          vertical: 2,
                                        ),
                                        decoration: BoxDecoration(
                                          color: AppColors.surfaceAlt,
                                          borderRadius: BorderRadius.circular(
                                            999,
                                          ),
                                        ),
                                        child: Text(
                                          '${cachedItems!.length}',
                                          style: const TextStyle(
                                            fontSize: 11.5,
                                            fontWeight: FontWeight.w700,
                                            color: AppColors.textMuted,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ],
                                ),
                                const SizedBox(height: 2),
                                Row(
                                  children: [
                                    const Icon(
                                      Icons.location_on_outlined,
                                      size: 13,
                                      color: AppColors.primaryDark,
                                    ),
                                    const SizedBox(width: 3),
                                    Expanded(
                                      child: Text(
                                        provider.currentZone.name,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                          fontSize: 12.5,
                                          color: AppColors.textMuted,
                                          fontWeight: FontWeight.w500,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 8),
                          FilledButton.icon(
                            onPressed: () {
                              HapticFeedback.selectionClick();
                              Navigator.pop(
                                sheetContext,
                                _kNewConversationAction,
                              );
                            },
                            icon: const Icon(Icons.add_rounded, size: 18),
                            label: const Text(
                              'Mới',
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            style: FilledButton.styleFrom(
                              backgroundColor: AppColors.ink,
                              foregroundColor: Colors.white,
                              minimumSize: const Size(0, 44),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 14,
                              ),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(12),
                              ),
                              elevation: 0,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const Divider(height: 1, color: AppColors.border),
                    // Body
                    Flexible(
                      child: FutureBuilder<List<Map<String, dynamic>>>(
                        future: future,
                        builder: (_, snapshot) {
                          if (snapshot.hasError) {
                            return Padding(
                              padding: const EdgeInsets.all(20),
                              child: Container(
                                width: double.infinity,
                                padding: const EdgeInsets.all(16),
                                decoration: BoxDecoration(
                                  color: AppColors.dangerSoft,
                                  borderRadius: BorderRadius.circular(14),
                                  border: Border.all(
                                    color: AppColors.danger.withValues(
                                      alpha: 0.25,
                                    ),
                                  ),
                                ),
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    const Icon(
                                      Icons.error_outline_rounded,
                                      color: AppColors.danger,
                                      size: 28,
                                    ),
                                    const SizedBox(height: 8),
                                    const Text(
                                      'Không tải được hội thoại. Vui lòng thử lại.',
                                      textAlign: TextAlign.center,
                                      style: TextStyle(
                                        fontSize: 13.5,
                                        fontWeight: FontWeight.w600,
                                        color: AppColors.text,
                                      ),
                                    ),
                                    const SizedBox(height: 12),
                                    OutlinedButton.icon(
                                      onPressed: () {
                                        setSheetState(() {
                                          cachedItems = null;
                                          future = AiApi.listConversations(
                                            zoneId,
                                          );
                                        });
                                      },
                                      icon: const Icon(
                                        Icons.refresh_rounded,
                                        size: 18,
                                      ),
                                      label: const Text('Thử lại'),
                                      style: OutlinedButton.styleFrom(
                                        foregroundColor: AppColors.danger,
                                        side: BorderSide(
                                          color: AppColors.danger.withValues(
                                            alpha: 0.4,
                                          ),
                                        ),
                                        minimumSize: const Size(0, 44),
                                        shape: RoundedRectangleBorder(
                                          borderRadius: BorderRadius.circular(
                                            10,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            );
                          }
                          if (!snapshot.hasData) {
                            return const Padding(
                              padding: EdgeInsets.symmetric(
                                vertical: 36,
                                horizontal: 24,
                              ),
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  SizedBox(
                                    width: 28,
                                    height: 28,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2.6,
                                      color: AppColors.primaryDark,
                                    ),
                                  ),
                                  SizedBox(height: 12),
                                  Text(
                                    'Đang tải lịch sử hội thoại...',
                                    style: TextStyle(
                                      fontSize: 13,
                                      color: AppColors.textMuted,
                                    ),
                                  ),
                                ],
                              ),
                            );
                          }

                          if (cachedItems == null) {
                            cachedItems = List<Map<String, dynamic>>.from(
                              snapshot.data!,
                            );
                            // Cập nhật số lượng trên tiêu đề ngay sau khung hình đầu tiên.
                            WidgetsBinding.instance.addPostFrameCallback((_) {
                              if (sheetContext.mounted) {
                                setSheetState(() {});
                              }
                            });
                          }
                          final conversations = cachedItems!
                              .where(
                                (c) =>
                                    c['id'] is String &&
                                    (c['id'] as String).isNotEmpty,
                              )
                              .toList();

                          if (conversations.isEmpty) {
                            return Padding(
                              padding: const EdgeInsets.fromLTRB(
                                24,
                                28,
                                24,
                                24,
                              ),
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Container(
                                    width: 56,
                                    height: 56,
                                    decoration: const BoxDecoration(
                                      color: AppColors.primarySoft,
                                      shape: BoxShape.circle,
                                    ),
                                    child: const Icon(
                                      Icons.chat_bubble_outline_rounded,
                                      color: AppColors.primaryDark,
                                      size: 26,
                                    ),
                                  ),
                                  const SizedBox(height: 12),
                                  const Text(
                                    'Zone chưa có hội thoại.',
                                    style: TextStyle(
                                      fontSize: 14.5,
                                      fontWeight: FontWeight.w700,
                                      color: AppColors.text,
                                    ),
                                  ),
                                  const SizedBox(height: 4),
                                  const Text(
                                    'Bắt đầu cuộc trò chuyện để AI phân tích cảm biến và đề xuất chăm sóc.',
                                    textAlign: TextAlign.center,
                                    style: TextStyle(
                                      fontSize: 12.5,
                                      color: AppColors.textMuted,
                                      height: 1.4,
                                    ),
                                  ),
                                  const SizedBox(height: 16),
                                  FilledButton.icon(
                                    onPressed: () {
                                      HapticFeedback.selectionClick();
                                      Navigator.pop(
                                        sheetContext,
                                        _kNewConversationAction,
                                      );
                                    },
                                    icon: const Icon(
                                      Icons.add_comment_outlined,
                                      size: 18,
                                    ),
                                    label: const Text(
                                      'Bắt đầu cuộc trò chuyện mới',
                                      style: TextStyle(
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                    style: FilledButton.styleFrom(
                                      backgroundColor: AppColors.ink,
                                      foregroundColor: Colors.white,
                                      minimumSize: const Size(0, 44),
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 18,
                                      ),
                                      shape: RoundedRectangleBorder(
                                        borderRadius: BorderRadius.circular(12),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            );
                          }

                          return ListView.separated(
                            shrinkWrap: true,
                            padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
                            itemCount: conversations.length,
                            separatorBuilder: (_, _) =>
                                const SizedBox(height: 10),
                            itemBuilder: (_, index) {
                              final chat = conversations[index];
                              final id = chat['id'] as String;
                              final isSelected = id == _conversationId;
                              final isDeleting = deletingId == id;
                              final rawTitle = chat['title']?.toString().trim();
                              final title =
                                  (rawTitle != null && rawTitle.isNotEmpty)
                                  ? rawTitle
                                  : 'Hội thoại AI';
                              final timeLabel = _formatConversationTime(
                                chat['updatedAtUtc'],
                                chat['createdAtUtc'],
                              );

                              return Material(
                                color: isSelected
                                    ? AppColors.primarySoft
                                    : AppColors.surfaceMuted,
                                borderRadius: BorderRadius.circular(14),
                                child: InkWell(
                                  borderRadius: BorderRadius.circular(14),
                                  onTap: isDeleting
                                      ? null
                                      : () {
                                          HapticFeedback.selectionClick();
                                          Navigator.pop(sheetContext, id);
                                        },
                                  child: Container(
                                    padding: const EdgeInsets.fromLTRB(
                                      12,
                                      10,
                                      6,
                                      10,
                                    ),
                                    decoration: BoxDecoration(
                                      borderRadius: BorderRadius.circular(14),
                                      border: Border.all(
                                        color: isSelected
                                            ? AppColors.primary
                                            : AppColors.border,
                                        width: isSelected ? 1.4 : 1,
                                      ),
                                    ),
                                    child: Row(
                                      children: [
                                        Container(
                                          width: 38,
                                          height: 38,
                                          decoration: BoxDecoration(
                                            color: isSelected
                                                ? AppColors.primaryDark
                                                : Colors.white,
                                            borderRadius: BorderRadius.circular(
                                              10,
                                            ),
                                            border: isSelected
                                                ? null
                                                : Border.all(
                                                    color: AppColors.border,
                                                  ),
                                          ),
                                          child: Icon(
                                            isSelected
                                                ? Icons.check_rounded
                                                : Icons
                                                      .chat_bubble_outline_rounded,
                                            size: isSelected ? 20 : 18,
                                            color: isSelected
                                                ? Colors.white
                                                : AppColors.textMuted,
                                          ),
                                        ),
                                        const SizedBox(width: 12),
                                        Expanded(
                                          child: Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            children: [
                                              Text(
                                                title,
                                                maxLines: 2,
                                                overflow: TextOverflow.ellipsis,
                                                style: TextStyle(
                                                  fontSize: 14,
                                                  height: 1.3,
                                                  fontWeight: isSelected
                                                      ? FontWeight.w700
                                                      : FontWeight.w600,
                                                  color: isSelected
                                                      ? const Color(0xFF065F46)
                                                      : AppColors.text,
                                                ),
                                              ),
                                              if (isSelected ||
                                                  timeLabel != null) ...[
                                                const SizedBox(height: 4),
                                                Wrap(
                                                  spacing: 8,
                                                  runSpacing: 4,
                                                  crossAxisAlignment:
                                                      WrapCrossAlignment.center,
                                                  children: [
                                                    if (isSelected)
                                                      Container(
                                                        padding:
                                                            const EdgeInsets.symmetric(
                                                              horizontal: 7,
                                                              vertical: 2,
                                                            ),
                                                        decoration: BoxDecoration(
                                                          color: Colors.white,
                                                          borderRadius:
                                                              BorderRadius.circular(
                                                                6,
                                                              ),
                                                          border: Border.all(
                                                            color: AppColors
                                                                .primary
                                                                .withValues(
                                                                  alpha: 0.4,
                                                                ),
                                                          ),
                                                        ),
                                                        child: const Text(
                                                          'Đang mở',
                                                          style: TextStyle(
                                                            fontSize: 11,
                                                            fontWeight:
                                                                FontWeight.w700,
                                                            color: AppColors
                                                                .primaryDark,
                                                          ),
                                                        ),
                                                      ),
                                                    if (timeLabel != null)
                                                      Row(
                                                        mainAxisSize:
                                                            MainAxisSize.min,
                                                        children: [
                                                          const Icon(
                                                            Icons
                                                                .schedule_rounded,
                                                            size: 12,
                                                            color: AppColors
                                                                .textMuted,
                                                          ),
                                                          const SizedBox(
                                                            width: 3,
                                                          ),
                                                          Text(
                                                            timeLabel,
                                                            style: const TextStyle(
                                                              fontSize: 11.5,
                                                              color: AppColors
                                                                  .textMuted,
                                                            ),
                                                          ),
                                                        ],
                                                      ),
                                                  ],
                                                ),
                                              ],
                                            ],
                                          ),
                                        ),
                                        const SizedBox(width: 4),
                                        if (isDeleting)
                                          const SizedBox(
                                            width: 44,
                                            height: 44,
                                            child: Center(
                                              child: SizedBox(
                                                width: 18,
                                                height: 18,
                                                child:
                                                    CircularProgressIndicator(
                                                      strokeWidth: 2,
                                                      color: AppColors.danger,
                                                    ),
                                              ),
                                            ),
                                          )
                                        else
                                          IconButton(
                                            tooltip: 'Ẩn hội thoại',
                                            constraints: const BoxConstraints(
                                              minWidth: 44,
                                              minHeight: 44,
                                            ),
                                            icon: Icon(
                                              Icons.delete_outline_rounded,
                                              size: 20,
                                              color: isSelected
                                                  ? const Color(
                                                      0xFF047857,
                                                    ).withValues(alpha: 0.7)
                                                  : AppColors.textFaint,
                                            ),
                                            onPressed: () =>
                                                confirmArchive(chat),
                                          ),
                                      ],
                                    ),
                                  ),
                                ),
                              );
                            },
                          );
                        },
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
    if (!mounted || result == null || provider.currentZone.zoneId != zoneId) {
      return;
    }
    if (result == _kNewConversationAction) {
      await _newConversation(provider);
      return;
    }
    await _switchConversation(
      provider,
      zoneId,
      () async => (result, await AiApi.getConversationMessages(zoneId, result)),
    );
  }

  Future<void> _newConversation(FarmProvider provider) {
    final zoneId = provider.currentZone.zoneId;
    return _switchConversation(
      provider,
      zoneId,
      () async =>
          (await AiApi.createConversation(zoneId), <Map<String, dynamic>>[]),
    );
  }

  Future<void> _switchConversation(
    FarmProvider provider,
    String zoneId,
    Future<(String, List<Map<String, dynamic>>)> Function() load,
  ) async {
    final sequence = ++_historySequence;
    _rebuild(() {
      _isLoadingHistory = true;
      _isTyping = false;
    });
    try {
      final (id, history) = await load();
      if (!_isCurrentChat(provider, zoneId, sequence)) return;
      for (final timer in _pollTimers) {
        timer.cancel();
      }
      _pollTimers.clear();
      _controller.clear();
      _conversationId = id;
      _restoreMessages(provider, history);
      _scrollToBottom();
    } catch (_) {
      if (_isCurrentChat(provider, zoneId, sequence)) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Không mở được hội thoại. Vui lòng thử lại.'),
          ),
        );
      }
    } finally {
      if (_isCurrentChat(provider, zoneId, sequence)) {
        _rebuild(() => _isLoadingHistory = false);
      }
    }
  }

  void _restoreMessages(
    FarmProvider provider,
    List<Map<String, dynamic>> history,
  ) {
    final restored = <ChatMessageModel>[_intro()];
    for (var i = 0; i < history.length; i++) {
      final h = history[i];
      final created = DateTime.tryParse(h['createdAtUtc']?.toString() ?? '');
      final timeStr = created != null
          ? _formatTime(created.toLocal())
          : 'Trước';
      final q = h['question']?.toString();
      if (q != null && q.isNotEmpty) {
        restored.add(
          ChatMessageModel(
            id: 'hist-q-$i',
            text: q,
            isUser: true,
            time: timeStr,
          ),
        );
      }
      restored.add(_aiMessage('hist-a-$i', h, timeStr));
    }
    provider.setChatMessages(restored);
  }

  void _say(FarmProvider provider, String text, {String idPrefix = 'ai'}) {
    provider.addChatMessage(
      ChatMessageModel(
        id: '$idPrefix-${DateTime.now().millisecondsSinceEpoch}',
        text: text,
        isUser: false,
        time: _formatTime(DateTime.now()),
      ),
    );
    _scrollToBottom();
  }

  Future<void> _sendMessage(FarmProvider provider, String text) async {
    final question = text.trim();
    if (question.isEmpty || _isTyping || _isLoadingHistory) return;
    final sentFromComposer = question == _controller.text.trim();

    final zone = provider.currentZone;
    if (zone.zoneId.isEmpty) {
      _say(
        provider,
        'Tài khoản chưa có Zone được phân quyền để tư vấn AI.',
        idPrefix: 'ai-no-zone',
      );
      return;
    }
    if (sentFromComposer) _controller.clear();
    final questionId = 'usr-${DateTime.now().microsecondsSinceEpoch}';
    provider.addChatMessage(
      ChatMessageModel(
        id: questionId,
        text: question,
        isUser: true,
        time: _formatTime(DateTime.now()),
      ),
    );
    _scrollToBottom();
    _rebuild(() => _isTyping = true);

    final sequence = _historySequence;
    var conversationId = _conversationId;
    if (conversationId == null) {
      try {
        final title = question.length > 80
            ? question.substring(0, 80)
            : question;
        conversationId = await AiApi.createConversation(
          zone.zoneId,
          title: title,
        );
        if (!_isCurrentChat(provider, zone.zoneId, sequence)) return;
        _conversationId = conversationId;
      } catch (_) {
        // Giữ tương thích ngược nếu máy chủ cũ chưa bật /conversations.
        if (!_isCurrentChat(provider, zone.zoneId, sequence)) return;
      }
    }
    final res = await AiApi.askAi(
      zoneId: zone.zoneId,
      prompt: question,
      conversationId: conversationId,
    );
    if (!_isCurrentChat(provider, zone.zoneId, sequence)) return;
    _rebuild(() => _isTyping = false);
    // Đã đổi Zone trong lúc chờ: bỏ câu trả lời của Zone cũ.
    if (provider.currentZone.zoneId != zone.zoneId) return;

    final data = res.data;
    if (data != null) {
      final returnedConvId = data['conversationId']?.toString();
      if (returnedConvId != null && returnedConvId.isNotEmpty) {
        _conversationId = returnedConvId;
      }
      provider.addChatMessage(
        _aiMessage(
          'ai-${DateTime.now().millisecondsSinceEpoch}',
          data,
          _formatTime(DateTime.now()),
          requireRecommendationId: true,
        ),
      );
    } else {
      if (sentFromComposer && _controller.text.trim().isEmpty) {
        provider.setChatMessages([
          for (final message in provider.chatMessages)
            if (message.id != questionId) message,
        ]);
        _controller.text = question;
        _controller.selection = TextSelection.collapsed(
          offset: question.length,
        );
      }
      _say(
        provider,
        res.error ??
            'Không thể lấy tư vấn AI từ dữ liệu hiện tại. Vui lòng kiểm tra kết nối và thử lại.',
        idPrefix: 'ai-err',
      );
    }
    _scrollToBottom();
  }

  /// Duyệt khuyến nghị: backend kiểm tra an toàn rồi mới tạo lệnh; trạng thái lệnh lấy từ phản hồi và nhật ký thiết bị.
  Future<void> _approve(FarmProvider provider, AiRecCard rec) async {
    if (rec.busy) return;
    final zoneId = provider.currentZone.zoneId;
    final sequence = _historySequence;
    rec.busy = true;
    provider.refreshChatState();

    final result = await AiApi.applyAiRecommendation(
      zoneId: zoneId,
      recommendationId: rec.id,
    );
    // Thẻ nằm trong FarmProvider (còn sau khi rời màn): luôn cập nhật trạng thái, kể cả khi màn đã đóng.
    rec.busy = false;
    if (result['success'] == true) {
      rec.status = 'ACCEPTED';
      rec.commandStatus = result['commandStatus']?.toString() ?? 'Pending';
      rec.commandId = result['commandId']?.toString();
    }
    provider.refreshChatState();
    if (!_isCurrentChat(provider, zoneId, sequence)) return;

    if (result['success'] == true) {
      _schedulePollCommand(provider, zoneId, rec);
      // Làm mới bối cảnh sau khi duyệt.
      _refreshContextSilently(zoneId);
    } else {
      provider.refreshChatState();
      final reason = result['blocked'] == true
          ? 'Hệ thống từ chối: ${result['message'] ?? 'kiểm tra an toàn không đạt'}'
          : (result['message']?.toString() ?? 'Áp dụng thất bại');
      _say(
        provider,
        '⚠️ Chưa thể duyệt khuyến nghị: $reason',
        idPrefix: 'ai-warn',
      );
      // 409 có thể là đã được xử lý từ trước hoặc bị chặn an toàn: lấy trạng thái thật từ lịch sử thay vì đoán.
      if (result['blocked'] == true)
        _syncStatusFromHistory(provider, zoneId, rec);
    }
  }

  Future<void> _reject(FarmProvider provider, AiRecCard rec) async {
    if (rec.busy) return;
    final zoneId = provider.currentZone.zoneId;
    final sequence = _historySequence;
    rec.busy = true;
    provider.refreshChatState();
    final result = await AiApi.applyAiRecommendation(
      zoneId: zoneId,
      recommendationId: rec.id,
      decision: 'Rejected',
      reason: 'Từ chối bởi chủ trang trại',
    );
    rec.busy = false;
    if (result['success'] == true) rec.status = 'REJECTED';
    provider.refreshChatState();
    if (!_isCurrentChat(provider, zoneId, sequence)) return;
    if (result['success'] != true) {
      _say(
        provider,
        result['message']?.toString() ?? 'Không thể lưu quyết định từ chối.',
        idPrefix: 'ai-warn',
      );
      if (result['blocked'] == true) {
        _syncStatusFromHistory(provider, zoneId, rec);
      }
    }
    provider.refreshChatState();
  }

  Future<void> _syncStatusFromHistory(
    FarmProvider provider,
    String zoneId,
    AiRecCard rec,
  ) async {
    // Được gọi không chờ (fire-and-forget): lỗi mạng phải được nuốt tại đây, không thành ngoại lệ không bắt được.
    final List<Map<String, dynamic>> history;
    try {
      history = await AiApi.getAiHistory(zoneId);
    } catch (_) {
      return;
    }
    if (!mounted || provider.currentZone.zoneId != zoneId) return;
    final match = history
        .where((h) => (h['recommendationId'] ?? h['id'])?.toString() == rec.id)
        .firstOrNull;
    final status = match?['status']?.toString().toUpperCase();
    if (status != null && status.isNotEmpty && status != rec.status) {
      rec.status = status;
      provider.refreshChatState();
    }
  }

  /// Hỏi lại nhật ký lệnh để thấy trạng thái thật từ thiết bị: sớm sau 2,5 và 5,5 giây (như web), rồi tới quá hạn phản
  /// hồi 30 giây của backend để lệnh hết hạn không nằm mãi ở "chờ thiết bị xác nhận".
  void _schedulePollCommand(
    FarmProvider provider,
    String zoneId,
    AiRecCard rec,
  ) {
    final id = rec.commandId;
    if (id == null || id.isEmpty) return;
    Future<void> poll({required bool isLastAttempt}) async {
      try {
        final logs = await AutomationApi.getActuatorHistory(zoneId);
        final cmd = logs
            .where((c) => (c['commandId'] ?? c['id'])?.toString() == id)
            .firstOrNull;
        final real = cmd?['status']?.toString();
        if (mounted && real != null && aiCommandLabels.containsKey(real)) {
          rec.commandStatus = real;
          provider.refreshChatState();
        }
      } catch (_) {
        // Những lần kiểm tra còn lại vẫn có thể nhận được phản hồi.
      }
      if (isLastAttempt &&
          mounted &&
          (rec.commandStatus == 'Pending' || rec.commandStatus == 'Sent')) {
        rec.commandStatus = 'Unverified';
        provider.refreshChatState();
      }
    }

    const delays = [2500, 5500, 15000, 37000, 50000];
    for (final ms in delays) {
      _pollTimers.add(
        Timer(
          Duration(milliseconds: ms),
          () => poll(isLastAttempt: ms == delays.last),
        ),
      );
    }
  }

  Future<void> _confirmClearHistory(FarmProvider provider) async {
    final zoneId = provider.currentZone.zoneId;
    if (zoneId.isEmpty) return;
    final conversationId = _conversationId;
    final sequence = _historySequence;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Row(
          children: [
            Icon(Icons.delete_outline, color: Color(0xFFEF4444), size: 22),
            SizedBox(width: 8),
            Expanded(
              child: Text(
                'Xóa lịch sử tư vấn?',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
              ),
            ),
          ],
        ),
        content: Text(
          conversationId == null
              ? 'Bạn có chắc chắn muốn xóa toàn bộ lịch sử trò chuyện và khuyến nghị AI của khu vực này?\n\nDữ liệu kiểm toán trên máy chủ vẫn được lưu trữ theo quy định.'
              : 'Ẩn hội thoại này khỏi lịch sử? Dữ liệu kiểm toán vẫn được lưu trên máy chủ.',
          style: const TextStyle(
            fontSize: 13,
            color: Color(0xFF475569),
            height: 1.4,
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text(
              'Hủy',
              style: TextStyle(color: Color(0xFF64748B)),
            ),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFFEF4444),
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(8),
              ),
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Xác nhận xóa'),
          ),
        ],
      ),
    );

    if (confirmed != true || !_isCurrentChat(provider, zoneId, sequence))
      return;
    var ok = false;
    try {
      if (conversationId == null) {
        ok = await AiApi.clearAiHistory(zoneId);
      } else {
        await AiApi.archiveConversation(zoneId, conversationId);
        ok = true;
      }
    } catch (_) {}
    if (!mounted || !_isCurrentChat(provider, zoneId, sequence)) return;
    if (ok) {
      _historySequence++;
      _conversationId = null;
      for (final t in _pollTimers) {
        t.cancel();
      }
      _pollTimers.clear();
      _rebuild(() => _isTyping = false);
      provider.setChatMessages([
        ChatMessageModel(
          id: 'm-reset-${DateTime.now().millisecondsSinceEpoch}',
          text:
              'Lịch sử tư vấn đã được làm mới. Tôi sẵn sàng phân tích vi khí hậu và trả lời các câu hỏi mới của bạn!',
          isUser: false,
          time: _formatTime(DateTime.now()),
        ),
      ]);
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Không thể xóa lịch sử tư vấn AI lúc này. Vui lòng thử lại sau.',
          ),
          backgroundColor: Color(0xFFEF4444),
        ),
      );
    }
  }
}
