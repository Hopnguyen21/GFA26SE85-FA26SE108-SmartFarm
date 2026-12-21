part of '../models.dart';

/// Nhãn thông số môi trường cho câu cảnh báo.
String _alertParamLabel(String code) =>
    const {
      'soilmoisture': 'Độ ẩm đất',
      'temperature': 'Nhiệt độ',
      'airhumidity': 'Độ ẩm không khí',
      'lightintensity': 'Ánh sáng',
      'ph': 'pH',
      'ec': 'EC',
      'co2': 'CO₂',
    }[code.toLowerCase()] ??
    '';

/// Số gọn: bỏ phần thập phân thừa ("65.1000" → "65,1", "70.0000" → "70").
String _alertNum(Object? v) {
  final d = v is num ? v.toDouble() : double.tryParse('$v');
  if (d == null) return '$v';
  final s = d.toStringAsFixed(1);
  return (s.endsWith('.0') ? s.substring(0, s.length - 2) : s).replaceAll(
    '.',
    ',',
  );
}

/// Chuẩn hóa số trong chuỗi thông báo cảnh báo: loại bỏ các số 0 thừa (vd: "70.000" -> "70", "80.000" -> "80", "65.100" -> "65.1", "70.00" -> "70").
String cleanTrailingZeros(String text) {
  if (text.isEmpty) return text;
  return text
      .replaceAllMapped(RegExp(r'(\d+)[.,]000(?!\d)'), (m) => m[1]!)
      .replaceAllMapped(RegExp(r'(\d+)[.,]00(?!\d)'), (m) => m[1]!)
      .replaceAllMapped(
        RegExp(r'(\d+)\.(\d*?)0+(?!\d)'),
        (m) => m[2]!.isEmpty ? m[1]! : '${m[1]}.${m[2]}',
      )
      .replaceAllMapped(
        RegExp(r'(\d+),(\d*?)0+(?!\d)'),
        (m) => m[2]!.isEmpty ? m[1]! : '${m[1]},${m[2]}',
      );
}

/// Câu cảnh báo khi backend không gửi `message`: nêu THÔNG SỐ, giá trị đo và ngưỡng (trước đây chỉ có "Giá trị đo được: 65.1 %"
/// nên không biết đó là độ ẩm hay nhiệt độ).
String _thresholdMessage(Map<String, dynamic> json) {
  final label = _alertParamLabel(json['parameterCode']?.toString() ?? '');
  final unit = json['unit']?.toString() ?? '';
  final obs = json['observedValue'];
  final lo = json['minThreshold'];
  final hi = json['maxThreshold'];
  final u = unit.isEmpty ? '' : ' $unit';
  final range = (lo != null && hi != null)
      ? ' (ngưỡng ${_alertNum(lo)}–${_alertNum(hi)}$u)'
      : ' (ngoài ngưỡng tối ưu)';
  final value = obs == null ? '' : '${_alertNum(obs)}$u';
  return '${label.isEmpty ? 'Giá trị đo được' : label}: $value$range'
      .replaceAll(': (', ' (');
}

class AlertModel {
  final String alertId;
  final String title;
  final String message;
  final String severity; // CRITICAL, WARNING, INFO
  final String
  category; // THRESHOLD_VIOLATION, BOUNDARY_VIOLATION, HARDWARE_FAULT, OFFLINE
  final String time;
  bool isAcknowledged;
  final String zoneId;
  final String zoneName;
  String status;
  final String parameterCode;
  String? lastActionTaken;

  /// Thời điểm phát sinh (UTC) để sắp xếp mới nhất trước.
  final DateTime? createdAtUtc;

  AlertModel({
    required this.alertId,
    required this.title,
    required this.message,
    required this.severity,
    this.category = 'THRESHOLD_VIOLATION',
    required this.time,
    this.isAcknowledged = false,
    this.zoneId = '',
    this.zoneName = '',
    this.status = 'Open',
    this.parameterCode = '',
    this.lastActionTaken,
    this.createdAtUtc,
  });

  bool get isBoundaryViolation =>
      category == 'BOUNDARY_VIOLATION' || title.contains('RANH GIỚI');
  bool get isOpen => status.toLowerCase() == 'open';
  bool get isResolved => status.toLowerCase() == 'resolved';

