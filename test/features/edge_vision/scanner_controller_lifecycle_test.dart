import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import 'package:field_inventory_edge_ai/features/edge_vision/data/repositories/tflite_vision_repository_impl.dart';
import 'package:field_inventory_edge_ai/features/edge_vision/domain/entities/vision_analysis.dart';
import 'package:field_inventory_edge_ai/features/edge_vision/domain/repositories/scanner_repository.dart';
import 'package:field_inventory_edge_ai/features/edge_vision/domain/repositories/vision_ai_repository.dart';
import 'package:field_inventory_edge_ai/features/edge_vision/presentation/controllers/scanner_controller.dart';

class _Vision implements VisionAiRepository {
  @override
  VisionModelStatus get modelStatus => VisionModelStatus.loaded;
  @override
  String? get modelError => null;
  @override
  int get labelCount => 4;
  @override
  Future<void> loadModel() async {}
  @override
  Future<VisionAnalysis> analyze(
    List<int> imageBytes, {
    Uint8List? squareRgb,
    int frameWidth = 0,
    int frameHeight = 0,
  }) async => const VisionAnalysis();
  @override
  Future<List<String>> analyzeFrame(List<int> b, int w, int h) async =>
      const [];
  @override
  void close() {}
}

/// Camera mà lệnh start/stop chỉ xong khi test cho phép.
class _SlowCamera implements ScannerRepository {
  final startGate = Completer<void>();
  final stopGate = Completer<void>();
  int starts = 0;

  @override
  MobileScannerController get controller => throw UnimplementedError();
  @override
  Future<bool> checkPermission() async => true;
  @override
  Future<bool> requestPermission() async => true;
  @override
  Future<void> toggleTorch() async {}
  @override
  Future<void> switchCamera() async {}
  @override
  Future<void> start() {
    starts++;
    return startGate.future;
  }

  @override
  Future<void> stop() => stopGate.future;
  @override
  void dispose() {}
}

Future<void> pump() async {
  for (var i = 0; i < 10; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}

void main() {
  late _SlowCamera camera;
  late ProviderContainer c;

  setUp(() {
    camera = _SlowCamera();
    c = ProviderContainer(
      overrides: [
        visionAiRepositoryProvider.overrideWithValue(_Vision()),
        scannerRepositoryProvider.overrideWithValue(camera),
      ],
    );
    addTearDown(c.dispose);
  });

  // BUG-10: mở rồi rời màn Quét nhanh, provider bị huỷ trong lúc camera
  // đang khởi động; trước đây startCamera vẫn gán state và ném StateError.
  test('rời màn Quét khi camera đang khởi động không ném lỗi', () async {
    final sub = c.listen(scannerControllerProvider, (_, _) {});
    final started = c.read(scannerControllerProvider.notifier).startCamera();
    await pump();
    expect(camera.starts, 1);

    sub.close();
    await pump();

    camera.startGate.complete();
    await expectLater(started, completes);
  });

  test('lệnh camera xếp hàng sau khi provider bị huỷ thì bỏ qua', () async {
    final sub = c.listen(scannerControllerProvider, (_, _) {});
    final notifier = c.read(scannerControllerProvider.notifier);
    final stopping = notifier.stopCamera();
    final starting = notifier.startCamera();

    sub.close();
    await pump();

    camera.stopGate.complete();
    await expectLater(stopping, completes);
    await expectLater(starting, completes);
    expect(camera.starts, 0);
  });
}
