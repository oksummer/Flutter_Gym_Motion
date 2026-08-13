import 'dart:math' as math;
import 'dart:typed_data';

class MotionTemplate {
  const MotionTemplate({
    required this.title,
    required this.actionType,
    required this.description,
    required this.fps,
    required this.recommendedSamplingFps,
    required this.featureSequence,
    required this.templatePhases,
    required this.poseSequence,
    required this.knowledgeRules,
    required this.knowledgeBase,
    required this.qualityReport,
    required this.sourceName,
    required this.videoBytes,
  });

  final String title;
  final String actionType;
  final String description;
  final double fps;
  final int recommendedSamplingFps;
  final List<MotionFeatureFrame> featureSequence;
  final List<MotionPhase> templatePhases;
  final List<MotionPoseFrame> poseSequence;
  final List<KnowledgeRule> knowledgeRules;
  final String knowledgeBase;
  final Map<String, dynamic> qualityReport;
  final String sourceName;
  final Uint8List? videoBytes;

  factory MotionTemplate.fromBundleData({
    required Map<String, dynamic> metadata,
    required Map<String, dynamic> sequenceData,
    required List<KnowledgeRule> knowledgeRules,
    required String knowledgeBase,
    required Map<String, dynamic> qualityReport,
    required String sourceName,
    Uint8List? videoBytes,
  }) {
    final featureRows =
        (sequenceData['feature_sequence'] as List<dynamic>?) ?? const [];

    return MotionTemplate(
      title: _readString(metadata['title'], fallback: '未命名模板'),
      actionType: _readString(metadata['action_type'], fallback: 'unknown'),
      description: _readString(metadata['description']),
      fps: _readDouble(metadata['fps'], fallback: 30),
      recommendedSamplingFps: _readInt(
        metadata['recommended_sampling_fps'],
        fallback: 15,
      ),
      featureSequence: featureRows
          .whereType<Map>()
          .map(
            (row) =>
                MotionFeatureFrame.fromJson(Map<String, dynamic>.from(row)),
          )
          .toList(growable: false),
      templatePhases: _readTemplatePhases(sequenceData),
      poseSequence: _readPoseSequence(sequenceData),
      knowledgeRules: knowledgeRules,
      knowledgeBase: knowledgeBase,
      qualityReport: qualityReport,
      sourceName: sourceName,
      videoBytes: videoBytes,
    );
  }
}

class MotionPoseFrame {
  const MotionPoseFrame({required this.timestampMs, required this.points});

  final int timestampMs;
  final Map<int, MotionPosePoint> points;

  factory MotionPoseFrame.fromRawFrame(Map<String, dynamic> json) {
    final rawPoints = json['world_keypoints'] ?? json['keypoints'];
    final points = <int, MotionPosePoint>{};
    if (rawPoints is List) {
      for (var index = 0; index < rawPoints.length; index += 1) {
        final rawPoint = rawPoints[index];
        if (rawPoint is! Map) continue;
        points[index] = MotionPosePoint.fromJson(
          Map<String, dynamic>.from(rawPoint),
        );
      }
    }
    return MotionPoseFrame(
      timestampMs: _readInt(json['timestamp_ms']),
      points: points,
    );
  }
}

class MotionPosePoint {
  const MotionPosePoint({
    required this.x,
    required this.y,
    required this.z,
    required this.visibility,
  });

  final double x;
  final double y;
  final double z;
  final double visibility;

  factory MotionPosePoint.fromJson(Map<String, dynamic> json) {
    return MotionPosePoint(
      x: _readDouble(json['x']),
      y: _readDouble(json['y']),
      z: _readDouble(json['z']),
      visibility: _readDouble(
        json['visibility'] ?? json['score'] ?? json['likelihood'],
        fallback: 1,
      ),
    );
  }
}

class MotionFeatureFrame {
  const MotionFeatureFrame({
    this.frameIndex = -1,
    required this.timestampMs,
    required this.values,
  });

  final int frameIndex;
  final int timestampMs;
  final Map<String, double> values;

  factory MotionFeatureFrame.fromJson(Map<String, dynamic> json) {
    final values = <String, double>{};
    for (final entry in json.entries) {
      if (entry.key == 'timestamp_ms' || entry.key == 'frame_index') {
        continue;
      }
      final value = entry.value;
      if (value is num) {
        values[entry.key] = value.toDouble();
      }
    }
    return MotionFeatureFrame(
      frameIndex: _readInt(json['frame_index'], fallback: -1),
      timestampMs: _readInt(json['timestamp_ms']),
      values: values,
    );
  }

  double operator [](String key) => values[key] ?? 0;
}

class MotionPhase {
  const MotionPhase({
    required this.id,
    required this.label,
    required this.category,
    required this.startFrame,
    required this.peakFrame,
    required this.endFrame,
    required this.peakTimestampMs,
    this.keyframes = const [],
  });

  final String id;
  final String label;
  final String category;
  final int startFrame;
  final int peakFrame;
  final int endFrame;
  final int peakTimestampMs;
  final List<MotionPhaseKeyframe> keyframes;

  bool containsFrame(int frameIndex) {
    return frameIndex >= startFrame && frameIndex <= endFrame;
  }

  factory MotionPhase.fromJson(Map<String, dynamic> json) {
    final peakFrame = _readInt(json['peak_frame']);
    final rows = json['keyframes'] as List<dynamic>?;
    final keyframes = (rows ?? const [])
        .whereType<Map>()
        .map(
          (row) => MotionPhaseKeyframe.fromJson(Map<String, dynamic>.from(row)),
        )
        .toList(growable: false);
    return MotionPhase(
      id: _readString(json['id']),
      label: _readString(json['label']),
      category: _readString(json['category']),
      startFrame: _readInt(json['start_frame']),
      peakFrame: peakFrame,
      endFrame: _readInt(json['end_frame']),
      peakTimestampMs: _readInt(json['peak_timestamp_ms']),
      keyframes: keyframes,
    );
  }
}

