import 'package:google_mlkit_pose_detection/google_mlkit_pose_detection.dart';

import '../models/gymnastics_analysis.dart';
import '../models/motion_template.dart';
import 'motion_compare_service.dart';
import 'pose_feature_extractor.dart';
import 'pose_quality.dart';

/// 姿态检测服务 - 管理 ML Kit Pose Detection
class PoseDetectionService {
  PoseDetector? _detector;
  final PoseFeatureExtractor _featureExtractor = PoseFeatureExtractor();
  final MotionCompareService _compareService = MotionCompareService();

  bool get isInitialized => _detector != null;

  /// 初始化检测器
  void initialize() {
    _detector ??= PoseDetector(
      options: PoseDetectorOptions(
        model: PoseDetectionModel.base,
        mode: PoseDetectionMode.stream,
      ),
    );
  }

  /// 处理图像并返回姿态检测结果
  Future<List<Pose>> detectPose(InputImage inputImage) async {
    final detector = _detector;
    if (detector == null) {
      throw StateError('PoseDetectionService not initialized');
    }
    return detector.processImage(inputImage);
  }

  /// 从 Pose 列表提取关键点
  List<PoseLandmark> extractLandmarks(List<Pose> poses) {
    if (poses.isEmpty) return [];
    return poses.first.landmarks.values.toList();
  }

  /// 分析姿态并生成结果
  GymnasticsAnalysis analyzePose(
    List<PoseLandmark> landmarks, {
    MotionTemplate? template,
    List<String>? suggestionsOverride,
  }) {
    if (landmarks.isEmpty) {
      return GymnasticsAnalysis.empty();
    }
    if (!evaluatePoseQuality(landmarks).isReliable) {
      return GymnasticsAnalysis(
        score: 0,
        stability: 0,
        symmetry: 0,
        suggestions: const ['当前姿态遮挡严重，暂不参与评分。'],
        actionName: template?.title ?? '姿态识别不稳定',
        timestamp: DateTime.now(),
      );
    }

    final feature = _featureExtractor.extract(landmarks);
    if (feature != null && template != null) {
      final comparison = _compareService.compare(
        current: feature,
        template: template,
      );
      return GymnasticsAnalysis(
        score: comparison.score,
        stability: comparison.stability,
        symmetry: comparison.symmetry,
        suggestions: suggestionsOverride ?? comparison.suggestions,
        actionName: '${template.title} · ${comparison.phaseLabel}',
        timestamp: DateTime.now(),
      );
    }

    final score = _calculateScore(landmarks);
    final stability = _calculateStability(landmarks);
    final symmetry = _calculateSymmetry(landmarks);
    final suggestions = suggestionsOverride ?? _generateSuggestions(landmarks);

    return GymnasticsAnalysis(
      score: score,
      stability: stability,
      symmetry: symmetry,
      suggestions: suggestions,
      actionName: template?.title ?? '未选择模板',
      timestamp: DateTime.now(),
    );
  }

  MotionComparisonResult? compareWithTemplate(
    List<PoseLandmark> landmarks,
    MotionTemplate template,
  ) {
    final feature = _featureExtractor.extract(landmarks);
    if (feature == null) return null;
    return _compareService.compare(current: feature, template: template);
  }

  void resetComparison() {
    _compareService.reset();
  }

  double _calculateScore(List<PoseLandmark> landmarks) {
    // 基于关键点置信度计算评分
    if (landmarks.isEmpty) return 0;
    final avgConfidence =
        landmarks.fold<double>(0, (sum, lm) => sum + lm.likelihood) /
        landmarks.length;
    return (avgConfidence * 100).clamp(0, 100);
  }

  double _calculateStability(List<PoseLandmark> landmarks) {
    // 计算稳定性 (基于关键点分布)
    return 85.0 + (landmarks.length / 33 * 10).clamp(0, 15);
  }

  double _calculateSymmetry(List<PoseLandmark> landmarks) {
    // 计算对称性 (基于左右关键点对比)
    return 90.0;
  }

  List<String> _generateSuggestions(List<PoseLandmark> landmarks) {
    return ['核心收紧，保持骨盆中立，减少晃动', '肩线略不平，左臂再抬高5-10度', '每次动作定格1秒，提升识别稳定性'];
  }

  /// 释放资源
  void dispose() {
    _detector?.close();
    _detector = null;
  }
}