  factory AlertModel.fromJson(Map<String, dynamic> json) {
    final severityRaw = json['severity']?.toString().toUpperCase() ?? 'WARNING';
    String sev = 'WARNING';
    if (severityRaw.contains('CRITICAL')) {
      sev = 'CRITICAL';
    } else if (severityRaw.contains('INFO')) {
      sev = 'INFO';
    }

    final createdAt = json['createdAtUtc']?.toString();
    final formattedTime = formatRelativeTime(createdAt);

    final param = json['parameterCode']?.toString() ?? '';
    final category =
        json['alertCategory']?.toString() ??
        (param == 'BOUNDARY' ? 'BOUNDARY_VIOLATION' : 'THRESHOLD_VIOLATION');
    final rawTitle = cleanTechnicalIds('${json['title'] ?? ''}'.trim());
    final paramLabel = _alertParamLabel(param);
    final title = rawTitle.isNotEmpty
        ? rawTitle
        : (category == 'BOUNDARY_VIOLATION'
              ? 'Cảnh báo ranh giới thiết bị'
              : (paramLabel.isNotEmpty
                    ? 'Cảnh báo vi khí hậu $paramLabel'
                    : 'Cảnh báo vi khí hậu'));
    final rawMsg = cleanTechnicalIds(
      cleanTrailingZeros(json['message']?.toString() ?? ''),
    );
    final message = rawMsg.isNotEmpty
        ? rawMsg
        : cleanTechnicalIds(cleanTrailingZeros(_thresholdMessage(json)));

    final rawStatusField = json['status']?.toString().trim() ?? '';
    final rawStatus = rawStatusField.isNotEmpty
        ? rawStatusField
        : (json['resolvedAtUtc'] != null
              ? 'Resolved'
              : (json['acknowledgedAtUtc'] != null ? 'Acknowledged' : 'Open'));
    final statusLow = rawStatus.toLowerCase();

    String? lastAction;
    if (json['history'] is List) {
      for (final h in (json['history'] as List)) {
        if (h is Map && '${h['eventType']}'.toLowerCase() == 'resolved') {
          final act = cleanTechnicalIds(h['actionTaken']?.toString().trim());
          if (act.isNotEmpty) {
            lastAction = act;
            break;
          }
        }
      }
    }
    if (lastAction == null) {
      final topAction = cleanTechnicalIds(
        json['actionTaken']?.toString().trim(),
      );
      if (topAction.isNotEmpty) {
        lastAction = topAction;
      }
    }

    return AlertModel(
      alertId: json['alertId']?.toString() ?? '',
      title: title,
      message: message,
      severity: sev,
      category: category,
      time: formattedTime,
      isAcknowledged:
          json['acknowledgedAtUtc'] != null ||
          json['resolvedAtUtc'] != null ||
          statusLow == 'acknowledged' ||
          statusLow == 'resolved',
      zoneId: json['zoneId']?.toString() ?? '',
      zoneName: json['zoneName']?.toString() ?? '',
      status: rawStatus,
      parameterCode: param,
      lastActionTaken: lastAction,
      createdAtUtc: parseTime(createdAt),
    );
  }
}

class TaskAssignmentModel {
  final String farmerId;
  final String farmerName;
  final String status;
  final int progressPercent;
  final String? progressNote;
  final String? result;
  final String? failureReason;
  final List<String> imageUrls;

  const TaskAssignmentModel({
    required this.farmerId,
    required this.farmerName,
    required this.status,
    this.progressPercent = 0,
    this.progressNote,
    this.result,
    this.failureReason,
    this.imageUrls = const [],
  });

  factory TaskAssignmentModel.fromJson(Map<String, dynamic> json) {
    List<String> parseImages(dynamic raw) {
      if (raw == null) return const [];
      if (raw is List) {
        return raw.map((e) => e.toString()).where((e) => e.isNotEmpty).toList();
      }
      if (raw is String && raw.trim().isNotEmpty) {
        try {
          final decoded = jsonDecode(raw);
          if (decoded is List) {
            return decoded
                .map((e) => e.toString())
                .where((e) => e.isNotEmpty)
                .toList();
          }
        } catch (_) {
          return [raw.trim()];
        }
      }
      return const [];
    }

    return TaskAssignmentModel(
      farmerId: json['farmerId']?.toString() ?? '',
      farmerName: json['farmerName']?.toString() ?? 'Nhân công',
      status: json['status']?.toString() ?? '',
      progressPercent: (json['progressPercent'] as num?)?.toInt() ?? 0,
      progressNote: json['progressNote']?.toString(),
      result: json['result']?.toString(),
      failureReason: json['failureReason']?.toString(),
      imageUrls: parseImages(json['imageUrls'] ?? json['ImageUrls']),
    );
  }
}

