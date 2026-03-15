import 'package:flutter/material.dart';

import '../constants/app_colors.dart';

class StatsSection extends StatelessWidget {
  const StatsSection({
    super.key,
    required this.postureScore,
    required this.stabilityScore,
    required this.symmetryScore,
    required this.fps,
  });

  final int postureScore;
  final int stabilityScore;
  final int symmetryScore;
  final int fps;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.darkCardBackground,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.darkSecondary, width: 1),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            '实时训练指标',
            style: TextStyle(
              color: AppColors.textPrimary,
              fontSize: 15,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 14),
          GridView.count(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            crossAxisCount: 2,
            mainAxisSpacing: 12,
            crossAxisSpacing: 12,
            childAspectRatio: 1.55,
            children: [
              _buildStatCard(
                label: '姿态评分',
                value: '$postureScore',
                gradient: AppColors.greenGradient,
                valueColor: AppColors.darkBackground,
              ),
              _buildStatCard(
                label: '稳定性',
                value: '$stabilityScore%',
                background: AppColors.accentPurple.withValues(alpha: 0.16),
                borderColor: AppColors.accentPurple,
                valueColor: AppColors.accentPurple,
              ),
              _buildStatCard(
                label: '对称性',
                value: '$symmetryScore%',
                background: AppColors.primaryCyan.withValues(alpha: 0.14),
                borderColor: AppColors.primaryCyan,
                valueColor: AppColors.primaryCyan,
              ),
              _buildStatCard(
                label: '推理速率',
                value: '$fps FPS',
                background: AppColors.warningOrange.withValues(alpha: 0.16),
                borderColor: AppColors.warningOrange,
                valueColor: AppColors.warningOrange,
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildStatCard({
    required String label,
    required String value,
    LinearGradient? gradient,
    Color? background,
    Color? borderColor,
    required Color valueColor,
  }) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        gradient: gradient,
        color: background,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: borderColor ?? Colors.transparent),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            label,
            style: TextStyle(
              color: gradient != null
                  ? AppColors.darkBackground.withValues(alpha: 0.75)
                  : AppColors.textSecondary,
              fontSize: 12,
              fontWeight: FontWeight.w600,
            ),
          ),
          Text(
            value,
            style: TextStyle(
              color: valueColor,
              fontSize: 24,
              fontWeight: FontWeight.w800,
            ),
          ),
        ],
      ),
    );
  }
}
