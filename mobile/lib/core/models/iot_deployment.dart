import 'models.dart' show BusinessParameters;

// DTO của luồng triển khai IoT (IOT-V1) và báo giá/hợp đồng lắp đặt (service request).
// Phản chiếu SmartFarm.Application.Features.IoTDeployment / Platform; mọi trạng thái lấy từ backend.

/// Backend serialize enum dạng chuỗi (JsonStringEnumConverter); vẫn chấp nhận số để không vỡ khi cấu hình đổi.
String enumName(dynamic value, List<String> names) {
  if (value is int && value >= 0 && value < names.length) return names[value];
  return value?.toString() ?? '';
}

const deploymentStatuses = [
  'Draft',
  'Submitted',
  'Accepted',
  'Surveyed',
  'PlanConfirmed',
  'Installing',
  'Completed',
  'MaintenanceRequired',
];
const deviceTypes = ['SensorNode', 'ActuatorNode'];
const deviceStatuses = [
  'Unassigned',
  'Assigned',
  'SensorsConfigured',
  'ActuatorsConfigured',
  'Online',
  'Offline',
  'MaintenanceRequired',
  'Decommissioned',
];

const deploymentStatusLabels = <String, String>{
  'Draft': 'Bản nháp',
  'Submitted': 'Đã gửi, chờ kỹ thuật viên',
  'Accepted': 'KTV đã tiếp nhận',
  'Surveyed': 'Đã khảo sát',
  'PlanConfirmed': 'Đã xác nhận kế hoạch',
  'Installing': 'Đang lắp đặt',
  'Completed': 'Hoàn tất triển khai',
  'MaintenanceRequired': 'Thất bại, chuyển bảo trì',
  'Cancelled': 'Đã hủy',
};

double _num(dynamic v) => v is num ? v.toDouble() : double.tryParse('$v') ?? 0;
List<String> _strings(dynamic v) =>
    (v as List? ?? const []).map((e) => e.toString()).toList();

class IotRequirements {
  final String zoneId;
  final double zoneAreaM2;
  final List<String> parameters;
  IotRequirements({
    required this.zoneId,
    required this.zoneAreaM2,
    required this.parameters,
  });
  factory IotRequirements.fromJson(Map<String, dynamic> j) => IotRequirements(
    zoneId: '${j['zoneId']}',
    zoneAreaM2: _num(j['zoneAreaM2']),
    parameters: _strings(j['parameters']),
  );
}

class PlanItem {
  final String deviceModelId;
  final String modelName;
  final String deviceType;
  final int quantity;
  final String? installationNotes;
  PlanItem({
    required this.deviceModelId,
    required this.modelName,
    required this.deviceType,
    required this.quantity,
    this.installationNotes,
  });
  factory PlanItem.fromJson(Map<String, dynamic> j) => PlanItem(
    deviceModelId: '${j['deviceModelId']}',
    modelName: '${j['modelName']}',
    deviceType: enumName(j['deviceType'], deviceTypes),
    quantity: (j['quantity'] as num?)?.toInt() ?? 1,
    installationNotes: j['installationNotes'] as String?,
  );
  Map<String, dynamic> toRequestJson() => {
    'deviceModelId': deviceModelId,
    'quantity': quantity,
    if (installationNotes != null && installationNotes!.trim().isNotEmpty)
      'installationNotes': installationNotes,
  };
}

class DeploymentSurvey {
  final bool isFeasible;
  final String siteConditions;
  final String notes;
  final String surveyedAtUtc;
  DeploymentSurvey({
    required this.isFeasible,
    required this.siteConditions,
    required this.notes,
    required this.surveyedAtUtc,
  });
  factory DeploymentSurvey.fromJson(Map<String, dynamic> j) => DeploymentSurvey(
    isFeasible: j['isFeasible'] == true,
    siteConditions: '${j['siteConditions'] ?? ''}',
    notes: '${j['notes'] ?? ''}',
    surveyedAtUtc: '${j['surveyedAtUtc'] ?? ''}',
  );
}

