import 'package:flutter_test/flutter_test.dart';
import 'package:smartfarm_mobile/core/models/iot_deployment.dart';
import 'package:smartfarm_mobile/core/models/models.dart'
    show ZoneContractModel, ZoneModel;
import 'package:smartfarm_mobile/features/contracts/zone_contract_logic.dart';

ZoneContractModel _c(
  String id,
  String status, {
  String? parent,
  String zoneId = 'z1',
}) => ZoneContractModel.fromJson({
  'id': id,
  'zoneId': zoneId,
  'contractNumber': 'HD-$id',
  'status': status,
  'parentContractId': parent,
});

void main() {
  test(
    'hợp đồng bổ sung được gom dưới hợp đồng chính còn hiệu lực, giữ thứ tự',
    () {
      final g = groupContractsWithSupplements([
        _c('A', 'Active'),
        _c('S1', 'Active', parent: 'A'),
        _c('B', 'Active'),
        _c('S2', 'Active', parent: 'A'),
      ]);
      expect(g.map((e) => e.main.id), ['A', 'B']);
      expect(g[0].supplements.map((e) => e.id), ['S1', 'S2']);
      expect(g[1].supplements, isEmpty);
    },
  );

  test(
    'hợp đồng gia hạn (cha đã Renewed) hoặc không thấy cha thì đứng riêng',
    () {
      final g = groupContractsWithSupplements([
        _c('OLD', 'Renewed'),
        _c('NEW', 'Active', parent: 'OLD'),
        _c('ORPHAN', 'Active', parent: 'MISSING'),
      ]);
      expect(g.map((e) => e.main.id), ['OLD', 'NEW', 'ORPHAN']);
      expect(g.every((e) => e.supplements.isEmpty), isTrue);
    },
  );

  test('không có hợp đồng nào: danh sách rỗng', () {
    expect(groupContractsWithSupplements(const []), isEmpty);
  });

  test('tách hợp đồng hiện tại và lịch sử cũ theo từng Zone giống Web', () {
    final split = splitCurrentAndHistoricalContracts([
      _c('Z1-NEW', 'Active', zoneId: 'z1'),
      _c('Z1-SUP', 'Active', parent: 'Z1-NEW', zoneId: 'z1'),
      _c('Z1-OLD', 'Renewed', zoneId: 'z1'),
      _c('Z1-EXP', 'Expired', zoneId: 'z1'),
      _c('Z2-EXP1', 'Expired', zoneId: 'z2'),
      _c('Z2-EXP2', 'Terminated', zoneId: 'z2'),
    ]);
    expect(split.current.map((e) => e.id), ['Z1-NEW', 'Z1-SUP']);
    expect(split.historical.map((e) => e.id), [
      'Z1-OLD',
      'Z1-EXP',
      'Z2-EXP1',
      'Z2-EXP2',
    ]);
  });

  ZoneModel makeZone() => ZoneModel.fromJson({
    'zoneId': '32000000-0000-0000-0000-000000000001',
    'farmId': '30000000-0000-0000-0000-000000000001',
    'name': 'Phân Khu 1 - Nhà Màng Dưa Leo Baby',
    'currentCrop': 'Dưa leo Baby',
    'areaM2': 2500,
  });

  test(
    'khớp Web trên dữ liệu seed: HD-SR-82000000 là hợp đồng đang áp dụng, HD-ZONE-01-2026 vào lịch sử, VAT đúng 8% và cây trồng thật',
    () {
      final zone = makeZone();
      final zoneContract = ZoneContractModel.fromJson({
        'id': 'c-zone-1',
        'zoneId': zone.zoneId,
        'contractNumber': 'HD-ZONE-01-2026',
        'status': 'Active',
        'statusText': 'Còn hiệu lực',
        'startDate': '2026-10-16',
        'endDate': '2027-10-16',
        'totalContractValueVnd': 60000000,
        'depositVnd': 18000000,
        'lesseeName': 'Nguyễn Văn Chủ',
        'cropType': 'Dưa leo Baby',
        'daysRemaining': 314,
      });
      final quote = Quotation(
        id: '82000000-0000-0000-0000-000000000001',
        createdAtUtc: DateTime.utc(2026, 11, 15, 8, 39),
        subtotal: 5000000,
        vatPercent: 8,
        vatAmount: 400000,
        totalAmount: 5400000,
        deposit30: 1620000,
        remaining70: 3780000,
        status: 'Confirmed',
        items: [
          QuotationItem(
            code: 'NODE-ENV-4IN1',
            name: 'Node Cảm Biến Môi Trường',
            category: 'SensorNode',
            unit: 'Bộ',
            quantity: 1,
            unitPrice: 1800000,
            vatPercent: 8,
            totalAmount: 1944000,
          ),
        ],
      );

      final resolved = resolveZoneContractsSection(
        contracts: [zoneContract],
        serviceQuotations: [
          (
            request: {
              'id': '80000000-0000-0000-0000-000000000001',
              'ownerName': 'Nguyễn Văn Chủ (Farm Owner)',
              'farmName': 'Trang Trại Công Nghệ Cao Đà Lạt Eco',
            },
            quote: quote,
          ),
        ],
        zone: zone,
        now: DateTime(2026, 12, 6),
      );

      expect(resolved.active, isNotNull);
      expect(resolved.active!.contractNumber, 'HD-SR-82000000');
      expect(resolved.active!.totalContractValueVnd, 5400000);
      expect(resolved.active!.depositVnd, 1620000);
      expect(resolved.active!.vatPercent, 8);
      expect(resolved.active!.vatAmountVnd, 400000);
      expect(resolved.active!.cropType, 'Dưa leo Baby');
      expect(
        contractDurationMonths(
          resolved.active!.startDate,
          resolved.active!.endDate,
        ),
        12,
      );
      expect(resolved.pendingQuotes, isEmpty);
      expect(resolved.historical.map((c) => c.contractNumber), [
        'HD-ZONE-01-2026',
      ]);
    },
  );

  test('Zone không có hợp đồng và không có báo giá', () {
    final resolved = resolveZoneContractsSection(
      contracts: const [],
      serviceQuotations: const [],
      zone: makeZone(),
    );
    expect(resolved.active, isNull);
    expect(resolved.historical, isEmpty);
    expect(resolved.pendingQuotes, isEmpty);
  });

  test('hợp đồng đã quá ngày kết thúc chỉ xuất hiện trong lịch sử', () {
    final zone = makeZone();
    final stale = ZoneContractModel.fromJson({
      'id': 'stale',
      'zoneId': zone.zoneId,
      'status': 'Active',
      'endDate': '2026-12-05',
    });
    final resolved = resolveZoneContractsSection(
      contracts: [
        stale,
        _c('closed', 'Terminated', zoneId: zone.zoneId),
      ],
      serviceQuotations: const [],
      zone: zone,
      now: DateTime(2026, 12, 6),
    );
    expect(resolved.active, isNull);
    expect(resolved.historical.map((c) => c.id), ['stale', 'closed']);
  });

  test('Zone chỉ có báo giá chưa ký (SentToOwner) thì ở mục chờ xử lý', () {
    final quote = Quotation(
      id: '99000000-0000-0000-0000-000000000001',
      subtotal: 2000000,
      vatPercent: 8,
      vatAmount: 160000,
      totalAmount: 2160000,
      deposit30: 648000,
      remaining70: 1512000,
      status: 'SentToOwner',
      items: const [],
    );
    final resolved = resolveZoneContractsSection(
      contracts: const [],
      serviceQuotations: [
        (request: {'id': 'sr-99', 'status': 'InProgress'}, quote: quote),
      ],
      zone: makeZone(),
    );
    expect(resolved.active, isNull);
    expect(resolved.historical, isEmpty);
    expect(resolved.pendingQuotes.length, 1);
    expect(
      quotationContractCode(resolved.pendingQuotes.first.quote),
      'HD-SR-99000000',
    );
  });

  test(
    'ngày bắt đầu HD-SR lấy phần ngày UTC của createdAtUtc như Web (không đổi sang giờ VN)',
    () {
      final quote = Quotation(
        id: '82000000-0000-0000-0000-000000000001',
        // 15/11 20:00 UTC = 16/11 03:00 giờ VN; Web vẫn hiển thị 2026-11-15.
        createdAtUtc: DateTime.utc(2026, 11, 15, 20),
        subtotal: 5000000,
        vatPercent: 8,
        vatAmount: 400000,
        totalAmount: 5400000,
        deposit30: 1620000,
        remaining70: 3780000,
        status: 'SignedByOwner',
        items: const [],
      );
      final resolved = resolveZoneContractsSection(
        contracts: const [],
        serviceQuotations: [
          (request: {'id': 'sr-82'}, quote: quote),
        ],
        zone: makeZone(),
        now: DateTime.utc(2026, 12, 6, 15, 30),
      );
      expect(resolved.active!.startDate, '2026-11-15');
      expect(resolved.active!.endDate, '2027-11-15');
      // Web: Math.round((2027-11-15T00:00Z − 2026-12-06T15:30Z) / 1 ngày) = 343.
      expect(resolved.active!.daysRemaining, 343);
      expect(resolved.active!.status, 'Active');
    },
  );
}
