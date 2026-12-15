import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show Size;

import 'package:flutter/foundation.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

import 'package:field_inventory_edge_ai/core/ai_pipeline/ai_config.dart';
import 'package:field_inventory_edge_ai/features/damage_assessment/domain/damage_measurer.dart';

import '../../data/damage_evidence_renderer.dart';
import '../../data/repositories/scanner_repository_impl.dart';
import '../../domain/entities/detection.dart';
import '../../data/repositories/vision_ai_providers.dart';
import '../../domain/entities/scan_result.dart';
import '../../domain/entities/vision_analysis.dart';
import '../../domain/repositories/scanner_repository.dart';
import '../../domain/repositories/vision_ai_repository.dart';
import '../../domain/usecases/process_scan_result_usecase.dart';

part 'scanner_controller.g.dart';

typedef MobileScannerCapture = BarcodeCapture;

enum ScannerStatus {
  initial,
  loadingModel,
  requestingPermission,
  permissionDenied,
  permissionPermanentlyDenied,
  scanning,
  paused,
  success,
  error,
}

/// Số liệu chẩn đoán Edge AI hiển thị ở màn Quét, để biết AI có chạy và
/// vì sao chưa ra kết quả.
class AiDiagnostics {
  const AiDiagnostics({
    this.modelStatus = VisionModelStatus.notLoaded,
    this.modelError,
    this.labelCount = 0,
    this.framesReceived = 0,
    this.framesWithoutImage = 0,
    this.framesSkipped = 0,
    this.framesAnalyzed = 0,
    this.last,
  });

  final VisionModelStatus modelStatus;
  final String? modelError;
  final int labelCount;

  /// Khung camera gửi sang (có hoặc không có mã).
  final int framesReceived;

  /// Khung không kèm ảnh (AI không có gì để phân tích).
  final int framesWithoutImage;

  /// Khung bị bỏ vì AI còn bận khung trước.
  final int framesSkipped;

  final int framesAnalyzed;

  /// Kết quả khung vừa phân tích.
  final VisionAnalysis? last;

  AiDiagnostics copyWith({
    VisionModelStatus? modelStatus,
    String? modelError,
    int? labelCount,
    int? framesReceived,
    int? framesWithoutImage,
    int? framesSkipped,
    int? framesAnalyzed,
    VisionAnalysis? last,
  }) => AiDiagnostics(
    modelStatus: modelStatus ?? this.modelStatus,
    modelError: modelError ?? this.modelError,
    labelCount: labelCount ?? this.labelCount,
    framesReceived: framesReceived ?? this.framesReceived,
    framesWithoutImage: framesWithoutImage ?? this.framesWithoutImage,
    framesSkipped: framesSkipped ?? this.framesSkipped,
    framesAnalyzed: framesAnalyzed ?? this.framesAnalyzed,
    last: last ?? this.last,
  );
}

/// Ảnh chụp bằng nút "Chụp" ở màn Quét.
class CapturedShot {
  const CapturedShot({required this.photo, this.measurement});

  final Uint8List photo;
  final FrameMeasurement? measurement;
}

class ScannerUiState {
  final ScannerStatus status;
  final bool isTorchOn;
  final ScanResult? latestResult;
  final List<String> detectedObjects;

  /// Khung hình camera lúc quét thành công, dùng làm hình xác nhận.
  final Uint8List? successFrame;
  final String? errorMessage;

  /// Chẩn đoán Edge AI (mô hình, số khung, kết quả cao nhất).
  final AiDiagnostics ai;

  /// Kết quả đo hư hỏng trên khung quét thành công (thẻ QR làm thước đo).
  final FrameMeasurement? measurement;

  /// Đang chạy AI trên khung quét thành công để đo.
  final bool isMeasuring;

  /// Các vùng hư hỏng (kèm mask) của khung AI gần nhất, để tô lên camera.
  final List<Detection> regions;

  /// Kích thước khung hình camera ứng với [regions].
  final Size regionsFrameSize;

  /// Khung quét thành công đã tô mask, dùng làm ảnh minh chứng cho phiếu.
  final Uint8List? evidenceFrame;

  const ScannerUiState({
    this.regions = const [],
    this.regionsFrameSize = Size.zero,
    this.evidenceFrame,
    this.measurement,
    this.isMeasuring = false,
    this.ai = const AiDiagnostics(),
    this.status = ScannerStatus.initial,
    this.isTorchOn = false,
    this.latestResult,
    this.detectedObjects = const [],
    this.successFrame,
    this.errorMessage,
  });

