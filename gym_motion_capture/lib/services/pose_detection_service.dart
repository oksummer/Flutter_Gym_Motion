import 'package:camera/camera.dart';
import 'package:flutter/services.dart';
import 'dart:ui' as ui;
import 'dart:developer' as developer;
import 'dart:math' as math;

import 'package:google_mlkit_pose_detection/google_mlkit_pose_detection.dart';

/// 姿态关键点模型
class PoseKeypoint {
  final String name;
  final double x;
  final double y;
  final double confidence;

  PoseKeypoint({
    required this.name,
    required this.x,
    required this.y,
    required this.confidence,
  });

  /// 转换为屏幕坐标 (归一化为 0-1)
  ({double x, double y}) toNormalizedCoords(int imageWidth, int imageHeight) {
    return (x: x / imageWidth, y: y / imageHeight);
  }
}

class PoseDetectionService {
  static final PoseDetectionService _instance =
      PoseDetectionService._internal();
  static const Set<String> _fingerKeypoints = {
    'left_pinky',
    'left_index',
    'left_thumb',
    'right_pinky',
    'right_index',
    'right_thumb',
  };
  static const Set<String> _wristKeypoints = {'left_wrist', 'right_wrist'};
  static const Set<String> _faceKeypoints = {
    'nose',
    'left_eye_inner',
    'left_eye',
    'left_eye_outer',
    'right_eye_inner',
    'right_eye',
    'right_eye_outer',
    'left_ear',
    'right_ear',
    'mouth_left',
    'mouth_right',
  };

  late PoseDetector _poseDetector;
  bool _isInitialized = false;
  PoseDetectionModel _currentModel = PoseDetectionModel.base;

  /// 最后检测的关键点
  List<PoseKeypoint> _lastKeypoints = [];
  Map<String, PoseKeypoint> _smoothedKeypoints = <String, PoseKeypoint>{};

  factory PoseDetectionService() {
    return _instance;
  }

  PoseDetectionService._internal();

  bool get isInitialized => _isInitialized;
  List<PoseKeypoint> get lastKeypoints => _lastKeypoints;
  PoseDetectionModel get currentModel => _currentModel;
  bool get isAccurateMode => _currentModel == PoseDetectionModel.accurate;

  /// 切换检测模型（快速 / 准确）
  Future<void> switchModel(PoseDetectionModel model) async {
    if (_currentModel == model && _isInitialized) {
      return;
    }
    if (_isInitialized) {
      try {
        await _poseDetector.close();
      } catch (_) {}
      _isInitialized = false;
    }
    _currentModel = model;
    _smoothedKeypoints.clear();
    await initialize();
  }

  /// 初始化姿态检测器
  Future<void> initialize() async {
    try {
      final options = PoseDetectorOptions(model: _currentModel);
      _poseDetector = PoseDetector(options: options);
      _isInitialized = true;
      developer.log(
        '姿态检测器初始化成功 (${_currentModel == PoseDetectionModel.accurate ? '准确' : '快速'}模式)',
      );
    } catch (e) {
      developer.log('姿态检测器初始化失败: $e');
      _isInitialized = false;
      rethrow;
    }
  }

  /// 检测图像中的姿态关键点
  Future<List<PoseKeypoint>> detectPose(
    CameraImage image, {
    required int sensorOrientation,
    required CameraLensDirection lensDirection,
    required DeviceOrientation deviceOrientation,
  }) async {
    try {
      if (!_isInitialized) {
        await initialize();
      }

      // 将 CameraImage 转换为 InputImage
      final inputImage = _convertCameraImageToInputImage(
        image,
        sensorOrientation: sensorOrientation,
        lensDirection: lensDirection,
        deviceOrientation: deviceOrientation,
      );
      if (inputImage == null) {
        return [];
      }

      // 检测姿态
      final poses = await _poseDetector.processImage(inputImage);

      // 提取关键点
      _lastKeypoints = _smoothPoseKeypoints(_extractKeypoints(poses));
      return _lastKeypoints;
    } catch (e) {
      developer.log('姿态检测失败: $e');
      return [];
    }
  }

