import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

/// Bộ chọn giờ dạng 2 bánh xe cuộn (Giờ 00–23 & Phút 00–59) kèm mốc giờ nhanh,
/// thay cho đồng hồ kim tròn mặc định khó thao tác trên điện thoại.
Future<TimeOfDay?> showWheelTimePicker(
  BuildContext context, {
  required TimeOfDay initialTime,
  String title = 'Chọn giờ tưới',
  List<TimeOfDay> presets = const [
    TimeOfDay(hour: 6, minute: 0),
    TimeOfDay(hour: 7, minute: 30),
    TimeOfDay(hour: 11, minute: 30),
    TimeOfDay(hour: 16, minute: 0),
    TimeOfDay(hour: 17, minute: 30),
  ],
}) {
  return showModalBottomSheet<TimeOfDay>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (ctx) => _WheelTimePickerSheet(
      initialTime: initialTime,
      title: title,
      presets: presets,
    ),
  );
}

class _WheelTimePickerSheet extends StatefulWidget {
  final TimeOfDay initialTime;
  final String title;
  final List<TimeOfDay> presets;

  const _WheelTimePickerSheet({
    required this.initialTime,
    required this.title,
    required this.presets,
  });

  @override
  State<_WheelTimePickerSheet> createState() => _WheelTimePickerSheetState();
}

class _WheelTimePickerSheetState extends State<_WheelTimePickerSheet> {
  static const _primary = Color(0xFF0B5E56);
  static const _ink = Color(0xFF0F172A);
  static const _muted = Color(0xFF64748B);

  late int _hour;
  late int _minute;
  late FixedExtentScrollController _hourCtrl;
  late FixedExtentScrollController _minuteCtrl;

  @override
  void initState() {
    super.initState();
    _hour = widget.initialTime.hour.clamp(0, 23);
    _minute = widget.initialTime.minute.clamp(0, 59);
    _hourCtrl = FixedExtentScrollController(initialItem: _hour);
    _minuteCtrl = FixedExtentScrollController(initialItem: _minute);
  }

  @override
  void dispose() {
    _hourCtrl.dispose();
    _minuteCtrl.dispose();
    super.dispose();
  }

  String _fmt(int h, int m) =>
      '${h.toString().padLeft(2, '0')}:${m.toString().padLeft(2, '0')}';

