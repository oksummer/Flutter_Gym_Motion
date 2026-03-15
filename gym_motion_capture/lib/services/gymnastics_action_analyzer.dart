import 'dart:math' as math;
import 'dart:ui';

import '../models/gymnastics_analysis.dart';
import 'pose_detection_service.dart';

class GymnasticsActionAnalyzer {
  final List<Offset> _centerHistory = <Offset>[];
  final List<double> _shoulderAngleHistory = <double>[];
  final List<GymnasticsActionType> _actionHistory = <GymnasticsActionType>[];

  GymnasticsAnalysis analyze(List<PoseKeypoint> keypoints) {
    if (keypoints.length < 6) {
      return GymnasticsAnalysis.empty('关键点不足，无法稳定识别动作');
    }

    final points = {for (final point in keypoints) point.name: point};
    final averageConfidence =
        keypoints
            .map((point) => point.confidence)
            .fold<double>(0, (sum, value) => sum + value) /
        keypoints.length;

    final leftShoulder = points['left_shoulder'];
    final rightShoulder = points['right_shoulder'];
    final leftHip = points['left_hip'];
    final rightHip = points['right_hip'];

    if (leftShoulder == null ||
        rightShoulder == null ||
        leftHip == null ||
        rightHip == null) {
      return GymnasticsAnalysis.empty('请让肩部与髋部完整进入画面');
    }

    final shoulderCenter = Offset(
      (leftShoulder.x + rightShoulder.x) / 2,
      (leftShoulder.y + rightShoulder.y) / 2,
    );
    final hipCenter = Offset(
      (leftHip.x + rightHip.x) / 2,
      (leftHip.y + rightHip.y) / 2,
    );
    final torsoSize = math
        .max(
          _distance(leftShoulder, leftHip),
          _distance(rightShoulder, rightHip),
        )
        .toDouble();
    final shoulderWidth = math
        .max(_distance(leftShoulder, rightShoulder), 1.0)
        .toDouble();
    final shoulderAngle = math.atan2(
      rightShoulder.y - leftShoulder.y,
      rightShoulder.x - leftShoulder.x,
    );

    final actionScores = <_ActionScore>[
      _ActionScore(
        GymnasticsActionType.armsUp,
        _scoreArmsUp(points, torsoSize, shoulderWidth),
      ),
      _ActionScore(
        GymnasticsActionType.tPose,
        _scoreTPose(points, torsoSize, shoulderWidth),
      ),
      _ActionScore(
        GymnasticsActionType.squat,
        _scoreSquat(points, torsoSize, shoulderWidth),
      ),
      _ActionScore(
        GymnasticsActionType.lunge,
        _scoreLunge(points, torsoSize, shoulderWidth),
      ),
    ]..sort((a, b) => b.score.compareTo(a.score));

    final bestAction = actionScores.first;
    final smoothedAction = _smoothAction(bestAction.type);
    final effectiveScore = smoothedAction == bestAction.type
        ? _clamp01(
            bestAction.score * 0.82 + 0.18 * _historyRatio(smoothedAction),
          )
        : _clamp01(bestAction.score * 0.7);

    final symmetryScore = _computeSymmetry(points, torsoSize);
    final stabilityScore = _computeStability(
      Offset(
        (shoulderCenter.dx + hipCenter.dx) / 2,
        (shoulderCenter.dy + hipCenter.dy) / 2,
      ),
      shoulderAngle,
      torsoSize,
    );

    final actionType = effectiveScore >= 0.45
        ? smoothedAction
        : GymnasticsActionType.unknown;
    final postureScore = _computePostureScore(
      effectiveScore,
      averageConfidence,
      stabilityScore,
      symmetryScore,
    );
    final summary = _buildSummary(actionType, postureScore, stabilityScore);
    final coachingTips = _buildCoachingTips(
      actionType,
      symmetryScore,
      stabilityScore,
    );

    return GymnasticsAnalysis(
      actionType: actionType,
      confidence: effectiveScore,
      postureScore: postureScore,
      stabilityScore: stabilityScore,
      symmetryScore: symmetryScore,
      detectedKeypoints: keypoints.length,
      summary: summary,
      coachingTips: coachingTips,
      timestamp: DateTime.now(),
    );
  }

