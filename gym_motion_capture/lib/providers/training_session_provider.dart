import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/widgets.dart';

import 'package:camera/camera.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_mlkit_pose_detection/google_mlkit_pose_detection.dart';
import 'package:path_provider/path_provider.dart';

import '../models/gymnastics_analysis.dart';
import '../models/motion_template.dart';
import '../services/camera_service.dart';
import '../services/ai_api_service.dart';
import '../services/pose_detection_service.dart';
import '../services/template_bundle_service.dart';

/// 相机服务 Provider
final cameraServiceProvider = Provider<CameraService>((ref) {
  return CameraService();
});

/// 姿态检测服务 Provider
final poseDetectionServiceProvider = Provider<PoseDetectionService>((ref) {
  return PoseDetectionService();
});

final templateBundleServiceProvider = Provider<TemplateBundleService>((ref) {
  return TemplateBundleService();
});

final aiApiServiceProvider = Provider<AiApiService>((ref) {
  return AiApiService();
});

/// 训练会话状态 Provider
final trainingSessionProvider =
    StateNotifierProvider<TrainingSessionNotifier, TrainingSession>((ref) {
      return TrainingSessionNotifier(
        ref.read(cameraServiceProvider),
        ref.read(poseDetectionServiceProvider),
        ref.read(templateBundleServiceProvider),
        ref.read(aiApiServiceProvider),
      );
    });

