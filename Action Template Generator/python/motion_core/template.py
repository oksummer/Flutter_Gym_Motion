from __future__ import annotations

from typing import Any

from .features import feature_from_frame
from .quality import build_quality_report


MOTION_BUNDLE_SCHEMA = "motion_bundle.coach.v2"


def build_template_payload(
    metadata: dict[str, Any], sequence: list[dict[str, Any]], phases: list[dict[str, Any]]
) -> dict[str, Any]:
    normalized_metadata = dict(metadata)
    normalized_metadata.setdefault("action_type", normalized_metadata.get("title", "unknown"))
    normalized_metadata.setdefault("difficulty", "基础")
    normalized_metadata.setdefault("recommended_sampling_fps", 15)
    full_features = [
        feature
        for index, frame in enumerate(sequence)
        if (feature := feature_from_frame(frame, index)) is not None
    ]
    fps = float(normalized_metadata.get("fps", 30.0) or 30.0)
    sampling_fps = int(normalized_metadata.get("recommended_sampling_fps", 15) or 15)
    step = max(1, round(fps / max(sampling_fps, 1)))
    return {
        "schema": MOTION_BUNDLE_SCHEMA,
        "metadata": normalized_metadata,
        "sequence": sequence,
        "feature_schema": {
            "version": "2.0",
            "sampling_fps": sampling_fps,
            "coordinate_source": "world_keypoints/keypoints",
        },
        "feature_sequence": full_features[::step],
        "feature_sequence_full_fps": full_features,
        "template_phases": phases,
        "quality_report": build_quality_report(full_features, normalized_metadata),
    }
