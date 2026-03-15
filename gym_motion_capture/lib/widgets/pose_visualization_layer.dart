import 'package:flutter/material.dart';
import 'package:gym_motion_capture/services/pose_detection_service.dart';
import 'package:gym_motion_capture/constants/app_colors.dart';
import 'dart:math' as math;

/// 姿态可视化层 - 绘制关键点和骨骼连接
class PoseVisualizationLayer extends CustomPainter {
  static const Set<String> _fingerKeypoints = {
    'left_pinky',
    'left_index',
    'left_thumb',
    'right_pinky',
    'right_index',
    'right_thumb',
  };
  static const Set<String> _wristKeypoints = {'left_wrist', 'right_wrist'};

  final List<PoseKeypoint> keypoints;
  final int imageWidth;
  final int imageHeight;
  final Size canvasSize;
  final bool mirrorHorizontally;
  late final Map<String, PoseKeypoint> _keypointsByName = {
    for (final keypoint in keypoints) keypoint.name: keypoint,
  };

  PoseVisualizationLayer({
    required this.keypoints,
    required this.imageWidth,
    required this.imageHeight,
    required this.canvasSize,
    required this.mirrorHorizontally,
  });

  /// 定义骨骼连接 (关键点索引)
  static const List<(int, int)> skeletonEdges = [
    // 面部
    (1, 3), // 左眼内到左眼
    (3, 5), // 左眼到左眼外
    (4, 6), // 右眼内到右眼
    (6, 8), // 右眼到右眼外
    (1, 2), // 左眼内到右眼内
    (2, 4), // 右眼内到右眼内
    // 肩膀到臂
    (11, 13), // 左肩到左肘
    (13, 15), // 左肘到左腕
    (12, 14), // 右肩到右肘
    (14, 16), // 右肘到右腕
    // 手指
    (15, 17), // 左腕到左小指
    (15, 19), // 左腕到左食指
    (15, 21), // 左腕到左大拇指
    (16, 18), // 右腕到右小指
    (16, 20), // 右腕到右食指
    (16, 22), // 右腕到右大拇指
    // 躯干
    (11, 12), // 左肩到右肩
    (11, 23), // 左肩到左髋
    (12, 24), // 右肩到右髋
    (23, 24), // 左髋到右髋
    // 腿
    (23, 25), // 左髋到左膝
    (25, 27), // 左膝到左踝
    (27, 29), // 左踝到左脚跟
    (27, 31), // 左踝到左足尖
    (24, 26), // 右髋到右膝
    (26, 28), // 右膝到右踝
    (28, 30), // 右踝到右脚跟
    (28, 32), // 右踝到右足尖
  ];

  @override
  void paint(Canvas canvas, Size size) {
    if (keypoints.isEmpty) {
      return;
    }

    // 计算缩放因子
    final scaleX = canvasSize.width / imageWidth;
    final scaleY = canvasSize.height / imageHeight;

    // 绘制骨骼连接 (线条)
    _drawSkeleton(canvas, scaleX, scaleY);

    // 绘制关键点 (圆点)
    _drawKeypoints(canvas, scaleX, scaleY);
  }

  /// 绘制骨骼连接
  void _drawSkeleton(Canvas canvas, double scaleX, double scaleY) {
    final sizeFactor = (canvasSize.shortestSide / 360).clamp(1.0, 2.2);
    final paint = Paint()
      ..color = AppColors.primaryCyan.withValues(alpha: 0.7)
      ..strokeWidth = 3.2 * sizeFactor
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    for (final (startIdx, endIdx) in skeletonEdges) {
      // 查找对应的关键点
      final startKp = _findKeypointByIndex(startIdx);
      final endKp = _findKeypointByIndex(endIdx);

      if (startKp != null &&
          endKp != null &&
          _shouldRenderKeypoint(startKp) &&
          _shouldRenderKeypoint(endKp) &&
          _isPlausibleConnection(startKp, endKp)) {
        // 计算屏幕坐标
        final startPoint = _mapPoint(startKp, scaleX, scaleY);
        final endPoint = _mapPoint(endKp, scaleX, scaleY);

        // 根据置信度调整透明度
        final avgConfidence = (startKp.confidence + endKp.confidence) / 2;
        paint.color = AppColors.primaryCyan.withValues(
          alpha: 0.7 * (avgConfidence / 1.0),
        );

        canvas.drawLine(startPoint, endPoint, paint);
      }
    }
  }