/// Làm sạch và định dạng yêu cầu công việc cho người dùng.
///
/// Tránh in nguyên văn các chuỗi rác kỹ thuật (Map/List dump, UUID, ID trường kỹ thuật, v.v.)
/// hoặc nội dung lặp lại chính xác `description`.
/// Trả về `null` nếu không có yêu cầu hữu ích thực tế nào để giao diện ẩn hoàn toàn mục này.
String? formatTaskRequirements(dynamic raw, {String? description}) {
  if (raw == null) return null;

  final normDesc = (description ?? '').trim().toLowerCase();

  // Kiểm tra chuỗi có phải là ID kỹ thuật (GUID / hex chuỗi dài) không.
  bool isTechnicalId(String s) {
    final t = s.trim();
    if (t.length >= 16 && RegExp(r'^[0-9a-fA-F-]{16,}$').hasMatch(t)) {
      return true;
    }
    if (RegExp(
      r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$',
    ).hasMatch(t)) {
      return true;
    }
    return false;
  }

  // Xử lý 1 item dạng Map (hoặc JSON object).
  String? parseMapItem(Map map) {
    final itemName =
        map['itemName'] ?? map['materialName'] ?? map['name'] ?? map['title'];
    final qty = map['quantity'] ?? map['recommendedQuantity'] ?? map['amount'];
    final unit = map['unit']?.toString().trim();
    final itemNotes =
        map['notes'] ?? map['note'] ?? map['description'] ?? map['message'];

    if (itemName != null) {
      final nameStr = itemName.toString().trim();
      if (nameStr.isNotEmpty && !isTechnicalId(nameStr)) {
        if (qty != null) {
          final uStr = (unit != null && unit.isNotEmpty && unit != 'null')
              ? ' $unit'
              : '';
          final extraNotes = itemNotes?.toString().trim();
          final extra = (extraNotes != null &&
                  extraNotes.isNotEmpty &&
                  !isTechnicalId(extraNotes) &&
                  extraNotes.toLowerCase() != normDesc)
              ? ' ($extraNotes)'
              : '';
          return '• $nameStr: $qty$uStr$extra';
        } else if (nameStr.toLowerCase() != normDesc) {
          return '• $nameStr';
        }
      }
    }

    if (itemNotes != null) {
      final nStr = itemNotes.toString().trim();
      if (nStr.isNotEmpty &&
          !isTechnicalId(nStr) &&
          nStr.toLowerCase() != normDesc &&
          !nStr.startsWith('{') &&
          !nStr.startsWith('[')) {
        return nStr;
      }
    }
    return null;
  }

  // 1. raw là List
  if (raw is List) {
    if (raw.isEmpty) return null;
    final lines = <String>[];
    for (final elem in raw) {
      if (elem is Map) {
        final res = parseMapItem(elem);
        if (res != null && res.isNotEmpty && !lines.contains(res)) {
          lines.add(res);
        }
      } else if (elem != null) {
        final s = elem.toString().trim();
        if (s.isNotEmpty &&
            !isTechnicalId(s) &&
            s.toLowerCase() != normDesc &&
            !s.startsWith('{') &&
            !s.startsWith('[')) {
          final bullet = s.startsWith('•') ? s : '• $s';
          if (!lines.contains(bullet)) lines.add(bullet);
        }
      }
    }
    return lines.isEmpty ? null : lines.join('\n');
  }

  // 2. raw là Map
  if (raw is Map) {
    return parseMapItem(raw);
  }

  // 3. raw là String hoặc giá trị nguyên thủy
  var str = raw.toString().trim();
  if (str.isEmpty || str == 'null' || str == '[]' || str == '{}') return null;

  if (str.toLowerCase() == normDesc) return null;

  // Loại bỏ nếu chuỗi đơn thuần là một ID kỹ thuật
  if (isTechnicalId(str)) return null;

  // Phát hiện chuỗi kỹ thuật rác/mock dump (Map/List dump, UUID, các trường kỹ thuật)
  final uuidMatches = RegExp(
    r'[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}',
  ).allMatches(str);
  final hasTechnicalDump = uuidMatches.length >= 2 ||
      str.contains('0000076a') ||
      str.contains('id: ') ||
      str.contains('requestId: ') ||
      str.contains('serviceRequestId: ') ||
      str.contains('taskId: ') ||
      str.contains('deploymentRequestId: ') ||
      str.contains('actuatorId: ') ||
      str.contains('gatewayId: ') ||
      str.contains('deviceId: ') ||
      str.contains('zoneId: ') ||
      str.contains('farmId: ');

  // Thử parse JSON nếu chuỗi chứa cấu trúc JSON hoặc bắt đầu bằng '[' hoặc '{'
  final trimmedStart = str.trimLeft();
  if (trimmedStart.startsWith('[') || trimmedStart.startsWith('{')) {
    try {
      final decoded = jsonDecode(trimmedStart);
      final res = formatTaskRequirements(decoded, description: description);
      if (res != null && res.isNotEmpty) return res;
      return null;
    } catch (_) {
      // jsonDecode thất bại (ví dụ: chuỗi dump kiểu Dart Map `[{id: 0000076a...}]`)
    }
  }

  if (hasTechnicalDump || trimmedStart.startsWith('[') || trimmedStart.startsWith('{')) {
    final usefulItems = <String>[];

    // Tìm tên vật tư và số lượng
    final itemMatch =
        RegExp(r'(?:itemName|materialName):\s*([^,}]+)').firstMatch(str);
    final qtyMatch =
        RegExp(r'(?:quantity|recommendedQuantity):\s*([^,}]+)').firstMatch(str);
    final unitMatch = RegExp(r'unit:\s*([^,}]+)').firstMatch(str);

    if (itemMatch != null) {
      final iName = itemMatch.group(1)?.trim() ?? '';
      final iQty = qtyMatch?.group(1)?.trim();
      final iUnit = unitMatch?.group(1)?.trim();
      final isMockEcho = iName.toLowerCase() == normDesc ||
          str.contains('farmName: $iName') ||
          str.contains('fieldName: $iName');
      if (iName.isNotEmpty &&
          !isTechnicalId(iName) &&
          !isMockEcho &&
          iName.toLowerCase() != normDesc) {
        if (iQty != null && iQty.isNotEmpty && iQty != 'null') {
          final u = (iUnit != null && iUnit.isNotEmpty && iUnit != 'null')
              ? ' $iUnit'
              : '';
          usefulItems.add('• $iName: $iQty$u');
        } else {
          usefulItems.add('• $iName');
        }
      }
    }

    // Tìm ghi chú thực tế
    final notesMatch =
        RegExp(r'(?:notes|message):\s*([^,}]+)').firstMatch(str);
    if (notesMatch != null) {
      final note = notesMatch.group(1)?.trim() ?? '';
      if (note.isNotEmpty &&
          !isTechnicalId(note) &&
          note.toLowerCase() != normDesc &&
          !usefulItems.contains('• $note') &&
          !usefulItems.contains(note)) {
        usefulItems.add(note.startsWith('•') ? note : '• $note');
      }
    }

    // Nếu là dump kỹ thuật mà không có vật tư hữu ích: ẩn hoàn toàn, KHÔNG BAO GIỜ trả về chuỗi kỹ thuật
    if (usefulItems.isEmpty) return null;
    return usefulItems.join('\n');
  }

  return str;
}

