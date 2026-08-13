from __future__ import annotations

from typing import Any


def _extrema(
    features: list[dict[str, Any]], metric: str, mode: str, count: int, minimum_spacing: int
) -> list[dict[str, Any]]:
    rows = [row for row in features if isinstance(row.get(metric), (int, float))]
    if not rows:
        return []
    local: list[dict[str, Any]] = []
    for index, row in enumerate(rows):
        value = float(row[metric])
        left = float(rows[max(0, index - 2)][metric])
        right = float(rows[min(len(rows) - 1, index + 2)][metric])
        if (mode == "min" and value <= left and value <= right) or (
            mode == "max" and value >= left and value >= right
        ):
            local.append(row)
    pool = sorted(local or rows, key=lambda row: float(row[metric]), reverse=mode == "max")
    selected: list[dict[str, Any]] = []
    for row in pool:
        frame = int(row.get("frame_index", 0))
        if any(abs(frame - int(item.get("frame_index", 0))) < minimum_spacing for item in selected):
            continue
        selected.append(row)
        if len(selected) >= count:
            break
    return selected


def suggest_key_phases(
    features: list[dict[str, Any]], total_frames: int, fps: float
) -> list[dict[str, Any]]:
    """Suggest non-overlapping phase ranges with a named primary keyframe."""
    if not features:
        return []

    minimum_spacing = max(int(fps * 0.35), 4)
    radius = max(int(fps * 0.2), 3)
    suggestions: list[dict[str, Any]] = []
    specs = (
        ("mean_knee_angle_deg", "min", 3, "最低点", "lowest", 1),
        ("wrist_above_shoulder_norm", "max", 3, "手臂最高点", "arms_high", 2),
        ("foot_width_norm", "max", 3, "最大展开点", "widest", 3),
        ("mean_knee_angle_deg", "max", 2, "伸展点", "extension", 4),
        ("trunk_forward_lean_deg", "max", 2, "最大前倾点", "forward_lean", 5),
    )
    for metric, mode, count, label, category, priority in specs:
        for row in _extrema(features, metric, mode, count, minimum_spacing):
            frame = int(row.get("frame_index", 0))
            if any(abs(frame - item["peak_frame"]) <= 2 and item["category"] == category for item in suggestions):
                continue
            suggestions.append(
                {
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
                }
            )

    merge_distance = max(int(fps * 0.18), 3)
    merged: list[dict[str, Any]] = []
    for item in sorted(suggestions, key=lambda row: row["priority"]):
        if any(abs(item["peak_frame"] - kept["peak_frame"]) <= merge_distance for kept in merged):
            continue
        merged.append(item)

    suggestions = sorted(merged[:8], key=lambda item: item["peak_frame"])
    for index, item in enumerate(suggestions):
        previous_peak = suggestions[index - 1]["peak_frame"] if index > 0 else None
        next_peak = suggestions[index + 1]["peak_frame"] if index + 1 < len(suggestions) else None
        lower = 0 if previous_peak is None else (previous_peak + item["peak_frame"]) // 2 + 1
        upper = total_frames - 1 if next_peak is None else (item["peak_frame"] + next_peak) // 2
        item["start_frame"] = max(item["start_frame"], lower)
        item["end_frame"] = min(item["end_frame"], upper)
    category_counts: dict[str, int] = {}
    for item in suggestions:
        category = item["category"]
        category_counts[category] = category_counts.get(category, 0) + 1
        item["id"] = f"{category}_{category_counts[category]}"
        item["keyframes"] = [
            {
                "id": f"{item['id']}_key_1",
                "label": item["label"],
                "frame": item["peak_frame"],
                "timestamp_ms": item["peak_timestamp_ms"],
                "primary": True,
            }
        ]
        item.pop("priority", None)
    return suggestions
