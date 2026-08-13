import { useEffect, useRef, useState } from "react";
import { Box, ChevronDown, Columns2, Cuboid, PersonStanding, TriangleAlert, Video } from "lucide-react";
import * as THREE from "three";
import { OrbitControls } from "three/addons/controls/OrbitControls.js";
import { optionalStoredPaneSize, PaneResizer } from "./PaneResizer";
import { useStudio } from "../state/StudioContext";
import type { PoseFrame } from "../types";
import { frameAtTime, frameTimeMs } from "../utils/timing";

const CONNECTIONS: [number, number][] = [
  [0, 1], [1, 2], [2, 3], [3, 7], [0, 4], [4, 5], [5, 6], [6, 8], [9, 10],
  [11, 12], [11, 13], [13, 15], [15, 17], [15, 19], [15, 21], [17, 19],
  [12, 14], [14, 16], [16, 18], [16, 20], [16, 22], [18, 20], [11, 23], [12, 24],
  [23, 24], [23, 25], [25, 27], [27, 29], [29, 31], [27, 31], [24, 26], [26, 28],
  [28, 30], [30, 32], [28, 32],
];
const CORE_LANDMARK_INDICES = [11, 12, 13, 14, 15, 16, 23, 24, 25, 26, 27, 28];

function isReliablePose(frame: PoseFrame | undefined) {
  if (!frame || frame.detection_valid === false || frame.keypoints.length !== 33) return false;
  const confidence = CORE_LANDMARK_INDICES.map((index) => {
    const point = frame.keypoints[index];
    return Math.min(point?.visibility ?? 1, point?.presence ?? 1);
  });
  return confidence.filter((value) => value >= 0.35).length >= 8
    && confidence.reduce((sum, value) => sum + value, 0) / confidence.length >= 0.45;
}

type SkeletonViewState = {
  position: [number, number, number];
  target: [number, number, number];
};

let skeletonViewState: SkeletonViewState = {
  position: [0, 1.0, 4.6],
  target: [0, 0.02, 0],
};

