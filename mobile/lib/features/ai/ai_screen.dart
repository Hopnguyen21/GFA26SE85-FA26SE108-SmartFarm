import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import '../../core/providers/farm_provider.dart';
import '../../core/services/api_service.dart';
import '../../core/theme/app_theme.dart';
import '../../core/models/models.dart';
import '../../core/utils/ai_text.dart';
import '../../core/widgets/auto_refresh.dart';
import 'ai_payload_sheet.dart';
import 'ai_payload_snapshot.dart';
import 'rain_delay_note.dart';

part 'parts/ai_screen_actions.dart';
part 'parts/ai_screen_context_banner.dart';
part 'parts/ai_screen_messages.dart';
part 'parts/ai_screen_widgets.dart';

const Color _kAiGreen = Color(0xFF047857);

/// Trợ lý AI Nông học VietGAP của Owner: cùng bố cục và thao tác với web (`AIAssistantPage`).
class AiAssistantScreen extends StatefulWidget {
  final String? initialZoneId;
  const AiAssistantScreen({super.key, this.initialZoneId});

  @override
  State<AiAssistantScreen> createState() => _AiAssistantScreenState();
}

class _AiAssistantScreenState extends State<AiAssistantScreen> {
  /// Cho phép code trong các file part (extension) cập nhật state.
  void _rebuild(VoidCallback fn) => setState(fn);

  final TextEditingController _controller = TextEditingController();
  final ScrollController _scrollController = ScrollController();
  bool _isTyping = false; // AI đang đối chiếu dữ liệu
  final List<Timer> _pollTimers = [];

  // Gợi ý nhanh: nhãn ngắn hiển thị, câu hỏi đầy đủ gửi cho AI (như web).
  static const List<(IconData, String, String)> _quickPrompts = [
    (
      Icons.water_drop_outlined,
      'Nhu cầu tưới',
      'Nhiệt độ và độ ẩm đất hiện tại thế nào, có cần kích hoạt tưới nhỏ giọt không?',
    ),
    (
      Icons.bug_report_outlined,
      'Sâu bệnh hại',
      'Cây trồng ở giai đoạn hiện tại có nguy cơ mắc bệnh gì và cách phòng trừ IPM theo VietGAP?',
    ),
    (
      Icons.cloud_outlined,
      'Thời tiết',
      'Thời tiết dự báo tiếp theo có thích hợp cho sự phát triển của cây không?',
    ),
    (
      Icons.schedule,
      'Lịch tưới',
      'Có lịch tưới tự động nào sắp chạy trong hôm nay không?',
    ),
    (
      Icons.umbrella_outlined,
      'Hoãn tưới khi mưa',
      'Với xác suất mưa ngoài trời hiện tại, lịch tưới và luật tự động của Zone có bị tạm hoãn không?',
    ),
  ];

  bool _isLoadingHistory = false;
  int _historySequence = 0;
  String? _conversationId;
  bool _isLoadingContext = false;
  bool _showSensors = false;
  bool _showQueue = false;
  Map<String, dynamic>? _aiContext;

  /// Lịch tưới và luật tự động của một Zone, để ghi đúng mục nào bị hoãn cạnh dự báo mưa; chỉ tải khi chi tiết đang mở.
  ({
    String zoneId,
    List<ScheduleModel> schedules,
    List<Map<String, dynamic>> rules,
  })?
  _rainRules;

