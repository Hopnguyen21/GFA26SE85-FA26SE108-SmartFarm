import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../../core/models/models.dart';
import '../../../core/providers/farm_provider.dart';
import '../../../core/services/api_service.dart';
import '../../../core/utils/user_error.dart';
import '../../alerts/zone_alert_center_screen.dart';
import '../../home/widgets/zone_temperature_gauge.dart'
    show thresholdsSavedSignal;
import '../../irrigation/schedules_automation_screen.dart';
import '../zone_climate_logic.dart';

/// Hộp thoại cài đặt ngưỡng môi trường mục tiêu của Zone (`GET/PUT /api/v1/control/environmental-configs`).
/// Tự động chỉ hiển thị các thông số thực sự đang có dữ liệu từ cảm biến của Zone (nếu tắt cảm biến nào thì ẩn thông số đó).
Future<void> showZoneThresholdSettingsModal(
  BuildContext context,
  ZoneModel zone,
) async {
  final provider = Provider.of<FarmProvider>(context, listen: false);
  Map<String, dynamic>? saved;
  String? loadError;
  ZoneTelemetrySnapshot? telemetry;

  await Future.wait([
    AutomationApi.getEnvironmentalConfig(zone.zoneId)
        .then((v) => saved = v)
        .catchError((Object e) {
          loadError = userFacingError(e);
          return null;
        }),
    FarmApi.getZoneTelemetry(zone.zoneId)
        .then<ZoneTelemetrySnapshot?>(
          (raw) => telemetry = ZoneTelemetrySnapshot.fromJson(raw),
        )
        .catchError((Object _) => null),
  ]);
  if (!context.mounted) return;

  double? numOf(String k) {
    final v = (saved?[k] as num?)?.toDouble();
    return v != null && v > 0 ? v : null;
  }

  final activeMetrics = telemetry?.metrics ?? const <String, TelemetryMetric>{};
  final hasTelemetry = activeMetrics.isNotEmpty;
  // Nếu Zone có telemetry: chỉ hiện đúng các cảm biến đang có dữ liệu (tắt cảm biến nào thì ẩn ngay cảm biến đó).
  // Nếu Zone chưa có gói tin nào: hiện 2 thông số cơ bản (Nhiệt độ & Độ ẩm đất) để Owner cài trước.
  final showTemp = !hasTelemetry || activeMetrics.containsKey('temperature');
  final showSoil = !hasTelemetry || activeMetrics.containsKey('soilmoisture');
  final showHumidity = activeMetrics.containsKey('airhumidity');
  final showLux = activeMetrics.containsKey('lightintensity');
  final phMetric = activeMetrics['ph'];
  final ecMetric = activeMetrics['ec'];

  final hasSaved = saved != null;
  final initialMaxTemp = (numOf('maxTemperature') ?? 32.0).clamp(15.0, 40.0);
  var initialMinSoil = (numOf('minSoilMoisture') ?? 60.0).clamp(0.0, 100.0);
  final initialMaxSoil = (numOf('maxSoilMoisture') ?? 80.0).clamp(0.0, 100.0);
  if (initialMinSoil > initialMaxSoil) initialMinSoil = initialMaxSoil;
  final initialHumidity = (numOf('targetHumidity') ?? 75.0).clamp(30.0, 95.0);
  final initialLux = (numOf('targetLux') ?? 25000.0).clamp(2000.0, 65000.0);

  double maxTemp = initialMaxTemp;
  double minSoil = initialMinSoil;
  double maxSoil = initialMaxSoil;
  double targetHumidity = initialHumidity;
  double targetLux = initialLux;
  bool submitting = false;

  String fmtLux(double v) {
    final n = v.round().toString();
    final buf = StringBuffer();
    for (var i = 0; i < n.length; i++) {
      if (i > 0 && (n.length - i) % 3 == 0) buf.write('.');
      buf.write(n[i]);
    }
    return '$buf lux';
  }

  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.white,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    builder: (ctx) {
      return StatefulBuilder(
        builder: (modalCtx, setModalState) {
          final maxHeight = MediaQuery.of(modalCtx).size.height * 0.88;
          final hasChanges =
              maxTemp.round() != initialMaxTemp.round() ||
              minSoil.round() != initialMinSoil.round() ||
              maxSoil.round() != initialMaxSoil.round() ||
              targetHumidity.round() != initialHumidity.round() ||
              targetLux.round() != initialLux.round();
          final targetSoil = ((minSoil + maxSoil) / 2).round();
          final liveTemp =
              activeMetrics['temperature']?.value ??
              (zone.isFresh('Temperature') ? zone.currentTemp : null);
          final liveSoil =
              activeMetrics['soilmoisture']?.value ??
              (zone.isFresh('SoilMoisture') ? zone.currentSoilMoisture : null);
          final liveHum =
              activeMetrics['airhumidity']?.value ??
              (zone.isFresh('AirHumidity') ? zone.currentHumidity : null);
          final liveLux =
              activeMetrics['lightintensity']?.value ??
              (zone.isFresh('LightIntensity') ? zone.currentLux : null);
          final hasEditableParams =
              showTemp || showSoil || showHumidity || showLux;

          SliderThemeData smoothSliderTheme(Color active, Color inactive) {
            return SliderTheme.of(modalCtx).copyWith(
              trackHeight: 5.5,
              activeTrackColor: active,
              inactiveTrackColor: inactive,
              thumbColor: active,
              activeTickMarkColor: Colors.transparent,
              inactiveTickMarkColor: Colors.transparent,
              thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 9.5),
              rangeThumbShape: const RoundRangeSliderThumbShape(
                enabledThumbRadius: 9.5,
              ),
              overlayShape: const RoundSliderOverlayShape(overlayRadius: 17),
            );
          }

          Widget stepBtn({
            required IconData icon,
            required String tooltip,
            required Color color,
            required VoidCallback? onTap,
          }) {
            return SizedBox(
              width: 44,
              height: 44,
              child: Material(
                color: onTap == null
                    ? const Color(0xFFF1F5F9)
                    : color.withValues(alpha: 0.1),
                borderRadius: BorderRadius.circular(10),
                child: InkWell(
                  borderRadius: BorderRadius.circular(10),
                  onTap: onTap == null
                      ? null
                      : () {
                          HapticFeedback.selectionClick();
                          onTap();
                        },
                  child: Tooltip(
                    message: tooltip,
                    child: Icon(
                      icon,
                      size: 18,
                      color: onTap == null ? const Color(0xFF94A3B8) : color,
                    ),
                  ),
                ),
              ),
            );
          }

          Widget liveBadge({
            required String reading,
            required String statusLabel,
            required Color statusColor,
          }) {
            return Padding(
              padding: const EdgeInsets.only(top: 3),
              child: Row(
                children: [
                  Container(
                    width: 6,
                    height: 6,
                    decoration: BoxDecoration(
                      color: statusColor,
                      shape: BoxShape.circle,
                    ),
                  ),
                  const SizedBox(width: 5),
                  Flexible(
                    child: Text(
                      '$reading · $statusLabel',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                        color: statusColor,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
                ],
              ),
            );
          }

          Widget valuePill(
            String text, {
            Key? pillKey,
            required Color fg,
            required Color bg,
            required Color border,
          }) {
            return Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(
                color: bg,
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: border),
              ),
              child: Text(
                text,
                key: pillKey,
                style: TextStyle(
                  fontWeight: FontWeight.w800,
                  fontSize: 12.5,
                  color: fg,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            );
          }

          Widget paramCard({required Widget child}) {
            return Container(
              margin: const EdgeInsets.only(bottom: 10),
              padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
              decoration: BoxDecoration(
                color: const Color(0xFFF8FAFC),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: const Color(0xFFE2E8F0)),
              ),
              child: child,
            );
          }

          return ConstrainedBox(
            constraints: BoxConstraints(maxHeight: maxHeight),
            child: SafeArea(
              top: false,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  // ─── Header ghim cố định ───
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 10, 12, 10),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          width: 38,
                          height: 4,
                          decoration: BoxDecoration(
                            color: const Color(0xFFCBD5E1),
                            borderRadius: BorderRadius.circular(2),
                          ),
                        ),
                        const SizedBox(height: 12),
                        Row(
                          children: [
                            Container(
                              width: 40,
                              height: 40,
                              decoration: BoxDecoration(
                                color: const Color(0xFFECFDF5),
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(
                                  color: const Color(0xFFA7F3D0),
                                ),
                              ),
                              child: const Icon(
                                Icons.tune_rounded,
                                color: Color(0xFF0B5E56),
                                size: 20,
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  const Text(
                                    'Cài Đặt Ngưỡng Môi Trường',
                                    style: TextStyle(
                                      fontSize: 15.5,
                                      fontWeight: FontWeight.w800,
                                      color: Color(0xFF0F172A),
                                      letterSpacing: -0.2,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    hasTelemetry
                                        ? '${zone.name} · ${activeMetrics.length} cảm biến hoạt động'
                                        : '${zone.name} · Ngưỡng vụ & cảnh báo',
                                    style: const TextStyle(
                                      fontSize: 12,
                                      color: Color(0xFF475569),
                                    ),
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ],
                              ),
                            ),
                            if (hasChanges && !submitting)
                              TextButton(
                                onPressed: () {
                                  HapticFeedback.lightImpact();
                                  setModalState(() {
                                    maxTemp = initialMaxTemp;
                                    minSoil = initialMinSoil;
                                    maxSoil = initialMaxSoil;
                                    targetHumidity = initialHumidity;
                                    targetLux = initialLux;
                                  });
                                },
                                style: TextButton.styleFrom(
                                  foregroundColor: const Color(0xFF0B5E56),
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                  ),
                                  minimumSize: const Size(44, 40),
                                ),
                                child: const Text(
                                  'Đặt lại',
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                            IconButton(
                              tooltip: 'Đóng',
                              onPressed: submitting
                                  ? null
                                  : () => Navigator.pop(ctx),
                              icon: const Icon(
                                Icons.close_rounded,
                                size: 20,
                                color: Color(0xFF475569),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  const Divider(height: 1, color: Color(0xFFE2E8F0)),

                  // ─── Nội dung cuộn ───
                  Flexible(
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          // Ghi chú phạm vi áp dụng (gọn 1 dòng, không lặp lại ở từng thẻ)
                          Container(
                            width: double.infinity,
                            margin: const EdgeInsets.only(bottom: 12),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 9,
                            ),
                            decoration: BoxDecoration(
                              color: loadError != null
                                  ? const Color(0xFFFEF2F2)
                                  : !hasSaved
                                  ? const Color(0xFFFFFBEB)
                                  : const Color(0xFFF0FDF4),
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(
                                color: loadError != null
                                    ? const Color(0xFFFECACA)
                                    : !hasSaved
                                    ? const Color(0xFFFDE68A)
                                    : const Color(0xFFBBF7D0),
                              ),
                            ),
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Icon(
                                  loadError != null
                                      ? Icons.error_outline_rounded
                                      : Icons.info_outline_rounded,
                                  size: 16,
                                  color: loadError != null
                                      ? const Color(0xFFB91C1C)
                                      : !hasSaved
                                      ? const Color(0xFFB45309)
                                      : const Color(0xFF047857),
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    loadError != null
                                        ? 'Không tải được cấu hình đã lưu: $loadError'
                                        : !hasSaved
                                        ? 'Zone chưa có cấu hình ngưỡng đã lưu: giá trị bên dưới là gợi ý, bấm "Lưu Ngưỡng" để áp dụng.'
                                        : 'Áp dụng cho vụ đang canh tác & luật cảnh báo của Zone (giữ nguyên Hồ sơ sinh trưởng gốc).',
                                    key: const Key('threshold_note'),
                                    style: TextStyle(
                                      fontSize: 12,
                                      height: 1.35,
                                      color: loadError != null
                                          ? const Color(0xFF991B1B)
                                          : !hasSaved
                                          ? const Color(0xFF92400E)
                                          : const Color(0xFF14532D),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),

                          // ─── 1. Nhiệt độ tối đa ───
                          if (showTemp)
                            paramCard(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Container(
                                        padding: const EdgeInsets.all(7),
                                        decoration: BoxDecoration(
                                          color: const Color(0xFFFFF7ED),
                                          borderRadius: BorderRadius.circular(
                                            10,
                                          ),
                                        ),
                                        child: const Icon(
                                          Icons.thermostat_rounded,
                                          color: Color(0xFFC2410C),
                                          size: 18,
                                        ),
                                      ),
                                      const SizedBox(width: 10),
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            const Text(
                                              'Nhiệt độ tối đa',
                                              style: TextStyle(
                                                fontWeight: FontWeight.w700,
                                                fontSize: 13.5,
                                                color: Color(0xFF0F172A),
                                              ),
                                            ),
                                            if (liveTemp != null)
                                              liveBadge(
                                                reading:
                                                    'Đang đo ${liveTemp.toStringAsFixed(1)}°C',
                                                statusLabel: liveTemp > maxTemp
                                                    ? 'Vượt ngưỡng'
                                                    : 'Đạt ngưỡng',
                                                statusColor: liveTemp > maxTemp
                                                    ? const Color(0xFFC2410C)
                                                    : const Color(0xFF047857),
                                              ),
                                          ],
                                        ),
                                      ),
                                      const SizedBox(width: 8),
                                      valuePill(
                                        '≤ ${maxTemp.round()}°C',
                                        pillKey: const Key(
                                          'threshold_max_temp',
                                        ),
                                        fg: const Color(0xFFC2410C),
                                        bg: const Color(0xFFFFF7ED),
                                        border: const Color(0xFFFDBA74),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 8),
                                  Row(
                                    children: [
                                      stepBtn(
                                        icon: Icons.remove_rounded,
                                        tooltip: 'Giảm 1°C',
                                        color: const Color(0xFFC2410C),
                                        onTap: (!submitting && maxTemp > 15)
                                            ? () => setModalState(
                                                () => maxTemp = (maxTemp - 1)
                                                    .clamp(15, 40),
                                              )
                                            : null,
                                      ),
                                      Expanded(
                                        child: SliderTheme(
                                          data: smoothSliderTheme(
                                            const Color(0xFFEA580C),
                                            const Color(0xFFFED7AA),
                                          ),
                                          child: Slider(
                                            value: maxTemp
                                                .clamp(15, 40)
                                                .toDouble(),
                                            min: 15,
                                            max: 40,
                                            divisions: 25,
                                            label: '${maxTemp.round()}°C',
                                            onChanged: submitting
                                                ? null
                                                : (v) => setModalState(
                                                    () => maxTemp = v,
                                                  ),
                                          ),
                                        ),
                                      ),
                                      stepBtn(
                                        icon: Icons.add_rounded,
                                        tooltip: 'Tăng 1°C',
                                        color: const Color(0xFFC2410C),
                                        onTap: (!submitting && maxTemp < 40)
                                            ? () => setModalState(
                                                () => maxTemp = (maxTemp + 1)
                                                    .clamp(15, 40),
                                              )
                                            : null,
                                      ),
                                    ],
                                  ),
                                  const Padding(
                                    padding: EdgeInsets.symmetric(
                                      horizontal: 40,
                                    ),
                                    child: Row(
                                      mainAxisAlignment:
                                          MainAxisAlignment.spaceBetween,
                                      children: [
                                        Text(
                                          '15°C',
                                          style: TextStyle(
                                            fontSize: 11,
                                            color: Color(0xFF64748B),
                                          ),
                                        ),
                                        Text(
                                          '40°C',
                                          style: TextStyle(
                                            fontSize: 11,
                                            color: Color(0xFF64748B),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            ),

                          // ─── 2. Dải độ ẩm đất ───
                          if (showSoil)
                            paramCard(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Container(
                                        padding: const EdgeInsets.all(7),
                                        decoration: BoxDecoration(
                                          color: const Color(0xFFF0F9FF),
                                          borderRadius: BorderRadius.circular(
                                            10,
                                          ),
                                        ),
                                        child: const Icon(
                                          Icons.water_drop_rounded,
                                          color: Color(0xFF0369A1),
                                          size: 18,
                                        ),
                                      ),
                                      const SizedBox(width: 10),
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            const Text(
                                              'Dải độ ẩm đất',
                                              style: TextStyle(
                                                fontWeight: FontWeight.w700,
                                                fontSize: 13.5,
                                                color: Color(0xFF0F172A),
                                              ),
                                            ),
                                            if (liveSoil != null)
                                              liveBadge(
                                                reading:
                                                    'Đang đo ${liveSoil.toStringAsFixed(0)}%',
                                                statusLabel: liveSoil < minSoil
                                                    ? 'Dưới ngưỡng'
                                                    : liveSoil > maxSoil
                                                    ? 'Vượt ngưỡng'
                                                    : 'Đạt ngưỡng',
                                                statusColor:
                                                    (liveSoil < minSoil ||
                                                        liveSoil > maxSoil)
                                                    ? const Color(0xFFC2410C)
                                                    : const Color(0xFF047857),
                                              ),
                                          ],
                                        ),
                                      ),
                                      const SizedBox(width: 8),
                                      valuePill(
                                        '${minSoil.round()}% – ${maxSoil.round()}%',
                                        fg: const Color(0xFF0369A1),
                                        bg: const Color(0xFFF0F9FF),
                                        border: const Color(0xFF7DD3FC),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 6),
                                  SliderTheme(
                                    data: smoothSliderTheme(
                                      const Color(0xFF0284C7),
                                      const Color(0xFFBAE6FD),
                                    ),
                                    child: RangeSlider(
                                      values: RangeValues(minSoil, maxSoil),
                                      min: 0,
                                      max: 100,
                                      divisions: 100,
                                      labels: RangeLabels(
                                        '${minSoil.round()}%',
                                        '${maxSoil.round()}%',
                                      ),
                                      onChanged: submitting
                                          ? null
                                          : (values) {
                                              setModalState(() {
                                                minSoil = values.start;
                                                maxSoil = values.end;
                                              });
                                            },
                                    ),
                                  ),
                                  Row(
                                    mainAxisAlignment:
                                        MainAxisAlignment.spaceBetween,
                                    children: [
                                      const Text(
                                        '0%',
                                        style: TextStyle(
                                          fontSize: 11,
                                          color: Color(0xFF64748B),
                                        ),
                                      ),
                                      Text(
                                        'Mục tiêu: $targetSoil%',
                                        style: const TextStyle(
                                          fontSize: 11.5,
                                          fontWeight: FontWeight.w700,
                                          color: Color(0xFF0369A1),
                                        ),
                                      ),
                                      const Text(
                                        '100%',
                                        style: TextStyle(
                                          fontSize: 11,
                                          color: Color(0xFF64748B),
                                        ),
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                            ),

                          // ─── 3. Độ ẩm không khí ───
                          if (showHumidity)
                            paramCard(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Container(
                                        padding: const EdgeInsets.all(7),
                                        decoration: BoxDecoration(
                                          color: const Color(0xFFECFDF5),
                                          borderRadius: BorderRadius.circular(
                                            10,
                                          ),
                                        ),
                                        child: const Icon(
                                          Icons.cloud_outlined,
                                          color: Color(0xFF047857),
                                          size: 18,
                                        ),
                                      ),
                                      const SizedBox(width: 10),
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            const Text(
                                              'Độ ẩm không khí',
                                              style: TextStyle(
                                                fontWeight: FontWeight.w700,
                                                fontSize: 13.5,
                                                color: Color(0xFF0F172A),
                                              ),
                                            ),
                                            if (liveHum != null)
                                              liveBadge(
                                                reading:
                                                    'Đang đo ${liveHum.toStringAsFixed(0)}%',
                                                statusLabel:
                                                    (liveHum - targetHumidity)
                                                            .abs() <=
                                                        15
                                                    ? 'Ổn định'
                                                    : 'Lệch mục tiêu',
                                                statusColor:
                                                    (liveHum - targetHumidity)
                                                            .abs() <=
                                                        15
                                                    ? const Color(0xFF047857)
                                                    : const Color(0xFFB45309),
                                              ),
                                          ],
                                        ),
                                      ),
                                      const SizedBox(width: 8),
                                      valuePill(
                                        '${targetHumidity.round()}%',
                                        fg: const Color(0xFF047857),
                                        bg: const Color(0xFFECFDF5),
                                        border: const Color(0xFF6EE7B7),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 8),
                                  Row(
                                    children: [
                                      stepBtn(
                                        icon: Icons.remove_rounded,
                                        tooltip: 'Giảm 1%',
                                        color: const Color(0xFF047857),
                                        onTap:
                                            (!submitting && targetHumidity > 30)
                                            ? () => setModalState(
                                                () => targetHumidity =
                                                    (targetHumidity - 1).clamp(
                                                      30,
                                                      95,
                                                    ),
                                              )
                                            : null,
                                      ),
                                      Expanded(
                                        child: SliderTheme(
                                          data: smoothSliderTheme(
                                            const Color(0xFF047857),
                                            const Color(0xFFA7F3D0),
                                          ),
                                          child: Slider(
                                            value: targetHumidity
                                                .clamp(30, 95)
                                                .toDouble(),
                                            min: 30,
                                            max: 95,
                                            divisions: 65,
                                            label: '${targetHumidity.round()}%',
                                            onChanged: submitting
                                                ? null
                                                : (v) => setModalState(
                                                    () => targetHumidity = v,
                                                  ),
                                          ),
                                        ),
                                      ),
                                      stepBtn(
                                        icon: Icons.add_rounded,
                                        tooltip: 'Tăng 1%',
                                        color: const Color(0xFF047857),
                                        onTap:
                                            (!submitting && targetHumidity < 95)
                                            ? () => setModalState(
                                                () => targetHumidity =
                                                    (targetHumidity + 1).clamp(
                                                      30,
                                                      95,
                                                    ),
                                              )
                                            : null,
                                      ),
                                    ],
                                  ),
                                  const Padding(
                                    padding: EdgeInsets.symmetric(
                                      horizontal: 40,
                                    ),
                                    child: Row(
                                      mainAxisAlignment:
                                          MainAxisAlignment.spaceBetween,
                                      children: [
                                        Text(
                                          '30%',
                                          style: TextStyle(
                                            fontSize: 11,
                                            color: Color(0xFF64748B),
                                          ),
                                        ),
                                        Text(
                                          '95%',
                                          style: TextStyle(
                                            fontSize: 11,
                                            color: Color(0xFF64748B),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            ),

                          // ─── 4. Ánh sáng mục tiêu ───
                          if (showLux)
                            paramCard(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Container(
                                        padding: const EdgeInsets.all(7),
                                        decoration: BoxDecoration(
                                          color: const Color(0xFFFEFCE8),
                                          borderRadius: BorderRadius.circular(
                                            10,
                                          ),
                                        ),
                                        child: const Icon(
                                          Icons.wb_sunny_rounded,
                                          color: Color(0xFFA16207),
                                          size: 18,
                                        ),
                                      ),
                                      const SizedBox(width: 10),
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            const Text(
                                              'Ánh sáng mục tiêu',
                                              style: TextStyle(
                                                fontWeight: FontWeight.w700,
                                                fontSize: 13.5,
                                                color: Color(0xFF0F172A),
                                              ),
                                            ),
                                            if (liveLux != null)
                                              liveBadge(
                                                reading:
                                                    'Đang đo ${fmtLux(liveLux)}',
                                                statusLabel:
                                                    liveLux <
                                                        (targetLux - 5000)
                                                            .clamp(2000, 65000)
                                                    ? 'Thiếu sáng'
                                                    : 'Đạt ngưỡng',
                                                statusColor:
                                                    liveLux <
                                                        (targetLux - 5000)
                                                            .clamp(2000, 65000)
                                                    ? const Color(0xFFB45309)
                                                    : const Color(0xFF047857),
                                              ),
                                          ],
                                        ),
                                      ),
                                      const SizedBox(width: 8),
                                      valuePill(
                                        fmtLux(targetLux),
                                        fg: const Color(0xFFA16207),
                                        bg: const Color(0xFFFEFCE8),
                                        border: const Color(0xFFFDE047),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 8),
                                  Row(
                                    children: [
                                      stepBtn(
                                        icon: Icons.remove_rounded,
                                        tooltip: 'Giảm 1.000 lux',
                                        color: const Color(0xFFA16207),
                                        onTap:
                                            (!submitting && targetLux > 2000)
                                            ? () => setModalState(
                                                () => targetLux =
                                                    (targetLux - 1000).clamp(
                                                      2000,
                                                      65000,
                                                    ),
                                              )
                                            : null,
                                      ),
                                      Expanded(
                                        child: SliderTheme(
                                          data: smoothSliderTheme(
                                            const Color(0xFFCA8A04),
                                            const Color(0xFFFEF08A),
                                          ),
                                          child: Slider(
                                            value: targetLux
                                                .clamp(2000, 65000)
                                                .toDouble(),
                                            min: 2000,
                                            max: 65000,
                                            divisions: 63,
                                            label: fmtLux(targetLux),
                                            onChanged: submitting
                                                ? null
                                                : (v) => setModalState(
                                                    () => targetLux = v,
                                                  ),
                                          ),
                                        ),
                                      ),
                                      stepBtn(
                                        icon: Icons.add_rounded,
                                        tooltip: 'Tăng 1.000 lux',
                                        color: const Color(0xFFA16207),
                                        onTap:
                                            (!submitting && targetLux < 65000)
                                            ? () => setModalState(
                                                () => targetLux =
                                                    (targetLux + 1000).clamp(
                                                      2000,
                                                      65000,
                                                    ),
                                              )
                                            : null,
                                      ),
                                    ],
                                  ),
                                  const Padding(
                                    padding: EdgeInsets.symmetric(
                                      horizontal: 40,
                                    ),
                                    child: Row(
                                      mainAxisAlignment:
                                          MainAxisAlignment.spaceBetween,
                                      children: [
                                        Text(
                                          '2.000 lux',
                                          style: TextStyle(
                                            fontSize: 11,
                                            color: Color(0xFF64748B),
                                          ),
                                        ),
                                        Text(
                                          '65.000 lux',
                                          style: TextStyle(
                                            fontSize: 11,
                                            color: Color(0xFF64748B),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            ),

                          // ─── 5. pH / EC (chỉ hiện khi cảm biến pH hoặc EC đang có dữ liệu) ───
                          if (phMetric != null || ecMetric != null)
                            Container(
                              margin: const EdgeInsets.only(bottom: 4),
                              padding: const EdgeInsets.all(12),
                              decoration: BoxDecoration(
                                color: const Color(0xFFF8FAFC),
                                borderRadius: BorderRadius.circular(16),
                                border: Border.all(
                                  color: const Color(0xFFE2E8F0),
                                ),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      if (phMetric != null)
                                        Expanded(
                                          child: Container(
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 10,
                                              vertical: 8,
                                            ),
                                            decoration: BoxDecoration(
                                              color: const Color(0xFFF5F3FF),
                                              borderRadius:
                                                  BorderRadius.circular(12),
                                              border: Border.all(
                                                color: const Color(0xFFDDD6FE),
                                              ),
                                            ),
                                            child: Row(
                                              children: [
                                                const Icon(
                                                  Icons.science_outlined,
                                                  size: 16,
                                                  color: Color(0xFF6D28D9),
                                                ),
                                                const SizedBox(width: 6),
                                                Expanded(
                                                  child: Column(
                                                    crossAxisAlignment:
                                                        CrossAxisAlignment
                                                            .start,
                                                    children: [
                                                      const Text(
                                                        'Độ pH đất',
                                                        style: TextStyle(
                                                          fontSize: 11,
                                                          color: Color(
                                                            0xFF475569,
                                                          ),
                                                        ),
                                                      ),
                                                      Text(
                                                        phMetric.value
                                                            .toStringAsFixed(2),
                                                        style: const TextStyle(
                                                          fontSize: 13.5,
                                                          fontWeight:
                                                              FontWeight.w800,
                                                          color: Color(
                                                            0xFF6D28D9,
                                                          ),
                                                          fontFeatures: [
                                                            FontFeature.tabularFigures(),
                                                          ],
                                                        ),
                                                      ),
                                                    ],
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ),
                                        ),
                                      if (phMetric != null && ecMetric != null)
                                        const SizedBox(width: 8),
                                      if (ecMetric != null)
                                        Expanded(
                                          child: Container(
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 10,
                                              vertical: 8,
                                            ),
                                            decoration: BoxDecoration(
                                              color: const Color(0xFFECFEFF),
                                              borderRadius:
                                                  BorderRadius.circular(12),
                                              border: Border.all(
                                                color: const Color(0xFFA5F3FC),
                                              ),
                                            ),
                                            child: Row(
                                              children: [
                                                const Icon(
                                                  Icons.bolt_rounded,
                                                  size: 16,
                                                  color: Color(0xFF0E7490),
                                                ),
                                                const SizedBox(width: 6),
                                                Expanded(
                                                  child: Column(
                                                    crossAxisAlignment:
                                                        CrossAxisAlignment
                                                            .start,
                                                    children: [
                                                      const Text(
                                                        'Dinh dưỡng EC',
                                                        style: TextStyle(
                                                          fontSize: 11,
                                                          color: Color(
                                                            0xFF475569,
                                                          ),
                                                        ),
                                                      ),
                                                      Text(
                                                        '${ecMetric.value.toStringAsFixed(2)} mS/cm',
                                                        style: const TextStyle(
                                                          fontSize: 13,
                                                          fontWeight:
                                                              FontWeight.w800,
                                                          color: Color(
                                                            0xFF0E7490,
                                                          ),
                                                          fontFeatures: [
                                                            FontFeature.tabularFigures(),
                                                          ],
                                                        ),
                                                      ),
                                                    ],
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ),
                                        ),
                                    ],
                                  ),
                                  const SizedBox(height: 8),
                                  Row(
                                    children: [
                                      const Expanded(
                                        child: Text(
                                          'Ngưỡng pH / EC cài trong Cảnh báo & quy tắc.',
                                          style: TextStyle(
                                            fontSize: 11.5,
                                            color: Color(0xFF475569),
                                          ),
                                        ),
                                      ),
                                      TextButton(
                                        onPressed: submitting
                                            ? null
                                            : () {
                                                Navigator.pop(ctx);
                                                Navigator.push(
                                                  context,
                                                  MaterialPageRoute(
                                                    builder: (_) =>
                                                        ZoneAlertCenterScreen(
                                                          zone: zone,
                                                        ),
                                                  ),
                                                );
                                              },
                                        style: TextButton.styleFrom(
                                          foregroundColor: const Color(
                                            0xFF0B5E56,
                                          ),
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 8,
                                            vertical: 4,
                                          ),
                                          minimumSize: const Size(0, 34),
                                        ),
                                        child: const Text(
                                          'Chỉnh quy tắc →',
                                          style: TextStyle(
                                            fontSize: 12,
                                            fontWeight: FontWeight.w700,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),

                  // ─── Thanh hành động ghim cố định ở đáy ───
                  Container(
                    padding: EdgeInsets.fromLTRB(
                      16,
                      12,
                      16,
                      MediaQuery.of(modalCtx).viewInsets.bottom + 14,
                    ),
                    decoration: const BoxDecoration(
                      color: Colors.white,
                      border: Border(
                        top: BorderSide(color: Color(0xFFE2E8F0)),
                      ),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: submitting
                                ? null
                                : () {
                                    Navigator.pop(ctx);
                                    Navigator.push(
                                      context,
                                      MaterialPageRoute(
                                        builder: (_) =>
                                            const SchedulesAutomationScreen(),
                                      ),
                                    );
                                  },
                            style: OutlinedButton.styleFrom(
                              minimumSize: const Size(0, 48),
                              side: const BorderSide(
                                color: Color(0xFF0369A1),
                                width: 1.2,
                              ),
                              foregroundColor: const Color(0xFF0369A1),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(12),
                              ),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 12,
                              ),
                            ),
                            icon: const Icon(Icons.flash_on_rounded, size: 17),
                            label: const Text(
                              'Luật tự động',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ),
                        if (hasEditableParams) ...[
                          const SizedBox(width: 10),
                          Expanded(
                            flex: 2,
                            child: ElevatedButton.icon(
                              style: ElevatedButton.styleFrom(
                                minimumSize: const Size(0, 48),
                                backgroundColor: const Color(0xFF047857),
                                foregroundColor: Colors.white,
                                disabledBackgroundColor: const Color(
                                  0xFF94A3B8,
                                ),
                                disabledForegroundColor: Colors.white,
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 14,
                                  vertical: 12,
                                ),
                                elevation: 0,
                              ),
                              onPressed: submitting
                                  ? null
                                  : () async {
                                      HapticFeedback.mediumImpact();
                                      setModalState(() => submitting = true);
                                      final messenger = ScaffoldMessenger.of(
                                        context,
                                      );
                                      final error = await provider
                                          .updateZoneThresholds(
                                            zoneId: zone.zoneId,
                                            maxTemp: maxTemp,
                                            minSoil: minSoil,
                                            maxSoil: maxSoil,
                                            targetHumidity: showHumidity
                                                ? targetHumidity
                                                : null,
                                            targetLux: showLux
                                                ? targetLux
                                                : null,
                                          );
                                      if (error != null) {
                                        if (ctx.mounted) {
                                          setModalState(
                                            () => submitting = false,
                                          );
                                        }
                                        messenger.showSnackBar(
                                          SnackBar(
                                            content: Text(error),
                                            backgroundColor: const Color(
                                              0xFFDC2626,
                                            ),
                                            behavior: SnackBarBehavior.floating,
                                          ),
                                        );
                                        return;
                                      }
                                      thresholdsSavedSignal.value++;
                                      if (ctx.mounted) Navigator.pop(ctx);
                                      final savedParts = <String>[
                                        if (showTemp)
                                          'nhiệt độ ≤ ${maxTemp.round()}°C',
                                        if (showSoil)
                                          'ẩm đất ${minSoil.round()}–${maxSoil.round()}%',
                                        if (showHumidity)
                                          'ẩm KK ${targetHumidity.round()}%',
                                        if (showLux)
                                          'ánh sáng ${fmtLux(targetLux)}',
                                      ];
                                      messenger.showSnackBar(
                                        SnackBar(
                                          content: Text(
                                            'Đã lưu ngưỡng cho ${zone.name}: ${savedParts.join(', ')}.',
                                          ),
                                          backgroundColor: const Color(
                                            0xFF047857,
                                          ),
                                          behavior: SnackBarBehavior.floating,
                                          shape: RoundedRectangleBorder(
                                            borderRadius: BorderRadius.circular(
                                              10,
                                            ),
                                          ),
                                        ),
                                      );
                                    },
                              icon: submitting
                                  ? const SizedBox(
                                      width: 16,
                                      height: 16,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                        color: Colors.white,
                                      ),
                                    )
                                  : const Icon(Icons.check_rounded, size: 19),
                              label: Text(
                                submitting ? 'Đang lưu...' : 'Lưu Ngưỡng',
                                style: const TextStyle(
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      );
    },
  );
}