  ScannerUiState copyWith({
    ScannerStatus? status,
    bool? isTorchOn,
    ScanResult? latestResult,
    List<String>? detectedObjects,
    Uint8List? successFrame,
    bool clearSuccessFrame = false,
    String? errorMessage,
    AiDiagnostics? ai,
    FrameMeasurement? measurement,
    bool clearMeasurement = false,
    bool? isMeasuring,
    List<Detection>? regions,
    Size? regionsFrameSize,
    Uint8List? evidenceFrame,
    bool clearEvidenceFrame = false,
  }) {
    return ScannerUiState(
      regions: regions ?? this.regions,
      regionsFrameSize: regionsFrameSize ?? this.regionsFrameSize,
      evidenceFrame: clearEvidenceFrame
          ? null
          : (evidenceFrame ?? this.evidenceFrame),
      measurement: clearMeasurement ? null : (measurement ?? this.measurement),
      isMeasuring: isMeasuring ?? this.isMeasuring,
      ai: ai ?? this.ai,
      status: status ?? this.status,
      isTorchOn: isTorchOn ?? this.isTorchOn,
      latestResult: latestResult ?? this.latestResult,
      detectedObjects: detectedObjects ?? this.detectedObjects,
      successFrame: clearSuccessFrame
          ? null
          : (successFrame ?? this.successFrame),
      errorMessage: errorMessage,
    );
  }
}

@riverpod
ScannerRepository scannerRepository(Ref ref) {
  final repo = ScannerRepositoryImpl();
  ref.onDispose(() {
    repo.dispose();
  });
  return repo;
}

@riverpod
ProcessScanResultUseCase processScanResultUseCase(Ref ref) {
  return const ProcessScanResultUseCase();
}

@riverpod
class ScannerController extends _$ScannerController {
  bool _wasScanningBeforeInactive = false;
  bool _isAnalyzing = false;

  /// Số khung liên tiếp không nhận ra gì; đủ [_clearAfterEmptyFrames] thì xoá nhãn cũ.
  int _emptyFrames = 0;
  static const int _clearAfterEmptyFrames = 3;

  @override
  ScannerUiState build() {
    // Giữ một bộ AI duy nhất suốt lúc màn Quét mở. Provider này tự huỷ khi
    // không ai theo dõi, nên chỉ `ref.read` sẽ tạo bản mới mỗi lần: mô hình
    // nạp vào một bản rồi bị đóng ngay, còn khung hình đi tới bản chưa nạp.
    ref.listen(visionAiRepositoryProvider, (_, _) {});
    return const ScannerUiState();
  }

  /// Chuỗi tuần tự cho mọi lệnh bật/tắt camera.
  ///
  /// Sự kiện vòng đời (inactive → resumed) đến ngay sau hộp thoại xin quyền,
  /// nên lệnh start có thể chạy khi lệnh stop trước đó chưa xong và iOS báo
  /// "The scanner was already started". Xếp hàng các lệnh để tránh chồng nhau.
  Future<void> _cameraQueue = Future<void>.value();

  ///
  /// Provider có thể bị huỷ trong lúc chờ (rời màn Quét ngay sau khi mở), nên
  /// lệnh đến lượt khi đã huỷ thì bỏ qua (BUG-10).
  Future<void> _enqueueCamera(Future<void> Function() operation) {
    final next = _cameraQueue.then((_) async {
      if (!ref.mounted) return;
      await operation();
    });
    _cameraQueue = next.catchError((Object _) {});
    return next;
  }

  ScannerRepository get _repository => ref.read(scannerRepositoryProvider);
  VisionAiRepository get _visionAiRepo => ref.read(visionAiRepositoryProvider);
  ProcessScanResultUseCase get _processUseCase =>
      ref.read(processScanResultUseCaseProvider);

  /// Khởi tạo model AI và kiểm tra quyền truy cập camera trước khi mở camera stream
  Future<void> initialize() async {
    state = state.copyWith(status: ScannerStatus.loadingModel);

    // 1. Tải mô hình AI on-device
    try {
      await _visionAiRepo.loadModel();
    } catch (e) {
      debugPrint('[ScannerController] Error loading AI model: $e');
    }
    if (!ref.mounted) return;
    state = state.copyWith(
      ai: state.ai.copyWith(
        modelStatus: _visionAiRepo.modelStatus,
        modelError: _visionAiRepo.modelError,
        labelCount: _visionAiRepo.labelCount,
      ),
    );

    // 2. Kiểm tra và xin cấp quyền Camera
    final status = await Permission.camera.status;
    if (!ref.mounted) return;
    if (status.isGranted) {
      await startCamera();
    } else if (status.isPermanentlyDenied) {
      state = state.copyWith(
        status: ScannerStatus.permissionPermanentlyDenied,
        errorMessage: 'Quyền truy cập Camera đã bị từ chối vĩnh viễn. Vui lòng mở Cài đặt để cấp quyền.',
      );
    } else {
      await requestPermission();
    }
  }

