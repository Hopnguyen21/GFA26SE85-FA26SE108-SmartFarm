part of '../schedules_automation_screen.dart';

/// Tiêu đề nhóm Zone trong danh sách phẳng của màn Lịch & Luật.
class _ZoneHeader {
  final String name;
  final int count;
  const _ZoneHeader(this.name, this.count);
}

extension _SchedulesAutomationScreenStateHelpers
    on _SchedulesAutomationScreenState {
  /// Thanh lọc nhanh theo Zone khi trang trại có từ 2 Zone trở lên.
  Widget _zoneFilterBar(FarmProvider provider) {
    if (provider.zones.length < 2) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        clipBehavior: Clip.none,
        child: Row(
          children: [
            _zoneChip(null, 'Tất cả (${provider.zones.length} Zone)'),
            for (final z in provider.zones) _zoneChip(z.zoneId, z.name),
          ],
        ),
      ),
    );
  }

  Widget _zoneChip(String? zoneId, String label) {
    final active = _selectedZoneId == zoneId;
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: ChoiceChip(
        key: Key('sched_zone_filter_${zoneId ?? "all"}'),
        label: Text(
          label,
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w600,
            color: active ? Colors.white : const Color(0xFF0F172A),
          ),
        ),
        selected: active,
        selectedColor: const Color(0xFF0B5E56),
        checkmarkColor: Colors.white,
        backgroundColor: Colors.white,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
        ),
        side: BorderSide(
          color: active ? const Color(0xFF0B5E56) : const Color(0xFFE2E8F0),
        ),
        visualDensity: VisualDensity.compact,
        onSelected: (_) {
          // ignore: invalid_use_of_protected_member
          setState(() => _selectedZoneId = zoneId);
        },
      ),
    );
  }

  Widget _buildSchedulesTab(BuildContext context, FarmProvider provider) {
    final rawList = _selectedZoneId == null
        ? provider.schedules
        : provider.schedules
              .where(
                (s) =>
                    s.zoneId.toLowerCase() == _selectedZoneId!.toLowerCase(),
              )
              .toList();
    final list = sortedSchedules(
      nameSchedules(rawList, provider.allZones, provider.actuators),
    );
    final conflicts = conflictingScheduleIds(list);
    final rows = _zoneRows<ScheduleModel>(list, (s) => s.zoneName);
    final bodyCount = rows.isEmpty ? 1 : rows.length;
    // Thẻ dẫn tới kế hoạch ca Sáng/Trưa/Chiều theo vụ (AI gợi ý) của Zone đang chọn.
    final activeZone = _selectedZoneId != null
        ? provider.zones
              .where(
                (z) =>
                    z.zoneId.toLowerCase() == _selectedZoneId!.toLowerCase(),
              )
              .firstOrNull ??
            provider.currentZone
        : provider.currentZone;
    final hasPlan = activeZone.zoneId.isNotEmpty;
    final hasZoneFilter = provider.zones.length >= 2;
    final headers = <Widget>[
      if (hasZoneFilter) _zoneFilterBar(provider),
      if (hasPlan) _seasonPlanCard(context, provider, activeZone),
    ];
    final offset = headers.length;
    return RefreshIndicator(
      onRefresh: provider.refreshSchedulesAndRules,
      child: ListView.builder(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(16),
        itemCount: bodyCount + 1 + offset,
        itemBuilder: (context, i) {
          if (i < offset) return headers[i];
          i -= offset;
          if (i == bodyCount) return const SizedBox(height: 96);
          if (rows.isEmpty) {
            if (provider.schedulesLoading) {
              return const Padding(
                padding: EdgeInsets.symmetric(vertical: 48),
                child: Center(child: CircularProgressIndicator()),
              );
            }
            return _emptyCard(
              Icons.schedule,
              'Chưa có lịch tưới định kỳ nào',
              _canConfigSchedule(provider)
                  ? 'Bấm "Thêm Mới" hoặc "Đồng bộ từ Thư viện Cây" để tạo lịch tưới 3 ca (Sáng – Trưa – Chiều) cho từng Zone.'
                  : 'Chủ trang trại chưa thiết lập lịch tưới cho các Zone.',
            );
          }
          final row = rows[i];
          if (row is _ZoneHeader) return _zoneHeader(row);
          final sch = row as ScheduleModel;
          return _buildScheduleCard(
            context,
            provider,
            sch,
            conflict: conflicts.contains(sch.scheduleId),
          );
        },
      ),
    );
  }

  /// Ca tưới theo vụ (Sáng/Trưa/Chiều) và đồng bộ từ Thư viện Cây (giống Web CF3ControlSection).
  Widget _seasonPlanCard(
    BuildContext context,
    FarmProvider provider,
    ZoneModel zone,
  ) {
    final canConfig = _canConfigSchedule(provider);
    return Container(
      key: const ValueKey('season-plan-card'),
      margin: const EdgeInsets.only(bottom: 14),
      decoration: BoxDecoration(
        color: const Color(0xFFF0F9FF),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFFBAE6FD)),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          Material(
            color: Colors.transparent,
            child: ListTile(
              leading: const Icon(Icons.auto_awesome, color: Color(0xFF0369A1)),
              title: const Text(
                'Ca tưới theo vụ (AI gợi ý)',
                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
              ),
              subtitle: Text(
                'Xem và chỉnh kế hoạch ca Sáng – Trưa – Chiều theo giai đoạn của ${zone.name}.',
                style: const TextStyle(fontSize: 11.5),
              ),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => SeasonIrrigationCalendarScreen(zone: zone),
                ),
              ),
            ),
          ),
          if (canConfig)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 10),
              child: OutlinedButton.icon(
                key: const ValueKey('sync-from-crop-library-btn'),
                style: OutlinedButton.styleFrom(
                  backgroundColor: Colors.white,
                  foregroundColor: const Color(0xFF047857),
                  side: const BorderSide(color: Color(0xFFA7F3D0)),
                  visualDensity: VisualDensity.compact,
                ),
                onPressed: () =>
                    _showSyncFromCropLibraryDialog(context, provider, zone),
                icon: const Icon(Icons.sync, size: 15),
                label: Text(
                  'Đồng bộ 3 ca từ Thư viện Cây vào ${zone.name}',
                  style: const TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  /// Đồng bộ 3 ca tưới Sáng–Trưa–Chiều từ Thư viện Cây trồng (dữ liệu thật từ CropApi & AutomationApi).
  Future<void> _showSyncFromCropLibraryDialog(
    BuildContext context,
    FarmProvider provider,
    ZoneModel zone,
  ) async {
    final messenger = ScaffoldMessenger.of(context);
    var acts = irrigationActuators(
      provider.actuators
          .where((a) => a.zoneId.toLowerCase() == zone.zoneId.toLowerCase())
          .toList(),
    );
    if (acts.isEmpty) {
      try {
        acts = irrigationActuators(
          await FarmApi.fetchZoneActuators(zone.zoneId),
        );
      } catch (_) {}
    }
    if (!context.mounted) return;
    if (acts.isEmpty) {
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            'Zone "${zone.name}" chưa có bơm/van tưới để gắn lịch đồng bộ.',
          ),
          backgroundColor: const Color(0xFFD97706),
        ),
      );
      return;
    }

    List<Map<String, dynamic>> crops;
    try {
      crops = await CropApi.getCropsForProfiles();
    } catch (e) {
      if (!context.mounted) return;
      messenger.showSnackBar(
        SnackBar(
          content: Text('Không tải được Thư viện Cây: ${userFacingError(e)}'),
          backgroundColor: const Color(0xFFDC2626),
        ),
      );
      return;
    }
    if (!context.mounted) return;
    if (crops.isEmpty) {
      messenger.showSnackBar(
        const SnackBar(content: Text('Thư viện Cây trồng đang trống.')),
      );
      return;
    }

    String? selectedCropId = '${crops.first['cropId'] ?? crops.first['id'] ?? ''}';
    String selectedActuatorId = acts.first.actuatorId;
    bool syncing = false;

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          title: const Text(
            'Đồng bộ từ Thư viện Cây trồng',
            style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
          ),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Chọn loài cây chuẩn VietGAP để tạo lịch tưới 3 ca (Sáng – Trưa – Chiều) cho ${zone.name}.',
                  style: const TextStyle(
                    fontSize: 12,
                    color: Color(0xFF475569),
                  ),
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  initialValue: selectedCropId,
                  isExpanded: true,
                  decoration: const InputDecoration(
                    labelText: 'Loại cây trồng',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                  items: [
                    for (final c in crops)
                      DropdownMenuItem(
                        value: '${c['cropId'] ?? c['id'] ?? ''}',
                        child: Text(
                          '${c['name'] ?? c['cropName'] ?? 'Cây trồng'}',
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                  ],
                  onChanged: syncing
                      ? null
                      : (v) => setLocal(() => selectedCropId = v),
                ),
                const SizedBox(height: 10),
                DropdownButtonFormField<String>(
                  initialValue: selectedActuatorId,
                  isExpanded: true,
                  decoration: const InputDecoration(
                    labelText: 'Bơm / van tưới áp dụng',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                  items: [
                    for (final a in acts)
                      DropdownMenuItem(
                        value: a.actuatorId,
                        child: Text(
                          [a.name, ?actuatorPlaceLabel(a, acts)].join(' · '),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                  ],
                  onChanged: syncing
                      ? null
                      : (v) {
                          if (v != null) {
                            setLocal(() => selectedActuatorId = v);
                          }
                        },
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: syncing ? null : () => Navigator.pop(ctx),
              child: const Text('Hủy'),
            ),
            FilledButton.icon(
              onPressed: syncing || (selectedCropId ?? '').isEmpty
                  ? null
                  : () async {
                      setLocal(() => syncing = true);
                      try {
                        final created = await AutomationApi.syncScheduleFromCrop(
                          zone.zoneId,
                          cropId: selectedCropId!,
                          actuatorId: selectedActuatorId,
                        );
                        await provider.fetchSchedules(zoneId: zone.zoneId);
                        if (ctx.mounted) Navigator.pop(ctx);
                        messenger.showSnackBar(
                          SnackBar(
                            content: Text(
                              'Đã đồng bộ ${created.length} ca tưới Sáng–Trưa–Chiều sang ${zone.name}.',
                            ),
                            backgroundColor: const Color(0xFF047857),
                          ),
                        );
                      } catch (e) {
                        if (ctx.mounted) setLocal(() => syncing = false);
                        messenger.showSnackBar(
                          SnackBar(
                            content: Text(
                              'Không đồng bộ được: ${userFacingError(e)}',
                            ),
                            backgroundColor: const Color(0xFFDC2626),
                          ),
                        );
                      }
                    },
              icon: syncing
                  ? const SizedBox(
                      width: 14,
                      height: 14,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Colors.white,
                      ),
                    )
                  : const Icon(Icons.sync, size: 16),
              label: const Text('Đồng bộ ngay'),
            ),
          ],
        ),
      ),
    );
  }

  /// Danh sách phẳng gồm tiêu đề Zone xen kẽ các mục của Zone đó (để dựng bằng ListView.builder).
  List<Object> _zoneRows<T extends Object>(
    List<T> sorted,
    String Function(T) zoneOf,
  ) {
    final out = <Object>[];
    groupByZone<T>(sorted, zoneOf).forEach((zone, items) {
      out.add(_ZoneHeader(zone.isEmpty ? 'Chưa rõ Zone' : zone, items.length));
      out.addAll(items);
    });
    return out;
  }

  Widget _zoneHeader(_ZoneHeader h) => Padding(
    padding: const EdgeInsets.only(top: 6, bottom: 8),
    child: Row(
      children: [
        const Icon(Icons.grid_view_rounded, size: 14, color: Color(0xFF64748B)),
        const SizedBox(width: 6),
        Expanded(
          child: Text(
            h.name,
            style: const TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: Color(0xFF475569),
            ),
            overflow: TextOverflow.ellipsis,
          ),
        ),
        Text(
          '${h.count}',
          style: const TextStyle(fontSize: 11, color: Color(0xFF94A3B8)),
        ),
      ],
    ),
  );

  Widget _emptyCard(IconData icon, String title, String hint) => Container(
    margin: const EdgeInsets.only(top: 24),
    padding: const EdgeInsets.all(20),
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(16),
      border: Border.all(color: const Color(0xFFE2E8F0)),
    ),
    child: Column(
      children: [
        Icon(icon, size: 32, color: const Color(0xFF94A3B8)),
        const SizedBox(height: 10),
        Text(
          title,
          style: const TextStyle(
            fontWeight: FontWeight.bold,
            fontSize: 14,
            color: Color(0xFF0F172A),
          ),
        ),
        const SizedBox(height: 6),
        Text(
          hint,
          textAlign: TextAlign.center,
          style: const TextStyle(
            fontSize: 12,
            height: 1.4,
            color: Color(0xFF64748B),
          ),
        ),
      ],
    ),
  );

  Widget _miniChip(String text, Color color) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
    decoration: BoxDecoration(
      color: color.withValues(alpha: 0.1),
      borderRadius: BorderRadius.circular(6),
    ),
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 220),
      child: Text(
        text,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          fontSize: 10.5,
          fontWeight: FontWeight.w700,
          color: color,
        ),
      ),
    ),
  );

  /// Chip mùa vụ, "Ca sáng/trưa/chiều/đêm", hoãn mưa và cảnh báo trùng giờ dưới tên Zone của thẻ lịch.
  Widget _scheduleChips(ScheduleModel sch, bool conflict) {
    final shift = shiftOfTime(sch.startTime);
    final seasonName = (sch.plantingSeasonName ?? '').trim();
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Wrap(
        spacing: 6,
        runSpacing: 4,
        children: [
          _miniChip(
            seasonName.isNotEmpty ? 'Vụ: $seasonName' : 'Lịch chung của Zone',
            seasonName.isNotEmpty
                ? const Color(0xFF047857)
                : const Color(0xFF64748B),
          ),
          if (shift != null) _miniChip(shift, const Color(0xFF0369A1)),
          if (sch.enableRainDelay)
            _miniChip(
              'Hoãn mưa ≥ ${sch.rainThresholdPercent.toStringAsFixed(0)}%',
              const Color(0xFF0284C7),
            ),
          if (conflict)
            _miniChip('Trùng giờ với lịch khác', const Color(0xFFB45309)),
        ],
      ),
    );
  }
}
