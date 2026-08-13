from __future__ import annotations

import json
import math
import shutil
import subprocess
from pathlib import Path
from typing import Any, Callable

from .features import feature_from_frame
from .phases import suggest_key_phases
from .template import build_template_payload


ProgressCallback = Callable[[dict[str, Any]], None]
CORE_LANDMARK_INDICES = (11, 12, 13, 14, 15, 16, 23, 24, 25, 26, 27, 28)


def _landmark_confidence(point: Any) -> float:
    visibility = float(getattr(point, "visibility", 1.0))
    presence = float(getattr(point, "presence", 1.0))
    return min(visibility, presence)


def _inverse_normalized_coordinates(x: float, y: float, rotation: int) -> tuple[float, float]:
    """Map coordinates detected in a rotated image back to the source image."""
    if rotation == 90:
        return y, 1.0 - x
    if rotation == 180:
        return 1.0 - x, 1.0 - y
    if rotation == 270:
        return 1.0 - y, x
    return x, y


def _inverse_world_coordinates(x: float, y: float, rotation: int) -> tuple[float, float]:
    """Undo the image-plane rotation for MediaPipe world coordinates."""
    if rotation == 90:
        return y, -x
    if rotation == 180:
        return -x, -y
    if rotation == 270:
        return -y, x
    return x, y


def _clip_frame_bounds(
    source_total_frames: int,
    fps: float,
    duration_ms: int,
    clip_start_ms: int,
    clip_end_ms: int | None,
) -> tuple[int, int, int, int]:
    start_ms = max(0, min(int(clip_start_ms), duration_ms))
    end_ms = duration_ms if clip_end_ms is None else max(start_ms, min(int(clip_end_ms), duration_ms))
    start_frame = min(
        max(math.ceil(start_ms / 1000 * fps - 1e-7), 0),
        source_total_frames - 1,
    )
    end_frame = (
        source_total_frames
        if end_ms >= duration_ms
        else min(
            max(math.ceil(end_ms / 1000 * fps - 1e-7), start_frame + 1),
            source_total_frames,
        )
    )
    return start_ms, end_ms, start_frame, end_frame


def _frame_from_detection(
    results: Any,
    frame_index: int,
    source_frame_index: int,
    fps: float,
    rotation: int = 0,
) -> dict[str, Any]:
    frame = {
        "frame_index": frame_index,
        "source_frame_index": source_frame_index,
        "timestamp_ms": int(frame_index / max(fps, 1.0) * 1000),
        "keypoints": [],
        "world_keypoints": [],
        "detection_valid": False,
    }
    if results.pose_landmarks:
        pose_landmarks = results.pose_landmarks[0]
        frame["keypoints"] = []
        for point in pose_landmarks:
            x, y = _inverse_normalized_coordinates(float(point.x), float(point.y), rotation)
            frame["keypoints"].append(
                {
                    "x": x,
                    "y": y,
                    "z": point.z,
                    "visibility": point.visibility,
                    "presence": point.presence,
                }
            )
        core_confidence = [_landmark_confidence(pose_landmarks[index]) for index in CORE_LANDMARK_INDICES]
        frame["pose_confidence"] = round(sum(core_confidence) / len(core_confidence), 5)
        frame["reliable_keypoint_count"] = sum(value >= 0.35 for value in core_confidence)
        frame["detection_valid"] = frame["pose_confidence"] >= 0.45 and frame["reliable_keypoint_count"] >= 8
    if results.pose_world_landmarks:
        frame["world_keypoints"] = []
        for point in results.pose_world_landmarks[0]:
            x, y = _inverse_world_coordinates(float(point.x), float(point.y), rotation)
            frame["world_keypoints"].append(
                {"x": x, "y": y, "z": point.z, "visibility": point.visibility}
            )
    return frame


def _rotated_image(image: Any, rotation: int, cv2: Any) -> Any:
    if rotation == 90:
        return cv2.rotate(image, cv2.ROTATE_90_CLOCKWISE)
    if rotation == 180:
        return cv2.rotate(image, cv2.ROTATE_180)
    if rotation == 270:
        return cv2.rotate(image, cv2.ROTATE_90_COUNTERCLOCKWISE)
    return image


