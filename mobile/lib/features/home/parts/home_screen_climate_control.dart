part of '../home_screen.dart';

extension _HomeScreenClimateControl on HomeScreen {
  List<Widget> _climateSection(
    BuildContext context,
    FarmProvider farmProvider,
    ZoneModel zone,
  ) {
    final sensorCards = <Widget>[
      if (zone.isFresh('SoilMoisture'))
        _buildSensorCard(
          context: context,
          zoneId: zone.zoneId,
          parameterCode: 'SoilMoisture',
          title: 'Độ ẩm đất (Soil)',
          value: '${zone.currentSoilMoisture}%',
          target: thresholdCaption(zone, 'SoilMoisture', '%'),
          icon: Icons.water_drop,
          iconColor: const Color(0xFF0284C7),
          bgColor: const Color(0xFFF0F9FF),
          isWarning: outOfRange(
            zone,
            'SoilMoisture',
            zone.currentSoilMoisture.toDouble(),
          ),
          unit: '%',
        ),
      if (zone.isFresh('Temperature'))
        _buildSensorCard(
          context: context,
          zoneId: zone.zoneId,
          parameterCode: 'Temperature',
          title: 'Nhiệt độ không khí',
          value: '${zone.currentTemp}°C',
          target: thresholdCaption(zone, 'Temperature', '°C'),
          icon: Icons.thermostat,
          iconColor: const Color(0xFFEA580C),
          bgColor: const Color(0xFFFFF7ED),
          isWarning: outOfRange(
            zone,
            'Temperature',
            zone.currentTemp.toDouble(),
          ),
          unit: '°C',
        ),
      if (zone.isFresh('AirHumidity'))
        _buildSensorCard(
          context: context,
          zoneId: zone.zoneId,
          parameterCode: 'AirHumidity',
          title: 'Độ ẩm không khí',
          value: '${zone.currentHumidity}%',
          target: thresholdCaption(zone, 'AirHumidity', '%'),
          icon: Icons.cloud,
          iconColor: const Color(0xFF047857),
          bgColor: const Color(0xFFF0FDF4),
          isWarning: outOfRange(
            zone,
            'AirHumidity',
            zone.currentHumidity.toDouble(),
          ),
          unit: '%',
        ),
      if (zone.isFresh('LightIntensity'))
        _buildSensorCard(
          context: context,
          zoneId: zone.zoneId,
          parameterCode: 'LightIntensity',
          title: 'Ánh sáng (Lux)',
          value: '${zone.currentLux.toInt()} lx',
          target: thresholdCaption(zone, 'LightIntensity', 'lx'),
          icon: Icons.wb_sunny,
          iconColor: const Color(0xFFCA8A04),
          bgColor: const Color(0xFFFEFCE8),
          isWarning: outOfRange(
            zone,
            'LightIntensity',
            zone.currentLux.toDouble(),
          ),
          unit: 'lx',
        ),
    ];

    return [
      // Outdoor Local Weather Card
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: _buildOutdoorWeatherCard(farmProvider),
      ),

      const SizedBox(height: 16),

      // Telemetry Grid Section
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: Row(
          children: [
            const Expanded(
              child: Text(
                'VI KHÍ HẬU THỜI GIAN THỰC',
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.bold,
                  color: Color(0xFF64748B),
                  letterSpacing: 0.5,
                ),
                overflow: TextOverflow.ellipsis,
              ),
            ),
            const SizedBox(width: 6),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2.5),
              decoration: BoxDecoration(
                color: zone.telemetryIsFresh
                    ? const Color(0xFFECFDF5)
                    : const Color(0xFFF1F5F9),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(
                  color: zone.telemetryIsFresh
                      ? const Color(0xFFA7F3D0)
                      : const Color(0xFFCBD5E1),
                  width: 0.8,
                ),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 6,
                    height: 6,
                    decoration: BoxDecoration(
                      color: zone.telemetryIsFresh
                          ? const Color(0xFF10B981)
                          : const Color(0xFF94A3B8),
                      shape: BoxShape.circle,
                    ),
                  ),
                  const SizedBox(width: 4),
                  Text(
                    zone.telemetryIsFresh ? 'Số đo mới' : 'Chờ gói tin',
                    style: TextStyle(
                      fontSize: 11,
                      color: zone.telemetryIsFresh
                          ? const Color(0xFF047857)
                          : const Color(0xFF64748B),
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),

      const SizedBox(height: 10),

      // Temperature Safe Range Visual Card (chỉ hiển thị khi có dữ liệu nhiệt độ)
      if (zone.isFresh('Temperature')) ...[
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: _buildTemperatureRangeCard(context, zone),
        ),
        const SizedBox(height: 12),
      ],

      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: sensorCards.isEmpty
            ? Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 16,
                ),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: const Color(0xFFE2E8F0)),
                ),
                child: const Row(
                  children: [
                    Icon(
                      Icons.sensors_off_outlined,
                      size: 20,
                      color: Color(0xFF94A3B8),
                    ),
                    SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        'Chưa có dữ liệu cảm biến truyền về cho Khu đất này.',
                        style: TextStyle(
                          fontSize: 12.5,
                          color: Color(0xFF64748B),
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                  ],
                ),
              )
            : GridView.count(
                crossAxisCount: 2,
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                mainAxisSpacing: 12,
                crossAxisSpacing: 12,
                mainAxisExtent: 87 + MediaQuery.textScalerOf(context).scale(48),
                children: sensorCards,
              ),
      ),

      const SizedBox(height: 24),
    ];
  }

  /// Lịch tưới của cây trong Zone đang chọn: Thẻ hiển thị các ca tưới hôm nay của Zone đó và thao tác mở chi tiết.
  List<Widget> _quickControlSection(
    BuildContext context,
    FarmProvider farmProvider,
    ZoneModel zone,
  ) {
    return [
      if (farmProvider.currentZoneActuators.isNotEmpty &&
          farmProvider.canEmergencyStop)
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
          child: EmergencyStopButton(
            zoneId: zone.zoneId.isNotEmpty ? zone.zoneId : null,
            zoneName: zone.name,
          ),
        ),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: ZoneTodayIrrigationCard(zone: zone),
      ),
      const SizedBox(height: 16),
    ];
  }
}
