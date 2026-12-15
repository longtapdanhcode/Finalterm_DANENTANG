import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:field_inventory_edge_ai/features/damage_assessment/data/sample_repair_rates.dart';
import 'package:field_inventory_edge_ai/features/damage_assessment/domain/damage_calculator.dart';
import 'package:field_inventory_edge_ai/features/damage_assessment/domain/entities/damage_enums.dart';
import 'package:field_inventory_edge_ai/features/damage_assessment/domain/entities/repair_rate.dart';
import 'package:field_inventory_edge_ai/features/damage_assessment/domain/entities/surface_assessment.dart';
import 'package:field_inventory_edge_ai/features/offline_audit/data/evidence_photo_store.dart';
import 'package:field_inventory_edge_ai/features/offline_audit/data/models/audit_record_model.dart';
import 'package:field_inventory_edge_ai/features/offline_audit/domain/entities/audit_condition.dart';
import 'package:field_inventory_edge_ai/features/offline_audit/presentation/controllers/audit_records_provider.dart';
import 'package:field_inventory_edge_ai/features/offline_audit/presentation/records_query.dart';
import 'package:field_inventory_edge_ai/features/offline_audit/presentation/screens/record_detail_screen.dart';
import 'package:field_inventory_edge_ai/features/offline_audit/presentation/screens/records_screen.dart';

import '../../helpers/evidence_fakes.dart';

const _calc = DamageCalculator(
  RepairRateTable(sampleRepairRates, source: RepairRateSource.sample),
);

/// Phiếu đã ký, bong sơn [m2] m² trên tường 21,6 m².
AuditRecordModel _rec(
  int id,
  DateTime t, {
  double m2 = 0,
  String area = 'Nhà A',
  String code = 'A-01',
  bool draft = false,
  bool synced = true,
}) {
  final r = AuditRecordModel(id)
    ..scanCode = code
    ..assetName = 'Bề mặt $id'
    ..area = area
    ..location = 'Phòng $id'
    ..timestamp = t
    ..isSynced = synced;
  if (!draft) r.signatureUrl = 'cloud:$id';
  final a = _calc.assess(
    material: SurfaceMaterial.paintedWall,
    surfaceAreaM2: 21.6,
    measurements: [
      if (m2 > 0)
        DamageMeasurement(type: DamageType.peelingPaint, quantity: m2),
    ],
  );
  r
    ..applyAssessment(a)
    ..condition = conditionForAssessment(a).code;
  return r;
}

final _now = DateTime(2026, 12, 15, 16);

final _records = [
  _rec(1, DateTime(2026, 11, 27, 9), m2: 5), // Nặng 750.000
  _rec(2, DateTime(2026, 11, 29, 10), m2: 1.5, area: 'Nhà B'), // Vừa 135.000
  _rec(3, DateTime(2026, 12, 10, 8), m2: 0.5), // Nhẹ 30.000
  _rec(4, DateTime(2026, 12, 15, 14, 55), m2: 2, synced: false), // Vừa 180.000
  _rec(5, DateTime(2026, 12, 15, 15, 30), draft: true, code: 'B-02'),
];

List<int> _ids(RecordQuery q) =>
    q.apply(_records, codeOf: recordCode, now: _now).map((r) => r.id).toList();

