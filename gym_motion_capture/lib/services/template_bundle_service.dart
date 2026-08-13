import 'dart:convert';

import 'package:archive/archive.dart';
import 'package:flutter/services.dart';

import '../models/motion_template.dart';

class TemplateBundleService {
  static const defaultTemplateAsset = 'assets/templates/开合跳.mb';
  static const schema = 'motion_bundle.coach.v2';
  static const requiredEntries = {
    'video.mp4',
    'sequence.json',
    'rules.json',
    'coach_prompt.md',
  };

  Future<MotionTemplate> loadDefaultTemplate() async {
    final data = await rootBundle.load(defaultTemplateAsset);
    return loadFromBytes(data.buffer.asUint8List(), sourceName: '默认开合跳模板');
  }

  MotionTemplate loadFromBytes(Uint8List bytes, {required String sourceName}) {
    final archive = ZipDecoder().decodeBytes(bytes);
    _validateEntries(archive);

    final sequenceData = _readJsonObject(archive, 'sequence.json');
    if (sequenceData['schema'] != schema) {
      throw const FormatException('模板包 schema 不匹配，需要 motion_bundle.coach.v2。');
    }
    final metadata = _map(sequenceData['metadata']);
    final qualityReport = _map(sequenceData['quality_report']);
    final prompt = _readText(archive, 'coach_prompt.md');
    final videoBytes = _readBytes(archive, 'video.mp4');
    final ruleRows = _readJsonList(archive, 'rules.json');

    _validatePayload(
      metadata: metadata,
      sequenceData: sequenceData,
      qualityReport: qualityReport,
      prompt: prompt,
      ruleRows: ruleRows,
      videoBytes: videoBytes,
    );

    final rules = ruleRows
        .whereType<Map>()
        .map((row) => KnowledgeRule.fromJson(Map<String, dynamic>.from(row)))
        .toList(growable: false);

    return MotionTemplate.fromBundleData(
      metadata: metadata,
      sequenceData: sequenceData,
      knowledgeRules: rules,
      knowledgeBase: prompt,
      qualityReport: qualityReport,
      sourceName: sourceName,
      videoBytes: videoBytes,
    );
  }

  void _validateEntries(Archive archive) {
    final names = archive.files
        .map((entry) => entry.name)
        .where((name) => !name.endsWith('/'))
        .toSet();
    final missing = requiredEntries.difference(names);
    final unexpected = names.difference(requiredEntries);
    if (missing.isNotEmpty || unexpected.isNotEmpty) {
      final details = <String>[];
      if (missing.isNotEmpty) {
        details.add('缺少：${missing.join(', ')}');
      }
      if (unexpected.isNotEmpty) {
        details.add('包含未定义文件：${unexpected.join(', ')}');
      }
      throw FormatException(
        '模板包不是 Motion Bundle Coach v2，${details.join('；')}',
      );
    }
  }

  void _validatePayload({
    required Map<String, dynamic> metadata,
    required Map<String, dynamic> sequenceData,
    required Map<String, dynamic> qualityReport,
    required String prompt,
    required List<dynamic> ruleRows,
    required Uint8List? videoBytes,
  }) {
    final sequence = sequenceData['sequence'];
    final featureSchema = sequenceData['feature_schema'];
    final features = sequenceData['feature_sequence'];
    final fullFeatures = sequenceData['feature_sequence_full_fps'];
    final phases = sequenceData['template_phases'];

    if (metadata['title'] == null ||
        metadata['action_type'] == null ||
        metadata['total_frames'] == null ||
        metadata['recommended_sampling_fps'] == null) {
      throw const FormatException('sequence.json/metadata 缺少 v2 必需字段。');
    }
    if (sequence is! List || sequence.isEmpty) {
      throw const FormatException('sequence.json 必须包含非空 sequence。');
    }
    final totalFrames = _asInt(metadata['total_frames']);
    if (totalFrames == null || sequence.length != totalFrames) {
      throw const FormatException('sequence 必须逐帧对应原视频，长度应等于 total_frames。');
    }
    for (var index = 0; index < sequence.length; index += 1) {
      final frame = sequence[index];
      if (frame is! Map || _asInt(frame['frame_index']) != index) {
        throw FormatException('sequence 第 $index 项缺少连续 frame_index。');
      }
      if (frame['keypoints'] is! List || frame['world_keypoints'] is! List) {
        throw FormatException('sequence 第 $index 项缺少关键点数组。');
      }
    }
    if (featureSchema is! Map || featureSchema['version'] != '2.0') {
      throw const FormatException(
        'sequence.json 必须包含 feature_schema.version=2.0。',
      );
    }
    if (features is! List || features.isEmpty) {
      throw const FormatException('sequence.json 必须包含非空 feature_sequence。');
    }
    if (fullFeatures is! List || fullFeatures.isEmpty) {
      throw const FormatException(
        'sequence.json 必须包含非空 feature_sequence_full_fps。',
      );
    }
    if (phases is! List || phases.isEmpty) {
      throw const FormatException('sequence.json 必须包含非空 template_phases。');
    }

    final phaseIndex = _validatePhases(phases, totalFrames);
    if (ruleRows.isEmpty) {
      throw const FormatException('rules.json 必须包含至少一条规则。');
    }
    _validateRules(ruleRows, phaseIndex);
    if (qualityReport.isEmpty) {
      throw const FormatException('sequence.json/quality_report 不能为空。');
    }
    if (prompt.trim().isEmpty) {
      throw const FormatException('coach_prompt.md 不能为空。');
    }
    if (videoBytes == null || videoBytes.isEmpty) {
      throw const FormatException('video.mp4 不能为空。');
    }
  }

