part of '../crop_profiles_screen.dart';

void _showCreateZoneDialogImpl(BuildContext context, FarmProvider provider) {
  if (!provider.canManageFarmStructure) {
    showAppSnack(
      context,
      'Chỉ chủ trang trại mới được tạo Farm, Thửa đất hoặc Zone.',
      error: true,
    );
    return;
  }
  final nextZoneNum = provider.zones.length + 1;
  final nameController = TextEditingController(text: 'Khu vực 0$nextZoneNum');
  var autoName = nameController.text;
  final areaController = TextEditingController();
  String?
  selectedFarmerId; // không bắt buộc: gán nhân công qua quyền Zone sau khi tạo
  // Zone phải thuộc một thửa đất thật; không tạo trên lô giả.
  if (provider.fieldsForCurrentFarm.isEmpty) {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text(
          'Trang trại chưa có thửa đất. Hãy tạo thửa đất trước khi tạo Zone.',
        ),
      ),
    );
    return;
  }
  String? selectedFieldId =
      provider.selectedFieldId ??
      (provider.fieldsForCurrentFarm.isNotEmpty
          ? provider.fieldsForCurrentFarm.first.fieldId
          : null);
  List<LatLng>? currentZonePolygon;
  // Chọn cây + hồ sơ canh tác (không bắt buộc). Dữ liệu từ API; lưu qua Vụ trồng sau khi Zone được tạo.
  final cropPlan = ZoneCropPlanController();
  var submitting = false;
  // Vụ trồng tạo kèm Zone. Chỉ khi bật mục này mới chọn được cây và hồ sơ (cây của Zone được gán qua vụ trồng).
  var createSeason = false;
  final seasonNameController = TextEditingController();
  var seasonStart = DateUtils.dateOnly(DateTime.now());
  DateTime? chosenSeasonEnd;
  DateTime endAfter(int days) =>
      DateTime(seasonStart.year, seasonStart.month, seasonStart.day + days);
  DateTime profileSeasonEnd() =>
      minSeasonEnd(seasonStart, profileDays: cropPlan.selection.totalDays);
  DateTime seasonEnd() =>
      chosenSeasonEnd ??
      (cropPlan.selection.totalDays > 0
          ? profileSeasonEnd()
          : endAfter(autoSeasonDays));
  int seasonLength() {
    final end = seasonEnd();
    return DateTime.utc(end.year, end.month, end.day)
        .difference(
          DateTime.utc(seasonStart.year, seasonStart.month, seasonStart.day),
        )
        .inDays;
  }

  // Bản sao hồ sơ đã tạo ở lần bấm trước (tạo Zone lỗi giữa chừng) để dùng lại khi thử lại, tránh tạo trùng.
  String? preparedCloneId;
  String? preparedKey;

  showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.white,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setModalState) {
        final fields = provider.fieldsForCurrentFarm;
        final selectedField =
            fields.where((f) => f.fieldId == selectedFieldId).firstOrNull ??
            fields.firstOrNull;
        final targetFarmId = selectedField?.farmId ?? provider.selectedFarmId;
        final farmWorkers = provider.allFarmers
            .where(
              (f) =>
                  f.farmId != null &&
                  f.farmId!.toLowerCase() == targetFarmId.toLowerCase(),
            )
            .toList();

        return ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.of(ctx).size.height * 0.9,
          ),
          child: GestureDetector(
            behavior: HitTestBehavior.translucent,
            onTap: () => FocusScope.of(ctx).unfocus(),
            child: Padding(
              padding: EdgeInsets.fromLTRB(
                20,
                16,
                20,
                MediaQuery.of(ctx).viewInsets.bottom + 24,
              ),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Center(
                      child: Container(
                        width: 40,
                        height: 4,
                        decoration: BoxDecoration(
                          color: const Color(0xFFCBD5E1),
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                    ),
                    const SizedBox(height: 14),
                    Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(
                            color: const Color(
                              0xFF10B981,
                            ).withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(14),
                          ),
                          child: const Icon(
                            Icons.add_business,
                            color: Color(0xFF047857),
                            size: 24,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text(
                                'Tạo Zone mới',
                                style: TextStyle(
                                  fontSize: 18,
                                  fontWeight: FontWeight.w800,
                                  color: Color(0xFF0F172A),
                                ),
                              ),
                              Text(
                                '${provider.currentFarm.name}${selectedField == null ? '' : ' › ${selectedField.name}'}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 12,
                                  color: Color(0xFF64748B),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),

                    FormSection(
                      title: 'Thông tin Zone',
                      icon: Icons.crop_square_rounded,
                      subtitle:
                          'Zone thuộc một thửa đất của trang trại đang chọn.',
                      children: [
                        DropdownButtonFormField<String>(
                          key: ValueKey('field-${selectedField?.fieldId}'),
                          initialValue: selectedField?.fieldId,
                          isExpanded: true,
                          decoration: const InputDecoration(
                            labelText: 'Thửa đất (Field) *',
                            prefixIcon: Icon(Icons.layers_outlined, size: 20),
                          ),
                          items: [
                            for (final f in fields)
                              DropdownMenuItem<String>(
                                value: f.fieldId,
                                child: Text(
                                  '${f.name} (${(f.areaM2 / 10000).toStringAsFixed(1)} ha)',
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                          ],
                          onChanged: (val) {
                            if (val != null)
                              setModalState(() => selectedFieldId = val);
                          },
                        ),
                        const SizedBox(height: 12),
                        TextField(
                          controller: nameController,
                          textInputAction: TextInputAction.next,
                          decoration: const InputDecoration(
                            labelText: 'Tên Zone *',
                            hintText: 'Ví dụ: Khu vực 04',
                            prefixIcon: Icon(Icons.edit_outlined, size: 20),
                          ),
                        ),
                        const SizedBox(height: 12),
                        TextField(
                          controller: areaController,
                          keyboardType: const TextInputType.numberWithOptions(
                            decimal: true,
                          ),
                          onChanged: (_) => setModalState(() {}),
                          decoration: const InputDecoration(
                            labelText: 'Diện tích (m²)',
                            helperText:
                                'Tự tính khi bạn vẽ ranh giới trên bản đồ bên dưới.',
                            prefixIcon: Icon(Icons.square_foot, size: 20),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),

                    FormSection(
                      title: 'Nhân công phụ trách',
                      icon: Icons.person_pin_circle_outlined,
                      accent: const Color(0xFF0284C7),
                      subtitle:
                          'Không bắt buộc. Có thể phân công sau trong màn Zone.',
                      children: [
                        if (farmWorkers.isEmpty)
                          const Text(
                            'Farm này chưa có nhân công. Mời Farmer ở mục Quản lý nhân công rồi phân công sau.',
                            style: TextStyle(
                              fontSize: 12,
                              color: Color(0xFF64748B),
                              height: 1.4,
                            ),
                          )
                        else
                          DropdownButtonFormField<String?>(
                            key: ValueKey('worker-$targetFarmId'),
                            initialValue: selectedFarmerId,
                            isExpanded: true,
                            decoration: const InputDecoration(
                              labelText: 'Nhân công',
                              prefixIcon: Icon(Icons.person_outline, size: 20),
                            ),
                            items: [
                              const DropdownMenuItem<String?>(
                                value: null,
                                child: Text('Chưa gán (để trống)'),
                              ),
                              for (final w in farmWorkers)
                                DropdownMenuItem<String?>(
                                  value: w.farmerId,
                                  child: Text(
                                    '${w.name} (${w.email})',
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                            ],
                            onChanged: (val) =>
                                setModalState(() => selectedFarmerId = val),
                          ),
                      ],
                    ),
                    const SizedBox(height: 12),

                    FormSection(
                      title: 'Vị trí & ranh giới (GIS)',
                      icon: Icons.satellite_alt,
                      subtitle:
                          'Chạm để chọn hoặc thêm đỉnh. Kéo các đỉnh để chỉnh ranh giới trong thửa đất.',
                      children: [
                        Builder(
                          builder: (_) {
                            final selectedField = fields.firstWhere(
                              (f) => f.fieldId == selectedFieldId,
                              orElse: () => fields.first,
                            );
                            final fieldPolygon = selectedField.polygon;

                            // Lấy danh sách các Zone đã có trên Thửa đất mẹ này
                            final existingZonesInField = provider.allZones
                                .where(
                                  (z) =>
                                      z.fieldId == selectedField.fieldId &&
                                      z.polygon != null &&
                                      z.polygon!.isNotEmpty,
                                )
                                .map(
                                  (z) => {'name': z.name, 'polygon': z.polygon},
                                )
                                .toList();

                            // Diện tích còn trống của thửa đất (backend từ chối Zone lớn hơn phần này).
                            final fieldFreeAreaM2 =
                                selectedField.areaM2 -
                                provider.allZones
                                    .where(
                                      (z) => z.fieldId == selectedField.fieldId,
                                    )
                                    .fold<double>(0, (s, z) => s + z.areaM2);

                            return MiniGISMapPicker(
                              key: ValueKey(
                                'zone_picker_${selectedField.fieldId}',
                              ),
                              initialCenter: LatLng(
                                provider.currentFarm.latitude,
                                provider.currentFarm.longitude,
                              ),
                              level: 'ZONE',
                              parentPolygon: fieldPolygon,
                              parentAreaM2: selectedField.areaM2,
                              existingZones: existingZonesInField,
                              maxDefaultAreaM2: fieldFreeAreaM2 > 0
                                  ? fieldFreeAreaM2
                                  : null,
                              emitInitialPolygon: true,
                              height: 320,
                              onPolygonChanged: (pts) {
                                currentZonePolygon = pts;
                              },
                              onAreaCalculated: (areaM2) {
                                areaController.text = areaM2.toStringAsFixed(0);
                                setModalState(() {});
                              },
                              onRegionNameResolved: (regionShortName) {
                                final newName =
                                    'Khu vực 0$nextZoneNum - Khu $regionShortName';
                                // Chỉ tự đặt tên khi người dùng chưa tự gõ.
                                if (nameController.text.trim().isEmpty ||
                                    nameController.text == autoName) {
                                  nameController.text = newName;
                                  autoName = newName;
                                }
                              },
                            );
                          },
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),

                    // Vụ trồng: phải bật tạo vụ thì mới chọn được cây và hồ sơ (cây của Zone được gán qua vụ trồng).
                    FormSection(
                      title: 'Vụ trồng',
                      icon: Icons.eco_outlined,
                      subtitle:
                          'Tạo vụ trồng rồi mới chọn được cây. Không tạo vụ thì Zone chưa gán cây; có thể tạo vụ sau trong màn Zone.',
                      children: [
                        SwitchListTile(
                          contentPadding: EdgeInsets.zero,
                          value: createSeason,
                          onChanged: submitting
                              ? null
                              : (v) => setModalState(() => createSeason = v),
                          title: const Text(
                            'Tạo vụ trồng cho Zone này',
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        if (createSeason) ...[
                          TextField(
                            controller: seasonNameController,
                            maxLength: 200,
                            decoration: const InputDecoration(
                              labelText: 'Tên vụ (không bắt buộc)',
                              hintText: 'Để trống: tự đặt "Vụ <tên cây> <năm>"',
                              prefixIcon: Icon(Icons.label_outline, size: 20),
                            ),
                          ),
                          ListenableBuilder(
                            listenable: cropPlan,
                            builder: (context, _) => Column(
                              children: [
                                Row(
                                  children: [
                                    Expanded(
                                      child: OutlinedButton.icon(
                                        icon: const Icon(Icons.event, size: 18),
                                        label: Text(
                                          'Bắt đầu: ${autoSeasonDate(seasonStart)}',
                                        ),
                                        onPressed: () async {
                                          final now = DateTime.now();
                                          final d = await showDatePicker(
                                            context: ctx,
                                            initialDate: seasonStart,
                                            firstDate: DateTime(now.year - 2),
                                            // Backend tạo vụ ở trạng thái đang canh tác ngay nên không nhận ngày bắt đầu ở tương lai.
                                            lastDate: now,
                                          );
                                          if (d == null || !ctx.mounted) return;
                                          setModalState(() {
                                            seasonStart = d;
                                          });
                                        },
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: OutlinedButton.icon(
                                        icon: const Icon(
                                          Icons.event_available,
                                          size: 18,
                                        ),
                                        label: Text(
                                          'Dự kiến: ${autoSeasonDate(seasonEnd())}',
                                        ),
                                        onPressed: () async {
                                          final minEnd = profileSeasonEnd();
                                          final initial =
                                              seasonEnd().isBefore(minEnd)
                                              ? minEnd
                                              : seasonEnd();
                                          final limit = DateTime(
                                            seasonStart.year + 3,
                                          );
                                          final d = await showDatePicker(
                                            context: ctx,
                                            initialDate: initial,
                                            firstDate: minEnd,
                                            lastDate: limit.isBefore(initial)
                                                ? initial
                                                : limit,
                                          );
                                          if (d != null && ctx.mounted) {
                                            setModalState(
                                              () => chosenSeasonEnd = d,
                                            );
                                          }
                                        },
                                      ),
                                    ),
                                  ],
                                ),
                                if (cropPlan.selection.totalDays > 0) ...[
                                  Text(
                                    'Hồ sơ: ${cropPlan.selection.totalDays} ngày · Vụ dự kiến: ${seasonLength()} ngày',
                                  ),
                                  if (seasonEnd().isBefore(profileSeasonEnd()))
                                    const Text(
                                      'Ngày kết thúc đang quá sớm so với hồ sơ canh tác.',
                                      style: TextStyle(
                                        color: Color(0xFFB45309),
                                      ),
                                    ),
                                  if (chosenSeasonEnd != null)
                                    TextButton(
                                      onPressed: () => setModalState(
                                        () => chosenSeasonEnd = null,
                                      ),
                                      child: const Text('Dùng ngày theo hồ sơ'),
                                    ),
                                ],
                              ],
                            ),
                          ),
                          const Padding(
                            padding: EdgeInsets.only(top: 6),
                            child: Text(
                              'Ngày kết thúc dự kiến cần đủ thời lượng của hồ sơ và ít nhất $minSeasonDays ngày.',
                              style: TextStyle(
                                fontSize: 11.5,
                                color: Color(0xFF64748B),
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                    if (createSeason) ...[
                      const SizedBox(height: 12),
                      ZoneCropPlanSection(
                        controller: cropPlan,
                        createsSeason: true,
                      ),
                    ],
                    const SizedBox(height: 16),

                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton(
                            onPressed: () => Navigator.pop(ctx),
                            style: OutlinedButton.styleFrom(
                              side: const BorderSide(color: Color(0xFFE2E8F0)),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(10),
                              ),
                              padding: const EdgeInsets.symmetric(vertical: 12),
                            ),
                            child: const Text(
                              'Huỷ',
                              style: TextStyle(color: Color(0xFF475569)),
                            ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          flex: 2,
                          child: ListenableBuilder(
                            listenable: cropPlan,
                            builder: (buttonContext, _) {
                              final selection = cropPlan.selection;
                              // Không tạo vụ thì vẫn tạo được Zone; bật tạo vụ thì phải điền đủ.
                              final canCreateZone =
                                  !createSeason ||
                                  (selection.active &&
                                      selection.cropId != null &&
                                      selection.profileId != null &&
                                      !seasonEnd().isBefore(
                                        profileSeasonEnd(),
                                      ) &&
                                      cropPlan.validate() == null);
                              return ElevatedButton.icon(
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: const Color(0xFF047857),
                                  foregroundColor: Colors.white,
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(10),
                                  ),
                                  padding: const EdgeInsets.symmetric(
                                    vertical: 12,
                                  ),
                                  elevation: 0,
                                ),
                                onPressed: submitting || !canCreateZone
                                    ? null
                                    : () async {
                                        // Hồ sơ cây không hợp lệ thì dừng NGAY, trước khi tạo Zone (tránh Zone mồ côi).
                                        if (createSeason) {
                                          final planError = cropPlan.validate();
                                          if (planError != null) {
                                            ScaffoldMessenger.of(
                                              context,
                                            ).showSnackBar(
                                              SnackBar(
                                                content: Text(planError),
                                                backgroundColor: const Color(
                                                  0xFFB45309,
                                                ),
                                              ),
                                            );
                                            return;
                                          }
                                        }
                                        // Kiểm tra tính hợp lệ toàn diện của ranh giới Zone (số đỉnh, tự cắt, lòi ra ngoài Thửa đất mẹ, đè lên Zone khác)
                                        if (currentZonePolygon != null &&
                                            currentZonePolygon!.length >= 3) {
                                          final selectedField = fields
                                              .firstWhere(
                                                (f) =>
                                                    f.fieldId ==
                                                    selectedFieldId,
                                                orElse: () => fields.first,
                                              );

                                          final otherZones = provider.allZones
                                              .where(
                                                (z) =>
                                                    z.fieldId ==
                                                        selectedField.fieldId &&
                                                    z.polygon != null &&
                                                    z.polygon!.length >= 3,
                                              )
                                              .map(
                                                (z) => {
                                                  'name': z.name
                                                      .split(' - ')
                                                      .first,
                                                  'polygon': z.polygon!,
                                                },
                                              )
                                              .toList();

                                          final boundaryErr =
                                              MiniGISMapPicker.validateBoundary(
                                                currentZonePolygon,
                                                parentPolygon:
                                                    selectedField.polygon,
                                                existingPolygons: otherZones,
                                                level: 'ZONE',
                                              );
                                          if (boundaryErr != null) {
                                            ScaffoldMessenger.of(
                                              context,
                                            ).showSnackBar(
                                              SnackBar(
                                                content: Text(
                                                  '⚠️ $boundaryErr',
                                                ),
                                                backgroundColor: const Color(
                                                  0xFFEF4444,
                                                ),
                                                behavior:
                                                    SnackBarBehavior.floating,
                                                shape: RoundedRectangleBorder(
                                                  borderRadius:
                                                      BorderRadius.circular(10),
                                                ),
                                              ),
                                            );
                                            return;
                                          }
                                        }

                                        final zoneName =
                                            nameController.text.trim().isEmpty
                                            ? 'Khu vực 0$nextZoneNum'
                                            : nameController.text.trim();
                                        final area =
                                            double.tryParse(
                                              areaController.text,
                                            ) ??
                                            0.0;
                                        final messenger = ScaffoldMessenger.of(
                                          context,
                                        );
                                        // Đã bật tạo vụ thì phải chọn đủ cây và hồ sơ: không tạo Zone rồi âm thầm bỏ qua vụ.
                                        if (createSeason &&
                                            (!cropPlan.selection.active ||
                                                cropPlan.selection.cropId ==
                                                    null ||
                                                cropPlan.selection.profileId ==
                                                    null)) {
                                          messenger.showSnackBar(
                                            const SnackBar(
                                              content: Text(
                                                'Bạn đã bật "Tạo vụ trồng": hãy chọn cây và hồ sơ canh tác cho vụ, hoặc tắt mục tạo vụ.',
                                              ),
                                              backgroundColor: Color(
                                                0xFFD97706,
                                              ),
                                            ),
                                          );
                                          return;
                                        }
                                        // Hồ sơ được chọn: nhắc lại và xác nhận TRƯỚC khi tạo bản sao/Zone.
                                        if (createSeason &&
                                            cropPlan.selection.active &&
                                            cropPlan.selection.profileId !=
                                                null) {
                                          final sel = cropPlan.selection;
                                          final p = cropPlan.currentProfile;
                                          final ok = await confirmApplyProfile(
                                            ctx,
                                            zoneName: zoneName,
                                            profileName:
                                                sel.mode ==
                                                    ZoneProfileMode.custom
                                                ? sel.customName.trim()
                                                : '${p?['name'] ?? 'hồ sơ đã chọn'}',
                                            cropName:
                                                '${cropPlan.currentCrop?['name'] ?? p?['cropName'] ?? ''}',
                                            varietyName: p == null
                                                ? null
                                                : cropPlan.varietyNameOf(p),
                                            isSystem:
                                                p?['isSystemDefined'] == true,
                                            willClone:
                                                sel.mode ==
                                                ZoneProfileMode.custom,
                                            stageCount: sel.stages.length,
                                          );
                                          if (!ok || !ctx.mounted) return;
                                        }
                                        setModalState(() => submitting = true);

                                        // 1) Chuẩn bị hồ sơ (sao chép + chỉnh nếu "Tùy chỉnh bản sao") TRƯỚC khi tạo Zone. Không tạo vụ mùa.
                                        String? profileId;
                                        var profileName = '';
                                        if (createSeason &&
                                            cropPlan.selection.active) {
                                          final sel = cropPlan.selection;
                                          final key =
                                              '${sel.profileId}|${sel.customName}|${sel.customDescription}|'
                                              '${[
                                                for (final st in sel.stages) '${st.durationDays}:${[for (final r in st.requirements) '${r.min},${r.max},${r.target}'].join(';')}',
                                              ].join('/')}';
                                          final prep = await prepareZoneProfile(
                                            selection: sel,
                                            reuseCloneId: preparedKey == key
                                                ? preparedCloneId
                                                : null,
                                            dropVariety: cropPlan
                                                .genericProfileDropsVariety,
                                          );
                                          if (prep.cloned &&
                                              prep.profileId != null) {
                                            preparedCloneId = prep.profileId;
                                            preparedKey = key;
                                          }
                                          if (!prep.ok) {
                                            if (ctx.mounted)
                                              setModalState(
                                                () => submitting = false,
                                              );
                                            messenger.showSnackBar(
                                              SnackBar(
                                                content: Text(
                                                  '${prep.error ?? 'Không chuẩn bị được hồ sơ.'} Dữ liệu bạn nhập được giữ nguyên, bấm "Tạo Zone" để thử lại.',
                                                ),
                                                backgroundColor: const Color(
                                                  0xFFD97706,
                                                ),
                                              ),
                                            );
                                            return;
                                          }
                                          profileId = prep.profileId;
                                          profileName =
                                              sel.mode == ZoneProfileMode.custom
                                              ? sel.customName.trim()
                                              : '${cropPlan.currentProfile?['name'] ?? 'hồ sơ đã chọn'}';
                                        }

                                        // 2) Tạo Zone kèm hồ sơ gắn trực tiếp (backend lưu Zone.GrowthProfileId, không tạo PlantingSeason).
                                        final result = await provider
                                            .addNewZone(
                                              name: zoneName,
                                              areaM2: area,
                                              assignFarmerId: selectedFarmerId,
                                              customFieldId: selectedFieldId,
                                              polygon: currentZonePolygon,
                                              growthProfileId: profileId,
                                            );
                                        if (result.error != null) {
                                          if (ctx.mounted)
                                            setModalState(
                                              () => submitting = false,
                                            );
                                          messenger.showSnackBar(
                                            SnackBar(
                                              content: Text(
                                                preparedCloneId != null &&
                                                        profileId ==
                                                            preparedCloneId
                                                    ? '${result.error} (Hồ sơ riêng "$profileName" đã được tạo và sẽ được dùng lại khi bạn thử lại.)'
                                                    : result.error!,
                                              ),
                                              backgroundColor: const Color(
                                                0xFFEF4444,
                                              ),
                                            ),
                                          );
                                          return;
                                        }
                                        // 3) Có hồ sơ thì tự tạo vụ trồng mặc định cho Zone (giống web). Lỗi tạo vụ không hủy Zone, nhưng phải báo rõ.
                                        AutoSeasonResult? season;
                                        final seasonCropId =
                                            cropPlan.selection.cropId;
                                        final newZoneId = result.zoneId;
                                        if (createSeason &&
                                            profileId != null &&
                                            seasonCropId != null &&
                                            newZoneId != null) {
                                          final p = cropPlan.currentProfile;
                                          final v = p?['varietyId'];
                                          season = await autoCreateSeasonForNewZone(
                                            zoneId: newZoneId,
                                            cropId: seasonCropId,
                                            cropName:
                                                '${cropPlan.currentCrop?['name'] ?? p?['cropName'] ?? ''}',
                                            // Giống lấy theo hồ sơ đã gắn (hồ sơ chung thì không có giống), để vụ khớp với cây của Zone.
                                            varietyId: v == null ? null : '$v',
                                            growthProfileId: profileId,
                                            name: seasonNameController.text,
                                            startDate: seasonStart,
                                            expectedEndDate: seasonEnd(),
                                          );
                                          if (season.created)
                                            await provider.fetchFromApi();
                                        }
                                        if (!ctx.mounted) return;
                                        Navigator.pop(ctx);

                                        final warning = result.warning;
                                        final seasonCreated =
                                            season?.created == true;
                                        // Zone chưa có vụ trồng: cho Owner tạo vụ ngay từ thông báo (giống nút trên web).
                                        final createdZone = seasonCreated
                                            ? null
                                            : provider.allZones
                                                  .where(
                                                    (z) =>
                                                        z.zoneId ==
                                                        result.zoneId,
                                                  )
                                                  .firstOrNull;
                                        messenger.showSnackBar(
                                          SnackBar(
                                            showCloseIcon: true,
                                            action: createdZone == null
                                                ? null
                                                : SnackBarAction(
                                                    label: 'Tạo vụ trồng',
                                                    textColor: Colors.white,
                                                    onPressed: () {
                                                      if (!context.mounted)
                                                        return;
                                                      showCreateSeasonSheet(
                                                        context,
                                                        createdZone,
                                                      ).then((created) {
                                                        if (created == true)
                                                          provider
                                                              .fetchFromApi();
                                                      });
                                                    },
                                                  ),
                                            content: Text(
                                              [
                                                profileId != null
                                                    ? 'Đã tạo Zone "$zoneName" và gắn hồ sơ "$profileName".'
                                                    : 'Đã tạo Zone "$zoneName" (chưa tạo vụ trồng nên Zone chưa gán cây).',
                                                ?season?.message,
                                                ?warning,
                                              ].join(' '),
                                            ),
                                            backgroundColor:
                                                warning == null &&
                                                    season?.created != false
                                                ? const Color(0xFF047857)
                                                : const Color(0xFFD97706),
                                            behavior: SnackBarBehavior.floating,
                                            duration: const Duration(
                                              seconds: 7,
                                            ),
                                          ),
                                        );
                                      },
                                icon: const Icon(Icons.check, size: 18),
                                label: const Text(
                                  'Tạo Zone',
                                  style: TextStyle(fontWeight: FontWeight.bold),
                                ),
                              );
                            },
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    ),
  ).then((_) {
    disposeControllersLater([
      nameController,
      areaController,
      seasonNameController,
    ]);
    Future<void>.delayed(
      const Duration(milliseconds: 700),
      cropPlan.dispose,
    );
  });
}
