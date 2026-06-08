import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../constants/app_colors.dart';
import '../models/gymnastics_analysis.dart';
import '../providers/training_session_provider.dart';
import '../widgets/ai_suggestion_card.dart';
import '../widgets/control_buttons.dart';
import '../widgets/preview_card.dart';
import '../widgets/prompt_settings_page.dart';
import '../widgets/record_page.dart';
import '../widgets/score_row.dart';
import '../widgets/settings_page.dart';
import '../widgets/template_page.dart';
import '../widgets/template_strip.dart';

/// 主页面
enum _HomePage { capture, templates, record, promptSettings }

/// 主屏幕 - 使用 Riverpod 管理状态
class HomeScreen extends ConsumerStatefulWidget {
  const HomeScreen({super.key});

  @override
  ConsumerState<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends ConsumerState<HomeScreen> {
  _HomePage _page = _HomePage.capture;
  bool _settingsPanelOpen = false;

  @override
  Widget build(BuildContext context) {
    final session = ref.watch(trainingSessionProvider);

    return Scaffold(
      backgroundColor: AppColors.scaffold,
      body: SafeArea(
        child: Center(
          child: FittedBox(
            fit: BoxFit.contain,
            child: SizedBox(
              width: 874,
              height: 402,
              child: Stack(
                children: [
                  Padding(
                    padding: const EdgeInsets.all(16),
                    child: AnimatedSwitcher(
                      duration: const Duration(milliseconds: 220),
                      child: switch (_page) {
                        _HomePage.capture => _buildCapturePage(session),
                        _HomePage.templates => _buildTemplatePage(session),
                        _HomePage.record => _buildRecordPage(session),
                        _HomePage.promptSettings => _buildPromptSettingsPage(),
                      },
                    ),
                  ),
                  if (_settingsPanelOpen)
                    Positioned.fill(
                      child: GestureDetector(
                        onTap: _closeSettingsPanel,
                        child: Container(
                          color: Colors.black.withValues(alpha: 0.28),
                        ),
                      ),
                    ),
                  AnimatedPositioned(
                    duration: const Duration(milliseconds: 240),
                    curve: Curves.easeOutCubic,
                    top: 0,
                    bottom: 0,
                    right: _settingsPanelOpen ? 0 : -420,
                    width: 400,
                    child: _buildSettingsPage(session),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildCapturePage(TrainingSession session) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          flex: 6,
          child: Column(
            children: [
              TemplateStrip(
                onTapTemplate: () => _switchPage(_HomePage.templates),
                onTapCameraSwitch: () => _handleCameraSwitch(session),
                templateName: session.motionTemplate?.title ?? '加载动作模板',
              ),
              const SizedBox(height: 8),
              Expanded(
                child: PreviewCard(
                  poseResult: session.poseResult,
                  isCapturing: session.isCapturing,
                  isInitializing: session.isInitializing,
                  cameraController: ref.read(cameraServiceProvider).controller,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(width: 16),
        Expanded(
          flex: 5,
          child: Column(
            children: [
              ScoreRow(
                score: session.analysis.score,
                onTapSettings: _openSettingsPanel,
              ),
              const SizedBox(height: 8),
              Expanded(
                child: AiSuggestionCard(
                  suggestions: session.analysis.suggestions,
                  logs: session.liveFeedbackLogs,
                ),
              ),
              const SizedBox(height: 8),
              ControlButtons(
                isCapturing: session.isCapturing,
                onStart: _startCaptureWithFeedback,
                onStop: () => _stopCaptureAndAskSave(),
                onRecord: () => _switchPage(_HomePage.record),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildTemplatePage(TrainingSession session) {
    return TemplatePage(
      session: session,
      onBack: () => _switchPage(_HomePage.capture),
      onImportTemplate: () =>
          ref.read(trainingSessionProvider.notifier).importTemplate(),
      onDeleteTemplate: () =>
          ref.read(trainingSessionProvider.notifier).deleteCurrentTemplate(),
    );
  }

  Widget _buildRecordPage(TrainingSession session) {
    return RecordPage(
      session: session,
      onSelectRecord: (index) =>
          ref.read(trainingSessionProvider.notifier).selectMotionRecord(index),
      onBack: () => _switchPage(_HomePage.capture),
      onGenerateAdvice: () =>
          ref.read(trainingSessionProvider.notifier).generateAiAdvice(),
    );
  }

  Widget _buildPromptSettingsPage() {
    final session = ref.watch(trainingSessionProvider);
    return PromptSettingsPage(
      session: session,
      onBack: () => _switchPage(_HomePage.capture),
      onSave: (prompt) =>
          ref.read(trainingSessionProvider.notifier).configureAiPrompt(prompt),
      onPreview: (prompt) =>
          ref.read(trainingSessionProvider.notifier).previewAiPrompt(prompt),
    );
  }

  Widget _buildSettingsPage(TrainingSession session) {
    return SettingsPage(
      session: session,
      qualityIndex: session.qualityIndex,
      modelIndex: session.modelIndex,
      tierIndex: session.tierIndex,
      onBack: _closeSettingsPanel,
      onQualityChanged: (index) =>
          ref.read(trainingSessionProvider.notifier).setQuality(index),
      onModelChanged: (index) =>
          ref.read(trainingSessionProvider.notifier).setModel(index),
      onTierChanged: (index) =>
          ref.read(trainingSessionProvider.notifier).setTier(index),
      onAiConfigSaved: (apiKey, baseUrl, model) => ref
          .read(trainingSessionProvider.notifier)
          .configureAiApi(apiKey: apiKey, baseUrl: baseUrl, model: model),
      onPromptSettings: () {
        _closeSettingsPanel();
        _switchPage(_HomePage.promptSettings);
      },
    );
  }

  void _switchPage(_HomePage page) {
    if (_page == page) return;
    setState(() {
      _settingsPanelOpen = false;
      _page = page;
    });
  }

  void _openSettingsPanel() {
    setState(() => _settingsPanelOpen = true);
  }

  void _closeSettingsPanel() {
    if (!_settingsPanelOpen) return;
    setState(() => _settingsPanelOpen = false);
  }

  void _handleCameraSwitch(TrainingSession session) {
    if (session.isCapturing) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('录制中无法切换摄像头，请先停止采集')),
      );
      return;
    }
    ref.read(trainingSessionProvider.notifier).switchCamera();
  }

  Future<void> _startCaptureWithFeedback() async {
    final started =
        await ref.read(trainingSessionProvider.notifier).startCapture();
    if (!mounted || started) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('录像启动失败，本次采集未开始')),
    );
  }

  Future<void> _stopCaptureAndAskSave() async {
    final draft =
        await ref.read(trainingSessionProvider.notifier).pauseCapture();
    if (!mounted) return;
    if (draft == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('录像文件生成失败，本次动作记录未保存')),
      );
      return;
    }
    final shouldSave = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          backgroundColor: AppColors.card,
          title: const Text(
            '保存动作记录？',
            style: TextStyle(color: AppColors.textPrimary),
          ),
          content: Text(
            '本次录制 ${draft.duration.inSeconds} 秒，包含 ${draft.logs.length} 条实时反馈日志。',
            style: const TextStyle(color: AppColors.textSecondary),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text('否'),
            ),
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: const Text('是，保存'),
            ),
          ],
        );
      },
    );
    if (shouldSave == true) {
      try {
        await ref.read(trainingSessionProvider.notifier).saveMotionRecord(draft);
        if (!mounted) return;
        _switchPage(_HomePage.record);
      } catch (_) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('动作记录保存失败，请稍后重试')),
        );
      }
    }
  }
}
