import 'dart:math' as math;
import 'dart:typed_data';

import 'entities/damage_mask.dart';
import 'entities/detection.dart';
import 'mask_skeleton.dart';

/// Bộ proto mask của YOLOv8-seg: [channels] ảnh [size]×[size] (thường
/// 32 × 160 × 160), ứng với toàn bộ ô ảnh vào AI.
class MaskPrototypes {
  const MaskPrototypes(
    this.data, {
    this.channels = 32,
    this.size = 160,
    this.channelsLast = false,
  });

  /// Giá trị proto, dạng phẳng NCHW ([channels][size][size]) hoặc NHWC
  /// ([size][size][channels]) khi [channelsLast].
  final Float32List data;
  final int channels;
  final int size;
  final bool channelsLast;

  /// Giá trị proto [k] tại điểm (x, y).
  double at(int k, int y, int x) => channelsLast
      ? data[(y * size + x) * channels + k]
      : data[(k * size + y) * size + x];

  /// Gắn số đo mask cho các vùng có hệ số mask; vùng khác giữ nguyên.
  List<Detection> measureAll(List<Detection> detections) => [
    for (final d in detections) measure(d) ?? d,
  ];

  /// Tính mask của [d] (chỉ trong khung của nó, như ultralytics) rồi đo:
  /// - diện tích = số điểm mask / tổng số điểm của ô proto;
  /// - chiều dài = chiều dài đường xương của mask (làm mảnh Zhang–Suen, kề
  ///   chéo tính √2) / cạnh ô proto. Với vết nứt cong hoặc chạy zig-zag, số
  ///   này sát chiều dài thật hơn đường chéo khung.
  ///
  /// `null` khi [d] không có hệ số mask hợp lệ.
  Detection? measure(Detection d, {double threshold = 0.5}) {
    final coefficients = d.maskCoefficients;
    if (coefficients == null || coefficients.length != channels) return null;
    // Ngưỡng xác suất 0.5 tương đương logit 0, khỏi tính sigmoid.
    final logitThreshold = math.log(threshold / (1 - threshold));

    int px(double v) => (v * size).clamp(0, size).toInt();
    final x0 = math.min(px(d.left), size - 1);
    final y0 = math.min(px(d.top), size - 1);
    final x1 = math.min(math.max(px(d.right), x0 + 1), size);
    final y1 = math.min(math.max(px(d.bottom), y0 + 1), size);
    final width = x1 - x0, height = y1 - y0;

    final bits = Uint8List(width * height);
    var count = 0;
    for (var y = y0; y < y1; y++) {
      for (var x = x0; x < x1; x++) {
        var logit = 0.0;
        for (var k = 0; k < channels; k++) {
          logit += coefficients[k] * at(k, y, x);
        }
        if (logit > logitThreshold) {
          count++;
          bits[(y - y0) * width + x - x0] = 1;
        }
      }
    }
    final length = count == 0
        ? 0.0
        : skeletonLength(thinMask(bits, width, height), width, height) / size;
    return d.withMask(
      area: count / (size * size),
      length: length,
      mask: DamageMask(
        left: x0,
        top: y0,
        width: width,
        height: height,
        gridSize: size,
        bits: bits,
      ),
    );
  }
}
