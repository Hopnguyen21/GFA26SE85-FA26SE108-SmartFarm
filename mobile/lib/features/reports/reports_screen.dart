import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:share_plus/share_plus.dart';
import '../../core/providers/farm_provider.dart';
import '../../core/services/api_service.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/user_error.dart';
import 'farm_overview_pdf.dart';
import 'parts/reports_farm_overview_tab.dart';
import 'parts/reports_zones_tab.dart';
import 'parts/reports_seasons_tab.dart';
import 'parts/reports_harvest_tab.dart';
import 'parts/reports_export_sheet.dart';
export 'reports_overview_logic.dart' show sumBucketsByZone;

/// Màn hình Báo Cáo & Thống Kê Trang Trại dành cho Chủ Trang Trại (Owner).
/// Cung cấp cái nhìn toàn diện & chính xác về:
/// 1. Tổng quan Trang trại (KPIs, tài chính, tài nguyên, công việc)
/// 2. Phân khu & Vi khí hậu (Telemetry, tiêu thụ nước/điện theo Zone)
/// 3. Mùa vụ & Tiến độ sinh trưởng (Giai đoạn, VietGAP, báo cáo vụ)
/// 4. Thu hoạch & Năng suất (Sản lượng thực tế, kg/m², so sánh vụ trước)
/// Xuất Excel đa dạng do máy chủ backend tạo.
class ReportsScreen extends StatefulWidget {
  final int initialTabIndex;

  const ReportsScreen({super.key, this.initialTabIndex = 0});

  @override
  State<ReportsScreen> createState() => _ReportsScreenState();
}

