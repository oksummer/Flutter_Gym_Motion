import 'dart:io';

import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:video_player/video_player.dart';

import '../constants/app_colors.dart';
import '../models/gymnastics_analysis.dart';
import 'template_video_player.dart';

/// 动作记录页面
class RecordPage extends StatelessWidget {
  const RecordPage({
    super.key,
    required this.session,
    required this.onSelectRecord,
    required this.onBack,
    required this.onGenerateAdvice,
  });

  final TrainingSession session;
  final ValueChanged<int> onSelectRecord;
  final VoidCallback onBack;
  final VoidCallback onGenerateAdvice;

  MotionRecord? get _selectedRecord {
    if (session.motionRecords.isEmpty) return null;
    final index = session.selectedRecordIndex
        .clamp(0, session.motionRecords.length - 1)
        .toInt();
    return session.motionRecords[index];
  }

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // 左侧：采集记录列表
        SizedBox(width: 247, child: _buildRecordListPanel()),
        const SizedBox(width: 12),
        // 中间：视频对比
        SizedBox(width: 239, child: _buildVideoComparePanel()),
        const SizedBox(width: 12),
        // 右侧：动作建议
        Expanded(child: _buildAdvicePanel()),
      ],
    );
  }

  Widget _buildRecordListPanel() {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.card,
        borderRadius: BorderRadius.circular(18),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // 顶部标题行
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                '采集记录',
                style: GoogleFonts.fraunces(
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                  color: AppColors.textPrimary,
                ),
              ),
              Container(
                width: 30,
                height: 30,
                decoration: BoxDecoration(
                  color: AppColors.primary,
                  borderRadius: BorderRadius.circular(10),
                ),
                alignment: Alignment.center,
                child: Text(
                  session.motionRecords.length.toString(),
                  style: GoogleFonts.dmSans(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: Colors.white,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            '按动作与采集时间命名',
            style: GoogleFonts.dmSans(
              fontSize: 11,
              fontWeight: FontWeight.w500,
              color: AppColors.textSecondary,
            ),
          ),
          const SizedBox(height: 9),
          // 记录列表
          if (session.motionRecords.isEmpty)
            Expanded(
              child: Center(
                child: Text(
                  '停止采集后选择保存',
                  style: GoogleFonts.dmSans(
                    fontSize: 12,
                    color: AppColors.textMuted,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            )
          else
            Expanded(
              child: ListView.separated(
                itemCount: session.motionRecords.length,
                separatorBuilder: (_, _) => const SizedBox(height: 4),
                itemBuilder: (context, index) {
                  final record = session.motionRecords[index];
                  return GestureDetector(
                    onTap: () => onSelectRecord(index),
                    child: _buildRecordItem(
                      name: record.templateName,
                      time:
                          '${_dateText(record.createdAt)} · ${record.score.round()}分 · ${record.logs.length}条日志',
                      selected: index == session.selectedRecordIndex,
                    ),
                  );
                },
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildRecordItem({
    required String name,
    required String time,
    required bool selected,
  }) {
    return Container(
      height: 56,
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: selected ? AppColors.primary : AppColors.tile,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            name,
            style: GoogleFonts.dmSans(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: selected ? Colors.white : AppColors.textPrimary,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            time,
            style: GoogleFonts.dmSans(
              fontSize: 10,
              fontWeight: FontWeight.w500,
              color: selected
                  ? AppColors.textOnPrimary
                  : AppColors.textSecondary,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildVideoComparePanel() {
    return Container(
      padding: const EdgeInsets.fromLTRB(10, 6, 10, 6),
      decoration: BoxDecoration(
        color: AppColors.card,
        borderRadius: BorderRadius.circular(18),
      ),
      child: Column(
        children: [
          // 顶部标题行
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                '视频对比',
                style: GoogleFonts.fraunces(
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                  color: AppColors.textPrimary,
                ),
              ),
              Container(
                width: 28,
                height: 24,
                decoration: BoxDecoration(
                  color: AppColors.tile,
                  borderRadius: BorderRadius.circular(10),
                ),
                alignment: Alignment.center,
                child: const Icon(
                  Icons.fullscreen_rounded,
                  size: 13,
                  color: AppColors.textPrimary,
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Expanded(
            child: TemplateVideoPlayer(
              template: session.motionTemplate,
              compact: true,
              overlayHeight: 28,
            ),
          ),
          const SizedBox(height: 4),
          Expanded(child: _RecordVideoPlayer(record: _selectedRecord)),
        ],
      ),
    );
  }

  Widget _buildAdvicePanel() {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.card,
        borderRadius: BorderRadius.circular(18),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // 顶部标题行
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                '动作建议',
                style: GoogleFonts.fraunces(
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                  color: AppColors.textPrimary,
                ),
              ),
              InkWell(
                onTap: onBack,
                borderRadius: BorderRadius.circular(10),
                child: Container(
                  height: 26,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: AppColors.primary,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  alignment: Alignment.center,
                  child: Text(
                    '返回捕捉',
                    style: GoogleFonts.dmSans(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: AppColors.textPrimary,
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            '基于模板视频与动作视频差异生成',
            style: GoogleFonts.dmSans(
              fontSize: 11,
              fontWeight: FontWeight.w500,
              color: AppColors.textSecondary,
            ),
          ),
          const SizedBox(height: 9),
          Expanded(child: _buildAdviceList()),
          // 生成AI建议按钮
          InkWell(
            onTap: session.isGeneratingAiAdvice ? null : onGenerateAdvice,
            borderRadius: BorderRadius.circular(10),
            child: Container(
              height: 44,
              decoration: BoxDecoration(
                color: session.isGeneratingAiAdvice
                    ? AppColors.tile
                    : AppColors.success,
                borderRadius: BorderRadius.circular(10),
              ),
              alignment: Alignment.center,
              child: Text(
                session.isGeneratingAiAdvice ? '正在生成...' : '生成AI动作建议',
                style: GoogleFonts.dmSans(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: AppColors.scaffold,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildAdviceList() {
    final suggestions = session.analysis.suggestions.isNotEmpty
        ? session.analysis.suggestions
        : session.aiPreviewSuggestions;
    final record = _selectedRecord;
    if (record != null) {
      final aiSuggestions = session.aiPreviewSuggestions;
      return ListView(
        children: [
          if (aiSuggestions.isNotEmpty) ...[
            Text(
              'AI建议',
              style: GoogleFonts.dmSans(
                fontSize: 11,
                fontWeight: FontWeight.w700,
                color: AppColors.success,
              ),
            ),
            const SizedBox(height: 6),
            ...aiSuggestions.map(
              (message) => Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Text(
                  '• $message',
                  style: GoogleFonts.dmSans(
                    fontSize: 11,
                    fontWeight: FontWeight.w500,
                    color: AppColors.textPrimary,
                    height: 1.35,
                  ),
                ),
              ),
            ),
            const SizedBox(height: 8),
          ],
          Text(
            '时间轴日志',
            style: GoogleFonts.dmSans(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              color: AppColors.primaryLight,
            ),
          ),
          const SizedBox(height: 6),
          ...record.logs.map((log) {
            final message = log.messages.isEmpty
                ? '动作识别中'
                : log.messages.join('；');
            return Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text(
                '${log.timeLabel} · ${log.phase} · ${log.score.round()}分\n$message',
                style: GoogleFonts.dmSans(
                  fontSize: 11,
                  fontWeight: FontWeight.w500,
                  color: AppColors.textPrimary,
                  height: 1.35,
                ),
              ),
            );
          }),
        ],
      );
    }
    if (suggestions.isEmpty) {
      return Center(
        child: Text(
          '完成几帧动作捕捉后生成建议',
          style: GoogleFonts.dmSans(
            fontSize: 12,
            color: AppColors.textMuted,
            fontWeight: FontWeight.w600,
          ),
        ),
      );
    }

    return ListView.separated(
      itemCount: suggestions.length,
      separatorBuilder: (_, _) => const SizedBox(height: 8),
      itemBuilder: (context, index) {
        return Text(
          '• ${suggestions[index]}',
          style: GoogleFonts.dmSans(
            fontSize: 11,
            fontWeight: FontWeight.w500,
            color: AppColors.textPrimary,
          ),
        );
      },
    );
  }

  String _dateText(DateTime value) {
    String two(int v) => v.toString().padLeft(2, '0');
    return '${value.month}/${value.day} ${two(value.hour)}:${two(value.minute)}';
  }
}

class _RecordVideoPlayer extends StatefulWidget {
  const _RecordVideoPlayer({required this.record});

  final MotionRecord? record;

  @override
  State<_RecordVideoPlayer> createState() => _RecordVideoPlayerState();
}

class _RecordVideoPlayerState extends State<_RecordVideoPlayer> {
  VideoPlayerController? _controller;
  String? _activePath;
  bool _isPreparing = false;

  @override
  void initState() {
    super.initState();
    _prepare();
  }

  @override
  void didUpdateWidget(covariant _RecordVideoPlayer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.record?.videoPath != widget.record?.videoPath) {
      _prepare();
    }
  }

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final controller = _controller;
    final ready = controller != null && controller.value.isInitialized;
    return ClipRRect(
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        onTap: ready ? _toggle : null,
        child: Container(
          color: const Color(0xFF071225),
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
                _placeholder(),
              Positioned(
                top: 0,
                left: 0,
                right: 0,
                child: Container(
                  height: 28,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 6,
                  ),
                  color: const Color(0xDD101522),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        '动作视频',
                        style: GoogleFonts.dmSans(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          color: AppColors.primaryLight,
                        ),
                      ),
                      Text(
                        widget.record == null
                            ? '--:--'
                            : _durationText(widget.record!.duration),
                        style: GoogleFonts.dmSans(
                          fontSize: 10,
                          fontWeight: FontWeight.w700,
                          color: AppColors.textPrimary,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              if (ready && !controller.value.isPlaying)
                const Center(
                  child: Icon(
                    Icons.play_circle_fill_rounded,
                    color: AppColors.primary,
                    size: 42,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _placeholder() {
    return Center(
      child: Text(
        _isPreparing
            ? '正在准备视频...'
            : widget.record == null
            ? '保存记录后显示动作视频'
            : '视频文件暂不可播放',
        textAlign: TextAlign.center,
        style: GoogleFonts.dmSans(
          fontSize: 11,
          color: AppColors.textMuted,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }

  Future<void> _prepare() async {
    await _controller?.dispose();
    _controller = null;
    final path = widget.record?.videoPath;
    _activePath = path;
    if (path == null || path.isEmpty) {
      if (mounted) setState(() {});
      return;
    }
    setState(() => _isPreparing = true);
    try {
      final controller = VideoPlayerController.file(File(path));
      await controller.initialize();
      await controller.setLooping(true);
      if (!mounted || _activePath != path) {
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

  void _toggle() {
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

  String _durationText(Duration duration) {
    final minutes = duration.inMinutes.remainder(60).toString().padLeft(2, '0');
    final seconds = duration.inSeconds.remainder(60).toString().padLeft(2, '0');
    return '$minutes:$seconds';
  }
}
