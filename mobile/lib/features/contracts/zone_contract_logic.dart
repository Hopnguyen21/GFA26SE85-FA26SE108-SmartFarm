// Quy tắc kiểm tra form hợp đồng thuê Zone (thuần Dart để kiểm thử). Khớp CreateZoneContractCommand của backend:
// bên thuê bắt buộc, ngày kết thúc sau ngày bắt đầu, tiền không âm, chiết khấu 0–50%.
// Giá trị chính thức (tổng, VAT/chiết khấu tự động, tiền cọc mặc định 30%) do backend tính; app chỉ ước tính.
import '../../core/models/iot_deployment.dart';
import '../../core/models/models.dart';
import '../support/service_board_logic.dart' show effectiveQuotationStatus;

/// Số tháng giống cách backend tính: chênh lệch năm*12 + tháng, tối thiểu 1.
int contractMonthsBetween(DateTime start, DateTime end) {
  final m = (end.year - start.year) * 12 + end.month - start.month;
  return m < 1 ? 1 : m;
}

/// Zone phải thuộc đúng Farm của hợp đồng (backend từ chối Zone ngoài tenant/farm).
bool zoneBelongsToFarm({required String zoneFarmId, required String farmId}) =>
    zoneFarmId.isNotEmpty && zoneFarmId.toLowerCase() == farmId.toLowerCase();

String? validateZoneContractInput({
  required bool canCreateContract,
  required bool zoneInSelectedFarm,
  required String lesseeName,
  String? lesseePhone,
  String? lesseeIdentity,
  required double? monthlyRent,
  required DateTime start,
  required DateTime end,
  String? discountPercentText,
  String? depositText,
  double? depositValue,
}) {
  if (!canCreateContract) {
    return 'Chỉ kỹ thuật viên hoặc quản trị viên mới được lập hợp đồng Zone.';
  }
  if (!zoneInSelectedFarm)
    return 'Zone được chọn không thuộc trang trại đang chọn.';
  if (lesseeName.trim().length < 2)
    return 'Nhập tên bên ký hợp đồng (ít nhất 2 ký tự).';
  final phone = (lesseePhone ?? '').replaceAll(RegExp(r'[\s.\-]'), '');
  if (phone.isNotEmpty && !RegExp(r'^\+?\d{9,12}$').hasMatch(phone)) {
    return 'Số điện thoại không hợp lệ (9–12 chữ số).';
  }
  final id = (lesseeIdentity ?? '').replaceAll(RegExp(r'\s'), '');
  if (id.isNotEmpty && !RegExp(r'^\d{9}$|^\d{12}$').hasMatch(id)) {
    return 'Số CCCD/CMND phải gồm 9 hoặc 12 chữ số.';
  }
  if (monthlyRent == null || monthlyRent <= 0)
    return 'Nhập giá trị hợp đồng mỗi tháng (lớn hơn 0).';
  if (!end.isAfter(start)) return 'Ngày kết thúc phải sau ngày bắt đầu.';
  final dText = (discountPercentText ?? '').trim();
  if (dText.isNotEmpty) {
    final d = double.tryParse(dText.replaceAll(',', '.'));
    if (d == null || d < 0 || d > 50) return 'Chiết khấu phải từ 0 đến 50%.';
  }
  if ((depositText ?? '').trim().isNotEmpty) {
    if (depositValue == null || depositValue < 0)
      return 'Tiền cọc không hợp lệ.';
    // Cọc không được vượt tổng giá trị trước chiết khấu (ước tính) — tránh nhập nhầm thừa số 0.
    final rawTotal = monthlyRent * contractMonthsBetween(start, end);
    if (depositValue > rawTotal) {
      return 'Tiền cọc vượt tổng giá trị ước tính của hợp đồng. Kiểm tra lại số tiền.';
    }
  }
  return null;
}

/// Hợp đồng chính cùng các hợp đồng bổ sung của nó (mua thêm thiết bị khi hợp đồng chính còn hạn).
class ContractGroup {
  final ZoneContractModel main;
  final List<ZoneContractModel> supplements;
  const ContractGroup(this.main, this.supplements);
}