  /// 绘制关键点
  void _drawKeypoints(Canvas canvas, double scaleX, double scaleY) {
    final sizeFactor = (canvasSize.shortestSide / 360).clamp(1.0, 2.2);
    final outerRadius = 8.0 * sizeFactor;
    final innerRadius = 5.2 * sizeFactor;
    final centerRadius = 3.2 * sizeFactor;

    for (final kp in keypoints) {
      if (!_shouldRenderKeypoint(kp)) {
        continue;
      }

      final point = _mapPoint(kp, scaleX, scaleY);
      final screenX = point.dx;
      final screenY = point.dy;

      // 外圆 (半透明背景)
      canvas.drawCircle(
        Offset(screenX, screenY),
        outerRadius,
        Paint()
          ..color = Colors.black.withValues(alpha: 0.3)
          ..style = PaintingStyle.fill,
      );

      // 内圆 (青色)
      canvas.drawCircle(
        Offset(screenX, screenY),
        innerRadius,
        Paint()
          ..color = AppColors.primaryCyan.withValues(
            alpha: 0.7 * (kp.confidence / 1.0),
          )
          ..style = PaintingStyle.fill,
      );

      // 圆框
      canvas.drawCircle(
        Offset(screenX, screenY),
        innerRadius,
        Paint()
          ..color = AppColors.primaryCyan
          ..strokeWidth = 1.4 * sizeFactor
          ..style = PaintingStyle.stroke,
      );

      // 绘制置信度指示器 (只在高置信度时显示)
      if (kp.confidence > 0.7) {
        canvas.drawCircle(
          Offset(screenX, screenY),
          centerRadius,
          Paint()
            ..color = Colors.white
            ..style = PaintingStyle.fill,
        );
      }
    }
  }

  Offset _mapPoint(PoseKeypoint keypoint, double scaleX, double scaleY) {
    final adjusted = _adjustHandPoint(keypoint);
    final mappedX = mirrorHorizontally ? imageWidth - adjusted.x : adjusted.x;
    return Offset(mappedX * scaleX, adjusted.y * scaleY);
  }

  PoseKeypoint _adjustHandPoint(PoseKeypoint keypoint) {
    String? wristName;
    String? elbowName;

    if (keypoint.name == 'left_pinky' ||
        keypoint.name == 'left_index' ||
        keypoint.name == 'left_thumb') {
      wristName = 'left_wrist';
      elbowName = 'left_elbow';
    } else if (keypoint.name == 'right_pinky' ||
        keypoint.name == 'right_index' ||
        keypoint.name == 'right_thumb') {
      wristName = 'right_wrist';
      elbowName = 'right_elbow';
    }

    if (wristName == null || elbowName == null) {
      return keypoint;
    }

    final wrist = _keypointsByName[wristName];
    final elbow = _keypointsByName[elbowName];
    if (wrist == null) {
      return keypoint;
    }

    final vectorX = keypoint.x - wrist.x;
    final vectorY = keypoint.y - wrist.y;
    final fingerDistance = math.sqrt(vectorX * vectorX + vectorY * vectorY);
    final forearmLength = elbow == null
        ? 0.0
        : math
              .sqrt(
                math.pow(wrist.x - elbow.x, 2) + math.pow(wrist.y - elbow.y, 2),
              )
              .toDouble();
    final maxDistance = math.max(forearmLength * 0.42, 26.0);

    final clampedRatio = fingerDistance > maxDistance && fingerDistance > 0
        ? maxDistance / fingerDistance
        : 1.0;

    return PoseKeypoint(
      name: keypoint.name,
      x: wrist.x + vectorX * clampedRatio,
      y: wrist.y + vectorY * clampedRatio,
      confidence: keypoint.confidence,
    );
  }

  bool _shouldRenderKeypoint(PoseKeypoint keypoint) {
    if (_fingerKeypoints.contains(keypoint.name)) {
      if (keypoint.confidence < 0.58) {
        return false;
      }

      final wrist =
          _keypointsByName[keypoint.name.startsWith('left_')
              ? 'left_wrist'
              : 'right_wrist'];
      final elbow =
          _keypointsByName[keypoint.name.startsWith('left_')
              ? 'left_elbow'
              : 'right_elbow'];
      if (wrist == null) {
        return false;
      }

      final maxDistance = elbow == null
          ? 28.0
          : math.max(_distanceBetween(wrist, elbow) * 0.48, 28.0);
      return _distanceBetween(_adjustHandPoint(keypoint), wrist) <=
          maxDistance * 1.04;
    }

    if (_wristKeypoints.contains(keypoint.name)) {
      return keypoint.confidence >= 0.48;
    }

    return keypoint.confidence >= 0.34;
  }

  bool _isPlausibleConnection(PoseKeypoint start, PoseKeypoint end) {
    final adjustedStart = _adjustHandPoint(start);
    final adjustedEnd = _adjustHandPoint(end);
    final distance = _distanceBetween(adjustedStart, adjustedEnd);
    final bodyScale = _estimateBodyScale();
    final maxDistance = _maxConnectionDistance(start.name, end.name, bodyScale);

    return distance <= maxDistance;
  }

