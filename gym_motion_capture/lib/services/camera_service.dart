import 'dart:typed_data';
import 'dart:ui';

import 'package:camera/camera.dart';
import 'package:flutter/services.dart' show DeviceOrientation;
import 'package:google_mlkit_pose_detection/google_mlkit_pose_detection.dart';

/// 相机服务 - 管理摄像头初始化、预览和图像流
class CameraService {
  CameraController? _controller;
  bool _isInitializing = false;
  List<CameraDescription>? _cameras;
  CameraDescription? _activeCamera;

  CameraController? get controller => _controller;
  bool get isInitialized => _controller?.value.isInitialized ?? false;
  bool get isInitializing => _isInitializing;
  bool get isRecordingVideo => _controller?.value.isRecordingVideo ?? false;

  /// 初始化后置摄像头
  Future<CameraController?> initializeCamera() async {
    if (_controller != null && _controller!.value.isInitialized) {
      return _controller;
    }
    if (_isInitializing) {
      return null;
    }

    _isInitializing = true;
    try {
      final cameras = await _loadCameras();
      if (cameras.isEmpty) {
        return null;
      }

      final preferred =
          _activeCamera ??
          cameras.firstWhere(
            (camera) => camera.lensDirection == CameraLensDirection.back,
            orElse: () => cameras.first,
          );

      _controller = await _createController(preferred);
      _activeCamera = preferred;
      return _controller;
    } finally {
      _isInitializing = false;
    }
  }

  Future<bool> switchCamera() async {
    if (_isInitializing) return false;
    _isInitializing = true;
    try {
      final cameras = await _loadCameras();
      if (cameras.length < 2) return false;

      final current = _activeCamera ?? _controller?.description ?? cameras.first;
      final targetDirection =
          current.lensDirection == CameraLensDirection.front
              ? CameraLensDirection.back
              : CameraLensDirection.front;
      final target = cameras.firstWhere(
        (camera) => camera.lensDirection == targetDirection,
        orElse: () {
          final currentIndex = cameras.indexWhere((camera) {
            return camera.name == current.name;
          });
          final nextIndex = currentIndex < 0 ? 0 : (currentIndex + 1) % cameras.length;
          return cameras[nextIndex];
        },
      );

      final oldController = _controller;
      _controller = null;
      if (oldController != null && oldController.value.isRecordingVideo) {
        await oldController.stopVideoRecording();
      }
      if (oldController != null && oldController.value.isStreamingImages) {
        await oldController.stopImageStream();
      }
      await oldController?.dispose();

      _controller = await _createController(target);
      _activeCamera = target;
      return true;
    } finally {
      _isInitializing = false;
    }
  }

  Future<List<CameraDescription>> _loadCameras() async {
    return _cameras ??= await availableCameras();
  }

  Future<CameraController> _createController(CameraDescription camera) async {
    final controller = CameraController(
      camera,
      ResolutionPreset.medium,
      enableAudio: false,
      imageFormatGroup: ImageFormatGroup.nv21,
    );
    await controller.initialize();
    return controller;
  }

  /// 开始图像流
  Future<void> startImageStream(void Function(CameraImage) onFrame) async {
    final controller = _controller;
    if (controller != null && !controller.value.isStreamingImages) {
      await controller.startImageStream(onFrame);
    }
  }

  /// 停止图像流
  Future<void> stopImageStream() async {
    final controller = _controller;
    if (controller != null && controller.value.isStreamingImages) {
      await controller.stopImageStream();
    }
  }

  Future<bool> startVideoRecording({
    void Function(CameraImage)? onFrame,
  }) async {
    final controller = _controller;
    if (controller == null ||
        !controller.value.isInitialized ||
        controller.value.isRecordingVideo) {
      return false;
    }

    await controller.prepareForVideoRecording();
    await controller.startVideoRecording(onAvailable: onFrame);
    return true;
  }

  Future<XFile?> stopVideoRecording() async {
    final controller = _controller;
    if (controller == null || !controller.value.isRecordingVideo) {
      return null;
    }
    return controller.stopVideoRecording();
  }

  /// 将 CameraImage 转换为 InputImage
  InputImage? convertToInputImage(CameraImage image) {
    final controller = _controller;
    if (controller == null) return null;

    final rotation = _resolveInputImageRotation(controller);
    final format = InputImageFormat.nv21;
    final bytes = _extractNv21(image);
    if (bytes == null) return null;

    return InputImage.fromBytes(
      bytes: bytes,
      metadata: InputImageMetadata(
        size: Size(image.width.toDouble(), image.height.toDouble()),
        rotation: rotation,
        format: format,
        bytesPerRow: image.planes.first.bytesPerRow,
      ),
    );
  }

  Uint8List? _extractNv21(CameraImage image) {
    if (image.planes.isEmpty) return null;

    if (image.format.group == ImageFormatGroup.nv21 &&
        image.planes.length == 1) {
      return image.planes.first.bytes;
    }

    if (image.planes.length < 3) {
      return image.planes.first.bytes;
    }

    final width = image.width;
    final height = image.height;
    final yPlane = image.planes[0];
    final uPlane = image.planes[1];
    final vPlane = image.planes[2];
    final nv21 = Uint8List(width * height + (width * height ~/ 2));
    var offset = 0;

    for (var row = 0; row < height; row++) {
      final rowStart = row * yPlane.bytesPerRow;
      nv21.setRange(offset, offset + width, yPlane.bytes, rowStart);
      offset += width;
    }

    final chromaHeight = height ~/ 2;
    final chromaWidth = width ~/ 2;
    final uPixelStride = uPlane.bytesPerPixel ?? 1;
    final vPixelStride = vPlane.bytesPerPixel ?? 1;

    for (var row = 0; row < chromaHeight; row++) {
      final uRowStart = row * uPlane.bytesPerRow;
      final vRowStart = row * vPlane.bytesPerRow;
      for (var col = 0; col < chromaWidth; col++) {
        nv21[offset++] = vPlane.bytes[vRowStart + col * vPixelStride];
        nv21[offset++] = uPlane.bytes[uRowStart + col * uPixelStride];
      }
    }

    return nv21;
  }

  InputImageRotation _resolveInputImageRotation(CameraController controller) {
    int deviceRotation = 0;
    final orientation = controller.value.deviceOrientation;
    if (orientation == DeviceOrientation.portraitUp) {
      deviceRotation = 0;
    } else if (orientation == DeviceOrientation.landscapeLeft) {
      deviceRotation = 90;
    } else if (orientation == DeviceOrientation.portraitDown) {
      deviceRotation = 180;
    } else if (orientation == DeviceOrientation.landscapeRight) {
      deviceRotation = 270;
    }

    final sensorOrientation = controller.description.sensorOrientation;
    final isFront =
        controller.description.lensDirection == CameraLensDirection.front;
    final rotationDegrees = isFront
        ? (sensorOrientation + deviceRotation) % 360
        : (sensorOrientation - deviceRotation + 360) % 360;

    return InputImageRotationValue.fromRawValue(rotationDegrees) ??
        InputImageRotation.rotation0deg;
  }

  /// 释放资源
  Future<void> dispose() async {
    final controller = _controller;
    if (controller != null) {
      if (controller.value.isStreamingImages) {
        await controller.stopImageStream();
      }
      if (controller.value.isRecordingVideo) {
        await controller.stopVideoRecording();
      }
      await controller.dispose();
      _controller = null;
    }
  }
}