export function PoseViewport({ compact = false }: { compact?: boolean }) {
  const mountRef = useRef<HTMLDivElement>(null);
  const videoRef = useRef<HTMLVideoElement>(null);
  const overlayCanvasRef = useRef<HTMLCanvasElement>(null);
  const videoMenuRef = useRef<HTMLDivElement>(null);
  const graphicsRef = useRef<{
    pointGeometry: THREE.BufferGeometry;
    lineGeometry: THREE.BufferGeometry;
    pointsObject: THREE.Points;
    linesObject: THREE.LineSegments;
  } | null>(null);
  const currentFrameRef = useRef(0);
  const videoDragRef = useRef<{ x: number; y: number; offsetX: number; offsetY: number } | null>(null);
  const { frames, currentFrame, setCurrentFrame, videoUrl, durationMs, playing, setPlaying } = useStudio();
  const playbackFrameCount = Math.max(frames.length || Math.round(durationMs / 1000 * 30), 1);
  const [mode, setMode] = useState<"skeleton" | "video" | "split">("skeleton");
  const [overlayEnabled, setOverlayEnabled] = useState(false);
  const [videoMenuOpen, setVideoMenuOpen] = useState(false);
  const [poseQuality, setPoseQuality] = useState<"good" | "recovered" | "low" | "missing">("missing");
  const [videoTransform, setVideoTransform] = useState({ scale: 1, x: 0, y: 0 });
  const [splitWidth, setSplitWidth] = useState<number | null>(() => optionalStoredPaneSize("studio.comparisonSplitWidth"));

  useEffect(() => {
    currentFrameRef.current = currentFrame;
  }, [currentFrame]);

  useEffect(() => {
    if (videoUrl && frames.length) setMode("split");
    else if (videoUrl) setMode("video");
    else setMode("skeleton");
  }, [frames.length, videoUrl]);

  useEffect(() => {
    setVideoTransform({ scale: 1, x: 0, y: 0 });
  }, [videoUrl]);

  useEffect(() => {
    if (!frames.length) setOverlayEnabled(false);
  }, [frames.length]);

  useEffect(() => {
    const closeVideoMenu = (event: PointerEvent) => {
      if (!videoMenuRef.current?.contains(event.target as Node)) setVideoMenuOpen(false);
    };
    window.addEventListener("pointerdown", closeVideoMenu);
    return () => window.removeEventListener("pointerdown", closeVideoMenu);
  }, []);

  useEffect(() => {
    if (!videoUrl) setVideoMenuOpen(false);
  }, [videoUrl]);

  useEffect(() => {
    const navigateFrames = (event: KeyboardEvent) => {
      const target = event.target as HTMLElement | null;
      if (target?.matches("input, textarea, select") || target?.isContentEditable) return;
      if (event.key !== "ArrowLeft" && event.key !== "ArrowRight") return;
      event.preventDefault();
      setPlaying(false);
      const direction = event.key === "ArrowLeft" ? -1 : 1;
      setCurrentFrame((frame) => Math.max(0, Math.min(frame + direction, playbackFrameCount - 1)));
    };
    window.addEventListener("keydown", navigateFrames);
    return () => window.removeEventListener("keydown", navigateFrames);
  }, [playbackFrameCount, setCurrentFrame, setPlaying]);

  useEffect(() => {
    const mount = mountRef.current;
    if (!mount) return;
    const scene = new THREE.Scene();
    scene.background = new THREE.Color("#0b1019");
    scene.fog = new THREE.Fog("#0b1019", 4.5, 8);
    const camera = new THREE.PerspectiveCamera(35, 1, 0.01, 100);
    camera.position.fromArray(skeletonViewState.position);
    const renderer = new THREE.WebGLRenderer({ antialias: true, alpha: false });
    renderer.setPixelRatio(Math.min(window.devicePixelRatio, 2));
    renderer.outputColorSpace = THREE.SRGBColorSpace;
    mount.appendChild(renderer.domElement);

    const controls = new OrbitControls(camera, renderer.domElement);
    controls.enableDamping = true;
    controls.enablePan = true;
    controls.screenSpacePanning = true;
    controls.mouseButtons.LEFT = THREE.MOUSE.ROTATE;
    controls.mouseButtons.MIDDLE = THREE.MOUSE.DOLLY;
    controls.mouseButtons.RIGHT = THREE.MOUSE.PAN;
    controls.minDistance = 2.3;
    controls.maxDistance = 7;
    // The orbit pivot sits on the ground directly below the normalized skeleton.
    controls.target.fromArray(skeletonViewState.target);
    const rememberView = () => {
      skeletonViewState = {
        position: camera.position.toArray() as [number, number, number],
        target: controls.target.toArray() as [number, number, number],
      };
    };
    controls.addEventListener("change", rememberView);
    const blockContextMenu = (event: MouseEvent) => event.preventDefault();
    renderer.domElement.addEventListener("contextmenu", blockContextMenu);

    const grid = new THREE.GridHelper(4.2, 8, "#283044", "#18202d");
    grid.position.y = -0.02;
    scene.add(grid);

    const pointGeometry = new THREE.BufferGeometry();
    pointGeometry.setAttribute("position", new THREE.Float32BufferAttribute(new Float32Array(33 * 3), 3));
    const pointMaterial = new THREE.PointsMaterial({ color: "#79e0e8", size: compact ? 0.055 : 0.07, sizeAttenuation: true });
    const pointsObject = new THREE.Points(pointGeometry, pointMaterial);
    scene.add(pointsObject);

    const lineGeometry = new THREE.BufferGeometry();
    lineGeometry.setAttribute("position", new THREE.Float32BufferAttribute(new Float32Array(CONNECTIONS.length * 6), 3));
    const colors = new Float32Array(CONNECTIONS.length * 6);
    CONNECTIONS.forEach((_, index) => {
      const color = new THREE.Color(index % 3 === 0 ? "#7f86ff" : index % 3 === 1 ? "#5bd8dd" : "#43d39e");
      color.toArray(colors, index * 6);
      color.toArray(colors, index * 6 + 3);
    });
    lineGeometry.setAttribute("color", new THREE.BufferAttribute(colors, 3));
    const lineMaterial = new THREE.LineBasicMaterial({ vertexColors: true, linewidth: 2 });
    const linesObject = new THREE.LineSegments(lineGeometry, lineMaterial);
    scene.add(linesObject);
    graphicsRef.current = { pointGeometry, lineGeometry, pointsObject, linesObject };

    const resize = () => {
      const { clientWidth, clientHeight } = mount;
      renderer.setSize(clientWidth, clientHeight, false);
      camera.aspect = Math.max(clientWidth / Math.max(clientHeight, 1), 0.1);
      camera.updateProjectionMatrix();
    };
    const observer = new ResizeObserver(resize);
    observer.observe(mount);
    resize();

    let animation = 0;
    const render = () => {
      controls.update();
      renderer.render(scene, camera);
      animation = requestAnimationFrame(render);
    };
    render();

    return () => {
      rememberView();
      cancelAnimationFrame(animation);
      observer.disconnect();
      controls.removeEventListener("change", rememberView);
      controls.dispose();
      renderer.domElement.removeEventListener("contextmenu", blockContextMenu);
      pointGeometry.dispose();
      pointMaterial.dispose();
      lineGeometry.dispose();
      lineMaterial.dispose();
      renderer.dispose();
      renderer.domElement.remove();
      graphicsRef.current = null;
    };
  }, [compact]);

  useEffect(() => {
    const graphics = graphicsRef.current;
    if (!graphics) return;
    const frame = frames[Math.min(currentFrame, frames.length - 1)];
    const landmarks = frame?.world_keypoints?.length === 33 ? frame.world_keypoints : frame?.keypoints;
    if (!landmarks?.length) {
      setPoseQuality("missing");
      graphics.pointsObject.visible = false;
      graphics.linesObject.visible = false;
      return;
    }
    if (!isReliablePose(frame)) {
      setPoseQuality("low");
      graphics.pointsObject.visible = false;
      graphics.linesObject.visible = false;
      return;
    }
    setPoseQuality(frame?.recovered ? "recovered" : "good");
    graphics.pointsObject.visible = true;
    graphics.linesObject.visible = true;
    const positions = graphics.pointGeometry.attributes.position.array as Float32Array;
    const hipCenterX = ((landmarks[23]?.x || 0) + (landmarks[24]?.x || 0)) / 2;
    const reliableLandmarks = landmarks.filter(
      (point) => Number.isFinite(point.y) && (point.visibility ?? 1) >= 0.35,
    );
    const groundY = Math.min(...(reliableLandmarks.length ? reliableLandmarks : landmarks).map((point) => -point.y));
    landmarks.forEach((point, index) => {
      positions[index * 3] = point.x - hipCenterX;
      positions[index * 3 + 1] = -point.y - groundY + 0.02;
      positions[index * 3 + 2] = -point.z;
    });
    graphics.pointGeometry.attributes.position.needsUpdate = true;
    const linePositions = graphics.lineGeometry.attributes.position.array as Float32Array;
    CONNECTIONS.forEach(([start, end], index) => {
      linePositions.set(positions.subarray(start * 3, start * 3 + 3), index * 6);
      linePositions.set(positions.subarray(end * 3, end * 3 + 3), index * 6 + 3);
    });
    graphics.lineGeometry.attributes.position.needsUpdate = true;
  }, [currentFrame, frames]);

  useEffect(() => {
    const video = videoRef.current;
    if (!video) return;
    let callbackId = 0;
    let animationId = 0;
    let stopped = false;

    const syncFrame = (mediaTime: number) => {
      if (video.paused || video.seeking) return;
      const next = frameAtTime(frames, mediaTime * 1000, durationMs, playbackFrameCount);
      if (next !== currentFrameRef.current) {
        currentFrameRef.current = next;
        setCurrentFrame(next);
      }
    };
    const frameVideo = video as HTMLVideoElement & {
      requestVideoFrameCallback?: (callback: (now: number, metadata: { mediaTime: number }) => void) => number;
      cancelVideoFrameCallback?: (id: number) => void;
    };

    if (frameVideo.requestVideoFrameCallback) {
      const onVideoFrame = (_now: number, metadata: { mediaTime: number }) => {
        if (stopped) return;
        syncFrame(metadata.mediaTime);
        callbackId = frameVideo.requestVideoFrameCallback!(onVideoFrame);
      };
      callbackId = frameVideo.requestVideoFrameCallback(onVideoFrame);
    } else {
      const onAnimationFrame = () => {
        if (stopped) return;
        syncFrame(video.currentTime);
        animationId = requestAnimationFrame(onAnimationFrame);
      };
      animationId = requestAnimationFrame(onAnimationFrame);
    }

    return () => {
      stopped = true;
      if (callbackId) frameVideo.cancelVideoFrameCallback?.(callbackId);
      if (animationId) cancelAnimationFrame(animationId);
    };
  }, [durationMs, frames, playbackFrameCount, setCurrentFrame, videoUrl]);

  useEffect(() => {
    const video = videoRef.current;
    if (!video || !videoUrl) return;
    if (playing) void video.play().catch(() => setPlaying(false));
    else video.pause();
  }, [playing, setPlaying, videoUrl]);

  useEffect(() => {
    const video = videoRef.current;
    if (!video || playing) return;
    const target = frameTimeMs(frames, currentFrame, durationMs, playbackFrameCount) / 1000;
    if (Math.abs(video.currentTime - target) > 0.015) video.currentTime = target;
  }, [currentFrame, durationMs, frames, playbackFrameCount, playing]);

  useEffect(() => {
    const canvas = overlayCanvasRef.current;
    const video = videoRef.current;
    const pane = canvas?.parentElement;
    if (!canvas || !video || !pane) return;

    const drawOverlay = () => {
      const width = pane.clientWidth;
      const height = pane.clientHeight;
      const pixelRatio = Math.min(window.devicePixelRatio || 1, 2);
      const targetWidth = Math.max(1, Math.round(width * pixelRatio));
      const targetHeight = Math.max(1, Math.round(height * pixelRatio));
      if (canvas.width !== targetWidth || canvas.height !== targetHeight) {
        canvas.width = targetWidth;
        canvas.height = targetHeight;
      }
      const context = canvas.getContext("2d");
      if (!context) return;
      context.setTransform(pixelRatio, 0, 0, pixelRatio, 0, 0);
      context.clearRect(0, 0, width, height);
      const frame = frames[Math.min(currentFrame, frames.length - 1)];
      const landmarks = frame?.keypoints;
      if (!overlayEnabled || !isReliablePose(frame) || landmarks?.length !== 33 || !video.videoWidth || !video.videoHeight) return;

      const fitScale = Math.min(width / video.videoWidth, height / video.videoHeight);
      const renderedWidth = video.videoWidth * fitScale;
      const renderedHeight = video.videoHeight * fitScale;
      const offsetX = (width - renderedWidth) / 2;
      const offsetY = (height - renderedHeight) / 2;
      const pointAt = (index: number) => {
        const point = landmarks[index];
        if (!point || (point.visibility ?? 1) < 0.35) return null;
        return { x: offsetX + point.x * renderedWidth, y: offsetY + point.y * renderedHeight };
      };

      context.lineCap = "round";
      context.lineJoin = "round";
      context.lineWidth = compact ? 2 : 2.5;
      context.strokeStyle = "rgba(91, 216, 221, 0.92)";
      context.shadowColor = "rgba(14, 18, 28, 0.72)";
      context.shadowBlur = 3;
      CONNECTIONS.forEach(([start, end]) => {
        const from = pointAt(start);
        const to = pointAt(end);
        if (!from || !to) return;
        context.beginPath();
        context.moveTo(from.x, from.y);
        context.lineTo(to.x, to.y);
        context.stroke();
      });
      context.shadowBlur = 0;
      landmarks.forEach((_point, index) => {
        const point = pointAt(index);
        if (!point) return;
        context.beginPath();
        context.arc(point.x, point.y, compact ? 2.5 : 3.2, 0, Math.PI * 2);
        context.fillStyle = index === 0 || index >= 27 ? "#43d39e" : "#8ce9ee";
        context.fill();
      });
    };

    const observer = new ResizeObserver(drawOverlay);
    observer.observe(pane);
    video.addEventListener("loadedmetadata", drawOverlay);
    drawOverlay();
    return () => {
      observer.disconnect();
      video.removeEventListener("loadedmetadata", drawOverlay);
    };
  }, [compact, currentFrame, frames, mode, overlayEnabled, videoUrl]);

  return (
    <section className={`pose-viewport ${compact ? "is-compact" : ""}`}>
      <div className="viewport-toolbar">
        <div className="segmented-control">
          <button className={mode === "skeleton" ? "active" : ""} onClick={() => setMode("skeleton")} disabled={!frames.length}><PersonStanding size={14} />三维骨架</button>
          <div className={`video-mode-menu ${videoMenuOpen ? "is-open" : ""}`} ref={videoMenuRef}>
            <div className="video-mode-buttons">
              <button className={`video-mode-main ${mode === "video" ? "active" : ""}`} onClick={() => setMode("video")} disabled={!videoUrl}><Video size={14} />标准视频</button>
              <button className={`video-options-trigger ${mode === "video" ? "mode-active" : ""}`} title="标准视频显示选项" aria-label="打开标准视频显示选项" aria-haspopup="menu" aria-expanded={videoMenuOpen} disabled={!videoUrl} onClick={() => setVideoMenuOpen((open) => !open)}><ChevronDown size={12} /></button>
            </div>
            {videoMenuOpen ? <div className="video-options-popover" role="menu">
              <button className="video-overlay-option" type="button" role="menuitemcheckbox" aria-checked={overlayEnabled} disabled={!frames.length} onClick={() => setOverlayEnabled((enabled) => !enabled)}>
                <span><strong>骨架叠加</strong><small>{frames.length ? "在标准视频上显示关键点" : "运行分析后可开启"}</small></span>
                <i className={`menu-switch ${overlayEnabled ? "is-on" : ""}`} aria-hidden="true"><b /></i>
              </button>
            </div> : null}
          </div>
          <button className={mode === "split" ? "active" : ""} onClick={() => setMode("split")} disabled={!videoUrl || !frames.length}><Columns2 size={14} />分屏对比</button>
        </div>
        <span className={`viewport-status ${poseQuality === "low" || poseQuality === "missing" ? "is-warning" : ""}`}>
          {poseQuality === "good" ? <><Box size={13} />33 个关键点</> : poseQuality === "recovered" ? <><Box size={13} />旋转重识别 · 33 个关键点</> : <><TriangleAlert size={13} />{poseQuality === "low" ? "当前帧识别不可靠" : "当前帧未识别到姿态"}</>}
        </span>
      </div>
      <div className={`viewport-stage ${mode === "split" ? "is-split" : ""}`} style={mode === "split" && splitWidth !== null ? { gridTemplateColumns: `clamp(160px, ${splitWidth}px, calc(100% - 167px)) 7px minmax(160px, 1fr)` } : undefined}>
        <div className={`comparison-pane skeleton-pane ${mode === "video" ? "is-hidden" : ""}`}><div ref={mountRef} className="three-mount" />{mode === "split" ? <span className="pane-label">三维骨架</span> : null}</div>
        {mode === "split" ? <PaneResizer orientation="vertical" value={splitWidth} defaultValue={420} minimum={160} maximum={(handle) => (handle.parentElement?.clientWidth ?? window.innerWidth) - 167} storageKey="studio.comparisonSplitWidth" label="调整三维骨架与标准视频宽度" getCurrentValue={(handle) => handle.previousElementSibling?.getBoundingClientRect().width ?? 420} onChange={setSplitWidth} /> : null}
        {videoUrl ? <div
          className={`comparison-pane video-pane ${mode === "skeleton" ? "is-visually-hidden" : ""}`}
          onContextMenu={(event) => event.preventDefault()}
          onWheel={(event) => {
            event.preventDefault();
            const rect = event.currentTarget.getBoundingClientRect();
            const pointerX = event.clientX - rect.left - rect.width / 2;
            const pointerY = event.clientY - rect.top - rect.height / 2;
            setVideoTransform((value) => {
              const scale = Math.max(1, Math.min(value.scale * (event.deltaY < 0 ? 1.12 : 1 / 1.12), 6));
              const ratio = scale / value.scale;
              return {
                scale,
                x: pointerX - (pointerX - value.x) * ratio,
                y: pointerY - (pointerY - value.y) * ratio,
              };
            });
          }}
          onPointerDown={(event) => {
            if (event.button !== 2) return;
            event.preventDefault();
            event.currentTarget.setPointerCapture(event.pointerId);
            videoDragRef.current = { x: event.clientX, y: event.clientY, offsetX: videoTransform.x, offsetY: videoTransform.y };
          }}
          onPointerMove={(event) => {
            const drag = videoDragRef.current;
            if (!drag) return;
            setVideoTransform((value) => ({ ...value, x: drag.offsetX + event.clientX - drag.x, y: drag.offsetY + event.clientY - drag.y }));
          }}
          onPointerUp={(event) => {
            if (!videoDragRef.current) return;
            videoDragRef.current = null;
            if (event.currentTarget.hasPointerCapture(event.pointerId)) event.currentTarget.releasePointerCapture(event.pointerId);
          }}
          onPointerCancel={() => { videoDragRef.current = null; }}
          onDoubleClick={() => setVideoTransform({ scale: 1, x: 0, y: 0 })}
        ><video
          ref={videoRef}
          src={videoUrl}
          className="source-video"
          style={{ transform: `translate3d(${videoTransform.x}px, ${videoTransform.y}px, 0) scale(${videoTransform.scale})` }}
          controls={false}
          onPlay={() => setPlaying(true)}
          onPause={() => setPlaying(false)}
          onSeeked={(event) => {
            if (!event.currentTarget.paused) return;
            setCurrentFrame(frameAtTime(frames, event.currentTarget.currentTime * 1000, durationMs, playbackFrameCount));
          }}
          onEnded={() => setPlaying(false)}
        /><canvas
          ref={overlayCanvasRef}
          className={`video-pose-overlay ${overlayEnabled ? "is-visible" : ""}`}
          style={{ transform: `translate3d(${videoTransform.x}px, ${videoTransform.y}px, 0) scale(${videoTransform.scale})` }}
        />{mode === "split" ? <span className="pane-label">标准视频</span> : null}</div> : null}
        {mode === "video" && !videoUrl ? <div className="empty-video"><Cuboid size={24} />请先导入标准动作视频</div> : null}
        {mode !== "video" ? <div className="orbit-hint">左键旋转 · 滚轮缩放 · 右键平移</div> : <div className="orbit-hint">滚轮缩放 · 右键平移 · 双击复位</div>}
      </div>
    </section>
  );
}
