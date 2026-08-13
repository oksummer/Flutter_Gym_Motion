"""Reusable motion analysis primitives for Motion Template Studio."""

from .features import FEATURE_DEFINITIONS, feature_from_frame
from .phases import suggest_key_phases
from .quality import build_quality_report
from .template import MOTION_BUNDLE_SCHEMA, build_template_payload

__all__ = [
    "FEATURE_DEFINITIONS",
    "MOTION_BUNDLE_SCHEMA",
    "build_quality_report",
    "build_template_payload",
    "feature_from_frame",
    "suggest_key_phases",
]