  double _estimateBodyScale() {
    final shoulderWidth = _distanceBetweenNames(
      'left_shoulder',
      'right_shoulder',
    );
    final hipWidth = _distanceBetweenNames('left_hip', 'right_hip');
    final leftTorso = _distanceBetweenNames('left_shoulder', 'left_hip');
    final rightTorso = _distanceBetweenNames('right_shoulder', 'right_hip');

    final values = [
      shoulderWidth,
      hipWidth,
      leftTorso,
      rightTorso,
    ].whereType<double>();

    if (values.isEmpty) {
      return 140.0;
    }

    return values.reduce((sum, value) => sum + value) / values.length;
  }

  double _maxConnectionDistance(
    String startName,
    String endName,
    double bodyScale,
  ) {
    if (_fingerKeypoints.contains(startName) ||
        _fingerKeypoints.contains(endName)) {
      return math.max(bodyScale * 0.52, 32.0);
    }
    if (_wristKeypoints.contains(startName) ||
        _wristKeypoints.contains(endName)) {
      return math.max(bodyScale * 0.78, 42.0);
    }
    if (startName.contains('eye') || endName.contains('eye')) {
      return math.max(bodyScale * 0.34, 22.0);
    }
    if (startName.contains('ankle') || endName.contains('ankle')) {
      return math.max(bodyScale * 0.92, 56.0);
    }
    return math.max(bodyScale * 1.18, 68.0);
  }

  double? _distanceBetweenNames(String first, String second) {
    final firstPoint = _keypointsByName[first];
    final secondPoint = _keypointsByName[second];
    if (firstPoint == null || secondPoint == null) {
      return null;
    }
    return _distanceBetween(firstPoint, secondPoint);
  }

  double _distanceBetween(PoseKeypoint first, PoseKeypoint second) {
    final dx = first.x - second.x;
    final dy = first.y - second.y;
    return math.sqrt(dx * dx + dy * dy);
  }

  /// 根据索引查找关键点
  /// 索引对应于 PoseKeypoint 名称映射中的位置
  PoseKeypoint? _findKeypointByIndex(int index) {
    final nameMap = {
      0: 'nose',
      1: 'left_eye_inner',
      2: 'left_eye',
      3: 'left_eye_outer',
      4: 'right_eye_inner',
      5: 'right_eye',
      6: 'right_eye_outer',
      7: 'left_ear',
      8: 'right_ear',
      9: 'mouth_left',
      10: 'mouth_right',
      11: 'left_shoulder',
      12: 'right_shoulder',
      13: 'left_elbow',
      14: 'right_elbow',
      15: 'left_wrist',
      16: 'right_wrist',
      17: 'left_pinky',
      18: 'right_pinky',
      19: 'left_index',
      20: 'right_index',
      21: 'left_thumb',
      22: 'right_thumb',
      23: 'left_hip',
      24: 'right_hip',
      25: 'left_knee',
      26: 'right_knee',
      27: 'left_ankle',
      28: 'right_ankle',
      29: 'left_heel',
      30: 'right_heel',
      31: 'left_foot_index',
      32: 'right_foot_index',
    };

    final targetName = nameMap[index];
    if (targetName == null) return null;

    return _keypointsByName[targetName];
  }

  @override
  bool shouldRepaint(PoseVisualizationLayer oldDelegate) {
    return oldDelegate.keypoints != keypoints ||
        oldDelegate.imageWidth != imageWidth ||
        oldDelegate.imageHeight != imageHeight ||
        oldDelegate.canvasSize != canvasSize ||
        oldDelegate.mirrorHorizontally != mirrorHorizontally;
  }
}

/// 实时姿态显示 StatefulWidget
class PoseVisualization extends StatefulWidget {
  final List<PoseKeypoint> keypoints;
  final int imageWidth;
  final int imageHeight;
  final bool mirrorHorizontally;

  const PoseVisualization({
    super.key,
    required this.keypoints,
    required this.imageWidth,
    required this.imageHeight,
    this.mirrorHorizontally = false,
  });

  @override
  State<PoseVisualization> createState() => _PoseVisualizationState();
}

class _PoseVisualizationState extends State<PoseVisualization> {
  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        return CustomPaint(
          painter: PoseVisualizationLayer(
            keypoints: widget.keypoints,
            imageWidth: widget.imageWidth,
            imageHeight: widget.imageHeight,
            canvasSize: Size(constraints.maxWidth, constraints.maxHeight),
            mirrorHorizontally: widget.mirrorHorizontally,
          ),
          child: const SizedBox.expand(),
        );
      },
    );
  }
}
