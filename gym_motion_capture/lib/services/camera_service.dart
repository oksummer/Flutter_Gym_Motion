import 'package:camera/camera.dart';

class CameraService {
  static final CameraService _instance = CameraService._internal();

  CameraController? _controller;
  List<CameraDescription> _cameras = [];
  CameraLensDirection _currentLensDirection = CameraLensDirection.front;
  bool _isInitialized = false;
  bool _isStreamingFrames = false;

  factory CameraService() {
    return _instance;
  }

  CameraService._internal();

  CameraController? get controller => _controller;
  bool get isInitialized => _isInitialized;
  CameraLensDirection get currentLensDirection => _currentLensDirection;

  /// 初始化前置摄像头
  Future<void> initializeFFCamera() async {
    return initializeCamera(preferredLensDirection: CameraLensDirection.front);
  }

  /// 初始化指定方向摄像头
  Future<void> initializeCamera({
    required CameraLensDirection preferredLensDirection,
  }) async {
    try {
      _cameras = await availableCameras();
      final targetCamera = _cameras.firstWhere(
        (camera) => camera.lensDirection == preferredLensDirection,
        orElse: () => _cameras.first,
      );

      await _initializeControllerWithCamera(targetCamera);
    } catch (e) {
      print('✗ 摄像头初始化失败: $e');
      _isInitialized = false;
      rethrow;
    }
  }

  /// 切换前后摄像头
  Future<void> switchCamera() async {
    try {
      if (_cameras.isEmpty) {
        _cameras = await availableCameras();
      }

      final targetLensDirection =
          _currentLensDirection == CameraLensDirection.front
          ? CameraLensDirection.back
          : CameraLensDirection.front;

      final targetCamera = _cameras.firstWhere(
        (camera) => camera.lensDirection == targetLensDirection,
        orElse: () => _cameras.firstWhere(
          (camera) => camera.lensDirection != _currentLensDirection,
          orElse: () => _cameras.first,
        ),
      );

      if (_controller != null && _controller!.value.isStreamingImages) {
        await _controller!.stopImageStream();
      }
      _isStreamingFrames = false;

      await _controller?.dispose();
      _controller = null;

      await _initializeControllerWithCamera(targetCamera);
      print(
        '✓ 已切换到${_currentLensDirection == CameraLensDirection.front ? '前置' : '后置'}摄像头',
      );
    } catch (e) {
      print('✗ 切换摄像头失败: $e');
      rethrow;
    }
  }

  Future<void> _initializeControllerWithCamera(CameraDescription camera) async {
    _controller = CameraController(
      camera,
      ResolutionPreset.medium,
      enableAudio: false,
      imageFormatGroup: ImageFormatGroup.nv21,
    );

    await _controller?.initialize();
    _currentLensDirection = camera.lensDirection;
    _isInitialized = true;

    print(
      '✓ ${_currentLensDirection == CameraLensDirection.front ? '前置' : '后置'}摄像头初始化成功',
    );
  }

  /// 启动摄像头预览
  Future<void> startPreview() async {
    try {
      if (_controller != null &&
          _controller!.value.isInitialized &&
          !_isStreamingFrames) {
        await _controller?.startImageStream((image) {
          // 图像流处理将在姿态检测服务中进行
        });
        _isStreamingFrames = true;
        print('✓ 摄像头预览已启动');
      }
    } catch (e) {
      print('✗ 启动预览失败: $e');
      rethrow;
    }
  }

  /// 停止摄像头预览
  Future<void> stopPreview() async {
    try {
      if (_controller != null && _isStreamingFrames) {
        await _controller?.stopImageStream();
        _isStreamingFrames = false;
        print('✓ 摄像头预览已停止');
      }
    } catch (e) {
      print('✗ 停止预览失败: $e');
      rethrow;
    }
  }

  /// 拍照
  Future<XFile?> takePicture() async {
    try {
      if (_controller != null && _isInitialized) {
        final picture = await _controller!.takePicture();
        print('✓ 照片已拍摄');
        return picture;
      }
      return null;
    } catch (e) {
      print('✗ 拍照失败: $e');
      rethrow;
    }
  }

  /// 关闭摄像头
  Future<void> dispose() async {
    try {
      if (_controller != null) {
        await _controller?.dispose();
        _controller = null;
        _isInitialized = false;
        _isStreamingFrames = false;
        print('✓ 摄像头已关闭');
      }
    } catch (e) {
      print('✗ 关闭摄像头失败: $e');
      rethrow;
    }
  }
}