  double _scoreArmsUp(
    Map<String, PoseKeypoint> points,
    double torsoSize,
    double shoulderWidth,
  ) {
    final nose = points['nose'];
    final leftShoulder = points['left_shoulder'];
    final rightShoulder = points['right_shoulder'];
    final leftElbow = points['left_elbow'];
    final rightElbow = points['right_elbow'];
    final leftWrist = points['left_wrist'];
    final rightWrist = points['right_wrist'];
    if ([
      nose,
      leftShoulder,
      rightShoulder,
      leftElbow,
      rightElbow,
      leftWrist,
      rightWrist,
    ].contains(null)) {
      return 0;
    }

    final wristsAboveHead = _avg([
      _greaterThan(nose!.y - leftWrist!.y, torsoSize * 0.12, torsoSize * 0.28),
      _greaterThan(nose.y - rightWrist!.y, torsoSize * 0.12, torsoSize * 0.28),
    ]);
    final elbowsHigh = _avg([
      _greaterThan(
        leftShoulder!.y - leftElbow!.y,
        -torsoSize * 0.04,
        torsoSize * 0.22,
      ),
      _greaterThan(
        rightShoulder!.y - rightElbow!.y,
        -torsoSize * 0.04,
        torsoSize * 0.22,
      ),
    ]);
    final handsSeparated = _greaterThan(
      (rightWrist.x - leftWrist.x).abs(),
      shoulderWidth * 0.9,
      shoulderWidth * 0.5,
    );

    return _avg([wristsAboveHead, elbowsHigh, handsSeparated]);
  }

  double _scoreTPose(
    Map<String, PoseKeypoint> points,
    double torsoSize,
    double shoulderWidth,
  ) {
    final leftShoulder = points['left_shoulder'];
    final rightShoulder = points['right_shoulder'];
    final leftElbow = points['left_elbow'];
    final rightElbow = points['right_elbow'];
    final leftWrist = points['left_wrist'];
    final rightWrist = points['right_wrist'];
    if ([
      leftShoulder,
      rightShoulder,
      leftElbow,
      rightElbow,
      leftWrist,
      rightWrist,
    ].contains(null)) {
      return 0;
    }

    final horizontalWrists = _avg([
      _within((leftWrist!.y - leftShoulder!.y).abs(), 0, torsoSize * 0.22),
      _within((rightWrist!.y - rightShoulder!.y).abs(), 0, torsoSize * 0.22),
    ]);
    final horizontalElbows = _avg([
      _within((leftElbow!.y - leftShoulder.y).abs(), 0, torsoSize * 0.18),
      _within((rightElbow!.y - rightShoulder.y).abs(), 0, torsoSize * 0.18),
    ]);
    final wideArms = _avg([
      _greaterThan(
        leftShoulder.x - leftWrist.x,
        shoulderWidth * 0.9,
        shoulderWidth * 0.4,
      ),
      _greaterThan(
        rightWrist.x - rightShoulder.x,
        shoulderWidth * 0.9,
        shoulderWidth * 0.4,
      ),
    ]);

    return _avg([horizontalWrists, horizontalElbows, wideArms]);
  }

  double _scoreSquat(
    Map<String, PoseKeypoint> points,
    double torsoSize,
    double shoulderWidth,
  ) {
    final leftHip = points['left_hip'];
    final rightHip = points['right_hip'];
    final leftKnee = points['left_knee'];
    final rightKnee = points['right_knee'];
    final leftAnkle = points['left_ankle'];
    final rightAnkle = points['right_ankle'];
    final leftShoulder = points['left_shoulder'];
    final rightShoulder = points['right_shoulder'];
    if ([
      leftHip,
      rightHip,
      leftKnee,
      rightKnee,
      leftAnkle,
      rightAnkle,
      leftShoulder,
      rightShoulder,
    ].contains(null)) {
      return 0;
    }

    final hipHeight =
        ((leftHip!.y + rightHip!.y) / 2) -
        ((leftShoulder!.y + rightShoulder!.y) / 2);
    final kneeBend = _avg([
      _within(
        (leftKnee!.y - leftHip.y).abs(),
        torsoSize * 0.62,
        torsoSize * 0.35,
      ),
      _within(
        (rightKnee!.y - rightHip.y).abs(),
        torsoSize * 0.62,
        torsoSize * 0.35,
      ),
    ]);
    final ankleStack = _avg([
      _within(
        (leftAnkle!.x - leftKnee.x).abs(),
        shoulderWidth * 0.12,
        shoulderWidth * 0.18,
      ),
      _within(
        (rightAnkle!.x - rightKnee.x).abs(),
        shoulderWidth * 0.12,
        shoulderWidth * 0.18,
      ),
    ]);
    final torsoLower = _greaterThan(
      hipHeight,
      torsoSize * 0.75,
      torsoSize * 0.3,
    );

    return _avg([kneeBend, ankleStack, torsoLower]);
  }

