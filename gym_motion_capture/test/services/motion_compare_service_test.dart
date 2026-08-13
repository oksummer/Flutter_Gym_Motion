import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:gym_motion_capture/models/motion_template.dart';
import 'package:gym_motion_capture/services/motion_compare_service.dart';
import 'package:gym_motion_capture/services/template_bundle_service.dart';

void main() {
  test('default bundle uses validated manual phases and rules', () {
    final bytes = File('assets/templates/开合跳.mb').readAsBytesSync();
    final template = TemplateBundleService().loadFromBytes(
      bytes,
      sourceName: '开合跳.mb',
    );

    expect(template.templatePhases, isNotEmpty);
    expect(
      template.templatePhases.map((phase) => phase.category),
      containsAll(<String>['open', 'close']),
    );
    expect(
      template.knowledgeRules.map((rule) => rule.scope),
      containsAll(<String>['keyframe', 'action']),
    );
  });

  test('only rules for the matched manual phase are triggered', () {
    final template = MotionTemplate(
      title: 'Manual template',
      actionType: 'manual_action',
      description: '',
      fps: 30,
      recommendedSamplingFps: 15,
      featureSequence: const [
        MotionFeatureFrame(
          frameIndex: 5,
          timestampMs: 166,
          values: {
            'foot_width_norm': 0,
            'hand_width_norm': 0,
            'wrist_above_shoulder_norm': 0,
            'shoulder_level_error_norm': 0,
            'arm_symmetry_error_norm': 0,
            'leg_symmetry_error_norm': 0,
            'mean_knee_angle_deg': 85,
          },
        ),
      ],
      templatePhases: const [
        MotionPhase(
          id: 'cycle_1_open',
          label: 'Open',
          category: 'open',
          startFrame: 0,
          peakFrame: 5,
          endFrame: 10,
          peakTimestampMs: 166,
        ),
      ],
      poseSequence: const [],
      knowledgeRules: const [
        KnowledgeRule(
          id: 'open_rule',
          metric: 'mean_knee_angle_deg',
          scope: 'phase',
          phaseId: 'cycle_1_open',
          keyframeId: null,
          windowFrames: 0,
          operator: 'gt',
          threshold: 95,
          severity: 'medium',
          message: 'OPEN_RULE',
        ),
        KnowledgeRule(
          id: 'close_rule',
          metric: 'mean_knee_angle_deg',
          scope: 'phase',
          phaseId: 'cycle_1_close',
          keyframeId: null,
          windowFrames: 0,
          operator: 'gt',
          threshold: 95,
          severity: 'medium',
          message: 'CLOSE_RULE',
        ),
      ],
      knowledgeBase: '# Manual template',
      qualityReport: const {'valid': true},
      sourceName: 'test.mb',
      videoBytes: null,
    );
    const current = MotionFeatureFrame(
      timestampMs: 0,
      values: {
        'foot_width_norm': 1,
        'hand_width_norm': 1,
        'wrist_above_shoulder_norm': 1,
        'shoulder_level_error_norm': 1,
        'arm_symmetry_error_norm': 1,
        'leg_symmetry_error_norm': 1,
        'mean_knee_angle_deg': 100,
      },
    );

    final result = MotionCompareService().compare(
      current: current,
      template: template,
    );

    expect(result.phaseLabel, 'Open');
    expect(result.suggestions, contains('OPEN_RULE'));
    expect(result.suggestions, isNot(contains('CLOSE_RULE')));
  });

  test('keyframe rule only applies inside its aligned frame window', () {
    MotionTemplate buildTemplate(int keyframeFrame) => MotionTemplate(
      title: 'Keyframe template',
      actionType: 'manual_action',
      description: '',
      fps: 30,
      recommendedSamplingFps: 15,
      featureSequence: const [
        MotionFeatureFrame(
          frameIndex: 5,
          timestampMs: 166,
          values: {'mean_knee_angle_deg': 85},
        ),
      ],
      templatePhases: [
        MotionPhase(
          id: 'phase_1',
          label: 'Phase',
          category: 'phase',
          startFrame: 0,
          peakFrame: keyframeFrame,
          endFrame: 10,
          peakTimestampMs: 166,
          keyframes: [
            MotionPhaseKeyframe(
              id: 'key_1',
              label: 'Target',
              frame: keyframeFrame,
              timestampMs: 166,
              primary: true,
            ),
          ],
        ),
      ],
      poseSequence: const [],
      knowledgeRules: const [
        KnowledgeRule(
          id: 'key_rule',
          metric: 'mean_knee_angle_deg',
          scope: 'keyframe',
          phaseId: 'phase_1',
          keyframeId: 'key_1',
          windowFrames: 1,
          operator: 'gt',
          threshold: 95,
          severity: 'medium',
          message: 'KEYFRAME_RULE',
        ),
      ],
      knowledgeBase: '',
      qualityReport: const {'valid': true},
      sourceName: 'test.mb',
      videoBytes: null,
    );
    const current = MotionFeatureFrame(
      timestampMs: 0,
      values: {'mean_knee_angle_deg': 100},
    );

    final inside = MotionCompareService().compare(
      current: current,
      template: buildTemplate(5),
    );
    final outside = MotionCompareService().compare(
      current: current,
      template: buildTemplate(9),
    );

    expect(inside.suggestions, contains('KEYFRAME_RULE'));
    expect(outside.suggestions, isNot(contains('KEYFRAME_RULE')));
  });
}