  void _jumpTo(TimeOfDay t) {
    setState(() {
      _hour = t.hour;
      _minute = t.minute;
    });
    _hourCtrl.animateToItem(
      t.hour,
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOutCubic,
    );
    _minuteCtrl.animateToItem(
      t.minute,
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOutCubic,
    );
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: const BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              // Thanh kéo
              Container(
                width: 38,
                height: 4,
                margin: const EdgeInsets.only(bottom: 12),
                decoration: BoxDecoration(
                  color: const Color(0xFFCBD5E1),
                  borderRadius: BorderRadius.circular(2),
                ),
              ),

              // Header: Hủy — Tiêu đề + Giờ đang chọn — Xong
              Row(
                children: [
                  TextButton(
                    onPressed: () => Navigator.pop(context),
                    child: const Text(
                      'Hủy',
                      style: TextStyle(
                        color: _muted,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  Expanded(
                    child: Column(
                      children: [
                        Text(
                          widget.title,
                          style: const TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                            color: _ink,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: _primary.withValues(alpha: 0.1),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Text(
                            _fmt(_hour, _minute),
                            key: const Key('wheel_time_preview'),
                            style: const TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w800,
                              color: _primary,
                              fontFeatures: [FontFeature.tabularFigures()],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  FilledButton(
                    key: const Key('wheel_time_confirm'),
                    style: FilledButton.styleFrom(
                      backgroundColor: _primary,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 8,
                      ),
                      minimumSize: const Size(0, 36),
                    ),
                    onPressed: () => Navigator.pop(
                      context,
                      TimeOfDay(hour: _hour, minute: _minute),
                    ),
                    child: const Text(
                      'Xong',
                      style: TextStyle(fontWeight: FontWeight.bold),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),

              // Nhãn cột Giờ / Phút
              const Row(
                children: [
                  Expanded(
                    child: Center(
                      child: Text(
                        'GIỜ',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          color: _muted,
                          letterSpacing: 0.6,
                        ),
                      ),
                    ),
                  ),
                  SizedBox(width: 24),
                  Expanded(
                    child: Center(
                      child: Text(
                        'PHÚT',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          color: _muted,
                          letterSpacing: 0.6,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 4),

              // 2 bánh xe cuộn Giờ & Phút
              SizedBox(
                height: 186,
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    // Thanh highlight dòng đang chọn
                    IgnorePointer(
                      child: Container(
                        height: 44,
                        decoration: BoxDecoration(
                          color: _primary.withValues(alpha: 0.09),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: _primary.withValues(alpha: 0.28),
                          ),
                        ),
                      ),
                    ),
                    Row(
                      children: [
                        Expanded(
                          child: CupertinoPicker(
                            key: const Key('wheel_hour_picker'),
                            scrollController: _hourCtrl,
                            itemExtent: 42,
                            looping: true,
                            useMagnifier: true,
                            magnification: 1.12,
                            selectionOverlay: const SizedBox.shrink(),
                            onSelectedItemChanged: (idx) =>
                                setState(() => _hour = idx % 24),
                            children: [
                              for (var h = 0; h < 24; h++)
                                Center(
                                  child: Text(
                                    h.toString().padLeft(2, '0'),
                                    style: TextStyle(
                                      fontSize: 22,
                                      fontWeight: h == _hour
                                          ? FontWeight.w800
                                          : FontWeight.w500,
                                      color: h == _hour ? _primary : _ink,
                                      fontFeatures: const [
                                        FontFeature.tabularFigures(),
                                      ],
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                        const SizedBox(
                          width: 24,
                          child: Center(
                            child: Text(
                              ':',
                              style: TextStyle(
                                fontSize: 24,
                                fontWeight: FontWeight.w800,
                                color: _primary,
                              ),
                            ),
                          ),
                        ),
                        Expanded(
                          child: CupertinoPicker(
                            key: const Key('wheel_minute_picker'),
                            scrollController: _minuteCtrl,
                            itemExtent: 42,
                            looping: true,
                            useMagnifier: true,
                            magnification: 1.12,
                            selectionOverlay: const SizedBox.shrink(),
                            onSelectedItemChanged: (idx) =>
                                setState(() => _minute = idx % 60),
                            children: [
                              for (var m = 0; m < 60; m++)
                                Center(
                                  child: Text(
                                    m.toString().padLeft(2, '0'),
                                    style: TextStyle(
                                      fontSize: 22,
                                      fontWeight: m == _minute
                                          ? FontWeight.w800
                                          : FontWeight.w500,
                                      color: m == _minute ? _primary : _ink,
                                      fontFeatures: const [
                                        FontFeature.tabularFigures(),
                                      ],
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),

              // Mốc giờ chọn nhanh
              if (widget.presets.isNotEmpty) ...[
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  alignment: WrapAlignment.center,
                  children: [
                    for (final p in widget.presets)
                      Builder(
                        builder: (_) {
                          final active = p.hour == _hour && p.minute == _minute;
                          return ChoiceChip(
                            label: Text(
                              _fmt(p.hour, p.minute),
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                                color: active ? Colors.white : _ink,
                              ),
                            ),
                            selected: active,
                            selectedColor: _primary,
                            checkmarkColor: Colors.white,
                            backgroundColor: const Color(0xFFF1F5F9),
                            side: BorderSide(
                              color: active
                                  ? _primary
                                  : const Color(0xFFE2E8F0),
                            ),
                            visualDensity: VisualDensity.compact,
                            onSelected: (_) => _jumpTo(p),
                          );
                        },
                      ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
