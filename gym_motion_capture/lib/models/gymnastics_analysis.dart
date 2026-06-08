import 'dart:ui';

import 'package:google_mlkit_pose_detection/google_mlkit_pose_detection.dart';

import 'motion_template.dart';

/// 姿态检测结果
class PoseDetectionResult {
  const PoseDetectionResult({
    required this.landmarks,
    required this.imageSize,
    required this.fps,
    required this.latencyMs,
  });

  final List<PoseLandmark> landmarks;
  final Size imageSize;
  final int fps;
  final int latencyMs;

  int get keypointCount => landmarks.length;

  PoseDetectionResult.empty()
      : landmarks = const [],
        imageSize = Size.zero,
        fps = 0,
        latencyMs = 0;
}

/// 动作分析结果
class GymnasticsAnalysis {
  const GymnasticsAnalysis({
    required this.score,
    required this.stability,
    required this.symmetry,
    required this.suggestions,
    required this.actionName,
    required this.timestamp,
  });

  final double score;
  final double stability;
  final double symmetry;
  final List<String> suggestions;
  final String actionName;
  final DateTime timestamp;

  GymnasticsAnalysis.empty()
      : score = 0,
        stability = 0,
        symmetry = 0,
        suggestions = const [],
        actionName = '',
        timestamp = DateTime.now();
}

/// 训练模板
class TrainingTemplate {
  const TrainingTemplate({
    required this.id,
    required this.name,
    required this.category,
    required this.difficulty,
    required this.description,
    required this.keyPoints,
  });

  final String id;
  final String name;
  final String category;
  final String difficulty;
  final String description;
  final List<String> keyPoints;
}

class MotionFeedbackLog {
  const MotionFeedbackLog({
    required this.offset,
    required this.score,
    required this.phase,
    required this.messages,
  });

  final Duration offset;
  final double score;
  final String phase;
  final List<String> messages;

  String get timeLabel {
    final minutes = offset.inMinutes.remainder(60).toString().padLeft(2, '0');
    final seconds = offset.inSeconds.remainder(60).toString().padLeft(2, '0');
    return '$minutes:$seconds';
  }
}

class MotionRecordDraft {
  const MotionRecordDraft({
    required this.videoPath,
    required this.templateName,
    required this.createdAt,
    required this.duration,
    required this.score,
    required this.logs,
  });

  final String videoPath;
  final String templateName;
  final DateTime createdAt;
  final Duration duration;
  final double score;
  final List<MotionFeedbackLog> logs;
}

class MotionRecord {
  const MotionRecord({
    required this.id,
    required this.videoPath,
    required this.templateName,
    required this.createdAt,
    required this.duration,
    required this.score,
    required this.logs,
  });

  final String id;
  final String videoPath;
  final String templateName;
  final DateTime createdAt;
  final Duration duration;
  final double score;
  final List<MotionFeedbackLog> logs;
}

/// 训练会话状态
class TrainingSession {
  const TrainingSession({
    required this.isCapturing,
    required this.isInitializing,
    required this.isTemplateLoading,
    required this.poseResult,
    required this.analysis,
    required this.selectedTemplate,
    required this.motionTemplate,
    required this.templateStatus,
    required this.qualityIndex,
    required this.modelIndex,
    required this.tierIndex,
    required this.aiApiConfigured,
    required this.aiApiBaseUrl,
    required this.aiModel,
    required this.aiPrompt,
    required this.aiPreviewSuggestions,
    required this.isGeneratingAiAdvice,
    required this.liveFeedbackLogs,
    required this.motionRecords,
    required this.selectedRecordIndex,
  });

  final bool isCapturing;
  final bool isInitializing;
  final bool isTemplateLoading;
  final PoseDetectionResult poseResult;
  final GymnasticsAnalysis analysis;
  final TrainingTemplate? selectedTemplate;
  final MotionTemplate? motionTemplate;
  final String templateStatus;
  final int qualityIndex;
  final int modelIndex;
  final int tierIndex;
  final bool aiApiConfigured;
  final String aiApiBaseUrl;
  final String aiModel;
  final String aiPrompt;
  final List<String> aiPreviewSuggestions;
  final bool isGeneratingAiAdvice;
  final List<MotionFeedbackLog> liveFeedbackLogs;
  final List<MotionRecord> motionRecords;
  final int selectedRecordIndex;

