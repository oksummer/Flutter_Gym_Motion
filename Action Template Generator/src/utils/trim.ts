import type { AnalysisPayload, FeedbackRule, Phase, PoseFrame, FeatureRow } from "../types";

const clamp = (value: number, minimum: number, maximum: number) => Math.max(minimum, Math.min(value, maximum));

function remapRows(rows: FeatureRow[], startFrame: number, endFrameExclusive: number, fps: number) {
  return rows
    .filter((row) => row.frame_index >= startFrame && row.frame_index < endFrameExclusive)
    .map((row) => {
      const frameIndex = row.frame_index - startFrame;
      return { ...row, frame_index: frameIndex, timestamp_ms: Math.round(frameIndex / fps * 1000) };
    });
}

function remapFrames(frames: PoseFrame[], startFrame: number, endFrameExclusive: number, fps: number) {
  return frames.slice(startFrame, endFrameExclusive).map((frame, frameIndex) => ({
    ...frame,
    frame_index: frameIndex,
    timestamp_ms: Math.round(frameIndex / fps * 1000),
  }));
}

function remapPhases(phases: Phase[], startFrame: number, endFrameExclusive: number, fps: number) {
  return phases.flatMap((phase): Phase[] => {
    if (phase.end_frame < startFrame || phase.start_frame >= endFrameExclusive) return [];
    const keyframes = (phase.keyframes ?? [])
      .filter((keyframe) => keyframe.frame >= startFrame && keyframe.frame < endFrameExclusive)
      .map((keyframe) => {
        const frame = keyframe.frame - startFrame;
        return { ...keyframe, frame, timestamp_ms: Math.round(frame / fps * 1000), primary: false };
      });
    if (!keyframes.length) return [];
    const originalPrimary = phase.keyframes?.find((keyframe) => keyframe.primary);
    const primaryIndex = Math.max(0, keyframes.findIndex((keyframe) => keyframe.id === originalPrimary?.id));
    keyframes[primaryIndex] = { ...keyframes[primaryIndex], primary: true };
    const primary = keyframes[primaryIndex];
    return [{
      ...phase,
      start_frame: Math.max(phase.start_frame, startFrame) - startFrame,
      peak_frame: primary.frame,
      end_frame: Math.min(phase.end_frame, endFrameExclusive - 1) - startFrame,
      peak_timestamp_ms: primary.timestamp_ms,
      keyframes,
      source: "manual",
    }];
  });
}

function remapRules(rules: FeedbackRule[], phases: Phase[]) {
  const phaseIds = new Set(phases.map((phase) => phase.id));
  const keyframeIds = new Set(phases.flatMap((phase) => phase.keyframes?.map((keyframe) => keyframe.id) ?? []));
  return rules.filter((rule) => {
    if (rule.scope === "action") return true;
    if (!rule.phase_id || !phaseIds.has(rule.phase_id)) return false;
    return rule.scope !== "keyframe" || Boolean(rule.keyframe_id && keyframeIds.has(rule.keyframe_id));
  });
}

export type TrimmedAnalysis = {
  payload: AnalysisPayload;
  phases: Phase[];
  rules: FeedbackRule[];
  durationMs: number;
  currentFrame: number;
};

export function trimAnalysis(
  payload: AnalysisPayload,
  phases: Phase[],
  rules: FeedbackRule[],
  currentFrame: number,
  clipStartMs: number,
  clipEndMs: number,
): TrimmedAnalysis {
  const fps = Math.max(Number(payload.metadata.fps) || 30, 1);
  const totalFrames = payload.sequence.length;
  const sourceDurationMs = totalFrames / fps * 1000;
  const startMs = clamp(clipStartMs, 0, sourceDurationMs);
  const endMs = clamp(clipEndMs, startMs, sourceDurationMs);
  const startFrame = clamp(Math.ceil(startMs / 1000 * fps - 1e-7), 0, Math.max(totalFrames - 1, 0));
  const endFrameExclusive = endMs >= sourceDurationMs
    ? totalFrames
    : clamp(Math.ceil(endMs / 1000 * fps - 1e-7), startFrame + 1, totalFrames);
  const sequence = remapFrames(payload.sequence, startFrame, endFrameExclusive, fps);
  const durationMs = Math.round(sequence.length / fps * 1000);
  const nextPhases = remapPhases(phases, startFrame, endFrameExclusive, fps);
  const nextRules = remapRules(rules, nextPhases);
  const fullFeatures = remapRows(payload.feature_sequence_full_fps, startFrame, endFrameExclusive, fps);
  const sampledFeatures = remapRows(payload.feature_sequence, startFrame, endFrameExclusive, fps);
  const validFrames = sequence.filter((frame) => frame.detection_valid).length;

  return {
    payload: {
      ...payload,
      metadata: {
        ...payload.metadata,
        total_frames: sequence.length,
        valid_frames: validFrames,
        clip_start_ms: 0,
        clip_end_ms: durationMs,
        source_clip_offset_ms: Number(payload.metadata.source_clip_offset_ms ?? 0) + startMs,
      },
      sequence,
      feature_sequence: sampledFeatures,
      feature_sequence_full_fps: fullFeatures,
      template_phases: nextPhases,
      quality_report: {
        ...payload.quality_report,
        valid_frame_ratio: validFrames / Math.max(sequence.length, 1),
      },
    },
    phases: nextPhases,
    rules: nextRules,
    durationMs,
    currentFrame: clamp(currentFrame - startFrame, 0, Math.max(sequence.length - 1, 0)),
  };
}
