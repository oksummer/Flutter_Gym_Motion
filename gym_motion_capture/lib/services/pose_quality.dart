import 'package:google_mlkit_pose_detection/google_mlkit_pose_detection.dart';

const _coreLandmarkTypes = <PoseLandmarkType>[
  PoseLandmarkType.leftShoulder,
  PoseLandmarkType.rightShoulder,
  PoseLandmarkType.leftElbow,
  PoseLandmarkType.rightElbow,
  PoseLandmarkType.leftWrist,
  PoseLandmarkType.rightWrist,
  PoseLandmarkType.leftHip,
  PoseLandmarkType.rightHip,
  PoseLandmarkType.leftKnee,
  PoseLandmarkType.rightKnee,
  PoseLandmarkType.leftAnkle,
  PoseLandmarkType.rightAnkle,
];

class PoseQuality {
  const PoseQuality({
    required this.isReliable,
    required this.coreConfidence,
    required this.reliableCoreCount,
    required this.visibleKeypointCount,
  });

  final bool isReliable;
  final double coreConfidence;
  final int reliableCoreCount;
  final int visibleKeypointCount;
}

PoseQuality evaluatePoseQuality(
  Iterable<PoseLandmark> landmarks, {
  double landmarkThreshold = 0.35,
  double meanCoreThreshold = 0.45,
  int minimumReliableCoreCount = 8,
}) {
  final points = landmarks.toList(growable: false);
  final byType = {for (final point in points) point.type: point};
  final coreConfidence = _coreLandmarkTypes
      .map((type) => (byType[type]?.likelihood ?? 0).clamp(0.0, 1.0).toDouble())
      .toList(growable: false);
  final reliableCoreCount = coreConfidence
      .where((confidence) => confidence >= landmarkThreshold)
      .length;
  final meanCoreConfidence = coreConfidence.isEmpty
      ? 0.0
      : coreConfidence.reduce((left, right) => left + right) /
            coreConfidence.length;
  return PoseQuality(
    isReliable:
        reliableCoreCount >= minimumReliableCoreCount &&
        meanCoreConfidence >= meanCoreThreshold,
    coreConfidence: meanCoreConfidence,
    reliableCoreCount: reliableCoreCount,
    visibleKeypointCount: points
        .where((point) => point.likelihood >= landmarkThreshold)
        .length,
  );
}
