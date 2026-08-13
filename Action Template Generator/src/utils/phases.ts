import type { Phase, PhaseKeyframe } from "../types";

const clamp = (value: number, minimum: number, maximum: number) => Math.max(minimum, Math.min(value, maximum));

function timestampForFrame(frame: number, totalFrames: number, durationMs: number) {
  return Math.round(frame / Math.max(totalFrames - 1, 1) * durationMs);
}

export function hydratePhase(phase: Phase, totalFrames: number, durationMs: number): Phase {
  const lastFrame = Math.max(totalFrames - 1, 0);
  const start = clamp(phase.start_frame, 0, lastFrame);
  const end = clamp(phase.end_frame, start, lastFrame);
  const legacyPeak = clamp(phase.peak_frame, start, end);
  const sourceKeyframes: PhaseKeyframe[] = phase.keyframes?.length
    ? phase.keyframes
    : [{
      id: `${phase.id}_key_1`,
      label: phase.label || "标准帧",
      frame: legacyPeak,
      timestamp_ms: timestampForFrame(legacyPeak, totalFrames, durationMs),
      primary: true,
    }];
  let primaryIndex = sourceKeyframes.findIndex((keyframe) => keyframe.primary);
  if (primaryIndex < 0) primaryIndex = 0;
  const keyframes = sourceKeyframes
    .map((keyframe, index) => {
      const frame = clamp(Number(keyframe.frame), start, end);
      return {
        ...keyframe,
        id: keyframe.id || `${phase.id}_key_${index + 1}`,
        label: keyframe.label || `标准帧 ${index + 1}`,
        frame,
        timestamp_ms: timestampForFrame(frame, totalFrames, durationMs),
        primary: index === primaryIndex,
      };
    })
    .sort((left, right) => left.frame - right.frame);
  const primary = keyframes.find((keyframe) => keyframe.primary) ?? keyframes[0];
  return {
    ...phase,
    start_frame: start,
    end_frame: end,
    peak_frame: primary.frame,
    peak_timestamp_ms: primary.timestamp_ms,
    keyframes,
  };
}

export function normalizeNonOverlappingPhases(phases: Phase[], totalFrames: number, durationMs: number) {
  const lastFrame = Math.max(totalFrames - 1, 0);
  const sorted = [...phases].sort((left, right) => left.peak_frame - right.peak_frame);
  return sorted.map((phase, index) => {
    const previousPeak = sorted[index - 1]?.peak_frame;
    const nextPeak = sorted[index + 1]?.peak_frame;
    const lower = previousPeak === undefined ? 0 : Math.floor((previousPeak + phase.peak_frame) / 2) + 1;
    const upper = nextPeak === undefined ? lastFrame : Math.floor((phase.peak_frame + nextPeak) / 2);
    const peak = clamp(phase.peak_frame, lower, Math.max(lower, upper));
    return hydratePhase({
      ...phase,
      start_frame: clamp(phase.start_frame, lower, peak),
      peak_frame: peak,
      end_frame: clamp(phase.end_frame, peak, Math.max(peak, upper)),
    }, totalFrames, durationMs);
  });
}

export function phaseEditBounds(phases: Phase[], phaseId: string, totalFrames: number) {
  const sorted = [...phases].sort((left, right) => left.start_frame - right.start_frame);
  const index = sorted.findIndex((phase) => phase.id === phaseId);
  return {
    minimumStart: index > 0 ? sorted[index - 1].end_frame + 1 : 0,
    maximumEnd: index >= 0 && index < sorted.length - 1 ? sorted[index + 1].start_frame - 1 : Math.max(totalFrames - 1, 0),
  };
}

export function findAvailablePhaseRange(phases: Phase[], totalFrames: number, preferredFrame: number, desiredLength = 9) {
  const sorted = [...phases].sort((left, right) => left.start_frame - right.start_frame);
  const gaps: Array<{ start: number; end: number }> = [];
  let cursor = 0;
  for (const phase of sorted) {
    if (phase.start_frame > cursor) gaps.push({ start: cursor, end: phase.start_frame - 1 });
    cursor = Math.max(cursor, phase.end_frame + 1);
  }
  if (cursor < totalFrames) gaps.push({ start: cursor, end: totalFrames - 1 });
  if (!gaps.length) return null;
  const gap = gaps.reduce((best, candidate) => {
    const bestDistance = Math.abs(clamp(preferredFrame, best.start, best.end) - preferredFrame);
    const candidateDistance = Math.abs(clamp(preferredFrame, candidate.start, candidate.end) - preferredFrame);
    return candidateDistance < bestDistance ? candidate : best;
  });
  const length = Math.min(desiredLength, gap.end - gap.start + 1);
  const start = clamp(preferredFrame - Math.floor(length / 2), gap.start, gap.end - length + 1);
  return { start, end: start + length - 1, peak: clamp(preferredFrame, start, start + length - 1) };
}
