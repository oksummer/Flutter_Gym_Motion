enum GymnasticsActionType { armsUp, tPose, squat, lunge, unknown }

extension GymnasticsActionTypeLabel on GymnasticsActionType {
  String get label {
    switch (this) {
      case GymnasticsActionType.armsUp:
        return '起始举臂';
      case GymnasticsActionType.tPose:
        return '展臂定姿';
      case GymnasticsActionType.squat:
        return '屈膝蓄力';
      case GymnasticsActionType.lunge:
        return '弓步稳定';
      case GymnasticsActionType.unknown:
        return '识别中';
    }
  }

  String get description {
    switch (this) {
      case GymnasticsActionType.armsUp:
        return '双臂上举，适合作为起始准备姿态。';
      case GymnasticsActionType.tPose:
        return '双臂水平展开，观察肩线与躯干稳定性。';
      case GymnasticsActionType.squat:
        return '屈膝下蹲，用于判断髋膝踝对齐。';
      case GymnasticsActionType.lunge:
        return '前后分腿稳定，用于评估重心控制。';
      case GymnasticsActionType.unknown:
        return '继续保持完整入镜，系统正在识别动作。';
    }
  }
}

class GymnasticsAnalysis {
  const GymnasticsAnalysis({
    required this.actionType,
    required this.confidence,
    required this.postureScore,
    required this.stabilityScore,
    required this.symmetryScore,
    required this.detectedKeypoints,
    required this.summary,
    required this.coachingTips,
    required this.timestamp,
  });

  final GymnasticsActionType actionType;
  final double confidence;
  final int postureScore;
  final int stabilityScore;
  final int symmetryScore;
  final int detectedKeypoints;
  final String summary;
  final List<String> coachingTips;
  final DateTime timestamp;

  String get actionLabel => actionType.label;
  bool get isRecognized =>
      actionType != GymnasticsActionType.unknown && confidence >= 0.45;

  static GymnasticsAnalysis empty([String summary = '等待摄像头与人体进入画面']) {
    return GymnasticsAnalysis(
      actionType: GymnasticsActionType.unknown,
      confidence: 0,
      postureScore: 0,
      stabilityScore: 0,
      symmetryScore: 0,
      detectedKeypoints: 0,
      summary: summary,
      coachingTips: const ['保持全身完整入镜', '优先选择光线稳定的环境', '先从起始举臂或展臂定姿开始'],
      timestamp: DateTime.now(),
    );
  }
}