  /// Yêu cầu cấp quyền Camera từ hệ thống
  Future<void> requestPermission() async {
    state = state.copyWith(status: ScannerStatus.requestingPermission);

    final status = await Permission.camera.request();
    if (!ref.mounted) return;
    if (status.isGranted) {
      await startCamera();
    } else if (status.isPermanentlyDenied) {
      state = state.copyWith(
        status: ScannerStatus.permissionPermanentlyDenied,
        errorMessage: 'Quyền Camera bị từ chối vĩnh viễn. Vui lòng cấp quyền trong Cài đặt thiết bị.',
      );
    } else {
      state = state.copyWith(
        status: ScannerStatus.permissionDenied,
        errorMessage: 'Ứng dụng cần quyền Camera để quét mã bề mặt & khảo sát hiện trường.',
      );
    }
  }

  /// Mở màn hình cài đặt của ứng dụng
  Future<bool> openSettings() async {
    return openAppSettings();
  }

  /// Bắt đầu stream camera
  Future<void> startCamera() => _enqueueCamera(() async {
    try {
      await _repository.start();
      if (!ref.mounted) return;
      state = state.copyWith(
        status: ScannerStatus.scanning,
        errorMessage: null,
      );
    } catch (e) {
      debugPrint('[ScannerController] Lỗi khi start camera: $e');
      if (!ref.mounted) return;
      state = state.copyWith(
        status: ScannerStatus.error,
        errorMessage: 'Không thể khởi động camera: $e',
      );
    }
  });

  /// Tạm dừng stream camera
  Future<void> stopCamera() => _enqueueCamera(() async {
    try {
      await _repository.stop();
      if (!ref.mounted) return;
      if (state.status == ScannerStatus.scanning) {
        state = state.copyWith(status: ScannerStatus.paused);
      }
    } catch (e) {
      debugPrint('[ScannerController] Lỗi khi stop camera: $e');
    }
  });

  /// Xử lý khi ứng dụng chuyển sang nền
  Future<void> onAppInactive() async {
    if (state.status == ScannerStatus.scanning) {
      _wasScanningBeforeInactive = true;
      await _enqueueCamera(() async {
        try {
          await _repository.stop();
          if (!ref.mounted) return;
          state = state.copyWith(status: ScannerStatus.paused);
          debugPrint('[ScannerController] App inactive: Camera đã dừng.');
        } catch (e) {
          debugPrint('[ScannerController] Lỗi dừng camera khi inactive: $e');
        }
      });
    }
  }

  /// Xử lý khi ứng dụng quay trở lại foreground
  Future<void> onAppResumed() async {
    if (state.status == ScannerStatus.permissionDenied ||
        state.status == ScannerStatus.permissionPermanentlyDenied) {
      final status = await Permission.camera.status;
      if (!ref.mounted) return;
      if (status.isGranted) {
        await startCamera();
        return;
      }
    }

    if (_wasScanningBeforeInactive) {
      _wasScanningBeforeInactive = false;
      await startCamera();
      debugPrint('[ScannerController] App resumed: Camera đã khởi động lại.');
    }
  }

  /// Lượt AI đang chạy (nếu có), để bước đo chờ lượt đó xong.
  Future<VisionAnalysis>? _inFlight;

  /// Khung gần nhất AI thấy hư hỏng (dùng khi không quét được thẻ QR).
  VisionAnalysis? _lastDamageAnalysis;

  /// Ảnh của khung gần nhất AI đã phân tích, kèm kết quả của chính khung đó
  /// (để nút Chụp lấy ảnh minh chứng khi không quét được mã).
  Uint8List? _lastFrame;
  VisionAnalysis? _lastFrameAnalysis;

  /// Chụp khung hình hiện tại làm ảnh minh chứng (nút "Chụp"), dùng cả khi AI
  /// không nhận ra hư hỏng hay không quét được thẻ QR.
  ///
  /// Có vùng AI khoanh thì ảnh được tô mask; số đo lấy từ khung đo thẻ QR nếu
  /// đã quét được mã, không thì chỉ mang loại hư hỏng (số đo để nhập tay).
  /// `null` khi camera chưa gửi khung hình nào.
  Future<CapturedShot?> captureShot() async {
    if (state.status == ScannerStatus.success && state.successFrame != null) {
      return CapturedShot(
        photo: state.evidenceFrame ?? state.successFrame!,
        measurement: state.measurement,
      );
    }
    final frame = _lastFrame;
    if (frame == null || frame.isEmpty) return null;
    final detections = _lastFrameAnalysis?.detections ?? const <Detection>[];
    var photo = frame;
    if (detections.any((d) => d.mask != null)) {
      photo = await _renderEvidence(frame, detections) ?? frame;
    }
    if (!ref.mounted) return null;
    final m = detections.isEmpty
        ? null
        : _measurer.measure(detections: detections, frameShortSidePx: 0);
    return CapturedShot(
      photo: photo,
      measurement: m == null || m.isEmpty ? null : m,
    );
  }