def _recover_unreliable_frame(
    initial_frame: dict[str, Any],
    image_rgb: Any,
    fallback_detector: Any,
    mp: Any,
    cv2: Any,
    frame_index: int,
    source_frame_index: int,
    fps: float,
) -> dict[str, Any]:
    """Retry an unreliable video-mode result without losing the original detection."""
    best_frame = initial_frame
    best_score = float(initial_frame.get("pose_confidence", 0.0) or 0.0)
    best_rotation = 0
    for rotation in (0, 90, 180, 270):
        candidate_image = _rotated_image(image_rgb, rotation, cv2)
        mp_image = mp.Image(image_format=mp.ImageFormat.SRGB, data=candidate_image)
        candidate = _frame_from_detection(
            fallback_detector.detect(mp_image),
            frame_index,
            source_frame_index,
            fps,
            rotation,
        )
        score = float(candidate.get("pose_confidence", 0.0) or 0.0)
        if candidate.get("detection_valid") and (not best_frame.get("detection_valid") or score > best_score):
            best_frame = candidate
            best_score = score
            best_rotation = rotation

    if best_frame is initial_frame:
        return initial_frame

    best_frame["recovered"] = True
    best_frame["recovery_method"] = "image_retry" if best_rotation == 0 else f"rotation_retry_{best_rotation}"
    best_frame["initial_pose_confidence"] = initial_frame.get("pose_confidence", 0.0)
    best_frame["initial_keypoints"] = initial_frame.get("keypoints", [])
    best_frame["initial_world_keypoints"] = initial_frame.get("world_keypoints", [])
    return best_frame


