import { ChevronDown, Plus } from "lucide-react";
import { useEffect, useRef, useState, type CSSProperties } from "react";
import { MetricChart } from "../components/MetricChart";
import { optionalStoredPaneSize, PaneResizer, storedPaneSize } from "../components/PaneResizer";
import { PoseViewport } from "../components/PoseViewport";
import { Timeline } from "../components/Timeline";
import { FEATURE_LABELS } from "../data/defaults";
import { useAnimatedReorder } from "../hooks/useAnimatedReorder";
import { useStudio } from "../state/StudioContext";

export function JointsPage() {
  const { visibleMetrics, setVisibleMetrics } = useStudio();
  const menuRef = useRef<HTMLDivElement>(null);
  const [metricMenuOpen, setMetricMenuOpen] = useState(false);
  const [previewWidth, setPreviewWidth] = useState<number | null>(() => optionalStoredPaneSize("studio.jointsPreviewWidth"));
  const [timelineHeight, setTimelineHeight] = useState(() => storedPaneSize("studio.jointsTimelineHeight", 230));
  const available = Object.keys(FEATURE_LABELS).filter((metric) => !visibleMetrics.includes(metric));
  const addMetric = (metric: string) => {
    if (!metric) return;
    setVisibleMetrics((items) => [...items, metric]);
    setMetricMenuOpen(false);
  };

  useEffect(() => {
    const closeMenu = (event: PointerEvent) => {
      if (!menuRef.current?.contains(event.target as Node)) setMetricMenuOpen(false);
    };
    window.addEventListener("pointerdown", closeMenu);
    return () => window.removeEventListener("pointerdown", closeMenu);
  }, []);
  const reorder = (source: string, target: string) => {
    if (source === target) return;
    setVisibleMetrics((items) => {
      const sourceIndex = items.indexOf(source);
      const targetIndex = items.indexOf(target);
      if (sourceIndex < 0 || targetIndex < 0) return items;
      const next = [...items];
      const [movedMetric] = next.splice(sourceIndex, 1);
      next.splice(targetIndex, 0, movedMetric);
      return next;
    });
  };
  const { containerRef: metricGridRef, draggingId: draggingMetric, startReorder } = useAnimatedReorder(visibleMetrics, reorder);
  return (
    <main className="workspace joints-workspace" style={previewWidth === null ? undefined : { "--joints-preview-width": `${previewWidth}px` } as CSSProperties}>
      <div className="joint-preview" style={{ gridTemplateRows: `minmax(220px, 1fr) 8px ${timelineHeight}px` }}><PoseViewport compact /><PaneResizer orientation="horizontal" value={timelineHeight} defaultValue={230} minimum={190} maximum={(handle) => (handle.parentElement?.clientHeight ?? window.innerHeight) - 220} direction={-1} storageKey="studio.jointsTimelineHeight" label="调整关节状态时间线高度" onChange={setTimelineHeight} /><Timeline /></div>
      <PaneResizer orientation="vertical" value={previewWidth} defaultValue={620} minimum={360} maximum={(handle) => (handle.parentElement?.clientWidth ?? window.innerWidth) - 287} storageKey="studio.jointsPreviewWidth" label="调整预览区与仪表盘宽度" getCurrentValue={(handle) => handle.previousElementSibling?.getBoundingClientRect().width ?? 620} onChange={setPreviewWidth} />
      <section className="dashboard-area">
        <div className="dashboard-heading"><div><h1>关节状态</h1><p>随标准视频实时查看特征变化</p></div><div className={`add-metric-menu ${metricMenuOpen ? "is-open" : ""}`} ref={menuRef}><button className="add-select" type="button" aria-haspopup="listbox" aria-expanded={metricMenuOpen} onClick={() => setMetricMenuOpen((open) => !open)}><Plus size={14} /><span>添加仪表盘</span><ChevronDown size={13} /></button>{metricMenuOpen ? <div className="metric-options" role="listbox">{available.length ? available.map((metric) => <button key={metric} type="button" role="option" onClick={() => addMetric(metric)}>{FEATURE_LABELS[metric].label}</button>) : <span>已添加全部仪表盘</span>}</div> : null}</div></div>
        <div className="metric-grid" ref={metricGridRef}>{visibleMetrics.map((metric) => <MetricChart key={metric} metric={metric} dragging={draggingMetric === metric} onRemove={() => setVisibleMetrics((items) => items.filter((item) => item !== metric))} onReorderStart={(event) => startReorder(event, metric)} />)}</div>
      </section>
    </main>
  );
}