/// 训练会话状态管理
class TrainingSessionNotifier extends StateNotifier<TrainingSession>
    with WidgetsBindingObserver {
  TrainingSessionNotifier(
    this._cameraService,
    this._poseDetectionService,
    this._templateBundleService,
    this._aiApiService,
  ) : super(TrainingSession.initial()) {
    state = state.copyWith(
      aiApiConfigured: _aiApiService.isEnabled,
      aiApiBaseUrl: _aiApiService.baseUrl,
      aiModel: _aiApiService.model,
      aiPrompt: _aiApiService.systemPrompt,
    );
    unawaited(loadDefaultTemplate());
    unawaited(loadSavedMotionRecords());
    WidgetsBinding.instance.addObserver(this);
  }

  final CameraService _cameraService;
  final PoseDetectionService _poseDetectionService;
  final TemplateBundleService _templateBundleService;
  final AiApiService _aiApiService;

  bool _isProcessingFrame = false;
  int _frameCount = 0;
  DateTime _lastFpsAt = DateTime.now();
  DateTime _lastAiAt = DateTime.fromMillisecondsSinceEpoch(0);
  List<String>? _latestAiSuggestions;
  DateTime? _latestAiSuggestionsAt;
  MotionComparisonResult? _lastComparison;
  DateTime? _captureStartedAt;
  DateTime? _lastFeedbackLogAt;
  String? _activeRecordingPath;
  DateTime? _lastProcessFrameAt;

  Future<void> loadDefaultTemplate() async {
    state = state.copyWith(
      isTemplateLoading: true,
      templateStatus: '正在加载默认开合跳模板...',
    );
    try {
      final template = await _templateBundleService.loadDefaultTemplate();
      _poseDetectionService.resetComparison();
      _aiApiService.configurePrompt(template.knowledgeBase);
      _latestAiSuggestions = null;
      _latestAiSuggestionsAt = null;
      state = state.copyWith(
        isTemplateLoading: false,
        motionTemplate: template,
        aiPrompt: _aiApiService.systemPrompt,
        selectedTemplate: TrainingTemplate(
          id: template.actionType,
          name: template.title,
          category: '默认模板',
          difficulty: '基础',
          description: template.description,
          keyPoints: template.knowledgeRules
              .map((rule) => rule.message)
              .take(4)
              .toList(growable: false),
        ),
        templateStatus:
            '已加载 ${template.title} · ${template.featureSequence.length} 个特征帧',
      );
    } catch (error) {
      state = state.copyWith(
        isTemplateLoading: false,
        templateStatus: '默认模板加载失败：$error',
      );
    }
  }

  Future<void> loadSavedMotionRecords() async {
    try {
      final file = await _recordIndexFile();
      if (!await file.exists()) return;
      final decoded = jsonDecode(await file.readAsString());
      if (decoded is! List) return;

      final records = <MotionRecord>[];
      for (final item in decoded) {
        if (item is! Map) continue;
        final record = _motionRecordFromJson(Map<String, dynamic>.from(item));
        if (record == null) continue;
        if (record.videoPath.isEmpty ||
            !await File(record.videoPath).exists()) {
          continue;
        }
        records.add(record);
      }
      if (!mounted || records.isEmpty) return;
      state = state.copyWith(
        motionRecords: records,
        selectedRecordIndex: 0,
        aiPreviewSuggestions: _suggestionsFromLogs(records.first.logs),
      );
    } catch (_) {
      return;
    }
  }

  Future<void> saveMotionRecord(MotionRecordDraft draft) async {
    if (draft.videoPath.isEmpty) {
      throw StateError('动作记录必须包含录像文件');
    }
    final id = draft.createdAt.microsecondsSinceEpoch.toString();
    final videoPath = await _copyRecordVideo(draft.videoPath, id);
    final records = List<MotionRecord>.from(state.motionRecords);
    records.insert(
      0,
      MotionRecord(
        id: id,
        videoPath: videoPath,
        templateName: draft.templateName,
        createdAt: draft.createdAt,
        duration: draft.duration,
        score: draft.score,
        logs: draft.logs,
      ),
    );
    await _persistMotionRecords(records);
    if (!mounted) return;
    state = state.copyWith(
      motionRecords: records,
      selectedRecordIndex: 0,
      aiPreviewSuggestions: _suggestionsFromLogs(draft.logs),
    );
  }

  void selectMotionRecord(int index) {
    if (index < 0 || index >= state.motionRecords.length) return;
    final record = state.motionRecords[index];
    state = state.copyWith(
      selectedRecordIndex: index,
      aiPreviewSuggestions: _suggestionsFromLogs(record.logs),
    );
  }

  Future<Directory> _recordDirectory() async {
    final base = await getApplicationDocumentsDirectory();
    final directory = Directory(
      '${base.path}${Platform.pathSeparator}motion_records',
    );
    if (!await directory.exists()) {
      await directory.create(recursive: true);
    }
    return directory;
  }

  Future<File> _recordIndexFile() async {
    final directory = await _recordDirectory();
    return File('${directory.path}${Platform.pathSeparator}records.json');
  }

  Future<String> _copyRecordVideo(String sourcePath, String id) async {
    if (sourcePath.isEmpty) return '';
    final source = File(sourcePath);
    if (!await source.exists()) return sourcePath;
    final directory = await _recordDirectory();
    final extension = source.uri.pathSegments.isEmpty
        ? 'mp4'
        : source.uri.pathSegments.last.split('.').last;
    final safeExtension = extension.isEmpty || extension.length > 5
        ? 'mp4'
        : extension;
    final target = File(
      '${directory.path}${Platform.pathSeparator}$id.$safeExtension',
    );
    if (source.path == target.path) return target.path;
    final copied = await source.copy(target.path);
    return copied.path;
  }

  Future<void> _persistMotionRecords(List<MotionRecord> records) async {
    final file = await _recordIndexFile();
    const encoder = JsonEncoder.withIndent('  ');
    await file.writeAsString(
      encoder.convert(records.map(_motionRecordToJson).toList()),
      flush: true,
    );
  }

  Map<String, dynamic> _motionRecordToJson(MotionRecord record) {
    return {
      'id': record.id,
      'videoPath': record.videoPath,
      'templateName': record.templateName,
      'createdAt': record.createdAt.toIso8601String(),
      'durationMs': record.duration.inMilliseconds,
      'score': record.score,
      'logs': record.logs.map(_feedbackLogToJson).toList(),
    };
  }

  Map<String, dynamic> _feedbackLogToJson(MotionFeedbackLog log) {
    return {
      'offsetMs': log.offset.inMilliseconds,
      'score': log.score,
      'phase': log.phase,
      'messages': log.messages,
    };
  }

  MotionRecord? _motionRecordFromJson(Map<String, dynamic> json) {
    final id = json['id']?.toString();
    final videoPath = json['videoPath']?.toString();
    final templateName = json['templateName']?.toString();
    final createdAt = DateTime.tryParse(json['createdAt']?.toString() ?? '');
    if (id == null ||
        videoPath == null ||
        templateName == null ||
        createdAt == null) {
      return null;
    }
    final logs = <MotionFeedbackLog>[];
    final rawLogs = json['logs'];
    if (rawLogs is List) {
      for (final rawLog in rawLogs) {
        if (rawLog is! Map) continue;
        final log = _feedbackLogFromJson(Map<String, dynamic>.from(rawLog));
        if (log != null) logs.add(log);
      }
    }
    return MotionRecord(
      id: id,
      videoPath: videoPath,
      templateName: templateName,
      createdAt: createdAt,
      duration: Duration(milliseconds: _readInt(json['durationMs'])),
      score: _readDouble(json['score']),
      logs: logs,
    );
  }

  MotionFeedbackLog? _feedbackLogFromJson(Map<String, dynamic> json) {
    final phase = json['phase']?.toString();
    if (phase == null) return null;
    final rawMessages = json['messages'];
    return MotionFeedbackLog(
      offset: Duration(milliseconds: _readInt(json['offsetMs'])),
      score: _readDouble(json['score']),
      phase: phase,
      messages: rawMessages is List
          ? rawMessages.map((item) => item.toString()).toList(growable: false)
          : const [],
    );
  }

  Future<void> importTemplate() async {
    final result = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['mb', 'zip'],
      withData: true,
    );
    final file = result?.files.single;
    final bytes = file?.bytes;
    if (file == null || bytes == null) return;

    state = state.copyWith(
      isTemplateLoading: true,
      templateStatus: '正在导入 ${file.name}...',
    );
    try {
      final template = _templateBundleService.loadFromBytes(
        bytes,
        sourceName: file.name,
      );
      _poseDetectionService.resetComparison();
      _aiApiService.configurePrompt(template.knowledgeBase);
      _latestAiSuggestions = null;
      _latestAiSuggestionsAt = null;
      state = state.copyWith(
        isTemplateLoading: false,
        motionTemplate: template,
        aiPrompt: _aiApiService.systemPrompt,
        selectedTemplate: TrainingTemplate(
          id: template.actionType,
          name: template.title,
          category: '导入模板',
          difficulty: '自定义',
          description: template.description,
          keyPoints: template.knowledgeRules
              .map((rule) => rule.message)
              .take(4)
              .toList(growable: false),
        ),
        templateStatus:
            '已导入 ${template.title} · ${template.featureSequence.length} 个特征帧',
      );
    } catch (error) {
      state = state.copyWith(
        isTemplateLoading: false,
        templateStatus: '模板导入失败：$error',
      );
    }
  }

  void deleteCurrentTemplate() {
    _poseDetectionService.resetComparison();
    _latestAiSuggestions = null;
    _latestAiSuggestionsAt = null;
    state = state.copyWith(
      clearSelectedTemplate: true,
      clearMotionTemplate: true,
      analysis: GymnasticsAnalysis.empty(),
      templateStatus: '已删除当前模板，请点击 + 导入 .mb',
    );
  }

  void configureAiApi({
    required String apiKey,
    required String baseUrl,
    required String model,
  }) {
    _aiApiService.configure(apiKey: apiKey, baseUrl: baseUrl, model: model);
    _latestAiSuggestions = null;
    _latestAiSuggestionsAt = null;
    state = state.copyWith(
      aiApiConfigured: _aiApiService.isEnabled,
      aiApiBaseUrl: _aiApiService.baseUrl,
      aiModel: _aiApiService.model,
      aiPrompt: _aiApiService.systemPrompt,
    );
  }

  void configureAiPrompt(String prompt) {
    _aiApiService.configurePrompt(prompt);
    _latestAiSuggestions = null;
    _latestAiSuggestionsAt = null;
    state = state.copyWith(aiPrompt: _aiApiService.systemPrompt);
  }

  Future<void> previewAiPrompt(String prompt) async {
    configureAiPrompt(prompt);
    await generateAiAdvice();
    final suggestions = state.analysis.suggestions.isNotEmpty
        ? state.analysis.suggestions
        : state.aiPreviewSuggestions;
    state = state.copyWith(aiPreviewSuggestions: suggestions);
  }

  Future<void> generateAiAdvice() async {
    final selectedRecord = _selectedMotionRecord();
    if (selectedRecord != null) {
      state = state.copyWith(isGeneratingAiAdvice: true);
      final aiSuggestions = await _aiApiService.refineRecordSuggestions(
        templateName: selectedRecord.templateName,
        score: selectedRecord.score,
        logs: selectedRecord.logs,
      );
      final suggestions =
          aiSuggestions ?? _suggestionsFromLogs(selectedRecord.logs);
      if (!mounted) return;
      state = state.copyWith(
        isGeneratingAiAdvice: false,
        aiPreviewSuggestions: suggestions,
        analysis: GymnasticsAnalysis(
          score: state.analysis.score,
          stability: state.analysis.stability,
          symmetry: state.analysis.symmetry,
          suggestions: suggestions,
          actionName: state.analysis.actionName,
          timestamp: DateTime.now(),
        ),
      );
      return;
    }

    final template = state.motionTemplate;
    final comparison = _lastComparison;
    if (template == null || comparison == null) {
      state = state.copyWith(
        aiPreviewSuggestions: const ['请先加载模板并完成几帧动作捕捉，再生成建议。'],
      );
      return;
    }

    state = state.copyWith(isGeneratingAiAdvice: true);
    final aiSuggestions = await _aiApiService.refineSuggestions(
      template: template,
      comparison: comparison,
      logs: state.liveFeedbackLogs,
    );
    final suggestions =
        aiSuggestions ?? comparison.suggestions.take(3).toList(growable: false);
    if (!mounted) return;
    _latestAiSuggestions = suggestions;
    _latestAiSuggestionsAt = DateTime.now();
    state = state.copyWith(
      isGeneratingAiAdvice: false,
      aiPreviewSuggestions: suggestions,
      analysis: GymnasticsAnalysis(
        score: state.analysis.score,
        stability: state.analysis.stability,
        symmetry: state.analysis.symmetry,
        suggestions: suggestions,
        actionName: state.analysis.actionName,
        timestamp: DateTime.now(),
      ),
    );
  }

  MotionRecord? _selectedMotionRecord() {
    if (state.motionRecords.isEmpty) return null;
    final index = state.selectedRecordIndex
        .clamp(0, state.motionRecords.length - 1)
        .toInt();
    return state.motionRecords[index];
  }

  List<String> _suggestionsFromLogs(List<MotionFeedbackLog> logs) {
    final messages = <String>[];
    for (final log in logs.reversed) {
      for (final message in log.messages) {
        if (message.isNotEmpty && !messages.contains(message)) {
          messages.add(message);
        }
        if (messages.length >= 3) return messages;
      }
    }
    return const ['已保存时间轴日志，可结合视频回看动作节奏与阶段问题。'];
  }

  /// 开始捕捉
  Future<bool> startCapture() async {
    if (state.isCapturing) return true;

    state = state.copyWith(isCapturing: false, isInitializing: true);

    // 初始化相机
    final controller = await _cameraService.initializeCamera();
    if (controller == null) {
      state = state.copyWith(isCapturing: false, isInitializing: false);
      return false;
    }

    // 初始化姿态检测
    _poseDetectionService.initialize();

    var recordingStarted = false;
    try {
      recordingStarted = await _cameraService.startVideoRecording(
        onFrame: _processFrame,
      );
    } catch (_) {
      recordingStarted = false;
    }
    if (!recordingStarted) {
      state = state.copyWith(
        isCapturing: false,
        isInitializing: false,
        aiPreviewSuggestions: const ['录像启动失败，本次采集未开始。请检查相机权限后重试。'],
      );
      return false;
    }

    _poseDetectionService.resetComparison();
    _captureStartedAt = DateTime.now();
    _lastFeedbackLogAt = null;
    _activeRecordingPath = null;
    state = state.copyWith(
      isCapturing: true,
      isInitializing: false,
      liveFeedbackLogs: const [],
    );
    return true;
  }

  /// 暂停捕捉
  Future<MotionRecordDraft?> pauseCapture() async {
    if (!state.isCapturing) return null;

    XFile? recordedFile;
    try {
      recordedFile = await _cameraService.stopVideoRecording();
    } catch (_) {
      recordedFile = null;
    }
    await _cameraService.stopImageStream();
    _activeRecordingPath = recordedFile?.path;

    state = state.copyWith(isCapturing: false, isInitializing: false);
    final videoPath = _activeRecordingPath;
    if (videoPath == null || videoPath.isEmpty) return null;

    final startedAt = _captureStartedAt ?? DateTime.now();
    return MotionRecordDraft(
      videoPath: videoPath,
      templateName: state.motionTemplate?.title ?? '未命名动作',
      createdAt: DateTime.now(),
      duration: DateTime.now().difference(startedAt),
      score: state.analysis.score,
      logs: List<MotionFeedbackLog>.from(state.liveFeedbackLogs),
    );
  }

  Future<void> switchCamera() async {
    if (state.isInitializing || state.isCapturing) return;
    state = state.copyWith(isInitializing: true);
    _isProcessingFrame = false;
    try {
      await _cameraService.switchCamera();
    } finally {
      state = state.copyWith(isCapturing: false, isInitializing: false);
    }
  }

  /// 处理每一帧
  Future<void> _processFrame(CameraImage image) async {
    // 简单速率限制：最多处理 ~5 FPS，进一步减轻设备解码/渲染压力
    final now = DateTime.now();
    if (_lastProcessFrameAt != null &&
        now.difference(_lastProcessFrameAt!).inMilliseconds < 200) {
      return;
    }
    _lastProcessFrameAt = now;

    if (_isProcessingFrame) return;
    _isProcessingFrame = true;

    final startTime = now;
    try {
      final inputImage = _cameraService.convertToInputImage(image);
      if (inputImage == null) return;

      final poses = await _poseDetectionService.detectPose(inputImage);
      final landmarks = _poseDetectionService.extractLandmarks(poses);
      final analysis = _analyzeLandmarks(landmarks);

      // 计算 FPS
      _frameCount += 1;
      final now = DateTime.now();
      if (now.difference(_lastFpsAt).inMilliseconds >= 1000) {
        _frameCount = 0;
        _lastFpsAt = now;
      }

      final latencyMs = now.difference(startTime).inMilliseconds;

      state = state.copyWith(
        poseResult: PoseDetectionResult(
          landmarks: landmarks,
          imageSize: Size(image.width.toDouble(), image.height.toDouble()),
          fps: _frameCount,
          latencyMs: latencyMs,
        ),
        analysis: analysis,
      );
    } finally {
      _isProcessingFrame = false;
    }
  }

  GymnasticsAnalysis _analyzeLandmarks(List<PoseLandmark> landmarks) {
    final template = state.motionTemplate;
    if (template == null) {
      return _poseDetectionService.analyzePose(landmarks);
    }

    final comparison = _poseDetectionService.compareWithTemplate(
      landmarks,
      template,
    );
    if (comparison == null) {
      return GymnasticsAnalysis.empty();
    }
    _lastComparison = comparison;

    final now = DateTime.now();
    final aiFresh =
        _latestAiSuggestionsAt != null &&
        now.difference(_latestAiSuggestionsAt!).inSeconds < 6 &&
        comparison.score < 82;
    final suggestions = aiFresh
        ? _latestAiSuggestions!
        : comparison.suggestions;
    if (now.difference(_lastAiAt).inSeconds >= 8) {
      _lastAiAt = now;
      unawaited(_refreshAiSuggestions(template, comparison));
    }

    final analysis = GymnasticsAnalysis(
      score: comparison.score,
      stability: comparison.stability,
      symmetry: comparison.symmetry,
      suggestions: suggestions,
      actionName: '${template.title} · ${comparison.phaseLabel}',
      timestamp: DateTime.now(),
    );
    _appendFeedbackLog(analysis, comparison);
    return analysis;
  }

  void _appendFeedbackLog(
    GymnasticsAnalysis analysis,
    MotionComparisonResult comparison,
  ) {
    if (!state.isCapturing) return;
    final startedAt = _captureStartedAt;
    if (startedAt == null) return;
    final now = DateTime.now();
    if (_lastFeedbackLogAt != null &&
        now.difference(_lastFeedbackLogAt!).inMilliseconds < 700) {
      return;
    }
    _lastFeedbackLogAt = now;
    final logs = List<MotionFeedbackLog>.from(state.liveFeedbackLogs);
    logs.add(
      MotionFeedbackLog(
        offset: now.difference(startedAt),
        score: comparison.score,
        phase: comparison.phaseLabel,
        messages: analysis.suggestions.take(3).toList(growable: false),
      ),
    );
    if (logs.length > 240) {
      logs.removeRange(0, logs.length - 240);
    }
    state = state.copyWith(liveFeedbackLogs: logs);
  }

  Future<void> _refreshAiSuggestions(
    MotionTemplate template,
    MotionComparisonResult comparison,
  ) async {
    final aiSuggestions = await _aiApiService.refineSuggestions(
      template: template,
      comparison: comparison,
      logs: state.liveFeedbackLogs,
    );
    if (aiSuggestions == null || aiSuggestions.isEmpty || !mounted) return;
    _latestAiSuggestions = aiSuggestions;
    _latestAiSuggestionsAt = DateTime.now();
    state = state.copyWith(
      analysis: GymnasticsAnalysis(
        score: state.analysis.score,
        stability: state.analysis.stability,
        symmetry: state.analysis.symmetry,
        suggestions: aiSuggestions,
        actionName: state.analysis.actionName,
        timestamp: DateTime.now(),
      ),
    );
  }

  /// 更新采集质量
  void setQuality(int index) {
    state = state.copyWith(qualityIndex: index);
  }

  /// 更新模型选择
  void setModel(int index) {
    state = state.copyWith(modelIndex: index);
  }

  /// 更新推理挡位
  void setTier(int index) {
    state = state.copyWith(tierIndex: index);
  }

  /// 选择训练模板
  void selectTemplate(TrainingTemplate? template) {
    state = state.copyWith(selectedTemplate: template);
  }

  /// 释放资源
  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _cameraService.dispose();
    _poseDetectionService.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // 在应用暂停或进入后台时停止图像流，防止相机在 FlutterJNI 已分离时发送消息
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.inactive) {
      if (this.state.isCapturing) {
        unawaited(_cameraService.stopImageStream());
      }
    }

    // 在应用恢复时，如果之前处于捕捉状态则重新开始图像流
    if (state == AppLifecycleState.resumed) {
      if (this.state.isCapturing) {
        unawaited(_cameraService.startImageStream(_processFrame));
      }
    }

    // 在应用完全分离/销毁时释放相机资源，避免原生注册的接收器泄露
    if (state == AppLifecycleState.detached) {
      unawaited(_cameraService.dispose());
    }
  }

  int _readInt(Object? value, {int fallback = 0}) {
    if (value is num) return value.toInt();
    return int.tryParse(value?.toString() ?? '') ?? fallback;
  }

  double _readDouble(Object? value, {double fallback = 0}) {
    if (value is num) return value.toDouble();
    return double.tryParse(value?.toString() ?? '') ?? fallback;
  }
}
