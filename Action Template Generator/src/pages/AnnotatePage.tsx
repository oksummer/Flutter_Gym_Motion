import { useEffect, useState, type WheelEvent } from "react";
import { Diamond, Flag, Plus, Sparkles, Trash2 } from "lucide-react";
import { PaneResizer, storedPaneSize } from "../components/PaneResizer";
import { PoseViewport } from "../components/PoseViewport";
import { Timeline } from "../components/Timeline";
import { FEATURE_LABELS } from "../data/defaults";
import { useStudio } from "../state/StudioContext";
import { findAvailablePhaseRange, hydratePhase, phaseEditBounds } from "../utils/phases";

function scrollTabsWithWheel(event: WheelEvent<HTMLDivElement>) {
  const row = event.currentTarget;
  if (row.scrollWidth <= row.clientWidth) return;
  const movement = Math.abs(event.deltaX) > Math.abs(event.deltaY) ? event.deltaX : event.deltaY;
  if (!movement) return;
  row.scrollLeft += movement;
  event.preventDefault();
  event.stopPropagation();
}

export function AnnotatePage() {
  const [timelineHeight, setTimelineHeight] = useState(() => {
    const saved = Number(localStorage.getItem("studio.timelineHeight"));
    return Number.isFinite(saved) && saved >= 220 ? saved : 270;
  });
  const [inspectorWidth, setInspectorWidth] = useState(() => storedPaneSize("studio.annotateInspectorWidth", 370));
  const [selectedKeyframeId, setSelectedKeyframeId] = useState<string | null>(null);
  const { phases, setPhases, removePhase, selectedPhaseId, setSelectedPhaseId, rules, setRules, currentFrame, frames, durationMs } = useStudio();
  const totalFrames = Math.max(frames.length || Math.round(durationMs / 1000 * 30), 1);
  const selected = phases.find((phase) => phase.id === selectedPhaseId) || phases[0];
  const selectedKeyframe = selected?.keyframes?.find((keyframe) => keyframe.id === selectedKeyframeId) ?? selected?.keyframes?.[0];
  const bounds = selected ? phaseEditBounds(phases, selected.id, totalFrames) : { minimumStart: 0, maximumEnd: totalFrames - 1 };

  useEffect(() => {
    setSelectedKeyframeId(selected?.keyframes?.find((keyframe) => keyframe.primary)?.id ?? selected?.keyframes?.[0]?.id ?? null);
  }, [selected?.id]);

  const update = (values: Partial<typeof selected>) => selected && setPhases((items) => items.map((phase) => phase.id === selected.id ? hydratePhase({ ...phase, ...values, source: "manual" }, totalFrames, durationMs) : phase));
  const addPhase = () => {
    const range = findAvailablePhaseRange(phases, totalFrames, currentFrame);
    if (!range) return;
    const id = `manual_${Date.now()}`;
    const keyframeId = `${id}_key_1`;
    const phase = hydratePhase({ id, label: "新阶段", category: "custom", start_frame: range.start, peak_frame: range.peak, end_frame: range.end, peak_timestamp_ms: 0, keyframes: [{ id: keyframeId, label: "标准帧 1", frame: range.peak, timestamp_ms: 0, primary: true }], source: "manual" as const }, totalFrames, durationMs);
    setPhases((items) => [...items, phase]);
    setSelectedPhaseId(id);
    setSelectedKeyframeId(keyframeId);
  };

  const addKeyframe = () => {
    if (!selected) return;
    const id = `${selected.id}_key_${Date.now()}`;
    const keyframes = [...(selected.keyframes ?? []), { id, label: `标准帧 ${(selected.keyframes?.length ?? 0) + 1}`, frame: Math.max(selected.start_frame, Math.min(currentFrame, selected.end_frame)), timestamp_ms: 0, primary: !(selected.keyframes?.length) }];
    update({ keyframes });
    setSelectedKeyframeId(id);
  };

  const updateKeyframe = (values: Partial<NonNullable<typeof selectedKeyframe>>) => {
    if (!selected || !selectedKeyframe) return;
    const keyframes = (selected.keyframes ?? []).map((keyframe) => keyframe.id === selectedKeyframe.id ? { ...keyframe, ...values } : values.primary ? { ...keyframe, primary: false } : keyframe);
    update({ keyframes });
  };

  const deleteKeyframe = () => {
    if (!selected || !selectedKeyframe || (selected.keyframes?.length ?? 0) <= 1) return;
    const removedPrimary = selectedKeyframe.primary;
    const keyframes = (selected.keyframes ?? []).filter((keyframe) => keyframe.id !== selectedKeyframe.id);
    if (removedPrimary && keyframes[0]) keyframes[0] = { ...keyframes[0], primary: true };
    update({ keyframes });
    setRules((items) => items.map((rule) => rule.keyframe_id === selectedKeyframe.id ? { ...rule, keyframe_id: keyframes[0]?.id ?? null } : rule));
    setSelectedKeyframeId(keyframes[0]?.id ?? null);
  };
  return (
    <main className="workspace annotate-workspace" style={{ gridTemplateColumns: `minmax(520px, 1fr) 7px clamp(300px, ${inspectorWidth}px, calc(100% - 527px))` }}>
      <div className="workspace-main resizable-timeline" style={{ gridTemplateRows: `minmax(220px, 1fr) 8px ${timelineHeight}px` }}>
        <PoseViewport />
        <PaneResizer orientation="horizontal" value={timelineHeight} defaultValue={270} minimum={220} maximum={(handle) => (handle.parentElement?.clientHeight ?? window.innerHeight) - 220} direction={-1} storageKey="studio.timelineHeight" label="调整动作标注时间线高度" onChange={setTimelineHeight} />
        <Timeline />
      </div>
      <PaneResizer orientation="vertical" value={inspectorWidth} defaultValue={370} minimum={300} maximum={(handle) => (handle.parentElement?.clientWidth ?? window.innerWidth) - 527} direction={-1} storageKey="studio.annotateInspectorWidth" label="调整动作标注编辑栏宽度" onChange={setInspectorWidth} />
      <aside className="inspector">
        <div className="inspector-heading"><div><h1>动作标注</h1><p>定义关键阶段范围与阶段内标准帧</p></div><div className="inspector-actions"><button className="icon-button danger-icon" title="删除当前阶段" disabled={!selected} onClick={() => selected && removePhase(selected.id)}><Trash2 size={15} /></button><button className="icon-button" title="新增阶段" onClick={addPhase}><Plus size={15} /></button></div></div>
        <div className="phase-tabs" onWheel={scrollTabsWithWheel}>{phases.map((phase) => <button key={phase.id} className={phase.id === selected?.id ? "active" : ""} onClick={() => setSelectedPhaseId(phase.id)}>{phase.label}</button>)}</div>
        {selected ? <div className="form-stack">
          <label>阶段名称<input value={selected.label} onChange={(event) => update({ label: event.target.value })} /></label>
          <label>阶段类别<input value={selected.category} onChange={(event) => update({ category: event.target.value })} /></label>
          <div className="field-grid"><label>阶段起始帧<input type="number" min={bounds.minimumStart} max={selected.peak_frame} value={selected.start_frame} onChange={(event) => update({ start_frame: Math.max(bounds.minimumStart, Math.min(Number(event.target.value), selected.peak_frame)) })} /></label><label>阶段结束帧<input type="number" min={selected.peak_frame} max={bounds.maximumEnd} value={selected.end_frame} onChange={(event) => update({ end_frame: Math.max(selected.peak_frame, Math.min(Number(event.target.value), bounds.maximumEnd)) })} /></label></div>
          <div className="standard-value"><Sparkles size={14} /><span>自动建议依据</span><b>{selected.suggested_by ? FEATURE_LABELS[selected.suggested_by]?.label || selected.suggested_by : "教练手动标记"}</b></div>
          <section className="keyframe-editor">
            <header><div><strong>阶段标准帧</strong><small>可在同一阶段中定义多个命名标准帧</small></div><button className="icon-button" title="添加标准帧" onClick={addKeyframe}><Plus size={14} /></button></header>
            <div className="keyframe-tabs" onWheel={scrollTabsWithWheel}>{(selected.keyframes ?? []).map((keyframe) => <button key={keyframe.id} className={keyframe.id === selectedKeyframe?.id ? "active" : ""} onClick={() => setSelectedKeyframeId(keyframe.id)}><Diamond size={9} fill={keyframe.primary ? "currentColor" : "none"} />{keyframe.label}</button>)}</div>
            {selectedKeyframe ? <div className="keyframe-fields">
              <label>标准帧名称<input value={selectedKeyframe.label} onChange={(event) => updateKeyframe({ label: event.target.value })} /></label>
              <label>帧号<input type="number" min={selected.start_frame} max={selected.end_frame} value={selectedKeyframe.frame} onChange={(event) => updateKeyframe({ frame: Math.max(selected.start_frame, Math.min(Number(event.target.value), selected.end_frame)) })} /></label>
              <button className={`primary-frame-toggle ${selectedKeyframe.primary ? "active" : ""}`} onClick={() => updateKeyframe({ primary: true })}><Diamond size={11} fill="currentColor" />{selectedKeyframe.primary ? "主标准帧" : "设为主标准帧"}</button>
              <button className="keyframe-delete" title="删除标准帧" disabled={(selected.keyframes?.length ?? 0) <= 1} onClick={deleteKeyframe}><Trash2 size={13} /></button>
            </div> : null}
          </section>
        </div> : null}
        <div className="section-title"><span>关联反馈规则</span><b>{rules.filter((rule) => rule.scope === "action" || rule.phase_id === selected?.id).length}</b></div>
        <div className="compact-list">{rules.filter((rule) => rule.scope === "action" || rule.phase_id === selected?.id).map((rule) => <div key={rule.id}><Flag size={13} /><span><strong>{rule.name}</strong><small>{rule.message}</small></span><i className={`severity ${rule.severity}`}>{rule.severity === "high" ? "较高" : rule.severity === "medium" ? "中等" : "较低"}</i></div>)}</div>
      </aside>
    </main>
  );
}
