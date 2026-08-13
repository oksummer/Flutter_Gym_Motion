import { useCallback, useEffect, useMemo, useRef, useState } from "react";
import { Diamond, Maximize2, Minus, Pause, Play, Plus, Scissors, Trash2, Undo2 } from "lucide-react";
import { loadTimelineThumbnails } from "../services/desktop";
import { useStudio } from "../state/StudioContext";
import type { Phase, PhaseKeyframe } from "../types";
import { hydratePhase, phaseEditBounds } from "../utils/phases";
import { frameAtTime, frameTimeMs } from "../utils/timing";

const PHASE_COLORS = ["#5965e8", "#714fd5", "#315fc4", "#238f70", "#56617a"];
const THUMBNAIL_COUNT = 72;
const thumbnailCache = new Map<string, string[]>();

const clamp = (value: number, minimum: number, maximum: number) => Math.max(minimum, Math.min(value, maximum));

function timeLabel(milliseconds: number) {
  const seconds = Math.max(milliseconds, 0) / 1000;
  return `${Math.floor(seconds / 60)}:${(seconds % 60).toFixed(2).padStart(5, "0")}`;
}

function useTimelineThumbnails(videoPath: string | null) {
  const [thumbnails, setThumbnails] = useState<string[]>(() => videoPath ? thumbnailCache.get(videoPath) ?? [] : []);

  useEffect(() => {
    if (!videoPath) {
      setThumbnails([]);
      return;
    }
    const cached = thumbnailCache.get(videoPath);
    if (cached) {
      setThumbnails(cached);
      return;
    }
    let cancelled = false;
    setThumbnails([]);
    void loadTimelineThumbnails(videoPath, THUMBNAIL_COUNT)
      .then((paths) => {
        thumbnailCache.set(videoPath, paths);
        if (!cancelled) setThumbnails(paths);
      })
      .catch(() => {
        if (!cancelled) setThumbnails([]);
      });
    return () => { cancelled = true; };
  }, [videoPath]);

  return thumbnails;
}

