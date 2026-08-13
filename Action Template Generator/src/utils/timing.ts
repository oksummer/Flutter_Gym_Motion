import type { PoseFrame } from "../types";

export function frameTimeMs(frames: PoseFrame[], frameIndex: number, durationMs: number, fallbackTotalFrames = frames.length) {
  if (!frames.length) return frameIndex / Math.max(fallbackTotalFrames - 1, 1) * durationMs;
  const frame = frames[Math.max(0, Math.min(frameIndex, frames.length - 1))];
  if (Number.isFinite(frame?.timestamp_ms)) return frame.timestamp_ms;
  return frameIndex / Math.max(frames.length - 1, 1) * durationMs;
}

export function frameAtTime(frames: PoseFrame[], timeMs: number, durationMs: number, fallbackTotalFrames = frames.length) {
  if (frames.length <= 1) {
    return Math.max(0, Math.min(Math.round(timeMs / Math.max(durationMs, 1) * Math.max(fallbackTotalFrames - 1, 0)), Math.max(fallbackTotalFrames - 1, 0)));
  }
  if (!frames.some((frame) => Number.isFinite(frame.timestamp_ms))) {
    return Math.max(0, Math.min(Math.round(timeMs / Math.max(durationMs, 1) * (frames.length - 1)), frames.length - 1));
  }

  let low = 0;
  let high = frames.length - 1;
  while (low < high) {
    const middle = Math.floor((low + high) / 2);
    if (frames[middle].timestamp_ms < timeMs) low = middle + 1;
    else high = middle;
  }
  if (low === 0) return 0;
  const previous = low - 1;
  return Math.abs(frames[low].timestamp_ms - timeMs) < Math.abs(frames[previous].timestamp_ms - timeMs)
    ? low
    : previous;
}
