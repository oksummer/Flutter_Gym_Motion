import { useEffect, useLayoutEffect, useRef, useState, type PointerEvent as ReactPointerEvent, type RefObject } from "react";

type ReorderHandler = (sourceId: string, targetId: string) => void;

export function useAnimatedReorder(ids: string[], onReorder: ReorderHandler): {
  containerRef: RefObject<HTMLDivElement | null>;
  draggingId: string | null;
  startReorder: (event: ReactPointerEvent<HTMLElement>, id: string) => void;
} {
  const containerRef = useRef<HTMLDivElement>(null);
  const positionsRef = useRef(new Map<string, DOMRect>());
  const animationsRef = useRef(new Map<string, Animation>());
  const cleanupRef = useRef<(() => void) | null>(null);
  const [draggingId, setDraggingId] = useState<string | null>(null);

  useLayoutEffect(() => {
    const container = containerRef.current;
    if (!container) return;
    const nextPositions = new Map<string, DOMRect>();
    container.querySelectorAll<HTMLElement>("[data-reorder-id]").forEach((element) => {
      const id = element.dataset.reorderId;
      if (!id) return;
      const next = element.getBoundingClientRect();
      const previous = positionsRef.current.get(id);
      nextPositions.set(id, next);
      if (!previous || id === draggingId) return;
      const offsetX = previous.left - next.left;
      const offsetY = previous.top - next.top;
      if (Math.abs(offsetX) < 0.5 && Math.abs(offsetY) < 0.5) return;
      animationsRef.current.get(id)?.cancel();
      const animation = element.animate([
        { transform: `translate3d(${offsetX}px, ${offsetY}px, 0)` },
        { transform: "translate3d(0, 0, 0)" },
      ], { duration: 190, easing: "cubic-bezier(.2,.8,.2,1)" });
      animationsRef.current.set(id, animation);
      animation.onfinish = () => animationsRef.current.delete(id);
      animation.oncancel = () => animationsRef.current.delete(id);
    });
    positionsRef.current = nextPositions;
  }, [draggingId, ids]);

  useEffect(() => () => cleanupRef.current?.(), []);

  const startReorder = (event: ReactPointerEvent<HTMLElement>, id: string) => {
    if (event.button !== 0 || cleanupRef.current) return;
    const source = event.currentTarget.closest<HTMLElement>("[data-reorder-id]");
    if (!source) return;
    event.preventDefault();
    event.stopPropagation();
    const sourceRect = source.getBoundingClientRect();
    const startX = event.clientX;
    const startY = event.clientY;
    const ghost = source.cloneNode(true) as HTMLElement;
    ghost.classList.remove("is-dragging");
    ghost.classList.add("reorder-ghost");
    Object.assign(ghost.style, {
      left: `${sourceRect.left}px`,
      top: `${sourceRect.top}px`,
      width: `${sourceRect.width}px`,
      height: `${sourceRect.height}px`,
    });
    document.body.appendChild(ghost);
    document.body.classList.add("is-reordering-list");
    setDraggingId(id);
    let lastTarget = id;

    const move = (moveEvent: PointerEvent) => {
      moveEvent.preventDefault();
      const offsetX = moveEvent.clientX - startX;
      const offsetY = moveEvent.clientY - startY;
      ghost.style.transform = `translate3d(${offsetX}px, ${offsetY}px, 0) rotate(.35deg)`;
      const target = document.elementFromPoint(moveEvent.clientX, moveEvent.clientY)?.closest<HTMLElement>("[data-reorder-id]")?.dataset.reorderId;
      if (!target || target === lastTarget) return;
      onReorder(id, target);
      lastTarget = target;
    };
    const stop = () => {
      window.removeEventListener("pointermove", move);
      window.removeEventListener("pointerup", stop);
      window.removeEventListener("pointercancel", stop);
      ghost.remove();
      document.body.classList.remove("is-reordering-list");
      cleanupRef.current = null;
      setDraggingId(null);
    };
    cleanupRef.current = stop;
    window.addEventListener("pointermove", move, { passive: false });
    window.addEventListener("pointerup", stop);
    window.addEventListener("pointercancel", stop);
  };

  return { containerRef, draggingId, startReorder };
}