void main() {
  group('Lọc theo thời gian', () {
    test('Mặc định: tất cả, mới nhất trước', () {
      expect(_ids(const RecordQuery()), [5, 4, 3, 2, 1]);
      expect(_ids(const RecordQuery(newestFirst: false)), [1, 2, 3, 4, 5]);
    });

    test('Hôm nay, 7 ngày qua, tháng này', () {
      expect(_ids(const RecordQuery(period: RecordPeriod.today)), [5, 4]);
      expect(_ids(const RecordQuery(period: RecordPeriod.last7Days)), [
        5,
        4,
        3,
      ]);
      expect(_ids(const RecordQuery(period: RecordPeriod.thisMonth)), [
        5,
        4,
        3,
      ]);
    });

    test('Chọn tháng 11/2026', () {
      expect(
        _ids(
          RecordQuery(period: RecordPeriod.month, month: DateTime(2026, 11)),
        ),
        [2, 1],
      );
    });

    test('Khoảng ngày tính cả hai đầu', () {
      expect(
        _ids(
          RecordQuery(
            period: RecordPeriod.range,
            range: DateTimeRange(
              start: DateTime(2026, 11, 29),
              end: DateTime(2026, 12, 10),
            ),
          ),
        ),
        [3, 2],
      );
    });
  });

  test('Lọc theo trạng thái, tòa nhà, tình trạng, mức hư hỏng, từ khoá', () {
    expect(_ids(const RecordQuery(status: RecordStatusFilter.drafts)), [5]);
    expect(_ids(const RecordQuery(status: RecordStatusFilter.pending)), [4]);
    expect(_ids(const RecordQuery(area: 'Nhà B')), [2]);
    expect(_ids(const RecordQuery(condition: AuditCondition.damaged)), [1]);
    expect(_ids(const RecordQuery(severity: RecordSeverityFilter.moderate)), [
      4,
      2,
    ]);
    expect(_ids(const RecordQuery(severity: RecordSeverityFilter.none)), [5]);
    expect(_ids(const RecordQuery(text: 'b-02')), [5]);
    expect(_ids(const RecordQuery(text: 'KK-2026-003')), [3]);
  });

  test('Nhóm theo tháng → ngày kèm số phiếu và tổng chi phí', () {
    final sorted = const RecordQuery().apply(
      _records,
      codeOf: recordCode,
      now: _now,
    );
    final groups = groupRecordsByMonthDay(sorted);
    expect(groups.map((g) => g.month), [
      DateTime(2026, 12),
      DateTime(2026, 11),
    ]);
    final dec = groups.first;
    expect(dec.days.map((d) => d.day), [
      DateTime(2026, 12, 15),
      DateTime(2026, 12, 10),
    ]);
    // Bản nháp có trong số phiếu nhưng không cộng tiền.
    expect(dec.days.first.totals.count, 2);
    expect(dec.days.first.totals.cost, 180000);
    expect(dec.totals.cost, 210000);
    expect(groups.last.totals.cost, 885000);

    final all = RecordTotals.of(sorted);
    expect(all.severe, 1);
    expect(all.moderate, 2);
    expect(all.light, 1);
    expect(all.drafts, 1);
    expect(all.pending, 1);
  });

  test('Danh sách tháng có phiếu và nhãn ngày', () {
    expect(monthsWithRecords(_records), [
      (DateTime(2026, 12), 3),
      (DateTime(2026, 11), 2),
    ]);
    expect(areasOf(_records), ['Nhà A', 'Nhà B']);
    expect(
      dayHeading(DateTime(2026, 12, 15), now: _now),
      'Hôm nay, 15/12/2026',
    );
    expect(
      dayHeading(DateTime(2026, 12, 14), now: _now),
      'Hôm qua, 14/12/2026',
    );
    expect(
      dayHeading(DateTime(2026, 12, 10), now: _now),
      'Thứ Năm, 10/12/2026',
    );
  });

  testWidgets('Trang Phiếu đã lập: nhóm theo tháng, lọc theo tháng, xoá lọc', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(420, 4000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          auditRecordsProvider.overrideWith((ref) => Stream.value(_records)),
          evidencePhotoStoreProvider.overrideWithValue(
            MemoryEvidencePhotoStore(),
          ),
        ],
        child: const MaterialApp(home: Scaffold(body: RecordsScreen())),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Tháng 12/2026'), findsOneWidget);
    expect(find.text('Tháng 11/2026'), findsOneWidget);
    expect(find.text('3 phiếu · 210.000 đ'), findsOneWidget);
    expect(find.text('2 phiếu · 885.000 đ'), findsWidgets);
    expect(find.byKey(const Key('summary-cost')), findsOneWidget);
    expect(find.text('1.095.000 đ'), findsOneWidget);

    await tester.tap(find.byKey(const Key('period-month')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Tháng 11/2026  (2 phiếu)'));
    await tester.pumpAndSettle();
    expect(find.text('Tháng 12/2026'), findsNothing);
    expect(find.text('Bề mặt 1'), findsOneWidget);
    expect(find.text('Bề mặt 4'), findsNothing);

    await tester.tap(find.byKey(const Key('reset-filters')));
    await tester.pumpAndSettle();
    expect(find.text('Bề mặt 4'), findsOneWidget);
  });
}
