import 'dart:typed_data';

import 'package:flutter/foundation.dart';

/// Mask nhị phân của một vùng hư hỏng, cắt theo khung của vùng đó trên lưới
/// proto [gridSize]×[gridSize] (thường 160×160) phủ toàn ô ảnh vào AI.
///
/// [bits] có [width]×[height] phần tử, theo hàng: 1 là điểm thuộc mask.
@immutable
class DamageMask {
  const DamageMask({
    required this.left,
    required this.top,
    required this.width,
    required this.height,
    required this.gridSize,
    required this.bits,
  });

  final int left;
  final int top;
  final int width;
  final int height;
  final int gridSize;
  final Uint8List bits;

  /// Điểm (x, y) theo toạ độ lưới proto có thuộc mask không.
  bool contains(int x, int y) {
    final lx = x - left, ly = y - top;
    if (lx < 0 || ly < 0 || lx >= width || ly >= height) return false;
    return bits[ly * width + lx] != 0;
  }

  /// Số điểm thuộc mask.
  int get pixelCount {
    var n = 0;
    for (final b in bits) {
      if (b != 0) n++;
    }
    return n;
  }

  /// Các đoạn liên tiếp thuộc mask trên từng hàng: (hàng, cột đầu, cột cuối
  /// + 1), toạ độ lưới proto. Dùng để tô mask nhanh (một hình chữ nhật mỗi
  /// đoạn thay vì mỗi điểm).
  Iterable<(int, int, int)> get runs sync* {
    for (var y = 0; y < height; y++) {
      var x = 0;
      while (x < width) {
        if (bits[y * width + x] == 0) {
          x++;
          continue;
        }
        final start = x;
        while (x < width && bits[y * width + x] != 0) {
          x++;
        }
        yield (top + y, left + start, left + x);
      }
    }
  }
}