class TaskModel {
  final String taskId;
  final String title;
  final String zoneName;
  final String priority;
  final String dueDate;
  final String? assignedFarmerName;
  final String? assignedFarmerId;
  final String? description;
  final String? requirements;
  bool isCompleted;
  final String status;
  final String? zoneId;
  final String? plantingSeasonId;
  final String? plantingSeasonName;
  /// Loại công việc (Fertilizing, Spraying...); 'Other' khi không phân loại.
  final String taskType;
  final List<TaskAssignmentModel> assignments;

  /// Hạn chót và ngày tạo gốc (UTC) để tính nhãn "Quá hạn / Hôm nay / Còn N ngày" như web.
  final DateTime? dueAtUtc;
  final DateTime? createdAtUtc;

  TaskModel({
    required this.taskId,
    required this.title,
    required this.zoneName,
    required this.priority,
    required this.dueDate,
    this.assignedFarmerName,
    this.assignedFarmerId,
    this.description,
    this.requirements,
    this.isCompleted = false,
    this.status = '',
    this.zoneId,
    this.plantingSeasonId,
    this.plantingSeasonName,
    this.taskType = 'Other',
    this.assignments = const [],
    this.dueAtUtc,
    this.createdAtUtc,
  });

  factory TaskModel.fromJson(
    Map<String, dynamic> json, {
    String defaultZoneName = 'Khu vực canh tác',
  }) {
    final status = json['status']?.toString() ?? '';
    final assignments = [
      for (final a in (json['assignments'] as List<dynamic>? ?? const []))
        TaskAssignmentModel.fromJson(Map<String, dynamic>.from(a as Map)),
    ];
    final isDone = status == 'Approved' || status == 'CompletedPendingReview';
    final due = json['dueAtUtc']?.toString();
    String dueStr = 'Chưa đặt hạn';
    final dueAt = due == null ? null : parseTime(due)?.toLocal();
    if (dueAt != null) {
      dueStr = formatDateTime(dueAt);
    }

    return TaskModel(
      taskId: json['id']?.toString() ?? json['taskId']?.toString() ?? '',
      title: json['title']?.toString() ?? 'Công việc chăm sóc đồng ruộng',
      zoneName: json['zoneName']?.toString() ?? defaultZoneName,
      // Backend không có ưu tiên cho công việc: để rỗng (giao diện ẩn nhãn) thay vì bịa "Trung bình".
      priority: json['priority']?.toString() ?? '',
      dueDate: dueStr,
      assignedFarmerName: assignments.isNotEmpty
          ? assignments.map((a) => a.farmerName).join(', ')
          : json['assignedFarmerName']?.toString(),
      assignedFarmerId: assignments.isNotEmpty
          ? assignments.first.farmerId
          : json['assignedFarmerId']?.toString(),
      status: status,
      zoneId: json['zoneId']?.toString(),
      plantingSeasonId: json['plantingSeasonId']?.toString(),
      plantingSeasonName: json['plantingSeasonName']?.toString(),
      taskType: json['taskType']?.toString() ?? 'Other',
      assignments: assignments,
      description: json['description']?.toString(),
      requirements: formatTaskRequirements(
        json['requirements'],
        description: json['description']?.toString(),
      ),
      isCompleted: isDone,
      dueAtUtc: due == null ? null : parseTime(due),
      createdAtUtc: parseTime(json['createdAtUtc']),
    );
  }
}