  ({Set<String> phaseIds, Map<String, String> keyframeOwners}) _validatePhases(
    List<dynamic> rows,
    int totalFrames,
  ) {
    final ids = <String>{};
    final keyframeOwners = <String, String>{};
    final ranges = <({String id, int start, int end})>[];
    for (final rawPhase in rows) {
      if (rawPhase is! Map) {
        throw const FormatException('template_phases 中的阶段必须是对象。');
      }
      final phase = Map<String, dynamic>.from(rawPhase);
      final id = phase['id']?.toString().trim() ?? '';
      final label = phase['label']?.toString().trim() ?? '';
      final category = phase['category']?.toString().trim() ?? '';
      final start = _asInt(phase['start_frame']);
      final peak = _asInt(phase['peak_frame']);
      final end = _asInt(phase['end_frame']);
      if (id.isEmpty || label.isEmpty || category.isEmpty) {
        throw const FormatException('每个动作阶段必须包含 id、label 和 category。');
      }
      if (id == 'all' || category == 'all' || !ids.add(id)) {
        throw FormatException('动作阶段 id 非法或重复：$id');
      }
      if (start == null ||
          peak == null ||
          end == null ||
          start < 0 ||
          start > peak ||
          peak > end ||
          end >= totalFrames) {
        throw FormatException('动作阶段帧范围非法：$id');
      }
      ranges.add((id: id, start: start, end: end));

      final keyframes = phase['keyframes'];
      if (keyframes is! List || keyframes.isEmpty) {
        throw FormatException('阶段 $id 必须包含至少一个标准帧。');
      }
      var primaryCount = 0;
      for (final rawKeyframe in keyframes) {
        if (rawKeyframe is! Map) {
          throw FormatException('阶段 $id 的标准帧必须是对象。');
        }
        final keyframe = Map<String, dynamic>.from(rawKeyframe);
        final keyframeId = keyframe['id']?.toString().trim() ?? '';
        final keyframeLabel = keyframe['label']?.toString().trim() ?? '';
        final frame = _asInt(keyframe['frame']);
        if (keyframeId.isEmpty || keyframeLabel.isEmpty) {
          throw FormatException('阶段 $id 包含无效标准帧。');
        }
        if (keyframeOwners.containsKey(keyframeId)) {
          throw FormatException('标准帧 id 必须全局唯一：$keyframeId');
        }
        keyframeOwners[keyframeId] = id;
        if (frame == null || frame < start || frame > end) {
          throw FormatException('阶段 $id 的标准帧超出阶段范围。');
        }
        if (keyframe['primary'] == true) {
          primaryCount += 1;
          if (frame != peak) {
            throw FormatException('阶段 $id 的主标准帧必须与 peak_frame 一致。');
          }
        }
      }
      if (primaryCount != 1) {
        throw FormatException('阶段 $id 必须且只能包含一个主标准帧。');
      }
    }
    ranges.sort((left, right) => left.start.compareTo(right.start));
    for (var index = 1; index < ranges.length; index += 1) {
      if (ranges[index].start <= ranges[index - 1].end) {
        throw FormatException(
          '动作阶段不能重叠：${ranges[index - 1].id} 与 ${ranges[index].id}',
        );
      }
    }
    return (phaseIds: ids, keyframeOwners: keyframeOwners);
  }