  double _scoreLunge(
    Map<String, PoseKeypoint> points,
    double torsoSize,
    double shoulderWidth,
  ) {
    final leftHip = points['left_hip'];
    final rightHip = points['right_hip'];
    final leftKnee = points['left_knee'];
    final rightKnee = points['right_knee'];
    final leftAnkle = points['left_ankle'];
    final rightAnkle = points['right_ankle'];
    if ([
      leftHip,
      rightHip,
      leftKnee,
      rightKnee,
      leftAnkle,
      rightAnkle,
    ].contains(null)) {
      return 0;
    }

    final leftFrontScore = _avg([
      _within(
        (leftKnee!.y - leftHip!.y).abs(),
        torsoSize * 0.72,
        torsoSize * 0.32,
      ),
      _greaterThan(
        (rightKnee!.y - rightHip!.y).abs(),
        torsoSize * 0.85,
        torsoSize * 0.3,
      ),
      _greaterThan(
        (leftKnee.x - rightKnee.x).abs(),
        shoulderWidth * 0.85,
        shoulderWidth * 0.4,
      ),
      _within(
        (leftAnkle!.x - leftKnee.x).abs(),
        shoulderWidth * 0.15,
        shoulderWidth * 0.16,
      ),
    ]);
    final rightFrontScore = _avg([
      _within(
        (rightKnee.y - rightHip.y).abs(),
        torsoSize * 0.72,
        torsoSize * 0.32,
      ),
      _greaterThan(
        (leftKnee.y - leftHip.y).abs(),
        torsoSize * 0.85,
        torsoSize * 0.3,
      ),
      _greaterThan(
        (leftKnee.x - rightKnee.x).abs(),
        shoulderWidth * 0.85,
        shoulderWidth * 0.4,
      ),
      _within(
        (rightAnkle!.x - rightKnee.x).abs(),
        shoulderWidth * 0.15,
        shoulderWidth * 0.16,
      ),
    ]);

    return math.max(leftFrontScore, rightFrontScore);
  }

  int _computeSymmetry(Map<String, PoseKeypoint> points, double torsoSize) {
    final leftShoulder = points['left_shoulder'];
    final rightShoulder = points['right_shoulder'];
    final leftHip = points['left_hip'];
    final rightHip = points['right_hip'];
    final leftWrist = points['left_wrist'];
    final rightWrist = points['right_wrist'];
    if ([
      leftShoulder,
      rightShoulder,
      leftHip,
      rightHip,
      leftWrist,
      rightWrist,
    ].contains(null)) {
      return 58;
    }

    final shoulderLevel = _within(
      (leftShoulder!.y - rightShoulder!.y).abs(),
      0,
      torsoSize * 0.18,
    );
    final hipLevel = _within(
      (leftHip!.y - rightHip!.y).abs(),
      0,
      torsoSize * 0.2,
    );
    final wristLevel = _within(
      (leftWrist!.y - rightWrist!.y).abs(),
      0,
      torsoSize * 0.28,
    );

    return (_avg([shoulderLevel, hipLevel, wristLevel]) * 100).round().clamp(
      0,
      100,
    );
  }

  int _computeStability(Offset center, double shoulderAngle, double torsoSize) {
    _centerHistory.add(center);
    _shoulderAngleHistory.add(shoulderAngle);
    if (_centerHistory.length > 8) {
      _centerHistory.removeAt(0);
      _shoulderAngleHistory.removeAt(0);
    }

    if (_centerHistory.length < 2) {
      return 88;
    }

    var totalMovement = 0.0;
    for (var index = 1; index < _centerHistory.length; index++) {
      totalMovement +=
          (_centerHistory[index] - _centerHistory[index - 1]).distance;
    }
    final averageMovement = totalMovement / (_centerHistory.length - 1);

    final averageAngle =
        _shoulderAngleHistory.fold<double>(0, (sum, angle) => sum + angle) /
        _shoulderAngleHistory.length;
    final angleVariance =
        _shoulderAngleHistory.fold<double>(
          0,
          (sum, angle) => sum + math.pow(angle - averageAngle, 2),
        ) /
        _shoulderAngleHistory.length;
    final angleStd = math.sqrt(angleVariance);

    final movementPenalty = (averageMovement / math.max(torsoSize, 1)) * 120;
    final anglePenalty = angleStd * 110;
    return (100 - movementPenalty - anglePenalty).round().clamp(0, 100);
  }

