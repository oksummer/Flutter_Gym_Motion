import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../constants/app_colors.dart';

/// 分数行 - 显示动作标准度和设置按钮
class ScoreRow extends StatelessWidget {
  const ScoreRow({
    super.key,
    required this.score,
    required this.onTapSettings,
  });

  final double score;
  final VoidCallback onTapSettings;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        SizedBox(
          width: 331,
          height: 39,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10),
            decoration: BoxDecoration(
              color: AppColors.tile,
              borderRadius: BorderRadius.circular(14),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  '动作标准度',
                  style: GoogleFonts.dmSans(
                    fontSize: 11,
                    color: AppColors.textSecondary,
                  ),
                ),
                Text(
                  score.toInt().toString(),
                  style: GoogleFonts.dmSans(
                    fontSize: 18,
                    color: AppColors.success,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(width: 6),
        InkWell(
          onTap: onTapSettings,
          borderRadius: BorderRadius.circular(13),
          child: Container(
            width: 35,
            height: 39,
            decoration: BoxDecoration(
              color: AppColors.tile,
              borderRadius: BorderRadius.circular(13),
            ),
            child: Center(
              child: Container(
                width: 23,
                height: 23,
                decoration: BoxDecoration(
                  color: AppColors.tileAccent,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: const [
                    _SliderBar(color: AppColors.primaryLight),
                    SizedBox(height: 2),
                    _SliderBar(color: Colors.white),
                    SizedBox(height: 2),
                    _SliderBar(color: AppColors.primaryLight),
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _SliderBar extends StatelessWidget {
  const _SliderBar({required this.color});

  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 15,
      height: 3,
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(2),
      ),
    );
  }
}