class DeploymentDecision {
  final String decisionType;
  final String fromStatus;
  final String toStatus;
  final String? notes;
  final String decidedAtUtc;
  DeploymentDecision({
    required this.decisionType,
    required this.fromStatus,
    required this.toStatus,
    this.notes,
    required this.decidedAtUtc,
  });
  factory DeploymentDecision.fromJson(Map<String, dynamic> j) =>
      DeploymentDecision(
        decisionType: '${j['decisionType'] ?? ''}',
        fromStatus: enumName(j['fromStatus'], deploymentStatuses),
        toStatus: enumName(j['toStatus'], deploymentStatuses),
        notes: j['notes'] as String?,
        decidedAtUtc: '${j['decidedAtUtc'] ?? ''}',
      );
}

/// Dòng dự toán thiết bị Owner đã lưu cùng yêu cầu (ảnh chụp mã/tên/đơn giá lúc lưu). Là nguồn để kỹ thuật viên chỉnh sửa
/// và đưa vào báo giá/hợp đồng; chưa phải kế hoạch thiết bị chính thức.
class EstimateItem {
  final String id;
  final String? hardwareItemId;
  final String code;
  final String name;
  final String? model;
  final String role;
  final int quantity;
  final double unitPrice;
  final double lineTotal;
  final String? notes;
  EstimateItem({
    required this.id,
    this.hardwareItemId,
    required this.code,
    required this.name,
    this.model,
    required this.role,
    required this.quantity,
    required this.unitPrice,
    required this.lineTotal,
    this.notes,
  });
  factory EstimateItem.fromJson(Map<String, dynamic> j) {
    final qty = (j['quantity'] as num?)?.toInt() ?? 0;
    final price = (j['unitPrice'] as num?)?.toDouble() ?? 0;
    return EstimateItem(
      id: '${j['estimateItemId']}',
      hardwareItemId: j['hardwareItemId']?.toString(),
      code: '${j['code'] ?? ''}',
      name: '${j['name'] ?? ''}',
      model: j['model']?.toString(),
      role: '${j['role'] ?? ''}',
      quantity: qty,
      unitPrice: price,
      lineTotal: (j['lineTotal'] as num?)?.toDouble() ?? qty * price,
      notes: j['notes']?.toString(),
    );
  }
}

const zoneTypeLabels = {
  'Greenhouse': 'Khu vực',
  'OpenField': 'Ngoài trời',
  'NetHouse': 'Nhà lưới',
};
const soilTypeLabels = {
  'Loam': 'Đất thịt',
  'Clay': 'Đất sét',
  'Sandy': 'Đất cát',
  'Silt': 'Đất phù sa',
};
const seasonStatusLabels = {
  'Planned': 'Kế hoạch',
  'InProgress': 'Đang canh tác',
  'Completed': 'Đã kết thúc',
  'Cancelled': 'Đã hủy',
};

/// Ngữ cảnh của yêu cầu triển khai: lắp đặt ở farm/thửa đất/Zone nào, cây và vụ mùa nào (backend trả kèm yêu cầu).
class DeploymentContext {
  final String farmName;
  final String? farmLocation;
  final String fieldName;
  final String? soilType;
  final String zoneName;
  final String zoneType;
  final double zoneAreaM2;
  final String? cropName;
  final String? varietyName;
  final String seasonName;
  final String seasonStatus;
  final String seasonStart; // yyyy-MM-dd
  final String seasonExpectedEnd;
  DeploymentContext({
    required this.farmName,
    this.farmLocation,
    required this.fieldName,
    this.soilType,
    required this.zoneName,
    required this.zoneType,
    required this.zoneAreaM2,
    this.cropName,
    this.varietyName,
    required this.seasonName,
    required this.seasonStatus,
    required this.seasonStart,
    required this.seasonExpectedEnd,
  });
  factory DeploymentContext.fromJson(Map<String, dynamic> j) =>
      DeploymentContext(
        farmName: '${j['farmName'] ?? ''}',
        farmLocation: j['farmLocation']?.toString(),
        fieldName: '${j['fieldName'] ?? ''}',
        soilType: j['soilType']?.toString(),
        zoneName: j['zoneName']?.toString() ?? '',
        zoneType: '${j['zoneType'] ?? ''}',
        zoneAreaM2: (j['zoneAreaM2'] as num?)?.toDouble() ?? 0,
        cropName: j['cropName']?.toString(),
        varietyName: j['varietyName']?.toString(),
        seasonName: '${j['seasonName'] ?? ''}',
        seasonStatus: '${j['seasonStatus'] ?? ''}',
        seasonStart: '${j['seasonStartDate'] ?? ''}',
        seasonExpectedEnd: '${j['seasonExpectedEndDate'] ?? ''}',
      );