  /// 从文件检测姿态
  Future<List<PoseKeypoint>> detectPoseFromFile(String imagePath) async {
    try {
      if (!_isInitialized) {
        await initialize();
      }

      final inputImage = InputImage.fromFilePath(imagePath);
      final poses = await _poseDetector.processImage(inputImage);

      _lastKeypoints = _smoothPoseKeypoints(_extractKeypoints(poses));
      return _lastKeypoints;
    } catch (e) {
      developer.log('从文件检测姿态失败: $e');
      return [];
    }
  }

  /// 获取姿态信息文本
  String getPoseInfo() {
    if (_lastKeypoints.isEmpty) {
      return '未检测到人体';
    }

    return '检测到 ${_lastKeypoints.length} 个关键点';
  }

  /// 从 Pose 对象提取关键点
  List<PoseKeypoint> _extractKeypoints(List<Pose> poses) {
    if (poses.isEmpty) {
      return [];
    }

    final pose = poses.first;
    final keypoints = <PoseKeypoint>[];

    // 关键点名称映射
    const keypointNames = {
      PoseLandmarkType.nose: 'nose',
      PoseLandmarkType.leftEyeInner: 'left_eye_inner',
      PoseLandmarkType.leftEye: 'left_eye',
      PoseLandmarkType.leftEyeOuter: 'left_eye_outer',
      PoseLandmarkType.rightEyeInner: 'right_eye_inner',
      PoseLandmarkType.rightEye: 'right_eye',
      PoseLandmarkType.rightEyeOuter: 'right_eye_outer',
      PoseLandmarkType.leftEar: 'left_ear',
      PoseLandmarkType.rightEar: 'right_ear',
      PoseLandmarkType.leftMouth: 'mouth_left',
      PoseLandmarkType.rightMouth: 'mouth_right',
      PoseLandmarkType.leftShoulder: 'left_shoulder',
      PoseLandmarkType.rightShoulder: 'right_shoulder',
      PoseLandmarkType.leftElbow: 'left_elbow',
      PoseLandmarkType.rightElbow: 'right_elbow',
      PoseLandmarkType.leftWrist: 'left_wrist',
      PoseLandmarkType.rightWrist: 'right_wrist',
      PoseLandmarkType.leftPinky: 'left_pinky',
      PoseLandmarkType.rightPinky: 'right_pinky',
      PoseLandmarkType.leftIndex: 'left_index',
      PoseLandmarkType.rightIndex: 'right_index',
      PoseLandmarkType.leftThumb: 'left_thumb',
      PoseLandmarkType.rightThumb: 'right_thumb',
      PoseLandmarkType.leftHip: 'left_hip',
      PoseLandmarkType.rightHip: 'right_hip',
      PoseLandmarkType.leftKnee: 'left_knee',
      PoseLandmarkType.rightKnee: 'right_knee',
      PoseLandmarkType.leftAnkle: 'left_ankle',
      PoseLandmarkType.rightAnkle: 'right_ankle',
      PoseLandmarkType.leftHeel: 'left_heel',
      PoseLandmarkType.rightHeel: 'right_heel',
      PoseLandmarkType.leftFootIndex: 'left_foot_index',
      PoseLandmarkType.rightFootIndex: 'right_foot_index',
    };

    // 手部关键点比躯干更容易抖动，单独提高门槛可减少前置镜头漂移。
    for (final entry in pose.landmarks.entries) {
      final landmark = entry.value;
      final name = keypointNames[entry.key] ?? 'unknown';
      if (landmark.likelihood >= _minimumConfidenceFor(name)) {
        keypoints.add(
          PoseKeypoint(
            name: name,
            x: landmark.x,
            y: landmark.y,
            confidence: landmark.likelihood,
          ),
        );
      }
    }

    return _stabilizeExtremities(keypoints);
  }

