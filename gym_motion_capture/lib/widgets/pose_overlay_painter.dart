import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:google_mlkit_pose_detection/google_mlkit_pose_detection.dart';

import '../constants/app_colors.dart';
import '../services/pose_quality.dart';

/// 姿态叠加层绘制器
class PoseOverlayPainter extends CustomPainter {
  PoseOverlayPainter({
    required this.landmarks,
    required this.imageSize,
    required this.mirrorHorizontally,
  });

  final List<PoseLandmark> landmarks;
  final Size imageSize;
  final bool mirrorHorizontally;

  static const List<(PoseLandmarkType, PoseLandmarkType)> _edges = [
    (PoseLandmarkType.leftShoulder, PoseLandmarkType.rightShoulder),
    (PoseLandmarkType.leftHip, PoseLandmarkType.rightHip),
    (PoseLandmarkType.leftShoulder, PoseLandmarkType.leftElbow),
    (PoseLandmarkType.leftElbow, PoseLandmarkType.leftWrist),
    (PoseLandmarkType.rightShoulder, PoseLandmarkType.rightElbow),
    (PoseLandmarkType.rightElbow, PoseLandmarkType.rightWrist),
    (PoseLandmarkType.leftShoulder, PoseLandmarkType.leftHip),
    (PoseLandmarkType.rightShoulder, PoseLandmarkType.rightHip),
    (PoseLandmarkType.leftHip, PoseLandmarkType.leftKnee),
    (PoseLandmarkType.leftKnee, PoseLandmarkType.leftAnkle),
    (PoseLandmarkType.rightHip, PoseLandmarkType.rightKnee),
    (PoseLandmarkType.rightKnee, PoseLandmarkType.rightAnkle),
  ];

  @override
  void paint(Canvas canvas, Size size) {
    if (landmarks.isEmpty ||
        imageSize == Size.zero ||
        !evaluatePoseQuality(landmarks).isReliable) {
      return;
    }

    final byType = {for (final lm in landmarks) lm.type: lm};
    final scaleX = size.width / imageSize.width;
    final scaleY = size.height / imageSize.height;

    final linePaint = Paint()
      ..color = AppColors.skeleton.withValues(alpha: 0.72)
      ..strokeWidth = math.max(1.4, size.shortestSide / 180)
      ..strokeCap = StrokeCap.round;

    for (final (startType, endType) in _edges) {
      final start = byType[startType];
      final end = byType[endType];
      if (start == null ||
          end == null ||
          start.likelihood < 0.35 ||
          end.likelihood < 0.35) {
        continue;
      }

      final startPoint = _mapPoint(start, scaleX, scaleY);
      final endPoint = _mapPoint(end, scaleX, scaleY);
      canvas.drawLine(startPoint, endPoint, linePaint);
    }

    final pointPaint = Paint()
      ..color = AppColors.skeletonPoint
      ..style = PaintingStyle.fill;
    final radius = math.max(2.5, size.shortestSide / 120);

    for (final landmark in landmarks) {
      if (landmark.likelihood < 0.35) continue;
      final point = _mapPoint(landmark, scaleX, scaleY);
      canvas.drawCircle(point, radius, pointPaint);
    }
  }

  Offset _mapPoint(PoseLandmark landmark, double scaleX, double scaleY) {
    final rawX = mirrorHorizontally ? imageSize.width - landmark.x : landmark.x;
    return Offset(rawX * scaleX, landmark.y * scaleY);
  }

  @override
  bool shouldRepaint(covariant PoseOverlayPainter oldDelegate) {
    return oldDelegate.landmarks != landmarks ||
        oldDelegate.imageSize != imageSize ||
        oldDelegate.mirrorHorizontally != mirrorHorizontally;
  }
}
