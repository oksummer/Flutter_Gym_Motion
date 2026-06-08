import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:video_player/video_player.dart';

import '../constants/app_colors.dart';
import '../models/motion_template.dart';

class TemplateVideoPlayer extends StatefulWidget {
  const TemplateVideoPlayer({
    super.key,
    required this.template,
    this.compact = false,
    this.overlayHeight = 34,
    this.showBackButton = false,
    this.showModeSwitch = true,
    this.onBack,
  });

  final MotionTemplate? template;
  final bool compact;
  final double overlayHeight;
  final bool showBackButton;
  final bool showModeSwitch;
  final VoidCallback? onBack;

  @override
  State<TemplateVideoPlayer> createState() => _TemplateVideoPlayerState();
}

class _TemplateVideoPlayerState extends State<TemplateVideoPlayer> {
  VideoPlayerController? _controller;
  Timer? _sequenceTimer;
  String? _activeSourceName;
  bool _isPreparing = false;
  bool _showSequence = false;
  bool _sequencePaused = false;
  int _sequenceFrameIndex = 0;
  double _viewYaw = -0.25;

  @override
  void initState() {
    super.initState();
    _prepareVideo();
  }

  @override
  void didUpdateWidget(covariant TemplateVideoPlayer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.template?.sourceName != widget.template?.sourceName ||
        oldWidget.compact != widget.compact) {
      _sequenceTimer?.cancel();
      _sequenceFrameIndex = 0;
      _sequencePaused = false;
      _showSequence = false;
      _prepareVideo();
    }
  }

  @override
  void dispose() {
    _sequenceTimer?.cancel();
    _controller?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (widget.compact) {
      return _buildVideoSurface(borderRadius: 14);
    }

    return Container(
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(
        color: AppColors.card,
        borderRadius: BorderRadius.circular(18),
      ),
      child: Column(
        children: [
          SizedBox(
            height: 28,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  _showSequence ? '模板动作序列' : '模板动作视频',
                  style: GoogleFonts.fraunces(
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                    color: AppColors.textPrimary,
                  ),
                ),
                if (widget.showBackButton)
                  InkWell(
                    onTap: widget.onBack,
                    borderRadius: BorderRadius.circular(10),
                    child: Container(
                      height: 28,
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                      decoration: BoxDecoration(
                        color: AppColors.primary,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      alignment: Alignment.center,
                      child: Text(
                        '返回捕捉',
                        style: GoogleFonts.dmSans(
                          fontSize: 11,
                          color: AppColors.textPrimary,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  )
                else
                  Text(
                    widget.template == null
                        ? '-- FPS'
                        : '${widget.template!.recommendedSamplingFps} FPS',
                    style: GoogleFonts.dmSans(
                      fontSize: 11,
                      color: AppColors.textSecondary,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 5),
          Expanded(
            child: Center(
              child: AspectRatio(
                aspectRatio: 4 / 3,
                child: _showSequence
                    ? _buildSequenceSurface(borderRadius: 16)
                    : _buildVideoSurface(borderRadius: 16),
              ),
            ),
          ),
          if (widget.showModeSwitch) ...[
            const SizedBox(height: 5),
            _buildModeSwitch(),
          ],
        ],
      ),
    );
  }

  Widget _buildVideoSurface({required double borderRadius}) {
    final template = widget.template;
    final controller = _controller;
    final ready = controller != null && controller.value.isInitialized;

    return ClipRRect(
      borderRadius: BorderRadius.circular(borderRadius),
      child: InkWell(
        onTap: ready ? _togglePlayback : null,
        child: Container(
          color: AppColors.cardDark,
          child: Stack(
            fit: StackFit.expand,
            children: [
              if (ready)
                FittedBox(
                  fit: BoxFit.cover,
                  child: SizedBox(
                    width: controller.value.size.width,
                    height: controller.value.size.height,
                    child: VideoPlayer(controller),
                  ),
                )
              else
                _buildPlaceholder(template),
              Positioned(
                top: 0,
                left: 0,
                right: 0,
                child: Container(
                  height: widget.overlayHeight,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 6,
                  ),
                  color: AppColors.cardOverlay,
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Flexible(
                        child: Text(
                          _videoTitle(template),
                          overflow: TextOverflow.ellipsis,
                          style: GoogleFonts.dmSans(
                            fontSize: 11,
                            color: AppColors.success,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      Text(
                        _durationText(controller),
                        style: GoogleFonts.dmSans(
                          fontSize: widget.compact ? 10 : 11,
                          color: AppColors.textPrimary,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              if (ready && !controller.value.isPlaying)
                Center(
                  child: _PlayButton(
                    isPreparing: false,
                    size: widget.compact ? 34 : 54,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildModeSwitch() {
    return Row(
      children: [
        Expanded(
          child: InkWell(
            onTap: () => _setSequenceMode(false),
            borderRadius: BorderRadius.circular(10),
            child: Container(
              height: 32,
              decoration: BoxDecoration(
                color: _showSequence ? AppColors.tile : AppColors.primary,
                borderRadius: BorderRadius.circular(10),
              ),
              alignment: Alignment.center,
              child: Text(
                '动作视频',
                style: GoogleFonts.dmSans(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: _showSequence ? AppColors.textPrimary : Colors.white,
                ),
              ),
            ),
          ),
        ),
        const SizedBox(width: 6),
        Expanded(
          child: InkWell(
            onTap: () => _setSequenceMode(true),
            borderRadius: BorderRadius.circular(10),
            child: Container(
              height: 32,
              decoration: BoxDecoration(
                color: _showSequence ? AppColors.primary : AppColors.tile,
                borderRadius: BorderRadius.circular(10),
              ),
              alignment: Alignment.center,
              child: Text(
                '动作序列',
                style: GoogleFonts.dmSans(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: _showSequence ? Colors.white : AppColors.textPrimary,
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildSequenceSurface({required double borderRadius}) {
    final frames = widget.template?.poseSequence ?? const <MotionPoseFrame>[];
    final frame = frames.isEmpty
        ? null
        : frames[_sequenceFrameIndex.clamp(0, frames.length - 1).toInt()];

    return ClipRRect(
      borderRadius: BorderRadius.circular(borderRadius),
      child: GestureDetector(
        onTap: _toggleSequencePlayback,
        onHorizontalDragUpdate: (details) {
          setState(() {
            _viewYaw = (_viewYaw + details.delta.dx * 0.012)
                .clamp(-math.pi, math.pi)
                .toDouble();
          });
        },
        child: Container(
          color: AppColors.cardDark,
          child: Stack(
            fit: StackFit.expand,
            children: [
              if (frame == null)
                Center(
                  child: Text(
                    '模板中没有可播放的关键点序列',
                    textAlign: TextAlign.center,
                    style: GoogleFonts.dmSans(
                      fontSize: 11,
                      color: AppColors.textMuted,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                )
              else
                CustomPaint(
                  painter: _PoseSequencePainter(
                    frame: frame,
                    yaw: _viewYaw,
                  ),
                ),
              Positioned(
                top: 0,
                left: 0,
                right: 0,
                child: Container(
                  height: widget.overlayHeight,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 6,
                  ),
                  color: AppColors.cardOverlay,
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Flexible(
                        child: Text(
                          '${widget.template?.title ?? '模板'}动作序列',
                          overflow: TextOverflow.ellipsis,
                          style: GoogleFonts.dmSans(
                            fontSize: 11,
                            color: AppColors.success,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      Text(
                        frames.isEmpty
                            ? '--/--'
                            : '${_sequenceFrameIndex + 1}/${frames.length}',
                        style: GoogleFonts.dmSans(
                          fontSize: 11,
                          color: AppColors.textPrimary,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              Positioned(
                left: 12,
                right: 12,
                bottom: 12,
                child: Text(
                  '左右拖动控制视角',
                  textAlign: TextAlign.center,
                  style: GoogleFonts.dmSans(
                    fontSize: 10,
                    color: AppColors.textSecondary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildPlaceholder(MotionTemplate? template) {
    final text = _isPreparing
        ? '正在准备视频...'
        : template == null
            ? '导入模板后显示动作视频预览'
            : template.videoBytes == null
                ? '模板包内没有 video.mp4'
                : '点击后播放模板视频';
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        _PlayButton(
          isPreparing: _isPreparing,
          size: widget.compact ? 34 : 54,
        ),
        const SizedBox(height: 10),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: Text(
            text,
            textAlign: TextAlign.center,
            style: GoogleFonts.dmSans(
              fontSize: 11,
              color: AppColors.textMuted,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ],
    );
  }

  Future<void> _prepareVideo() async {
    final template = widget.template;
    final videoBytes = template?.videoBytes;
    await _controller?.dispose();
    _controller = null;
    _activeSourceName = template?.sourceName;

    if (videoBytes == null || template == null) {
      if (mounted) setState(() {});
      return;
    }

    setState(() => _isPreparing = true);
    try {
      final safeName = template.sourceName.replaceAll(
        RegExp(r'[^a-zA-Z0-9]'),
        '_',
      );
      final file = File('${Directory.systemTemp.path}/gym_motion_$safeName.mp4');
      await file.writeAsBytes(videoBytes, flush: true);
      if (!mounted || _activeSourceName != template.sourceName) return;
      final controller = VideoPlayerController.file(file);
      await controller.initialize();
      await controller.setLooping(true);
      if (!mounted || _activeSourceName != template.sourceName) {
        await controller.dispose();
        return;
      }
      setState(() {
        _controller = controller;
        _isPreparing = false;
      });
    } catch (_) {
      if (mounted) setState(() => _isPreparing = false);
    }
  }

  void _togglePlayback() {
    final controller = _controller;
    if (controller == null || !controller.value.isInitialized) return;
    setState(() {
      if (controller.value.isPlaying) {
        controller.pause();
      } else {
        controller.play();
      }
    });
  }

  void _setSequenceMode(bool enabled) {
    if (_showSequence == enabled) return;
    setState(() {
      _showSequence = enabled;
      if (enabled) _sequencePaused = false;
    });
    if (enabled) {
      _controller?.pause();
      _startSequencePlayback();
    } else {
      _sequenceTimer?.cancel();
    }
  }

  void _startSequencePlayback() {
    _sequenceTimer?.cancel();
    final fps = widget.template?.recommendedSamplingFps ?? 15;
    final intervalMs = (1000 / fps.clamp(1, 30)).round();
    _sequenceTimer = Timer.periodic(Duration(milliseconds: intervalMs), (_) {
      final frames = widget.template?.poseSequence ?? const <MotionPoseFrame>[];
      if (!mounted || !_showSequence || _sequencePaused || frames.isEmpty) {
        return;
      }
      setState(() {
        _sequenceFrameIndex = (_sequenceFrameIndex + 1) % frames.length;
      });
    });
  }

  void _toggleSequencePlayback() {
    if (!_showSequence) return;
    setState(() => _sequencePaused = !_sequencePaused);
  }

  String _videoTitle(MotionTemplate? template) {
    if (template == null) return widget.compact ? '模板视频' : '未加载模板';
    return widget.compact ? '模板视频' : template.title;
  }

  String _durationText(VideoPlayerController? controller) {
    if (controller == null || !controller.value.isInitialized) return '--:--';
    final duration = controller.value.duration;
    final minutes = duration.inMinutes.remainder(60).toString().padLeft(2, '0');
    final seconds = duration.inSeconds.remainder(60).toString().padLeft(2, '0');
    return '$minutes:$seconds';
  }
}

class _PoseSequencePainter extends CustomPainter {
  const _PoseSequencePainter({
    required this.frame,
    required this.yaw,
  });

  final MotionPoseFrame frame;
  final double yaw;

  static const List<(int, int)> _edges = [
    (11, 12),
    (11, 13),
    (13, 15),
    (12, 14),
    (14, 16),
    (11, 23),
    (12, 24),
    (23, 24),
    (23, 25),
    (25, 27),
    (24, 26),
    (26, 28),
    (27, 31),
    (28, 32),
    (0, 11),
    (0, 12),
  ];

  @override
  void paint(Canvas canvas, Size size) {
    final projected = _projectPoints(size);
    if (projected.isEmpty) return;

    _drawStage(canvas, size);

    final glowPaint = Paint()
      ..color = AppColors.skeleton.withValues(alpha: 0.18)
      ..strokeWidth = math.max(5.5, size.shortestSide / 42)
      ..strokeCap = StrokeCap.round;
    final edgePaint = Paint()
      ..strokeWidth = math.max(3.0, size.shortestSide / 72)
      ..strokeCap = StrokeCap.round;
    for (final (start, end) in _edges) {
      final a = projected[start];
      final b = projected[end];
      if (a == null || b == null) continue;
      canvas.drawLine(a.offset, b.offset, glowPaint);
      edgePaint.color = _limbColor(start, end).withValues(
        alpha: _depthAlpha((a.depth + b.depth) / 2),
      );
      canvas.drawLine(a.offset, b.offset, edgePaint);
    }

    final sorted = projected.entries.toList()
      ..sort((a, b) => a.value.depth.compareTo(b.value.depth));
    for (final entry in sorted) {
      final point = frame.points[entry.key];
      if (point == null || point.visibility < 0.12) continue;
      final radius = _jointRadius(entry.key, size);
      final paint = Paint()
        ..color = _jointColor(entry.key).withValues(
          alpha: _jointAlpha(
            entry.key,
            point.visibility,
            entry.value.depth,
          ),
        );
      canvas.drawCircle(entry.value.offset, radius, paint);
      canvas.drawCircle(
        entry.value.offset,
        radius * 0.44,
        Paint()..color = Colors.white.withValues(alpha: 0.18),
      );
    }
  }

  Map<int, ({Offset offset, double depth})> _projectPoints(Size size) {
    final bodyPoints = frame.points.entries
        .where((entry) => entry.key <= 32 && entry.value.visibility >= 0.08)
        .toList(growable: false);
    if (bodyPoints.isEmpty) return const {};

    final center = _bodyCenter();
    final rotated = <int, ({double x, double y, double z})>{};
    final cosYaw = math.cos(yaw);
    final sinYaw = math.sin(yaw);
    for (final entry in bodyPoints) {
      final p = entry.value;
      final x = p.x - center.x;
      final y = p.y - center.y;
      final z = p.z - center.z;
      rotated[entry.key] = (
        x: x * cosYaw - z * sinYaw,
        y: y,
        z: x * sinYaw + z * cosYaw,
      );
    }

    final xs = rotated.values.map((p) => p.x);
    final ys = rotated.values.map((p) => p.y);
    final minX = xs.reduce((a, b) => a < b ? a : b);
    final maxX = xs.reduce((a, b) => a > b ? a : b);
    final minY = ys.reduce((a, b) => a < b ? a : b);
    final maxY = ys.reduce((a, b) => a > b ? a : b);
    final rawWidth = math.max(0.001, maxX - minX);
    final rawHeight = math.max(0.001, maxY - minY);
    final scale = math.min(
      size.width * 0.62 / rawWidth,
      size.height * 0.64 / rawHeight,
    );
    final centerX = (minX + maxX) / 2;
    final centerY = (minY + maxY) / 2;
    final origin = Offset(size.width / 2, size.height * 0.58);
    final result = <int, ({Offset offset, double depth})>{};
    for (final entry in rotated.entries) {
      final point = entry.value;
      final perspective = 1 / (1 + point.z * 0.08);
      result[entry.key] = (
        offset: Offset(
          origin.dx + (point.x - centerX) * scale * perspective,
          origin.dy + (point.y - centerY) * scale * perspective,
        ),
        depth: point.z,
      );
    }
    return result;
  }

  void _drawStage(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height * 0.78);
    final rect = Rect.fromCenter(
      center: center,
      width: size.width * 0.58,
      height: size.height * 0.16,
    );
    canvas.drawOval(
      rect,
      Paint()
        ..color = AppColors.primary.withValues(alpha: 0.045)
        ..style = PaintingStyle.fill,
    );
    canvas.drawOval(
      rect,
      Paint()
        ..color = AppColors.textMuted.withValues(alpha: 0.14)
        ..strokeWidth = 1
        ..style = PaintingStyle.stroke,
    );
    final axisPaint = Paint()
      ..color = AppColors.textMuted.withValues(alpha: 0.11)
      ..strokeWidth = 1;
    canvas.drawLine(
      Offset(center.dx - rect.width * 0.42, center.dy),
      Offset(center.dx + rect.width * 0.42, center.dy),
      axisPaint,
    );
  }

  ({double x, double y, double z}) _bodyCenter() {
    final hips = [frame.points[23], frame.points[24]].whereType<MotionPosePoint>();
    final shoulders =
        [frame.points[11], frame.points[12]].whereType<MotionPosePoint>();
    final anchors = [...hips, ...shoulders];
    if (anchors.isEmpty) return (x: 0, y: 0, z: 0);
    return (
      x: anchors.map((p) => p.x).reduce((a, b) => a + b) / anchors.length,
      y: anchors.map((p) => p.y).reduce((a, b) => a + b) / anchors.length,
      z: anchors.map((p) => p.z).reduce((a, b) => a + b) / anchors.length,
    );
  }

  Color _jointColor(int index) {
    if (index < 11) {
      return AppColors.primaryLight;
    }
    if (index == 15 || index == 16 || index == 27 || index == 28) {
      return AppColors.success;
    }
    return AppColors.skeletonPoint;
  }

  Color _limbColor(int start, int end) {
    if (start < 11 || end < 11) {
      return AppColors.primaryLight;
    }
    if (start == 11 || start == 13 || start == 15 || end == 15) {
      return AppColors.success;
    }
    if (start == 12 || start == 14 || start == 16 || end == 16) {
      return AppColors.skeletonPoint;
    }
    return AppColors.skeleton;
  }

  double _depthAlpha(double depth) {
    return (0.72 + depth.clamp(-0.8, 0.8) * 0.12).clamp(0.58, 0.92);
  }

  double _jointAlpha(int index, double visibility, double depth) {
    final visible = visibility.clamp(0.35, 1).toDouble();
    final depthAware = _depthAlpha(depth) + 0.08;
    final alpha = math.min(visible, depthAware);
    return index < 11 ? alpha * 0.54 : alpha;
  }

  double _jointRadius(int index, Size size) {
    final base = math.max(3.8, size.shortestSide / 68);
    if (index < 11) {
      return base * 0.62;
    }
    if (index == 15 || index == 16 || index == 27 || index == 28) {
      return base * 1.22;
    }
    if (index == 11 || index == 12 || index == 23 || index == 24) {
      return base * 1.08;
    }
    return base;
  }

  @override
  bool shouldRepaint(covariant _PoseSequencePainter oldDelegate) {
    return oldDelegate.frame != frame || oldDelegate.yaw != yaw;
  }
}

class _PlayButton extends StatelessWidget {
  const _PlayButton({
    required this.isPreparing,
    required this.size,
  });

  final bool isPreparing;
  final double size;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: AppColors.primary,
        borderRadius: BorderRadius.circular(size / 3),
      ),
      child: isPreparing
          ? Padding(
              padding: EdgeInsets.all(size * 0.28),
              child: const CircularProgressIndicator(
                strokeWidth: 2,
                color: Colors.white,
              ),
            )
          : Icon(
              Icons.play_arrow_rounded,
              color: Colors.white,
              size: size * 0.52,
            ),
    );
  }
}
