import 'package:camera/camera.dart';

/// Singleton to pre-initialize the device camera so AR views open faster.
class CameraWarmup {
  CameraWarmup._();
  static final CameraWarmup instance = CameraWarmup._();

  CameraController? _controller;
  Future<void>? _initFuture;

  /// Start warming up the back camera in the background.
  Future<void> warmUp() {
    _initFuture ??= _init();
    return _initFuture!;
  }

  Future<void> _init() async {
    final cameras = await availableCameras();
    if (cameras.isEmpty) return;

    // Prefer back camera when available for navigation context
    final back = cameras.firstWhere(
      (c) => c.lensDirection == CameraLensDirection.back,
      orElse: () => cameras.first,
    );

    final controller = CameraController(
      back,
      // Medium starts faster than high and is adequate for AR overlays
      ResolutionPreset.medium,
      enableAudio: false,
    );
    await controller.initialize();
    _controller = controller;
  }

  /// A ready-to-use controller if warmUp has completed.
  CameraController? get controller => _controller;

  /// Dispose the warmed controller (rarely needed; keep for app shutdown).
  Future<void> dispose() async {
    await _controller?.dispose();
    _controller = null;
    _initFuture = null;
  }
}
