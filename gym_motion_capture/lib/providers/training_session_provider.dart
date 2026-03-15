import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/gymnastics_analysis.dart';

class TrainingSessionState {
  const TrainingSessionState({
    required this.sessionActive,
    required this.cameraReady,
    required this.status,
    required this.fps,
    required this.detectedKeypoints,
    required this.framesProcessed,
    required this.currentAnalysis,
    required this.recentAnalyses,
    required this.lastUpdated,
  });

  factory TrainingSessionState.initial() {
    return TrainingSessionState(
      sessionActive: false,
      cameraReady: false,
      status: '准备开始体操动作识别',
      fps: 0,
      detectedKeypoints: 0,
      framesProcessed: 0,
      currentAnalysis: GymnasticsAnalysis.empty(),
      recentAnalyses: const <GymnasticsAnalysis>[],
      lastUpdated: DateTime.now(),
    );
  }

  final bool sessionActive;
  final bool cameraReady;
  final String status;
  final int fps;
  final int detectedKeypoints;
  final int framesProcessed;
  final GymnasticsAnalysis currentAnalysis;
  final List<GymnasticsAnalysis> recentAnalyses;
  final DateTime lastUpdated;

  TrainingSessionState copyWith({
    bool? sessionActive,
    bool? cameraReady,
    String? status,
    int? fps,
    int? detectedKeypoints,
    int? framesProcessed,
    GymnasticsAnalysis? currentAnalysis,
    List<GymnasticsAnalysis>? recentAnalyses,
    DateTime? lastUpdated,
  }) {
    return TrainingSessionState(
      sessionActive: sessionActive ?? this.sessionActive,
      cameraReady: cameraReady ?? this.cameraReady,
      status: status ?? this.status,
      fps: fps ?? this.fps,
      detectedKeypoints: detectedKeypoints ?? this.detectedKeypoints,
      framesProcessed: framesProcessed ?? this.framesProcessed,
      currentAnalysis: currentAnalysis ?? this.currentAnalysis,
      recentAnalyses: recentAnalyses ?? this.recentAnalyses,
      lastUpdated: lastUpdated ?? this.lastUpdated,
    );
  }
}

class TrainingSessionNotifier extends StateNotifier<TrainingSessionState> {
  TrainingSessionNotifier() : super(TrainingSessionState.initial());

  void startSession() {
    state = state.copyWith(
      sessionActive: true,
      status: state.cameraReady ? '实时识别中' : '正在等待摄像头连接',
      lastUpdated: DateTime.now(),
    );
  }

  void pauseSession() {
    state = state.copyWith(
      sessionActive: false,
      status: state.cameraReady ? '识别已暂停，可继续采集' : '识别已暂停',
      lastUpdated: DateTime.now(),
    );
  }

  void attachCamera([String status = '摄像头已就绪']) {
    state = state.copyWith(
      cameraReady: true,
      status: state.sessionActive ? '实时识别中' : status,
      lastUpdated: DateTime.now(),
    );
  }

  void detachCamera([String status = '摄像头已断开']) {
    state = state.copyWith(
      cameraReady: false,
      sessionActive: false,
      status: status,
      fps: 0,
      lastUpdated: DateTime.now(),
    );
  }

  void updateStatus(String status) {
    state = state.copyWith(status: status, lastUpdated: DateTime.now());
  }

  void updateFrame({required GymnasticsAnalysis analysis, required int fps}) {
    final recentAnalyses = List<GymnasticsAnalysis>.from(state.recentAnalyses);
    final previous = recentAnalyses.isEmpty ? null : recentAnalyses.first;
    final shouldInsert =
        analysis.isRecognized &&
        (previous == null ||
            previous.actionType != analysis.actionType ||
            analysis.timestamp.difference(previous.timestamp).inSeconds >= 2);
    if (shouldInsert) {
      recentAnalyses.insert(0, analysis);
    }
    if (recentAnalyses.length > 6) {
      recentAnalyses.removeRange(6, recentAnalyses.length);
    }

    state = state.copyWith(
      currentAnalysis: analysis,
      recentAnalyses: recentAnalyses,
      fps: fps,
      detectedKeypoints: analysis.detectedKeypoints,
      framesProcessed: state.framesProcessed + 1,
      status: state.sessionActive ? analysis.summary : '识别已暂停，可继续采集',
      lastUpdated: DateTime.now(),
    );
  }

  void resetSession() {
    state = TrainingSessionState.initial();
  }
}

final trainingSessionProvider =
    StateNotifierProvider<TrainingSessionNotifier, TrainingSessionState>((ref) {
      return TrainingSessionNotifier();
    });