/// Gom danh sách phẳng thành nhóm: hợp đồng có `parentContractId` trỏ tới một hợp đồng CHƯA bị thay thế (khác `Renewed`)
/// và có trong danh sách thì là hợp đồng bổ sung của nó; hợp đồng gia hạn (cha đã `Renewed`) hoặc không thấy cha thì đứng riêng.
/// Giữ thứ tự gốc của hợp đồng chính; hợp đồng bổ sung xếp theo thứ tự xuất hiện.
List<ContractGroup> groupContractsWithSupplements(
  List<ZoneContractModel> contracts,
) {
  final byId = {for (final c in contracts) c.id: c};
  bool isSupplement(ZoneContractModel c) {
    final p = c.parentContractId == null ? null : byId[c.parentContractId];
    return p != null && p.id != c.id && p.status != 'Renewed';
  }

  final children = <String, List<ZoneContractModel>>{};
  for (final c in contracts.where(isSupplement)) {
    children.putIfAbsent(c.parentContractId!, () => []).add(c);
  }
  return [
    for (final c in contracts.where((c) => !isSupplement(c)))
      ContractGroup(c, children[c.id] ?? const []),
  ];
}

/// Phân tách hợp đồng hiện tại và lịch sử hợp đồng cũ theo từng Zone (giống quy tắc trên Web):
/// - Mỗi Zone chọn hợp đồng đầu tiên còn hiệu lực theo trạng thái và ngày kết thúc.
/// - Các hợp đồng bổ sung gắn với hợp đồng hiện tại đi cùng mục hiện tại.
/// - Các hợp đồng còn lại của Zone (cũ, đã thay thế `Renewed`, hết hạn `Expired`, chấm dứt `Terminated`)
///   nằm ở mục lịch sử.
class ContractSplit {
  final List<ZoneContractModel> current;
  final List<ZoneContractModel> historical;
  const ContractSplit({required this.current, required this.historical});
}

ContractSplit splitCurrentAndHistoricalContracts(
  List<ZoneContractModel> contracts, {
  DateTime? now,
}) {
  if (contracts.isEmpty) {
    return const ContractSplit(current: [], historical: []);
  }
  final byZone = <String, List<ZoneContractModel>>{};
  for (final c in contracts) {
    final key = c.zoneId.trim().isEmpty ? c.id : c.zoneId.toLowerCase();
    byZone.putIfAbsent(key, () => []).add(c);
  }
  final currentIds = <String>{};
  for (final list in byZone.values) {
    final picked = list.where((c) => c.isInEffect(now: now)).firstOrNull;
    if (picked != null) currentIds.add(picked.id);
  }
  // Giữ hợp đồng bổ sung (có parentContractId là hợp đồng hiện tại chưa Renewed) ở nhóm hiện tại.
  final byId = {for (final c in contracts) c.id: c};
  for (final c in contracts) {
    final parentId = c.parentContractId;
    if (parentId != null &&
        c.isInEffect(now: now) &&
        currentIds.contains(parentId) &&
        byId[parentId]?.status != 'Renewed') {
      currentIds.add(c.id);
    }
  }
  return ContractSplit(
    current: [
      for (final c in contracts)
        if (currentIds.contains(c.id)) c,
    ],
    historical: [
      for (final c in contracts)
        if (!currentIds.contains(c.id)) c,
    ],
  );
}

typedef ServiceQuotationEntry = ({
  Map<String, dynamic> request,
  Quotation quote,
});

/// Kết quả phân tách hợp đồng cho tab "Hợp đồng & Hỗ trợ" của một Zone (khớp logic Web `FarmsPage.tsx` + `zoneContractService.getAllContracts`).
class ZoneContractSectionData {
  final ZoneContractModel? active;

  /// True nếu [active] được tổng hợp từ báo giá đã ký/xác nhận chưa có dòng trong `ZoneContracts`.
  final bool activeIsFromQuotation;

  /// Phiếu yêu cầu nguồn nếu [active] tổng hợp từ báo giá.
  final Map<String, dynamic>? activeSourceRequest;

  /// Các hợp đồng cũ/bị thay thế của Zone (không bao gồm [active]).
  final List<ZoneContractModel> historical;

  /// Chỉ gồm báo giá CHƯA ký / chưa xác nhận cọc.
  final List<ServiceQuotationEntry> pendingQuotes;

  const ZoneContractSectionData({
    required this.active,
    this.activeIsFromQuotation = false,
    this.activeSourceRequest,
    required this.historical,
    required this.pendingQuotes,
  });
}

