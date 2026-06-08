import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../constants/app_colors.dart';
import '../models/gymnastics_analysis.dart';
import 'settings_card.dart';

/// 右侧滑出的设置面板
class SettingsPanel extends StatefulWidget {
  const SettingsPanel({
    super.key,
    required this.session,
    required this.onQualityChanged,
    required this.onModelChanged,
    required this.onTierChanged,
    required this.onClose,
  });

  final TrainingSession session;
  final ValueChanged<int> onQualityChanged;
  final ValueChanged<int> onModelChanged;
  final ValueChanged<int> onTierChanged;
  final VoidCallback onClose;

  @override
  State<SettingsPanel> createState() => _SettingsPanelState();
}

class _SettingsPanelState extends State<SettingsPanel>
    with SingleTickerProviderStateMixin {
  late AnimationController _controller;
  late Animation<double> _offsetAnimation;
  late Animation<double> _fadeAnimation;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      duration: const Duration(milliseconds: 250),
      vsync: this,
    );

    _offsetAnimation = Tween<double>(
      begin: 1.0,
      end: 0.0,
    ).animate(CurvedAnimation(
      parent: _controller,
      curve: Curves.easeOutCubic,
    ));

    _fadeAnimation = Tween<double>(
      begin: 0.0,
      end: 1.0,
    ).animate(CurvedAnimation(
      parent: _controller,
      curve: Curves.easeOut,
    ));

    _controller.forward();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _close() async {
    await _controller.reverse();
    widget.onClose();
  }

  @override
  Widget build(BuildContext context) {
    const panelWidth = 380.0;

    return AnimatedBuilder(
      animation: _controller,
      builder: (context, child) {
        return Stack(
          children: [
            // 背景遮罩
            GestureDetector(
              onTap: _close,
              child: Container(
                color: Colors.black.withValues(alpha: 0.4 * _fadeAnimation.value),
              ),
            ),
            // 面板 - 使用 Transform.translate 替代 SlideTransition
            Positioned(
              top: 0,
              right: 0,
              bottom: 0,
              width: panelWidth,
              child: Transform.translate(
                offset: Offset(panelWidth * _offsetAnimation.value, 0),
                child: _buildPanelContent(),
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _buildPanelContent() {
    return Container(
      color: AppColors.scaffold,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _buildHeader(),
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Column(
                children: [
                  const SizedBox(height: 12),
                  _buildQualitySection(),
                  const SizedBox(height: 12),
                  _buildTierSection(),
                  const SizedBox(height: 12),
                  _buildModelSection(),
                  const SizedBox(height: 12),
                  _buildAiSection(),
                  const SizedBox(height: 24),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildHeader() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      decoration: BoxDecoration(
        color: AppColors.card,
        borderRadius: const BorderRadius.vertical(
          bottom: Radius.circular(16),
        ),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '设置',
                style: GoogleFonts.fraunces(
                  fontSize: 22,
                  color: AppColors.textPrimary,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                '统一管理采集质量、模型挡位与识别性能偏好',
                style: GoogleFonts.dmSans(
                  fontSize: 11,
                  color: AppColors.textSecondary,
                ),
              ),
            ],
          ),
          InkWell(
            onTap: _close,
            borderRadius: BorderRadius.circular(12),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
              decoration: BoxDecoration(
                color: AppColors.tile,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Text(
                '返回',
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
          final selected = index == widget.session.qualityIndex;
          return Expanded(
            child: Padding(
              padding: EdgeInsets.only(
                left: index == 0 ? 0 : 6,
                right: index == qualityOptions.length - 1 ? 0 : 6,
              ),
              child: InkWell(
                onTap: () => widget.onQualityChanged(index),
                borderRadius: BorderRadius.circular(12),
                child: Container(
                  height: 44,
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
          final selected = index == widget.session.tierIndex;
          return Expanded(
            child: Padding(
              padding: EdgeInsets.only(
                left: index == 0 ? 0 : 6,
                right: index == tierOptions.length - 1 ? 0 : 6,
              ),
              child: InkWell(
                onTap: () => widget.onTierChanged(index),
                borderRadius: BorderRadius.circular(12),
                child: Container(
                  height: 44,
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
      subtitle: '选择姿态识别模型',
      child: Column(
        children: [
          InkWell(
            onTap: () => widget.onModelChanged(0),
            borderRadius: BorderRadius.circular(12),
            child: Container(
              height: 48,
              padding: const EdgeInsets.symmetric(horizontal: 12),
              decoration: BoxDecoration(
                color: widget.session.modelIndex == 0
                    ? AppColors.primary
                    : AppColors.tile,
                borderRadius: BorderRadius.circular(12),
              ),
              alignment: Alignment.center,
              child: Text(
                'ML Kit Pose',
                style: GoogleFonts.dmSans(
                  fontSize: 14,
                  color: widget.session.modelIndex == 0
                      ? Colors.white
                      : AppColors.textPrimary,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ),
          const SizedBox(height: 8),
          Container(
            height: 48,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            decoration: BoxDecoration(
              color: AppColors.tile,
              borderRadius: BorderRadius.circular(12),
            ),
            alignment: Alignment.center,
            child: Text(
              '模型列表',
              style: GoogleFonts.dmSans(
                fontSize: 14,
                color: AppColors.textSecondary,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildAiSection() {
    return SettingsCard(
      title: 'AI 助手',
      subtitle: '配置 DeepSeek API',
      child: Column(
        children: [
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
                      color: AppColors.textSecondary,
                    ),
                  ),
                ),
                Icon(
                  Icons.visibility_off,
                  color: AppColors.textSecondary,
                  size: 18,
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Text(
                '模型',
                style: GoogleFonts.dmSans(
                  fontSize: 12,
                  color: AppColors.textSecondary,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Container(
                  height: 36,
                  decoration: BoxDecoration(
                    color: AppColors.primary,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  alignment: Alignment.center,
                  child: Text(
                    'v4-flash',
                    style: GoogleFonts.dmSans(
                      fontSize: 12,
                      color: Colors.white,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Container(
                  height: 36,
                  decoration: BoxDecoration(
                    color: AppColors.tile,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  alignment: Alignment.center,
                  child: Text(
                    'v4-pro',
                    style: GoogleFonts.dmSans(
                      fontSize: 12,
                      color: AppColors.textSecondary,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Text(
                '端点',
                style: GoogleFonts.dmSans(
                  fontSize: 12,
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
}
