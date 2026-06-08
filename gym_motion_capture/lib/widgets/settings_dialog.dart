import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../constants/app_colors.dart';
import '../models/gymnastics_analysis.dart';
import 'settings_card.dart';

/// 显示设置对话框（从中间弹出）
void showSettingsDialog({
  required BuildContext context,
  required TrainingSession session,
  required ValueChanged<int> onQualityChanged,
  required ValueChanged<int> onModelChanged,
  required ValueChanged<int> onTierChanged,
  required void Function(String apiKey, String baseUrl, String model)
      onAiConfigSaved,
  required VoidCallback onPromptSettings,
}) {
  showDialog(
    context: context,
    barrierDismissible: true,
    barrierColor: Colors.black54,
    builder: (context) {
      return Dialog(
        backgroundColor: AppColors.scaffold,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
        ),
        child: SizedBox(
          width: 480,
          height: 520,
          child: _SettingsDialogContent(
            session: session,
            onQualityChanged: onQualityChanged,
            onModelChanged: onModelChanged,
            onTierChanged: onTierChanged,
            onAiConfigSaved: onAiConfigSaved,
            onPromptSettings: onPromptSettings,
          ),
        ),
      );
    },
  );
}

class _SettingsDialogContent extends StatelessWidget {
  const _SettingsDialogContent({
    required this.session,
    required this.onQualityChanged,
    required this.onModelChanged,
    required this.onTierChanged,
    required this.onAiConfigSaved,
    required this.onPromptSettings,
  });