  /// yyyy-MM-dd → dd/MM/yyyy (giữ nguyên nếu không đúng định dạng).
  static String vnDate(String iso) {
    final p = iso.split('-');
    return p.length == 3 && p[0].length == 4 ? '${p[2]}/${p[1]}/${p[0]}' : iso;
  }
}

class DeploymentRequest {
  final String requestId;
  final String farmId;
  final String zoneId;
  final String? technicianUserId;
  final String status;
  final List<String> requiredParameters;
  final String? ownerNotes;
  final String? failureCode;
  final String? failureDescription;
  final List<PlanItem> planItems;
  final List<EstimateItem> estimateItems;
  final String? estimateSnapshotJson;
  final DeploymentContext? context;
  final List<DeploymentSurvey> surveys;
  final List<DeploymentDecision> history;

  DeploymentRequest({
    required this.requestId,
    required this.farmId,
    required this.zoneId,
    this.technicianUserId,
    required this.status,
    required this.requiredParameters,
    this.ownerNotes,
    this.failureCode,
    this.failureDescription,
    required this.planItems,
    this.estimateItems = const [],
    this.estimateSnapshotJson,
    this.context,
    required this.surveys,
    required this.history,
  });

  factory DeploymentRequest.fromJson(Map<String, dynamic> j) =>
      DeploymentRequest(
        requestId: '${j['requestId']}',
        farmId: '${j['farmId']}',
        zoneId: '${j['zoneId']}',
        technicianUserId: j['technicianUserId']?.toString(),
        status: enumName(j['status'], deploymentStatuses),
        requiredParameters: _strings(j['requiredParameters']),
        ownerNotes: j['ownerNotes'] as String?,
        failureCode: j['failureCode'] as String?,
        failureDescription: j['failureDescription'] as String?,
        planItems: (j['planItems'] is List ? j['planItems'] as List : const [])
            .whereType<Map>()
            .map((e) => PlanItem.fromJson(Map<String, dynamic>.from(e)))
            .toList(),
        estimateItems:
            (j['estimateItems'] is List ? j['estimateItems'] as List : const [])
                .whereType<Map>()
                .map((e) => EstimateItem.fromJson(Map<String, dynamic>.from(e)))
                .toList(),
        estimateSnapshotJson: j['estimateSnapshotJson']?.toString(),
        context: j['context'] is Map
            ? DeploymentContext.fromJson(
                Map<String, dynamic>.from(j['context'] as Map),
              )
            : null,
        surveys: (j['surveys'] is List ? j['surveys'] as List : const [])
            .whereType<Map>()
            .map((e) => DeploymentSurvey.fromJson(Map<String, dynamic>.from(e)))
            .toList(),
        history:
            (j['decisionHistory'] is List
                    ? j['decisionHistory'] as List
                    : const [])
                .whereType<Map>()
                .map(
                  (e) =>
                      DeploymentDecision.fromJson(Map<String, dynamic>.from(e)),
                )
                .toList(),
      );

  /// Lần khảo sát mới nhất quyết định có được xác nhận kế hoạch hay không (backend vẫn kiểm tra lại).
  bool get latestSurveyFeasible =>
      surveys.isNotEmpty && surveys.last.isFeasible;
}