  /// Không có thẻ QR làm thước đo: vẫn chuyển các loại hư hỏng AI vừa thấy
  /// sang phiếu, số đo để 0 cho kiểm tra viên nhập tay. `null` khi AI không
  /// thấy hư hỏng nào.
  FrameMeasurement? measurementWithoutMarker() {
    final analysis = _lastDamageAnalysis;
    if (analysis == null || state.detectedObjects.isEmpty) return null;
    final m = _measurer.measure(
      detections: analysis.detections,
      frameShortSidePx: 0,
    );
    return m.isEmpty ? null : m;
  }

  /// Kích thước khung hình AI vừa phân tích (ưu tiên số AI báo về).
  static Size _frameSizeOf(VisionAnalysis a, MobileScannerCapture capture) =>
      a.frameWidth > 0 && a.frameHeight > 0
      ? Size(a.frameWidth.toDouble(), a.frameHeight.toDouble())
      : capture.size;

  static const _measurer = DamageMeasurer(
    cropFraction: AiConfig.cropFraction,
    damageTypeByClass: AiConfig.damageTypeByClass,
  );

  /// Chạy AI trên một khung (ảnh cắt sẵn từ iOS nếu có).
  Future<VisionAnalysis> _analyze(MobileScannerCapture capture) {
    // iOS (bản vá mobile_scanner) gửi kèm ảnh đã cắt theo khung quét.
    final raw = capture.raw;
    final squareRgb = raw is Map ? raw['aiInput'] : null;
    return _visionAiRepo.analyze(
      capture.image!,
      squareRgb: squareRgb is Uint8List ? squareRgb : null,
      frameWidth: capture.size.width.round(),
      frameHeight: capture.size.height.round(),
    );
  }

  /// Phân tích frame ảnh camera on-device với cơ chế bảo vệ CPU.
  ///
  /// Trả về kết quả của chính khung này, hoặc `null` khi khung không có ảnh,
  /// bị bỏ vì AI còn bận, hoặc lỗi.
  Future<VisionAnalysis?> processCameraFrame(
    MobileScannerCapture capture,
  ) async {
    final imageBytes = capture.image;
    if (imageBytes == null || imageBytes.isEmpty) {
      state = state.copyWith(
        ai: state.ai.copyWith(
          framesReceived: state.ai.framesReceived + 1,
          framesWithoutImage: state.ai.framesWithoutImage + 1,
        ),
      );
      return null;
    }
    // Cơ chế bảo vệ CPU: Bỏ qua frame (drop frame) nếu AI đang bận inference
    if (_isAnalyzing) {
      state = state.copyWith(
        ai: state.ai.copyWith(
          framesReceived: state.ai.framesReceived + 1,
          framesSkipped: state.ai.framesSkipped + 1,
        ),
      );
      return null;
    }
    state = state.copyWith(
      ai: state.ai.copyWith(framesReceived: state.ai.framesReceived + 1),
    );
    _isAnalyzing = true;
    try {
      final run = _analyze(capture);
      _inFlight = run;
      final analysis = await run;
      // Đã rời màn Quét trong lúc AI xử lý khung này.
      if (!ref.mounted) return analysis;
      _lastFrame = imageBytes;
      _lastFrameAnalysis = analysis;
      final objects = analysis.labels;
      final ai = state.ai.copyWith(
        framesAnalyzed: state.ai.framesAnalyzed + 1,
        last: analysis,
      );
      if (objects.isNotEmpty) {
        _emptyFrames = 0;
        if (analysis.detections.isNotEmpty) _lastDamageAnalysis = analysis;
        state = state.copyWith(
          detectedObjects: objects,
          ai: ai,
          // Sau khi quét được mã, vùng tô là của khung đo (xem _measure).
          regions: state.status == ScannerStatus.success
              ? null
              : analysis.detections,
          regionsFrameSize: state.status == ScannerStatus.success
              ? null
              : _frameSizeOf(analysis, capture),
        );
      } else if (state.detectedObjects.isNotEmpty &&
          ++_emptyFrames >= _clearAfterEmptyFrames) {
        _emptyFrames = 0;
        state = state.copyWith(
          detectedObjects: const [],
          ai: ai,
          regions: state.status == ScannerStatus.success ? null : const [],
        );
      } else {
        state = state.copyWith(ai: ai);
      }
      return analysis;
    } catch (e) {
      debugPrint('[ScannerController] Error during AI inference: $e');
      return null;
    } finally {
      _isAnalyzing = false;
      _inFlight = null;
    }
  }

