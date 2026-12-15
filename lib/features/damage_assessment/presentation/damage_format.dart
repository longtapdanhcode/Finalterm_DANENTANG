import '../domain/entities/damage_enums.dart';

/// Số kiểu Việt Nam: phẩy thập phân, tối đa [decimals] chữ số, bỏ số 0 thừa.
String formatDecimal(double value, {int decimals = 2}) {
  var text = value.toStringAsFixed(decimals);
  if (text.contains('.')) {
    text = text
        .replaceFirst(RegExp(r'0+$'), '')
        .replaceFirst(RegExp(r'\.$'), '');
  }
  return text.replaceAll('.', ',');
}

/// Khối lượng kèm đơn vị, ví dụ "0,32 m²" hoặc "1,2 m".
String formatQuantity(double value, MeasureUnit unit) =>
    '${formatDecimal(value)} ${unit.symbol}';

/// Tiền VND, ví dụ "1.250.000 đ".
String formatVnd(double value) {
  final digits = value.round().abs().toString();
  final buf = StringBuffer(value < 0 ? '-' : '');
  for (var i = 0; i < digits.length; i++) {
    if (i > 0 && (digits.length - i) % 3 == 0) buf.write('.');
    buf.write(digits[i]);
  }
  return '$buf đ';
}

/// Đọc số người dùng nhập, chấp nhận cả phẩy và chấm thập phân.
double? parseDecimal(String text) =>
    double.tryParse(text.trim().replaceAll(',', '.'));

/// Đọc số tiền người dùng nhập: "150.000", "150,000" hay "150000" đều là
/// 150000 đ (tiền không có phần lẻ nên bỏ mọi dấu phân tách).
double? parseVnd(String text) {
  final digits = text.trim().replaceAll(RegExp(r'[.,\s]'), '');
  if (digits.isEmpty) return null;
  return double.tryParse(digits);
}

/// Diện tích kèm quy đổi cm², ví dụ "0,12 m² = 1.200 cm²".
String formatAreaWithCm2(double m2) =>
    '${formatDecimal(m2, decimals: 4)} m² = ${formatInt(m2 * 10000)} cm²';

/// Chiều dài kèm quy đổi cm, ví dụ "1,25 m = 125 cm".
String formatLengthWithCm(double m) =>
    '${formatDecimal(m, decimals: 3)} m = ${formatDecimal(m * 100, decimals: 1)} cm';

/// Số nguyên có dấu chấm hàng nghìn, ví dụ "12.500".
String formatInt(double value) {
  final v = formatVnd(value);
  return v.substring(0, v.length - 2);
}
