import type { KeyboardEvent, PointerEvent as ReactPointerEvent } from "react";

type Limit = number | ((handle: HTMLDivElement) => number);

type PaneResizerProps = {
  orientation: "vertical" | "horizontal";
  value: number | null;
  defaultValue: number;
  minimum: number;
  maximum: Limit;
  direction?: 1 | -1;
  storageKey?: string;
  label: string;
  getCurrentValue?: (handle: HTMLDivElement) => number;
  onChange: (value: number) => void;
};

const clamp = (value: number, minimum: number, maximum: number) => Math.max(minimum, Math.min(value, Math.max(minimum, maximum)));

export function storedPaneSize(key: string, fallback: number) {
  const saved = Number(localStorage.getItem(key));
  return Number.isFinite(saved) && saved > 0 ? saved : fallback;
}

export function optionalStoredPaneSize(key: string) {
  const saved = Number(localStorage.getItem(key));
  return Number.isFinite(saved) && saved > 0 ? saved : null;
}

export function PaneResizer({ orientation, value, defaultValue, minimum, maximum, direction = 1, storageKey, label, getCurrentValue, onChange }: PaneResizerProps) {
  const resolveMaximum = (handle: HTMLDivElement) => typeof maximum === "function" ? maximum(handle) : maximum;
  const commit = (next: number, handle: HTMLDivElement) => {
    const bounded = Math.round(clamp(next, minimum, resolveMaximum(handle)));
    onChange(bounded);
    if (storageKey) localStorage.setItem(storageKey, String(bounded));
  };
  const reset = (handle: HTMLDivElement) => commit(defaultValue, handle);

  const startResize = (event: ReactPointerEvent<HTMLDivElement>) => {
    if (event.button !== 0) return;
    event.preventDefault();
    const handle = event.currentTarget;
    const startCoordinate = orientation === "vertical" ? event.clientX : event.clientY;
    const startValue = value ?? getCurrentValue?.(handle) ?? defaultValue;
    const bodyClass = orientation === "vertical" ? "is-resizing-horizontal" : "is-resizing-vertical";
    document.body.classList.add(bodyClass);

    const move = (moveEvent: PointerEvent) => {
      moveEvent.preventDefault();
      const coordinate = orientation === "vertical" ? moveEvent.clientX : moveEvent.clientY;
      commit(startValue + (coordinate - startCoordinate) * direction, handle);
    };
    const stop = () => {
      document.body.classList.remove(bodyClass);
      window.removeEventListener("pointermove", move);
      window.removeEventListener("pointerup", stop);
      window.removeEventListener("pointercancel", stop);
    };
    window.addEventListener("pointermove", move, { passive: false });
    window.addEventListener("pointerup", stop);
    window.addEventListener("pointercancel", stop);
  };

  const handleKeyboard = (event: KeyboardEvent<HTMLDivElement>) => {
    const negative = orientation === "vertical" ? event.key === "ArrowLeft" : event.key === "ArrowUp";
    const positive = orientation === "vertical" ? event.key === "ArrowRight" : event.key === "ArrowDown";
    if (!negative && !positive) return;
    event.preventDefault();
    const current = value ?? getCurrentValue?.(event.currentTarget) ?? defaultValue;
    commit(current + (positive ? 12 : -12) * direction, event.currentTarget);
  };

  return <div
    className={`pane-resizer ${orientation}`}
    role="separator"
    tabIndex={0}
    aria-label={label}
    aria-orientation={orientation}
    aria-valuemin={minimum}
    aria-valuemax={typeof maximum === "number" ? maximum : undefined}
    aria-valuenow={value ?? undefined}
    title={`${label}，双击恢复默认`}
    onPointerDown={startResize}
    onDoubleClick={(event) => reset(event.currentTarget)}
    onKeyDown={handleKeyboard}
  ><span className="pane-resizer-bar" aria-hidden="true" /></div>;
}
