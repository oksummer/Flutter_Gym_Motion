import 'package:flutter/material.dart';
import 'package:camera/camera.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_mlkit_pose_detection/google_mlkit_pose_detection.dart';
import 'dart:async';
import 'dart:developer' as developer;

import '../constants/app_colors.dart';
import '../models/gymnastics_analysis.dart';
import '../providers/training_session_provider.dart';
import '../services/camera_service.dart';
import '../services/gymnastics_action_analyzer.dart';
import '../services/pose_detection_service.dart';
import '../widgets/pose_visualization_layer.dart';

class CameraScreen extends ConsumerStatefulWidget {
  const CameraScreen({super.key});

  @override
  ConsumerState<CameraScreen> createState() => _CameraScreenState();
}

class _CameraScreenState extends ConsumerState<CameraScreen> {
  late CameraService _cameraService;
  late PoseDetectionService _poseDetectionService;
  late GymnasticsActionAnalyzer _actionAnalyzer;
  late Future<void> _initializeControllerFuture;
  bool _isProcessingFrame = false;
  bool _captureStarted = false;
  bool _isSwitchingCamera = false;
  bool _useAccurateModel = false;
  bool _isSwitchingModel = false;
  String _poseInfo = '初始化中...';
  List<PoseKeypoint> _keypoints = [];
  int _frameImageWidth = 1080;
  int _frameImageHeight = 1920;
  int _fps = 0;
  int _frameLatencyMs = 0;
  final List<int> _latencyHistory = [];
  DateTime _lastFrameTime = DateTime.now();
  DateTime _lastFrameReceivedAt = DateTime.now();
  int _frameCount = 0;
  Timer? _streamWatchdog;
  bool _isRecoveringStream = false;