  TrainingSession.initial()
      : isCapturing = false,
        isInitializing = false,
        isTemplateLoading = false,
        poseResult = PoseDetectionResult.empty(),
        analysis = GymnasticsAnalysis.empty(),
        selectedTemplate = null,
        motionTemplate = null,
        templateStatus = '尚未加载模板',
        qualityIndex = 1,
        modelIndex = 0,
        tierIndex = 1,
        aiApiConfigured = false,
        aiApiBaseUrl = 'https://api.deepseek.com',
        aiModel = 'deepseek-chat',
        aiPrompt = defaultAiPrompt,
        aiPreviewSuggestions = const [
          '保持手脚同步开合，优先稳定节奏。',
          '上举时手臂主动伸展，避免只抬到肩部。',
          '落地轻缓，保持躯干直立和左右幅度一致。',
        ],
        isGeneratingAiAdvice = false,
        liveFeedbackLogs = const [],
        motionRecords = const [],
        selectedRecordIndex = 0;

  TrainingSession copyWith({
    bool? isCapturing,
    bool? isInitializing,
    bool? isTemplateLoading,
    PoseDetectionResult? poseResult,
    GymnasticsAnalysis? analysis,
    TrainingTemplate? selectedTemplate,
    MotionTemplate? motionTemplate,
    String? templateStatus,
    bool clearSelectedTemplate = false,
    bool clearMotionTemplate = false,
    int? qualityIndex,
    int? modelIndex,
    int? tierIndex,
    bool? aiApiConfigured,
    String? aiApiBaseUrl,
    String? aiModel,
    String? aiPrompt,
    List<String>? aiPreviewSuggestions,
    bool? isGeneratingAiAdvice,
    List<MotionFeedbackLog>? liveFeedbackLogs,
    List<MotionRecord>? motionRecords,
    int? selectedRecordIndex,
  }) {
    return TrainingSession(
      isCapturing: isCapturing ?? this.isCapturing,
      isInitializing: isInitializing ?? this.isInitializing,
      isTemplateLoading: isTemplateLoading ?? this.isTemplateLoading,
      poseResult: poseResult ?? this.poseResult,
      analysis: analysis ?? this.analysis,
      selectedTemplate:
          clearSelectedTemplate ? null : selectedTemplate ?? this.selectedTemplate,
      motionTemplate:
          clearMotionTemplate ? null : motionTemplate ?? this.motionTemplate,
      templateStatus: templateStatus ?? this.templateStatus,
      qualityIndex: qualityIndex ?? this.qualityIndex,
      modelIndex: modelIndex ?? this.modelIndex,
      tierIndex: tierIndex ?? this.tierIndex,
      aiApiConfigured: aiApiConfigured ?? this.aiApiConfigured,
      aiApiBaseUrl: aiApiBaseUrl ?? this.aiApiBaseUrl,
      aiModel: aiModel ?? this.aiModel,
      aiPrompt: aiPrompt ?? this.aiPrompt,
      aiPreviewSuggestions: aiPreviewSuggestions ?? this.aiPreviewSuggestions,
      isGeneratingAiAdvice: isGeneratingAiAdvice ?? this.isGeneratingAiAdvice,
      liveFeedbackLogs: liveFeedbackLogs ?? this.liveFeedbackLogs,
      motionRecords: motionRecords ?? this.motionRecords,
      selectedRecordIndex: selectedRecordIndex ?? this.selectedRecordIndex,
    );
  }

  static const defaultAiPrompt =
      '你是一名体操动作评估助手。请基于模板动作和学生动作差异，输出清晰、可执行、鼓励性的改进建议。优先指出最影响评分的 3 个问题，并给出具体训练方法。';
}