  List<PoseKeypoint> _smoothPoseKeypoints(List<PoseKeypoint> keypoints) {
    if (keypoints.isEmpty) {
      _smoothedKeypoints.clear();
      return keypoints;
    }

    final bodyScale = _estimateBodyScale(keypoints);
    final nextSmoothed = <String, PoseKeypoint>{};
    final result = <PoseKeypoint>[];

    for (final keypoint in keypoints) {
      final previous = _smoothedKeypoints[keypoint.name];
      final constrained = _clampFrameJump(keypoint, previous, bodyScale);
      final blend = _resolveBlendFactor(constrained);

      final smoothed = previous == null
          ? constrained
          : PoseKeypoint(
              name: constrained.name,
              x: previous.x + (constrained.x - previous.x) * blend,
              y: previous.y + (constrained.y - previous.y) * blend,
              confidence: constrained.confidence,
            );

      nextSmoothed[smoothed.name] = smoothed;
      result.add(smoothed);
    }

    _smoothedKeypoints = nextSmoothed;
    return result;
  }

  double _minimumConfidenceFor(String name) {
    if (_fingerKeypoints.contains(name)) {
      return 0.58;
    }
    if (_wristKeypoints.contains(name)) {
      return 0.48;
    }
    if (_faceKeypoints.contains(name)) {
      return 0.4;
    }
    return 0.34;
  }

  List<PoseKeypoint> _stabilizeExtremities(List<PoseKeypoint> keypoints) {
    if (keypoints.isEmpty) {
      return keypoints;
    }

    final byName = {for (final keypoint in keypoints) keypoint.name: keypoint};

    return keypoints
        .map((keypoint) {
          if (!_fingerKeypoints.contains(keypoint.name)) {
            return keypoint;
          }

          final wristName = keypoint.name.startsWith('left_')
              ? 'left_wrist'
              : 'right_wrist';
          final elbowName = keypoint.name.startsWith('left_')
              ? 'left_elbow'
              : 'right_elbow';
          final wrist = byName[wristName];
          final elbow = byName[elbowName];

          if (wrist == null || elbow == null) {
            return keypoint;
          }

          final fingerDistance = _distanceBetween(keypoint, wrist);
          final forearmLength = _distanceBetween(wrist, elbow);
          final maxFingerRadius = math.max(forearmLength * 0.46, 24.0);

          if (fingerDistance <= maxFingerRadius || fingerDistance == 0) {
            return keypoint;
          }

          final ratio = maxFingerRadius / fingerDistance;
          return PoseKeypoint(
            name: keypoint.name,
            x: wrist.x + (keypoint.x - wrist.x) * ratio,
            y: wrist.y + (keypoint.y - wrist.y) * ratio,
            confidence: keypoint.confidence,
          );
        })
        .toList(growable: false);
  }

  double _resolveBlendFactor(PoseKeypoint keypoint) {
    final confidenceBonus =
        ((keypoint.confidence - 0.5).clamp(0.0, 0.45)) * 0.25;

    if (_fingerKeypoints.contains(keypoint.name)) {
      return (0.34 + confidenceBonus).clamp(0.34, 0.48);
    }
    if (_wristKeypoints.contains(keypoint.name)) {
      return (0.42 + confidenceBonus).clamp(0.42, 0.58);
    }
    return (0.68 + confidenceBonus).clamp(0.68, 0.8);
  }

  PoseKeypoint _clampFrameJump(
    PoseKeypoint current,
    PoseKeypoint? previous,
    double bodyScale,
  ) {
    if (previous == null) {
      return current;
    }

    double maxJump = double.infinity;
    if (_fingerKeypoints.contains(current.name)) {
      maxJump = math.max(bodyScale * 0.24, 18.0);
    } else if (_wristKeypoints.contains(current.name)) {
      maxJump = math.max(bodyScale * 0.3, 24.0);
    }

    if (!maxJump.isFinite) {
      return current;
    }

    final deltaX = current.x - previous.x;
    final deltaY = current.y - previous.y;
    final deltaDistance = math.sqrt(deltaX * deltaX + deltaY * deltaY);

    if (deltaDistance <= maxJump || deltaDistance == 0) {
      return current;
    }

    final ratio = maxJump / deltaDistance;
    return PoseKeypoint(
      name: current.name,
      x: previous.x + deltaX * ratio,
      y: previous.y + deltaY * ratio,
      confidence: current.confidence,
    );
  }

