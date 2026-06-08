import 'dart:math' as math;

import '../models/motion_template.dart';

class MotionCompareService {
  static const maxBufferFrames = 48;

  static const _weights = <String, double>{
    'foot_width_norm': 1.25,
    'hand_width_norm': 1.15,
    'wrist_above_shoulder_norm': 1.0,
    'shoulder_level_error_norm': 0.6,
    'arm_symmetry_error_norm': 0.85,
    'leg_symmetry_error_norm': 0.85,
  };

  final List<MotionFeatureFrame> _buffer = [];
  List<String> _heldSuggestions = const [];
  String? _candidateSignature;
  int _candidateCount = 0;
  int _holdFramesRemaining = 0;

  void reset() {
    _buffer.clear();
    _heldSuggestions = const [];
    _candidateSignature = null;
    _candidateCount = 0;
    _holdFramesRemaining = 0;
  }

  MotionComparisonResult compare({
    required MotionFeatureFrame current,
    required MotionTemplate template,
  }) {
    _buffer.add(current);
    if (_buffer.length > maxBufferFrames) {
      _buffer.removeRange(0, _buffer.length - maxBufferFrames);
    }

    final templateFrames = template.featureSequence;
    if (templateFrames.isEmpty) {
      return MotionComparisonResult(
        score: 0,
        stability: 0,
        symmetry: 0,
        suggestions: const ['模板缺少 feature_sequence，无法进行动作对比。'],
        phaseLabel: '未识别',
        featureErrors: const {},
      );
    }

    final nearest = _nearestTemplateFrame(current, templateFrames);
    final currentErrors = _featureErrors(current, nearest.frame);
    final localCost = _weightedError(currentErrors);
    final sequenceCost = _buffer.length >= 8
        ? _dtwDistance(
            _buffer,
            templateFrames,
            window: math.max(10, templateFrames.length ~/ 3),
          )
        : localCost;

    final score = boundedScoreFromError(
      (localCost * 0.72) + (sequenceCost * 0.28),
      scale: 0.82,
    );
    final stability = boundedScoreFromError(
      current['shoulder_level_error_norm'] + current['hip_level_error_norm'],
      scale: 2.1,
    );
    final symmetry = boundedScoreFromError(
      current['arm_symmetry_error_norm'] + current['leg_symmetry_error_norm'],
      scale: 2.2,
    );

    final rawSuggestions = _ruleSuggestions(
      template.knowledgeRules,
      currentErrors,
      localCost,
      score,
    );
    final suggestions = _stableSuggestions(rawSuggestions, score);

    return MotionComparisonResult(
      score: score,
      stability: stability,
      symmetry: symmetry,
      suggestions: suggestions,
      phaseLabel: _phaseLabel(nearest.frame),
      featureErrors: currentErrors,
    );
  }

  ({MotionFeatureFrame frame, double cost}) _nearestTemplateFrame(
    MotionFeatureFrame current,
    List<MotionFeatureFrame> templateFrames,
  ) {
    var best = templateFrames.first;
    var bestCost = double.infinity;
    for (final frame in templateFrames) {
      final cost = _weightedError(_featureErrors(current, frame));
      if (cost < bestCost) {
        best = frame;
        bestCost = cost;
      }
    }
    return (frame: best, cost: bestCost);
  }

  Map<String, double> _featureErrors(
    MotionFeatureFrame current,
    MotionFeatureFrame template,
  ) {
    return {
      for (final metric in _weights.keys)
        metric: (current[metric] - template[metric]).abs(),
    };
  }

  double _weightedError(Map<String, double> errors) {
    var total = 0.0;
    var weightTotal = 0.0;
    for (final entry in errors.entries) {
      final weight = _weights[entry.key] ?? 1;
      total += entry.value * weight;
      weightTotal += weight;
    }
    return weightTotal == 0 ? 0 : total / weightTotal;
  }

