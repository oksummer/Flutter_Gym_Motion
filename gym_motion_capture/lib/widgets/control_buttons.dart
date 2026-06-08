import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../constants/app_colors.dart';

/// 控制按钮 - 开始采集/停止采集/动作记录
class ControlButtons extends StatelessWidget {
  const ControlButtons({
    super.key,
    required this.isCapturing,
    required this.onStart,
    required this.onStop,
    required this.onRecord,
  });

  final bool isCapturing;
  final VoidCallback onStart;
  final VoidCallback onStop;
  final VoidCallback onRecord;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: GestureDetector(
            onTap: isCapturing ? null : onStart,
            child: Opacity(
              opacity: isCapturing ? 0.5 : 1,
              child: Container(
                height: 44,
                decoration: BoxDecoration(
                  color: AppColors.success,
                  borderRadius: BorderRadius.circular(10),
                ),
                alignment: Alignment.center,
                child: Text(
                  '开始采集',
                  style: GoogleFonts.dmSans(
                    fontSize: 13,
                    color: AppColors.scaffold,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: GestureDetector(
            onTap: isCapturing ? onStop : null,
            child: Opacity(
              opacity: isCapturing ? 1 : 0.5,
              child: Container(
                height: 44,
                decoration: BoxDecoration(
                  color: AppColors.error,
                  borderRadius: BorderRadius.circular(10),
                ),
                alignment: Alignment.center,
                child: Text(
                  '停止采集',
                  style: GoogleFonts.dmSans(
                    fontSize: 13,
                    color: Colors.white,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: GestureDetector(
            onTap: onRecord,
            child: Container(
              height: 44,
              decoration: BoxDecoration(
                color: AppColors.primary,
                borderRadius: BorderRadius.circular(10),
              ),
              alignment: Alignment.center,
              child: Text(
                '动作记录',
                style: GoogleFonts.dmSans(
                  fontSize: 13,
                  color: Colors.white,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}