/// Mã hợp đồng sinh từ báo giá (khớp Web: `HD-SR-${id.substring(0, 8).toUpperCase()}`).
String quotationContractCode(Quotation quote) => quote.id.length >= 8
    ? 'HD-SR-${quote.id.substring(0, 8).toUpperCase()}'
    : 'Báo giá lắp đặt';

/// Số tháng thời hạn của hợp đồng từ [startDate] đến [endDate] (tối thiểu 1 nếu ngày hợp lệ; null nếu thiếu).
int? contractDurationMonths(String startDate, String endDate) {
  final s = DateTime.tryParse(startDate);
  final e = DateTime.tryParse(endDate);
  if (s == null || e == null) return null;
  return contractMonthsBetween(s, e);
}

/// Kiểm tra một hợp đồng đã ký thành công (khớp Web `FarmsPage.tsx:isContractSignedSuccessfully`).
bool isContractSigned(ZoneContractModel c) {
  final st = c.status.toLowerCase();
  if (st == 'pending' ||
      st == 'draft' ||
      st == 'chờ ký' ||
      st == 'chờ đặt cọc') {
    return false;
  }
  final hasSigned = (c.signedAtUtc ?? '').trim().isNotEmpty;
  final signedStatus = const {
    'active',
    'expiringsoon',
    'expired',
    'renewed',
    'terminated',
  }.contains(st);
  return hasSigned || signedStatus;
}

bool _isSignedOrConfirmedQuotation(
  Quotation quote,
  Map<String, dynamic> request,
) {
  final status = effectiveQuotationStatus(quote.status, request);
  if (const {
    'Confirmed',
    'SignedByOwner',
    'DepositPaid',
    'Completed',
  }.contains(status)) {
    return true;
  }
  return request['isContractSigned'] == true ||
      request['isDepositPaid'] == true ||
      request['isFullyPaid'] == true;
}

