import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:field_inventory_edge_ai/features/damage_assessment/data/sample_repair_rates.dart';
import 'package:field_inventory_edge_ai/features/damage_assessment/domain/damage_calculator.dart';
import 'package:field_inventory_edge_ai/features/damage_assessment/domain/entities/damage_enums.dart';
import 'package:field_inventory_edge_ai/features/damage_assessment/domain/entities/repair_rate.dart';
import 'package:field_inventory_edge_ai/features/damage_assessment/domain/entities/surface_assessment.dart';
import 'package:field_inventory_edge_ai/features/damage_assessment/presentation/damage_format.dart';
import 'package:field_inventory_edge_ai/features/damage_assessment/presentation/surface_assessment_draft.dart';
import 'package:field_inventory_edge_ai/features/damage_assessment/presentation/surface_assessment_section.dart';
import 'package:field_inventory_edge_ai/features/offline_audit/domain/entities/audit_condition.dart';

const _calc = DamageCalculator(
  RepairRateTable(sampleRepairRates, source: RepairRateSource.sample),
);

void main() {
  group('Quy đổi kích thước đo bằng thước', () {
    test('Diện tích: dài × rộng (cm) ra m², nhân số vùng', () {
      expect(
        quantityFromCm(
          unit: MeasureUnit.squareMeter,
          lengthCm: 30,
          widthCm: 40,
        ),
        closeTo(0.12, 1e-9),
      );
      expect(
        quantityFromCm(
          unit: MeasureUnit.squareMeter,
          lengthCm: 30,
          widthCm: 40,
          count: 3,
        ),
        closeTo(0.36, 1e-9),
      );
    });

    test('Vết nứt: chiều dài (cm) ra mét, không cần chiều rộng', () {
      expect(
        quantityFromCm(unit: MeasureUnit.meter, lengthCm: 125),
        closeTo(1.25, 1e-9),
      );
    });

    test('Thiếu hoặc sai số thì không tính', () {
      expect(
        quantityFromCm(unit: MeasureUnit.squareMeter, lengthCm: 30),
        isNull,
      );
      expect(quantityFromCm(unit: MeasureUnit.meter, lengthCm: 0), isNull);
      expect(
        quantityFromCm(unit: MeasureUnit.meter, lengthCm: 10, count: 0),
        isNull,
      );
    });

    test('Hiển thị kèm cm² / cm', () {
      expect(formatAreaWithCm2(0.12), '0,12 m² = 1.200 cm²');
      expect(formatAreaWithCm2(1.5), '1,5 m² = 15.000 cm²');
      expect(formatLengthWithCm(1.25), '1,25 m = 125 cm');
    });

    test('Đơn giá nhập có dấu phân tách hàng nghìn', () {
      expect(parseVnd('150.000'), 150000);
      expect(parseVnd('150,000'), 150000);
      expect(parseVnd('150000'), 150000);
      expect(parseVnd(''), isNull);
    });
  });

  group('Hạng mục khác (nhập tay)', () {
    test('Cộng vào tổng chi phí, không đổi chỉ số hư hại', () {
      final draft = SurfaceAssessmentDraft()
        ..setSurfaceArea('21,6')
        ..addRow(DamageType.peelingPaint);
      draft.updateRow(draft.rows.single, quantity: '5');
      draft
        ..addExtra()
        ..updateExtra(
          draft.extras.single,
          name: 'Thay bóng đèn',
          unit: 'cái',
          quantity: '2',
          price: '45.000',
        );

      expect(draft.validate(), isNull);
      final a = draft.assess(_calc)!;
      // Bong sơn 5 m² trên 21,6 m² là mức Nặng: 5 × 150.000.
      expect(a.items.single.estimatedCost, 750000);
      expect(a.extras.single.cost, 90000);
      expect(a.totalCost, 840000);
      expect(a.damageIndex, closeTo(23.1, 0.1));
    });

    test('Chỉ có hạng mục nhập tay: tình trạng gợi ý là Cần kiểm tra', () {
      final draft = SurfaceAssessmentDraft()
        ..setSurfaceArea('10')
        ..addExtra();
      draft.updateExtra(
        draft.extras.single,
        name: 'Vá trần thạch cao',
        quantity: '1,5',
        price: '200000',
      );
      final a = draft.assess(_calc)!;
      expect(a.totalCost, 300000);
      expect(conditionForAssessment(a), AuditCondition.check);
    });

    test('Thiếu tên / khối lượng / đơn giá thì báo lỗi rõ', () {
      final draft = SurfaceAssessmentDraft()
        ..setSurfaceArea('10')
        ..addExtra();
      final e = draft.extras.single;
      expect(draft.validate(), contains('tên hạng mục'));
      draft.updateExtra(e, name: 'Sơn cửa');
      expect(draft.validate(), contains('khối lượng'));
      draft.updateExtra(e, quantity: '2');
      expect(draft.validate(), contains('đơn giá'));
      draft.updateExtra(e, price: '80000');
      expect(draft.validate(), isNull);
    });

    test('Lưu và đọc lại JSON giữ hạng mục khác; JSON cũ vẫn đọc được', () {
      final a = _calc.assess(
        material: SurfaceMaterial.paintedWall,
        surfaceAreaM2: 10,
        measurements: const [
          DamageMeasurement(type: DamageType.rust, quantity: 0.2),
        ],
        extras: const [
          CustomRepairItem(
            name: 'Thay bản lề',
            unit: 'cái',
            quantity: 2,
            unitPrice: 30000,
          ),
        ],
      );
      final back = SurfaceAssessment.fromJson(a.toJson())!;
      expect(back, a);
      expect(back.totalCost, a.totalCost);

      final old = Map<String, dynamic>.from(a.toJson())..remove('extras');
      expect(SurfaceAssessment.fromJson(old)!.extras, isEmpty);

      // Mở lại bản nháp có hạng mục khác.
      final draft = SurfaceAssessmentDraft()..loadAssessment(back);
      expect(draft.extras.single.name, 'Thay bản lề');
      expect(draft.extras.single.priceText, '30000');
    });
  });

  testWidgets('Hộp đo bằng thước: nhập cm, xem m² và cm², áp dụng', (
    tester,
  ) async {
    double? result;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () async {
              result = await showDialog<double>(
                context: context,
                builder: (_) =>
                    const DimensionDialog(type: DamageType.waterMold),
              );
            },
            child: const Text('mở'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('mở'));
    await tester.pumpAndSettle();

    final apply = find.byKey(const Key('dim-apply'));
    expect(tester.widget<FilledButton>(apply).onPressed, isNull);

    await tester.enterText(find.byKey(const Key('dim-length')), '30');
    await tester.enterText(find.byKey(const Key('dim-width')), '40');
    await tester.enterText(find.byKey(const Key('dim-count')), '2');
    await tester.pump();
    expect(find.text('Kết quả: 0,24 m² = 2.400 cm²'), findsOneWidget);

    await tester.tap(apply);
    await tester.pumpAndSettle();
    expect(result, closeTo(0.24, 1e-9));
  });

  testWidgets('Vết nứt chỉ hỏi chiều dài', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(body: DimensionDialog(type: DamageType.crack)),
      ),
    );
    expect(find.byKey(const Key('dim-width')), findsNothing);
    await tester.enterText(find.byKey(const Key('dim-length')), '85');
    await tester.pump();
    expect(find.text('Kết quả: 0,85 m = 85 cm'), findsOneWidget);
  });
}