  /// Zone mà hội thoại và bối cảnh đang hiển thị thuộc về; null trước lần nạp đầu tiên.
  String? _dataZoneId;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final provider = Provider.of<FarmProvider>(context, listen: false);
      if (provider.currentRole != 'OWNER') return;
      final requested = widget.initialZoneId;
      if (requested != null && requested.isNotEmpty) {
        provider.selectZoneById(requested);
      }
      _loadDataForZone(provider, provider.currentZone.zoneId);
    });
  }

  /// Làm mới bối cảnh cảm biến của Zone đang chọn (mỗi 10 giây như web, qua [AutoRefresh]).
  Future<void> _autoRefreshContext() async {
    // Chưa nạp lần đầu hoặc đang nạp thì lượt nạp đó đã lấy bối cảnh.
    if (!mounted || _isLoadingContext || _dataZoneId == null) return;
    final provider = Provider.of<FarmProvider>(context, listen: false);
    final zoneId = provider.currentZone.zoneId;
    if (zoneId.isEmpty) return;
    await Future.wait([
      _refreshContextSilently(zoneId),
      if (_showSensors) _loadRainRules(zoneId),
    ]);
  }

  Future<void> _loadRainRules(String zoneId) async {
    if (zoneId.isEmpty) return;
    try {
      final schedules = AutomationApi.fetchZoneSchedules(zoneId);
      final rules = AutomationApi.getAutoRules(zoneId);
      final params = BusinessParametersStore.refresh();
      await Future.wait<Object>([schedules, rules, params]);
      final loaded = (
        zoneId: zoneId,
        schedules: await schedules,
        rules: await rules,
      );
      if (!mounted || _dataZoneId != zoneId) return;
      setState(() => _rainRules = loaded);
    } catch (_) {
      // Không tải được thì giữ bản đã có; không đoán lịch hay luật nào bị hoãn.
    }
  }

  Future<void> _refreshContextSilently(String zoneId) async {
    try {
      final ctx = await AiApi.getAiContext(zoneId);
      // Phản hồi về trễ sau khi đã đổi Zone thì bỏ, không ghi đè bối cảnh của Zone mới.
      if (!mounted || ctx == null) return;
      final current = Provider.of<FarmProvider>(context, listen: false);
      if (current.currentZone.zoneId != zoneId) return;
      setState(() => _aiContext = ctx);
    } catch (_) {}
  }

  @override
  void dispose() {
    for (final t in _pollTimers) {
      t.cancel();
    }
    _controller.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  void _scrollToBottom() {
    Future.delayed(const Duration(milliseconds: 200), () {
      if (!mounted || !_scrollController.hasClients) return;
      final maxExtent = _scrollController.position.maxScrollExtent;
      if (MediaQuery.disableAnimationsOf(context)) {
        _scrollController.jumpTo(maxExtent);
      } else {
        _scrollController.animateTo(
          maxExtent,
          duration: const Duration(milliseconds: 300),
          curve: Curves.easeOut,
        );
      }
    });
  }

  String _formatTime(DateTime dt) {
    final h = dt.hour.toString().padLeft(2, '0');
    final m = dt.minute.toString().padLeft(2, '0');
    return '$h:$m';
  }

  @override
  Widget build(BuildContext context) {
    final farmProvider = Provider.of<FarmProvider>(context);
    if (farmProvider.currentRole != 'OWNER') {
      return Scaffold(
        backgroundColor: AppColors.farmCanvas,
        appBar: AppBar(
          backgroundColor: AppColors.farmCanvas,
          foregroundColor: AppColors.ink,
          title: const Text(
            'Trợ Lý Nông Học AI',
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
          ),
        ),
        body: const Center(
          child: Padding(
            padding: EdgeInsets.all(24),
            child: Text(
              'Tính năng Trợ lý Nông học AI chỉ dành cho Chủ trang trại.',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 14, color: Color(0xFF475569)),
            ),
          ),
        ),
      );
    }
    final zone = farmProvider.currentZone;
    // Zone đang chọn đã đổi ở màn khác (Trang Trại, chi tiết Zone...): nạp lại, nếu không hội thoại và nút duyệt khuyến
    // nghị của Zone cũ vẫn nằm dưới tên Zone mới.
    if (_dataZoneId != null && _dataZoneId != zone.zoneId) {
      _dataZoneId = zone.zoneId;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && farmProvider.currentZone.zoneId == zone.zoneId) {
          _loadDataForZone(farmProvider, zone.zoneId);
        }
      });
    }
    final queue = _queueOf(farmProvider);
    // Bàn phím đang mở: ẩn gợi ý nhanh để vùng hội thoại còn đủ chỗ trên màn nhỏ.
    final keyboardOpen = MediaQuery.of(context).viewInsets.bottom > 0;

    final screen = Scaffold(
      backgroundColor: AppColors.farmCanvas,
      appBar: AppBar(
        backgroundColor: AppColors.farmCanvas,
        foregroundColor: AppColors.ink,
        surfaceTintColor: Colors.transparent,
        systemOverlayStyle: SystemUiOverlayStyle.dark,
        elevation: 0,
        title: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(6),
              decoration: BoxDecoration(
                color: const Color(0xFFC7F4DD),
                borderRadius: BorderRadius.circular(8),
              ),
              child: const Icon(
                Icons.smart_toy_outlined,
                color: AppColors.primaryDark,
                size: 20,
              ),
            ),
            const SizedBox(width: 10),
            const Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    'Trợ lý AI Nông học',
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.bold,
                      color: AppColors.ink,
                    ),
                    overflow: TextOverflow.ellipsis,
                  ),
                  Text(
                    'Vi khí hậu & đề xuất tưới',
                    style: TextStyle(fontSize: 12, color: Color(0xFF42635A)),
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
          ],
        ),
        actions: [
          PopupMenuButton<String>(
            icon: const Icon(Icons.forum_outlined),
            tooltip: 'Hội thoại AI',
            enabled: zone.zoneId.isNotEmpty && !_isLoadingContext,
            onSelected: (action) {
              if (action == 'new') {
                _newConversation(farmProvider);
              } else if (action == 'clear') {
                _confirmClearHistory(farmProvider);
              } else {
                _showConversations(farmProvider);
              }
            },
            itemBuilder: (_) => const [
              PopupMenuItem(value: 'new', child: Text('Cuộc trò chuyện mới')),
              PopupMenuItem(value: 'history', child: Text('Lịch sử hội thoại')),
              PopupMenuItem(value: 'clear', child: Text('Xóa lịch sử Zone')),
            ],
          ),
          PopupMenuButton<int>(
            icon: Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              decoration: BoxDecoration(
                color: const Color(0xFFDDF5E8),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: const Color(0xFFAFDBC9)),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.swap_horiz, color: AppColors.ink, size: 16),
                  const SizedBox(width: 4),
                  if (!keyboardOpen)
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 80),
                      child: Text(
                        zone.name,
                        style: const TextStyle(
                          fontSize: 12,
                          color: AppColors.ink,
                          fontWeight: FontWeight.bold,
                        ),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                ],
              ),
            ),
            tooltip: 'Chọn Khu Vực (Zone)',
            onSelected: (i) {
              farmProvider.selectZone(i);
              final newZone = farmProvider.zones[i];
              _loadDataForZone(farmProvider, newZone.zoneId);
            },
            itemBuilder: (_) => [
              for (final e in farmProvider.zones.asMap().entries)
                PopupMenuItem(
                  value: e.key,
                  child: Text(
                    '${e.value.farmName.isNotEmpty ? '[${e.value.farmName}] ' : ''}${e.value.name}',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: e.key == farmProvider.selectedZoneIndex
                          ? FontWeight.bold
                          : FontWeight.normal,
                      color: e.key == farmProvider.selectedZoneIndex
                          ? _kAiGreen
                          : Colors.black87,
                    ),
                  ),
                ),
            ],
          ),
        ],
      ),
      body: zone.zoneId.isEmpty
          ? _buildNoPermissionView(farmProvider)
          : LayoutBuilder(
              builder: (context, box) => Column(
                children: [
                  // Banner + hàng đợi tối đa 40% chiều cao (cuộn được) để khung chat luôn còn chỗ ở cửa sổ thấp.
                  ConstrainedBox(
                    constraints: BoxConstraints(maxHeight: box.maxHeight * 0.4),
                    child: SingleChildScrollView(
                      child: Column(
                        children: [
                          _buildContextBanner(zone),
                          _buildQueueStrip(farmProvider, queue),
                        ],
                      ),
                    ),
                  ),
                  if (_isLoadingHistory || _isLoadingContext)
                    const LinearProgressIndicator(
                      color: _kAiGreen,
                      backgroundColor: Color(0xFFECFDF5),
                      minHeight: 2,
                    ),
                  Expanded(
                    child: ListView.builder(
                      controller: _scrollController,
                      keyboardDismissBehavior:
                          ScrollViewKeyboardDismissBehavior.onDrag,
                      padding: const EdgeInsets.all(14),
                      itemCount:
                          farmProvider.chatMessages.length +
                          (_isTyping ? 1 : 0),
                      itemBuilder: (context, index) {
                        if (_isTyping &&
                            index == farmProvider.chatMessages.length) {
                          return _buildTypingIndicator();
                        }
                        final msg = farmProvider.chatMessages[index];
                        return Padding(
                          padding: const EdgeInsets.only(bottom: 14),
                          child: _buildMessage(msg, farmProvider),
                        );
                      },
                    ),
                  ),
                  // Chiều cao thấp (cửa sổ nhỏ/web): bỏ gợi ý nhanh để khung chat luôn còn chỗ, không tràn.
                  if (!keyboardOpen && box.maxHeight >= 630)
                    _buildQuickPrompts(farmProvider),
                  _buildInputBar(farmProvider),
                ],
              ),
            ),
    );
    // Tab đang ẩn, màn bị che hoặc app ở nền thì không hỏi; quay lại thì hỏi ngay.
    return AutoRefresh(
      interval: const Duration(seconds: 10),
      onRefresh: _autoRefreshContext,
      child: screen,
    );
  }
}