class MotionPhaseKeyframe {
  const MotionPhaseKeyframe({
    required this.id,
    required this.label,
    required this.frame,
    required this.timestampMs,
    required this.primary,
  });

  final String id;
  final String label;
  final int frame;
  final int timestampMs;
  final bool primary;

  factory MotionPhaseKeyframe.fromJson(Map<String, dynamic> json) {
    return MotionPhaseKeyframe(
      id: _readString(json['id']),
      label: _readString(json['label'], fallback: '标准帧'),
      frame: _readInt(json['frame']),
      timestampMs: _readInt(json['timestamp_ms']),
      primary: json['primary'] == true,
    );
  }
}

class KnowledgeRule {
  const KnowledgeRule({
    required this.id,
    required this.metric,
    required this.scope,
    required this.phaseId,
    required this.keyframeId,
    required this.windowFrames,
    required this.operator,
    required this.threshold,
    required this.severity,
    required this.message,
  });

  final String id;
  final String metric;
  final String scope;
  final String? phaseId;
  final String? keyframeId;
  final int windowFrames;
  final String operator;
  final double threshold;
  final String severity;
  final String message;

  factory KnowledgeRule.fromJson(Map<String, dynamic> json) {
    return KnowledgeRule(
      id: _readString(json['id'], fallback: 'rule'),
      metric: _readString(json['metric']),
      scope: _readString(json['scope']),
      phaseId: _readNullableString(json['phase_id']),
      keyframeId: _readNullableString(json['keyframe_id']),
      windowFrames: _readInt(json['window_frames']),
      operator: _readString(json['operator']),
      threshold: _readDouble(json['threshold']),
      severity: _readString(json['severity'], fallback: 'medium'),
      message: _readString(json['message']),
    );
  }
}

class MotionComparisonResult {
  const MotionComparisonResult({
    required this.score,
    required this.stability,
    required this.symmetry,
    required this.suggestions,
    required this.phaseLabel,
    required this.featureErrors,
  });

  final double score;
  final double stability;
  final double symmetry;
  final List<String> suggestions;
  final String phaseLabel;
  final Map<String, double> featureErrors;

  MotionComparisonResult copyWith({List<String>? suggestions}) {
    return MotionComparisonResult(
      score: score,
      stability: stability,
      symmetry: symmetry,
      suggestions: suggestions ?? this.suggestions,
      phaseLabel: phaseLabel,
      featureErrors: featureErrors,
    );
  }
}

double boundedScoreFromError(double error, {double scale = 1}) {
  final score = 100 - (error * scale * 100);
  return score.clamp(0, 100).toDouble();
}

double mean(Iterable<double> values) {
  var count = 0;
  var total = 0.0;
  for (final value in values) {
    total += value;
    count += 1;
  }
  return count == 0 ? 0 : total / count;
}

double distance3(
  double ax,
  double ay,
  double az,
  double bx,
  double by,
  double bz,
) {
  final dx = ax - bx;
  final dy = ay - by;
  final dz = az - bz;
  return math.sqrt(dx * dx + dy * dy + dz * dz);
}

double angleDeg(
  ({double x, double y, double z}) a,
  ({double x, double y, double z}) b,
  ({double x, double y, double z}) c,
) {
  final v1 = (x: a.x - b.x, y: a.y - b.y, z: a.z - b.z);
  final v2 = (x: c.x - b.x, y: c.y - b.y, z: c.z - b.z);
  final n1 = math.sqrt(v1.x * v1.x + v1.y * v1.y + v1.z * v1.z);
  final n2 = math.sqrt(v2.x * v2.x + v2.y * v2.y + v2.z * v2.z);
  if (n1 == 0 || n2 == 0) return 0;
  final cosine = ((v1.x * v2.x + v1.y * v2.y + v1.z * v2.z) / (n1 * n2)).clamp(
    -1.0,
    1.0,
  );
  return math.acos(cosine) * 180 / math.pi;
}

String _readString(Object? value, {String fallback = ''}) {
  if (value == null) return fallback;
  final text = value.toString();
  return text.isEmpty ? fallback : text;
}

String? _readNullableString(Object? value) {
  final text = value?.toString().trim() ?? '';
  return text.isEmpty ? null : text;
}

double _readDouble(Object? value, {double fallback = 0}) {
  if (value is num) return value.toDouble();
  return double.tryParse(value?.toString() ?? '') ?? fallback;
}

int _readInt(Object? value, {int fallback = 0}) {
  if (value is num) return value.toInt();
  return int.tryParse(value?.toString() ?? '') ?? fallback;
}

List<MotionPoseFrame> _readPoseSequence(Map<String, dynamic> sequenceData) {
  final rawRows =
      (sequenceData['pose_sequence'] as List<dynamic>?) ??
      (sequenceData['sequence'] as List<dynamic>?) ??
      const [];
  return rawRows
      .whereType<Map>()
      .map(
        (row) => MotionPoseFrame.fromRawFrame(Map<String, dynamic>.from(row)),
      )
      .where((frame) => frame.points.isNotEmpty)
      .toList(growable: false);
}

List<MotionPhase> _readTemplatePhases(Map<String, dynamic> sequenceData) {
  final rows = (sequenceData['template_phases'] as List<dynamic>?) ?? const [];
  return rows
      .whereType<Map>()
      .map((row) => MotionPhase.fromJson(Map<String, dynamic>.from(row)))
      .toList(growable: false);
}
