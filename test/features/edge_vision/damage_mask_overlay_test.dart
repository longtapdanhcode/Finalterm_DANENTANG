import 'dart:typed_data';
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

import 'package:field_inventory_edge_ai/features/edge_vision/data/damage_evidence_renderer.dart';
import 'package:field_inventory_edge_ai/features/edge_vision/domain/crop_geometry.dart';
import 'package:field_inventory_edge_ai/features/edge_vision/domain/entities/damage_mask.dart';
import 'package:field_inventory_edge_ai/features/edge_vision/domain/entities/detection.dart';

void main() {
  group('Ô ảnh AI trên màn hình (cover)', () {
    test('Khung dọc vừa khít màn hình dọc', () {
      // Ảnh 1000×1500 vẽ vào 400×600: tỉ lệ 0,4; ô AI = 0,7 · 1000 · 0,4.
      final r = aiCropRectInView(
        const Size(400, 600),
        const Size(1000, 1500),
        0.7,
      )!;
      expect(r.width, closeTo(280, 1e-9));
      expect(r.center, const Offset(200, 300));
    });

    test('Ảnh theo hướng cảm biến (ngang) được đổi chiều', () {
      final a = aiCropRectInView(
        const Size(400, 600),
        const Size(1500, 1000),
        0.7,
      );
      final b = aiCropRectInView(
        const Size(400, 600),
        const Size(1000, 1500),
        0.7,
      );
      expect(a, b);
    });

    test('Chưa biết kích thước khung: không vẽ', () {
      expect(aiCropRectInView(const Size(400, 600), Size.zero, 0.7), isNull);
    });
  });

  test('Ảnh minh chứng: tô mask đúng vị trí trong ô AI', () {
    // Ảnh xám 200×100: ô AI là ô vuông 70×70 ở giữa (x 65..135, y 15..85).
    final gray = img.Image(width: 200, height: 100)
      ..clear(img.ColorRgb8(128, 128, 128));
    final frame = img.encodeJpg(gray, quality: 95);

    // Mask phủ nửa trái lưới 10×10 của ô AI.
    final bits = Uint8List(10 * 10);
    for (var y = 0; y < 10; y++) {
      for (var x = 0; x < 5; x++) {
        bits[y * 10 + x] = 1;
      }
    }
    final crack =
        const Detection(
          classIndex: 0,
          label: 'Vết nứt',
          score: 0.9,
          cx: 0.5,
          cy: 0.5,
          w: 1,
          h: 1,
        ).withMask(
          area: 0.5,
          length: 1,
          mask: DamageMask(
            left: 0,
            top: 0,
            width: 10,
            height: 10,
            gridSize: 10,
            bits: bits,
          ),
        );

    final out = img.decodeJpg(renderDamageEvidence(frame, [crack])!)!;
    expect(out.width, 200);
    expect(out.height, 100);
    final inside = out.getPixel(80, 50); // nửa trái ô AI: tô đỏ
    final right = out.getPixel(120, 50); // nửa phải ô AI: giữ xám
    final outside = out.getPixel(20, 50); // ngoài ô AI
    expect(inside.r, greaterThan(inside.g + 40));
    expect((right.r - right.g).abs(), lessThan(12));
    expect((outside.r - outside.g).abs(), lessThan(12));
  });

  test('Ảnh hỏng: trả về null', () {
    expect(
      renderDamageEvidence(Uint8List.fromList([1, 2, 3]), const []),
      isNull,
    );
  });
}