  int _computePostureScore(
    double confidence,
    double averageConfidence,
    int stabilityScore,
    int symmetryScore,
  ) {
    final weighted =
        confidence * 42 +
        averageConfidence * 18 +
        stabilityScore * 0.22 +
        symmetryScore * 0.18;
    return weighted.round().clamp(0, 100);
  }

  String _buildSummary(
    GymnasticsActionType actionType,
    int postureScore,
    int stabilityScore,
  ) {
    if (actionType == GymnasticsActionType.unknown) {
      return '已捕捉到人体轮廓，继续保持完整动作以完成识别';
    }

    final stabilityLabel = stabilityScore >= 80
        ? '稳定'
        : stabilityScore >= 60
        ? '可优化'
        : '波动较大';
    return '${actionType.label}已锁定，姿态评分 $postureScore 分，重心表现$stabilityLabel';
  }

  List<String> _buildCoachingTips(
    GymnasticsActionType actionType,
    int symmetryScore,
    int stabilityScore,
  ) {
    final tips = <String>[];

    switch (actionType) {
      case GymnasticsActionType.armsUp:
        tips.add('继续延展肘部，双手向上拉长，避免耸肩');
        break;
      case GymnasticsActionType.tPose:
        tips.add('保持双臂平行于地面，肩线尽量保持水平');
        break;
      case GymnasticsActionType.squat:
        tips.add('膝盖朝脚尖方向打开，髋部继续向后坐');
        break;
      case GymnasticsActionType.lunge:
        tips.add('前腿控制在稳定支撑区间，后腿向后延展');
        break;
      case GymnasticsActionType.unknown:
        tips.add('先进入起始举臂、展臂或弓步等标准体操姿态');
        break;
    }

    if (symmetryScore < 70) {
      tips.add('左右侧高度差偏大，建议检查肩髋是否水平');
    }
    if (stabilityScore < 70) {
      tips.add('当前动作晃动较明显，尝试收紧核心并放慢节奏');
    }
    if (tips.length < 3) {
      tips.add('保持 1 到 2 秒静止停留，识别结果会更稳定');
    }

    return tips.take(3).toList(growable: false);
  }

  GymnasticsActionType _smoothAction(GymnasticsActionType candidate) {
    _actionHistory.add(candidate);
    if (_actionHistory.length > 6) {
      _actionHistory.removeAt(0);
    }

    final counts = <GymnasticsActionType, int>{};
    for (final action in _actionHistory) {
      counts[action] = (counts[action] ?? 0) + 1;
    }

    return counts.entries
        .reduce((current, next) => current.value >= next.value ? current : next)
        .key;
  }

  double _historyRatio(GymnasticsActionType action) {
    if (_actionHistory.isEmpty) {
      return 0;
    }
    final count = _actionHistory.where((item) => item == action).length;
    return count / _actionHistory.length;
  }

  double _distance(PoseKeypoint a, PoseKeypoint b) {
    return math.sqrt(math.pow(a.x - b.x, 2) + math.pow(a.y - b.y, 2));
  }

  double _greaterThan(double value, double target, double tolerance) {
    return _clamp01((value - target) / tolerance + 0.5);
  }

  double _within(double value, double target, double tolerance) {
    if (tolerance <= 0) {
      return value == target ? 1 : 0;
    }
    return _clamp01(1 - ((value - target).abs() / tolerance));
  }

  double _avg(List<double> values) {
    if (values.isEmpty) {
      return 0;
    }
    return values.fold<double>(0, (sum, value) => sum + value) / values.length;
  }

  double _clamp01(double value) {
    return value.clamp(0.0, 1.0).toDouble();
  }
}

class _ActionScore {
  const _ActionScore(this.type, this.score);

  final GymnasticsActionType type;
  final double score;
}
