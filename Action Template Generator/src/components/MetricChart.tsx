import { GripVertical, Trash2 } from "lucide-react";
import type { PointerEvent as ReactPointerEvent } from "react";
import { FEATURE_LABELS } from "../data/defaults";
import { useStudio } from "../state/StudioContext";

export function MetricChart({ metric, dragging, onRemove, onReorderStart }: { metric: string; dragging: boolean; onRemove: () => void; onReorderStart: (event: ReactPointerEvent<HTMLButtonElement>) => void }) {
  const { features, currentFrame } = useStudio();
  const definition = FEATURE_LABELS[metric] || { label: metric, unit: "", color: "#7f86ff" };
  const values = features.map((row) => Number(row[metric] ?? 0));
  const min = Math.min(...values, 0);
  const max = Math.max(...values, 1);
  const points = values.map((value, index) => `${index / Math.max(values.length - 1, 1) * 100},${62 - (value - min) / Math.max(max - min, 1) * 47}`).join(" ");
  const current = Number(features[Math.min(currentFrame, features.length - 1)]?.[metric] ?? 0);
  return (
    <article
      className={`metric-card ${dragging ? "is-dragging" : ""}`}
      data-metric={metric}
      data-reorder-id={metric}
    >
      <header>
        <button className="drag-handle" type="button" title="拖动排序" aria-label={`拖动${definition.label}仪表盘排序`} onPointerDown={onReorderStart}><GripVertical size={14} /></button>
        <div className="metric-title"><strong>{definition.label}</strong><small>{metric}</small></div>
        <b style={{ color: definition.color }}>{current.toFixed(definition.unit === "°" ? 1 : 2)}{definition.unit}</b>
        <button className="metric-remove" type="button" title="移除仪表盘" aria-label={`移除${definition.label}仪表盘`} onClick={onRemove}><Trash2 size={13} /></button>
      </header>
      <svg className="metric-chart-plot" viewBox="0 0 100 68" preserveAspectRatio="none" aria-label={`${definition.label}波形`}>
        <line x1="0" y1="18" x2="100" y2="18" /><line x1="0" y1="40" x2="100" y2="40" /><line x1="0" y1="62" x2="100" y2="62" />
        <polyline points={points} fill="none" stroke={definition.color} strokeWidth="1.25" />
        <line className="chart-playhead" x1={currentFrame / Math.max(features.length - 1, 1) * 100} y1="4" x2={currentFrame / Math.max(features.length - 1, 1) * 100} y2="64" />
      </svg>
    </article>
  );
}