  /// Xử lý sự kiện khi MobileScanner phát hiện mã
  void onBarcodeScanned(BarcodeCapture capture) {
    // Kích hoạt phân tích AI trên frame ảnh camera song song
    final analysis = processCameraFrame(capture);

    if (state.status != ScannerStatus.scanning) return;

    for (final barcode in capture.barcodes) {
      final result = _processUseCase.execute(barcode);
      if (result != null) {
        unawaited(_enqueueCamera(_repository.stop));
        state = state.copyWith(
          status: ScannerStatus.success,
          latestResult: result,
          successFrame: capture.image,
          clearMeasurement: true,
          clearEvidenceFrame: true,
          regions: const [],
        );
        unawaited(_measure(capture, barcode, analysis));
        break;
      }
    }
  }

  /// Đo hư hỏng trên khung vừa quét được mã: thẻ QR là thước đo, AI cho
  /// vùng hư hỏng.
  Future<void> _measure(
    BarcodeCapture capture,
    Barcode barcode,
    Future<VisionAnalysis?> pending,
  ) async {
    if (capture.image == null || capture.image!.isEmpty) return;
    state = state.copyWith(isMeasuring: true);
    VisionAnalysis? analysis;
    try {
      analysis = await pending;
      if (analysis == null) {
        // Khung bị bỏ vì AI đang bận khung trước: chờ lượt đó rồi phân tích
        // lại chính khung có mã (camera đã dừng nên không còn khung mới).
        final busy = _inFlight;
        if (busy != null) await busy.then((_) {}, onError: (_) {});
        if (!ref.mounted) return;
        _isAnalyzing = true;
        try {
          analysis = await _analyze(capture);
        } finally {
          _isAnalyzing = false;
        }
      }
    } catch (e) {
      debugPrint('[ScannerController] Không đo được khung quét: $e');
    }
    if (!ref.mounted) return;
    if (analysis == null) {
      state = state.copyWith(isMeasuring: false);
      return;
    }
    final size = capture.size;
    final measurement = _measurer.measure(
      detections: analysis.detections,
      frameShortSidePx: math.min(size.width, size.height),
      scale: MarkerScale.fromCorners(barcode.corners, AiConfig.markerSizeCm),
    );
    state = state.copyWith(
      isMeasuring: false,
      measurement: measurement,
      regions: analysis.detections,
      regionsFrameSize: _frameSizeOf(analysis, capture),
    );
    if (analysis.detections.any((d) => d.mask != null)) {
      final frame = capture.image!;
      final evidence = await _renderEvidence(frame, analysis.detections);
      // Bỏ nếu đã rời màn hoặc đã quét tiếp sang mã khác.
      if (!ref.mounted || !identical(state.successFrame, frame)) return;
      if (evidence != null) state = state.copyWith(evidenceFrame: evidence);
    }
  }

  Future<Uint8List?> _renderEvidence(
    Uint8List frame,
    List<Detection> detections,
  ) async {
    try {
      return await ref.read(damageEvidenceRendererProvider)(frame, detections);
    } catch (e) {
      debugPrint('[ScannerController] Không tô được ảnh minh chứng: $e');
      return null;
    }
  }

  /// Tiếp tục quét mã tiếp theo
  Future<void> resumeScanning() async {
    state = state.copyWith(
      latestResult: null,
      clearSuccessFrame: true,
      errorMessage: null,
      clearMeasurement: true,
      isMeasuring: false,
      regions: const [],
      clearEvidenceFrame: true,
    );
    await startCamera();
  }

  /// Tạm dừng quét
  Future<void> pauseScanning() async {
    await stopCamera();
  }

  /// Bật/tắt đèn Flash
  Future<void> toggleTorch() async {
    try {
      await _repository.toggleTorch();
      state = state.copyWith(isTorchOn: !state.isTorchOn);
    } catch (e) {
      // Ignored if torch not supported on device
    }
  }

  /// Đổi camera trước/sau
  Future<void> switchCamera() async {
    try {
      await _repository.switchCamera();
    } catch (e) {
      // Ignored
    }
  }
}
