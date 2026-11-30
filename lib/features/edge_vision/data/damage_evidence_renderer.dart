import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image/image.dart' as img;

import 'package:field_inventory_edge_ai/core/ai_pipeline/ai_config.dart';

import '../domain/entities/detection.dart';

/// Tô mask các vùng hư hỏng lên ảnh khung quét (JPEG), trả về JPEG mới;
/// `null` khi không đọc được ảnh.
typedef DamageEvidenceRenderer = Future<Uint8List?> Function(
  Uint8List frame,
  List<Detection> detections,
);

/// Bộ tô ảnh minh chứng (test có thể thay bằng bản giả).
final damageEvidenceRendererProvider = Provider<DamageEvidenceRenderer>(
  (ref) =>
      (frame, detections) => compute(_renderInIsolate, (frame, detections)),
);

Uint8List? _renderInIsolate((Uint8List, List<Detection>) request) {
  final (frame, detections) = request;
  return renderDamageEvidence(frame, detections);
}

/// Tô mask và viền khung của [detections] (toạ độ theo ô ảnh vào AI, ô vuông
/// giữa ảnh cạnh [AiConfig.cropFraction] cạnh ngắn) lên [frame], viền ô AI
/// bằng nét mảnh để người xem biết vùng nào đã được phân tích.
@visibleForTesting
Uint8List? renderDamageEvidence(Uint8List frame, List<Detection> detections) {
  img.Image? decoded;
  try {
    decoded = img.decodeImage(frame);
  } catch (_) {
    // Bộ giải mã của package image ném lỗi với dữ liệu hỏng thay vì trả null.
    decoded = null;
  }
  if (decoded == null) return null;
  final image = img
      .bakeOrientation(decoded)
      .convert(format: img.Format.uint8, numChannels: 3);

  final side = math.min(image.width, image.height) * AiConfig.cropFraction;
  final left = (image.width - side) / 2;
  final top = (image.height - side) / 2;
  final stroke = math.max(2, (side / 240).round());

  for (final d in detections) {
    final argb = AiConfig.maskColorFor(d.classIndex);
    final r = (argb >> 16) & 0xFF, g = (argb >> 8) & 0xFF, b = argb & 0xFF;
    final mask = d.mask;
    if (mask != null) {
      final cell = side / mask.gridSize;
      for (final (row, start, end) in mask.runs) {
        img.fillRect(
          image,
          x1: (left + start * cell).floor(),
          y1: (top + row * cell).floor(),
          x2: (left + end * cell).ceil() - 1,
          y2: (top + (row + 1) * cell).ceil() - 1,
          color: img.ColorRgba8(r, g, b, 115),
        );
      }
    }
    img.drawRect(
      image,
      x1: (left + d.left * side).round(),
      y1: (top + d.top * side).round(),
      x2: (left + d.right * side).round(),
      y2: (top + d.bottom * side).round(),
      color: img.ColorRgb8(r, g, b),
      thickness: stroke,
    );
  }
  img.drawRect(
    image,
    x1: left.round(),
    y1: top.round(),
    x2: (left + side).round(),
    y2: (top + side).round(),
    color: img.ColorRgba8(255, 255, 255, 160),
    thickness: math.max(1, stroke ~/ 2),
  );
  return img.encodeJpg(image, quality: 85);
}