def analyze_video(
    source_video: Path,
    model_path: Path,
    output_dir: Path,
    title: str,
    action_type: str,
    clip_start_ms: int = 0,
    clip_end_ms: int | None = None,
    emit: ProgressCallback | None = None,
) -> tuple[Path, Path]:
    """Analyze a video segment and write sequence.json plus a matching video.mp4."""
    import cv2
    import mediapipe as mp
    from mediapipe.tasks import python
    from mediapipe.tasks.python import vision

    notify = emit or (lambda _event: None)
    output_dir.mkdir(parents=True, exist_ok=True)
    result_path = output_dir / "sequence.json"
    video_path = output_dir / "video.mp4"
    raw_video_path = output_dir / "video.raw.mp4"

    base_options = python.BaseOptions(model_asset_path=str(model_path))
    detector_options = vision.PoseLandmarkerOptions(
        base_options=base_options,
        running_mode=vision.RunningMode.VIDEO,
        min_pose_detection_confidence=0.6,
        min_pose_presence_confidence=0.6,
        min_tracking_confidence=0.6,
    )
    detector = vision.PoseLandmarker.create_from_options(detector_options)
    fallback_detector = None
    capture = cv2.VideoCapture(str(source_video))
    if not capture.isOpened():
        detector.close()
        raise RuntimeError("无法读取视频文件")

    fps = float(capture.get(cv2.CAP_PROP_FPS) or 30.0)
    source_total_frames = max(int(capture.get(cv2.CAP_PROP_FRAME_COUNT)), 1)
    duration_ms = int(source_total_frames / max(fps, 1.0) * 1000)
    clip_start_ms, effective_end_ms, start_frame, end_frame = _clip_frame_bounds(
        source_total_frames,
        fps,
        duration_ms,
        clip_start_ms,
        clip_end_ms,
    )
    selected_total = max(end_frame - start_frame, 1)
    width = int(capture.get(cv2.CAP_PROP_FRAME_WIDTH)) or 1280
    height = int(capture.get(cv2.CAP_PROP_FRAME_HEIGHT)) or 720
    for _ in range(start_frame):
        if not capture.grab():
            capture.release()
            detector.close()
            raise RuntimeError("无法精确定位视频裁切起点")

    writer = cv2.VideoWriter(str(raw_video_path), cv2.VideoWriter_fourcc(*"mp4v"), fps, (width, height))
    if not writer.isOpened():
        capture.release()
        detector.close()
        raise RuntimeError("无法创建标准动作视频文件")

    notify(
        {
            "type": "metadata",
            "fps": round(fps, 3),
            "source_total_frames": source_total_frames,
            "total_frames": selected_total,
            "duration_ms": int(selected_total / max(fps, 1.0) * 1000),
            "width": width,
            "height": height,
        }
    )

    sequence: list[dict[str, Any]] = []
    try:
        for relative_index, source_index in enumerate(range(start_frame, end_frame)):
            ok, image = capture.read()
            if not ok:
                break
            writer.write(image)
            image_rgb = cv2.cvtColor(image, cv2.COLOR_BGR2RGB)
            mp_image = mp.Image(image_format=mp.ImageFormat.SRGB, data=image_rgb)
            timestamp_ms = int(round(relative_index / max(fps, 1.0) * 1000))
            detection = detector.detect_for_video(mp_image, timestamp_ms)
            frame = _frame_from_detection(detection, relative_index, source_index, fps)
            if not frame["detection_valid"]:
                if fallback_detector is None:
                    fallback_detector = vision.PoseLandmarker.create_from_options(
                        vision.PoseLandmarkerOptions(
                            base_options=python.BaseOptions(model_asset_path=str(model_path)),
                            running_mode=vision.RunningMode.IMAGE,
                            min_pose_detection_confidence=0.45,
                            min_pose_presence_confidence=0.45,
                        )
                    )
                frame = _recover_unreliable_frame(
                    frame,
                    image_rgb,
                    fallback_detector,
                    mp,
                    cv2,
                    relative_index,
                    source_index,
                    fps,
                )
            sequence.append(frame)
            if relative_index % 5 == 0 or relative_index + 1 == selected_total:
                notify(
                    {
                        "type": "progress",
                        "stage": "pose",
                        "current": relative_index + 1,
                        "total": selected_total,
                        "percent": round((relative_index + 1) / selected_total * 100, 1),
                        "message": "正在提取全帧三维骨骼与常用特征",
                    }
                )
    finally:
        writer.release()
        capture.release()
        detector.close()
        if fallback_detector is not None:
            fallback_detector.close()

    if not sequence:
        raise RuntimeError("所选视频片段没有可分析帧")

    notify({"type": "progress", "stage": "video", "percent": 94, "message": "正在生成兼容播放的标准动作视频"})
    ffmpeg = shutil.which("ffmpeg")
    if ffmpeg:
        completed = subprocess.run(
            [
                ffmpeg,
                "-y",
                "-i",
                str(raw_video_path),
                "-an",
                "-c:v",
                "libx264",
                "-preset",
                "fast",
                "-crf",
                "20",
                "-pix_fmt",
                "yuv420p",
                "-movflags",
                "+faststart",
                str(video_path),
            ],
            stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL,
            check=False,
        )
        if completed.returncode != 0:
            raw_video_path.replace(video_path)
        else:
            raw_video_path.unlink(missing_ok=True)
    else:
        raw_video_path.replace(video_path)

    features = [
        feature
        for index, frame in enumerate(sequence)
        if (feature := feature_from_frame(frame, index)) is not None
    ]
    metadata = {
        "title": title or source_video.stem,
        "action_type": action_type or source_video.stem,
        "difficulty": "基础",
        "fps": round(fps, 3),
        "total_frames": len(sequence),
        "valid_frames": len(features),
        "recovered_frames": sum(bool(frame.get("recovered")) for frame in sequence),
        "unreliable_frames": sum(not bool(frame.get("detection_valid")) for frame in sequence),
        "keypoint_count": 33,
        "recommended_sampling_fps": 15,
        "source_video_name": source_video.name,
        "clip_start_ms": clip_start_ms,
        "clip_end_ms": effective_end_ms,
        "generator": "动作模板生成器 - Tauri Studio",
        "version": "2.0",
    }
    notify({"type": "progress", "stage": "phases", "percent": 96, "message": "正在检测关键阶段"})
    phases = suggest_key_phases(features, len(sequence), fps)
    payload = build_template_payload(metadata, sequence, phases)
    result_path.write_text(json.dumps(payload, ensure_ascii=False, indent=2), encoding="utf-8")
    notify({"type": "progress", "stage": "quality", "percent": 99, "message": "正在生成质量报告"})
    return result_path, video_path
