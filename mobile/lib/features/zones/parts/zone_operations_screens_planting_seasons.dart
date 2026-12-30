part of '../zone_operations_screens.dart';

// ═══════════════════════════════════════════════════════════════════════════
// 3. Vụ trồng của Zone: sản lượng, giai đoạn sinh trưởng, xuất Excel tổng kết
// ═══════════════════════════════════════════════════════════════════════════
class ZonePlantingSeasonsScreen extends StatefulWidget {
  final ZoneModel zone;
  const ZonePlantingSeasonsScreen({super.key, required this.zone});

  @override
  State<ZonePlantingSeasonsScreen> createState() =>
      _ZonePlantingSeasonsScreenState();
}

class _ZonePlantingSeasonsScreenState extends State<ZonePlantingSeasonsScreen> {
  ZoneModel get zone => widget.zone;
  int _version = 0; // đổi để tải lại danh sách sau khi tạo vụ
  bool _hasRunning = false; // Zone đã có vụ đang canh tác: không tạo thêm vụ
  bool _exporting = false;
  int _seasonPage = 1;
  static const int _seasonPageSize = 10;

  static const _statusVi = {
    'Planned': ('Dự kiến', Color(0xFF0284C7)),
    'InProgress': ('Đang canh tác', _green),
    'Completed': ('Đã thu hoạch', Color(0xFF7C3AED)),
    'Cancelled': ('Đã hủy', _muted),
  };

  /// null, rỗng hoặc chuỗi "null" (do nội suy chuỗi) đều là ID thiếu.
  static String? _validId(Object? v) {
    final t = '${v ?? ''}'.trim();
    return t.isEmpty || t.toLowerCase() == 'null' ? null : t;
  }

