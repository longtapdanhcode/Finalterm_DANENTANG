import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'package:field_inventory_edge_ai/features/damage_assessment/data/sample_repair_rates.dart';
import 'package:field_inventory_edge_ai/features/damage_assessment/domain/damage_calculator.dart';
import 'package:field_inventory_edge_ai/features/damage_assessment/domain/entities/damage_enums.dart';
import 'package:field_inventory_edge_ai/features/damage_assessment/domain/entities/repair_rate.dart';
import 'package:field_inventory_edge_ai/features/damage_assessment/domain/entities/surface_assessment.dart';
import 'package:field_inventory_edge_ai/features/offline_audit/data/cloud_record_restorer.dart';
import 'package:field_inventory_edge_ai/features/offline_audit/data/evidence_photo_store.dart';
import 'package:field_inventory_edge_ai/features/offline_audit/data/models/audit_record_model.dart';
import 'package:field_inventory_edge_ai/features/offline_audit/data/models/cloud_audit_record_model.dart';
import 'package:field_inventory_edge_ai/features/offline_audit/presentation/controllers/audit_records_provider.dart';
import 'package:field_inventory_edge_ai/features/offline_audit/presentation/screens/record_detail_screen.dart';
import 'package:field_inventory_edge_ai/features/offline_audit/presentation/screens/records_screen.dart';

import '../../helpers/evidence_fakes.dart';

const _calc = DamageCalculator(
  RepairRateTable(sampleRepairRates, source: RepairRateSource.sample),
);

AuditRecordModel _signed() => AuditRecordModel(7)
  ..scanCode = 'A-T1-A101-TT'
  ..assetName = 'Tường trái'
  ..aiDetectedLabel = 'Tường sơn'
  ..area = 'Nhà A • Tầng 1'
  ..location = 'Phòng A101'
  ..condition = 'damaged'
  ..signerName = 'Hoàng An'
  ..signerRole = 'Cán bộ cơ sở vật chất'
  ..signatureUrl = 'cloud:abc'
  ..isSynced = true
  ..timestamp = DateTime(2026, 12, 15, 14, 55)
  ..applyAssessment(
    _calc.assess(
      material: SurfaceMaterial.paintedWall,
      surfaceAreaM2: 21.6,
      measurements: const [
        DamageMeasurement(
          type: DamageType.peelingPaint,
          quantity: 5,
          confidence: 0.62,
        ),
        DamageMeasurement(
          type: DamageType.crack,
          quantity: 0.5,
          source: MeasurementSource.manual,
        ),
      ],
      extras: const [
        CustomRepairItem(
          name: 'Thay bóng đèn',
          unit: 'cái',
          quantity: 2,
          unitPrice: 45000,
        ),
      ],
    ),
  );

AuditRecordModel _draft() => AuditRecordModel(8)
  ..scanCode = 'B-T3-B302-CR'
  ..assetName = 'Cửa ra vào'
  ..location = 'Phòng B302'
  ..timestamp = DateTime(2026, 12, 15, 15);

Future<GoRouter> _pump(
  WidgetTester tester,
  List<AuditRecordModel> records, {
  String initial = '/records',
}) async {
  tester.view.physicalSize = const Size(400, 2400);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  final router = GoRouter(
    initialLocation: initial,
    routes: [
      GoRoute(
        path: '/records',
        builder: (_, _) => const Scaffold(body: RecordsScreen()),
        routes: [
          GoRoute(
            path: ':id',
            builder: (_, s) => Scaffold(
              body: RecordDetailScreen(
                recordId: int.parse(s.pathParameters['id']!),
              ),
            ),
          ),
        ],
      ),
      GoRoute(
        path: '/audit-form',
        builder: (_, s) => Text('form ${(s.extra as Map)['draftId']}'),
      ),
    ],
  );
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        auditRecordsProvider.overrideWith((ref) => Stream.value(records)),
        evidencePhotoStoreProvider.overrideWithValue(
          MemoryEvidencePhotoStore(),
        ),
      ],
      child: MaterialApp.router(routerConfig: router),
    ),
  );
  await tester.pumpAndSettle();
  return router;
}