  @override
  void initState() {
    super.initState();
    _cameraService = CameraService();
    _poseDetectionService = PoseDetectionService();
    _actionAnalyzer = GymnasticsActionAnalyzer();
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) {
        return;
      }
      ref.read(trainingSessionProvider.notifier).updateStatus('正在初始化相机与识别服务');
    });
    _startStreamWatchdog();
    _initializeControllerFuture = _initializeCamera();
  }

  Future<void> _initializeCamera() async {
    try {
      await _cameraService.initializeFFCamera();
      await _poseDetectionService.initialize();

      if (mounted) {
        setState(() {
          _poseInfo = '摄像头已就绪，点击开始进行实时捕捉';
        });
      }

      ref.read(trainingSessionProvider.notifier).attachCamera('摄像头已就绪');
    } catch (e) {
      if (mounted) {
        setState(() {
          _poseInfo = '初始化失败: ${e.toString()}';
        });
      }
      ref.read(trainingSessionProvider.notifier).detachCamera('初始化失败');
      developer.log('初始化失败: $e');
    }
  }

  Future<void> _startCapture() async {
    if (_captureStarted) {
      return;
    }

    final controller = _cameraService.controller;
    if (controller == null || !controller.value.isInitialized) {
      ref.read(trainingSessionProvider.notifier).updateStatus('摄像头未就绪，无法开始');
      return;
    }

    try {
      if (!controller.value.isStreamingImages) {
        await controller.startImageStream(_processFrame);
      }
      _lastFrameReceivedAt = DateTime.now();
      ref.read(trainingSessionProvider.notifier).startSession();
      if (mounted) {
        setState(() {
          _captureStarted = true;
          _poseInfo = 'SKELETON TRACKING ACTIVE';
          _keypoints = [];
        });
      }
    } catch (e) {
      developer.log('启动捕捉失败: $e');
      ref.read(trainingSessionProvider.notifier).updateStatus('启动捕捉失败');
    }
  }

  Future<void> _pauseCapture() async {
    if (!_captureStarted) {
      return;
    }

    try {
      final controller = _cameraService.controller;
      if (controller != null && controller.value.isStreamingImages) {
        await controller.stopImageStream();
      }

      ref.read(trainingSessionProvider.notifier).pauseSession();

      if (mounted) {
        setState(() {
          _captureStarted = false;
          _poseInfo = '识别已暂停，点击开始继续';
        });
      }
    } catch (e) {
      developer.log('暂停捕捉失败: $e');
    }
  }

  Future<void> _switchPoseModel(bool useAccurate) async {
    if (_isSwitchingModel || useAccurate == _useAccurateModel) {
      return;
    }

    final controller = _cameraService.controller;
    final wasStreaming =
        controller != null && controller.value.isStreamingImages;

    setState(() {
      _isSwitchingModel = true;
    });

    try {
      if (wasStreaming) {
        await controller.stopImageStream();
      }

      final model = useAccurate
          ? PoseDetectionModel.accurate
          : PoseDetectionModel.base;
      await _poseDetectionService.switchModel(model);

      if (wasStreaming && controller.value.isInitialized) {
        await controller.startImageStream(_processFrame);
      }

      setState(() {
        _useAccurateModel = useAccurate;
        // 切换模型时重置延迟历史，避免旧数据混入新模型统计
        _latencyHistory.clear();
      });

      if (mounted) {
        final label = useAccurate ? '准确模式 (Accurate)' : '快速模式 (Base)';
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('已切换至 $label'),
            duration: const Duration(seconds: 2),
            behavior: SnackBarBehavior.floating,
            backgroundColor: useAccurate
                ? const Color(0xFF6366F1)
                : const Color(0xFF32D583),
          ),
        );
      }
    } catch (e) {
      developer.log('切换模型失败: $e');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('模型切换失败，请重试'),
            duration: Duration(seconds: 2),
            behavior: SnackBarBehavior.floating,
            backgroundColor: Color(0xFFEF4444),
          ),
        );
      }
    } finally {
      setState(() {
        _isSwitchingModel = false;
      });
    }
  }

  Future<void> _switchCamera() async {
    if (_isSwitchingCamera) {
      return;
    }

    final controller = _cameraService.controller;
    if (controller == null || !controller.value.isInitialized) {
      ref.read(trainingSessionProvider.notifier).updateStatus('摄像头未就绪，无法切换');
      return;
    }

    final wasCapturing =
        _captureStarted &&
        controller.value.isStreamingImages &&
        ref.read(trainingSessionProvider).sessionActive;

    try {
      if (mounted) {
        setState(() {
          _isSwitchingCamera = true;
          _captureStarted = false;
          _poseInfo = '切换摄像头中...';
          _keypoints = [];
        });
      }

      await _cameraService.switchCamera();

      final switchedController = _cameraService.controller;
      if (wasCapturing &&
          switchedController != null &&
          switchedController.value.isInitialized) {
        await switchedController.startImageStream(_processFrame);
      }

      final isFront =
          _cameraService.currentLensDirection == CameraLensDirection.front;

      if (mounted) {
        setState(() {
          _captureStarted = wasCapturing;
          _poseInfo = isFront ? '已切换到前置摄像头' : '已切换到后置摄像头';
        });
      }
      ref
          .read(trainingSessionProvider.notifier)
          .attachCamera(isFront ? '当前为前置摄像头' : '当前为后置摄像头');
    } catch (e) {
      developer.log('切换摄像头失败: $e');
      ref.read(trainingSessionProvider.notifier).updateStatus('切换摄像头失败');
      if (mounted) {
        setState(() {
          _poseInfo = '切换摄像头失败';
        });
      }
    } finally {
      if (mounted) {
        setState(() {
          _isSwitchingCamera = false;
        });
      }
    }
  }

  Future<void> _processFrame(CameraImage image) async {
    if (_isProcessingFrame) {
      return;
    }

    try {
      _lastFrameReceivedAt = DateTime.now();
      final session = ref.read(trainingSessionProvider);
      if (!session.sessionActive || !_poseDetectionService.isInitialized) {
        return;
      }

      _isProcessingFrame = true;
      final frameStartTime = DateTime.now();
      final controller = _cameraService.controller;
      if (controller == null) {
        return;
      }

      final keypoints = await _poseDetectionService.detectPose(
        image,
        sensorOrientation: controller.description.sensorOrientation,
        lensDirection: controller.description.lensDirection,
        deviceOrientation: controller.value.deviceOrientation,
      );
      final analysis = _actionAnalyzer.analyze(keypoints);

      _frameCount++;
      final now = DateTime.now();
      final elapsed = now.difference(_lastFrameTime).inMilliseconds;
      if (elapsed >= 1000) {
        _fps = _frameCount;
        _frameCount = 0;
        _lastFrameTime = now;
      }

      ref
          .read(trainingSessionProvider.notifier)
          .updateFrame(analysis: analysis, fps: _fps);

      final frameLatency = DateTime.now()
          .difference(frameStartTime)
          .inMilliseconds;

      _latencyHistory.add(frameLatency);
      if (_latencyHistory.length > 10) {
        _latencyHistory.removeAt(0);
      }
      final avgLatency = _latencyHistory.isEmpty
          ? frameLatency
          : (_latencyHistory.reduce((a, b) => a + b) / _latencyHistory.length)
                .round();

      if (mounted) {
        setState(() {
          _keypoints = keypoints;
          _frameImageWidth = image.width;
          _frameImageHeight = image.height;
          _poseInfo = analysis.summary;
          _frameLatencyMs = avgLatency;
        });
      }
    } catch (e) {
      developer.log('处理帧失败: $e');
    } finally {
      _isProcessingFrame = false;
    }
  }

  @override
  void dispose() {
    final controller = _cameraService.controller;
    final container = ProviderScope.containerOf(context, listen: false);
    _streamWatchdog?.cancel();
    if (controller != null && controller.value.isStreamingImages) {
      controller.stopImageStream();
    }
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    _cameraService.dispose();
    _poseDetectionService.dispose();
    Future.microtask(() {
      container
          .read(trainingSessionProvider.notifier)
          .detachCamera('摄像头已关闭，结果已保留');
    });
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final session = ref.watch(trainingSessionProvider);
    final recentAnalyses = session.recentAnalyses;
    final recognizedActions = recentAnalyses.take(3).toList();

    return Scaffold(
      backgroundColor: const Color(0xFF0B0B0E),
      body: FutureBuilder<void>(
        future: _initializeControllerFuture,
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.done) {
            return Padding(
              padding: const EdgeInsets.all(16),
              child: LayoutBuilder(
                builder: (context, constraints) {
                  // 计算视频实际显示宽度以对齐左侧面板
                  // 用 previewSize（初始化即可用）比 _frameImageWidth 更稳定
                  final ctrl = _cameraService.controller;
                  final ps = ctrl?.value.previewSize;
                  final rawW = (ps?.width ?? _frameImageWidth.toDouble()).clamp(
                    1.0,
                    double.infinity,
                  );
                  final rawH = (ps?.height ?? _frameImageHeight.toDouble())
                      .clamp(1.0, double.infinity);
                  // 始终取竖向比例（视频在横屏下以竖向呈现）
                  final videoAspect = rawW < rawH ? rawW / rawH : rawH / rawW;

                  // 纵向非视频元素高度估算：
                  //   header ~40 + gap 12 + card-padding-v 24
                  //   + fps-row 20 + gaps 20 + stats-row 20 = 136
                  const verticalOverhead = 136.0;
                  final videoH = (constraints.maxHeight - verticalOverhead)
                      .clamp(60.0, constraints.maxHeight * 0.9);
                  final videoW = videoH * videoAspect;
                  // left panel = 视频宽度 + 卡片水平内边距 (12+12=24)
                  final leftW = (videoW + 24.0).clamp(
                    160.0,
                    constraints.maxWidth * 0.52,
                  );

                  return Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      SizedBox(
                        width: leftW,
                        child: _buildLeftCapturePanel(
                          session: session,
                          showPreview: _captureStarted && !_isSwitchingCamera,
                        ),
                      ),
                      const SizedBox(width: 16),
                      Expanded(
                        child: _buildRightControlPanel(
                          session: session,
                          recognizedActions: recognizedActions,
                        ),
                      ),
                    ],
                  );
                },
              ),
            );
          } else if (snapshot.hasError) {
            return Center(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  const Icon(
                    Icons.error_outline,
                    color: AppColors.accentRed,
                    size: 48,
                  ),
                  const SizedBox(height: 16),
                  Text(
                    '初始化失败',
                    style: TextStyle(
                      color: AppColors.textPrimary,
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    snapshot.error.toString(),
                    style: const TextStyle(
                      color: AppColors.textSecondary,
                      fontSize: 12,
                    ),
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 24),
                  ElevatedButton(
                    onPressed: () {
                      Navigator.of(context).pop();
                    },
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppColors.primaryCyan,
                    ),
                    child: const Text('返回'),
                  ),
                ],
              ),
            );
          } else {
            return Center(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  const SizedBox(
                    width: 48,
                    height: 48,
                    child: CircularProgressIndicator(
                      color: AppColors.primaryCyan,
                    ),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    '初始化摄像头中...',
                    style: TextStyle(
                      color: AppColors.textPrimary,
                      fontSize: 14,
                    ),
                  ),
                ],
              ),
            );
          }
        },
      ),
    );
  }

  Widget _buildLeftCapturePanel({
    required TrainingSessionState session,
    required bool showPreview,
  }) {
    final controller = _cameraService.controller;
    final hasController = controller != null && controller.value.isInitialized;
    final isFrontLens =
        _cameraService.currentLensDirection == CameraLensDirection.front;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        LayoutBuilder(
          builder: (context, constraints) {
            final headerActions = Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                _buildLensChip(isFrontLens),
                const SizedBox(width: 8),
                _buildSwitchCameraButton(),
              ],
            );

            if (constraints.maxWidth < 420) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    '体操动作捕捉',
                    style: TextStyle(
                      color: Color(0xFFFAFAF9),
                      fontSize: 24,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 8),
                  headerActions,
                ],
              );
            }

            return Row(
              children: [
                const Text(
                  '体操动作捕捉',
                  style: TextStyle(
                    color: Color(0xFFFAFAF9),
                    fontSize: 24,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const Spacer(),
                headerActions,
              ],
            );
          },
        ),
        const SizedBox(height: 12),
        Expanded(
          child: Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: const Color(0xFF16161A),
              borderRadius: BorderRadius.circular(20),
            ),
            child: Column(
              children: [
                Row(
                  children: [
                    Text(
                      showPreview ? '实时捕捉' : '等待开始',
                      style: const TextStyle(
                        color: Color(0xFF32D583),
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const Spacer(),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: _useAccurateModel
                            ? const Color(0xFF6366F1).withValues(alpha: 0.18)
                            : const Color(0xFF32D583).withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(6),
                        border: Border.all(
                          color: _useAccurateModel
                              ? const Color(0xFF6366F1)
                              : const Color(0xFF32D583),
                          width: 0.8,
                        ),
                      ),
                      child: Text(
                        _useAccurateModel ? '准确' : '快速',
                        style: TextStyle(
                          color: _useAccurateModel
                              ? const Color(0xFF818CF8)
                              : const Color(0xFF32D583),
                          fontSize: 10,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Text(
                      '${session.fps} FPS',
                      style: const TextStyle(
                        color: Color(0xFFFAFAF9),
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Expanded(
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(18),
                    child: Container(
                      width: double.infinity,
                      color: const Color(0xFF0F1620),
                      child: !hasController
                          ? const Center(
                              child: Text(
                                '摄像头不可用',
                                style: TextStyle(
                                  color: Color(0xFF6B6B70),
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            )
                          : !showPreview
                          ? Center(
                              child: Text(
                                _poseInfo,
                                style: const TextStyle(
                                  color: Color(0xFF6B6B70),
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                ),
                                textAlign: TextAlign.center,
                              ),
                            )
                          : _buildPreviewContent(controller, isFrontLens),
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Text(
                      '关键点 ${_keypoints.length}/33',
                      style: const TextStyle(
                        color: Color(0xFFFFFFCC),
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Text(
                      _frameLatencyMs > 0 ? '延迟 ${_frameLatencyMs}ms' : '延迟 --',
                      style: const TextStyle(
                        color: Color(0xFFFFFFCC),
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const Spacer(),
                    Expanded(
                      flex: 3,
                      child: Text(
                        _poseInfo,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        textAlign: TextAlign.right,
                        style: const TextStyle(
                          color: Color(0xFF8E8E93),
                          fontSize: 11,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildRightControlPanel({
    required TrainingSessionState session,
    required List<GymnasticsAnalysis> recognizedActions,
  }) {
    return Container(
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(
        color: const Color(0xFF0B0B0E),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        children: [
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: const Color(0xFF16161A),
              borderRadius: BorderRadius.circular(16),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  '模型选择',
                  style: TextStyle(
                    color: Color(0xFFFAFAF9),
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 4),
                const Text(
                  '选择动作识别模型',
                  style: TextStyle(
                    color: Color(0xFF8E8E93),
                    fontSize: 11,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: _buildModelChip(
                        label: '快速',
                        sublabel: 'Base',
                        selected: !_useAccurateModel,
                        loading: _isSwitchingModel && _useAccurateModel,
                        onTap: () => _switchPoseModel(false),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: _buildModelChip(
                        label: '准确',
                        sublabel: 'Accurate',
                        selected: _useAccurateModel,
                        loading: _isSwitchingModel && !_useAccurateModel,
                        onTap: () => _switchPoseModel(true),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: _buildMetricCard(
                  title: '得分',
                  value: '${session.currentAnalysis.postureScore}',
                  valueColor: const Color(0xFF32D583),
                ),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: _buildMetricCard(
                  title: '稳定',
                  value: '${session.currentAnalysis.stabilityScore}%',
                  valueColor: const Color(0xFF6366F1),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Expanded(
            child: Container(
              width: double.infinity,
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: const Color(0xFF16161A),
                borderRadius: BorderRadius.circular(16),
              ),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      '动作识别',
                      style: TextStyle(
                        color: Color(0xFFFAFAF9),
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 8),
                    if (recognizedActions.isEmpty)
                      const Text(
                        '• 等待识别结果',
                        style: TextStyle(
                          color: Color(0xFFFAFAF9),
                          fontSize: 13,
                          fontWeight: FontWeight.w500,
                        ),
                      )
                    else
                      ...recognizedActions.map(
                        (item) => Padding(
                          padding: const EdgeInsets.only(bottom: 5),
                          child: Text(
                            '• ${item.actionLabel}  ${(item.confidence * 100).toStringAsFixed(0)}%',
                            style: const TextStyle(
                              color: Color(0xFFFAFAF9),
                              fontSize: 13,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: SizedBox(
                  height: 44,
                  child: ElevatedButton(
                    onPressed: session.cameraReady && !_captureStarted
                        ? _startCapture
                        : null,
                    style: ElevatedButton.styleFrom(
                      elevation: 0,
                      backgroundColor: const Color(0xFF32D583),
                      foregroundColor: const Color(0xFF0B0B0E),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    child: const Text(
                      '开始',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: SizedBox(
                  height: 44,
                  child: ElevatedButton(
                    onPressed: _captureStarted ? _pauseCapture : null,
                    style: ElevatedButton.styleFrom(
                      elevation: 0,
                      backgroundColor: const Color(0xFFE85A4F),
                      foregroundColor: Colors.white,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    child: const Text(
                      '暂停',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildModelChip({
    required String label,
    required String sublabel,
    required bool selected,
    bool loading = false,
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      onTap: loading ? null : onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        width: double.infinity,
        padding: const EdgeInsets.symmetric(vertical: 8),
        decoration: BoxDecoration(
          color: selected ? const Color(0xFF6366F1) : const Color(0xFF1A1A1E),
          borderRadius: BorderRadius.circular(10),
          border: selected
              ? null
              : Border.all(color: const Color(0xFF2C2C2E), width: 1),
        ),
        child: loading
            ? const Center(
                child: SizedBox(
                  width: 14,
                  height: 14,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: Color(0xFFFAFAF9),
                  ),
                ),
              )
            : Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    label,
                    style: TextStyle(
                      color: const Color(0xFFFAFAF9),
                      fontSize: 12,
                      fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
                    ),
                  ),
                  Text(
                    sublabel,
                    style: TextStyle(
                      color: selected
                          ? const Color(0xFFDDD6FE)
                          : const Color(0xFF8E8E93),
                      fontSize: 9,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ],
              ),
      ),
    );
  }

  Widget _buildMetricCard({
    required String title,
    required String value,
    required Color valueColor,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
      decoration: BoxDecoration(
        color: const Color(0xFF1A1A1E),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: const TextStyle(
              color: Color(0xFF8E8E93),
              fontSize: 11,
              fontWeight: FontWeight.w500,
            ),
          ),
          Text(
            value,
            style: TextStyle(
              color: valueColor,
              fontSize: 18,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildPreviewContent(
    CameraController controller,
    bool mirrorSkeleton,
  ) {
    final previewSize = controller.value.previewSize;
    final previewWidth = previewSize?.width ?? 1080;
    final previewHeight = previewSize?.height ?? 1920;

    return LayoutBuilder(
      builder: (context, constraints) {
        return ClipRect(
          child: FittedBox(
            fit: BoxFit.contain,
            child: SizedBox(
              width: previewWidth,
              height: previewHeight,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  CameraPreview(controller),
                  Positioned.fill(
                    child: PoseVisualization(
                      keypoints: _keypoints,
                      imageWidth: _frameImageWidth,
                      imageHeight: _frameImageHeight,
                      mirrorHorizontally: mirrorSkeleton,
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildLensChip(bool isFrontLens) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: const Color(0xFF1A1A1E),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        isFrontLens ? '前置镜头' : '后置镜头',
        style: const TextStyle(
          color: Color(0xFFFAFAF9),
          fontSize: 10,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }

  Widget _buildSwitchCameraButton() {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: _isSwitchingCamera ? null : _switchCamera,
        borderRadius: BorderRadius.circular(999),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          decoration: BoxDecoration(
            color: const Color(0xFFFCFCFC),
            borderRadius: BorderRadius.circular(999),
          ),
          child: Text(
            _isSwitchingCamera ? '切换中...' : '切换摄像头',
            style: const TextStyle(
              color: Colors.black,
              fontSize: 10,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      ),
    );
  }

  void _startStreamWatchdog() {
    _streamWatchdog?.cancel();
    _streamWatchdog = Timer.periodic(const Duration(seconds: 2), (_) async {
      if (!mounted ||
          _isRecoveringStream ||
          _isSwitchingCamera ||
          !_captureStarted) {
        return;
      }

      final controller = _cameraService.controller;
      if (controller == null || !controller.value.isInitialized) {
        return;
      }

      final silence = DateTime.now().difference(_lastFrameReceivedAt);
      if (silence < const Duration(seconds: 2)) {
        return;
      }

      await _restartImageStream();
    });
  }

  Future<void> _restartImageStream() async {
    final controller = _cameraService.controller;
    if (controller == null || !controller.value.isInitialized) {
      return;
    }

    try {
      _isRecoveringStream = true;
      developer.log('检测到图像流停滞，正在自动重启图像流');
      if (controller.value.isStreamingImages) {
        await controller.stopImageStream();
      }
      await Future<void>.delayed(const Duration(milliseconds: 120));
      await controller.startImageStream(_processFrame);
      _lastFrameReceivedAt = DateTime.now();
    } catch (e) {
      developer.log('自动恢复图像流失败: $e');
    } finally {
      _isRecoveringStream = false;
    }
  }
}
