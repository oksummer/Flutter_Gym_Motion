import 'dart:convert';

import 'package:archive/archive.dart';
import 'package:flutter/services.dart';

import '../models/motion_template.dart';

class TemplateBundleService {
  static const defaultTemplateAsset = 'assets/templates/开合跳.mb';

  Future<MotionTemplate> loadDefaultTemplate() async {
    final data = await rootBundle.load(defaultTemplateAsset);
    return loadFromBytes(data.buffer.asUint8List(), sourceName: '默认开合跳模板');
  }

  MotionTemplate loadFromBytes(Uint8List bytes, {required String sourceName}) {
    final archive = ZipDecoder().decodeBytes(bytes);
    final metadata = _readJsonObject(archive, 'metadata.json');
    final sequenceData = _ensureFeatureSequence(
      _readJsonObject(archive, 'sequence.json'),
    );
    final qualityReport = _readJsonObject(archive, 'quality_report.json');
    final knowledgeBase = _readText(archive, 'KB.md');
    final videoBytes =
        _readBytes(archive, 'video.mp4') ??
        _readFirstByExtension(archive, const ['.mp4', '.mov', '.m4v']);
    final ruleRows = _readJsonList(archive, 'knowledge_rules.json');
    final rules = ruleRows
        .whereType<Map>()
        .map((row) => KnowledgeRule.fromJson(Map<String, dynamic>.from(row)))
        .toList(growable: false);

    return MotionTemplate.fromBundleData(
      metadata: metadata,
      sequenceData: sequenceData,
      knowledgeRules: rules,
      knowledgeBase: knowledgeBase,
      qualityReport: qualityReport,
      sourceName: sourceName,
      videoBytes: videoBytes,
    );
  }

  Map<String, dynamic> _ensureFeatureSequence(Map<String, dynamic> data) {
    if (data['feature_sequence'] is List) return data;
    final rawSequence = data['sequence'];
    if (rawSequence is! List) return data;
    final features = <Map<String, dynamic>>[];
    for (var index = 0; index < rawSequence.length; index += 2) {
      final frame = rawSequence[index];
      if (frame is! Map) continue;
      final row = _featureFromRawFrame(Map<String, dynamic>.from(frame), index);
      if (row != null) features.add(row);
    }
    return {
      ...data,
      'feature_sequence': features,
      'feature_schema': {
        'version': 'runtime-fallback',
        'sampling_fps': 15,
        'coordinate_source': 'world_keypoints/keypoints',
      },
    };
  }