  double _estimateBodyScale(List<PoseKeypoint> keypoints) {
    final byName = {for (final keypoint in keypoints) keypoint.name: keypoint};
    final shoulderWidth = _distanceBetweenNamed(
      byName,
      'left_shoulder',
      'right_shoulder',
    );
    final hipWidth = _distanceBetweenNamed(byName, 'left_hip', 'right_hip');
    final torsoHeight = _averageDistanceBetweenNamed(byName, const [
      ('left_shoulder', 'left_hip'),
      ('right_shoulder', 'right_hip'),
    ]);

    final values = [shoulderWidth, hipWidth, torsoHeight].whereType<double>();

    if (values.isEmpty) {
      return 120.0;
    }

    return values.reduce((sum, value) => sum + value) / values.length;
  }

  double? _distanceBetweenNamed(
    Map<String, PoseKeypoint> byName,
    String first,
    String second,
  ) {
    final firstPoint = byName[first];
    final secondPoint = byName[second];
    if (firstPoint == null || secondPoint == null) {
      return null;
    }
    return _distanceBetween(firstPoint, secondPoint);
  }

  double? _averageDistanceBetweenNamed(
    Map<String, PoseKeypoint> byName,
    List<(String, String)> pairs,
  ) {
    final values = <double>[];
    for (final (first, second) in pairs) {
      final distance = _distanceBetweenNamed(byName, first, second);
      if (distance != null) {
        values.add(distance);
      }
    }

    if (values.isEmpty) {
      return null;
    }

    return values.reduce((sum, value) => sum + value) / values.length;
  }

  double _distanceBetween(PoseKeypoint first, PoseKeypoint second) {
    final dx = first.x - second.x;
    final dy = first.y - second.y;
    return math.sqrt(dx * dx + dy * dy);
  }

  /// 将 CameraImage 转换为 InputImage
  InputImage? _convertCameraImageToInputImage(
    CameraImage image, {
    required int sensorOrientation,
    required CameraLensDirection lensDirection,
    required DeviceOrientation deviceOrientation,
  }) {
    try {
      final rotation = _resolveInputImageRotation(
        sensorOrientation: sensorOrientation,
        lensDirection: lensDirection,
        deviceOrientation: deviceOrientation,
      );

      // 对于 NV21 格式
      if (image.format.group == ImageFormatGroup.nv21 ||
          image.format.group == ImageFormatGroup.yuv420) {
        final bytes = _cameraImageToNv21(image);
        if (bytes == null) {
          return null;
        }

        // 使用 InputImage.fromBytes 的新 API
        return InputImage.fromBytes(
          bytes: bytes,
          metadata: InputImageMetadata(
            size: ui.Size(image.width.toDouble(), image.height.toDouble()),
            rotation: rotation,
            format: InputImageFormat.nv21,
            bytesPerRow: image.planes[0].bytesPerRow,
          ),
        );
      }

      // 对于其他格式
      return null;
    } catch (e) {
      developer.log('图像转换失败: $e');
      return null;
    }
  }

  Uint8List? _cameraImageToNv21(CameraImage image) {
    if (image.planes.isEmpty) {
      return null;
    }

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

  InputImageRotation _resolveInputImageRotation({
    required int sensorOrientation,
    required CameraLensDirection lensDirection,
    required DeviceOrientation deviceOrientation,
  }) {
    final deviceRotation = switch (deviceOrientation) {
      DeviceOrientation.portraitUp => 0,
      DeviceOrientation.landscapeLeft => 90,
      DeviceOrientation.portraitDown => 180,
      DeviceOrientation.landscapeRight => 270,
    };

    final rotationDegrees = lensDirection == CameraLensDirection.front
        ? (sensorOrientation + deviceRotation) % 360
        : (sensorOrientation - deviceRotation + 360) % 360;

    return switch (rotationDegrees) {
      90 => InputImageRotation.rotation90deg,
      180 => InputImageRotation.rotation180deg,
      270 => InputImageRotation.rotation270deg,
      _ => InputImageRotation.rotation0deg,
    };
  }

  /// 释放资源
  Future<void> dispose() async {
    try {
      await _poseDetector.close();
      _isInitialized = false;
      _lastKeypoints = [];
      _smoothedKeypoints.clear();
      developer.log('姿态检测器已释放');
    } catch (e) {
      developer.log('释放姿态检测器失败: $e');
      rethrow;
    }
  }
}