class ConnectionTest {
  final bool succeeded;
  final double? rssi;
  final double? snr;
  final int? latencyMs;
  final String observedAtUtc;
  final String? errorCode;
  final String? errorMessage;
  ConnectionTest({
    required this.succeeded,
    this.rssi,
    this.snr,
    this.latencyMs,
    required this.observedAtUtc,
    this.errorCode,
    this.errorMessage,
  });
  factory ConnectionTest.fromJson(Map<String, dynamic> j) => ConnectionTest(
    succeeded: j['succeeded'] == true,
    rssi: (j['rssi'] as num?)?.toDouble(),
    snr: (j['snr'] as num?)?.toDouble(),
    latencyMs: (j['roundTripLatencyMs'] as num?)?.toInt(),
    observedAtUtc: '${j['observedAtUtc'] ?? ''}',
    errorCode: j['errorCode'] as String?,
    errorMessage: j['errorMessage'] as String?,
  );
}

class IotDevice {
  final String deviceId;
  final String gatewayId;
  final String deploymentRequestId;
  final String? zoneId;
  final String? deviceModelId;
  final String hardwareAddress;
  final int? loraAddress;
  final String deviceType;
  final String status;
  final ConnectionTest? latestTest;
  IotDevice({
    required this.deviceId,
    required this.gatewayId,
    required this.deploymentRequestId,
    this.zoneId,
    this.deviceModelId,
    required this.hardwareAddress,
    this.loraAddress,
    required this.deviceType,
    required this.status,
    this.latestTest,
  });
  factory IotDevice.fromJson(Map<String, dynamic> j) => IotDevice(
    deviceId: '${j['deviceId'] ?? ''}',
    gatewayId: '${j['gatewayId'] ?? ''}',
    deploymentRequestId: '${j['deploymentRequestId'] ?? ''}',
    zoneId: j['zoneId']?.toString(),
    deviceModelId: j['deviceModelId']?.toString(),
    hardwareAddress: '${j['hardwareAddress'] ?? ''}',
    loraAddress: ((j['loRaAddress'] ?? j['loraAddress']) as num?)?.toInt(),
    deviceType: enumName(j['deviceType'], deviceTypes),
    status: enumName(j['status'], deviceStatuses),
    latestTest: j['latestConnectionTest'] is Map<String, dynamic>
        ? ConnectionTest.fromJson(
            j['latestConnectionTest'] as Map<String, dynamic>,
          )
        : null,
  );
}

class IotGateway {
  final String gatewayId;
  final String deploymentRequestId;
  final String macAddress;
  final String gatewaySerial;
  final String status;
  final String? farmName;

  IotGateway({
    required this.gatewayId,
    required this.deploymentRequestId,
    required this.macAddress,
    required this.gatewaySerial,
    required this.status,
    this.farmName,
  });

  factory IotGateway.fromJson(Map<String, dynamic> j) => IotGateway(
    gatewayId: '${j['gatewayId'] ?? ''}',
    deploymentRequestId: '${j['deploymentRequestId'] ?? ''}',
    macAddress: '${j['macAddress'] ?? ''}',
    gatewaySerial: '${j['gatewaySerial'] ?? ''}',
    status: '${j['status'] ?? ''}',
    farmName: j['farmName']?.toString(),
  );
}

class FirmwareJob {
  final String otaJobId;
  final String gatewayId;
  final String firmwareReleaseId;
  final String targetVersion;
  final String firmwareUrl;
  final String? artifactSha256;
  final String scheduledAtUtc;
  final String status;
  final String? commandId;
  final int attemptCount;
  final String? commandSentAtUtc;
  final String? startedAtUtc;
  final String? finishedAtUtc;
  final String? errorCode;
  final String? errorMessage;

  FirmwareJob({
    required this.otaJobId,
    required this.gatewayId,
    required this.firmwareReleaseId,
    required this.targetVersion,
    required this.firmwareUrl,
    this.artifactSha256,
    required this.scheduledAtUtc,
    required this.status,
    this.commandId,
    this.attemptCount = 0,
    this.commandSentAtUtc,
    this.startedAtUtc,
    this.finishedAtUtc,
    this.errorCode,
    this.errorMessage,
  });

