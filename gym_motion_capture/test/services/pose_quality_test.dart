import 'package:flutter_test/flutter_test.dart';
import 'package:google_mlkit_pose_detection/google_mlkit_pose_detection.dart';
import 'package:gym_motion_capture/services/pose_quality.dart';

PoseLandmark landmark(PoseLandmarkType type, double likelihood) {
  return PoseLandmark(type: type, x: 0, y: 0, z: 0, likelihood: likelihood);
}

void main() {
  test('accepts a pose with reliable core landmarks', () {
    final quality = evaluatePoseQuality(
      PoseLandmarkType.values.map((type) => landmark(type, 0.9)),
    );

    expect(quality.isReliable, isTrue);
    expect(quality.reliableCoreCount, 12);
    expect(quality.visibleKeypointCount, 33);
  });

  test('rejects a tucked pose when most limb landmarks are uncertain', () {
    const uncertain = <PoseLandmarkType>{
      PoseLandmarkType.rightElbow,
      PoseLandmarkType.rightWrist,
      PoseLandmarkType.leftKnee,
      PoseLandmarkType.rightKnee,
      PoseLandmarkType.leftAnkle,
      PoseLandmarkType.rightAnkle,
    };
    final quality = evaluatePoseQuality(
      PoseLandmarkType.values.map(
        (type) => landmark(type, uncertain.contains(type) ? 0.01 : 0.9),
      ),
    );

    expect(quality.isReliable, isFalse);
    expect(quality.reliableCoreCount, 6);
  });
}