class AppNotificationModel {
  final String notificationId;
  final String title;
  final String message;
  final String type; // System, Alert, Task, IoT, Inventory, Advice
  final String severity; // Info, Warning, Critical
  final bool isRead;
  final String? targetUrl;
  final String? referenceId;
  final String createdAt;

  const AppNotificationModel({
    required this.notificationId,
    required this.title,
    required this.message,
    this.type = 'System',
    this.severity = 'Info',
    this.isRead = false,
    this.targetUrl,
    this.referenceId,
    required this.createdAt,
  });

  AppNotificationModel copyWith({bool? isRead}) {
    return AppNotificationModel(
      notificationId: notificationId,
      title: title,
      message: message,
      type: type,
      severity: severity,
      isRead: isRead ?? this.isRead,
      targetUrl: targetUrl,
      referenceId: referenceId,
      createdAt: createdAt,
    );
  }

  factory AppNotificationModel.fromJson(Map<String, dynamic> json) {
    final cleanedTitle = cleanTechnicalIds(
      cleanTrailingZeros(json['title']?.toString() ?? ''),
    );
    return AppNotificationModel(
      notificationId: json['notificationId']?.toString() ?? '',
      title: cleanedTitle.isNotEmpty ? cleanedTitle : 'Thông báo hệ thống',
      message: cleanTechnicalIds(
        cleanTrailingZeros(json['message']?.toString() ?? ''),
      ),
      type: json['type']?.toString() ?? 'System',
      severity: json['severity']?.toString() ?? 'Info',
      isRead: json['isRead'] == true,
      targetUrl: json['targetUrl']?.toString(),
      referenceId: json['referenceId']?.toString(),
      createdAt: json['createdAtUtc']?.toString() ?? 'Vừa xong',
    );
  }
}
