import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../constants/app_colors.dart';
import '../providers/training_session_provider.dart';
import '../widgets/action_buttons_section.dart';
import '../widgets/bottom_nav_bar.dart';
import '../widgets/motion_list_section.dart';
import '../widgets/stats_section.dart';
import '../widgets/video_feed_section.dart';
import 'camera_screen.dart';

class HomeScreen extends ConsumerStatefulWidget {
  const HomeScreen({super.key});

  @override
  ConsumerState<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends ConsumerState<HomeScreen> {
  int _selectedTabIndex = 0;

  @override
  Widget build(BuildContext context) {
    final session = ref.watch(trainingSessionProvider);
    final analysis = session.currentAnalysis;

    return Scaffold(
      backgroundColor: AppColors.darkBackground,
      body: Container(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            colors: [Color(0xFF08121F), Color(0xFF101B35), Color(0xFF0F0F1E)],
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
          ),
        ),
        child: SafeArea(
          child: Column(
            children: [
              _buildStatusHeader(session.status, session.sessionActive),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 16, 20, 0),
                child: _buildHero(session.status, analysis.actionLabel),
              ),
              const SizedBox(height: 16),
              Expanded(
                child: IndexedStack(
                  index: _selectedTabIndex,
                  children: [
                    _buildOverviewTab(session),
                    _buildTrainingTab(session),
                    _buildReviewTab(session),
                    _buildSettingsTab(session),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
      bottomNavigationBar: BottomNavBar(
        selectedIndex: _selectedTabIndex,
        onTap: (index) {
          setState(() {
            _selectedTabIndex = index;
          });
        },
      ),
    );
  }

  Widget _buildStatusHeader(String status, bool sessionActive) {
    final shortStatus = status.length > 12
        ? '${status.substring(0, 12)}…'
        : status;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
      color: AppColors.darkCardBackground,
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          const Row(
            children: [
              Text(
                '9:41',
                style: TextStyle(
                  color: AppColors.textPrimary,
                  fontSize: 14,
                  fontWeight: FontWeight.w500,
                ),
              ),
              SizedBox(width: 8),
              Text(
                '体操动作识别',
                style: TextStyle(color: AppColors.textSecondary, fontSize: 12),
              ),
            ],
          ),
          Row(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color: sessionActive
                      ? AppColors.primaryGreen.withValues(alpha: 0.14)
                      : AppColors.darkSecondary,
                  borderRadius: BorderRadius.circular(4),
                ),
                child: Text(
                  sessionActive ? 'LIVE TRACKING' : 'READY',
                  style: TextStyle(
                    color: sessionActive
                        ? AppColors.primaryGreen
                        : AppColors.textSecondary,
                    fontSize: 10,
                    fontWeight: FontWeight.w600,
                    letterSpacing: 0.5,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Text(
                shortStatus,
                style: const TextStyle(
                  color: AppColors.primaryCyan,
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildHero(String status, String actionLabel) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(24),
        gradient: const LinearGradient(
          colors: [Color(0xFF14233F), Color(0xFF0F6B78)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        border: Border.all(
          color: AppColors.primaryCyan.withValues(alpha: 0.25),
          width: 1,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Expanded(
                child: Text(
                  '体操动作识别',
                  style: TextStyle(
                    color: AppColors.textPrimary,
                    fontSize: 24,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 6,
                ),
                decoration: BoxDecoration(
                  color: Colors.black.withValues(alpha: 0.18),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Text(
                  actionLabel,
                  style: const TextStyle(
                    color: AppColors.textPrimary,
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          const Text(
            '整合两套工程的长处：保留实时骨架识别能力，同时换成更适合训练展示的仪表式界面。',
            style: TextStyle(
              color: AppColors.textPrimary,
              fontSize: 13,
              height: 1.45,
            ),
          ),
          const SizedBox(height: 16),
          Text(
            status,
            style: const TextStyle(
              color: Color(0xFFE3F6F8),
              fontSize: 13,
              fontWeight: FontWeight.w500,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildOverviewTab(TrainingSessionState session) {
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
      child: Column(
        children: [
          VideoFeedSection(
            actionLabel: session.currentAnalysis.actionLabel,
            status: session.status,
            confidence: session.currentAnalysis.confidence,
            fps: session.fps,
            keypointCount: session.detectedKeypoints,
            isSessionActive: session.sessionActive,
            isCameraReady: session.cameraReady,
          ),
          const SizedBox(height: 24),
          StatsSection(
            postureScore: session.currentAnalysis.postureScore,
            stabilityScore: session.currentAnalysis.stabilityScore,
            symmetryScore: session.currentAnalysis.symmetryScore,
            fps: session.fps,
          ),
          const SizedBox(height: 24),
          MotionListSection(
            analyses: session.recentAnalyses,
            coachingTips: session.currentAnalysis.coachingTips,
          ),
          const SizedBox(height: 24),
          ActionButtonsSection(
            isSessionActive: session.sessionActive,
            isCameraReady: session.cameraReady,
            onPrimaryAction: () {
              Navigator.of(context).push(
                MaterialPageRoute(builder: (context) => const CameraScreen()),
              );
            },
            onPause: () {
              ref.read(trainingSessionProvider.notifier).pauseSession();
            },
            onOpenCamera: () {
              Navigator.of(context).push(
                MaterialPageRoute(builder: (context) => const CameraScreen()),
              );
            },
          ),
        ],
      ),
    );
  }

  Widget _buildTrainingTab(TrainingSessionState session) {
    const steps = [
      '起始举臂：双臂上举，进入标准准备姿态',
      '展臂定姿：双臂打开，保持肩线稳定',
      '屈膝蓄力：观察髋膝踝是否在合理控制区间',
      '弓步稳定：检测分腿动作下的重心控制',
    ];

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
      child: Column(
        children: [
          _buildInfoCard(
            title: '训练模式',
            value: session.sessionActive ? '进行中' : '待开始',
            subtitle: '打开相机后，系统会实时刷新姿态评分、稳定性与左右对称性。',
          ),
          const SizedBox(height: 16),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(
              color: AppColors.darkCardBackground,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: AppColors.darkSecondary),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  '建议识别动作',
                  style: TextStyle(
                    color: AppColors.textPrimary,
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 12),
                ...steps.map(
                  (step) => Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Padding(
                          padding: EdgeInsets.only(top: 4),
                          child: Icon(
                            Icons.fiber_manual_record,
                            size: 10,
                            color: AppColors.primaryGreen,
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            step,
                            style: const TextStyle(
                              color: AppColors.textSecondary,
                              fontSize: 13,
                              height: 1.5,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          _buildInfoCard(
            title: '当前建议',
            value: session.currentAnalysis.actionLabel,
            subtitle: session.currentAnalysis.coachingTips.join('  ·  '),
          ),
        ],
      ),
    );
  }

  Widget _buildReviewTab(TrainingSessionState session) {
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
      child: Column(
        children: [
          Row(
            children: [
              Expanded(
                child: _buildInfoCard(
                  title: '累计帧数',
                  value: '${session.framesProcessed}',
                  subtitle: '本次训练已处理的图像帧数量',
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: _buildInfoCard(
                  title: '最近识别',
                  value: '${session.recentAnalyses.length}',
                  subtitle: '已记录的动作片段数量',
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          MotionListSection(
            analyses: session.recentAnalyses,
            coachingTips: session.currentAnalysis.coachingTips,
            title: '动作片段回放',
          ),
        ],
      ),
    );
  }

  Widget _buildSettingsTab(TrainingSessionState session) {
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
      child: Column(
        children: [
          _buildInfoCard(
            title: '检测引擎',
            value: 'ML Kit Pose',
            subtitle: '使用实时关键点检测，再叠加体操动作规则分析。',
          ),
          const SizedBox(height: 16),
          _buildInfoCard(
            title: '当前状态',
            value: session.cameraReady ? '摄像头就绪' : '等待摄像头',
            subtitle: '状态管理来自 Riverpod，识别数据会在首页与相机页同步刷新。',
          ),
          const SizedBox(height: 16),
          _buildInfoCard(
            title: '本次重构重点',
            value: 'UI + 功能整合',
            subtitle: '保留原有的相机与姿态服务，替换静态面板为真实训练指标。',
          ),
        ],
      ),
    );
  }

  Widget _buildInfoCard({
    required String title,
    required String value,
    required String subtitle,
  }) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: AppColors.darkCardBackground,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: AppColors.darkSecondary),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: const TextStyle(
              color: AppColors.textSecondary,
              fontSize: 12,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 10),
          Text(
            value,
            style: const TextStyle(
              color: AppColors.textPrimary,
              fontSize: 20,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            subtitle,
            style: const TextStyle(
              color: AppColors.textSecondary,
              fontSize: 13,
              height: 1.45,
            ),
          ),
        ],
      ),
    );
  }
}
