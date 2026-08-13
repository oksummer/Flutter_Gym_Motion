import json
import math
import shutil
import sys
import tempfile
import urllib.request
import zipfile
from pathlib import Path

import cv2
import mediapipe as mp
from mediapipe.tasks import python
from mediapipe.tasks.python import vision
from matplotlib.backends.backend_qtagg import FigureCanvasQTAgg
from matplotlib.figure import Figure
from PySide6.QtCore import QObject, QPoint, Qt, QThread, QTimer, Signal
from PySide6.QtGui import QCloseEvent, QColor, QFont, QImage, QPainter, QPen, QPixmap, QPolygon
from PySide6.QtWidgets import (
    QApplication,
    QComboBox,
    QDoubleSpinBox,
    QFileDialog,
    QFormLayout,
    QFrame,
    QGroupBox,
    QHBoxLayout,
    QLabel,
    QLineEdit,
    QListWidget,
    QListWidgetItem,
    QMainWindow,
    QMessageBox,
    QPlainTextEdit,
    QProgressBar,
    QPushButton,
    QSizePolicy,
    QSlider,
    QSpinBox,
    QSplitter,
    QStatusBar,
    QTabWidget,
    QTextEdit,
    QVBoxLayout,
    QWidget,
)


SCRIPT_DIR = Path(__file__).resolve().parent
MODEL_URL = (
    "https://storage.googleapis.com/mediapipe-models/pose_landmarker/"
    "pose_landmarker_heavy/float16/1/pose_landmarker_heavy.task"
)
MOTION_BUNDLE_SCHEMA = "motion_bundle.coach.v2"
REQUIRED_BUNDLE_ENTRIES = {
    "sequence.json",
    "rules.json",
    "coach_prompt.md",
    "video.mp4",
}

FEATURE_DEFINITIONS = {
    "mean_knee_angle_deg": ("平均膝关节角度", "°"),
    "left_knee_angle_deg": ("左膝关节角度", "°"),
    "right_knee_angle_deg": ("右膝关节角度", "°"),
    "mean_hip_angle_deg": ("平均髋关节角度", "°"),
    "left_hip_angle_deg": ("左髋关节角度", "°"),
    "right_hip_angle_deg": ("右髋关节角度", "°"),
    "mean_elbow_angle_deg": ("平均肘关节角度", "°"),
    "left_elbow_angle_deg": ("左肘关节角度", "°"),
    "right_elbow_angle_deg": ("右肘关节角度", "°"),
    "trunk_forward_lean_deg": ("身体前倾角", "°"),
    "trunk_lateral_lean_deg": ("身体侧倾角", "°"),
    "foot_width_norm": ("双脚间距", "×躯干尺度"),
    "hand_width_norm": ("双手间距", "×躯干尺度"),
    "wrist_above_shoulder_norm": ("手腕高出肩部", "×躯干尺度"),
    "shoulder_level_error_norm": ("肩线倾斜误差", "×躯干尺度"),
    "hip_level_error_norm": ("髋线倾斜误差", "×躯干尺度"),
    "arm_symmetry_error_norm": ("手臂左右不对称", "×躯干尺度"),
    "leg_symmetry_error_norm": ("腿部左右不对称", "×躯干尺度"),
}

RULE_OPERATORS = {
    "gt": ">",
    "gte": "≥",
    "lt": "<",
    "lte": "≤",
    "abs_diff_gt": "与标准值的差 >",
}


def create_pose_detector(model_path: Path):
    base_options = python.BaseOptions(model_asset_path=str(model_path))
    options = vision.PoseLandmarkerOptions(
        base_options=base_options,
        running_mode=vision.RunningMode.IMAGE,
        min_pose_detection_confidence=0.6,
        min_pose_presence_confidence=0.6,
        min_tracking_confidence=0.6,
    )
    return vision.PoseLandmarker.create_from_options(options)


def write_video_to_bundle(bundle: zipfile.ZipFile, source_video: Path, fps: float):
    if source_video.suffix.lower() == ".mp4":
        bundle.write(source_video, arcname="video.mp4")
        return None

    handle = tempfile.NamedTemporaryFile(prefix="template_video_", suffix=".mp4", delete=False)
    temp_path = Path(handle.name)
    handle.close()

    cap = cv2.VideoCapture(str(source_video))
    width = int(cap.get(cv2.CAP_PROP_FRAME_WIDTH)) or 1280
    height = int(cap.get(cv2.CAP_PROP_FRAME_HEIGHT)) or 720
    writer = cv2.VideoWriter(
        str(temp_path),
        cv2.VideoWriter_fourcc(*"mp4v"),
        fps if fps > 0 else 30.0,
        (width, height),
    )
    try:
        while True:
            ok, frame = cap.read()
            if not ok:
                break
            writer.write(frame)
    finally:
        cap.release()
        writer.release()

    bundle.write(temp_path, arcname="video.mp4")
    return temp_path


def read_point(point: dict, key: str) -> float:
    value = point.get(key, 0)
    return float(value) if isinstance(value, (int, float)) else 0.0


def distance3(a: dict, b: dict) -> float:
    dx = read_point(a, "x") - read_point(b, "x")
    dy = read_point(a, "y") - read_point(b, "y")
    dz = read_point(a, "z") - read_point(b, "z")
    return (dx * dx + dy * dy + dz * dz) ** 0.5


def angle_deg(a: dict, b: dict, c: dict) -> float:
    v1 = (
        read_point(a, "x") - read_point(b, "x"),
        read_point(a, "y") - read_point(b, "y"),
        read_point(a, "z") - read_point(b, "z"),
    )
    v2 = (
        read_point(c, "x") - read_point(b, "x"),
        read_point(c, "y") - read_point(b, "y"),
        read_point(c, "z") - read_point(b, "z"),
    )
    n1 = (v1[0] ** 2 + v1[1] ** 2 + v1[2] ** 2) ** 0.5
    n2 = (v2[0] ** 2 + v2[1] ** 2 + v2[2] ** 2) ** 0.5
    if n1 == 0 or n2 == 0:
        return 0.0
    cosine = max(-1.0, min(1.0, sum(v1[i] * v2[i] for i in range(3)) / (n1 * n2)))
    return math.degrees(math.acos(cosine))


def feature_from_frame(frame: dict, frame_index: int) -> dict | None:
    points = frame.get("world_keypoints") or frame.get("keypoints")
    if not isinstance(points, list) or len(points) < 29:
        return None
    try:
        ls, rs = points[11], points[12]
        le, re = points[13], points[14]
        lw, rw = points[15], points[16]
        lh, rh = points[23], points[24]
        lk, rk = points[25], points[26]
        la, ra = points[27], points[28]
    except (IndexError, TypeError):
        return None

    shoulder_width = distance3(ls, rs)
    hip_width = distance3(lh, rh)
    scale = max(shoulder_width, hip_width, 0.0001)
    shoulder_center = {
        "x": (read_point(ls, "x") + read_point(rs, "x")) / 2,
        "y": (read_point(ls, "y") + read_point(rs, "y")) / 2,
        "z": (read_point(ls, "z") + read_point(rs, "z")) / 2,
    }
    hip_center = {
        "x": (read_point(lh, "x") + read_point(rh, "x")) / 2,
        "y": (read_point(lh, "y") + read_point(rh, "y")) / 2,
        "z": (read_point(lh, "z") + read_point(rh, "z")) / 2,
    }
    wrist_center = {
        "x": (read_point(lw, "x") + read_point(rw, "x")) / 2,
        "y": (read_point(lw, "y") + read_point(rw, "y")) / 2,
        "z": (read_point(lw, "z") + read_point(rw, "z")) / 2,
    }
    ankle_center = {
        "x": (read_point(la, "x") + read_point(ra, "x")) / 2,
        "y": (read_point(la, "y") + read_point(ra, "y")) / 2,
        "z": (read_point(la, "z") + read_point(ra, "z")) / 2,
    }
    left_hand_lateral = abs(read_point(lw, "x") - shoulder_center["x"]) / scale
    right_hand_lateral = abs(read_point(rw, "x") - shoulder_center["x"]) / scale
    left_foot_lateral = abs(read_point(la, "x") - hip_center["x"]) / scale
    right_foot_lateral = abs(read_point(ra, "x") - hip_center["x"]) / scale
    left_knee_angle = angle_deg(lh, lk, la)
    right_knee_angle = angle_deg(rh, rk, ra)
    left_hip_angle = angle_deg(ls, lh, lk)
    right_hip_angle = angle_deg(rs, rh, rk)
    left_elbow_angle = angle_deg(ls, le, lw)
    right_elbow_angle = angle_deg(rs, re, rw)
    trunk_dx = shoulder_center["x"] - hip_center["x"]
    trunk_dy = shoulder_center["y"] - hip_center["y"]
    trunk_dz = shoulder_center["z"] - hip_center["z"]
    vertical = max(abs(trunk_dy), 0.0001)
    trunk_forward_lean = math.degrees(math.atan2(abs(trunk_dz), vertical))
    trunk_lateral_lean = math.degrees(math.atan2(abs(trunk_dx), vertical))
    visibility_values = [
        float(point.get("visibility", 1.0))
        for point in points
        if isinstance(point, dict) and isinstance(point.get("visibility", 1.0), (int, float))
    ]

    return {
        "frame_index": int(frame.get("frame_index", frame_index) or frame_index),
        "timestamp_ms": int(frame.get("timestamp_ms", 0) or 0),
        "foot_width_norm": round(distance3(la, ra) / scale, 5),
        "hand_width_norm": round(distance3(lw, rw) / scale, 5),
        "wrist_above_shoulder_norm": round((shoulder_center["y"] - wrist_center["y"]) / scale, 5),
        "ankle_to_hip_vertical_norm": round((ankle_center["y"] - hip_center["y"]) / scale, 5),
        "shoulder_level_error_norm": round(abs(read_point(ls, "y") - read_point(rs, "y")) / scale, 5),
        "hip_level_error_norm": round(abs(read_point(lh, "y") - read_point(rh, "y")) / scale, 5),
        "left_knee_angle_deg": round(left_knee_angle, 3),
        "right_knee_angle_deg": round(right_knee_angle, 3),
        "mean_knee_angle_deg": round((left_knee_angle + right_knee_angle) / 2, 3),
        "left_hip_angle_deg": round(left_hip_angle, 3),
        "right_hip_angle_deg": round(right_hip_angle, 3),
        "mean_hip_angle_deg": round((left_hip_angle + right_hip_angle) / 2, 3),
        "left_elbow_angle_deg": round(left_elbow_angle, 3),
        "right_elbow_angle_deg": round(right_elbow_angle, 3),
        "mean_elbow_angle_deg": round((left_elbow_angle + right_elbow_angle) / 2, 3),
        "trunk_forward_lean_deg": round(trunk_forward_lean, 3),
        "trunk_lateral_lean_deg": round(trunk_lateral_lean, 3),
        "arm_symmetry_error_norm": round(abs(left_hand_lateral - right_hand_lateral), 5),
        "leg_symmetry_error_norm": round(abs(left_foot_lateral - right_foot_lateral), 5),
        "visibility_avg": round(sum(visibility_values) / max(len(visibility_values), 1), 5),
    }


def build_quality_report(features: list[dict], metadata: dict) -> dict:
    def values(key: str) -> list[float]:
        return [float(row[key]) for row in features if isinstance(row.get(key), (int, float))]

    def avg(key: str) -> float:
        rows = values(key)
        return round(sum(rows) / len(rows), 5) if rows else 0.0

    def min_value(key: str) -> float:
        rows = values(key)
        return round(min(rows), 5) if rows else 0.0

    def max_value(key: str) -> float:
        rows = values(key)
        return round(max(rows), 5) if rows else 0.0

    return {
        "template_type": metadata.get("action_type", "unknown"),
        "source_landmarks": "world_keypoints/keypoints",
        "frames": len(features),
        "duration_ms": int(features[-1].get("timestamp_ms", 0)) if features else 0,
        "valid_frame_ratio": round(len(features) / max(int(metadata.get("total_frames", len(features)) or len(features)), 1), 5),
        "visibility_avg": avg("visibility_avg"),
        "foot_width_min": min_value("foot_width_norm"),
        "foot_width_max": max_value("foot_width_norm"),
        "hand_width_min": min_value("hand_width_norm"),
        "hand_width_max": max_value("hand_width_norm"),
        "mean_knee_angle_min_deg": min_value("mean_knee_angle_deg"),
        "mean_knee_angle_max_deg": max_value("mean_knee_angle_deg"),
        "mean_hip_angle_min_deg": min_value("mean_hip_angle_deg"),
        "mean_hip_angle_max_deg": max_value("mean_hip_angle_deg"),
        "trunk_forward_lean_max_deg": max_value("trunk_forward_lean_deg"),
        "trunk_lateral_lean_max_deg": max_value("trunk_lateral_lean_deg"),
        "mean_shoulder_level_error_norm": avg("shoulder_level_error_norm"),
        "mean_arm_symmetry_error_norm": avg("arm_symmetry_error_norm"),
        "mean_leg_symmetry_error_norm": avg("leg_symmetry_error_norm"),
        "recommended_mobile_sampling_fps": int(metadata.get("recommended_sampling_fps", 15) or 15),
        "dtw_feature_weights": {
            "foot_width_norm": 1.25,
            "hand_width_norm": 1.15,
            "wrist_above_shoulder_norm": 1.0,
            "shoulder_level_error_norm": 0.6,
            "arm_symmetry_error_norm": 0.85,
            "leg_symmetry_error_norm": 0.85,
        },
    }