  factory FirmwareJob.fromJson(Map<String, dynamic> j) => FirmwareJob(
    otaJobId: '${j['otaJobId'] ?? j['id'] ?? ''}',
    gatewayId: '${j['gatewayId'] ?? ''}',
    firmwareReleaseId: '${j['firmwareReleaseId'] ?? ''}',
    targetVersion: '${j['targetVersion'] ?? ''}',
    firmwareUrl: '${j['firmwareUrl'] ?? ''}',
    artifactSha256: j['artifactSha256'] as String?,
    scheduledAtUtc: '${j['scheduledAtUtc'] ?? ''}',
    status: '${j['status'] ?? ''}',
    commandId: j['commandId'] as String?,
    attemptCount: (j['attemptCount'] as num?)?.toInt() ?? 0,
    commandSentAtUtc: j['commandSentAtUtc'] as String?,
    startedAtUtc: j['startedAtUtc'] as String?,
    finishedAtUtc: j['finishedAtUtc'] as String?,
    errorCode: j['errorCode'] as String?,
    errorMessage: j['errorMessage'] as String?,
  );
}

class FirmwareRelease {
  final String id;
  final String hardwareTarget;
  final String version;
  final String protocolVersion;
  final String artifactUrl;
  final String? artifactSha256;
  final String? releaseNotes;
  final String status;
  final String? publishedAtUtc;

  FirmwareRelease({
    required this.id,
    required this.hardwareTarget,
    required this.version,
    required this.protocolVersion,
    required this.artifactUrl,
    this.artifactSha256,
    this.releaseNotes,
    required this.status,
    this.publishedAtUtc,
  });

  factory FirmwareRelease.fromJson(Map<String, dynamic> j) => FirmwareRelease(
    id: '${j['id'] ?? ''}',
    hardwareTarget: '${j['hardwareTarget'] ?? ''}',
    version: '${j['version'] ?? ''}',
    protocolVersion: '${j['protocolVersion'] ?? ''}',
    artifactUrl: '${j['artifactUrl'] ?? ''}',
    artifactSha256: j['artifactSha256'] as String?,
    releaseNotes: j['releaseNotes'] as String?,
    status: '${j['status'] ?? ''}',
    publishedAtUtc: j['publishedAtUtc'] as String?,
  );
}

class QuotationItem {
  final String? notes;
  final String code;
  final String name;
  final String category;
  final String unit;
  final int quantity;
  final double unitPrice;
  final double vatPercent;
  final double totalAmount;
  QuotationItem({
    this.notes,
    required this.code,
    required this.name,
    required this.category,
    required this.unit,
    required this.quantity,
    required this.unitPrice,
    required this.vatPercent,
    required this.totalAmount,
  });
  factory QuotationItem.fromJson(Map<String, dynamic> j) => QuotationItem(
    notes: j['notes'] as String?,
    code: '${j['code']}',
    name: '${j['name']}',
    category: '${j['category']}',
    unit: '${j['unit']}',
    quantity: (j['quantity'] as num?)?.toInt() ?? 1,
    unitPrice: _num(j['unitPrice']),
    vatPercent: _num(j['vatPercent']),
    totalAmount: _num(j['totalAmount']),
  );
}

class Quotation {
  final String? serviceRequestId;
  final String? technicianUserId;
  final DateTime? createdAtUtc;
  final double? vatPercent;
  final String id;
  final double subtotal;
  final double vatAmount;
  final double totalAmount;
  final double deposit30;
  final double remaining70;
  final String? notes;
  final String? contractTerms;
  final String status; // SentToOwner → SignedByOwner → Completed
  final List<QuotationItem> items;

  /// Mã và số tiền giảm máy chủ đã lưu cho báo giá này (null: không giảm).
  final String? discountCode;
  final double? discountAmount;
  final double? discountPercent;