  void _validateRules(
    List<dynamic> rows,
    ({Set<String> phaseIds, Map<String, String> keyframeOwners}) phaseIndex,
  ) {
    const supportedMetrics = {
      'mean_knee_angle_deg',
      'left_knee_angle_deg',
      'right_knee_angle_deg',
      'mean_hip_angle_deg',
      'left_hip_angle_deg',
      'right_hip_angle_deg',
      'mean_elbow_angle_deg',
      'left_elbow_angle_deg',
      'right_elbow_angle_deg',
      'trunk_forward_lean_deg',
      'trunk_lateral_lean_deg',
      'foot_width_norm',
      'hand_width_norm',
      'wrist_above_shoulder_norm',
      'shoulder_level_error_norm',
      'hip_level_error_norm',
      'arm_symmetry_error_norm',
      'leg_symmetry_error_norm',
    };
    const operators = {'gt', 'gte', 'lt', 'lte', 'abs_diff_gt'};
    final ids = <String>{};
    for (final rawRule in rows) {
      if (rawRule is! Map) {
        throw const FormatException('rules.json 中的规则必须是对象。');
      }
      final rule = Map<String, dynamic>.from(rawRule);
      final id = rule['id']?.toString().trim() ?? '';
      final metric = rule['metric']?.toString().trim() ?? '';
      final scope = rule['scope']?.toString().trim() ?? '';
      final phaseId = rule['phase_id']?.toString().trim() ?? '';
      final keyframeId = rule['keyframe_id']?.toString().trim() ?? '';
      final windowFrames = _asInt(rule['window_frames']);
      final operator = rule['operator']?.toString().trim() ?? '';
      final message = rule['message']?.toString().trim() ?? '';
      final severity = rule['severity']?.toString().trim().toLowerCase() ?? '';
      final threshold = _asDouble(rule['threshold']);
      final metricParts = metric
          .split('+')
          .map((part) => part.trim())
          .where((part) => part.isNotEmpty)
          .toSet();
      if (id.isEmpty ||
          metricParts.isEmpty ||
          scope.isEmpty ||
          operator.isEmpty ||
          message.isEmpty) {
        throw const FormatException(
          '每条规则必须包含 id、metric、scope、operator、threshold 和 message。',
        );
      }
      if (!ids.add(id)) throw FormatException('动作规则 id 重复：$id');
      if (metricParts.any((metric) => !supportedMetrics.contains(metric))) {
        throw FormatException('动作规则使用了不支持的指标：$id');
      }
      if (!operators.contains(operator)) {
        throw FormatException('动作规则 operator 非法：$id');
      }
      if (metricParts.length > 1 && operator != 'abs_diff_gt') {
        throw FormatException('组合指标只能使用 abs_diff_gt：$id');
      }
      if (!const {'action', 'phase', 'keyframe'}.contains(scope)) {
        throw FormatException('动作规则 scope 非法：$id');
      }
      if (scope == 'action' && (phaseId.isNotEmpty || keyframeId.isNotEmpty)) {
        throw FormatException('整个动作规则不能引用阶段或标准帧：$id');
      }
      if (scope != 'action' && !phaseIndex.phaseIds.contains(phaseId)) {
        throw FormatException('动作规则引用了未定义阶段：$id -> $phaseId');
      }
      if (scope == 'phase' && keyframeId.isNotEmpty) {
        throw FormatException('阶段规则不能引用标准帧：$id');
      }
      if (scope == 'keyframe') {
        if (keyframeId.isEmpty ||
            phaseIndex.keyframeOwners[keyframeId] != phaseId) {
          throw FormatException('动作规则引用了无效标准帧：$id -> $keyframeId');
        }
        if (windowFrames == null || windowFrames < 0 || windowFrames > 12) {
          throw FormatException('标准帧规则 window_frames 必须在 0 到 12 之间：$id');
        }
      } else if (windowFrames != 0) {
        throw FormatException('非标准帧规则的 window_frames 必须为 0：$id');
      }
      if (threshold == null || (operator == 'abs_diff_gt' && threshold < 0)) {
        throw FormatException('动作规则 threshold 非法：$id');
      }
      if (!const {'low', 'medium', 'high'}.contains(severity)) {
        throw FormatException('动作规则 severity 非法：$id');
      }
    }
  }

  Map<String, dynamic> _readJsonObject(Archive archive, String name) {
    final decoded = jsonDecode(_readText(archive, name));
    if (decoded is Map) return Map<String, dynamic>.from(decoded);
    throw FormatException('$name 顶层必须是对象。');
  }

  List<dynamic> _readJsonList(Archive archive, String name) {
    final decoded = jsonDecode(_readText(archive, name));
    if (decoded is List) return decoded;
    throw FormatException('$name 顶层必须是数组。');
  }

  String _readText(Archive archive, String name) {
    final bytes = _readBytes(archive, name);
    if (bytes == null) throw FormatException('缺少 $name。');
    return utf8.decode(bytes);
  }

  Uint8List? _readBytes(Archive archive, String name) {
    for (final entry in archive.files) {
      if (entry.name == name) return entry.readBytes();
    }
    return null;
  }

  Map<String, dynamic> _map(Object? value) {
    return value is Map ? Map<String, dynamic>.from(value) : {};
  }

  int? _asInt(Object? value) {
    if (value is num) return value.toInt();
    return int.tryParse(value?.toString() ?? '');
  }

  double? _asDouble(Object? value) {
    if (value is num) return value.toDouble();
    return double.tryParse(value?.toString() ?? '');
  }
}