  Future<void> _export(BuildContext context) async {
    if (_exporting) return;
    setState(() => _exporting = true);
    try {
      final bytes = await CropApi.downloadSeasonSummaryExcel(zone.zoneId);
      await saveAndShareFile(
        safeFileName('SmartFarm_TongKetVu_${zone.name}.xlsx'),
        bytes,
        mimeType:
            'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
      );
    } catch (e) {
      if (context.mounted) {
        _toast(context, 'Xuất Excel thất bại: ${_err(e)}', error: true);
      }
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final role = context.read<FarmProvider>().currentRole;
    final isOwner = role == 'OWNER';
    // Chỉ Chủ trang trại có nút Thu hoạch trực tiếp; Nông dân nhập thu hoạch trong công việc được giao.
    final canRecordYield = isOwner;
    return Scaffold(
      backgroundColor: AppColors.farmCanvas,
      floatingActionButton: isOwner && !_hasRunning
          ? FloatingActionButton.extended(
              backgroundColor: const Color(0xFF047857),
              foregroundColor: Colors.white,
              icon: const Icon(Icons.add),
              label: const Text(
                'Tạo vụ trồng',
                style: TextStyle(fontWeight: FontWeight.bold),
              ),
              onPressed: () async {
                final created = await showCreateSeasonSheet(context, zone);
                if (created == true && context.mounted) {
                  await context.read<FarmProvider>().fetchFromApi();
                  if (mounted) setState(() => _version++);
                }
              },
            )
          : null,
      appBar: AppBar(
        title: Text(
          'Vụ trồng · ${zone.name}',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.bold,
            color: AppColors.ink,
          ),
        ),
        backgroundColor: AppColors.farmCanvas,
        foregroundColor: AppColors.ink,
        elevation: 0,
        actions: [
          if (isOwner)
            IconButton(
              tooltip: 'Xuất Excel tổng kết vụ',
              icon: _exporting
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(
                      Icons.file_download_outlined,
                      color: AppColors.ink,
                    ),
              onPressed: _exporting ? null : () => _export(context),
            ),
        ],
      ),
      body: SafeArea(
        top: false,
        child: _AsyncList<List<Map<String, dynamic>>>(
          key: ValueKey('seasons_$_version'),
          load: () async {
            final list = await CropApi.getPlantingSeasons(zoneId: zone.zoneId);
            list.sort(compareSeasonsForDisplay);
            final running = hasRunningSeason(list);
            if (running != _hasRunning) {
              WidgetsBinding.instance.addPostFrameCallback((_) {
                if (mounted) setState(() => _hasRunning = running);
              });
            }
            return list;
          },
          builder: (context, seasons, reload) {
            if (seasons.isEmpty) {
              return _empty(
                isOwner
                    ? 'Zone chưa có vụ trồng nào. Bấm "Tạo vụ trồng" để tạo vụ cho Zone này.'
                    : 'Zone chưa có vụ trồng nào.',
                Icons.eco_outlined,
              );
            }
            final totalPages =
                (seasons.length + _seasonPageSize - 1) ~/ _seasonPageSize;
            final safePage = _seasonPage.clamp(1, totalPages);
            final startIdx = (safePage - 1) * _seasonPageSize;
            final endIdx = (startIdx + _seasonPageSize).clamp(
              0,
              seasons.length,
            );
            final pagedSeasons = seasons.sublist(startIdx, endIdx);
            return ListView.separated(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: EdgeInsets.fromLTRB(
                16,
                16,
                16,
                isOwner && !_hasRunning ? 92 : 24,
              ),
              itemCount:
                  pagedSeasons.length +
                  (seasons.length > _seasonPageSize ? 1 : 0),
              separatorBuilder: (_, _) => const SizedBox(height: 10),
              itemBuilder: (context, i) {
                if (i == pagedSeasons.length) {
                  return ListPaginationBar(
                    page: safePage,
                    pageSize: _seasonPageSize,
                    totalItems: seasons.length,
                    itemLabel: 'vụ trồng',
                    onPageChanged: (p) => setState(() => _seasonPage = p),
                  );
                }
                final s = pagedSeasons[i];
                final status =
                    _statusVi['${s['status']}'] ?? ('${s['status']}', _muted);
                final yieldKg = s['actualYieldKg'];
                final statusCode = '${s['status']}';
                final open =
                    statusCode == 'InProgress' || statusCode == 'Planned';
                final profileId = _validId(s['growthProfileId']);
                final seasonId = _validId(
                  s['seasonId'] ?? s['plantingSeasonId'],
                );
                // Khớp quy tắc Backend & Web: vụ đang canh tác (InProgress) hoặc đã kết thúc (Completed) đều mở được Sản lượng.
                final canYield =
                    statusCode == 'InProgress' || statusCode == 'Completed';
                return Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: const Color(0xFFE2E8F0)),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              '${s['name'] ?? 'Vụ trồng'}',
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontWeight: FontWeight.bold,
                                fontSize: 14,
                                color: _ink,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Text(
                            status.$1,
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.bold,
                              color: status.$2,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '${seasonCropLabel(s, zone.currentCrop)}${s['varietyName'] != null ? ' · giống ${s['varietyName']}' : ''}',
                        style: const TextStyle(fontSize: 12, color: _ink),
                      ),
                      Text(
                        '${formatDate(s['startDate'])} → ${formatDate(s['actualEndDate'] ?? s['expectedEndDate'])}'
                        ' · Giai đoạn: ${displayStageName(s['currentGrowthStageName']?.toString())}',
                        style: const TextStyle(fontSize: 11, color: _muted),
                      ),
                      if (yieldKg != null)
                        Text(
                          'Sản lượng: $yieldKg kg',
                          style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.bold,
                            color: _green,
                          ),
                        ),
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 8,
                        children: [
                          TextButton.icon(
                            icon: const Icon(Icons.timeline, size: 16),
                            label: Text(
                              profileId == null
                                  ? 'Giai đoạn (thiếu hồ sơ)'
                                  : 'Giai đoạn',
                            ),
                            onPressed: profileId == null
                                ? null
                                : () => Navigator.push(
                                    context,
                                    MaterialPageRoute(
                                      builder: (_) => GrowthStagesScreen(
                                        profileId: profileId,
                                        title:
                                            '${s['growthProfileName'] ?? s['cropName'] ?? 'Hồ sơ sinh trưởng'}',
                                        currentStageId: _validId(
                                          s['currentGrowthStageId'],
                                        ),
                                      ),
                                    ),
                                  ),
                          ),
                          if (seasonId != null)
                            TextButton.icon(
                              icon: const Icon(
                                Icons.history_edu_rounded,
                                size: 16,
                              ),
                              label: const Text('Nhật ký hoạt động'),
                              onPressed: () => showSeasonActivitySheet(
                                context,
                                zoneId: zone.zoneId,
                                zoneName: zone.name,
                                seasonId: seasonId,
                                seasonName: '${s['name'] ?? 'Vụ trồng'}',
                                startDate: s['startDate']?.toString(),
                                endDate:
                                    (s['actualEndDate'] ??
                                            (statusCode == 'InProgress'
                                                ? null
                                                : s['expectedEndDate']))
                                        ?.toString(),
                              ),
                            ),
                          if (open && seasonId != null)
                            TextButton.icon(
                              icon: const Icon(
                                Icons.calendar_month_outlined,
                                size: 16,
                              ),
                              label: const Text('Lịch tưới theo ngày'),
                              onPressed: () => Navigator.push(
                                context,
                                MaterialPageRoute(
                                  builder: (_) =>
                                      SeasonIrrigationCalendarScreen(
                                        zone: zone,
                                        seasonId: seasonId,
                                      ),
                                ),
                              ),
                            ),
                          if (canRecordYield &&
                              canYield &&
                              seasonId != null &&
                              (statusCode != 'Completed' || isOwner))
                            TextButton.icon(
                              style: TextButton.styleFrom(
                                minimumSize: const Size(0, 44),
                              ),
                              icon: const Icon(
                                Icons.agriculture_outlined,
                                size: 16,
                              ),
                              label: Text(
                                statusCode == 'Completed'
                                    ? 'Sửa thu hoạch'
                                    : 'Thu hoạch',
                              ),
                              onPressed: () async {
                                final ok = await showHarvestYieldDialog(
                                  context,
                                  zoneId: zone.zoneId,
                                  zoneName: zone.name,
                                  areaM2: zone.areaM2,
                                  cropLabel: seasonCropLabel(
                                    s,
                                    zone.currentCrop,
                                  ),
                                  season: s,
                                );
                                if (ok == true && context.mounted) {
                                  // Cập nhật dữ liệu Zone (trạng thái vụ/giai đoạn) rồi danh sách vụ.
                                  await context
                                      .read<FarmProvider>()
                                      .fetchFromApi(force: true);
                                  await reload();
                                }
                              },
                            ),
                          if (isOwner &&
                              statusCode == 'InProgress' &&
                              seasonId != null)
                            TextButton.icon(
                              style: TextButton.styleFrom(
                                minimumSize: const Size(0, 44),
                                foregroundColor: const Color(0xFFB91C1C),
                              ),
                              icon: const Icon(Icons.flag_outlined, size: 16),
                              label: const Text('Kết thúc mùa vụ'),
                              onPressed: () async {
                                final ok = await showCloseSeasonDialog(
                                  context,
                                  zoneId: zone.zoneId,
                                  zoneName: zone.name,
                                  season: s,
                                );
                                if (ok == true && context.mounted) {
                                  _toast(context, 'Đã kết thúc mùa vụ.');
                                  await context
                                      .read<FarmProvider>()
                                      .fetchFromApi(force: true);
                                  await reload();
                                }
                              },
                            ),
                        ],
                      ),
                    ],
                  ),
                );
              },
            );
          },
        ),
      ),
    );
  }
}