  /// Gói dịch vụ của báo giá (mỗi Zone một gói); phí gói nằm trong [subtotal] và không chịu VAT.
  final String? contractPackageId;
  final String? contractPackageName;
  final double? packagePrice;

  /// Tỷ lệ cọc ĐÃ áp cho hợp đồng này, suy ra từ số tiền backend trả (cọc ÷ tổng). Hợp đồng chưa cọc theo tỷ lệ Admin hiện hành;
  /// hợp đồng đã cọc / đã nghiệm thu giữ số đã chốt nên nhãn không đổi khi Admin sửa tỷ lệ về sau.
  double get appliedDepositPercent {
    if (totalAmount <= 0 || deposit30 <= 0) {
      // Thiếu số tiền: báo giá chưa ký theo cấu hình hiện hành; báo giá đã ký / nghiệm thu dùng mặc định cố định
      // để nhãn không trôi theo cấu hình Admin.
      return status == 'SentToOwner'
          ? BusinessParameters.active.depositPercent
          : BusinessParameters.fallback.depositPercent;
    }
    final p = deposit30 / totalAmount * 100;
    return double.parse(p.toStringAsFixed(2));
  }

  String get depositLabel => BusinessParameters.pct(appliedDepositPercent);
  String get remainingLabel =>
      BusinessParameters.remainingOf(appliedDepositPercent);

  Quotation({
    this.serviceRequestId,
    this.technicianUserId,
    this.createdAtUtc,
    this.vatPercent,
    required this.id,
    required this.subtotal,
    required this.vatAmount,
    required this.totalAmount,
    required this.deposit30,
    required this.remaining70,
    this.notes,
    this.contractTerms,
    required this.status,
    required this.items,
    this.discountCode,
    this.discountAmount,
    this.discountPercent,
    this.contractPackageId,
    this.contractPackageName,
    this.packagePrice,
  });
  factory Quotation.fromJson(Map<String, dynamic> j) => Quotation(
    serviceRequestId: j['serviceRequestId'] as String?,
    technicianUserId: j['technicianUserId'] as String?,
    createdAtUtc: DateTime.tryParse('${j['createdAtUtc'] ?? ''}'),
    vatPercent: (j['vatPercent'] as num?)?.toDouble(),
    id: '${j['id']}',
    subtotal: _num(j['subtotal']),
    vatAmount: _num(j['vatAmount']),
    totalAmount: _num(j['totalAmount']),
    deposit30: _num(j['deposit30Percent']),
    remaining70: _num(j['remaining70Percent']),
    notes: j['notes'] as String?,
    contractTerms: j['contractTerms'] as String?,
    status: '${j['status']}',
    items: (j['items'] is List ? j['items'] as List : const [])
        .whereType<Map>()
        .map((e) => QuotationItem.fromJson(Map<String, dynamic>.from(e)))
        .toList(),
    discountCode: j['discountCode'] as String?,
    discountAmount: (j['discountAmount'] as num?)?.toDouble(),
    discountPercent: (j['discountPercent'] as num?)?.toDouble(),
    contractPackageId: j['contractPackageId'] as String?,
    contractPackageName: j['contractPackageName'] as String?,
    packagePrice: (j['packagePrice'] as num?)?.toDouble(),
  );
}

class ServicePayment {
  final String paymentStage;
  final double amount;
  final String paymentMethod;
  final String? transactionReference;
  final String signerFullName;
  final String status;
  final String? paidAtUtc;
  ServicePayment({
    required this.paymentStage,
    required this.amount,
    required this.paymentMethod,
    this.transactionReference,
    required this.signerFullName,
    required this.status,
    this.paidAtUtc,
  });
  factory ServicePayment.fromJson(Map<String, dynamic> j) => ServicePayment(
    paymentStage: '${j['paymentStage']}',
    amount: _num(j['amount']),
    paymentMethod: '${j['paymentMethod']}',
    transactionReference: j['transactionReference'] as String?,
    signerFullName: '${j['signerFullName']}',
    status: '${j['status']}',
    paidAtUtc: j['paidAtUtc'] as String?,
  );
}
