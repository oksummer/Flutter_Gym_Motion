from __future__ import annotations

from typing import Any


def build_quality_report(features: list[dict[str, Any]], metadata: dict[str, Any]) -> dict[str, Any]:
    def values(key: str) -> list[float]:
        return [float(row[key]) for row in features if isinstance(row.get(key), (int, float))]

    def aggregate(key: str, mode: str) -> float:
        rows = values(key)
        if not rows:
            return 0.0
        if mode == "avg":
            return round(sum(rows) / len(rows), 5)
        return round((min if mode == "min" else max)(rows), 5)

    total_frames = int(metadata.get("total_frames", len(features)) or len(features))
    return {
        "template_type": metadata.get("action_type", "unknown"),
        "source_landmarks": "world_keypoints/keypoints",
        "frames": len(features),
        "duration_ms": int(features[-1].get("timestamp_ms", 0)) if features else 0,
        "valid_frame_ratio": round(len(features) / max(total_frames, 1), 5),
        "visibility_avg": aggregate("visibility_avg", "avg"),
        "foot_width_min": aggregate("foot_width_norm", "min"),
        "foot_width_max": aggregate("foot_width_norm", "max"),
        "hand_width_min": aggregate("hand_width_norm", "min"),
        "hand_width_max": aggregate("hand_width_norm", "max"),
        "mean_knee_angle_min_deg": aggregate("mean_knee_angle_deg", "min"),
        "mean_knee_angle_max_deg": aggregate("mean_knee_angle_deg", "max"),
        "mean_hip_angle_min_deg": aggregate("mean_hip_angle_deg", "min"),
        "mean_hip_angle_max_deg": aggregate("mean_hip_angle_deg", "max"),
        "trunk_forward_lean_max_deg": aggregate("trunk_forward_lean_deg", "max"),
        "trunk_lateral_lean_max_deg": aggregate("trunk_lateral_lean_deg", "max"),
        "mean_shoulder_level_error_norm": aggregate("shoulder_level_error_norm", "avg"),
        "mean_arm_symmetry_error_norm": aggregate("arm_symmetry_error_norm", "avg"),
        "mean_leg_symmetry_error_norm": aggregate("leg_symmetry_error_norm", "avg"),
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