class _ReportsScreenState extends State<ReportsScreen>
    with SingleTickerProviderStateMixin {
  late TabController _tabController;
  int _days = 30;
  bool _loading = true;
  String? _error;
  bool _exportingPdf = false;
  ({String farmId, DateTime from, DateTime to})? _loadedRange;
  int _loadSeq =
      0; // chỉ lượt tải mới nhất được ghi kết quả (đổi trang trại/khoảng ngày liên tiếp không bị dữ liệu cũ đè)

  Map<String, dynamic>? _overview;
  Map<String, dynamic>? _water;
  Map<String, dynamic>? _power;
  Map<String, dynamic>? _tasks;
  Map<String, dynamic>? _inventory;
  List<Map<String, dynamic>> _plantingSeasons = [];

  @override
  void initState() {
    super.initState();
    _tabController = TabController(
      length: 4,
      vsync: this,
      initialIndex: widget.initialTabIndex.clamp(0, 3),
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _load();
    });
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  DateTime get _to => DateTime.now().toUtc();

  Future<void> _load() async {
    if (!mounted) return;
    final seq = ++_loadSeq;
    final provider = Provider.of<FarmProvider>(context, listen: false);
    if (provider.currentRole != 'OWNER') {
      setState(() {
        _loading = false;
        _error =
            'Bạn không có quyền truy cập Báo cáo (Yêu cầu tài khoản Chủ trang trại).';
      });
      return;
    }
    final farmId = provider.selectedFarmId;
    if (farmId.isEmpty) {
      setState(() {
        _loading = false;
        _error = 'Chưa chọn trang trại.';
      });
      return;
    }

    final to = _to;
    final from = to.subtract(Duration(days: _days));
    setState(() {
      _loading = true;
      _error = null;
    });

    try {
      final results = await Future.wait([
        ReportApi.getFarmReport(farmId, 'overview'),
        ReportApi.getFarmReport(farmId, 'water-usage', from: from, to: to),
        ReportApi.getFarmReport(farmId, 'electricity', from: from, to: to),
        ReportApi.getFarmReport(farmId, 'tasks', from: from, to: to),
        ReportApi.getFarmReport(farmId, 'inventory', from: from, to: to),
        CropApi.getPlantingSeasons(farmId: farmId),
      ]);

      if (!mounted || seq != _loadSeq) return;
      setState(() {
        _overview = results[0] as Map<String, dynamic>;
        _water = results[1] as Map<String, dynamic>;
        _power = results[2] as Map<String, dynamic>;
        _tasks = results[3] as Map<String, dynamic>;
        _inventory = results[4] as Map<String, dynamic>;
        _plantingSeasons = results[5] as List<Map<String, dynamic>>;
        _loadedRange = (farmId: farmId, from: from, to: to);
      });
    } catch (e) {
      if (mounted && seq == _loadSeq) {
        final msg = userFacingError(e);
        final is403 =
            msg.contains('403') ||
            msg.toLowerCase().contains('forbidden') ||
            msg.contains('không có quyền');
        setState(
          () => _error = is403
              ? 'Bạn không có quyền truy cập Báo cáo (Yêu cầu tài khoản Chủ trang trại).'
              : msg,
        );
      }
    } finally {
      // Lượt cũ kết thúc muộn không được tắt trạng thái đang tải của lượt mới.
      if (mounted && seq == _loadSeq) setState(() => _loading = false);
    }
  }

  void _onFarmSelected(String farmId) {
    final provider = Provider.of<FarmProvider>(context, listen: false);
    provider.selectFarm(farmId);
    _load();
  }

  Future<void> _exportPdf(String farmName, Rect? shareOrigin) async {
    final range = _loadedRange;
    if (range == null || _exportingPdf) return;
    final loadSeq = _loadSeq;
    setState(() => _exportingPdf = true);
    try {
      final bytes = await buildFarmOverviewPdf(
        farmName: farmName,
        from: range.from,
        to: range.to,
        overview: _overview!,
        water: _water!,
        power: _power!,
        tasks: _tasks!,
      );
      if (!mounted ||
          loadSeq != _loadSeq ||
          context.read<FarmProvider>().selectedFarmId != range.farmId) {
        return;
      }
      final date = range.to.toLocal().toIso8601String().split('T').first;
      final fileName = 'bao-cao-tong-quan-$date.pdf';
      await SharePlus.instance.share(
        ShareParams(
          files: [XFile.fromData(bytes, mimeType: 'application/pdf')],
          fileNameOverrides: [fileName],
          sharePositionOrigin: shareOrigin,
        ),
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Xuất PDF thất bại. ${userFacingError(e)}')),
        );
      }
    } finally {
      if (mounted) setState(() => _exportingPdf = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final farmProvider = Provider.of<FarmProvider>(context);
    final farmName = farmProvider.currentFarm.name;

    return Scaffold(
      backgroundColor: const Color(0xFFF8FAFC),
      appBar: AppBar(
        backgroundColor: const Color(0xFF0B5E56),
        iconTheme: const IconThemeData(color: Colors.white),
        elevation: 0,
        titleSpacing: 8,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Báo Cáo & Thống Kê',
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.bold,
                color: Colors.white,
              ),
            ),
            Text(
              farmName,
              style: const TextStyle(
                fontSize: 11.5,
                color: Color(0xFF86EFAC),
                fontWeight: FontWeight.w500,
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ],
        ),
        actions: [
          Builder(
            builder: (buttonContext) => PopupMenuButton<String>(
              tooltip: _exportingPdf ? 'Đang xuất PDF' : 'Xuất báo cáo',
              icon: _exportingPdf
                  ? const SizedBox.square(
                      dimension: 20,
                      child: CircularProgressIndicator(
                        color: Colors.white,
                        strokeWidth: 2,
                      ),
                    )
                  : const Icon(
                      Icons.file_download_outlined,
                      color: Colors.white,
                    ),
              enabled:
                  !_loading &&
                  _error == null &&
                  !_exportingPdf &&
                  _loadedRange?.farmId == farmProvider.selectedFarmId,
              itemBuilder: (_) => const [
                PopupMenuItem(
                  value: 'pdf',
                  child: Text('Báo cáo tổng quan PDF'),
                ),
                PopupMenuItem(value: 'excel', child: Text('Báo cáo Excel')),
              ],
              onSelected: (format) {
                final range = _loadedRange;
                if (range == null ||
                    _loading ||
                    _error != null ||
                    range.farmId != farmProvider.selectedFarmId) {
                  return;
                }
                if (format == 'pdf') {
                  final box = buttonContext.findRenderObject() as RenderBox;
                  _exportPdf(
                    farmProvider.currentFarm.name,
                    box.localToGlobal(Offset.zero) & box.size,
                  );
                } else {
                  showReportExportSheet(
                    context,
                    farmId: range.farmId,
                    farmName: farmProvider.currentFarm.name,
                    from: range.from,
                    to: range.to,
                  );
                }
              },
            ),
          ),
          IconButton(
            icon: const Icon(Icons.refresh_rounded, color: Colors.white),
            tooltip: 'Làm mới dữ liệu',
            onPressed: _loading ? null : _load,
          ),
        ],
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(48),
          child: Container(
            decoration: const BoxDecoration(
              color: Color(0xFF082F35),
              border: Border(
                top: BorderSide(color: Color(0xFF0D474E), width: 1),
                bottom: BorderSide(color: Color(0xFF0D474E), width: 1),
              ),
            ),
            child: TabBar(
              controller: _tabController,
              isScrollable: true,
              tabAlignment: TabAlignment.start,
              dividerColor: Colors.transparent,
              indicatorSize: TabBarIndicatorSize.tab,
              indicator: BoxDecoration(
                color: const Color(0xFF10B981).withValues(alpha: 0.24),
                borderRadius: BorderRadius.circular(24),
                border: Border.all(color: const Color(0xFF6EE7B7), width: 1.2),
              ),
              indicatorPadding: const EdgeInsets.symmetric(
                horizontal: 4,
                vertical: 6,
              ),
              labelColor: Colors.white,
              unselectedLabelColor: AppColors.textOnDarkMuted,
              labelStyle: const TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w700,
                letterSpacing: 0.2,
              ),
              unselectedLabelStyle: const TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w500,
              ),
              tabs: [
                _reportTab(Icons.insights_rounded, 'Tổng quan'),
                _reportTab(Icons.grid_view_rounded, 'Phân khu'),
                _reportTab(Icons.eco_rounded, 'Mùa vụ'),
                _reportTab(Icons.scale_rounded, 'Thu hoạch'),
              ],
            ),
          ),
        ),
      ),
      body: _loading
          ? Center(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 32),
                child: Container(
                  padding: const EdgeInsets.all(28),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(color: const Color(0xFFE2E8F0)),
                    boxShadow: const [
                      BoxShadow(
                        color: Color(0x08000000),
                        blurRadius: 12,
                        offset: Offset(0, 4),
                      ),
                    ],
                  ),
                  child: const Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      SizedBox(
                        width: 36,
                        height: 36,
                        child: CircularProgressIndicator(
                          color: Color(0xFF047857),
                          strokeWidth: 3.5,
                        ),
                      ),
                      SizedBox(height: 18),
                      Text(
                        'Đang tổng hợp dữ liệu báo cáo...',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: Color(0xFF1E293B),
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      SizedBox(height: 6),
                      Text(
                        'Đồng bộ số liệu vi khí hậu, điện nước và mùa vụ',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: Color(0xFF64748B),
                          fontSize: 12,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            )
          : _error != null
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Container(
                  padding: const EdgeInsets.all(24),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(color: const Color(0xFFFECACA)),
                    boxShadow: const [
                      BoxShadow(
                        color: Color(0x06000000),
                        blurRadius: 10,
                        offset: Offset(0, 4),
                      ),
                    ],
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: const Color(0xFFDC2626).withValues(alpha: 0.1),
                          shape: BoxShape.circle,
                        ),
                        child: const Icon(
                          Icons.error_outline_rounded,
                          size: 36,
                          color: Color(0xFFDC2626),
                        ),
                      ),
                      const SizedBox(height: 14),
                      Text(
                        _error!,
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          color: Color(0xFF1E293B),
                          fontSize: 13.5,
                          height: 1.5,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                      const SizedBox(height: 20),
                      ElevatedButton.icon(
                        onPressed: _load,
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFF047857),
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 24,
                            vertical: 12,
                          ),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                          elevation: 0,
                        ),
                        icon: const Icon(Icons.refresh_rounded, size: 18),
                        label: const Text(
                          'Thử lại',
                          style: TextStyle(
                            fontWeight: FontWeight.w600,
                            fontSize: 13,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            )
          : TabBarView(
              controller: _tabController,
              children: [
                ReportsFarmOverviewTab(
                  farmProvider: farmProvider,
                  overview: _overview,
                  water: _water,
                  power: _power,
                  tasks: _tasks,
                  inventory: _inventory,
                  days: _days,
                  onDaysChanged: (d) {
                    setState(() => _days = d);
                    _load();
                  },
                  onFarmSelected: _onFarmSelected,
                  onRefresh: _load,
                ),
                ReportsZonesTab(
                  farmProvider: farmProvider,
                  water: _water,
                  power: _power,
                  onRefresh: _load,
                ),
                ReportsSeasonsTab(
                  farmProvider: farmProvider,
                  plantingSeasons: _plantingSeasons,
                  onRefresh: _load,
                ),
                ReportsHarvestTab(
                  farmProvider: farmProvider,
                  plantingSeasons: _plantingSeasons,
                  onRefresh: _load,
                ),
              ],
            ),
    );
  }

  static Widget _reportTab(IconData icon, String label) => Tab(
    height: 44,
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [Icon(icon, size: 16), const SizedBox(width: 6), Text(label)],
      ),
    ),
  );
}