  final TrainingSession session;
  final ValueChanged<int> onQualityChanged;
  final ValueChanged<int> onModelChanged;
  final ValueChanged<int> onTierChanged;
  final void Function(String apiKey, String baseUrl, String model)
      onAiConfigSaved;
  final VoidCallback onPromptSettings;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        _buildHeader(context),
        Expanded(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
            child: Column(
              children: [
                _buildQualitySection(),
                const SizedBox(height: 12),
                _buildTierSection(),
                const SizedBox(height: 12),
                _buildModelSection(),
                const SizedBox(height: 12),
                _AiSettingsSection(
                  session: session,
                  onSaved: onAiConfigSaved,
                  onPromptSettings: onPromptSettings,
                ),
              ],
            ),
          ),
        ),
        // 保存设置按钮
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          child: InkWell(
            onTap: () {
              onAiConfigSaved(
                session.aiApiKey ?? '',
                session.aiApiBaseUrl,
                session.aiModel,
              );
              Navigator.of(context).pop();
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(content: Text('设置已保存')),
              );
            },
            borderRadius: BorderRadius.circular(12),
            child: Container(
              height: 46,
              decoration: BoxDecoration(
                color: AppColors.success,
                borderRadius: BorderRadius.circular(12),
              ),
              alignment: Alignment.center,
              child: Text(
                '保存设置',
                style: GoogleFonts.dmSans(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                  color: AppColors.scaffold,
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildHeader(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      decoration: BoxDecoration(
        color: AppColors.card,
        borderRadius: const BorderRadius.vertical(
          top: Radius.circular(20),
        ),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.end,
        children: [
          InkWell(
            onTap: () => Navigator.of(context).pop(),
            borderRadius: BorderRadius.circular(12),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
              decoration: BoxDecoration(
                color: AppColors.tile,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Text(
                '关闭',
                style: GoogleFonts.dmSans(
                  fontSize: 12,
                  color: AppColors.textPrimary,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildQualitySection() {
    final qualityOptions = ['高质量', '中等质量', '低质量'];
    final qualityDescs = ['细节复盘', '推荐默认', '长时训练'];

    return SettingsCard(
      title: '摄像头画质',
      subtitle: '选择摄像头分辨率与帧率',
      child: Row(
        children: List.generate(qualityOptions.length, (index) {
          final selected = index == session.qualityIndex;
          return Expanded(
            child: Padding(
              padding: EdgeInsets.only(
                left: index == 0 ? 0 : 4,
                right: index == qualityOptions.length - 1 ? 0 : 4,
              ),
              child: InkWell(
                onTap: () => onQualityChanged(index),
                borderRadius: BorderRadius.circular(12),
                child: Container(
                  height: 48,
                  decoration: BoxDecoration(
                    color: selected ? AppColors.primary : AppColors.tile,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  alignment: Alignment.center,
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text(
                        qualityOptions[index],
                        style: GoogleFonts.dmSans(
                          fontSize: 13,
                          color: selected ? Colors.white : AppColors.textPrimary,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      Text(
                        qualityDescs[index],
                        style: GoogleFonts.dmSans(
                          fontSize: 9,
                          color: selected
                              ? AppColors.textOnPrimary
                              : AppColors.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );
        }),
      ),
    );
  }

  Widget _buildTierSection() {
    final tierOptions = ['快速', '平衡', '精确'];
    final tierDescs = ['响应优先', '推荐默认', '评分复盘'];

    return SettingsCard(
      title: '视觉模型档位',
      subtitle: '设置骨骼精度',
      child: Row(
        children: List.generate(tierOptions.length, (index) {
          final selected = index == session.tierIndex;
          return Expanded(
            child: Padding(
              padding: EdgeInsets.only(
                left: index == 0 ? 0 : 4,
                right: index == tierOptions.length - 1 ? 0 : 4,
              ),
              child: InkWell(
                onTap: () => onTierChanged(index),
                borderRadius: BorderRadius.circular(12),
                child: Container(
                  height: 48,
                  decoration: BoxDecoration(
                    color: selected ? AppColors.primary : AppColors.tile,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  alignment: Alignment.center,
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text(
                        tierOptions[index],
                        style: GoogleFonts.dmSans(
                          fontSize: 13,
                          color: selected ? Colors.white : AppColors.textPrimary,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      Text(
                        tierDescs[index],
                        style: GoogleFonts.dmSans(
                          fontSize: 9,
                          color: selected
                              ? AppColors.textOnPrimary
                              : AppColors.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );
        }),
      ),
    );
  }

  Widget _buildModelSection() {
    return SettingsCard(
      title: '模型选择',
      subtitle: '自定义添加姿态识别模型',
      child: Column(
        children: [
          Container(
            height: 38,
            decoration: BoxDecoration(
              color: const Color(0xFF232436),
              borderRadius: BorderRadius.circular(10),
            ),
            alignment: Alignment.center,
            child: Text(
              '当前：ML Kit Pose',
              style: GoogleFonts.dmSans(
                fontSize: 12,
                color: AppColors.textPrimary,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          const SizedBox(height: 8),
          InkWell(
            onTap: () => onModelChanged(0),
            borderRadius: BorderRadius.circular(10),
            child: Container(
              height: 38,
              padding: const EdgeInsets.symmetric(horizontal: 12),
              decoration: BoxDecoration(
                color: AppColors.primary,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  const Icon(Icons.add, size: 14, color: Colors.white),
                  const SizedBox(width: 5),
                  Text(
                    '切换',
                    style: GoogleFonts.dmSans(
                      fontSize: 12,
                      color: Colors.white,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

}

class _AiSettingsSection extends StatefulWidget {
  const _AiSettingsSection({
    required this.session,
    required this.onSaved,
    required this.onPromptSettings,
  });

  final TrainingSession session;
  final void Function(String apiKey, String baseUrl, String model) onSaved;
  final VoidCallback onPromptSettings;

  @override
  State<_AiSettingsSection> createState() => _AiSettingsSectionState();
}

class _AiSettingsSectionState extends State<_AiSettingsSection> {
  late final TextEditingController _apiKeyController;
  late final TextEditingController _baseUrlController;
  late final TextEditingController _modelController;

  @override
  void initState() {
    super.initState();
    _apiKeyController = TextEditingController();
    _baseUrlController = TextEditingController(
      text: widget.session.aiApiBaseUrl,
    );
    _modelController = TextEditingController(text: widget.session.aiModel);
  }

  @override
  void dispose() {
    _apiKeyController.dispose();
    _baseUrlController.dispose();
    _modelController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SettingsCard(
      title: 'AI 助手',
      subtitle: '配置 AI API',
      headerAction: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          InkWell(
            onTap: () {
              // TODO: Test connection
            },
            borderRadius: BorderRadius.circular(10),
            child: Container(
              height: 30,
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(
                color: AppColors.tile,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(
                    Icons.wifi_rounded,
                    size: 14,
                    color: AppColors.primaryLight,
                  ),
                  const SizedBox(width: 4),
                  Text(
                    '测试连接',
                    style: GoogleFonts.dmSans(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      color: AppColors.primaryLight,
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(width: 8),
          InkWell(
            onTap: widget.onPromptSettings,
            borderRadius: BorderRadius.circular(10),
            child: Container(
              width: 30,
              height: 30,
              decoration: BoxDecoration(
                color: AppColors.tile,
                borderRadius: BorderRadius.circular(10),
              ),
              alignment: Alignment.center,
              child: const Icon(
                Icons.settings_rounded,
                size: 16,
                color: AppColors.textPrimary,
              ),
            ),
          ),
        ],
      ),
      child: Column(
        children: [
          // API Key input
          Container(
            height: 44,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            decoration: BoxDecoration(
              color: AppColors.tile,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    'sk-***************',
                    style: GoogleFonts.dmSans(
                      fontSize: 12,
                      fontWeight: FontWeight.w500,
                      color: AppColors.textSecondary,
                    ),
                  ),
                ),
                const Icon(
                  Icons.visibility_outlined,
                  size: 18,
                  color: AppColors.textSecondary,
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          // Model ID row
          Row(
            children: [
              Text(
                '模型 ID',
                style: GoogleFonts.dmSans(
                  fontSize: 12,
                  fontWeight: FontWeight.w500,
                  color: AppColors.textSecondary,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Container(
                  height: 36,
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  decoration: BoxDecoration(
                    color: AppColors.tile,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          'deepseek-chat',
                          style: GoogleFonts.dmSans(
                            fontSize: 11,
                            fontWeight: FontWeight.w500,
                            color: AppColors.textMuted,
                          ),
                        ),
                      ),
                      const Icon(
                        Icons.edit_outlined,
                        size: 14,
                        color: AppColors.textSecondary,
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          // Endpoint row
          Row(
            children: [
              Text(
                '端点',
                style: GoogleFonts.dmSans(
                  fontSize: 12,
                  fontWeight: FontWeight.w500,
                  color: AppColors.textSecondary,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Container(
                  height: 36,
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  decoration: BoxDecoration(
                    color: AppColors.tile,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  alignment: Alignment.centerLeft,
                  child: Text(
                    'https://api.deepseek.com',
                    style: GoogleFonts.dmSans(
                      fontSize: 11,
                      fontWeight: FontWeight.w500,
                      color: AppColors.textMuted,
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

  Widget _field({
    required TextEditingController controller,
    required String hint,
    bool obscure = false,
  }) {
    return TextField(
      controller: controller,
      obscureText: obscure,
      style: GoogleFonts.dmSans(
        fontSize: 12,
        color: AppColors.textPrimary,
      ),
      decoration: InputDecoration(
        isDense: true,
        hintText: hint,
        hintStyle: GoogleFonts.dmSans(
          fontSize: 12,
          color: AppColors.textMuted,
        ),
        filled: true,
        fillColor: AppColors.tile,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: BorderSide.none,
        ),
      ),
    );
  }
}
