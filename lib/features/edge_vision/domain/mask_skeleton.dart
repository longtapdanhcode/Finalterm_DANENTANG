import 'dart:math' as math;
import 'dart:typed_data';

/// Làm mảnh mask nhị phân [width]×[height] (theo hàng, khác 0 là điểm mask)
/// thành đường xương rộng 1 điểm bằng thuật toán Zhang–Suen. Trả về mảng
/// mới, không sửa [bits].
Uint8List thinMask(Uint8List bits, int width, int height) {
  // Đệm 1 điểm quanh viền để khỏi kiểm tra biên khi xét 8 điểm lân cận.
  final w = width + 2, h = height + 2;
  final grid = Uint8List(w * h);
  for (var y = 0; y < height; y++) {
    for (var x = 0; x < width; x++) {
      if (bits[y * width + x] != 0) grid[(y + 1) * w + x + 1] = 1;
    }
  }

  final remove = <int>[];
  var changed = true;
  while (changed) {
    changed = false;
    for (var pass = 0; pass < 2; pass++) {
      remove.clear();
      for (var y = 1; y < h - 1; y++) {
        for (var x = 1; x < w - 1; x++) {
          final i = y * w + x;
          if (grid[i] == 0) continue;
          // P2..P9 theo chiều kim đồng hồ, bắt đầu từ điểm phía trên.
          final p2 = grid[i - w], p3 = grid[i - w + 1], p4 = grid[i + 1];
          final p5 = grid[i + w + 1], p6 = grid[i + w], p7 = grid[i + w - 1];
          final p8 = grid[i - 1], p9 = grid[i - w - 1];
          final neighbours = p2 + p3 + p4 + p5 + p6 + p7 + p8 + p9;
          if (neighbours < 2 || neighbours > 6) continue;
          // Số lần chuyển 0 → 1 khi đi vòng quanh điểm.
          final transitions =
              (p2 == 0 && p3 == 1 ? 1 : 0) +
              (p3 == 0 && p4 == 1 ? 1 : 0) +
              (p4 == 0 && p5 == 1 ? 1 : 0) +
              (p5 == 0 && p6 == 1 ? 1 : 0) +
              (p6 == 0 && p7 == 1 ? 1 : 0) +
              (p7 == 0 && p8 == 1 ? 1 : 0) +
              (p8 == 0 && p9 == 1 ? 1 : 0) +
              (p9 == 0 && p2 == 1 ? 1 : 0);
          if (transitions != 1) continue;
          if (pass == 0) {
            if (p2 * p4 * p6 != 0 || p4 * p6 * p8 != 0) continue;
          } else {
            if (p2 * p4 * p8 != 0 || p2 * p6 * p8 != 0) continue;
          }
          remove.add(i);
        }
      }
      if (remove.isNotEmpty) {
        changed = true;
        for (final i in remove) {
          grid[i] = 0;
        }
      }
    }
  }

  final out = Uint8List(width * height);
  for (var y = 0; y < height; y++) {
    for (var x = 0; x < width; x++) {
      out[y * width + x] = grid[(y + 1) * w + x + 1];
    }
  }
  return out;
}

/// Chiều dài đường xương (đơn vị: điểm lưới): mỗi cặp điểm kề ngang/dọc
/// tính 1, kề chéo tính √2. Cặp chéo chỉ tính khi hai điểm không đã nối với
/// nhau qua một điểm kề ngang/dọc chung, để góc vuông không bị tính hai lần.
double skeletonLength(Uint8List skeleton, int width, int height) {
  bool on(int x, int y) =>
      x >= 0 &&
      y >= 0 &&
      x < width &&
      y < height &&
      skeleton[y * width + x] != 0;

  var length = 0.0;
  var points = 0;
  for (var y = 0; y < height; y++) {
    for (var x = 0; x < width; x++) {
      if (!on(x, y)) continue;
      points++;
      if (on(x + 1, y)) length += 1;
      if (on(x, y + 1)) length += 1;
      if (on(x + 1, y + 1) && !on(x + 1, y) && !on(x, y + 1)) {
        length += math.sqrt2;
      }
      if (on(x - 1, y + 1) && !on(x - 1, y) && !on(x, y + 1)) {
        length += math.sqrt2;
      }
    }
  }
  // Một điểm lẻ (vết rất ngắn) vẫn dài ít nhất 1 điểm lưới.
  return points > 0 && length == 0 ? 1 : length;
}
