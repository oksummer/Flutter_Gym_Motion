import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../constants/app_colors.dart';
import '../models/gymnastics_analysis.dart';
import 'settings_card.dart';

/// 设置页面
class SettingsPage extends StatefulWidget {
  const SettingsPage({
    super.key,
    required this.session,
    required this.qualityIndex,
    required this.modelIndex,
    required this.tierIndex,
    required this.onQualityChanged,
    required this.onModelChanged,
    required this.onTierChanged,
    required this.onBack,
    required this.onAiConfigSaved,
    required this.onPromptSettings,
  });

  final TrainingSession session;
  final int qualityIndex;
  final int modelIndex;
  final int tierIndex;
  final ValueChanged<int> onQualityChanged;
  final ValueChanged<int> onModelChanged;
  final ValueChanged<int> onTierChanged;
  final VoidCallback onBack;
  final void Function(String apiKey, String baseUrl, String model)
  onAiConfigSaved;
  final VoidCallback onPromptSettings;

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  final GlobalKey<_AiAssistantCardState> _aiAssistantKey =
      GlobalKey<_AiAssistantCardState>();

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: AppColors.scaffold,
        borderRadius: const BorderRadius.horizontal(left: Radius.circular(20)),
        border: Border(
          left: BorderSide(color: AppColors.tile.withValues(alpha: 0.8)),
        ),
      ),
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  '训练设置',
                  style: GoogleFonts.fraunces(
                    fontSize: 18,
                    color: AppColors.textPrimary,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                InkWell(
                  onTap: widget.onBack,
                  borderRadius: BorderRadius.circular(12),
                  child: Container(
                    width: 32,
                    height: 32,
                    decoration: BoxDecoration(
                      color: AppColors.tile,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: const Icon(
                      Icons.close_rounded,
                      size: 18,
                      color: AppColors.textPrimary,
                    ),
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: Scrollbar(
              thumbVisibility: true,
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(16, 6, 16, 14),
                physics: const BouncingScrollPhysics(),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _buildQualityCard(),
                    const SizedBox(height: 12),
                    _buildTierCard(),
                    const SizedBox(height: 12),
                    _buildModelSelectionCard(),
                    const SizedBox(height: 12),
                    _AiAssistantCard(
                      key: _aiAssistantKey,
                      session: widget.session,
                      onSaved: widget.onAiConfigSaved,
                      onPromptSettings: widget.onPromptSettings,
                    ),
                    const SizedBox(height: 12),
                    _SaveSettingsButton(
                      onTap: () => _aiAssistantKey.currentState?.save(),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildQualityCard() {
    final options = ['高质量', '中等质量', '低质量'];
    final descriptions = ['细节复盘', '推荐默认', '长时训练'];

    return SettingsCard(
      title: '摄像头画质',
      subtitle: '选择摄像头分辨率与帧率',
      child: Row(
        children: List.generate(options.length, (index) {
          final selected = index == widget.qualityIndex;
          return Expanded(
            child: Padding(
              padding: EdgeInsets.only(
                right: index == options.length - 1 ? 0 : 8,
              ),
              child: InkWell(
                onTap: () => widget.onQualityChanged(index),
                borderRadius: BorderRadius.circular(10),
                child: Container(
                  height: 48,
                  decoration: BoxDecoration(
                    color: selected ? AppColors.primary : AppColors.tile,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  alignment: Alignment.center,
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text(
                        options[index],
                        style: GoogleFonts.dmSans(
                          fontSize: 13,
                          fontWeight: selected
                              ? FontWeight.w700
                              : FontWeight.w600,
                          color: selected
                              ? Colors.white
                              : AppColors.textPrimary,
                        ),
                      ),
                      Text(
                        descriptions[index],
                        style: GoogleFonts.dmSans(
                          fontSize: 9,
                          fontWeight: FontWeight.w500,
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

  Widget _buildModelSelectionCard() {
    return SettingsCard(
      title: '模型选择',
      subtitle: '自定义添加姿态识别模型',
      child: Column(
        children: [
          Row(
            children: [
              Expanded(
                child: Container(
                  height: 38,
                  decoration: BoxDecoration(
                    color: AppColors.primaryBg,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  alignment: Alignment.center,
                  child: Text(
                    '当前：ML Kit Pose',
                    style: GoogleFonts.dmSans(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: AppColors.textPrimary,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              InkWell(
                onTap: () =>
                    widget.onModelChanged(widget.modelIndex == 0 ? 1 : 0),
                borderRadius: BorderRadius.circular(10),
                child: Container(
                  height: 38,
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  decoration: BoxDecoration(
                    color: AppColors.primary,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Row(
                    children: [
                      const Icon(
                        Icons.add_rounded,
                        size: 14,
                        color: Colors.white,
                      ),
                      const SizedBox(width: 5),
                      Text(
                        '切换',
                        style: GoogleFonts.dmSans(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: Colors.white,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildTierCard() {
    final options = ['快速', '平衡', '精确'];
    final descriptions = ['响应优先', '推荐默认', '评分复盘'];

    return SettingsCard(
      title: '视觉模型档位',
      subtitle: '设置骨骼精度',
      child: Row(
        children: List.generate(options.length, (index) {
          final selected = index == widget.tierIndex;
          return Expanded(
            child: Padding(
              padding: EdgeInsets.only(
                right: index == options.length - 1 ? 0 : 8,
              ),
              child: InkWell(
                onTap: () => widget.onTierChanged(index),
                borderRadius: BorderRadius.circular(10),
                child: Container(
                  height: 48,
                  decoration: BoxDecoration(
                    color: selected ? AppColors.primary : AppColors.tile,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  alignment: Alignment.center,
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text(
                        options[index],
                        style: GoogleFonts.dmSans(
                          fontSize: 13,
                          fontWeight: selected
                              ? FontWeight.w700
                              : FontWeight.w600,
                          color: selected
                              ? Colors.white
                              : AppColors.textPrimary,
                        ),
                      ),
                      Text(
                        descriptions[index],
                        style: GoogleFonts.dmSans(
                          fontSize: 9,
                          fontWeight: FontWeight.w500,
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
}

class _AiAssistantCard extends StatefulWidget {
  const _AiAssistantCard({
    super.key,
    required this.session,
    required this.onSaved,
    required this.onPromptSettings,
  });

  final TrainingSession session;
  final void Function(String apiKey, String baseUrl, String model) onSaved;
  final VoidCallback onPromptSettings;

  @override
  State<_AiAssistantCard> createState() => _AiAssistantCardState();
}

class _AiAssistantCardState extends State<_AiAssistantCard> {
  late final TextEditingController _apiKeyController;
  late final TextEditingController _baseUrlController;
  late final TextEditingController _modelController;
  bool _obscureKey = true;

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
  void didUpdateWidget(covariant _AiAssistantCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.session.aiApiBaseUrl != widget.session.aiApiBaseUrl) {
      _baseUrlController.text = widget.session.aiApiBaseUrl;
    }
    if (oldWidget.session.aiModel != widget.session.aiModel) {
      _modelController.text = widget.session.aiModel;
    }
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
      subtitle: widget.session.aiApiConfigured ? 'API Key 已配置' : '配置 AI API',
      headerAction: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          InkWell(
            onTap: save,
            borderRadius: BorderRadius.circular(10),
            child: Container(
              height: 30,
              padding: const EdgeInsets.symmetric(horizontal: 10),
              decoration: BoxDecoration(
                color: AppColors.tile,
                borderRadius: BorderRadius.circular(10),
              ),
              alignment: Alignment.center,
              child: Text(
                '测试连接',
                style: GoogleFonts.dmSans(
                  fontSize: 10,
                  color: AppColors.textPrimary,
                  fontWeight: FontWeight.w700,
                ),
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
              child: const Icon(
                Icons.tune_rounded,
                size: 16,
                color: AppColors.textPrimary,
              ),
            ),
          ),
        ],
      ),
      child: Column(
        children: [
          _field(
            controller: _apiKeyController,
            hint: widget.session.aiApiConfigured
                ? '已配置，输入新 Key 可覆盖'
                : '输入 API Key',
            obscure: _obscureKey,
            suffix: IconButton(
              padding: EdgeInsets.zero,
              constraints: const BoxConstraints.tightFor(width: 28, height: 28),
              onPressed: () => setState(() => _obscureKey = !_obscureKey),
              icon: Icon(
                _obscureKey
                    ? Icons.visibility_outlined
                    : Icons.visibility_off_outlined,
                size: 14,
                color: AppColors.textMuted,
              ),
            ),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              _label('模型 ID'),
              const SizedBox(width: 12),
              Expanded(
                child: _field(
                  controller: _modelController,
                  hint: 'deepseek-chat',
                  suffix: const Icon(
                    Icons.edit_rounded,
                    size: 14,
                    color: AppColors.textMuted,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              _label('端点'),
              const SizedBox(width: 12),
              Expanded(
                child: _field(
                  controller: _baseUrlController,
                  hint: 'https://api.deepseek.com',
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
    Widget? suffix,
  }) {
    return SizedBox(
      height: 36,
      child: TextField(
        controller: controller,
        obscureText: obscure,
        style: GoogleFonts.dmSans(fontSize: 11, color: AppColors.textPrimary),
        decoration: InputDecoration(
          isDense: true,
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 10,
            vertical: 9,
          ),
          hintText: hint,
          hintStyle: GoogleFonts.dmSans(
            fontSize: 10,
            color: AppColors.textMuted,
          ),
          suffixIcon: suffix,
          filled: true,
          fillColor: AppColors.tile,
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(8),
            borderSide: BorderSide.none,
          ),
        ),
      ),
    );
  }

  Widget _label(String text) {
    return SizedBox(
      width: 52,
      child: Text(
        text,
        style: GoogleFonts.dmSans(
          fontSize: 12,
          color: AppColors.textSecondary,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }

  void save() {
    widget.onSaved(
      _apiKeyController.text,
      _baseUrlController.text,
      _modelController.text,
    );
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(const SnackBar(content: Text('AI API 配置已保存')));
  }
}

class _SaveSettingsButton extends StatelessWidget {
  const _SaveSettingsButton({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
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
            color: AppColors.scaffold,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
    );
  }
}
