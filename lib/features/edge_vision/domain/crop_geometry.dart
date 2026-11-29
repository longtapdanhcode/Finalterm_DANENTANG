import 'dart:math' as math;
import 'dart:ui';

/// Vị trí ô ảnh vào AI (ô vuông giữa khung hình, cạnh = [cropFraction] cạnh
/// ngắn) khi khung hình [frame] được vẽ kiểu cover vào vùng [view].
///
/// [frame] có thể theo hướng cảm biến (ngang) trong khi màn hình dọc: khi
/// hướng của [frame] khác hướng [view] thì đổi chiều trước khi tính. `null`
/// khi chưa biết kích thước khung hình.
Rect? aiCropRectInView(Size view, Size frame, double cropFraction) {
  if (view.isEmpty || frame.isEmpty) return null;
  var fw = frame.width, fh = frame.height;
  if ((view.width > view.height) != (fw > fh) && fw != fh) {
    (fw, fh) = (fh, fw);
  }
  final scale = math.max(view.width / fw, view.height / fh);
  final side = cropFraction * math.min(fw, fh) * scale;
  return Rect.fromCenter(
    center: view.center(Offset.zero),
    width: side,
    height: side,
  );
}
