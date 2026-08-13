import 'package:camera/camera.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../constants/app_colors.dart';
import '../models/gymnastics_analysis.dart';
import '../services/pose_quality.dart';
import 'pose_overlay_painter.dart';

/// 预览卡片 - 显示摄像头画面和骨骼
class PreviewCard extends StatelessWidget {
  const PreviewCard({
    super.key,
    required this.poseResult,
    required this.isCapturing,
    required this.isInitializing,
    this.cameraController,
  });

  final PoseDetectionResult poseResult;
  final bool isCapturing;
  final bool isInitializing;
  final CameraController? cameraController;

  @override
  Widget build(BuildContext context) {
    final poseQuality = evaluatePoseQuality(poseResult.landmarks);
    final kpCount = isCapturing ? poseQuality.visibleKeypointCount : 0;
    final isPoseReliable = !isCapturing || poseQuality.isReliable;
    final latencyLabel = poseResult.latencyMs > 0
        ? '延迟 ${poseResult.latencyMs}ms'
        : '延迟 --';
    final fpsLabel = poseResult.fps > 0 ? '${poseResult.fps} FPS' : '-- FPS';

    return Container(
      padding: const EdgeInsets.all(6),
      decoration: BoxDecoration(
        color: AppColors.card,
        borderRadius: BorderRadius.circular(20),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(16),
        child: SizedBox(
          height: 314,
          child: Column(
            children: [
              Container(
                height: 38,
                padding: const EdgeInsets.symmetric(horizontal: 12),
                decoration: const BoxDecoration(color: AppColors.cardOverlay),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      '关键点 $kpCount/33${isPoseReliable ? '' : ' · 姿态遮挡'}  ·  $latencyLabel',
                      style: GoogleFonts.dmSans(
                        fontSize: 11,
                        color: isPoseReliable
                            ? AppColors.success
                            : AppColors.error,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    Text(
                      fpsLabel,
                      style: GoogleFonts.dmSans(
                        fontSize: 11,
                        color: AppColors.textPrimary,
                      ),
                    ),
                  ],
                ),
              ),
              Container(height: 10, color: const Color(0x44101522)),
              Expanded(child: _buildCameraPreview()),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildCameraPreview() {
    final controller = cameraController;
    final isReady =
        !isInitializing &&
        controller != null &&
        controller.value.isInitialized &&
        isCapturing;

    if (!isReady) {
      return Container(
        color: AppColors.cardDark,
        alignment: Alignment.center,
        child: Text(
          isInitializing ? '正在初始化摄像头...' : '摄像头画面 & 动补骨骼',
          style: GoogleFonts.dmSans(
            fontSize: 12,
            color: AppColors.textMuted,
            fontWeight: FontWeight.w600,
          ),
        ),
      );
    }

    final previewSize = controller.value.previewSize;
    final imageSize = poseResult.imageSize;
    if (previewSize == null || imageSize == Size.zero) {
      return Container(
        color: AppColors.cardDark,
        alignment: Alignment.center,
        child: Text(
          '摄像头画面 & 动补骨骼',
          style: GoogleFonts.dmSans(
            fontSize: 12,
            color: AppColors.textMuted,
            fontWeight: FontWeight.w600,
          ),
        ),
      );
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        final maxW = constraints.maxWidth;
        final maxH = constraints.maxHeight;
        final aspect = previewSize.width / previewSize.height;
        double displayW = maxW;
        double displayH = maxW / aspect;
        if (displayH > maxH) {
          displayH = maxH;
          displayW = maxH * aspect;
        }

        return Center(
          child: SizedBox(
            width: displayW,
            height: displayH,
            child: Stack(
              fit: StackFit.expand,
              children: [
                CameraPreview(controller),
                CustomPaint(
                  painter: PoseOverlayPainter(
                    landmarks: poseResult.landmarks,
                    imageSize: imageSize,
                    mirrorHorizontally:
                        controller.description.lensDirection ==
                        CameraLensDirection.front,
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
