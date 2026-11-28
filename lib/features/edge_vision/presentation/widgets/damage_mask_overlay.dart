import 'package:flutter/material.dart';

import 'package:field_inventory_edge_ai/core/ai_pipeline/ai_config.dart';
import 'package:field_inventory_edge_ai/features/edge_vision/domain/crop_geometry.dart';
import 'package:field_inventory_edge_ai/features/edge_vision/domain/entities/detection.dart';

/// Tô mask các vùng hư hỏng AI tìm thấy lên khung camera (vẽ kiểu cover).
///
/// Toạ độ của [detections] theo ô ảnh vào AI; [frameSize] là kích thước khung
/// hình camera để tìm lại ô đó trên màn hình. Vùng không có mask thì chỉ
/// viền khung.
class DamageMaskOverlay extends StatelessWidget {
  const DamageMaskOverlay({
    super.key,
    required this.detections,
    required this.frameSize,
  });

  final List<Detection> detections;
  final Size frameSize;

  @override
  Widget build(BuildContext context) {
    if (detections.isEmpty) return const SizedBox.shrink();
    return IgnorePointer(
      child: Semantics(
        label: 'Vùng hư hỏng AI khoanh: ${detections.length}',
        child: CustomPaint(
          size: Size.infinite,
          painter: DamageMaskPainter(
            detections: detections,
            frameSize: frameSize,
          ),
        ),
      ),
    );
  }
}

class DamageMaskPainter extends CustomPainter {
  DamageMaskPainter({required this.detections, required this.frameSize});

  final List<Detection> detections;
  final Size frameSize;

  @override
  void paint(Canvas canvas, Size size) {
    final crop = aiCropRectInView(size, frameSize, AiConfig.cropFraction);
    if (crop == null) return;
    canvas.save();
    canvas.clipRect(crop);
    for (final d in detections) {
      final color = Color(AiConfig.maskColorFor(d.classIndex));
      final mask = d.mask;
      if (mask != null && mask.pixelCount > 0) {
        final cell = crop.width / mask.gridSize;
        final path = Path();
        for (final (row, start, end) in mask.runs) {
          path.addRect(
            Rect.fromLTRB(
              crop.left + start * cell,
              crop.top + row * cell,
              crop.left + end * cell,
              crop.top + (row + 1) * cell,
            ),
          );
        }
        canvas.drawPath(path, Paint()..color = color.withValues(alpha: 0.45));
      }
      final box = Rect.fromLTRB(
        crop.left + d.left * crop.width,
        crop.top + d.top * crop.height,
        crop.left + d.right * crop.width,
        crop.top + d.bottom * crop.height,
      );
      canvas.drawRect(
        box,
        Paint()
          ..color = color.withValues(alpha: 0.9)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.5,
      );
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(DamageMaskPainter old) =>
      !identical(old.detections, detections) || old.frameSize != frameSize;
}
