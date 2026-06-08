import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../constants/app_colors.dart';
import '../models/gymnastics_analysis.dart';
import 'template_video_player.dart';

class TemplatePage extends StatelessWidget {
  const TemplatePage({
    super.key,
    required this.session,
    required this.onBack,
    required this.onImportTemplate,
    required this.onDeleteTemplate,
  });

  final TrainingSession session;
  final VoidCallback onBack;
  final VoidCallback onImportTemplate;
  final VoidCallback onDeleteTemplate;

  @override
  Widget build(BuildContext context) {
    final template = session.motionTemplate;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(width: 200, child: _buildTemplateList(context)),
        const SizedBox(width: 12),
        SizedBox(width: 230, child: _buildIntroPanel()),
        const SizedBox(width: 12),
        Expanded(
          child: TemplateVideoPlayer(
            template: template,
            showBackButton: true,
            showModeSwitch: true,
            onBack: onBack,
          ),
        ),
      ],
    );
  }

  Widget _buildTemplateList(BuildContext context) {
    final template = session.motionTemplate;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.card,
        borderRadius: BorderRadius.circular(18),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                '动作种类',
                style: GoogleFonts.fraunces(
                  fontSize: 16,
                  color: AppColors.textPrimary,
                ),
              ),
              InkWell(
                onTap: onImportTemplate,
                borderRadius: BorderRadius.circular(10),
                child: Container(
                  width: 30,
                  height: 30,
                  decoration: BoxDecoration(
                    color: AppColors.primary,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: const Icon(Icons.add, color: Colors.white, size: 18),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            '导入或选择训练模板',
            style: GoogleFonts.dmSans(
              fontSize: 11,
              color: AppColors.textSecondary,
            ),
          ),
          const SizedBox(height: 10),
          Expanded(
            child: template == null
                ? _buildEmptyTemplateState()
                : ListView(
                    children: [
                      InkWell(
                        onLongPress: () => _confirmDelete(context),
                        borderRadius: BorderRadius.circular(12),
                        child: Container(
                          height: 54,
                          padding: const EdgeInsets.symmetric(horizontal: 10),
                          decoration: BoxDecoration(
                            color: AppColors.primary,
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Row(
                            children: [
                              Expanded(
                                child: Column(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      template.title,
                                      overflow: TextOverflow.ellipsis,
                                      style: GoogleFonts.dmSans(
                                        fontSize: 13,
                                        color: Colors.white,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                    Text(
                                      '${template.featureSequence.length} 帧特征 · ${template.sourceName}',
                                      overflow: TextOverflow.ellipsis,
                                      style: GoogleFonts.dmSans(
                                        fontSize: 10,
                                        color: AppColors.textOnPrimary,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              Container(
                                width: 24,
                                height: 24,
                                decoration: BoxDecoration(
                                  color: Colors.white,
                                  borderRadius: BorderRadius.circular(8),
                                ),
                                child: const Icon(
                                  Icons.check,
                                  color: AppColors.primary,
                                  size: 16,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
          ),
        ],
      ),
    );
  }

  Widget _buildEmptyTemplateState() {
    return Center(
      child: Text(
        '暂无模板\n点击右上角 + 导入',
        textAlign: TextAlign.center,
        style: GoogleFonts.dmSans(
          fontSize: 12,
          height: 1.5,
          color: AppColors.textMuted,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }

  Widget _buildIntroPanel() {
    final template = session.motionTemplate;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.card,
        borderRadius: BorderRadius.circular(18),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            template?.title ?? '未加载模板',
            style: GoogleFonts.fraunces(
              fontSize: 18,
              color: AppColors.textPrimary,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            template?.description.isNotEmpty == true
                ? template!.description
                : '导入 .mb 后显示模板说明',
            maxLines: 4,
            overflow: TextOverflow.ellipsis,
            style: GoogleFonts.dmSans(
              fontSize: 11,
              color: AppColors.textSecondary,
            ),
          ),
          const SizedBox(height: 10),
          Text(
            '训练目标',
            style: _sectionTitleStyle(),
          ),
          const SizedBox(height: 4),
          Text(
            template == null ? '先导入训练模板。' : '按模板特征序列进行实时动作对比。',
            style: _bodyStyle(),
          ),
          const SizedBox(height: 10),
          Text('动作要点', style: _sectionTitleStyle()),
          const SizedBox(height: 6),
          ...List.generate(3, (index) {
            return Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Text(
                _ruleText(index),
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
                style: _bodyStyle(),
              ),
            );
          }),
        ],
      ),
    );
  }

  void _confirmDelete(BuildContext context) {
    showDialog(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          backgroundColor: AppColors.card,
          title: Text(
            '删除模板',
            style: GoogleFonts.dmSans(
              color: AppColors.textPrimary,
              fontWeight: FontWeight.w700,
            ),
          ),
          content: Text(
            '确认从当前训练中移除这个模板？不会删除本地 .mb 文件。',
            style: GoogleFonts.dmSans(color: AppColors.textSecondary),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: const Text('取消'),
            ),
            TextButton(
              onPressed: () {
                Navigator.of(dialogContext).pop();
                onDeleteTemplate();
              },
              child: const Text('删除'),
            ),
          ],
        );
      },
    );
  }

  TextStyle _sectionTitleStyle() {
    return GoogleFonts.dmSans(
      fontSize: 12,
      color: AppColors.primaryLight,
      fontWeight: FontWeight.w700,
    );
  }

  TextStyle _bodyStyle() {
    return GoogleFonts.dmSans(
      fontSize: 10,
      color: AppColors.textPrimary,
      height: 1.45,
    );
  }

  String _ruleText(int index) {
    final rules = session.motionTemplate?.knowledgeRules;
    if (rules == null || index >= rules.length) {
      const fallbacks = [
        '• 手脚同步打开与回收',
        '• 保持躯干直立和肩髋稳定',
        '• 落地轻缓，左右幅度一致',
      ];
      return fallbacks[index];
    }
    return '• ${rules[index].message}';
  }
}