def suggest_key_phases(features: list[dict], total_frames: int, fps: float) -> list[dict]:
    if not features:
        return []

    minimum_spacing = max(int(fps * 0.35), 4)
    radius = max(int(fps * 0.2), 3)
    suggestions = []

    def extrema(metric: str, mode: str, count: int):
        rows = [row for row in features if isinstance(row.get(metric), (int, float))]
        if not rows:
            return []
        local = []
        for index, row in enumerate(rows):
            value = float(row[metric])
            left = float(rows[max(0, index - 2)][metric])
            right = float(rows[min(len(rows) - 1, index + 2)][metric])
            is_peak = value <= left and value <= right if mode == "min" else value >= left and value >= right
            if is_peak:
                local.append(row)
        pool = local or rows
        pool = sorted(pool, key=lambda row: float(row[metric]), reverse=mode == "max")
        selected = []
        for row in pool:
            frame = int(row.get("frame_index", 0))
            if any(abs(frame - int(item.get("frame_index", 0))) < minimum_spacing for item in selected):
                continue
            selected.append(row)
            if len(selected) >= count:
                break
        return selected

    specs = (
        ("mean_knee_angle_deg", "min", 3, "最低点", "lowest", 1),
        ("wrist_above_shoulder_norm", "max", 3, "手臂最高点", "arms_high", 2),
        ("foot_width_norm", "max", 3, "最大展开点", "widest", 3),
        ("mean_knee_angle_deg", "max", 2, "伸展点", "extension", 4),
        ("trunk_forward_lean_deg", "max", 2, "最大前倾点", "forward_lean", 5),
    )
    for metric, mode, count, label, category, priority in specs:
        for row in extrema(metric, mode, count):
            frame = int(row.get("frame_index", 0))
            if any(abs(frame - item["peak_frame"]) <= 2 and item["category"] == category for item in suggestions):
                continue
            suggestions.append({
                "label": label,
                "category": category,
                "start_frame": max(frame - radius, 0),
                "peak_frame": frame,
                "end_frame": min(frame + radius, max(total_frames - 1, 0)),
                "peak_timestamp_ms": int(frame / max(fps, 1.0) * 1000),
                "suggested_by": metric,
                "standard_value": round(float(row[metric]), 3),
                "source": "auto",
                "priority": priority,
            })

    merged = []
    merge_distance = max(int(fps * 0.18), 3)
    for item in sorted(suggestions, key=lambda row: row["priority"]):
        if any(abs(item["peak_frame"] - kept["peak_frame"]) <= merge_distance for kept in merged):
            continue
        merged.append(item)
    suggestions = sorted(merged[:8], key=lambda item: item["peak_frame"])
    counts = {}
    for item in suggestions:
        category = item["category"]
        counts[category] = counts.get(category, 0) + 1
        suffix = counts[category]
        item["id"] = f"{category}_{suffix}"
        if sum(1 for row in suggestions if row["category"] == category) > 1:
            item["label"] = f"{item['label']} {suffix}"
        item.pop("priority", None)
    return suggestions


def enrich_template_payload(metadata: dict, sequence: list[dict], phases: list[dict]) -> tuple[dict, dict, dict]:
    metadata = dict(metadata)
    metadata.setdefault("action_type", metadata.get("title", "unknown"))
    metadata.setdefault("difficulty", "基础")
    metadata.setdefault("recommended_sampling_fps", 15)

    full_features = [
        feature
        for index, frame in enumerate(sequence)
        if (feature := feature_from_frame(frame, index)) is not None
    ]
    fps = float(metadata.get("fps", 30.0) or 30.0)
    sampling_fps = int(metadata.get("recommended_sampling_fps", 15) or 15)
    step = max(1, round(fps / max(sampling_fps, 1)))
    sampled_features = full_features[::step] if full_features else []
    quality_report = build_quality_report(full_features, metadata)
    payload = {
        "schema": MOTION_BUNDLE_SCHEMA,
        "metadata": metadata,
        "sequence": sequence,
        "feature_schema": {
            "version": "2.0",
            "sampling_fps": sampling_fps,
            "coordinate_source": "world_keypoints/keypoints",
        },
        "feature_sequence": sampled_features,
        "feature_sequence_full_fps": full_features,
        "template_phases": phases,
        "quality_report": quality_report,
    }
    return metadata, payload, quality_report


def frame_from_detection(results, frame_idx: int, fps: float) -> dict:
    frame_data = {
        "frame_index": frame_idx,
        "timestamp_ms": int((frame_idx / max(fps, 1.0)) * 1000),
        "keypoints": [],
        "world_keypoints": [],
        "detection_valid": False,
    }
    if results.pose_landmarks:
        frame_data["keypoints"] = [
            {
                "x": landmark.x,
                "y": landmark.y,
                "z": landmark.z,
                "visibility": landmark.visibility,
            }
            for landmark in results.pose_landmarks[0]
        ]
        frame_data["detection_valid"] = True
    if results.pose_world_landmarks:
        frame_data["world_keypoints"] = [
            {
                "x": landmark.x,
                "y": landmark.y,
                "z": landmark.z,
                "visibility": landmark.visibility,
            }
            for landmark in results.pose_world_landmarks[0]
        ]
    return frame_data


class AnalysisWorker(QObject):
    progress = Signal(int, int, str)
    finished = Signal(object, object, object, object)
    failed = Signal(str)

    def __init__(self, model_path: Path, source_video: Path, metadata: dict):
        super().__init__()
        self.model_path = model_path
        self.source_video = source_video
        self.metadata = metadata
        self.cancelled = False

    def request_cancel(self):
        self.cancelled = True

    def run(self):
        detector = None
        cap = None
        try:
            detector = create_pose_detector(self.model_path)
            cap = cv2.VideoCapture(str(self.source_video))
            if not cap.isOpened():
                raise RuntimeError("无法读取视频文件。")
            fps = cap.get(cv2.CAP_PROP_FPS)
            fps = fps if fps and fps > 0 else float(self.metadata.get("fps", 30.0) or 30.0)
            total_frames = max(int(cap.get(cv2.CAP_PROP_FRAME_COUNT)), 1)
            sequence = []
            frame_idx = 0
            while not self.cancelled:
                ok, frame = cap.read()
                if not ok:
                    break
                image_rgb = cv2.cvtColor(frame, cv2.COLOR_BGR2RGB)
                mp_image = mp.Image(image_format=mp.ImageFormat.SRGB, data=image_rgb)
                sequence.append(frame_from_detection(detector.detect(mp_image), frame_idx, fps))
                frame_idx += 1
                if frame_idx % 6 == 0 or frame_idx == total_frames:
                    self.progress.emit(frame_idx, total_frames, "正在分析全片骨架与特征...")
            if self.cancelled:
                return
            features = [
                feature
                for index, frame in enumerate(sequence)
                if (feature := feature_from_frame(frame, index)) is not None
            ]
            metadata = dict(self.metadata)
            metadata.update(
                fps=round(fps, 2),
                total_frames=total_frames,
                valid_frames=len(features),
                keypoint_count=33,
                generator="动作模板生成器 - Coach Studio",
                version="2.0",
            )
            phases = suggest_key_phases(features, total_frames, fps)
            self.finished.emit(metadata, sequence, features, phases)
        except Exception as exc:
            if not self.cancelled:
                self.failed.emit(str(exc))
        finally:
            if cap:
                cap.release()
            if detector:
                detector.close()


class ExportWorker(QObject):
    progress = Signal(int, int, str)
    finished = Signal(object, object, object, object)
    failed = Signal(str)

    def __init__(
        self,
        model_path: Path,
        source_video: Path,
        save_path: Path,
        metadata: dict,
        kb_content: str,
        knowledge_rules: list[dict],
        template_phases: list[dict],
    ):
        super().__init__()
        self.model_path = model_path
        self.source_video = source_video
        self.save_path = save_path
        self.metadata = metadata
        self.kb_content = kb_content
        self.knowledge_rules = knowledge_rules
        self.template_phases = template_phases

    def run(self):
        detector = None
        cap = None
        temp_video_path = None
        try:
            detector = create_pose_detector(self.model_path)
            cap = cv2.VideoCapture(str(self.source_video))
            if not cap.isOpened():
                raise RuntimeError("无法读取视频文件。")

            fps = cap.get(cv2.CAP_PROP_FPS)
            fps = fps if fps and fps > 0 else float(self.metadata.get("fps", 30.0) or 30.0)
            total_frames = max(int(cap.get(cv2.CAP_PROP_FRAME_COUNT)), 1)

            sequence = []
            frame_idx = 0
            while True:
                ok, frame = cap.read()
                if not ok:
                    break

                image_rgb = cv2.cvtColor(frame, cv2.COLOR_BGR2RGB)
                mp_image = mp.Image(image_format=mp.ImageFormat.SRGB, data=image_rgb)
                sequence.append(frame_from_detection(detector.detect(mp_image), frame_idx, fps))

                frame_idx += 1
                if frame_idx % 6 == 0 or frame_idx == total_frames:
                    self.progress.emit(frame_idx, total_frames, "正在提取动作序列...")

            metadata = dict(self.metadata)
            metadata["fps"] = round(fps, 2)
            metadata["total_frames"] = total_frames
            metadata["valid_frames"] = sum(1 for frame in sequence if frame.get("detection_valid"))
            metadata["keypoint_count"] = 33
            metadata["generator"] = "动作模板生成器 - Coach Studio"
            metadata["version"] = "2.0"

            metadata, payload, _quality_report = enrich_template_payload(
                metadata,
                sequence,
                self.template_phases,
            )

            with zipfile.ZipFile(self.save_path, "w", compression=zipfile.ZIP_DEFLATED) as bundle:
                bundle.writestr("sequence.json", json.dumps(payload, ensure_ascii=False, indent=2))
                bundle.writestr("coach_prompt.md", self.kb_content)
                bundle.writestr("rules.json", json.dumps(self.knowledge_rules, ensure_ascii=False, indent=2))
                temp_video_path = write_video_to_bundle(bundle, self.source_video, fps)

            self.finished.emit(metadata, sequence, self.kb_content, self.save_path)
        except Exception as exc:
            self.failed.emit(str(exc))
        finally:
            if cap:
                cap.release()
            if detector:
                detector.close()
            if temp_video_path and temp_video_path.exists():
                temp_video_path.unlink(missing_ok=True)


class MarkedTimelineSlider(QSlider):
    markerSelected = Signal(str)
    markerMoved = Signal(str, int)

    def __init__(self, orientation, parent=None):
        super().__init__(orientation, parent)
        self.markers = []
        self.selected_marker_id = None
        self.dragging_marker_id = None
        self.setMinimumHeight(54)
        self.setMouseTracking(True)

    def set_markers(self, markers: list[dict], selected_id: str | None = None):
        self.markers = [dict(marker) for marker in markers]
        self.selected_marker_id = selected_id
        self.update()

    def _frame_to_x(self, frame: int) -> int:
        span = max(self.maximum() - self.minimum(), 1)
        return 12 + round((frame - self.minimum()) / span * max(self.width() - 24, 1))

    def _x_to_frame(self, x: int) -> int:
        ratio = (x - 12) / max(self.width() - 24, 1)
        value = self.minimum() + ratio * max(self.maximum() - self.minimum(), 1)
        return max(self.minimum(), min(self.maximum(), round(value)))

    def _marker_at(self, x: int):
        if not self.markers:
            return None
        marker = min(self.markers, key=lambda item: abs(self._frame_to_x(item["peak_frame"]) - x))
        return marker if abs(self._frame_to_x(marker["peak_frame"]) - x) <= 10 else None

    def paintEvent(self, event):
        super().paintEvent(event)
        painter = QPainter(self)
        painter.setRenderHint(QPainter.Antialiasing)
        for index, marker in enumerate(self.markers):
            x = self._frame_to_x(int(marker.get("peak_frame", 0)))
            selected = marker.get("id") == self.selected_marker_id
            color = QColor("#F3B562" if marker.get("source") == "manual" else "#28B6A3")
            if selected:
                color = QColor("#FFFFFF")
            painter.setPen(QPen(color, 2 if selected else 1))
            painter.drawLine(x, 17, x, self.height() - 9)
            painter.setBrush(color)
            painter.drawPolygon(QPolygon([QPoint(x - 5, 14), QPoint(x + 5, 14), QPoint(x, 21)]))
            if selected or len(self.markers) <= 5:
                painter.setPen(color)
                label = str(marker.get("label", "关键帧"))
                text_x = max(2, min(x - 34, self.width() - 74))
                painter.drawText(text_x, 11 + (index % 2) * 11, label[:8])
        painter.end()

    def mousePressEvent(self, event):
        marker = self._marker_at(round(event.position().x()))
        if marker:
            self.dragging_marker_id = marker["id"]
            self.selected_marker_id = marker["id"]
            self.markerSelected.emit(marker["id"])
            self.update()
            event.accept()
            return
        super().mousePressEvent(event)

    def mouseMoveEvent(self, event):
        if self.dragging_marker_id:
            frame = self._x_to_frame(round(event.position().x()))
            for marker in self.markers:
                if marker.get("id") == self.dragging_marker_id:
                    marker["peak_frame"] = frame
                    break
            self.setValue(frame)
            self.markerMoved.emit(self.dragging_marker_id, frame)
            self.update()
            event.accept()
            return
        super().mouseMoveEvent(event)

    def mouseReleaseEvent(self, event):
        if self.dragging_marker_id:
            self.dragging_marker_id = None
            event.accept()
            return
        super().mouseReleaseEvent(event)