String _ymdDate(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

DateTime _addMonthsSafe(DateTime base, int months) {
  final y = base.year + ((base.month - 1 + months) ~/ 12);
  final m = ((base.month - 1 + months) % 12) + 1;
  final lastDay = DateTime(y, m + 1, 0).day;
  return DateTime(y, m, base.day > lastDay ? lastDay : base.day);
}

ZoneContractModel _contractFromSignedQuotation(
  ServiceQuotationEntry entry,
  ZoneModel zone,
  DateTime now,
) {
  final q = entry.quote;
  final req = entry.request;
  // Khớp Web `zoneContractService.getAllContracts`: ngày bắt đầu là phần ngày của chuỗi `createdAtUtc`
  // (QuotationView của backend không có `updatedAtUtc`, nên `signedAtByOwner` của Web cũng rơi về `createdAtUtc`),
  // không đổi sang giờ địa phương; số ngày còn lại = round((0h UTC ngày kết thúc − hiện tại) / 1 ngày).
  final startDt = q.createdAtUtc ?? now.toUtc();
  final startDay = DateTime(startDt.year, startDt.month, startDt.day);
  final endDay = _addMonthsSafe(startDay, 12);
  final endUtc = DateTime.utc(endDay.year, endDay.month, endDay.day);
  final daysRemaining =
      (endUtc.difference(now.toUtc()).inMilliseconds /
              Duration.millisecondsPerDay)
          .round();
  final warningDays = BusinessParameters.active.contractExpiryWarningDays
      .round();
  final status = daysRemaining < 0
      ? 'Expired'
      : daysRemaining <= warningDays
      ? 'ExpiringSoon'
      : 'Active';
  final statusText = daysRemaining < 0
      ? 'ĐÃ HẾT HẠN'
      : daysRemaining <= warningDays
      ? 'Sắp hết hạn (còn $daysRemaining ngày)'
      : 'ĐANG HOẠT ĐỘNG';

  final rawCrop = zone.currentCrop.trim();
  final crop = (rawCrop.isEmpty || rawCrop.startsWith('Chưa gán'))
      ? 'Chưa ghi nhận'
      : rawCrop;

  final vatPct = (q.vatPercent != null && q.vatPercent! > 0)
      ? q.vatPercent!
      : (q.vatAmount > 0 && q.subtotal > 0
            ? double.parse((q.vatAmount / q.subtotal * 100).toStringAsFixed(2))
            : 0.0);

  final lesseeName = '${req['ownerName'] ?? req['createdByOwnerName'] ?? ''}'
      .trim();
  final lesseePhone = '${req['ownerPhone'] ?? ''}'.trim();
  final farmName = '${req['farmName'] ?? ''}'.trim();

  return ZoneContractModel(
    id: q.id,
    tenantId: '${req['tenantId'] ?? ''}',
    farmId: zone.farmId,
    farmName: farmName.isNotEmpty ? farmName : 'Trang trại',
    zoneId: zone.zoneId,
    zoneName: zone.name,
    contractPackageId: q.contractPackageId,
    contractPackageName: q.contractPackageName,
    contractNumber: quotationContractCode(q),
    cropType: crop,
    monthlyRentVnd: 0,
    depositVnd: q.deposit30,
    totalContractValueVnd: q.totalAmount,
    startDate: _ymdDate(startDay),
    endDate: _ymdDate(endDay),
    status: status,
    statusText: statusText,
    daysRemaining: daysRemaining,
    lesseeName: lesseeName.isNotEmpty ? lesseeName : 'Chủ Trang Trại',
    lesseePhone: lesseePhone.isNotEmpty ? lesseePhone : null,
    specialTerms: q.contractTerms,
    notes: q.notes,
    signedAtUtc: (q.createdAtUtc ?? now).toUtc().toIso8601String(),
    createdAt: (q.createdAtUtc ?? now).toUtc().toIso8601String(),
    subtotalVnd: q.subtotal,
    discountPercent: q.discountPercent ?? 0,
    discountVnd: q.discountAmount ?? 0,
    vatPercent: vatPct,
    vatAmountVnd: q.vatAmount,
    equipment: [
      for (final item in q.items)
        ZoneContractEquipmentModel(
          code: item.code,
          name: item.name,
          category: item.category,
          unit: item.unit,
          quantity: item.quantity,
          unitPrice: item.unitPrice,
        ),
    ],
  );
}

/// Hợp nhất danh sách hợp đồng từ `/zones/{zoneId}/contracts` và báo giá đã ký/xác nhận từ `/service-requests`,
/// chọn 1 hợp đồng đang áp dụng và đưa phần còn lại vào lịch sử (khớp Web, sửa lỗi hiển thị VAT/thời hạn/nhãn của Web).
ZoneContractSectionData resolveZoneContractsSection({
  required List<ZoneContractModel> contracts,
  required List<ServiceQuotationEntry> serviceQuotations,
  required ZoneModel zone,
  DateTime? now,
}) {
  final clock = now ?? DateTime.now();
  final merged = <ZoneContractModel>[
    for (final c in contracts)
      if (isContractSigned(c)) c,
  ];
  final syntheticById = <String, Map<String, dynamic>>{};
  final pending = <ServiceQuotationEntry>[];

  for (final entry in serviceQuotations) {
    final code = quotationContractCode(entry.quote);
    final existsInApi = merged.any(
      (c) =>
          c.contractNumber.toUpperCase() == code.toUpperCase() ||
          c.id == entry.quote.id,
    );
    if (_isSignedOrConfirmedQuotation(entry.quote, entry.request)) {
      if (!existsInApi) {
        final synth = _contractFromSignedQuotation(entry, zone, clock);
        merged.insert(0, synth);
        syntheticById[synth.id] = entry.request;
      }
    } else if (!existsInApi) {
      pending.add(entry);
    }
  }

  if (merged.isEmpty) {
    return ZoneContractSectionData(
      active: null,
      historical: const [],
      pendingQuotes: pending,
    );
  }

  // Sắp xếp theo thời điểm ký/tạo mới nhất (giảm dần) để hợp đồng mới nghiệm thu/ký gần nhất luôn đứng đầu,
  // tránh báo giá cũ tổng hợp che mất hợp đồng thật mới hơn.
  int contractSortMs(ZoneContractModel c) {
    final dt =
        DateTime.tryParse(c.signedAtUtc ?? '') ??
        DateTime.tryParse(c.createdAt) ??
        DateTime.tryParse(c.startDate);
    return dt?.millisecondsSinceEpoch ?? 0;
  }

  merged.sort((a, b) => contractSortMs(b).compareTo(contractSortMs(a)));

  final active = merged.where((c) => c.isInEffect(now: clock)).firstOrNull;

  final historical = merged.where((c) => c.id != active?.id).toList();
  return ZoneContractSectionData(
    active: active,
    activeIsFromQuotation: syntheticById.containsKey(active?.id),
    activeSourceRequest: syntheticById[active?.id],
    historical: historical,
    pendingQuotes: pending,
  );
}
