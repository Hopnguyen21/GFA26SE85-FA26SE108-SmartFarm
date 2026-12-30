part of '../farmer_dashboard_screen.dart';

extension _FarmerDashboardWidgets on _FarmerDashboardScreenState {
  Widget _buildHero(
    FarmProvider provider,
    List<ZoneModel> zones,
    int zoneCount,
    int todoCount,
    int overdueCount,
    int reviewCount,
    int alertCount,
  ) {
    final fullName = provider.me?['fullName']?.toString().trim() ?? '';
    final name = fullName.isNotEmpty ? fullName : 'Nông dân';
    final farmName = provider.currentFarm.name.isNotEmpty
        ? provider.currentFarm.name
        : 'Trang trại Nông nghiệp Công nghệ cao';
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [AppColors.farmCanvas, Color(0xFFCFF4E2)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        image: const DecorationImage(
          image: AssetImage('assets/images/farm-header.jpg'),
          fit: BoxFit.cover,
          alignment: Alignment.bottomCenter,
          colorFilter: ColorFilter.mode(Color(0xDAEBFAF2), BlendMode.srcOver),
        ),
        borderRadius: BorderRadius.circular(22),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF0B5E56).withValues(alpha: 0.25),
            blurRadius: 16,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _pill('NÔNG DÂN THỰC ĐỊA • SMARTFARM'),
          const SizedBox(height: 8),
          Row(
            children: [
              const Icon(
                Icons.place_outlined,
                size: 14,
                color: AppColors.primaryDark,
              ),
              const SizedBox(width: 4),
              Expanded(
                child: Text(
                  farmName,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                    color: Color(0xFF315951),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          OutlinedButton.icon(
            onPressed: provider.isLoadingApi ? null : () => _sync(provider),
            style: OutlinedButton.styleFrom(
              foregroundColor: AppColors.ink,
              side: BorderSide(color: const Color(0xFFAFDBC9)),
              backgroundColor: const Color(0xFFF3FCF7),
              minimumSize: const Size(0, 44),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
            icon: provider.isLoadingApi
                ? const SizedBox(
                    width: 14,
                    height: 14,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: AppColors.ink,
                    ),
                  )
                : const Icon(Icons.sync_rounded, size: 16),
            label: Text(
              provider.isLoadingApi ? 'Đang đồng bộ...' : 'Đồng bộ dữ liệu',
              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
            ),
          ),
          const SizedBox(height: 12),
          Text(
            'Xin chào, $name!',
            style: const TextStyle(
              fontSize: 22,
              fontWeight: FontWeight.w900,
              color: AppColors.ink,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            'Hôm nay bạn đang phụ trách $zoneCount khu đất. '
            'Có $todoCount công việc cần thực hiện '
            '(${overdueCount > 0 ? '$overdueCount việc quá hạn' : 'tất cả đúng tiến độ'}).',
            style: const TextStyle(
              fontSize: 12.5,
              height: 1.45,
              color: Color(0xFF315951),
            ),
          ),
          const SizedBox(height: 14),
          _buildWeather(provider),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: _kpi(
                  'Việc cần làm',
                  '$todoCount',
                  Icons.assignment_outlined,
                  AppColors.ink,
                  suffix: overdueCount > 0 ? '$overdueCount quá hạn' : null,
                  onTap: () => _rebuild(() => _filter = _TaskFilter.todo),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _kpi(
                  'Chờ chủ duyệt',
                  '$reviewCount',
                  Icons.schedule,
                  const Color(0xFF8C450E),
                  onTap: () => _rebuild(() => _filter = _TaskFilter.review),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: _kpi(
                  'Cảnh báo mở',
                  '$alertCount',
                  Icons.shield_outlined,
                  alertCount > 0 ? const Color(0xFF9F1239) : AppColors.ink,
                  onTap: () => _openAlertsTasks(1),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _kpi(
                  'Zone phụ trách',
                  '$zoneCount',
                  Icons.eco_outlined,
                  AppColors.ink,
                  onTap: () {
                    // Cuộn tới danh sách khu vực ngay trên trang này.
                    final ctx = _zonesKey.currentContext;
                    if (ctx != null) {
                      Scrollable.ensureVisible(
                        ctx,
                        duration: const Duration(milliseconds: 300),
                      );
                    }
                  },
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          _heroZoneList(zones),
        ],
      ),
    );
  }

  /// Khu vực được giao dạng dropdown ngay trong thẻ chào: bấm để xổ danh sách; chọn một khu vực thì thu lại và cuộn tới chi tiết bên dưới.
  Widget _heroZoneList(List<ZoneModel> zones) {
    void toList() {
      _rebuild(() => _heroZonesOpen = false);
      final ctx = _zonesKey.currentContext;
      if (ctx != null) {
        Scrollable.ensureVisible(
          ctx,
          duration: const Duration(milliseconds: 300),
        );
      }
    }

    if (zones.isEmpty) {
      return const Text(
        'Bạn chưa được giao khu vực nào. Liên hệ chủ trang trại để được phân công.',
        style: TextStyle(fontSize: 12, color: AppColors.ink),
      );
    }
    final open = _heroZonesOpen;
    return Container(
      decoration: BoxDecoration(
        color: const Color(0xFFF3FCF7),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFFAFDBC9)),
      ),
      child: Column(
        children: [
          InkWell(
            key: const ValueKey('hero-zones-toggle'),
            borderRadius: BorderRadius.circular(14),
            onTap: () => _rebuild(() => _heroZonesOpen = !_heroZonesOpen),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
              child: Row(
                children: [
                  const Icon(
                    Icons.eco_outlined,
                    size: 18,
                    color: AppColors.ink,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Khu vực được phân công (${zones.length})',
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: AppColors.ink,
                      ),
                    ),
                  ),
                  Icon(
                    open ? Icons.expand_less : Icons.expand_more,
                    color: AppColors.ink,
                  ),
                ],
              ),
            ),
          ),
          if (open)
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 260),
              child: ListView(
                shrinkWrap: true,
                padding: const EdgeInsets.fromLTRB(6, 0, 6, 8),
                children: [
                  for (final z in zones)
                    InkWell(
                      key: ValueKey('hero-zone-${z.zoneId}'),
                      onTap: toList,
                      borderRadius: BorderRadius.circular(10),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 10,
                        ),
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(
                                z.name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600,
                                  color: AppColors.ink,
                                ),
                              ),
                            ),
                            if (z.currentCrop.isNotEmpty) ...[
                              const SizedBox(width: 8),
                              Flexible(
                                child: Text(
                                  z.currentCrop,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontSize: 12,
                                    color: AppColors.ink,
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _pill(String text) => Align(
    alignment: Alignment.centerLeft,
    child: Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: const Color(0xFFAFDBC9),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: const Color(0xFFAFDBC9)),
      ),
      child: Text(
        text,
        style: const TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.bold,
          color: AppColors.ink,
          letterSpacing: 0.4,
        ),
      ),
    ),
  );

  Widget _kpi(
    String label,
    String value,
    IconData icon,
    Color valueColor, {
    String? suffix,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(16),
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: const Color(0xFFF3FCF7),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: const Color(0xFFAFDBC9)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    label.toUpperCase(),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      color: Color(0xFF315951),
                    ),
                  ),
                ),
                Icon(icon, size: 15, color: AppColors.ink),
              ],
            ),
            const SizedBox(height: 2),
            Row(
              children: [
                Text(
                  value,
                  style: TextStyle(
                    fontSize: 22,
                    fontWeight: FontWeight.w900,
                    color: valueColor,
                  ),
                ),
                if (suffix != null) ...[
                  const SizedBox(width: 6),
                  Flexible(
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 5,
                        vertical: 1.5,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0xFFBE123C),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        suffix,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.bold,
                          color: Colors.white,
                        ),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ],
        ),
      ),
    );
  }

  /// Thời tiết thật của trang trại; chưa có dữ liệu thì nói rõ, không dựng số giả.
  Widget _buildWeather(FarmProvider provider) {
    final w = provider.farmWeather;
    final has = w != null && w['temperature'] != null;
    String num0(String key, {String unit = '', int digits = 0}) {
      final v = w?[key];
      return v is num ? '${v.toStringAsFixed(digits)}$unit' : '--';
    }

    final loadingWeather = provider.isLoadingWeather || provider.isLoadingApi;
    final condition = has
        ? (w['weatherDescription']?.toString() ?? 'Khí hậu địa phương')
        : (loadingWeather ? 'Đang cập nhật...' : 'Chưa có dữ liệu');

    final rainNum =
        num.tryParse('${w?['precipitationProbability'] ?? ''}') ??
        (w?['dailyForecast'] is List &&
                (w!['dailyForecast'] as List).isNotEmpty &&
                (w['dailyForecast'] as List).first is Map
            ? num.tryParse(
                '${(w['dailyForecast'] as List).first['precipitationProbability'] ?? ''}',
              )
            : null);

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xFFF3FCF7),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFAFDBC9)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                WeatherModel.mapWeatherIcon(condition),
                size: 14,
                color: WeatherModel.mapWeatherColor(condition),
              ),
              const SizedBox(width: 6),
              const Expanded(
                child: Text(
                  'Thời tiết thực địa',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.bold,
                    color: Color(0xFF315951),
                  ),
                ),
              ),
              Flexible(
                child: Text(
                  condition,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 12, color: AppColors.ink),
                ),
              ),
              if (!has && !loadingWeather) ...[
                const SizedBox(width: 4),
                InkWell(
                  onTap: () => provider.fetchWeatherForCurrentFarm(),
                  borderRadius: BorderRadius.circular(12),
                  child: const Padding(
                    padding: EdgeInsets.all(2),
                    child: Icon(
                      Icons.refresh_rounded,
                      size: 15,
                      color: AppColors.ink,
                    ),
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: 6),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Flexible(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(
                    has ? num0('temperature', unit: '°C', digits: 1) : '--°C',
                    style: const TextStyle(
                      fontSize: 28,
                      fontWeight: FontWeight.w900,
                      color: AppColors.ink,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  _wxLine(
                    Icons.water_drop,
                    'Độ ẩm',
                    num0('humidity', unit: '%'),
                  ),
                  _wxLine(
                    Icons.air,
                    'Gió',
                    num0('windSpeed', unit: ' km/h', digits: 1),
                  ),
                ],
              ),
            ],
          ),
          if (rainNum != null) ...[
            const SizedBox(height: 6),
            Row(
              children: [
                Expanded(
                  child: _wxLine(
                    Icons.grain,
                    'Khả năng mưa',
                    '${rainNum.toInt()}%',
                  ),
                ),
                if (rainNum >=
                    BusinessParametersStore.current.rainGuardThresholdPercent)
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 5,
                      vertical: 1.5,
                    ),
                    decoration: BoxDecoration(
                      color: const Color(0xFFEFF6FF),
                      borderRadius: BorderRadius.circular(4),
                    ),
                    child: const Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.umbrella_outlined,
                          size: 11,
                          color: Color(0xFF1D4ED8),
                        ),
                        SizedBox(width: 3),
                        Text(
                          'Cảnh báo mưa',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            color: Color(0xFF1D4ED8),
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _wxLine(IconData icon, String label, String value) => Padding(
    padding: const EdgeInsets.only(top: 1),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 12, color: const Color(0xFF036996)),
        const SizedBox(width: 4),
        Text(
          '$label: ',
          style: const TextStyle(fontSize: 12, color: Color(0xFF315951)),
        ),
        Flexible(
          child: Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.bold,
              color: AppColors.ink,
            ),
          ),
        ),
      ],
    ),
  );

  Widget _quickTile(
    IconData icon,
    Color bg,
    Color fg,
    String title,
    String sub,
    VoidCallback onTap, {
    Color border = const Color(0xFFE2E8F0),
    String? badgeText,
    Color? badgeColor,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(16),
      child: Container(
        constraints: const BoxConstraints(minHeight: 64),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: border),
          boxShadow: [
            BoxShadow(
              color: const Color(0xFF0F172A).withValues(alpha: 0.03),
              blurRadius: 8,
              offset: const Offset(0, 2),
            ),
          ],
        ),
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            Row(
              children: [
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: bg,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Icon(icon, size: 20, color: fg),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text(
                        title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.bold,
                          color: Color(0xFF0F172A),
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        sub,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 11,
                          color: Color(0xFF64748B),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            if (badgeText != null)
              Positioned(
                top: -4,
                right: -4,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: badgeColor ?? const Color(0xFFE11D48),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    badgeText,
                    style: const TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.bold,
                      color: Colors.white,
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildQuickActions(
    FarmProvider provider,
    List<ZoneModel> zones,
    int todoCount,
    int alertCount,
  ) {
    return Column(
      children: [
        Row(
          children: [
            Expanded(
              child: _quickTile(
                Icons.power_settings_new,
                const Color(0xFFD1FAE5),
                _kGreen,
                'Bật tưới nhanh',
                'Tưới thủ công tối đa 15 phút',
                () => _openIrrigation(provider, zones),
                border: const Color(0xFFA7F3D0),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: _quickTile(
                Icons.emergency,
                const Color(0xFFFEE2E2),
                const Color(0xFFDC2626),
                'Dừng khẩn cấp',
                'Ngắt toàn bộ máy bơm',
                () => _confirmEmergencyStop(provider),
                border: const Color(0xFFFECACA),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: _quickTile(
                Icons.assignment_outlined,
                const Color(0xFFE0F2FE),
                const Color(0xFF0369A1),
                'Công việc của tôi',
                '$todoCount việc đang chờ',
                () => _openAlertsTasks(2),
                badgeText: todoCount > 0 ? '$todoCount' : null,
                badgeColor: const Color(0xFF0284C7),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: _quickTile(
                Icons.shield_outlined,
                const Color(0xFFFFE4E6),
                const Color(0xFFBE123C),
                'Cảnh báo vi khí hậu',
                '$alertCount thông báo nóng',
                () => _openAlertsTasks(1),
                border: alertCount > 0
                    ? const Color(0xFFFDA4AF)
                    : const Color(0xFFE2E8F0),
                badgeText: alertCount > 0 ? '$alertCount' : null,
                badgeColor: const Color(0xFFE11D48),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: _quickTile(
                Icons.place_outlined,
                const Color(0xFFFEF3C7),
                const Color(0xFFB45309),
                'Bản đồ GIS & Node',
                'Xem vị trí cảm biến thực địa',
                () => _goTab(2),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: _quickTile(
                Icons.analytics_outlined,
                const Color(0xFFF3E8FF),
                const Color(0xFF7E22CE),
                'Lịch sử cảm biến',
                'Biểu đồ & số đo vi khí hậu',
                () => Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (_) => const MonitoringHistoryScreen(),
                  ),
                ),
                border: const Color(0xFFE9D5FF),
              ),
            ),
          ],
        ),
      ],
    );
  }

  /// Banner lời mời tham gia Farm từ Chủ trang trại gửi tới Farmer
  Widget _buildInvitationBanner(
    FarmProvider provider,
    List<Map<String, dynamic>> invitations,
  ) {
    if (invitations.isEmpty) return const SizedBox.shrink();
    final first = invitations.first;
    final farmName = '${first['farmName'] ?? 'Trang trại mới'}';

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [Color(0xFFEFF6FF), Color(0xFFDBEAFE)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFF93C5FD), width: 1.5),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF3B82F6).withValues(alpha: 0.08),
            blurRadius: 8,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: const Color(0xFF0284C7),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: const Icon(
                  Icons.mail_outline,
                  size: 20,
                  color: Colors.white,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        const Flexible(
                          child: Text(
                            'LỜI MỜI THAM GIA NÔNG TRẠI',
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.bold,
                              color: Color(0xFF0369A1),
                              letterSpacing: 0.5,
                            ),
                          ),
                        ),
                        if (invitations.length > 1) ...[
                          const SizedBox(width: 6),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 1,
                            ),
                            decoration: BoxDecoration(
                              color: const Color(0xFF0284C7),
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Text(
                              '+${invitations.length - 1}',
                              style: const TextStyle(
                                fontSize: 11,
                                color: Colors.white,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 3),
                    Text(
                      'Chủ trang trại mời bạn làm Nông dân phụ trách tại "$farmName".',
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.bold,
                        color: Color(0xFF0F172A),
                        height: 1.3,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Align(
            alignment: Alignment.centerRight,
            child: Wrap(
              alignment: WrapAlignment.end,
              spacing: 8,
              runSpacing: 8,
              children: [
                OutlinedButton(
                  onPressed: () async {
                    await Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => const FarmInvitationsScreen(),
                      ),
                    );
                    if (mounted) await _checkInvitations();
                  },
                  style: OutlinedButton.styleFrom(
                    foregroundColor: const Color(0xFF0369A1),
                    side: const BorderSide(color: Color(0xFF93C5FD)),
                    minimumSize: const Size(0, 44),
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                  child: const Text(
                    'Xem tất cả',
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                  ),
                ),
                FilledButton.icon(
                  onPressed: _loadingInvitations
                      ? null
                      : () => _acceptInvitation(first, provider),
                  style: FilledButton.styleFrom(
                    backgroundColor: _kGreen,
                    foregroundColor: Colors.white,
                    minimumSize: const Size(0, 44),
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                  icon: _loadingInvitations
                      ? const SizedBox(
                          width: 14,
                          height: 14,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        )
                      : const Icon(Icons.check_circle_outline, size: 16),
                  label: Text(
                    _loadingInvitations ? 'Đang tham gia...' : 'Chấp nhận ngay',
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// Backend chỉ trả zoneId của cảnh báo (không có tên Zone): tra tên từ danh sách Zone được phân công.
  Widget _buildAlertBanner(
    List<AlertModel> open,
    Map<String, String> zoneNames,
  ) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xFFFFF1F2),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFFDA4AF)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(
                Icons.shield_outlined,
                size: 18,
                color: Color(0xFFE11D48),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Phát hiện ${open.length} cảnh báo vi phạm ngưỡng vi khí hậu tại khu đất!',
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.bold,
                    color: Color(0xFF9F1239),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          for (final a in open.take(3))
            Container(
              width: double.infinity,
              margin: const EdgeInsets.only(bottom: 6),
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: const Color(0xFFFECDD3)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          a.zoneName.isNotEmpty
                              ? a.zoneName
                              : (zoneNames[a.zoneId.toLowerCase()] ??
                                    zoneNames[a.zoneId] ??
                                    'Khu vực'),
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 1,
                        ),
                        decoration: BoxDecoration(
                          color: switch (a.severity.toUpperCase()) {
                            'CRITICAL' => const Color(0xFFFFE4E6),
                            'INFO' => const Color(0xFFE0F2FE),
                            _ => const Color(0xFFFEF3C7),
                          },
                          borderRadius: BorderRadius.circular(4),
                        ),
                        child: Text(
                          switch (a.severity.toUpperCase()) {
                            'CRITICAL' => 'Khẩn cấp',
                            'WARNING' => 'Cảnh báo',
                            'INFO' => 'Thông tin',
                            _ => a.severity,
                          },
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            color: switch (a.severity.toUpperCase()) {
                              'CRITICAL' => const Color(0xFFBE123C),
                              'INFO' => const Color(0xFF0369A1),
                              _ => const Color(0xFFB45309),
                            },
                          ),
                        ),
                      ),
                    ],
                  ),
                  Text(
                    a.message.isNotEmpty ? a.message : a.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 12,
                      color: Color(0xFF475569),
                    ),
                  ),
                ],
              ),
            ),
          SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              onPressed: () => _openAlertsTasks(1),
              style: FilledButton.styleFrom(
                backgroundColor: const Color(0xFFE11D48),
                minimumSize: const Size(0, 44),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              iconAlignment: IconAlignment.end,
              icon: const Icon(Icons.arrow_forward_rounded, size: 16),
              label: const Text(
                'Kiểm tra ngay',
                style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildFeedback() {
    final f = _feedback!;
    final fg = f.ok ? const Color(0xFF065F46) : const Color(0xFF9F1239);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: f.ok ? const Color(0xFFECFDF5) : const Color(0xFFFFF1F2),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: f.ok ? const Color(0xFF6EE7B7) : const Color(0xFFFDA4AF),
        ),
      ),
      child: Row(
        children: [
          Icon(
            f.ok ? Icons.check_circle : Icons.warning_amber_rounded,
            size: 16,
            color: fg,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              f.message,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: fg,
              ),
            ),
          ),
          Semantics(
            button: true,
            label: 'Đóng thông báo',
            child: Tooltip(
              message: 'Đóng thông báo',
              child: InkWell(
                onTap: () => _rebuild(() => _feedback = null),
                borderRadius: BorderRadius.circular(20),
                child: Container(
                  constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
                  alignment: Alignment.center,
                  child: Icon(Icons.close, size: 16, color: fg),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// Banner thông báo giao việc mới cho nông dân (tương ứng FarmerHome.tsx trên web).
  Widget _buildNewTaskAlertBanner(
    FarmProvider provider,
    List<TaskModel> pendingTasks,
  ) {
    if (pendingTasks.isEmpty) return const SizedBox.shrink();
    final first = pendingTasks.first;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xFFFFFBEB),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFFCD34D), width: 1.5),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFFF59E0B).withValues(alpha: 0.08),
            blurRadius: 8,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: const Color(0xFFF59E0B),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: const Icon(
                  Icons.assignment_turned_in_rounded,
                  color: Colors.white,
                  size: 20,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: const Color(0xFFFEF3C7),
                            borderRadius: BorderRadius.circular(6),
                            border: Border.all(color: const Color(0xFFFDE68A)),
                          ),
                          child: const Text(
                            'GIAO VIỆC MỚI',
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.bold,
                              color: Color(0xFF92400E),
                            ),
                          ),
                        ),
                        const Text(
                          'Chờ bạn nhận việc',
                          style: TextStyle(
                            fontSize: 11,
                            color: Color(0xFFB45309),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 3),
                    Text(
                      'Bạn vừa được giao ${pendingTasks.length} công việc mới!',
                      style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.bold,
                        color: Color(0xFF78350F),
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Công việc: "${first.title}"${first.zoneName.isNotEmpty ? ' tại ${first.zoneName}' : ''}'
                      '${pendingTasks.length > 1 ? ' và ${pendingTasks.length - 1} việc khác' : ''}.',
                      style: const TextStyle(
                        fontSize: 11.5,
                        color: Color(0xFF92400E),
                        height: 1.3,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              FilledButton.icon(
                style: FilledButton.styleFrom(
                  backgroundColor: const Color(0xFF047857),
                  foregroundColor: Colors.white,
                  minimumSize: const Size(0, 44),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
                onPressed: _actingTaskId == first.taskId
                    ? null
                    : () => _quickAction(provider, first, 'Accept'),
                icon: _actingTaskId == first.taskId
                    ? const SizedBox(
                        width: 15,
                        height: 15,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      )
                    : const Icon(Icons.check_circle_outline_rounded, size: 16),
                label: Text(
                  _actingTaskId == first.taskId
                      ? 'Đang xử lý...'
                      : 'Nhận việc ngay',
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
              OutlinedButton(
                style: OutlinedButton.styleFrom(
                  backgroundColor: Colors.white,
                  foregroundColor: const Color(0xFF92400E),
                  side: const BorderSide(color: Color(0xFFFCD34D)),
                  minimumSize: const Size(0, 44),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
                onPressed: () => _rebuild(() => _filter = _TaskFilter.todo),
                child: const Text(
                  'Xem danh sách',
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