export function Timeline() {
  const {
    frames, features, phases, setPhases, removePhase, selectedPhaseId, setSelectedPhaseId,
    currentFrame, setCurrentFrame, durationMs, clipRange, setClipRange,
    videoPath, analysis, videoUrl, playing, setPlaying, commitClip, undoClip, canUndoClip, trimRunning,
  } = useStudio();
  const totalFrames = Math.max(frames.length || Math.round(durationMs / 1000 * 30), 1);
  const lastFrame = Math.max(totalFrames - 1, 0);
  const fps = totalFrames / Math.max(durationMs / 1000, 0.1);
  const sourcePath = analysis.analyzedVideoPath || videoPath;
  const thumbnails = useTimelineThumbnails(sourcePath);
  const trackRef = useRef<HTMLDivElement>(null);
  const scrubbingRef = useRef(false);
  const [zoom, setZoom] = useState(1);
  const [viewStartFrame, setViewStartFrame] = useState(0);
  const [contextMenu, setContextMenu] = useState<{ x: number; y: number; phaseId: string } | null>(null);

  const visibleSpan = Math.max(3, Math.round(Math.max(lastFrame, 1) / zoom));
  const maximumViewStart = Math.max(0, lastFrame - visibleSpan);
  const viewStart = clamp(viewStartFrame, 0, maximumViewStart);
  const viewEnd = viewStart + visibleSpan;
  const currentTimeMs = frameTimeMs(frames, currentFrame, durationMs, totalFrames);
  const toPercent = useCallback((frame: number) => (frame - viewStart) / Math.max(visibleSpan, 1) * 100, [viewStart, visibleSpan]);
  const frameFromPointer = useCallback((clientX: number, track: HTMLElement) => {
    const rect = track.getBoundingClientRect();
    const ratio = clamp((clientX - rect.left) / Math.max(rect.width, 1), 0, 1);
    return clamp(Math.round(viewStart + ratio * visibleSpan), 0, lastFrame);
  }, [lastFrame, viewStart, visibleSpan]);

  useEffect(() => {
    setViewStartFrame((value) => clamp(value, 0, maximumViewStart));
  }, [maximumViewStart]);

  useEffect(() => {
    if (!playing || zoom <= 1) return;
    if (currentFrame < viewStart || currentFrame > viewEnd) {
      setViewStartFrame(clamp(Math.round(currentFrame - visibleSpan * 0.2), 0, maximumViewStart));
    }
  }, [currentFrame, maximumViewStart, playing, viewEnd, viewStart, visibleSpan, zoom]);

  useEffect(() => {
    if (!playing || videoUrl) return;
    const timer = window.setInterval(() => setCurrentFrame((frame) => frame >= lastFrame ? 0 : frame + 1), 1000 / Math.min(Math.max(fps, 10), 30));
    return () => window.clearInterval(timer);
  }, [fps, lastFrame, playing, setCurrentFrame, videoUrl]);

  useEffect(() => {
    const close = (event: PointerEvent) => {
      if (!(event.target as Element | null)?.closest?.(".timeline-context-menu")) setContextMenu(null);
    };
    window.addEventListener("pointerdown", close);
    return () => window.removeEventListener("pointerdown", close);
  }, []);

  useEffect(() => {
    const handleDelete = (event: KeyboardEvent) => {
      const target = event.target as HTMLElement | null;
      if (target?.matches("input, textarea, select") || target?.isContentEditable) return;
      if ((event.key === "Delete" || event.key === "Backspace") && selectedPhaseId) {
        event.preventDefault();
        removePhase(selectedPhaseId);
      }
    };
    window.addEventListener("keydown", handleDelete);
    return () => window.removeEventListener("keydown", handleDelete);
  }, [removePhase, selectedPhaseId]);

  const waveform = useMemo(() => {
    const visible = features.filter((row) => row.frame_index >= viewStart && row.frame_index <= viewEnd);
    const values = visible.map((row) => Number(row.mean_knee_angle_deg ?? 0));
    const minimum = Math.min(...values, 0);
    const maximum = Math.max(...values, 1);
    return values.map((value, index) => `${index / Math.max(values.length - 1, 1) * 100},${30 - (value - minimum) / Math.max(maximum - minimum, 1) * 24}`).join(" ");
  }, [features, viewEnd, viewStart]);

  const seekFrame = (frame: number) => {
    setPlaying(false);
    setCurrentFrame(clamp(frame, 0, lastFrame));
  };

  const setZoomAround = (nextZoom: number, anchorFrame = currentFrame, anchorRatio = 0.5) => {
    const boundedZoom = clamp(nextZoom, 1, 12);
    const nextSpan = Math.max(3, Math.round(Math.max(lastFrame, 1) / boundedZoom));
    setZoom(boundedZoom);
    setViewStartFrame(clamp(Math.round(anchorFrame - nextSpan * anchorRatio), 0, Math.max(0, lastFrame - nextSpan)));
  };

  const updatePhase = (phaseId: string, values: Partial<Phase>) => {
    setPhases((items) => items.map((phase) => phase.id === phaseId ? hydratePhase({ ...phase, ...values, source: "manual" }, totalFrames, durationMs) : phase));
  };

  const startPhaseDrag = (event: React.PointerEvent, phase: Phase, kind: "move" | "start" | "end" | "keyframe", keyframeId?: string) => {
    if (event.button !== 0) return;
    event.preventDefault();
    event.stopPropagation();
    setSelectedPhaseId(phase.id);
    const track = event.currentTarget.closest(".phase-track") as HTMLElement;
    const initialX = event.clientX;
    const initial = { start: phase.start_frame, peak: phase.peak_frame, end: phase.end_frame };
    const bounds = phaseEditBounds(phases, phase.id, totalFrames);
    const initialKeyframes = phase.keyframes ?? [];
    let moved = false;
    const onMove = (moveEvent: PointerEvent) => {
      const rect = track.getBoundingClientRect();
      const delta = Math.round((moveEvent.clientX - initialX) / Math.max(rect.width, 1) * visibleSpan);
      if (delta !== 0) moved = true;
      if (kind === "move") {
        const width = initial.end - initial.start;
        const start = clamp(initial.start + delta, bounds.minimumStart, bounds.maximumEnd - width);
        const offset = start - initial.start;
        updatePhase(phase.id, {
          start_frame: start,
          peak_frame: initial.peak + offset,
          end_frame: initial.end + offset,
          keyframes: initialKeyframes.map((keyframe) => ({ ...keyframe, frame: keyframe.frame + offset })),
          peak_timestamp_ms: frameTimeMs(frames, initial.peak + offset, durationMs, totalFrames),
        });
      } else if (kind === "start") {
        updatePhase(phase.id, { start_frame: clamp(initial.start + delta, bounds.minimumStart, initial.peak) });
      } else if (kind === "end") {
        updatePhase(phase.id, { end_frame: clamp(initial.end + delta, initial.peak, bounds.maximumEnd) });
      } else {
        const current = initialKeyframes.find((keyframe) => keyframe.id === keyframeId);
        if (!current) return;
        const frame = clamp(current.frame + delta, initial.start, initial.end);
        const keyframes = initialKeyframes.map((keyframe) => keyframe.id === keyframeId
          ? { ...keyframe, frame, timestamp_ms: frameTimeMs(frames, frame, durationMs, totalFrames) }
          : keyframe);
        const primary = keyframes.find((keyframe) => keyframe.primary) ?? keyframes[0];
        updatePhase(phase.id, { keyframes, peak_frame: primary.frame, peak_timestamp_ms: primary.timestamp_ms });
        seekFrame(frame);
      }
    };
    const stop = () => {
      window.removeEventListener("pointermove", onMove);
      window.removeEventListener("pointerup", stop);
      if (!moved && kind === "move") seekFrame(phase.peak_frame);
    };
    window.addEventListener("pointermove", onMove);
    window.addEventListener("pointerup", stop);
  };

  const startTrimDrag = (event: React.PointerEvent, edge: "start" | "end") => {
    event.preventDefault();
    event.stopPropagation();
    setPlaying(false);
    const track = event.currentTarget.closest(".clip-track") as HTMLElement;
    const onMove = (moveEvent: PointerEvent) => {
      const frame = frameFromPointer(moveEvent.clientX, track);
      const time = frame === lastFrame ? durationMs : frameTimeMs(frames, frame, durationMs, totalFrames);
      if (edge === "start") setClipRange(([_, end]) => [Math.min(time, end - 1), end]);
      else setClipRange(([start]) => [start, Math.max(time, start + 1)]);
      seekFrame(frame);
    };
    const stop = () => {
      window.removeEventListener("pointermove", onMove);
      window.removeEventListener("pointerup", stop);
    };
    window.addEventListener("pointermove", onMove);
    window.addEventListener("pointerup", stop);
  };

  const clipStartFrame = frameAtTime(frames, clipRange[0], durationMs, totalFrames);
  const clipEndFrame = clipRange[1] >= durationMs ? lastFrame : frameAtTime(frames, clipRange[1], durationMs, totalFrames);
  const rulerFrames = Array.from({ length: 6 }, (_, index) => Math.round(viewStart + visibleSpan * index / 5));

  return (
    <section className="timeline-panel" onContextMenu={(event) => event.preventDefault()}>
      <div className="timeline-controls">
        <button className="icon-button active" title={playing ? "暂停" : "播放"} onClick={() => setPlaying((value) => !value)}>{playing ? <Pause size={14} /> : <Play size={14} />}</button>
        <span className="time-readout">{timeLabel(currentTimeMs)} / {timeLabel(durationMs)}</span>
        <span className="frame-readout">第 {Math.min(currentFrame + 1, totalFrames)} / {totalFrames} 帧</span>
        <div className="timeline-trim-actions">
          <button className="trim-undo-button" title="撤回上一次裁切" aria-label="撤回上一次裁切" disabled={!canUndoClip || trimRunning} onClick={undoClip}><Undo2 size={13} /></button>
          <button className="trim-commit-button" title="丢弃裁切框之外的视频与动作序列" disabled={analysis.running || trimRunning || (clipRange[0] <= 0.5 && clipRange[1] >= durationMs - 0.5)} onClick={() => void commitClip()}><Scissors size={13} />{trimRunning ? "正在裁切" : "视频裁切"}</button>
          <span className="clip-readout">{timeLabel(clipRange[0])} - {timeLabel(clipRange[1])}</span>
        </div>
        <div className="timeline-zoom">
          <button title="缩小时间线" onClick={() => setZoomAround(zoom / 1.35)} disabled={zoom <= 1}><Minus size={12} /></button>
          <input aria-label="时间线缩放" type="range" min={1} max={12} step={0.1} value={zoom} onChange={(event) => setZoomAround(Number(event.target.value))} />
          <button title="放大时间线" onClick={() => setZoomAround(zoom * 1.35)} disabled={zoom >= 12}><Plus size={12} /></button>
          <button title="适应完整时间线" onClick={() => setZoomAround(1, 0, 0)}><Maximize2 size={12} /></button>
          <b>{zoom.toFixed(1)}x</b>
        </div>
      </div>

      <div className="timeline-ruler">
        {rulerFrames.map((frame, index) => <span key={`${frame}-${index}`} style={{ left: `${index * 20}%` }}>{timeLabel(frameTimeMs(frames, frame, durationMs, totalFrames))}</span>)}
      </div>

      <div
        ref={trackRef}
        className={`clip-track ${thumbnails.length ? "has-thumbnails" : "is-loading"}`}
        onWheel={(event) => {
          event.preventDefault();
          const rect = event.currentTarget.getBoundingClientRect();
          if (event.ctrlKey) {
            const ratio = clamp((event.clientX - rect.left) / Math.max(rect.width, 1), 0, 1);
            const anchor = Math.round(viewStart + ratio * visibleSpan);
            setZoomAround(zoom * (event.deltaY < 0 ? 1.2 : 1 / 1.2), anchor, ratio);
          } else {
            const delta = Math.sign(event.deltaY || event.deltaX) * Math.max(1, Math.round(visibleSpan * 0.08));
            setViewStartFrame((value) => clamp(value + delta, 0, maximumViewStart));
          }
        }}
        onPointerDown={(event) => {
          if (event.button !== 0 || (event.target as HTMLElement).closest(".trim-handle")) return;
          scrubbingRef.current = true;
          event.currentTarget.setPointerCapture(event.pointerId);
          seekFrame(frameFromPointer(event.clientX, event.currentTarget));
        }}
        onPointerMove={(event) => {
          if (scrubbingRef.current) seekFrame(frameFromPointer(event.clientX, event.currentTarget));
        }}
        onPointerUp={(event) => {
          scrubbingRef.current = false;
          if (event.currentTarget.hasPointerCapture(event.pointerId)) event.currentTarget.releasePointerCapture(event.pointerId);
        }}
        onPointerCancel={() => { scrubbingRef.current = false; }}
        onLostPointerCapture={() => { scrubbingRef.current = false; }}
      >
        <div className="filmstrip" aria-hidden="true">
          {thumbnails.map((thumbnail, index) => {
            const start = index / thumbnails.length * totalFrames;
            const end = (index + 1) / thumbnails.length * totalFrames;
            return <img key={`${thumbnail}-${index}`} src={thumbnail} alt="" draggable={false} style={{ left: `${toPercent(start)}%`, width: `${(end - start) / visibleSpan * 100 + 0.15}%` }} />;
          })}
        </div>
        <div className="clip-mask before" style={{ right: `${100 - toPercent(clipStartFrame)}%` }} />
        <div className="clip-mask after" style={{ left: `${toPercent(clipEndFrame)}%` }} />
        <div className="clip-selection" style={{ left: `${toPercent(clipStartFrame)}%`, right: `${100 - toPercent(clipEndFrame)}%` }} />
        <button className="trim-handle start" title="拖动裁切起点" style={{ left: `${toPercent(clipStartFrame)}%` }} onPointerDown={(event) => startTrimDrag(event, "start")} />
        <button className="trim-handle end" title="拖动裁切终点" style={{ left: `${toPercent(clipEndFrame)}%` }} onPointerDown={(event) => startTrimDrag(event, "end")} />
        <div className="timeline-playhead" style={{ left: `${toPercent(currentFrame)}%` }}><i /></div>
      </div>

      <div
        className="phase-track"
        onPointerDown={(event) => {
          if (event.button === 0 && event.target === event.currentTarget) seekFrame(frameFromPointer(event.clientX, event.currentTarget));
        }}
      >
        <div className="playhead" style={{ left: `${toPercent(currentFrame)}%` }} />
        {phases.map((phase, index) => (
          <button
            key={phase.id}
            className={`phase-block ${selectedPhaseId === phase.id ? "selected" : ""}`}
            style={{ left: `${toPercent(phase.start_frame)}%`, width: `${(phase.end_frame - phase.start_frame) / visibleSpan * 100}%`, background: PHASE_COLORS[index % PHASE_COLORS.length] }}
            onPointerDown={(event) => startPhaseDrag(event, phase, "move")}
            onContextMenu={(event) => {
              event.preventDefault();
              event.stopPropagation();
              setSelectedPhaseId(phase.id);
              seekFrame(frameFromPointer(event.clientX, event.currentTarget.closest(".phase-track") as HTMLElement));
              setContextMenu({ x: event.clientX, y: event.clientY, phaseId: phase.id });
            }}
          >
            <span>{phase.label}</span>
            <i className="phase-edge start" title="调整阶段起点" onPointerDown={(event) => startPhaseDrag(event, phase, "start")} />
            {(phase.keyframes ?? []).map((keyframe) => <i key={keyframe.id} className={`phase-keyframe ${keyframe.primary ? "primary" : ""}`} title={`${keyframe.label}${keyframe.primary ? "（主标准帧）" : ""}`} style={{ left: `${(keyframe.frame - phase.start_frame) / Math.max(phase.end_frame - phase.start_frame, 1) * 100}%` }} onPointerDown={(event) => startPhaseDrag(event, phase, "keyframe", keyframe.id)}><Diamond size={9} fill="currentColor" /></i>)}
            <i className="phase-edge end" title="调整阶段终点" onPointerDown={(event) => startPhaseDrag(event, phase, "end")} />
          </button>
        ))}
      </div>

      <svg className="feature-wave" viewBox="0 0 100 32" preserveAspectRatio="none" aria-label="膝关节角度波形">
        <polyline points={waveform} fill="none" stroke="#35d6a0" strokeWidth="0.7" />
      </svg>
      <div className="timeline-scrollbar">
        <input aria-label="平移时间线" type="range" min={0} max={Math.max(maximumViewStart, 1)} value={viewStart} disabled={maximumViewStart === 0} onChange={(event) => setViewStartFrame(Number(event.target.value))} />
      </div>

      {contextMenu ? <div className="timeline-context-menu" style={{ left: contextMenu.x, top: contextMenu.y }}>
        <button onClick={() => {
          const phase = phases.find((item) => item.id === contextMenu.phaseId);
          if (phase) {
            const frame = clamp(currentFrame, phase.start_frame, phase.end_frame);
            const keyframes: PhaseKeyframe[] = [...(phase.keyframes ?? []), {
              id: `${phase.id}_key_${Date.now()}`,
              label: `标准帧 ${(phase.keyframes?.length ?? 0) + 1}`,
              frame,
              timestamp_ms: frameTimeMs(frames, frame, durationMs, totalFrames),
              primary: !(phase.keyframes?.length),
            }];
            updatePhase(phase.id, { keyframes });
          }
          setContextMenu(null);
        }}><Diamond size={13} />添加当前帧为标准帧</button>
        <button className="danger" onClick={() => { removePhase(contextMenu.phaseId); setContextMenu(null); }}><Trash2 size={13} />删除阶段</button>
      </div> : null}
    </section>
  );
}
