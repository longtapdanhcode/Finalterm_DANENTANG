import 'package:flutter/foundation.dart';

import '../domain/damage_calculator.dart';
import '../domain/damage_measurer.dart';
import '../domain/entities/damage_enums.dart';
import '../domain/entities/surface_assessment.dart';
import 'damage_format.dart';

/// Một dòng hư hỏng đang sửa trên phiếu.
class DamageRowDraft {
  DamageRowDraft({
    required this.type,
    required this.quantityText,
    this.source = MeasurementSource.manual,
    this.confidence,
  }) : _aiText = source == MeasurementSource.ai ? quantityText : null;

  DamageType type;
  String quantityText;
  MeasurementSource source;
  final double? confidence;

  /// Số AI đo ban đầu, để biết người kiểm kê đã sửa hay chưa.
  final String? _aiText;

  double? get quantity => parseDecimal(quantityText);

  DamageMeasurement? toMeasurement() {
    final q = quantity;
    if (q == null || q <= 0) return null;
    final edited = _aiText != null && quantityText.trim() != _aiText.trim();
    return DamageMeasurement(
      type: type,
      quantity: q,
      source: edited ? MeasurementSource.edited : source,
      confidence: confidence,
    );
  }
}

/// Một hạng mục sửa chữa nhập tay đang sửa trên phiếu.
class CustomItemDraft {
  CustomItemDraft({
    this.name = '',
    this.unit = 'm²',
    this.quantityText = '',
    this.priceText = '',
  });

  String name;
  String unit;
  String quantityText;
  String priceText;

  double? get quantity => parseDecimal(quantityText);

  /// Đơn giá cho phép gõ dấu chấm/phẩy phân tách hàng nghìn.
  double? get unitPrice => parseVnd(priceText);

  double? get cost {
    final q = quantity, p = unitPrice;
    return q == null || p == null ? null : (q * p).roundToDouble();
  }

  CustomRepairItem? toItem() {
    final q = quantity, p = unitPrice;
    if (name.trim().isEmpty || q == null || q <= 0 || p == null || p < 0) {
      return null;
    }
    return CustomRepairItem(
      name: name.trim(),
      unit: unit,
      quantity: q,
      unitPrice: p,
    );
  }
}

/// Đơn vị gợi ý cho hạng mục nhập tay.
const customItemUnits = ['m²', 'm', 'cái', 'bộ', 'lần'];

/// Quy kích thước đo bằng thước (cm) ra khối lượng theo [unit] của loại hư
/// hỏng: m² = dài × rộng × số vùng; m = dài × số vùng. `null` khi thiếu số.
double? quantityFromCm({
  required MeasureUnit unit,
  required double? lengthCm,
  double? widthCm,
  int count = 1,
}) {
  if (lengthCm == null || lengthCm <= 0 || count < 1) return null;
  if (unit == MeasureUnit.meter) return lengthCm / 100 * count;
  if (widthCm == null || widthCm <= 0) return null;
  return lengthCm * widthCm / 10000 * count;
}

/// Trạng thái phần "Đánh giá hư hỏng bề mặt" trên phiếu kiểm kê.
class SurfaceAssessmentDraft extends ChangeNotifier {
  SurfaceAssessmentDraft();

  SurfaceMaterial material = SurfaceMaterial.paintedWall;
  String surfaceAreaText = '';
  final List<DamageRowDraft> rows = [];
  final List<CustomItemDraft> extras = [];

  /// Diện tích vùng AI nhìn thấy lúc quét (gợi ý, không tự điền).
  double? capturedAreaM2;

  /// Có đo bằng thẻ QR không (để ghi chú trên phiếu).
  bool measuredWithMarker = false;

  /// Điền từ kết quả đo ở màn Quét.
  void loadMeasurement(FrameMeasurement m) {
    rows
      ..clear()
      ..addAll([
        for (final d in m.measurements)
          DamageRowDraft(
            type: d.type,
            quantityText: d.quantity > 0 ? formatDecimal(d.quantity) : '',
            source: d.quantity > 0
                ? MeasurementSource.ai
                : MeasurementSource.manual,
            confidence: d.confidence,
          ),
      ]);
    capturedAreaM2 = m.capturedAreaM2;
    measuredWithMarker = m.hasScale;
    notifyListeners();
  }

