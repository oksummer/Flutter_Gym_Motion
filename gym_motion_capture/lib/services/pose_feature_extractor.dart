import 'dart:math' as math;

import 'package:google_mlkit_pose_detection/google_mlkit_pose_detection.dart';

import '../models/motion_template.dart';
import 'pose_quality.dart';

class PoseFeatureExtractor {
  MotionFeatureFrame? extract(List<PoseLandmark> landmarks) {
    if (landmarks.isEmpty || !evaluatePoseQuality(landmarks).isReliable) {
      return null;
    }
    final byType = {for (final landmark in landmarks) landmark.type: landmark};

    final ls = byType[PoseLandmarkType.leftShoulder];
    final rs = byType[PoseLandmarkType.rightShoulder];
    final le = byType[PoseLandmarkType.leftElbow];
    final re = byType[PoseLandmarkType.rightElbow];
    final lw = byType[PoseLandmarkType.leftWrist];
    final rw = byType[PoseLandmarkType.rightWrist];
    final lh = byType[PoseLandmarkType.leftHip];
    final rh = byType[PoseLandmarkType.rightHip];
    final lk = byType[PoseLandmarkType.leftKnee];
    final rk = byType[PoseLandmarkType.rightKnee];
    final la = byType[PoseLandmarkType.leftAnkle];
    final ra = byType[PoseLandmarkType.rightAnkle];

    if ([ls, rs, le, re, lw, rw, lh, rh, lk, rk, la, ra].contains(null)) {
      return null;
    }

    final leftShoulder = ls!;
    final rightShoulder = rs!;
    final leftElbow = le!;
    final rightElbow = re!;
    final leftWrist = lw!;
    final rightWrist = rw!;
    final leftHip = lh!;
    final rightHip = rh!;
    final leftKnee = lk!;
    final rightKnee = rk!;
    final leftAnkle = la!;
    final rightAnkle = ra!;

    final shoulderWidth = _distance2(
      leftShoulder.x,
      leftShoulder.y,
      rightShoulder.x,
      rightShoulder.y,
    );
    final hipWidth = _distance2(leftHip.x, leftHip.y, rightHip.x, rightHip.y);
    final bodyScale = [shoulderWidth, hipWidth, 0.0001].reduce((a, b) {
      return a > b ? a : b;
    });

    final shoulderCenter = (
      x: (leftShoulder.x + rightShoulder.x) / 2,
      y: (leftShoulder.y + rightShoulder.y) / 2,
      z: (leftShoulder.z + rightShoulder.z) / 2,
    );
    final hipCenter = (
      x: (leftHip.x + rightHip.x) / 2,
      y: (leftHip.y + rightHip.y) / 2,
      z: (leftHip.z + rightHip.z) / 2,
    );
    final wristCenter = (
      x: (leftWrist.x + rightWrist.x) / 2,
      y: (leftWrist.y + rightWrist.y) / 2,
      z: (leftWrist.z + rightWrist.z) / 2,
    );
    final ankleCenter = (
      x: (leftAnkle.x + rightAnkle.x) / 2,
      y: (leftAnkle.y + rightAnkle.y) / 2,
      z: (leftAnkle.z + rightAnkle.z) / 2,
    );

    final leftHandLateral = (leftWrist.x - shoulderCenter.x).abs() / bodyScale;
    final rightHandLateral =
        (rightWrist.x - shoulderCenter.x).abs() / bodyScale;
    final leftFootLateral = (leftAnkle.x - hipCenter.x).abs() / bodyScale;
    final rightFootLateral = (rightAnkle.x - hipCenter.x).abs() / bodyScale;
    final leftKneeAngle = angleDeg(
      _point(leftHip),
      _point(leftKnee),
      _point(leftAnkle),
    );
    final rightKneeAngle = angleDeg(
      _point(rightHip),
      _point(rightKnee),
      _point(rightAnkle),
    );
    final leftHipAngle = angleDeg(
      _point(leftShoulder),
      _point(leftHip),
      _point(leftKnee),
    );
    final rightHipAngle = angleDeg(
      _point(rightShoulder),
      _point(rightHip),
      _point(rightKnee),
    );
    final leftElbowAngle = angleDeg(
      _point(leftShoulder),
      _point(leftElbow),
      _point(leftWrist),
    );
    final rightElbowAngle = angleDeg(
      _point(rightShoulder),
      _point(rightElbow),
      _point(rightWrist),
    );
    final trunkDx = shoulderCenter.x - hipCenter.x;
    final trunkDy = shoulderCenter.y - hipCenter.y;
    final trunkDz = shoulderCenter.z - hipCenter.z;
    final vertical = math.max(trunkDy.abs(), 0.0001);
    final trunkForwardLean =
        math.atan2(trunkDz.abs(), vertical) * 180 / math.pi;
    final trunkLateralLean =
        math.atan2(trunkDx.abs(), vertical) * 180 / math.pi;

    final values = <String, double>{
      'foot_width_norm':
          _distance2(leftAnkle.x, leftAnkle.y, rightAnkle.x, rightAnkle.y) /
          bodyScale,
      'hand_width_norm':
          _distance2(leftWrist.x, leftWrist.y, rightWrist.x, rightWrist.y) /
          bodyScale,
      'wrist_above_shoulder_norm':
          (shoulderCenter.y - wristCenter.y) / bodyScale,
      'ankle_to_hip_vertical_norm': (ankleCenter.y - hipCenter.y) / bodyScale,
      'shoulder_level_error_norm':
          (leftShoulder.y - rightShoulder.y).abs() / bodyScale,
      'hip_level_error_norm': (leftHip.y - rightHip.y).abs() / bodyScale,
      'left_knee_angle_deg': leftKneeAngle,
      'right_knee_angle_deg': rightKneeAngle,
      'mean_knee_angle_deg': (leftKneeAngle + rightKneeAngle) / 2,
      'left_hip_angle_deg': leftHipAngle,
      'right_hip_angle_deg': rightHipAngle,
      'mean_hip_angle_deg': (leftHipAngle + rightHipAngle) / 2,
      'left_elbow_angle_deg': leftElbowAngle,
      'right_elbow_angle_deg': rightElbowAngle,
      'mean_elbow_angle_deg': (leftElbowAngle + rightElbowAngle) / 2,
      'trunk_forward_lean_deg': trunkForwardLean,
      'trunk_lateral_lean_deg': trunkLateralLean,
      'arm_symmetry_error_norm': (leftHandLateral - rightHandLateral).abs(),
      'leg_symmetry_error_norm': (leftFootLateral - rightFootLateral).abs(),
      'visibility_avg': mean(landmarks.map((landmark) => landmark.likelihood)),
    };

    return MotionFeatureFrame(
      timestampMs: DateTime.now().millisecondsSinceEpoch,
      values: values,
    );
  }

  ({double x, double y, double z}) _point(PoseLandmark landmark) {
    return (x: landmark.x, y: landmark.y, z: landmark.z);
  }

  double _distance2(double ax, double ay, double bx, double by) {
    final dx = ax - bx;
    final dy = ay - by;
    return math.sqrt(dx * dx + dy * dy);
  }
}
