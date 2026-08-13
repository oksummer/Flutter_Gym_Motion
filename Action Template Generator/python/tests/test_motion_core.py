from __future__ import annotations

import unittest

from motion_core.analyzer import (
    _clip_frame_bounds,
    _inverse_normalized_coordinates,
    _inverse_world_coordinates,
)
from motion_core.features import feature_from_frame
from motion_core.phases import suggest_key_phases
from motion_core.quality import build_quality_report


def point(x: float, y: float, z: float = 0.0) -> dict[str, float]:
    return {"x": x, "y": y, "z": z, "visibility": 1.0}


def standing_frame() -> dict:
    points = [point(0.0, 0.0) for _ in range(33)]
    points[11], points[12] = point(-0.2, 0.0), point(0.2, 0.0)
    points[13], points[14] = point(-0.2, 0.4), point(0.2, 0.4)
    points[15], points[16] = point(-0.2, 0.8), point(0.2, 0.8)
    points[23], points[24] = point(-0.15, 0.8), point(0.15, 0.8)
    points[25], points[26] = point(-0.15, 1.3), point(0.15, 1.3)
    points[27], points[28] = point(-0.15, 1.8), point(0.15, 1.8)
    return {"frame_index": 0, "timestamp_ms": 0, "world_keypoints": points}


class FeatureTests(unittest.TestCase):
    def test_extracts_complete_feature_vector(self) -> None:
        result = feature_from_frame(standing_frame(), 0)
        self.assertIsNotNone(result)
        assert result is not None
        self.assertAlmostEqual(result["mean_knee_angle_deg"], 180.0, places=2)
        self.assertEqual(result["visibility_avg"], 1.0)

    def test_rejects_incomplete_landmarks(self) -> None:
        self.assertIsNone(feature_from_frame({"world_keypoints": []}, 0))

    def test_rejects_low_confidence_core_landmarks(self) -> None:
        frame = standing_frame()
        for index in (14, 16, 25, 26, 27, 28):
            frame["world_keypoints"][index]["visibility"] = 0.01
        self.assertIsNone(feature_from_frame(frame, 0))


class AnalysisTests(unittest.TestCase):
    def test_rotated_normalized_coordinates_are_mapped_back_to_source(self) -> None:
        for actual, expected in (
            (_inverse_normalized_coordinates(0.8, 0.25, 90), (0.25, 0.2)),
            (_inverse_normalized_coordinates(0.8, 0.25, 180), (0.2, 0.75)),
            (_inverse_normalized_coordinates(0.8, 0.25, 270), (0.75, 0.8)),
        ):
            self.assertAlmostEqual(actual[0], expected[0])
            self.assertAlmostEqual(actual[1], expected[1])

    def test_rotated_world_coordinates_are_mapped_back_to_source(self) -> None:
        self.assertEqual(_inverse_world_coordinates(2.0, 3.0, 90), (3.0, -2.0))
        self.assertEqual(_inverse_world_coordinates(2.0, 3.0, 180), (-2.0, -3.0))
        self.assertEqual(_inverse_world_coordinates(2.0, 3.0, 270), (-3.0, 2.0))

    def test_clip_bounds_start_at_the_first_frame_not_before_selection(self) -> None:
        self.assertEqual(
            _clip_frame_bounds(300, 30.0, 10000, 3336, 5000),
            (3336, 5000, 101, 150),
        )

    def test_clip_bounds_keep_an_exact_frame_boundary(self) -> None:
        self.assertEqual(
            _clip_frame_bounds(300, 30.0, 10000, 3333, 5000),
            (3333, 5000, 100, 150),
        )

    def test_phase_is_a_range_with_peak(self) -> None:
        features = [
            {
                "frame_index": index,
                "timestamp_ms": index * 40,
                "mean_knee_angle_deg": abs(index - 10) * 5 + 70,
                "wrist_above_shoulder_norm": 1 - abs(index - 10) / 10,
                "foot_width_norm": 1 - abs(index - 10) / 10,
                "trunk_forward_lean_deg": index / 2,
            }
            for index in range(21)
        ]
        phases = suggest_key_phases(features, total_frames=21, fps=25)
        self.assertTrue(phases)
        self.assertTrue(all(item["start_frame"] <= item["peak_frame"] <= item["end_frame"] for item in phases))
        self.assertTrue(all(item["keyframes"][0]["frame"] == item["peak_frame"] for item in phases))
        self.assertTrue(
            all(left["end_frame"] < right["start_frame"] for left, right in zip(phases, phases[1:]))
        )

    def test_quality_uses_valid_frame_ratio(self) -> None:
        report = build_quality_report(
            [{"timestamp_ms": 100, "visibility_avg": 0.9, "mean_knee_angle_deg": 90}],
            {"total_frames": 2, "action_type": "squat"},
        )
        self.assertEqual(report["valid_frame_ratio"], 0.5)
        self.assertEqual(report["template_type"], "squat")


if __name__ == "__main__":
    unittest.main()