  /// Mở lại đánh giá đã lưu (bản nháp).
  void loadAssessment(SurfaceAssessment a) {
    material = a.material;
    surfaceAreaText = formatDecimal(a.surfaceAreaM2);
    rows
      ..clear()
      ..addAll([
        for (final m in a.measurements)
          DamageRowDraft(
            type: m.type,
            quantityText: formatDecimal(m.quantity),
            // Số đã lưu coi như số người kiểm kê đã xác nhận.
            source: m.source,
            confidence: m.confidence,
          ),
      ]);
    extras
      ..clear()
      ..addAll([
        for (final e in a.extras)
          CustomItemDraft(
            name: e.name,
            unit: e.unit,
            quantityText: formatDecimal(e.quantity),
            priceText: formatDecimal(e.unitPrice, decimals: 0),
          ),
      ]);
    notifyListeners();
  }

  /// Điền diện tích bề mặt khi còn trống (ví dụ lấy từ danh mục).
  void suggestSurfaceArea(double? m2) {
    if (m2 == null || m2 <= 0 || surfaceAreaText.trim().isNotEmpty) return;
    surfaceAreaText = formatDecimal(m2);
    notifyListeners();
  }

  void setMaterial(SurfaceMaterial value) {
    material = value;
    notifyListeners();
  }

  void setSurfaceArea(String text) {
    surfaceAreaText = text;
    notifyListeners();
  }

  void addRow(DamageType type) {
    rows.add(DamageRowDraft(type: type, quantityText: ''));
    notifyListeners();
  }

  void removeRow(DamageRowDraft row) {
    rows.remove(row);
    notifyListeners();
  }

  void updateRow(DamageRowDraft row, {DamageType? type, String? quantity}) {
    if (type != null) row.type = type;
    if (quantity != null) row.quantityText = quantity;
    notifyListeners();
  }

  void addExtra() {
    extras.add(CustomItemDraft());
    notifyListeners();
  }

  void removeExtra(CustomItemDraft item) {
    extras.remove(item);
    notifyListeners();
  }

  void updateExtra(
    CustomItemDraft item, {
    String? name,
    String? unit,
    String? quantity,
    String? price,
  }) {
    if (name != null) item.name = name;
    if (unit != null) item.unit = unit;
    if (quantity != null) item.quantityText = quantity;
    if (price != null) item.priceText = price;
    notifyListeners();
  }

  double? get surfaceAreaM2 => parseDecimal(surfaceAreaText);

  List<DamageMeasurement> get measurements => [
    for (final r in rows) ?r.toMeasurement(),
  ];

  /// Có nhập gì vào phần đánh giá không (không thì phiếu lưu như cũ).
  bool get isUsed =>
      rows.isNotEmpty || extras.isNotEmpty || surfaceAreaText.trim().isNotEmpty;

  /// Lỗi cần sửa trước khi lưu, hoặc `null`.
  String? validate() {
    if (!isUsed) return null;
    final area = surfaceAreaM2;
    if (area == null || area <= 0) {
      return 'Nhập diện tích bề mặt (m²) để tính chỉ số hư hại';
    }
    for (final r in rows) {
      final q = r.quantity;
      if (q == null || q <= 0) {
        return 'Nhập số đo cho "${r.type.label}" hoặc xoá dòng này';
      }
    }
    for (final e in extras) {
      if (e.name.trim().isEmpty) {
        return 'Nhập tên hạng mục khác hoặc xoá dòng này';
      }
      final q = e.quantity;
      if (q == null || q <= 0) {
        return 'Nhập khối lượng cho "${e.name.trim()}" hoặc xoá dòng này';
      }
      final p = e.unitPrice;
      if (p == null || p < 0) {
        return 'Nhập đơn giá cho "${e.name.trim()}"';
      }
    }
    return null;
  }

  /// Kết quả tính với [calculator]; `null` khi chưa dùng hoặc còn lỗi.
  SurfaceAssessment? assess(DamageCalculator calculator) {
    if (!isUsed || validate() != null) return null;
    return calculator.assess(
      material: material,
      surfaceAreaM2: surfaceAreaM2!,
      measurements: measurements,
      extras: [for (final e in extras) ?e.toItem()],
    );
  }
}
