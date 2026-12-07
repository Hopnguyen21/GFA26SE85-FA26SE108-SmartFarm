part of '../home_screen.dart';

extension _HomeScreenThresholds on HomeScreen {
  // ─── Modal Cài Đặt Ngưỡng Môi Trường của Zone ───
  Future<void> _showThresholdSettingsModal(
    BuildContext context,
    ZoneModel zone,
  ) => showZoneThresholdSettingsModal(context, zone);
}