class PoseTemplateStudio(QMainWindow):
    POSE_CONNECTIONS = [
        (0, 1), (1, 2), (2, 3), (3, 7), (0, 4), (4, 5), (5, 6), (6, 8),
        (9, 10), (11, 12), (11, 13), (13, 15), (15, 17), (15, 19), (15, 21),
        (17, 19), (12, 14), (14, 16), (16, 18), (16, 20), (16, 22), (18, 20),
        (11, 23), (12, 24), (23, 24), (23, 25), (24, 26), (25, 27), (26, 28),
        (27, 29), (28, 30), (29, 31), (30, 32), (27, 31), (28, 32),
    ]

    def __init__(self):
        super().__init__()
        self.model_path = SCRIPT_DIR / "pose_landmarker_heavy.task"
        self.temp_dirs = []

        self.video_path = None
        self.cap = None
        self.fps = 30.0
        self.total_frames = 0
        self.current_frame_idx = 0
        self.is_exporting = False
        self.is_scrubbing = False
        self.is_playing = False

        self.current_results = None
        self.last_frame_landmarks = None
        self.last_world_landmarks = None

        self.template_sequence = []
        self.template_metadata = {}
        self.template_kb = ""
        self.template_rules = []
        self.template_phases = []
        self.template_features = []
        self.selected_phase_id = None
        self.selected_rule_id = None
        self.is_analyzing = False

        self.view_elev = 18
        self.view_azim = -64

        self.preview_detector = None
        self.export_thread = None
        self.export_worker = None
        self.analysis_thread = None
        self.analysis_worker = None

        self.playback_timer = QTimer(self)
        self.playback_timer.timeout.connect(self._advance_playback)
        self.scrub_timer = QTimer(self)
        self.scrub_timer.setSingleShot(True)
        self.scrub_timer.timeout.connect(self._show_current_frame)

        self.resize_timer = QTimer(self)
        self.resize_timer.setSingleShot(True)
        self.resize_timer.timeout.connect(self._refresh_preview_after_resize)

        self.setWindowTitle("动作模板生成器")
        self.resize(1620, 980)
        self.setMinimumSize(1380, 860)
        self._apply_styles()
        self._ensure_model_exists()
        self.preview_detector = create_pose_detector(self.model_path)
        self._build_ui()
        self._reset_template_state()
        self._show_empty_preview()
        self._render_3d_skeleton(None)
        self._set_status("准备就绪。请先打开一个标准动作视频，或导入现有 .mb 模板包。")

    def _apply_styles(self):
        self.setStyleSheet(
            """
            QMainWindow, QWidget {
                background: #10151C;
                color: #F4F7FA;
                font-family: "Segoe UI";
                font-size: 13px;
            }
            QFrame#Card {
                background: #171E27;
                border: 1px solid #273241;
                border-radius: 16px;
            }
            QFrame#Surface {
                background: #0A0F14;
                border: 1px solid #1B2531;
                border-radius: 14px;
            }
            QLabel#Title {
                font-size: 26px;
                font-weight: 700;
                color: #F4F7FA;
            }
            QLabel#Subtitle {
                font-size: 13px;
                color: #97A5B3;
            }
            QLabel#CardTitle {
                font-size: 15px;
                font-weight: 600;
                color: #F4F7FA;
            }
            QLabel#Muted {
                color: #97A5B3;
            }
            QPushButton {
                background: #202A36;
                border: 1px solid #2F3A49;
                border-radius: 10px;
                padding: 9px 14px;
                color: #F4F7FA;
                font-weight: 500;
            }
            QPushButton:hover {
                background: #263140;
            }
            QPushButton:disabled {
                color: #74808D;
                background: #171E27;
                border-color: #222D3A;
            }
            QPushButton#accent {
                background: #28B6A3;
                border: 1px solid #28B6A3;
                color: white;
                font-weight: 700;
            }
            QPushButton#accent:hover {
                background: #229C8C;
            }
            QSlider::groove:horizontal {
                border: 0px;
                height: 8px;
                background: #25303D;
                border-radius: 4px;
            }
            QSlider::handle:horizontal {
                background: #28B6A3;
                border: 0px;
                width: 18px;
                margin: -6px 0;
                border-radius: 9px;
            }
            QTabWidget::pane {
                border: 1px solid #273241;
                top: -1px;
                background: #171E27;
                border-radius: 0 0 16px 16px;
            }
            QTabBar::tab {
                background: #1D2631;
                color: #97A5B3;
                border: 1px solid #273241;
                border-bottom: 0px;
                border-top-left-radius: 10px;
                border-top-right-radius: 10px;
                padding: 10px 16px;
                margin-right: 4px;
            }
            QTabBar::tab:selected {
                background: #171E27;
                color: #F4F7FA;
            }
            QTextEdit, QPlainTextEdit, QLineEdit, QComboBox, QSpinBox, QDoubleSpinBox, QListWidget {
                background: #1D2631;
                border: 1px solid #2A3441;
                border-radius: 8px;
                color: #F4F7FA;
                selection-background-color: #28B6A3;
                selection-color: white;
                padding: 8px;
                font-family: "Consolas";
                font-size: 13px;
            }
            QListWidget::item {
                min-height: 28px;
                padding: 4px 6px;
            }
            QListWidget::item:selected {
                background: #284B4B;
                color: #FFFFFF;
            }
            QComboBox QAbstractItemView {
                background: #1D2631;
                color: #F4F7FA;
                selection-background-color: #284B4B;
            }
            QStatusBar {
                background: #0D1218;
                color: #97A5B3;
                border-top: 1px solid #1A2430;
            }
            QProgressBar {
                background: #1D2631;
                border: 1px solid #2A3441;
                border-radius: 8px;
                text-align: center;
                color: #F4F7FA;
            }
            QProgressBar::chunk {
                background: #28B6A3;
                border-radius: 8px;
            }
            """
        )

    def _build_ui(self):
        central = QWidget()
        self.setCentralWidget(central)
        root = QVBoxLayout(central)
        root.setContentsMargins(16, 16, 16, 16)
        root.setSpacing(12)

        root.addWidget(self._build_header_card())

        workspace = QSplitter(Qt.Horizontal)
        workspace.setChildrenCollapsible(False)
        workspace.addWidget(self._build_left_workspace())
        workspace.addWidget(self._build_right_workspace())
        workspace.setStretchFactor(0, 11)
        workspace.setStretchFactor(1, 10)
        root.addWidget(workspace, 1)

        status = QStatusBar()
        self.setStatusBar(status)
        self.progress_bar = QProgressBar()
        self.progress_bar.setFixedWidth(220)
        self.progress_bar.setValue(0)
        self.progress_bar.setTextVisible(True)
        status.addPermanentWidget(self.progress_bar)

    def _build_header_card(self):
        card = self._make_card()
        layout = QHBoxLayout(card)
        layout.setContentsMargins(18, 18, 18, 18)
        layout.setSpacing(16)

        text_col = QVBoxLayout()
        title = QLabel("动作模板生成器")
        title.setObjectName("Title")
        subtitle = QLabel(
            "全片提取 3D 骨架与常用特征，自动建议关键阶段，再由教练配置纠错规则和大模型提示词。"
        )
        subtitle.setObjectName("Subtitle")
        subtitle.setWordWrap(True)
        text_col.addWidget(title)
        text_col.addWidget(subtitle)
        layout.addLayout(text_col, 1)

        button_row = QHBoxLayout()
        button_row.setSpacing(8)

        self.open_video_btn = QPushButton("打开视频")
        self.open_video_btn.clicked.connect(self._choose_video)
        button_row.addWidget(self.open_video_btn)

        self.import_bundle_btn = QPushButton("导入 .mb")
        self.import_bundle_btn.clicked.connect(self.import_template_mb)
        button_row.addWidget(self.import_bundle_btn)

        self.analyze_btn = QPushButton("分析全片")
        self.analyze_btn.clicked.connect(self._start_video_analysis)
        self.analyze_btn.setEnabled(False)
        button_row.addWidget(self.analyze_btn)

        self.generate_btn = QPushButton("完成并导出")
        self.generate_btn.setObjectName("accent")
        self.generate_btn.clicked.connect(self.fast_export_template)
        self.generate_btn.setEnabled(False)
        button_row.addWidget(self.generate_btn)

        self.export_current_btn = QPushButton("另存模板副本")
        self.export_current_btn.clicked.connect(self.export_current_template)
        self.export_current_btn.setEnabled(False)
        button_row.addWidget(self.export_current_btn)

        layout.addLayout(button_row)
        return card

    def _build_left_workspace(self):
        container = QWidget()
        layout = QVBoxLayout(container)
        layout.setContentsMargins(0, 0, 0, 0)
        layout.setSpacing(12)

        layout.addWidget(self._build_video_card(), 1)
        layout.addWidget(self._build_transport_card())
        layout.addWidget(self._build_template_state_card())
        return container

    def _build_right_workspace(self):
        tabs = QTabWidget()
        tabs.addTab(self._build_3d_card(), "3D 预览")
        tabs.addTab(self._build_coach_panel(), "阶段与纠错")
        tabs.addTab(self._build_editor_card(), "模板编辑")
        self.right_workspace_tabs = tabs
        return tabs

    def _build_video_card(self):
        card = self._make_card()
        layout = QVBoxLayout(card)
        layout.setContentsMargins(16, 16, 16, 16)
        layout.setSpacing(10)

        header = QHBoxLayout()
        title_col = QVBoxLayout()
        label = QLabel("视频预览")
        label.setObjectName("CardTitle")
        self.video_info_label = QLabel("未加载视频")
        self.video_info_label.setObjectName("Muted")
        title_col.addWidget(label)
        title_col.addWidget(self.video_info_label)
        header.addLayout(title_col, 1)

        detect_col = QVBoxLayout()
        self.detect_info_label = QLabel("关键点 0 | 未检测")
        detect_font = QFont("Segoe UI", 10)
        detect_font.setBold(True)
        self.detect_info_label.setFont(detect_font)
        self.frame_info_label = QLabel("帧 0 / 0")
        self.frame_info_label.setObjectName("Muted")
        detect_col.addWidget(self.detect_info_label, 0, Qt.AlignRight)
        detect_col.addWidget(self.frame_info_label, 0, Qt.AlignRight)
        header.addLayout(detect_col)
        layout.addLayout(header)

        surface = self._make_surface()
        surface_layout = QVBoxLayout(surface)
        surface_layout.setContentsMargins(12, 12, 12, 12)
        self.video_preview = QLabel()
        self.video_preview.setAlignment(Qt.AlignCenter)
        self.video_preview.setMinimumSize(720, 460)
        self.video_preview.setWordWrap(True)
        self.video_preview.setSizePolicy(QSizePolicy.Expanding, QSizePolicy.Expanding)
        surface_layout.addWidget(self.video_preview)
        layout.addWidget(surface, 1)
        return card

    def _build_transport_card(self):
        card = self._make_card()
        layout = QVBoxLayout(card)
        layout.setContentsMargins(16, 16, 16, 16)
        layout.setSpacing(10)

        top = QHBoxLayout()
        self.back_second_btn = QPushButton("-1 秒")
        self.back_second_btn.clicked.connect(lambda: self._seek_seconds(-1))
        self.back_second_btn.setEnabled(False)
        top.addWidget(self.back_second_btn)

        self.prev_frame_btn = QPushButton("上一帧")
        self.prev_frame_btn.clicked.connect(lambda: self._step_frame(-1))
        self.prev_frame_btn.setEnabled(False)
        top.addWidget(self.prev_frame_btn)

        self.play_btn = QPushButton("播放")
        self.play_btn.setObjectName("accent")
        self.play_btn.clicked.connect(self._toggle_playback)
        self.play_btn.setEnabled(False)
        top.addWidget(self.play_btn)

        self.next_frame_btn = QPushButton("下一帧")
        self.next_frame_btn.clicked.connect(lambda: self._step_frame(1))
        self.next_frame_btn.setEnabled(False)
        top.addWidget(self.next_frame_btn)

        self.forward_second_btn = QPushButton("+1 秒")
        self.forward_second_btn.clicked.connect(lambda: self._seek_seconds(1))
        self.forward_second_btn.setEnabled(False)
        top.addWidget(self.forward_second_btn)
        top.addStretch(1)

        self.time_info_label = QLabel("00:00.00 / 00:00.00")
        self.time_info_label.setObjectName("Muted")
        top.addWidget(self.time_info_label)
        layout.addLayout(top)

        self.frame_slider = MarkedTimelineSlider(Qt.Horizontal)
        self.frame_slider.setRange(0, 0)
        self.frame_slider.setEnabled(False)
        self.frame_slider.sliderPressed.connect(self._on_slider_pressed)
        self.frame_slider.sliderReleased.connect(self._on_slider_released)
        self.frame_slider.valueChanged.connect(self._on_slider_value_changed)
        self.frame_slider.markerSelected.connect(self._select_phase)
        self.frame_slider.markerMoved.connect(self._move_phase_marker)
        layout.addWidget(self.frame_slider)
        return card

    def _build_template_state_card(self):
        card = self._make_card()
        layout = QVBoxLayout(card)
        layout.setContentsMargins(16, 16, 16, 16)
        layout.setSpacing(10)

        label = QLabel("模板状态")
        label.setObjectName("CardTitle")
        layout.addWidget(label)

        self.template_state_label = QLabel()
        self.template_state_label.setObjectName("Muted")
        self.template_state_label.setWordWrap(True)
        layout.addWidget(self.template_state_label)
        return card

    def _build_3d_card(self):
        card = self._make_card()
        layout = QVBoxLayout(card)
        layout.setContentsMargins(16, 16, 16, 16)
        layout.setSpacing(10)

        top = QHBoxLayout()
        title_col = QVBoxLayout()
        label = QLabel("3D 骨架预览")
        label.setObjectName("CardTitle")
        desc = QLabel("拖动右侧画布可自由旋转视角，播放与拖帧时会保持当前观察角度。")
        desc.setObjectName("Muted")
        desc.setWordWrap(True)
        title_col.addWidget(label)
        title_col.addWidget(desc)
        top.addLayout(title_col, 1)

        for text, elev, azim in (
            ("正视", 12, -90),
            ("侧视", 12, 0),
            ("俯视", 88, -90),
            ("等轴测", 18, -64),
        ):
            btn = QPushButton(text)
            btn.clicked.connect(lambda _checked=False, e=elev, a=azim: self._set_3d_view(e, a))
            top.addWidget(btn)
        layout.addLayout(top)

        surface = self._make_surface()
        surface_layout = QVBoxLayout(surface)
        surface_layout.setContentsMargins(10, 10, 10, 10)
        surface_layout.setSpacing(0)

        self.figure = Figure(figsize=(6.8, 6.2), dpi=100, facecolor="#0A0F14")
        self.ax = self.figure.add_subplot(111, projection="3d")
        self.canvas_3d = FigureCanvasQTAgg(self.figure)
        self.canvas_3d.setMinimumHeight(520)
        self.canvas_3d.mpl_connect("button_release_event", self._remember_current_view)
        self.canvas_3d.mpl_connect("motion_notify_event", self._track_3d_motion)
        surface_layout.addWidget(self.canvas_3d)
        layout.addWidget(surface, 1)
        return card

    def _build_coach_panel(self):
        page = QWidget()
        root = QVBoxLayout(page)
        root.setContentsMargins(12, 12, 12, 12)
        root.setSpacing(10)

        title = QLabel("关键阶段与纠错规则")
        title.setObjectName("CardTitle")
        root.addWidget(title)
        desc = QLabel("选择时间轴标记查看该帧标准数据；拖动标记微调位置，再用表单定义学生动作触发条件。")
        desc.setObjectName("Muted")
        desc.setWordWrap(True)
        root.addWidget(desc)

        splitter = QSplitter(Qt.Vertical)
        splitter.setChildrenCollapsible(False)

        phase_box = QGroupBox("关键阶段")
        phase_layout = QHBoxLayout(phase_box)
        phase_layout.setContentsMargins(12, 18, 12, 12)
        phase_layout.setSpacing(12)

        phase_left = QVBoxLayout()
        self.phase_list = QListWidget()
        self.phase_list.currentItemChanged.connect(self._on_phase_list_changed)
        phase_left.addWidget(self.phase_list, 1)
        phase_buttons = QHBoxLayout()
        add_phase_btn = QPushButton("当前帧新建")
        add_phase_btn.clicked.connect(self._add_manual_phase)
        phase_buttons.addWidget(add_phase_btn)
        delete_phase_btn = QPushButton("删除阶段")
        delete_phase_btn.clicked.connect(self._delete_selected_phase)
        phase_buttons.addWidget(delete_phase_btn)
        phase_left.addLayout(phase_buttons)
        phase_layout.addLayout(phase_left, 2)

        phase_right = QVBoxLayout()
        phase_form = QFormLayout()
        self.phase_name_input = QLineEdit()
        self.phase_name_input.editingFinished.connect(self._update_selected_phase_from_form)
        phase_form.addRow("阶段名称", self.phase_name_input)
        self.phase_category_input = QLineEdit()
        self.phase_category_input.editingFinished.connect(self._update_selected_phase_from_form)
        phase_form.addRow("规则分类", self.phase_category_input)
        self.phase_start_spin = QSpinBox()
        self.phase_peak_spin = QSpinBox()
        self.phase_end_spin = QSpinBox()
        for spin in (self.phase_start_spin, self.phase_peak_spin, self.phase_end_spin):
            spin.setRange(0, 0)
            spin.valueChanged.connect(self._update_selected_phase_from_form)
        phase_form.addRow("起始帧", self.phase_start_spin)
        phase_form.addRow("关键帧", self.phase_peak_spin)
        phase_form.addRow("结束帧", self.phase_end_spin)
        phase_right.addLayout(phase_form)
        standard_title = QLabel("当前标准数据")
        standard_title.setObjectName("CardTitle")
        phase_right.addWidget(standard_title)
        self.standard_feature_list = QListWidget()
        self.standard_feature_list.setMinimumHeight(120)
        phase_right.addWidget(self.standard_feature_list, 1)
        phase_layout.addLayout(phase_right, 3)
        splitter.addWidget(phase_box)

        rule_box = QGroupBox("动作纠错规则")
        rule_layout = QVBoxLayout(rule_box)
        rule_layout.setContentsMargins(12, 18, 12, 12)
        rule_layout.setSpacing(8)

        self.rule_list = QListWidget()
        self.rule_list.setMaximumHeight(110)
        self.rule_list.currentItemChanged.connect(self._on_rule_list_changed)
        rule_layout.addWidget(self.rule_list)

        rule_form = QFormLayout()
        self.rule_metric_combo = QComboBox()
        for key, (label, unit) in FEATURE_DEFINITIONS.items():
            self.rule_metric_combo.addItem(f"{label}（{unit}）", key)
        self.rule_metric_combo.currentIndexChanged.connect(self._refresh_rule_preview)
        rule_form.addRow("学生指标", self.rule_metric_combo)

        self.rule_operator_combo = QComboBox()
        for key, label in RULE_OPERATORS.items():
            self.rule_operator_combo.addItem(label, key)
        self.rule_operator_combo.currentIndexChanged.connect(self._refresh_rule_preview)
        rule_form.addRow("判断条件", self.rule_operator_combo)

        self.rule_threshold_spin = QDoubleSpinBox()
        self.rule_threshold_spin.setRange(-1000, 1000)
        self.rule_threshold_spin.setDecimals(3)
        self.rule_threshold_spin.setSingleStep(1.0)
        self.rule_threshold_spin.valueChanged.connect(self._refresh_rule_preview)
        rule_form.addRow("阈值", self.rule_threshold_spin)

        self.rule_severity_combo = QComboBox()
        self.rule_severity_combo.addItem("轻微", "low")
        self.rule_severity_combo.addItem("中等", "medium")
        self.rule_severity_combo.addItem("严重", "high")
        rule_form.addRow("严重程度", self.rule_severity_combo)

        self.rule_message_input = QTextEdit()
        self.rule_message_input.setMaximumHeight(78)
        self.rule_message_input.setPlaceholderText("例如：下蹲深度不够，请继续屈膝降低重心。")
        rule_form.addRow("纠正建议", self.rule_message_input)
        rule_layout.addLayout(rule_form)

        self.rule_preview_label = QLabel("请选择关键阶段后添加规则。")
        self.rule_preview_label.setObjectName("Muted")
        self.rule_preview_label.setWordWrap(True)
        rule_layout.addWidget(self.rule_preview_label)

        rule_buttons = QHBoxLayout()
        add_rule_btn = QPushButton("新增规则")
        add_rule_btn.clicked.connect(self._new_visual_rule)
        rule_buttons.addWidget(add_rule_btn)
        save_rule_btn = QPushButton("保存规则")
        save_rule_btn.setObjectName("accent")
        save_rule_btn.clicked.connect(self._save_visual_rule)
        rule_buttons.addWidget(save_rule_btn)
        delete_rule_btn = QPushButton("删除规则")
        delete_rule_btn.clicked.connect(self._delete_selected_rule)
        rule_buttons.addWidget(delete_rule_btn)
        rule_layout.addLayout(rule_buttons)
        splitter.addWidget(rule_box)
        splitter.setStretchFactor(0, 3)
        splitter.setStretchFactor(1, 2)
        root.addWidget(splitter, 1)

        self.syncing_coach_ui = False
        return page

    def _build_editor_card(self):
        card = self._make_card()
        layout = QVBoxLayout(card)
        layout.setContentsMargins(16, 16, 16, 16)
        layout.setSpacing(10)

        title = QLabel("模板编辑工作台")
        title.setObjectName("CardTitle")
        desc = QLabel("知识库、动作序列和元数据都在这里完成维护，不再依赖弹窗编辑。")
        desc.setObjectName("Muted")
        desc.setWordWrap(True)
        layout.addWidget(title)
        layout.addWidget(desc)

        tabs = QTabWidget()
        tabs.addTab(self._build_kb_tab(), "纠正库 / AI 提示词")
        tabs.addTab(self._build_sequence_tab(), "动作序列 JSON")
        tabs.addTab(self._build_metadata_tab(), "元数据")
        tabs.insertTab(2, self._build_phases_tab(), "动作阶段 JSON")
        tabs.insertTab(3, self._build_rules_tab(), "建议规则 JSON")
        self.editor_tabs = tabs
        layout.addWidget(tabs, 1)
        return card

    def _build_kb_tab(self):
        page = QWidget()
        layout = QVBoxLayout(page)
        layout.setContentsMargins(10, 10, 10, 10)
        layout.setSpacing(10)

        top = QHBoxLayout()
        info = QLabel("这里维护 coach_prompt.md：动作纠正知识库、事实约束和大模型输出要求。")
        info.setObjectName("Muted")
        top.addWidget(info, 1)

        restore_btn = QPushButton("恢复提示词模板")
        restore_btn.clicked.connect(self._restore_default_kb)
        top.addWidget(restore_btn)

        save_btn = QPushButton("保存草稿")
        save_btn.clicked.connect(self._save_editor_draft)
        top.addWidget(save_btn)
        layout.addLayout(top)

        self.kb_editor = QTextEdit()
        layout.addWidget(self.kb_editor, 1)
        return page

    def _build_sequence_tab(self):
        page = QWidget()
        layout = QVBoxLayout(page)
        layout.setContentsMargins(10, 10, 10, 10)
        layout.setSpacing(10)

        top = QHBoxLayout()
        info = QLabel("可以直接检查 sequence.json，也可以用当前重新检测结果替换对应源视频帧。")
        info.setObjectName("Muted")
        top.addWidget(info, 1)

        insert_btn = QPushButton("替换当前帧关键点")
        insert_btn.clicked.connect(self._insert_current_frame_into_sequence)
        top.addWidget(insert_btn)

        format_btn = QPushButton("格式化 JSON")
        format_btn.clicked.connect(self._format_sequence_json)
        top.addWidget(format_btn)

        validate_btn = QPushButton("校验 JSON")
        validate_btn.clicked.connect(self._validate_sequence_json)
        top.addWidget(validate_btn)
        layout.addLayout(top)

        self.sequence_editor = QPlainTextEdit()
        layout.addWidget(self.sequence_editor, 1)
        return page

    def _build_phases_tab(self):
        page = QWidget()
        layout = QVBoxLayout(page)
        layout.setContentsMargins(10, 10, 10, 10)
        layout.setSpacing(10)

        top = QHBoxLayout()
        info = QLabel("手动定义动作阶段。id 标识单个阶段，category 可让一条规则复用于同类阶段。")
        info.setObjectName("Muted")
        info.setWordWrap(True)
        top.addWidget(info, 1)

        example_btn = QPushButton("按当前帧添加阶段")
        example_btn.clicked.connect(self._insert_phase_example)
        top.addWidget(example_btn)
        format_btn = QPushButton("格式化 JSON")
        format_btn.clicked.connect(
            lambda: self._format_json_editor(self.phases_editor, "动作阶段")
        )
        top.addWidget(format_btn)
        validate_btn = QPushButton("校验阶段")
        validate_btn.clicked.connect(self._validate_phases_editor)
        top.addWidget(validate_btn)
        layout.addLayout(top)

        self.phases_editor = QPlainTextEdit()
        self.phases_editor.setPlaceholderText(
            '[\n  {\n    "id": "cycle_1_open",\n    "label": "第 1 次打开",\n'
            '    "category": "open",\n'
            '    "start_frame": 0,\n    "peak_frame": 10,\n'
            '    "end_frame": 20\n  }\n]'
        )
        layout.addWidget(self.phases_editor, 1)
        return page

    def _build_rules_tab(self):
        page = QWidget()
        layout = QVBoxLayout(page)
        layout.setContentsMargins(10, 10, 10, 10)
        layout.setSpacing(10)

        top = QHBoxLayout()
        info = QLabel("手动定义误差触发规则。phase 可填写阶段 id、category 或 all。")
        info.setObjectName("Muted")
        info.setWordWrap(True)
        top.addWidget(info, 1)

        example_btn = QPushButton("添加规则")
        example_btn.clicked.connect(self._insert_rule_example)
        top.addWidget(example_btn)
        format_btn = QPushButton("格式化 JSON")
        format_btn.clicked.connect(
            lambda: self._format_json_editor(self.rules_editor, "建议规则")
        )
        top.addWidget(format_btn)
        validate_btn = QPushButton("校验规则")
        validate_btn.clicked.connect(self._validate_rules_editor)
        top.addWidget(validate_btn)
        layout.addLayout(top)

        self.rules_editor = QPlainTextEdit()
        self.rules_editor.setPlaceholderText(
            '[\n  {\n    "id": "arm_range",\n'
            '    "metric": "mean_knee_angle_deg",\n    "phase": "lowest_1",\n'
            '    "operator": "gt",\n    "threshold": 95,\n'
            '    "severity": "medium",\n'
            '    "message": "请填写动作建议"\n  }\n]'
        )
        layout.addWidget(self.rules_editor, 1)
        return page

    def _build_metadata_tab(self):
        page = QWidget()
        layout = QVBoxLayout(page)
        layout.setContentsMargins(10, 10, 10, 10)
        layout.setSpacing(10)

        form_box = QGroupBox("模板信息")
        form_box.setStyleSheet("QGroupBox { border: 1px solid #273241; border-radius: 14px; margin-top: 8px; padding-top: 14px; }")
        form_layout = QFormLayout(form_box)
        form_layout.setContentsMargins(14, 18, 14, 14)
        form_layout.setSpacing(12)

        self.title_input = QLineEdit()
        form_layout.addRow("模板标题", self.title_input)

        self.author_input = QLineEdit()
        form_layout.addRow("作者", self.author_input)

        self.action_type_input = QLineEdit()
        self.action_type_input.setPlaceholderText("例如 jumping_jack")
        form_layout.addRow("动作标识", self.action_type_input)

        self.difficulty_input = QLineEdit()
        self.difficulty_input.setPlaceholderText("例如 基础 / 进阶")
        form_layout.addRow("难度", self.difficulty_input)

        self.sampling_fps_input = QSpinBox()
        self.sampling_fps_input.setRange(1, 60)
        self.sampling_fps_input.setValue(15)
        form_layout.addRow("移动端采样 FPS", self.sampling_fps_input)

        self.description_editor = QTextEdit()
        self.description_editor.setMinimumHeight(140)
        form_layout.addRow("描述", self.description_editor)

        layout.addWidget(form_box)

        note = QLabel("fps、总帧数、有效帧数、关键点数量、生成器版本会在导出时自动刷新。")
        note.setObjectName("Muted")
        note.setWordWrap(True)
        layout.addWidget(note)

        bottom = QHBoxLayout()
        bottom.addStretch(1)
        save_btn = QPushButton("保存草稿")
        save_btn.clicked.connect(self._save_editor_draft)
        bottom.addWidget(save_btn)
        layout.addLayout(bottom)
        layout.addStretch(1)
        return page

    def _make_card(self):
        frame = QFrame()
        frame.setObjectName("Card")
        return frame

    def _make_surface(self):
        frame = QFrame()
        frame.setObjectName("Surface")
        return frame

    def _ensure_model_exists(self):
        if self.model_path.exists():
            return
        urllib.request.urlretrieve(MODEL_URL, self.model_path)

    def _set_status(self, text: str):
        self.statusBar().showMessage(text)

    def _choose_video(self):
        path, _ = QFileDialog.getOpenFileName(
            self,
            "选择标准动作视频",
            str(SCRIPT_DIR),
            "Video files (*.mp4 *.mov *.avi *.mkv);;All files (*.*)",
        )
        if path:
            self._load_video_from_path(Path(path), reset_template=True)

    def _load_video_from_path(self, path: Path, reset_template: bool):
        if self.cap:
            self.cap.release()
            self.cap = None
        self._stop_playback()

        self.video_path = path
        self.cap = cv2.VideoCapture(str(path))
        if not self.cap.isOpened():
            self.cap = None
            self.video_path = None
            QMessageBox.critical(self, "打开失败", f"无法读取视频文件：\n{path}")
            self._show_empty_preview("视频打开失败")
            return

        fps = self.cap.get(cv2.CAP_PROP_FPS)
        self.fps = fps if fps and fps > 0 else 30.0
        self.total_frames = max(int(self.cap.get(cv2.CAP_PROP_FRAME_COUNT)), 1)
        self.current_frame_idx = 0

        if reset_template:
            self._reset_template_state(title=path.stem)
        else:
            self._sync_state_to_editors()

        self.video_info_label.setText(f"{path.name} | {self.fps:.2f} FPS | {self.total_frames} 帧")
        self.frame_slider.blockSignals(True)
        self.frame_slider.setRange(0, max(self.total_frames - 1, 0))
        self.frame_slider.setValue(0)
        self.frame_slider.blockSignals(False)
        self.frame_slider.setEnabled(True)
        for button in (
            self.back_second_btn,
            self.prev_frame_btn,
            self.play_btn,
            self.next_frame_btn,
            self.forward_second_btn,
            self.generate_btn,
            self.export_current_btn,
            self.analyze_btn,
        ):
            button.setEnabled(True)
        self.play_btn.setText("播放")

        self._show_current_frame()
        self._refresh_template_stats()
        self._set_status(f"已加载视频：{path.name}")
        if reset_template:
            QTimer.singleShot(0, self._start_video_analysis)

    def _start_video_analysis(self):
        if not self.video_path or self.is_analyzing or self.is_exporting:
            return
        self.is_analyzing = True
        self._stop_playback()
        self.progress_bar.setValue(0)
        self.analyze_btn.setText("分析中...")
        for button in (self.open_video_btn, self.import_bundle_btn, self.analyze_btn, self.generate_btn, self.export_current_btn):
            button.setEnabled(False)
        self.analysis_thread = QThread(self)
        self.analysis_worker = AnalysisWorker(
            self.model_path,
            self.video_path,
            self._build_metadata_from_editors(),
        )
        self.analysis_worker.moveToThread(self.analysis_thread)
        self.analysis_thread.started.connect(self.analysis_worker.run)
        self.analysis_worker.progress.connect(self._on_analysis_progress)
        self.analysis_worker.finished.connect(self._on_analysis_finished)
        self.analysis_worker.failed.connect(self._on_analysis_failed)
        self.analysis_worker.finished.connect(self.analysis_thread.quit)
        self.analysis_worker.failed.connect(self.analysis_thread.quit)
        self.analysis_thread.finished.connect(self._cleanup_analysis_thread)
        self.analysis_thread.start()
        self._set_status("正在逐帧运行 MediaPipe 并计算常用动作特征...")

    def _on_analysis_progress(self, current: int, total: int, message: str):
        self.progress_bar.setValue(min(round(current / max(total, 1) * 100), 100))
        self._set_status(f"{message} {current}/{total}")

    def _on_analysis_finished(self, metadata, sequence, features, suggested_phases):
        manual_phases = [phase for phase in self.template_phases if phase.get("source") != "auto"]
        used_ids = {str(phase.get("id")) for phase in manual_phases}
        for phase in suggested_phases:
            base_id = str(phase.get("id", "auto_phase"))
            candidate = base_id
            suffix = 2
            while candidate in used_ids:
                candidate = f"{base_id}_{suffix}"
                suffix += 1
            phase["id"] = candidate
            used_ids.add(candidate)
        self.template_metadata = metadata
        self.template_sequence = sequence
        self.template_features = features
        self.template_phases = sorted(
            [*manual_phases, *suggested_phases],
            key=lambda phase: int(phase.get("peak_frame", 0)),
        )
        selectors = {"all"}
        selectors.update(str(phase.get("id")) for phase in self.template_phases)
        selectors.update(str(phase.get("category")) for phase in self.template_phases)
        self.template_rules = [rule for rule in self.template_rules if rule.get("phase") in selectors]
        self.selected_phase_id = self.template_phases[0].get("id") if self.template_phases else None
        self._sync_state_to_editors()
        self._refresh_template_stats()
        self.progress_bar.setValue(100)
        self._finish_analysis_ui()
        self._set_status(
            f"全片分析完成：{len(sequence)} 帧，{len(features)} 帧有效特征，建议 {len(suggested_phases)} 个关键阶段。"
        )

    def _on_analysis_failed(self, error_text: str):
        self.progress_bar.setValue(0)
        self._finish_analysis_ui()
        QMessageBox.critical(self, "全片分析失败", error_text)

    def _finish_analysis_ui(self):
        self.is_analyzing = False
        self.analyze_btn.setText("重新分析")
        self.open_video_btn.setEnabled(True)
        self.import_bundle_btn.setEnabled(True)
        if self.video_path:
            self.analyze_btn.setEnabled(True)
            self.generate_btn.setEnabled(bool(self.template_sequence))
            self.export_current_btn.setEnabled(bool(self.template_sequence))

    def _cleanup_analysis_thread(self):
        if self.analysis_worker:
            self.analysis_worker.deleteLater()
            self.analysis_worker = None
        if self.analysis_thread:
            self.analysis_thread.deleteLater()
            self.analysis_thread = None

    def _clear_video_state(self, reset_timing: bool):
        self._stop_playback()
        if self.cap:
            self.cap.release()
            self.cap = None
        self.video_path = None
        self.current_frame_idx = 0
        if reset_timing:
            self.fps = 30.0
            self.total_frames = 0
        self.video_info_label.setText("未加载视频")
        self.frame_slider.blockSignals(True)
        self.frame_slider.setRange(0, 0)
        self.frame_slider.setValue(0)
        self.frame_slider.blockSignals(False)
        self.frame_slider.setEnabled(False)
        for button in (
            self.back_second_btn,
            self.prev_frame_btn,
            self.play_btn,
            self.next_frame_btn,
            self.forward_second_btn,
            self.generate_btn,
            self.analyze_btn,
            self.export_current_btn,
        ):
            button.setEnabled(False)
        self.frame_slider.set_markers([])
        self.play_btn.setText("播放")
        self._show_empty_preview("模板包中未包含视频")
        self._refresh_template_stats()

    def _reset_template_state(self, title: str | None = None):
        resolved_title = title or (self.video_path.stem if self.video_path else "未命名动作")
        self.template_sequence = []
        self.template_phases = []
        self.template_rules = []
        self.template_features = []
        self.selected_phase_id = None
        self.selected_rule_id = None
        self.template_metadata = self._default_metadata(resolved_title)
        self.template_kb = self._default_kb_content(resolved_title)
        self._sync_state_to_editors()
        self._refresh_template_stats()
        self.export_current_btn.setEnabled(self.video_path is not None)

    def _default_metadata(self, title: str):
        return {
            "title": title,
            "fps": round(self.fps, 2),
            "total_frames": self.total_frames,
            "valid_frames": len(self.template_features),
            "keypoint_count": 33,
            "generator": "动作模板生成器 - Coach Studio",
            "version": "2.0",
            "author": "",
            "description": "",
            "action_type": title,
            "difficulty": "基础",
            "recommended_sampling_fps": 15,
        }

    def _default_kb_content(self, title: str):
        return (
            f"# {title} 动作纠正库与大模型提示词\n\n"
            "## 动作概述\n"
            "- 适用项目：\n"
            "- 训练目标：\n"
            "- 难度等级：\n\n"
            "## 关键技术要点\n"
            "- 起始姿态：\n"
            "- 发力顺序：\n"
            "- 落地或收势要求：\n\n"
            "## 常见错误与纠正\n"
            "### 错误 1\n"
            "- 表现：\n"
            "- 原因：\n"
            "- 纠正建议：\n\n"
            "## 大模型角色\n"
            "你是一名动作训练教练。规则触发日志是事实依据，不得编造未触发的问题。\n\n"
            "## 输出要求\n"
            "1. 先总结完成质量，再按时间顺序解释已触发的纠错规则。\n"
            "2. 建议必须引用动作阶段、标准值、学生值和偏差。\n"
            "3. 每次最多给出三条最重要且可执行的改进建议。\n"
            "4. 未达到阈值的指标不得描述为错误。\n"
        )

    def _sync_state_to_editors(self):
        metadata = dict(self.template_metadata)
        metadata["fps"] = round(self.fps, 2)
        metadata["total_frames"] = self.total_frames
        metadata["valid_frames"] = len(self.template_features)
        metadata["keypoint_count"] = 33
        self.template_metadata = metadata

        self.kb_editor.setPlainText(self.template_kb)
        self.phases_editor.setPlainText(json.dumps(self.template_phases, ensure_ascii=False, indent=2))
        self.rules_editor.setPlainText(json.dumps(self.template_rules, ensure_ascii=False, indent=2))
        sampling_fps = int(metadata.get("recommended_sampling_fps", 15) or 15)
        step = max(1, round(self.fps / max(sampling_fps, 1)))
        payload = {
            "schema": MOTION_BUNDLE_SCHEMA,
            "metadata": self.template_metadata,
            "sequence": self.template_sequence,
            "feature_schema": {
                "version": "2.0",
                "sampling_fps": sampling_fps,
                "coordinate_source": "world_keypoints/keypoints",
            },
            "feature_sequence": self.template_features[::step],
            "feature_sequence_full_fps": self.template_features,
            "template_phases": self.template_phases,
            "quality_report": build_quality_report(self.template_features, self.template_metadata),
        }
        self.sequence_editor.setPlainText(json.dumps(payload, ensure_ascii=False, indent=2))
        self.title_input.setText(self.template_metadata.get("title", ""))
        self.author_input.setText(self.template_metadata.get("author", ""))
        self.action_type_input.setText(self.template_metadata.get("action_type", ""))
        self.difficulty_input.setText(self.template_metadata.get("difficulty", "基础"))
        self.sampling_fps_input.setValue(
            int(self.template_metadata.get("recommended_sampling_fps", 15) or 15)
        )
        self.description_editor.setPlainText(self.template_metadata.get("description", ""))
        self._refresh_coach_panel()

    def _phase_by_id(self, phase_id: str | None):
        return next((phase for phase in self.template_phases if phase.get("id") == phase_id), None)

    def _feature_for_frame(self, frame_index: int):
        if not self.template_features:
            return None
        return min(
            self.template_features,
            key=lambda row: abs(int(row.get("frame_index", 0)) - frame_index),
        )

    def _refresh_coach_panel(self):
        if not hasattr(self, "phase_list"):
            return
        if self.selected_phase_id and not self._phase_by_id(self.selected_phase_id):
            self.selected_phase_id = None
        if not self.selected_phase_id and self.template_phases:
            self.selected_phase_id = self.template_phases[0].get("id")

        self.syncing_coach_ui = True
        try:
            self.phase_list.clear()
            selected_row = -1
            for index, phase in enumerate(self.template_phases):
                source = "自动" if phase.get("source") == "auto" else "手动"
                item = QListWidgetItem(
                    f"{phase.get('label', '未命名阶段')}  ·  第 {int(phase.get('peak_frame', 0)) + 1} 帧  ·  {source}"
                )
                item.setData(Qt.UserRole, phase.get("id"))
                self.phase_list.addItem(item)
                if phase.get("id") == self.selected_phase_id:
                    selected_row = index
            if selected_row >= 0:
                self.phase_list.setCurrentRow(selected_row)

            maximum = max(self.total_frames - 1, 0)
            for spin in (self.phase_start_spin, self.phase_peak_spin, self.phase_end_spin):
                spin.setRange(0, maximum)
            phase = self._phase_by_id(self.selected_phase_id)
            if phase:
                self.phase_name_input.setText(str(phase.get("label", "")))
                self.phase_category_input.setText(str(phase.get("category", "")))
                self.phase_start_spin.setValue(int(phase.get("start_frame", 0)))
                self.phase_peak_spin.setValue(int(phase.get("peak_frame", 0)))
                self.phase_end_spin.setValue(int(phase.get("end_frame", 0)))
            else:
                self.phase_name_input.clear()
                self.phase_category_input.clear()
                for spin in (self.phase_start_spin, self.phase_peak_spin, self.phase_end_spin):
                    spin.setValue(0)

            self.standard_feature_list.clear()
            feature = self._feature_for_frame(int(phase.get("peak_frame", 0))) if phase else None
            if feature:
                for key, (label, unit) in FEATURE_DEFINITIONS.items():
                    value = feature.get(key)
                    if isinstance(value, (int, float)):
                        self.standard_feature_list.addItem(f"{label}: {float(value):.2f} {unit}")
            else:
                self.standard_feature_list.addItem("尚未完成全片特征分析")

            self._refresh_rule_list()
            self.frame_slider.set_markers(self.template_phases, self.selected_phase_id)
        finally:
            self.syncing_coach_ui = False
        self._refresh_rule_preview()

    def _select_phase(self, phase_id: str):
        phase = self._phase_by_id(phase_id)
        if not phase:
            return
        self._stop_playback()
        self.selected_phase_id = phase_id
        self.current_frame_idx = int(phase.get("peak_frame", 0))
        self._refresh_coach_panel()
        self.right_workspace_tabs.setCurrentIndex(1)
        self._show_current_frame()

    def _on_phase_list_changed(self, current, _previous):
        if self.syncing_coach_ui or current is None:
            return
        self._select_phase(current.data(Qt.UserRole))

    def _move_phase_marker(self, phase_id: str, frame: int):
        phase = self._phase_by_id(phase_id)
        if not phase:
            return
        old_peak = int(phase.get("peak_frame", frame))
        delta = frame - old_peak
        maximum = max(self.total_frames - 1, 0)
        phase["peak_frame"] = frame
        phase["start_frame"] = max(0, min(int(phase.get("start_frame", frame)) + delta, frame))
        phase["end_frame"] = min(maximum, max(int(phase.get("end_frame", frame)) + delta, frame))
        phase["peak_timestamp_ms"] = int(frame / max(self.fps, 1.0) * 1000)
        phase["source"] = "manual"
        self.selected_phase_id = phase_id
        self.current_frame_idx = frame
        self.phases_editor.setPlainText(json.dumps(self.template_phases, ensure_ascii=False, indent=2))
        self._refresh_coach_panel()

    def _update_selected_phase_from_form(self, _value=None):
        if self.syncing_coach_ui:
            return
        phase = self._phase_by_id(self.selected_phase_id)
        if not phase:
            return
        start = self.phase_start_spin.value()
        peak = self.phase_peak_spin.value()
        end = self.phase_end_spin.value()
        if not start <= peak <= end:
            self._set_status("阶段帧范围需要满足：起始帧 ≤ 关键帧 ≤ 结束帧。")
            return
        phase.update(
            label=self.phase_name_input.text().strip() or "未命名阶段",
            category=self.phase_category_input.text().strip() or "main",
            start_frame=start,
            peak_frame=peak,
            end_frame=end,
            peak_timestamp_ms=int(peak / max(self.fps, 1.0) * 1000),
            source="manual",
        )
        self.current_frame_idx = peak
        self.phases_editor.setPlainText(json.dumps(self.template_phases, ensure_ascii=False, indent=2))
        self._refresh_coach_panel()

    def _add_manual_phase(self):
        if not self.video_path:
            return
        number = 1
        existing = {str(phase.get("id")) for phase in self.template_phases}
        while f"phase_{number}" in existing:
            number += 1
        radius = max(int(self.fps * 0.2), 3)
        frame = self.current_frame_idx
        phase = {
            "id": f"phase_{number}",
            "label": f"关键阶段 {number}",
            "category": "main",
            "start_frame": max(frame - radius, 0),
            "peak_frame": frame,
            "end_frame": min(frame + radius, max(self.total_frames - 1, 0)),
            "peak_timestamp_ms": int(frame / max(self.fps, 1.0) * 1000),
            "source": "manual",
        }
        self.template_phases.append(phase)
        self.template_phases.sort(key=lambda item: int(item.get("peak_frame", 0)))
        self.selected_phase_id = phase["id"]
        self.phases_editor.setPlainText(json.dumps(self.template_phases, ensure_ascii=False, indent=2))
        self._refresh_coach_panel()

    def _delete_selected_phase(self):
        if not self.selected_phase_id:
            return
        phase_id = self.selected_phase_id
        self.template_phases = [phase for phase in self.template_phases if phase.get("id") != phase_id]
        self.template_rules = [rule for rule in self.template_rules if rule.get("phase") != phase_id]
        self.selected_phase_id = self.template_phases[0].get("id") if self.template_phases else None
        self.selected_rule_id = None
        self.phases_editor.setPlainText(json.dumps(self.template_phases, ensure_ascii=False, indent=2))
        self.rules_editor.setPlainText(json.dumps(self.template_rules, ensure_ascii=False, indent=2))
        self._refresh_coach_panel()

    def _refresh_rule_list(self):
        self.rule_list.clear()
        phase = self._phase_by_id(self.selected_phase_id)
        selectors = {"all"}
        if phase:
            selectors.update({phase.get("id"), phase.get("category")})
        visible_rules = [rule for rule in self.template_rules if rule.get("phase") in selectors]
        if self.selected_rule_id and not any(rule.get("id") == self.selected_rule_id for rule in visible_rules):
            self.selected_rule_id = None
        selected_row = -1
        for index, rule in enumerate(visible_rules):
            metric_label = FEATURE_DEFINITIONS.get(rule.get("metric"), (rule.get("metric", ""), ""))[0]
            operator_label = RULE_OPERATORS.get(rule.get("operator"), rule.get("operator", ""))
            item = QListWidgetItem(f"{metric_label} {operator_label} {rule.get('threshold', '')} · {rule.get('message', '')}")
            item.setData(Qt.UserRole, rule.get("id"))
            self.rule_list.addItem(item)
            if rule.get("id") == self.selected_rule_id:
                selected_row = index
        if selected_row >= 0:
            self.rule_list.setCurrentRow(selected_row)

    def _on_rule_list_changed(self, current, _previous):
        if self.syncing_coach_ui or current is None:
            return
        rule_id = current.data(Qt.UserRole)
        rule = next((item for item in self.template_rules if item.get("id") == rule_id), None)
        if not rule:
            return
        self.selected_rule_id = rule_id
        self.syncing_coach_ui = True
        try:
            metric_index = self.rule_metric_combo.findData(rule.get("metric"))
            self.rule_metric_combo.setCurrentIndex(max(metric_index, 0))
            operator_index = self.rule_operator_combo.findData(rule.get("operator"))
            self.rule_operator_combo.setCurrentIndex(max(operator_index, 0))
            self.rule_threshold_spin.setValue(float(rule.get("threshold", 0)))
            severity_index = self.rule_severity_combo.findData(rule.get("severity", "medium"))
            self.rule_severity_combo.setCurrentIndex(max(severity_index, 0))
            self.rule_message_input.setPlainText(str(rule.get("message", "")))
        finally:
            self.syncing_coach_ui = False
        self._refresh_rule_preview()

    def _new_visual_rule(self):
        if not self.selected_phase_id:
            QMessageBox.warning(self, "请先选择阶段", "请在时间轴或阶段列表中选择一个关键阶段。")
            return
        self.selected_rule_id = None
        metric_index = self.rule_metric_combo.findData("mean_knee_angle_deg")
        self.rule_metric_combo.setCurrentIndex(max(metric_index, 0))
        self.rule_operator_combo.setCurrentIndex(max(self.rule_operator_combo.findData("gt"), 0))
        standard = self._selected_standard_value()
        self.rule_threshold_spin.setValue((standard or 0) + 10)
        self.rule_severity_combo.setCurrentIndex(max(self.rule_severity_combo.findData("medium"), 0))
        self.rule_message_input.clear()
        self.rule_list.clearSelection()
        self._refresh_rule_preview()

    def _selected_standard_value(self):
        phase = self._phase_by_id(self.selected_phase_id)
        feature = self._feature_for_frame(int(phase.get("peak_frame", 0))) if phase else None
        value = feature.get(self.rule_metric_combo.currentData()) if feature else None
        return float(value) if isinstance(value, (int, float)) else None

    def _refresh_rule_preview(self, _value=None):
        if not hasattr(self, "rule_preview_label"):
            return
        metric = self.rule_metric_combo.currentData()
        label, unit = FEATURE_DEFINITIONS.get(metric, (str(metric), ""))
        operator = RULE_OPERATORS.get(self.rule_operator_combo.currentData(), "")
        standard = self._selected_standard_value()
        standard_text = f"；该阶段标准值 {standard:.2f} {unit}" if standard is not None else ""
        self.rule_preview_label.setText(
            f"条件预览：如果学生的{label} {operator} {self.rule_threshold_spin.value():.3f} {unit}，则显示纠正建议{standard_text}。"
        )

    def _save_visual_rule(self):
        phase = self._phase_by_id(self.selected_phase_id)
        if not phase:
            QMessageBox.warning(self, "无法保存", "请先选择关键阶段。")
            return
        message = self.rule_message_input.toPlainText().strip()
        if not message:
            QMessageBox.warning(self, "无法保存", "请填写动作纠正建议。")
            return
        rule = next((item for item in self.template_rules if item.get("id") == self.selected_rule_id), None)
        if rule is None:
            number = len(self.template_rules) + 1
            existing = {str(item.get("id")) for item in self.template_rules}
            while f"rule_{number}" in existing:
                number += 1
            rule = {"id": f"rule_{number}"}
            self.template_rules.append(rule)
            self.selected_rule_id = rule["id"]
        rule.update(
            metric=self.rule_metric_combo.currentData(),
            phase=phase.get("id"),
            operator=self.rule_operator_combo.currentData(),
            threshold=self.rule_threshold_spin.value(),
            severity=self.rule_severity_combo.currentData(),
            message=message,
        )
        self.rules_editor.setPlainText(json.dumps(self.template_rules, ensure_ascii=False, indent=2))
        self._refresh_coach_panel()
        self._set_status("纠错规则已保存。")

    def _delete_selected_rule(self):
        if not self.selected_rule_id:
            return
        self.template_rules = [rule for rule in self.template_rules if rule.get("id") != self.selected_rule_id]
        self.selected_rule_id = None
        self.rules_editor.setPlainText(json.dumps(self.template_rules, ensure_ascii=False, indent=2))
        self._refresh_coach_panel()

    def _refresh_template_stats(self):
        title = self.title_input.text().strip() or self.template_metadata.get("title", "未命名动作")
        total_frames = self.template_metadata.get("total_frames", self.total_frames)
        fps = self.template_metadata.get("fps", self.fps)
        lines = [
            f"标题：{title}",
            f"视频：{self.video_path.name if self.video_path else '未绑定'}",
            f"FPS：{fps}",
            f"总帧数：{total_frames}",
            f"全片骨架帧：{len(self.template_sequence)}（有效特征 {len(self.template_features)}）",
            f"手动动作阶段：{len(self.template_phases)}",
            f"手动建议规则：{len(self.template_rules)}",
            "导出内容：video.mp4、sequence.json、rules.json、coach_prompt.md",
        ]
        self.template_state_label.setText("\n".join(lines))

    def _show_empty_preview(self, message: str = "未加载视频"):
        self.current_results = None
        self.last_frame_landmarks = None
        self.last_world_landmarks = None
        self.video_preview.setPixmap(QPixmap())
        self.video_preview.setText(
            f"{message}\n\n左侧用于逐帧检查视频和骨架叠加。\n右侧工作台负责 3D 观察、知识库编辑和模板维护。"
        )
        self.detect_info_label.setText("关键点 0 | 未检测")
        self.frame_info_label.setText("帧 0 / 0")
        self.time_info_label.setText("00:00.00 / 00:00.00")

    def _format_seconds(self, frame_idx: int):
        seconds_total = frame_idx / self.fps if self.fps else 0
        minutes = int(seconds_total // 60)
        seconds = seconds_total % 60
        return f"{minutes:02d}:{seconds:05.2f}"

    def _refresh_preview_after_resize(self):
        if self.cap and not self.is_exporting:
            self._show_current_frame()
        else:
            self._render_3d_skeleton(None if not self.current_results else self.current_results)

    def resizeEvent(self, event):
        super().resizeEvent(event)
        self.resize_timer.start(120)

    def _read_frame(self, frame_idx: int):
        if not self.cap:
            return None
        safe_idx = max(0, min(frame_idx, self.total_frames - 1))
        self.cap.set(cv2.CAP_PROP_POS_FRAMES, safe_idx)
        ok, frame = self.cap.read()
        if not ok:
            return None
        return frame

    def _detect_pose(self, frame):
        image_rgb = cv2.cvtColor(frame, cv2.COLOR_BGR2RGB)
        mp_image = mp.Image(image_format=mp.ImageFormat.SRGB, data=image_rgb)
        return self.preview_detector.detect(mp_image)

    def _show_current_frame(self):
        self.scrub_timer.stop()
        if not self.cap:
            self._show_empty_preview()
            self._render_3d_skeleton(None)
            return

        frame = self._read_frame(self.current_frame_idx)
        if frame is None:
            return

        self.current_results = self._detect_pose(frame)
        self.last_frame_landmarks = None
        self.last_world_landmarks = None

        if self.current_results and self.current_results.pose_landmarks:
            self.last_frame_landmarks = [
                {
                    "x": landmark.x,
                    "y": landmark.y,
                    "z": landmark.z,
                    "visibility": landmark.visibility,
                }
                for landmark in self.current_results.pose_landmarks[0]
            ]
        if self.current_results and self.current_results.pose_world_landmarks:
            self.last_world_landmarks = [
                {
                    "x": landmark.x,
                    "y": landmark.y,
                    "z": landmark.z,
                    "visibility": landmark.visibility,
                }
                for landmark in self.current_results.pose_world_landmarks[0]
            ]

        self._render_2d_video(frame, self.current_results)
        self._render_3d_skeleton(self.current_results)

        keypoint_count = len(self.last_frame_landmarks or [])
        self.detect_info_label.setText(f"关键点 {keypoint_count} | {'检测成功' if keypoint_count else '未检测'}")
        self.frame_info_label.setText(f"帧 {self.current_frame_idx + 1} / {self.total_frames}")
        self.time_info_label.setText(
            f"{self._format_seconds(self.current_frame_idx)} / "
            f"{self._format_seconds(max(self.total_frames - 1, 0))}"
        )

        if not self.is_scrubbing:
            self.frame_slider.blockSignals(True)
            self.frame_slider.setValue(self.current_frame_idx)
            self.frame_slider.blockSignals(False)

    def _render_2d_video(self, frame, results):
        canvas = frame.copy()
        if results and results.pose_landmarks:
            landmarks = results.pose_landmarks[0]
            height, width = canvas.shape[:2]
            for start_idx, end_idx in self.POSE_CONNECTIONS:
                start = landmarks[start_idx]
                end = landmarks[end_idx]
                p1 = (int(start.x * width), int(start.y * height))
                p2 = (int(end.x * width), int(end.y * height))
                cv2.line(canvas, p1, p2, (40, 182, 163), 2, cv2.LINE_AA)
            for landmark in landmarks:
                center = (int(landmark.x * width), int(landmark.y * height))
                color = (243, 181, 98) if landmark.visibility < 0.5 else (255, 255, 255)
                cv2.circle(canvas, center, 4, color, -1, cv2.LINE_AA)
                cv2.circle(canvas, center, 7, (40, 182, 163), 1, cv2.LINE_AA)

        target_width = max(self.video_preview.width() - 20, 320)
        target_height = max(self.video_preview.height() - 20, 240)
        scale = min(target_width / canvas.shape[1], target_height / canvas.shape[0])
        scale = max(scale, 0.1)
        resized = cv2.resize(
            canvas,
            (max(int(canvas.shape[1] * scale), 1), max(int(canvas.shape[0] * scale), 1)),
            interpolation=cv2.INTER_AREA,
        )
        rgb = cv2.cvtColor(resized, cv2.COLOR_BGR2RGB)
        height, width, channels = rgb.shape
        image = QImage(rgb.data, width, height, channels * width, QImage.Format_RGB888).copy()
        pixmap = QPixmap.fromImage(image)
        self.video_preview.setText("")
        self.video_preview.setPixmap(pixmap)

    def _render_3d_skeleton(self, results):
        self._remember_current_view()
        self.ax.clear()
        self.ax.set_facecolor("#0A0F14")
        self.ax.xaxis.set_pane_color((0.0, 0.0, 0.0, 0.0))
        self.ax.yaxis.set_pane_color((0.0, 0.0, 0.0, 0.0))
        self.ax.zaxis.set_pane_color((0.0, 0.0, 0.0, 0.0))
        self.ax.grid(False)
        self.ax.set_axis_off()

        if results and results.pose_world_landmarks:
            world_landmarks = results.pose_world_landmarks[0]
            xs = [landmark.x for landmark in world_landmarks]
            depths = [-landmark.z for landmark in world_landmarks]
            heights = [-landmark.y for landmark in world_landmarks]

            for start_idx, end_idx in self.POSE_CONNECTIONS:
                self.ax.plot(
                    [xs[start_idx], xs[end_idx]],
                    [depths[start_idx], depths[end_idx]],
                    [heights[start_idx], heights[end_idx]],
                    color="#28B6A3",
                    linewidth=2.1,
                )
            self.ax.scatter(xs, depths, heights, color="#F3B562", s=28, depthshade=False)

            min_x, max_x = min(xs), max(xs)
            min_y, max_y = min(depths), max(depths)
            min_z, max_z = min(heights), max(heights)
            span = max(max_x - min_x, max_y - min_y, max_z - min_z, 0.6) / 2 + 0.12
            center_x = (max_x + min_x) / 2
            center_y = (max_y + min_y) / 2
            center_z = (max_z + min_z) / 2
            self.ax.set_xlim(center_x - span, center_x + span)
            self.ax.set_ylim(center_y - span, center_y + span)
            self.ax.set_zlim(center_z - span, center_z + span)
            self.ax.set_box_aspect((1, 1, 1.45))
        else:
            self.ax.set_xlim(-0.8, 0.8)
            self.ax.set_ylim(-0.8, 0.8)
            self.ax.set_zlim(-0.8, 0.8)
            self.ax.set_box_aspect((1, 1, 1.3))
            self.ax.text2D(
                0.18,
                0.48,
                "未检测到 3D 世界坐标",
                transform=self.ax.transAxes,
                color="#97A5B3",
                fontsize=11,
            )

        self.ax.view_init(elev=self.view_elev, azim=self.view_azim)
        self.canvas_3d.draw_idle()

    def _remember_current_view(self, _event=None):
        self.view_elev = getattr(self.ax, "elev", self.view_elev)
        self.view_azim = getattr(self.ax, "azim", self.view_azim)

    def _track_3d_motion(self, event):
        if getattr(event, "button", None) is not None:
            self._remember_current_view()

    def _set_3d_view(self, elev: int, azim: int):
        self.view_elev = elev
        self.view_azim = azim
        self.ax.view_init(elev=elev, azim=azim)
        self.canvas_3d.draw_idle()

    def _on_slider_pressed(self):
        self.is_scrubbing = True
        self._stop_playback()

    def _on_slider_released(self):
        self.is_scrubbing = False
        self.scrub_timer.stop()
        self._show_current_frame()

    def _on_slider_value_changed(self, value: int):
        if self.is_exporting or not self.cap:
            return
        self.current_frame_idx = max(0, min(value, self.total_frames - 1))
        self.frame_info_label.setText(f"帧 {self.current_frame_idx + 1} / {self.total_frames}")
        self.time_info_label.setText(
            f"{self._format_seconds(self.current_frame_idx)} / "
            f"{self._format_seconds(max(self.total_frames - 1, 0))}"
        )
        self.scrub_timer.start(90)

    def _step_frame(self, delta: int):
        if not self.cap or self.is_exporting:
            return
        self._stop_playback()
        self.current_frame_idx = max(0, min(self.current_frame_idx + delta, self.total_frames - 1))
        self._show_current_frame()

    def _seek_seconds(self, delta_seconds: int):
        if not self.cap or self.is_exporting:
            return
        self._step_frame(int(delta_seconds * self.fps))

    def _toggle_playback(self):
        if not self.cap or self.is_exporting:
            return
        self._remember_current_view()
        self.is_playing = not self.is_playing
        self.play_btn.setText("暂停" if self.is_playing else "播放")
        if self.is_playing:
            self.playback_timer.start(max(int(1000 / max(self.fps, 1.0)), 1))
        else:
            self.playback_timer.stop()

    def _advance_playback(self):
        if not self.cap or self.is_exporting or not self.is_playing:
            self._stop_playback()
            return
        if self.current_frame_idx >= self.total_frames - 1:
            self._stop_playback()
            return
        self.current_frame_idx += 1
        self._show_current_frame()

    def _stop_playback(self):
        self.is_playing = False
        self.playback_timer.stop()
        self.play_btn.setText("播放")

    def _restore_default_kb(self):
        title = self.title_input.text().strip() or (self.video_path.stem if self.video_path else "未命名动作")
        self.kb_editor.setPlainText(self._default_kb_content(title))
        self._set_status("已恢复默认知识库模板。")

    def _build_metadata_from_editors(self):
        metadata = dict(self.template_metadata)
        metadata["title"] = self.title_input.text().strip() or metadata.get("title") or "未命名动作"
        metadata["author"] = self.author_input.text().strip()
        metadata["action_type"] = self.action_type_input.text().strip() or metadata["title"]
        metadata["difficulty"] = self.difficulty_input.text().strip() or "基础"
        metadata["recommended_sampling_fps"] = self.sampling_fps_input.value()
        metadata["description"] = self.description_editor.toPlainText().strip()
        metadata["fps"] = round(self.fps, 2)
        metadata["total_frames"] = self.total_frames
        metadata["valid_frames"] = len(self.template_features)
        metadata["keypoint_count"] = 33
        metadata["generator"] = "动作模板生成器 - Coach Studio"
        metadata["version"] = "2.0"
        return metadata

    def _parse_json_list_editor(self, editor: QPlainTextEdit, label: str) -> list[dict]:
        raw = editor.toPlainText().strip()
        if not raw:
            return []
        data = json.loads(raw)
        if not isinstance(data, list):
            raise ValueError(f"{label}顶层必须是 JSON 数组。")
        if not all(isinstance(item, dict) for item in data):
            raise ValueError(f"{label}数组中的每一项都必须是对象。")
        return data

    def _parse_phases_editor(self) -> list[dict]:
        phases = self._parse_json_list_editor(self.phases_editor, "动作阶段")
        if not phases:
            raise ValueError("Motion Bundle Coach v2 至少需要一个动作阶段。")
        seen_ids = set()
        max_frame = max(self.total_frames - 1, 0)
        for index, phase in enumerate(phases):
            phase_id = str(phase.get("id", "")).strip()
            label = str(phase.get("label", "")).strip()
            category = str(phase.get("category", "")).strip()
            if not phase_id or not label or not category:
                raise ValueError(f"第 {index + 1} 个阶段必须填写 id、label 和 category。")
            if phase_id == "all":
                raise ValueError("阶段 id 不能使用保留值 all。")
            if category == "all":
                raise ValueError("阶段 category 不能使用保留值 all。")
            if phase_id in seen_ids:
                raise ValueError(f"阶段 id 重复：{phase_id}")
            seen_ids.add(phase_id)
            try:
                start = int(phase["start_frame"])
                peak = int(phase.get("peak_frame", start))
                end = int(phase["end_frame"])
            except (KeyError, TypeError, ValueError):
                raise ValueError(f"阶段 {phase_id} 的帧字段必须是整数。")
            if start < 0 or not (start <= peak <= end):
                raise ValueError(f"阶段 {phase_id} 必须满足 0 <= start <= peak <= end。")
            if self.total_frames > 0 and end > max_frame:
                raise ValueError(f"阶段 {phase_id} 的 end_frame 超出视频末帧 {max_frame}。")
            phase["id"] = phase_id
            phase["label"] = label
            phase["category"] = category
            phase["start_frame"] = start
            phase["peak_frame"] = peak
            phase["end_frame"] = end
            phase["peak_timestamp_ms"] = int((peak / max(self.fps, 1.0)) * 1000)
        return phases

    def _parse_rules_editor(self, phases: list[dict]) -> list[dict]:
        rules = self._parse_json_list_editor(self.rules_editor, "建议规则")
        if not rules:
            raise ValueError("Motion Bundle Coach v2 至少需要一条动作建议规则。")
        phase_selectors = {phase["id"] for phase in phases}
        phase_selectors.update(phase["category"] for phase in phases)
        supported_metrics = set(FEATURE_DEFINITIONS)
        seen_ids = set()
        for index, rule in enumerate(rules):
            rule_id = str(rule.get("id", "")).strip()
            metric = str(rule.get("metric", "")).strip()
            phase = str(rule.get("phase", "")).strip()
            operator = str(rule.get("operator", "")).strip()
            message = str(rule.get("message", "")).strip()
            severity = str(rule.get("severity", "medium")).strip().lower()
            if not rule_id or not metric or not phase or not operator or not message:
                raise ValueError(
                    f"第 {index + 1} 条规则必须填写 id、metric、phase、operator 和 message。"
                )
            if rule_id in seen_ids:
                raise ValueError(f"规则 id 重复：{rule_id}")
            seen_ids.add(rule_id)
            metric_parts = {part.strip() for part in metric.split("+") if part.strip()}
            unsupported = metric_parts - supported_metrics
            if not metric_parts or unsupported:
                raise ValueError(
                    f"规则 {rule_id} 使用了不支持的指标：{', '.join(sorted(unsupported))}"
                )
            if phase != "all" and phase not in phase_selectors:
                raise ValueError(f"规则 {rule_id} 引用了未定义阶段：{phase}")
            if operator not in RULE_OPERATORS:
                raise ValueError(f"规则 {rule_id} 的 operator 不受支持：{operator}")
            if len(metric_parts) > 1 and operator != "abs_diff_gt":
                raise ValueError(f"规则 {rule_id} 组合多个指标时只能使用 abs_diff_gt。")
            try:
                threshold = float(rule["threshold"])
            except (KeyError, TypeError, ValueError):
                raise ValueError(f"规则 {rule_id} 的 threshold 必须是数字。")
            if operator == "abs_diff_gt" and threshold < 0:
                raise ValueError(f"规则 {rule_id} 的绝对差阈值不能小于 0。")
            if severity not in {"low", "medium", "high"}:
                raise ValueError(f"规则 {rule_id} 的 severity 只能是 low/medium/high。")
            rule.update(
                id=rule_id,
                metric=metric,
                phase=phase,
                operator=operator,
                threshold=threshold,
                severity=severity,
                message=message,
            )
        return rules

    def _format_json_editor(self, editor: QPlainTextEdit, label: str):
        try:
            data = self._parse_json_list_editor(editor, label)
            editor.setPlainText(json.dumps(data, ensure_ascii=False, indent=2))
            self._set_status(f"{label} JSON 已格式化。")
        except Exception as exc:
            QMessageBox.critical(self, "格式化失败", f"{label} JSON 不合法：\n{exc}")

    def _validate_phases_editor(self):
        try:
            phases = self._parse_phases_editor()
            QMessageBox.information(self, "校验通过", f"已定义 {len(phases)} 个动作阶段。")
        except Exception as exc:
            QMessageBox.critical(self, "阶段校验失败", str(exc))

    def _validate_rules_editor(self):
        try:
            phases = self._parse_phases_editor()
            rules = self._parse_rules_editor(phases)
            QMessageBox.information(self, "校验通过", f"已定义 {len(rules)} 条建议规则。")
        except Exception as exc:
            QMessageBox.critical(self, "规则校验失败", str(exc))

    def _insert_phase_example(self):
        try:
            phases = self._parse_json_list_editor(self.phases_editor, "动作阶段")
        except Exception as exc:
            QMessageBox.critical(self, "无法添加阶段", str(exc))
            return
        next_number = len(phases) + 1
        existing_ids = {str(phase.get("id", "")) for phase in phases}
        while f"phase_{next_number}" in existing_ids:
            next_number += 1
        peak = self.current_frame_idx if self.video_path else 0
        start = max(peak - 5, 0)
        end = min(peak + 5, max(self.total_frames - 1, 0))
        phases.append({
            "id": f"phase_{next_number}",
            "label": f"阶段 {next_number}",
            "category": "main",
            "start_frame": start,
            "peak_frame": peak,
            "end_frame": end,
        })
        self.phases_editor.setPlainText(json.dumps(phases, ensure_ascii=False, indent=2))
        self._set_status(f"已按当前第 {peak} 帧添加阶段，请编辑名称、分类和帧范围。")

    def _insert_rule_example(self):
        try:
            phases = self._parse_phases_editor()
            rules = self._parse_json_list_editor(self.rules_editor, "建议规则")
        except Exception as exc:
            QMessageBox.critical(self, "无法添加规则", str(exc))
            return
        next_number = len(rules) + 1
        existing_ids = {str(rule.get("id", "")) for rule in rules}
        while f"rule_{next_number}" in existing_ids:
            next_number += 1
        rules.append({
            "id": f"rule_{next_number}",
            "metric": "mean_knee_angle_deg",
            "phase": phases[0]["id"],
            "operator": "gt",
            "threshold": 95,
            "severity": "medium",
            "message": "请在这里填写该误差触发时显示的动作建议。",
        })
        self.rules_editor.setPlainText(json.dumps(rules, ensure_ascii=False, indent=2))

    def _parse_sequence_editor(self):
        raw = self.sequence_editor.toPlainText().strip()
        if not raw:
            return {"metadata": self._build_metadata_from_editors(), "sequence": []}
        data = json.loads(raw)
        if not isinstance(data, dict):
            raise ValueError("sequence.json 顶层必须是对象。")
        if data.get("schema") != MOTION_BUNDLE_SCHEMA:
            raise ValueError(f"sequence.json schema 必须是 {MOTION_BUNDLE_SCHEMA}。")
        if "sequence" not in data or not isinstance(data["sequence"], list):
            raise ValueError("sequence.json 必须包含数组字段 sequence。")
        sequence = data["sequence"]
        if sequence and self.total_frames > 0 and len(sequence) != self.total_frames:
            raise ValueError("sequence 必须与原视频逐帧对应，长度应等于 total_frames。")
        for index, frame in enumerate(sequence):
            if not isinstance(frame, dict) or int(frame.get("frame_index", -1)) != index:
                raise ValueError(f"sequence 第 {index} 项缺少连续 frame_index。")
            if not isinstance(frame.get("keypoints"), list) or not isinstance(frame.get("world_keypoints"), list):
                raise ValueError(f"sequence 第 {index} 项必须包含 keypoints 与 world_keypoints 数组。")
        feature_schema = data.get("feature_schema")
        if sequence and (not isinstance(feature_schema, dict) or feature_schema.get("version") != "2.0"):
            raise ValueError("sequence.json 必须包含 feature_schema.version=2.0。")
        if sequence and not data.get("feature_sequence_full_fps"):
            raise ValueError("sequence.json 必须包含非空 feature_sequence_full_fps。")
        return data

    def _save_editor_draft(self):
        try:
            data = self._parse_sequence_editor()
            phases = self._parse_phases_editor()
            rules = self._parse_rules_editor(phases)
        except Exception as exc:
            QMessageBox.critical(self, "保存失败", f"模板内容不合法：\n{exc}")
            return False

        metadata = self._build_metadata_from_editors()
        metadata["valid_frames"] = len(data.get("feature_sequence_full_fps", self.template_features))
        data["metadata"] = metadata
        data["template_phases"] = phases

        self.template_sequence = data.get("sequence", [])
        self.template_features = data.get("feature_sequence_full_fps", self.template_features)
        self.template_phases = phases
        self.template_rules = rules
        self.template_metadata = metadata
        self.template_kb = self.kb_editor.toPlainText().rstrip()
        self.sequence_editor.setPlainText(json.dumps(data, ensure_ascii=False, indent=2))
        self.phases_editor.setPlainText(json.dumps(phases, ensure_ascii=False, indent=2))
        self.rules_editor.setPlainText(json.dumps(rules, ensure_ascii=False, indent=2))
        self._refresh_coach_panel()
        self._refresh_template_stats()
        self.export_current_btn.setEnabled(True)
        self._set_status("已保存当前编辑草稿。")
        return True

    def _format_sequence_json(self):
        try:
            data = self._parse_sequence_editor()
        except Exception as exc:
            QMessageBox.critical(self, "格式化失败", f"sequence.json 不合法：\n{exc}")
            return
        data["metadata"] = self._build_metadata_from_editors()
        self.sequence_editor.setPlainText(json.dumps(data, ensure_ascii=False, indent=2))
        self._set_status("sequence.json 已格式化。")

    def _validate_sequence_json(self):
        try:
            data = self._parse_sequence_editor()
        except Exception as exc:
            QMessageBox.critical(self, "校验失败", f"sequence.json 不合法：\n{exc}")
            return
        QMessageBox.information(self, "校验通过", f"sequence.json 有效。\n共 {len(data.get('sequence', []))} 个动作帧。")

    def _insert_current_frame_into_sequence(self):
        if not self.last_frame_landmarks:
            QMessageBox.warning(self, "无法插入", "当前帧没有检测到关键点，请换一帧后再试。")
            return
        try:
            data = self._parse_sequence_editor()
        except Exception as exc:
            QMessageBox.critical(self, "插入失败", f"sequence.json 不合法：\n{exc}")
            return

        frame_entry = {
            "frame_index": self.current_frame_idx,
            "timestamp_ms": int((self.current_frame_idx / max(self.fps, 1.0)) * 1000),
            "keypoints": self.last_frame_landmarks,
            "world_keypoints": self.last_world_landmarks or [],
        }
        sequence = data.setdefault("sequence", [])
        if len(sequence) != self.total_frames:
            QMessageBox.warning(self, "无法替换", "请先完成全片分析，建立逐帧标准动作序列。")
            return
        frame_entry["detection_valid"] = True
        sequence[self.current_frame_idx] = frame_entry
        feature = feature_from_frame(frame_entry, self.current_frame_idx)
        full_features = data.get("feature_sequence_full_fps", [])
        full_features = [
            row for row in full_features if int(row.get("frame_index", -1)) != self.current_frame_idx
        ]
        if feature:
            full_features.append(feature)
            full_features.sort(key=lambda row: int(row.get("frame_index", 0)))
        data["feature_sequence_full_fps"] = full_features
        sampling_fps = int(data.get("feature_schema", {}).get("sampling_fps", 15) or 15)
        step = max(1, round(self.fps / max(sampling_fps, 1)))
        data["feature_sequence"] = full_features[::step]
        self.template_sequence = sequence
        self.template_features = full_features
        data["metadata"] = self._build_metadata_from_editors()
        self.sequence_editor.setPlainText(json.dumps(data, ensure_ascii=False, indent=2))
        self._refresh_coach_panel()
        self._set_status(f"已替换第 {self.current_frame_idx + 1} 帧关键点并重算该帧特征。")

    def import_template_mb(self):
        path_str, _ = QFileDialog.getOpenFileName(
            self,
            "选择模板包",
            str(SCRIPT_DIR),
            "Motion Bundle (*.mb *.zip);;All files (*.*)",
        )
        if not path_str:
            return

        path = Path(path_str)
        try:
            with zipfile.ZipFile(path, "r") as bundle:
                names = {entry.filename for entry in bundle.infolist() if not entry.is_dir()}
                missing = REQUIRED_BUNDLE_ENTRIES - names
                if missing:
                    raise ValueError(f"不是 Motion Bundle Coach v2，缺少文件：{', '.join(sorted(missing))}")
                unexpected = names - REQUIRED_BUNDLE_ENTRIES
                if unexpected:
                    raise ValueError(
                        f"Motion Bundle Coach v2 不接受额外文件：{', '.join(sorted(unexpected))}"
                    )

                self.template_kb = bundle.read("coach_prompt.md").decode("utf-8")
                sequence_data = json.loads(bundle.read("sequence.json").decode("utf-8"))
                rules_data = json.loads(bundle.read("rules.json").decode("utf-8"))

                if not isinstance(sequence_data, dict):
                    raise ValueError("sequence.json 顶层必须是对象。")
                if sequence_data.get("schema") != MOTION_BUNDLE_SCHEMA:
                    raise ValueError(f"schema 不匹配，需要 {MOTION_BUNDLE_SCHEMA}")
                if not sequence_data.get("feature_sequence"):
                    raise ValueError("sequence.json 必须包含非空 feature_sequence。")
                if not sequence_data.get("feature_sequence_full_fps"):
                    raise ValueError("sequence.json 必须包含非空 feature_sequence_full_fps。")
                if not isinstance(sequence_data.get("template_phases"), list):
                    raise ValueError("sequence.json 必须包含数组字段 template_phases。")
                if not isinstance(rules_data, list):
                    raise ValueError("rules.json 顶层必须是数组。")

                self.template_sequence = sequence_data.get("sequence", [])
                self.template_features = sequence_data.get("feature_sequence_full_fps", [])
                self.template_phases = sequence_data.get("template_phases", [])
                self.template_rules = rules_data
                merged_metadata = sequence_data.get("metadata", {}) or {}
                merged_metadata.setdefault("title", path.stem)
                merged_metadata.setdefault("author", "")
                merged_metadata.setdefault("description", "")
                self.template_metadata = merged_metadata

                self.fps = float(self.template_metadata.get("fps", self.fps) or self.fps)
                self.total_frames = int(self.template_metadata.get("total_frames", self.total_frames) or self.total_frames)

                extracted_video = self._extract_video_entry(bundle, "video.mp4")

            self._load_video_from_path(extracted_video, reset_template=False)
            self._sync_state_to_editors()
            self._parse_sequence_editor()
            phases = self._parse_phases_editor()
            self._parse_rules_editor(phases)
            self._set_status(f"已导入 Motion Bundle Coach v2：{path.name}")

            self.export_current_btn.setEnabled(True)
            self._refresh_template_stats()
            self.editor_tabs.setCurrentIndex(0)
            QMessageBox.information(
                self,
                "导入成功",
                f"模板包已载入。\n视频总帧：{len(self.template_sequence)}\n格式：Motion Bundle Coach v2",
            )
        except Exception as exc:
            QMessageBox.critical(self, "导入失败", f"无法读取模板包：\n{exc}")

    def _find_video_entry(self, bundle: zipfile.ZipFile):
        return "video.mp4" if "video.mp4" in bundle.namelist() else None

    def _extract_video_entry(self, bundle: zipfile.ZipFile, entry_name: str):
        temp_dir = Path(tempfile.mkdtemp(prefix="mb_preview_"))
        self.temp_dirs.append(temp_dir)
        target = temp_dir / Path(entry_name).name
        with bundle.open(entry_name, "r") as source, target.open("wb") as dest:
            shutil.copyfileobj(source, dest)
        return target

    def fast_export_template(self):
        if not self.video_path:
            return
        if self.is_exporting or self.is_analyzing:
            QMessageBox.information(self, "请稍候", "请等待全片 MediaPipe 分析完成后再导出。")
            return
        if not self.template_sequence or not self.template_features:
            QMessageBox.information(self, "尚未分析", "请先点击“分析全片”，生成标准动作序列与特征。")
            return
        if not self._save_editor_draft():
            return

        save_path_str, _ = QFileDialog.getSaveFileName(
            self,
            "保存模板包",
            str(SCRIPT_DIR / f"{self.title_input.text().strip() or self.video_path.stem}.mb"),
            "Motion Bundle (*.mb)",
        )
        if not save_path_str:
            return
        self._export_bundle_from_state(Path(save_path_str))

    def _begin_export_ui(self, status: str):
        self.is_exporting = True
        self._stop_playback()
        self.progress_bar.setValue(0)
        self._set_status(status)
        for button in (
            self.open_video_btn,
            self.import_bundle_btn,
            self.generate_btn,
            self.export_current_btn,
            self.back_second_btn,
            self.prev_frame_btn,
            self.play_btn,
            self.next_frame_btn,
            self.forward_second_btn,
        ):
            button.setEnabled(False)
        self.frame_slider.setEnabled(False)

    def _finish_export_ui(self):
        self.is_exporting = False
        self.open_video_btn.setEnabled(True)
        self.import_bundle_btn.setEnabled(True)
        self.export_current_btn.setEnabled(True)
        if self.video_path:
            for button in (
                self.generate_btn,
                self.back_second_btn,
                self.prev_frame_btn,
                self.play_btn,
                self.next_frame_btn,
                self.forward_second_btn,
            ):
                button.setEnabled(True)
            self.frame_slider.setEnabled(True)

    def _on_export_progress(self, current: int, total: int, message: str):
        progress = min(int((current / max(total, 1)) * 100), 100)
        self.progress_bar.setValue(progress)
        self._set_status(f"{message} {current}/{total}")

    def _on_export_finished(self, metadata, sequence, kb_content, save_path):
        self.template_metadata = metadata
        self.template_sequence = sequence
        self.template_kb = kb_content
        self._sync_state_to_editors()
        self._refresh_template_stats()
        self.progress_bar.setValue(100)
        self._finish_export_ui()
        self._set_status(f"模板包已生成：{Path(save_path).name}")
        QMessageBox.information(
            self,
            "生成成功",
            f"模板包已保存到：\n{save_path}\n\n有效关键点帧：{len(sequence)}",
        )

    def _on_export_failed(self, error_text: str):
        self.progress_bar.setValue(0)
        self._finish_export_ui()
        self._set_status("导出失败。请检查视频格式、模型文件和编辑内容。")
        QMessageBox.critical(self, "导出失败", f"生成模板包时出错：\n{error_text}")

    def _cleanup_export_thread(self):
        if self.export_worker:
            self.export_worker.deleteLater()
            self.export_worker = None
        if self.export_thread:
            self.export_thread.deleteLater()
            self.export_thread = None

    def export_current_template(self):
        if self.is_analyzing:
            QMessageBox.information(self, "请稍候", "请等待全片 MediaPipe 分析完成后再导出。")
            return
        if not self.template_sequence or not self.template_features:
            QMessageBox.warning(self, "无法导出", "模板尚未包含完整动作序列与全帧特征。")
            return
        if not self._save_editor_draft():
            return

        save_path_str, _ = QFileDialog.getSaveFileName(
            self,
            "导出当前模板",
            str(SCRIPT_DIR / f"{self.title_input.text().strip() or 'template'}.mb"),
            "Motion Bundle (*.mb)",
        )
        if not save_path_str:
            return
        self._export_bundle_from_state(Path(save_path_str))

    def _export_bundle_from_state(self, save_path: Path):
        metadata = self._build_metadata_from_editors()
        metadata["valid_frames"] = len(self.template_features)
        metadata, payload, _quality_report = enrich_template_payload(
            metadata,
            self.template_sequence,
            self.template_phases,
        )

        temp_video_path = None
        try:
            with zipfile.ZipFile(save_path, "w", compression=zipfile.ZIP_DEFLATED) as bundle:
                bundle.writestr("sequence.json", json.dumps(payload, ensure_ascii=False, indent=2))
                bundle.writestr("rules.json", json.dumps(self.template_rules, ensure_ascii=False, indent=2))
                bundle.writestr("coach_prompt.md", self.kb_editor.toPlainText().rstrip())
                if self.video_path and self.video_path.exists():
                    temp_video_path = write_video_to_bundle(bundle, self.video_path, self.fps)
            self._set_status(f"已导出当前模板：{save_path.name}")
            QMessageBox.information(self, "导出成功", f"模板包已保存到：\n{save_path}")
        except Exception as exc:
            QMessageBox.critical(self, "导出失败", f"打包当前模板时出错：\n{exc}")
        finally:
            if temp_video_path and temp_video_path.exists():
                temp_video_path.unlink(missing_ok=True)

    def _cleanup_temp_dirs(self):
        for temp_dir in self.temp_dirs:
            shutil.rmtree(temp_dir, ignore_errors=True)
        self.temp_dirs.clear()

    def closeEvent(self, event: QCloseEvent):
        self._stop_playback()
        self.scrub_timer.stop()
        self.resize_timer.stop()
        if self.cap:
            self.cap.release()
            self.cap = None
        if self.preview_detector:
            self.preview_detector.close()
            self.preview_detector = None
        if self.export_thread and self.export_thread.isRunning():
            self.export_thread.quit()
            self.export_thread.wait(5000)
        if self.analysis_worker:
            self.analysis_worker.request_cancel()
        if self.analysis_thread and self.analysis_thread.isRunning():
            self.analysis_thread.quit()
            self.analysis_thread.wait(5000)
        self._cleanup_temp_dirs()
        super().closeEvent(event)


def main():
    app = QApplication(sys.argv)
    window = PoseTemplateStudio()
    window.show()
    sys.exit(app.exec())


if __name__ == "__main__":
    main()