void main() {
  testWidgets('Danh sách phiếu: lọc, tìm và mở xem chi tiết', (tester) async {
    await _pump(tester, [_draft(), _signed()]);

    expect(find.textContaining('Tất cả (2)'), findsOneWidget);
    expect(find.textContaining('Bản nháp (1)'), findsOneWidget);

    await tester.tap(find.textContaining('Bản nháp (1)'));
    await tester.pump();
    expect(find.textContaining('Cửa ra vào'), findsOneWidget);
    expect(find.textContaining('Tường trái'), findsNothing);

    await tester.tap(find.textContaining('Tất cả (2)'));
    await tester.enterText(find.byKey(const Key('records-search')), 'a101');
    await tester.pump();
    expect(find.textContaining('Tường trái'), findsOneWidget);
    expect(find.textContaining('Cửa ra vào'), findsNothing);

    await tester.tap(find.textContaining('Tường trái'));
    await tester.pumpAndSettle();
    expect(find.text('Phiếu KK-2026-007'), findsOneWidget);
  });

  testWidgets('Chi tiết phiếu: số đo kèm cm², chi phí và gợi ý sửa chữa', (
    tester,
  ) async {
    await _pump(tester, [_signed()], initial: '/records/7');

    expect(find.text('A-T1-A101-TT'), findsOneWidget);
    expect(find.text('Đã đồng bộ'), findsOneWidget);
    // 5 m² bong sơn (Nặng) 750.000 + vết nứt 0,5 m (Nhẹ) 40.000
    // + 2 bóng đèn × 45.000.
    expect(find.text('880.000 đ'), findsOneWidget);
    expect(find.text('Đo được: 5 m² = 50.000 cm²'), findsOneWidget);
    expect(find.text('Đo được: 0,5 m = 50 cm'), findsOneWidget);

    expect(find.text('Gợi ý sửa chữa'), findsOneWidget);
    expect(find.text('Bong tróc sơn – Nặng'), findsOneWidget);
    expect(
      find.text('Cạo toàn bộ, bả matit, sơn lót và sơn phủ'),
      findsOneWidget,
    );
    expect(
      find.text('Trám vết nứt bằng keo/bột trét, sơn dặm'),
      findsOneWidget,
    );
    expect(find.text('Thay bóng đèn'), findsWidgets);

    expect(find.text('AI đo • tin cậy 62%'), findsOneWidget);
    expect(find.text('Nhập tay'), findsWidgets);
    expect(find.text('Hoàng An'), findsOneWidget);
  });

  testWidgets('Bản nháp mở lại màn lập phiếu để ký', (tester) async {
    await _pump(tester, [_draft()]);
    await tester.tap(find.textContaining('Cửa ra vào'));
    await tester.pumpAndSettle();
    expect(find.text('form 8'), findsOneWidget);
  });

  testWidgets('Mã phiếu không còn thì báo rõ', (tester) async {
    await _pump(tester, [_signed()], initial: '/records/99');
    expect(find.textContaining('Không tìm thấy phiếu'), findsOneWidget);
  });

  test('Tải lại phiếu từ đám mây: chỉ lấy phiếu máy chưa có', () {
    final t = DateTime.utc(2026, 12, 15, 7, 55, 12, 345);
    final local = [
      AuditRecordModel(1)
        ..scanCode = 'ko'
        ..timestamp = t.toLocal(),
    ];
    CloudAuditRecordModel cloud(String code, DateTime ts) =>
        CloudAuditRecordModel(
          id: code,
          scanCode: code,
          quantity: 1,
          timestamp: ts.toIso8601String(),
        );
    final missing = missingCloudRecords([
      // Cùng phiếu, đám mây lưu tới micro giây.
      cloud('ko', t.add(const Duration(microseconds: 600))),
      cloud('Test05', DateTime.utc(2026, 11, 29)),
    ], local);
    expect(missing.map((c) => c.scanCode), ['Test05']);
  });
}
