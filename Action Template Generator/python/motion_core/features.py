from __future__ import annotations

import math
from typing import Any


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
    "foot_width_norm": ("双脚间距", "×身体尺度"),
    "hand_width_norm": ("双手间距", "×身体尺度"),
    "wrist_above_shoulder_norm": ("手腕高出肩部", "×身体尺度"),
    "shoulder_level_error_norm": ("肩线倾斜误差", "×身体尺度"),
    "hip_level_error_norm": ("髋线倾斜误差", "×身体尺度"),
    "arm_symmetry_error_norm": ("手臂左右不对称", "×身体尺度"),
    "leg_symmetry_error_norm": ("腿部左右不对称", "×身体尺度"),
}


def _value(point: dict[str, Any], key: str) -> float:
    value = point.get(key, 0.0)
    return float(value) if isinstance(value, (int, float)) else 0.0


def _distance(a: dict[str, Any], b: dict[str, Any]) -> float:
    return math.sqrt(sum((_value(a, axis) - _value(b, axis)) ** 2 for axis in ("x", "y", "z")))


def _angle(a: dict[str, Any], b: dict[str, Any], c: dict[str, Any]) -> float:
    first = tuple(_value(a, axis) - _value(b, axis) for axis in ("x", "y", "z"))
    second = tuple(_value(c, axis) - _value(b, axis) for axis in ("x", "y", "z"))
    first_norm = math.sqrt(sum(value * value for value in first))
    second_norm = math.sqrt(sum(value * value for value in second))
    if first_norm <= 1e-9 or second_norm <= 1e-9:
        return 0.0
    cosine = sum(first[index] * second[index] for index in range(3)) / (first_norm * second_norm)
    return math.degrees(math.acos(max(-1.0, min(1.0, cosine))))


def feature_from_frame(frame: dict[str, Any], frame_index: int) -> dict[str, Any] | None:
    """Calculate stable, body-scale-normalized features from one MediaPipe frame."""
    if frame.get("detection_valid") is False:
        return None
    points = frame.get("world_keypoints") or frame.get("keypoints")
    if not isinstance(points, list) or len(points) < 33:
        return None

    try:
        left_shoulder, right_shoulder = points[11], points[12]
        left_elbow, right_elbow = points[13], points[14]
        left_wrist, right_wrist = points[15], points[16]
        left_hip, right_hip = points[23], points[24]
        left_knee, right_knee = points[25], points[26]
        left_ankle, right_ankle = points[27], points[28]
    except (IndexError, TypeError):
        return None

    core_points = [
        left_shoulder,
        right_shoulder,
        left_elbow,
        right_elbow,
        left_wrist,
        right_wrist,
        left_hip,
        right_hip,
        left_knee,
        right_knee,
        left_ankle,
        right_ankle,
    ]
    core_visibility = [float(point.get("visibility", 1.0)) for point in core_points]
    if sum(core_visibility) / len(core_visibility) < 0.45 or sum(value >= 0.35 for value in core_visibility) < 8:
        return None

    shoulder_width = _distance(left_shoulder, right_shoulder)
    hip_width = _distance(left_hip, right_hip)
    scale = max(shoulder_width, hip_width, 1e-4)

    def center(a: dict[str, Any], b: dict[str, Any]) -> dict[str, float]:
        return {axis: (_value(a, axis) + _value(b, axis)) / 2 for axis in ("x", "y", "z")}

    shoulder_center = center(left_shoulder, right_shoulder)
    hip_center = center(left_hip, right_hip)
    wrist_center = center(left_wrist, right_wrist)
    ankle_center = center(left_ankle, right_ankle)

    left_hand_lateral = abs(_value(left_wrist, "x") - shoulder_center["x"]) / scale
    right_hand_lateral = abs(_value(right_wrist, "x") - shoulder_center["x"]) / scale
    left_foot_lateral = abs(_value(left_ankle, "x") - hip_center["x"]) / scale
    right_foot_lateral = abs(_value(right_ankle, "x") - hip_center["x"]) / scale

    left_knee_angle = _angle(left_hip, left_knee, left_ankle)
    right_knee_angle = _angle(right_hip, right_knee, right_ankle)
    left_hip_angle = _angle(left_shoulder, left_hip, left_knee)
    right_hip_angle = _angle(right_shoulder, right_hip, right_knee)
    left_elbow_angle = _angle(left_shoulder, left_elbow, left_wrist)
    right_elbow_angle = _angle(right_shoulder, right_elbow, right_wrist)

    trunk_dx = shoulder_center["x"] - hip_center["x"]
    trunk_dy = shoulder_center["y"] - hip_center["y"]
    trunk_dz = shoulder_center["z"] - hip_center["z"]
    vertical = max(abs(trunk_dy), 1e-4)
    visibility = [
        float(point.get("visibility", 1.0))
        for point in points
        if isinstance(point, dict) and isinstance(point.get("visibility", 1.0), (int, float))
    ]

    return {
        "frame_index": int(frame.get("frame_index", frame_index) or frame_index),
        "timestamp_ms": int(frame.get("timestamp_ms", 0) or 0),
        "foot_width_norm": round(_distance(left_ankle, right_ankle) / scale, 5),
        "hand_width_norm": round(_distance(left_wrist, right_wrist) / scale, 5),
        "wrist_above_shoulder_norm": round((shoulder_center["y"] - wrist_center["y"]) / scale, 5),
        "ankle_to_hip_vertical_norm": round((ankle_center["y"] - hip_center["y"]) / scale, 5),
        "shoulder_level_error_norm": round(abs(_value(left_shoulder, "y") - _value(right_shoulder, "y")) / scale, 5),
        "hip_level_error_norm": round(abs(_value(left_hip, "y") - _value(right_hip, "y")) / scale, 5),
        "left_knee_angle_deg": round(left_knee_angle, 3),
        "right_knee_angle_deg": round(right_knee_angle, 3),
        "mean_knee_angle_deg": round((left_knee_angle + right_knee_angle) / 2, 3),
        "left_hip_angle_deg": round(left_hip_angle, 3),
        "right_hip_angle_deg": round(right_hip_angle, 3),
        "mean_hip_angle_deg": round((left_hip_angle + right_hip_angle) / 2, 3),
        "left_elbow_angle_deg": round(left_elbow_angle, 3),
        "right_elbow_angle_deg": round(right_elbow_angle, 3),
        "mean_elbow_angle_deg": round((left_elbow_angle + right_elbow_angle) / 2, 3),
        "trunk_forward_lean_deg": round(math.degrees(math.atan2(abs(trunk_dz), vertical)), 3),
        "trunk_lateral_lean_deg": round(math.degrees(math.atan2(abs(trunk_dx), vertical)), 3),
        "arm_symmetry_error_norm": round(abs(left_hand_lateral - right_hand_lateral), 5),
        "leg_symmetry_error_norm": round(abs(left_foot_lateral - right_foot_lateral), 5),
        "visibility_avg": round(sum(visibility) / max(len(visibility), 1), 5),
    }