  Map<String, dynamic>? _featureFromRawFrame(
    Map<String, dynamic> frame,
    int frameIndex,
  ) {
    final points = frame['world_keypoints'] ?? frame['keypoints'];
    if (points is! List || points.length < 29) return null;
    Map<String, dynamic> p(int index) =>
        Map<String, dynamic>.from(points[index] as Map);

    final ls = p(11);
    final rs = p(12);
    final le = p(13);
    final re = p(14);
    final lw = p(15);
    final rw = p(16);
    final lh = p(23);
    final rh = p(24);
    final lk = p(25);
    final rk = p(26);
    final la = p(27);
    final ra = p(28);
    final shoulderWidth = distance3(
      _d(ls, 'x'),
      _d(ls, 'y'),
      _d(ls, 'z'),
      _d(rs, 'x'),
      _d(rs, 'y'),
      _d(rs, 'z'),
    );
    final hipWidth = distance3(
      _d(lh, 'x'),
      _d(lh, 'y'),
      _d(lh, 'z'),
      _d(rh, 'x'),
      _d(rh, 'y'),
      _d(rh, 'z'),
    );
    final scale = [shoulderWidth, hipWidth, 0.0001].reduce((a, b) {
      return a > b ? a : b;
    });
    final shoulderCenter = (
      x: (_d(ls, 'x') + _d(rs, 'x')) / 2,
      y: (_d(ls, 'y') + _d(rs, 'y')) / 2,
      z: (_d(ls, 'z') + _d(rs, 'z')) / 2,
    );
    final hipCenter = (
      x: (_d(lh, 'x') + _d(rh, 'x')) / 2,
      y: (_d(lh, 'y') + _d(rh, 'y')) / 2,
      z: (_d(lh, 'z') + _d(rh, 'z')) / 2,
    );
    final wristCenter = (
      x: (_d(lw, 'x') + _d(rw, 'x')) / 2,
      y: (_d(lw, 'y') + _d(rw, 'y')) / 2,
      z: (_d(lw, 'z') + _d(rw, 'z')) / 2,
    );
    final ankleCenter = (
      x: (_d(la, 'x') + _d(ra, 'x')) / 2,
      y: (_d(la, 'y') + _d(ra, 'y')) / 2,
      z: (_d(la, 'z') + _d(ra, 'z')) / 2,
    );
    final leftHandLateral = (_d(lw, 'x') - shoulderCenter.x).abs() / scale;
    final rightHandLateral = (_d(rw, 'x') - shoulderCenter.x).abs() / scale;
    final leftFootLateral = (_d(la, 'x') - hipCenter.x).abs() / scale;
    final rightFootLateral = (_d(ra, 'x') - hipCenter.x).abs() / scale;
    final timestamp = frame['timestamp_ms'];

    return {
      'frame_index': frameIndex,
      'timestamp_ms': timestamp is num ? timestamp.toInt() : 0,
      'foot_width_norm':
          distance3(
            _d(la, 'x'),
            _d(la, 'y'),
            _d(la, 'z'),
            _d(ra, 'x'),
            _d(ra, 'y'),
            _d(ra, 'z'),
          ) /
          scale,
      'hand_width_norm':
          distance3(
            _d(lw, 'x'),
            _d(lw, 'y'),
            _d(lw, 'z'),
            _d(rw, 'x'),
            _d(rw, 'y'),
            _d(rw, 'z'),
          ) /
          scale,
      'wrist_above_shoulder_norm': (shoulderCenter.y - wristCenter.y) / scale,
      'ankle_to_hip_vertical_norm': (ankleCenter.y - hipCenter.y) / scale,
      'shoulder_level_error_norm': (_d(ls, 'y') - _d(rs, 'y')).abs() / scale,
      'hip_level_error_norm': (_d(lh, 'y') - _d(rh, 'y')).abs() / scale,
      'left_knee_angle_deg': angleDeg(_pt(lh), _pt(lk), _pt(la)),
      'right_knee_angle_deg': angleDeg(_pt(rh), _pt(rk), _pt(ra)),
      'left_elbow_angle_deg': angleDeg(_pt(ls), _pt(le), _pt(lw)),
      'right_elbow_angle_deg': angleDeg(_pt(rs), _pt(re), _pt(rw)),
      'arm_symmetry_error_norm': (leftHandLateral - rightHandLateral).abs(),
      'leg_symmetry_error_norm': (leftFootLateral - rightFootLateral).abs(),
    };
  }

  double _d(Map<String, dynamic> point, String key) {
    final value = point[key];
    return value is num ? value.toDouble() : 0;
  }

  ({double x, double y, double z}) _pt(Map<String, dynamic> point) {
    return (x: _d(point, 'x'), y: _d(point, 'y'), z: _d(point, 'z'));
  }

  Map<String, dynamic> _readJsonObject(Archive archive, String name) {
    final text = _readText(archive, name);
    if (text.isEmpty) return {};
    final decoded = jsonDecode(text);
    if (decoded is Map) return Map<String, dynamic>.from(decoded);
    return {};
  }

  List<dynamic> _readJsonList(Archive archive, String name) {
    final text = _readText(archive, name);
    if (text.isEmpty) return const [];
    final decoded = jsonDecode(text);
    return decoded is List ? decoded : const [];
  }

  String _readText(Archive archive, String name) {
    final bytes = _readBytes(archive, name);
    if (bytes == null) return '';
    return utf8.decode(bytes);
  }

  Uint8List? _readBytes(Archive archive, String name) {
    final normalizedName = name.toLowerCase();
    ArchiveFile? file;
    for (final entry in archive.files) {
      if (entry.name.toLowerCase() == normalizedName) {
        file = entry;
        break;
      }
    }
    if (file == null) return null;
    final bytes = file.readBytes();
    return bytes;
  }

  Uint8List? _readFirstByExtension(Archive archive, List<String> extensions) {
    for (final entry in archive.files) {
      final name = entry.name.toLowerCase();
      if (extensions.any(name.endsWith)) {
        return entry.readBytes();
      }
    }
    return null;
  }
}
