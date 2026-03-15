import 'package:flutter/material.dart';

import '../constants/app_colors.dart';

class ActionButtonsSection extends StatelessWidget {
  final bool isSessionActive;
  final bool isCameraReady;
  final VoidCallback onPrimaryAction;
  final VoidCallback onPause;
  final VoidCallback? onOpenCamera;

  const ActionButtonsSection({
    super.key,
    required this.isSessionActive,
    required this.isCameraReady,
    required this.onPrimaryAction,
    required this.onPause,
    this.onOpenCamera,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Row(
          children: [
            Expanded(
              child: GestureDetector(
                onTap: onPrimaryAction,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 14,
                  ),
                  decoration: BoxDecoration(
                    gradient: AppColors.greenGradient,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(
                        isSessionActive
                            ? Icons.center_focus_strong
                            : isCameraReady
                            ? Icons.play_circle_fill
                            : Icons.videocam,
                        color: AppColors.darkBackground,
                        size: 18,
                      ),
                      const SizedBox(width: 8),
                      Text(
                        isSessionActive
                            ? '继续识别'
                            : isCameraReady
                            ? '恢复识别'
                            : '启动识别',
                        style: TextStyle(
                          color: AppColors.darkBackground,
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: GestureDetector(
                onTap: isSessionActive ? onPause : null,
                child: Opacity(
                  opacity: isSessionActive ? 1.0 : 0.5,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 14,
                    ),
                    decoration: BoxDecoration(
                      gradient: AppColors.redGradient,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(
                          Icons.pause_circle_filled,
                          color: AppColors.textPrimary,
                          size: 18,
                        ),
                        const SizedBox(width: 8),
                        const Text(
                          '暂停',
                          style: TextStyle(
                            color: AppColors.textPrimary,
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),

        const SizedBox(height: 12),

        if (onOpenCamera != null)
          GestureDetector(
            onTap: onOpenCamera,
            child: Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
              decoration: BoxDecoration(
                color: AppColors.primaryCyan,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  const Icon(Icons.videocam, color: Colors.black, size: 18),
                  const SizedBox(width: 8),
                  Text(
                    isCameraReady ? '重新进入相机页' : '打开摄像头预览',
                    style: TextStyle(
                      color: Colors.black87,
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}
