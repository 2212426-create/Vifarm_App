"""Frozen Copyright V2 configuration & WP3 Feature Flag settings (VF-V2-006).

Kept in a dedicated module separate from V1 `config.py` so V1 baseline artifacts
and checksums remain 100% immutable.

STRICTLY LOCKED from `V2_FROZEN_CONFIG.json` (`SW2s_086_082_floor_035` +
`Frame-Peak Top-15 Retrieval`) — NEVER tune thresholds post-freeze.
"""
from __future__ import annotations

import hashlib
import json
import os
from pathlib import Path

from config import (
    ALIGN_SPEEDS,
    DEFAULT_MODEL_DIR as V1_DEFAULT_MODEL_DIR,
    DINOV2_REVISION,
    DINOV2_WEIGHTS_SHA256,
    PHASH_VERSION,
    SAMPLE_FPS,
    SERVICE_DIR,
    THRESHOLDS,
)


def resolve_model_dir(explicit: Path | str | None = None) -> Path:
    """Resolve DINOv2 model directory without requiring hardcoded research paths."""
    if explicit:
        return Path(explicit)
    env_dir = os.environ.get("VF_MODEL_DIR", "").strip()
    if env_dir:
        return Path(env_dir)
    service_local = SERVICE_DIR / "models"
    if (service_local / "checkpoints" / "dinov2_vits14_pretrain.pth").exists():
        return service_local
    return V1_DEFAULT_MODEL_DIR


# Locked V2 Algorithm Identity
V2_ALGORITHM_VERSION = "vf-hybrid-local-v2.0-frozen-rc1"
V2_SELECTED_VARIANT = "SW2s_086_082_floor_035"
V2_LOCAL_ENGINE = "sliding_window"

# Locked Local Matching Parameters (V2_FROZEN_CONFIG.json)
V2_WINDOW_SECONDS = 2.0
V2_STRIDE_FRAMES = 1
V2_LOCAL_SCORE_THRESHOLD = 0.86
V2_FRAME_FLOOR = 0.82
V2_MIN_STRONG_RATIO = 1.0
V2_MIN_MATCHED_FRAMES = 2
V2_PHASH_SANITY_FLOOR = 0.35

# Locked Candidate Retrieval & Localization Parameters
V2_TOP_K_RETRIEVAL = 15
V2_MERGE_MAX_GAP_SEC = 1.0
V2_MERGE_SPEED_TOL = 0.25
V2_MERGE_OFFSET_TOL_SEC = 1.5
V2_NMS_IOU_THRESHOLD = 0.50
V2_NMS_CONTAINMENT_THRESHOLD = 0.85

# Firestore Document Size Guards (never store 384-D embeddings in Firestore)
V2_MAX_EVIDENCE_FRAME_PAIRS_PER_SEGMENT = 24
V2_MAX_CANDIDATES_PER_EVIDENCE = 15
V2_MAX_SEGMENTS_PER_CANDIDATE = 12

V2_FROZEN_SPEC: dict[str, object] = {
    "algorithm_version": V2_ALGORITHM_VERSION,
    "selected_variant": V2_SELECTED_VARIANT,
    "sampling_rate_fps": SAMPLE_FPS,
    "dinov2_revision": DINOV2_REVISION,
    "dinov2_weights_sha256": DINOV2_WEIGHTS_SHA256,
    "phash_version": PHASH_VERSION,
    "v1_thresholds": dict(THRESHOLDS),
    "local_engine": V2_LOCAL_ENGINE,
    "window_seconds": V2_WINDOW_SECONDS,
    "stride_frames": V2_STRIDE_FRAMES,
    "local_score_threshold": V2_LOCAL_SCORE_THRESHOLD,
    "frame_floor": V2_FRAME_FLOOR,
    "min_strong_ratio": V2_MIN_STRONG_RATIO,
    "min_matched_frames": V2_MIN_MATCHED_FRAMES,
    "speed_hypotheses": list(ALIGN_SPEEDS),
    "phash_only_dino_sanity_floor": V2_PHASH_SANITY_FLOOR,
    "retrieval_method": "frame_peak_top2_local_aware_plus_exact_sha256",
    "retrieval_top_k": V2_TOP_K_RETRIEVAL,
    "global_score_hard_gate": False,
    "merge_max_gap_sec": V2_MERGE_MAX_GAP_SEC,
    "merge_speed_tol": V2_MERGE_SPEED_TOL,
    "merge_offset_tol_sec": V2_MERGE_OFFSET_TOL_SEC,
    "nms_iou_threshold": V2_NMS_IOU_THRESHOLD,
    "nms_containment_threshold": V2_NMS_CONTAINMENT_THRESHOLD,
}
V2_CONFIG_HASH = hashlib.sha256(
    json.dumps(V2_FROZEN_SPEC, sort_keys=True, separators=(",", ":")).encode("utf-8")
).hexdigest()

V2_REQUIRED_LIMITATIONS = [
    "sampling_1fps_short_2s_boundary",
    "no_audio",
    "not_ownership_proof",
    "letterbox_portrait_sensitivity",
    "candidate_only_human_review",
]

# WP3 Feature Flag & Safe Rollback Modes
VALID_PROCESSING_MODES = ("V1_ONLY", "V2_SHADOW", "V2_ASSISTED_REVIEW")


def resolve_processing_mode(raw: str | None = None, *, default: str = "V2_SHADOW") -> str:
    """Resolve and validate Copyright Worker mode with fail-safe fallback to V1_ONLY."""
    cand = (raw if raw is not None else os.environ.get("VF_COPYRIGHT_MODE", default)).strip().upper()
    if cand in VALID_PROCESSING_MODES:
        return cand
    return "V1_ONLY"


DEFAULT_PROCESSING_MODE = resolve_processing_mode(default="V2_SHADOW")

# WP4 Versioned Firestore Collections
FIRESTORE_EVIDENCE_V2_COLLECTION = "copyright_evidence_v2"
FIRESTORE_SYSTEM_CONFIG_COLLECTION = "system_config"
FIRESTORE_WORKER_CONFIG_DOC = "copyright_worker"