  double _dtwDistance(
    List<MotionFeatureFrame> user,
    List<MotionFeatureFrame> template, {
    required int window,
  }) {
    final n = user.length;
    final m = template.length;
    final band = math.max(window, (n - m).abs());
    final previous = List<double>.filled(m + 1, double.infinity);
    var current = List<double>.filled(m + 1, double.infinity);
    previous[0] = 0;

    var prev = previous;
    for (var i = 1; i <= n; i++) {
      current = List<double>.filled(m + 1, double.infinity);
      final start = math.max(1, i - band);
      final end = math.min(m, i + band);
      for (var j = start; j <= end; j++) {
        final cost = _weightedError(_featureErrors(user[i - 1], template[j - 1]));
        current[j] = cost + [prev[j], current[j - 1], prev[j - 1]].reduce(math.min);
      }
      prev = current;
    }
    final normalized = current.sublist(1).reduce(math.min) / math.max(n, 1);
    return normalized.isFinite ? normalized : 1;
  }

  List<String> _ruleSuggestions(
    List<KnowledgeRule> rules,
    Map<String, double> errors,
    double localCost,
    double score,
  ) {
    if (score >= 82 || localCost < 0.14) {
      return const [
        '动作整体接近模板，继续保持当前节奏。',
        '手脚同步较稳定，注意落地轻缓。',
      ];
    }
    if (rules.isEmpty) {
      return _genericSuggestions(errors);
    }
    final triggered = <({KnowledgeRule rule, double error})>[];
    for (final rule in rules) {
      final error = _ruleError(rule.metric, errors, fallback: localCost);
      if (error >= rule.thresholdNorm) {
        triggered.add((rule: rule, error: error));
      }
    }
    triggered.sort((a, b) => b.error.compareTo(a.error));
    final suggestions = triggered
        .map((item) => item.rule.message)
        .where((message) => message.isNotEmpty)
        .take(3)
        .toList();
    if (suggestions.isNotEmpty) return suggestions;
    return const [
      '动作整体接近模板，继续保持手脚同步。',
      '注意落地轻缓，保持躯干直立和左右幅度一致。',
    ];
  }

  List<String> _stableSuggestions(List<String> next, double score) {
    final signature = next.join('|');
    final isPositive = score >= 82;

    if (isPositive) {
      _heldSuggestions = next;
      _candidateSignature = signature;
      _candidateCount = 0;
      _holdFramesRemaining = 18;
      return _heldSuggestions;
    }

    if (signature == _candidateSignature) {
      _candidateCount += 1;
    } else {
      _candidateSignature = signature;
      _candidateCount = 1;
    }

    if (_holdFramesRemaining > 0 && _heldSuggestions.isNotEmpty) {
      _holdFramesRemaining -= 1;
      if (_candidateCount < 5) return _heldSuggestions;
    }

    if (_candidateCount >= 5 || _heldSuggestions.isEmpty) {
      _heldSuggestions = next;
      _holdFramesRemaining = 24;
    }
    return _heldSuggestions;
  }

  List<String> _genericSuggestions(Map<String, double> errors) {
    final sorted = errors.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    final suggestions = <String>[];
    for (final entry in sorted.take(3)) {
      switch (entry.key) {
        case 'foot_width_norm':
          suggestions.add('双脚打开幅度和模板差异较大，注意开合到位。');
          break;
        case 'hand_width_norm':
        case 'wrist_above_shoulder_norm':
          suggestions.add('手臂摆动幅度不足，上举时主动伸向头顶。');
          break;
        case 'shoulder_level_error_norm':
          suggestions.add('肩线不够稳定，保持躯干直立和双肩平衡。');
          break;
        case 'arm_symmetry_error_norm':
        case 'leg_symmetry_error_norm':
          suggestions.add('左右幅度不一致，注意两侧同时发力。');
          break;
      }
    }
    return suggestions.isEmpty
        ? const ['保持当前节奏，继续让手脚同步到位。']
        : suggestions.toSet().take(3).toList(growable: false);
  }

  double _ruleError(
    String metric,
    Map<String, double> errors, {
    required double fallback,
  }) {
    final parts = metric.split('+').map((part) => part.trim()).toList();
    final values = <double>[];
    for (final part in parts) {
      final value = errors[part];
      if (value != null) values.add(value);
    }
    return values.isEmpty ? fallback : mean(values);
  }

  String _phaseLabel(MotionFeatureFrame frame) {
    final foot = frame['foot_width_norm'];
    final hand = frame['hand_width_norm'];
    if (foot > 1.6 && hand > 1.8) return '打开阶段';
    if (foot < 0.8 && hand < 1.2) return '回收阶段';
    return '过渡阶段';
  }
}
