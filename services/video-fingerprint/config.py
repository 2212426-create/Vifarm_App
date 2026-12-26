"""Locked configuration & algorithm provenance for ViFarm Copyright Worker (VF-AI-003-R1)."""
from __future__ import annotations

import os
from pathlib import Path

SERVICE_DIR = Path(__file__).resolve().parent
# Keep research assets configurable. A checkout must not assume another
# member's drive letter or username; production/host runs should set
# VF_DATASET_DIR or VF_MODEL_DIR explicitly.
DEFAULT_DATASET_DIR = Path(
    os.environ.get("VF_DATASET_DIR", str(SERVICE_DIR / "runtime" / "research-data"))
)
DEFAULT_RUNTIME_DIR = Path(os.environ.get("VF_RUNTIME_DIR", str(SERVICE_DIR / "runtime")))
DEFAULT_MODEL_DIR = Path(os.environ.get("VF_MODEL_DIR", str(DEFAULT_DATASET_DIR / "models")))

DEFAULT_COORDINATOR_HOST = os.environ.get("VF_COORDINATOR_HOST", "127.0.0.1")
DEFAULT_COORDINATOR_PORT = int(os.environ.get("VF_COORDINATOR_PORT", "8010"))
DYNAMIC_INDEX_VERSION = "vf-protected-dynamic-v1"
DEFAULT_AUTH_SECRET = os.environ.get("VF_AUTH_SECRET", "vf-local-demo-hmac-secret-2026-change-in-prod")
DEFAULT_TOKEN_TTL_SECONDS = 8 * 3600

PIPELINE_VERSION = "vf-hybrid-union-1fps-v1"
SAMPLE_FPS = 1.0

# Locked Perceptual Hash specification (VF-AI-001)
PHASH_VERSION = "phash-dct63-v2"
PHASH_MEANINGFUL_BITS = 63

# Locked DINOv2 ViT-S/14 specification (VF-AI-001 / VF-AI-002 / VF-DATA-006-R1)
DINOV2_REVISION = "7764ea0f912e53c92e82eb78a2a1631e92725fc8"
DINOV2_WEIGHTS_SHA256 = "b938bf1bc15cd2ec0feacfe3a1bb553fe8ea9ca46a7e1d8d00217f29aef60cd9"
DINOV2_FORMAT_VERSION = f"dinov2-vits14-{DINOV2_REVISION}-resize224-v2"
DINOV2_PREPROCESSING_ID = "rgb_resize224_inter_area_imagenet_norm_l2_cls"
DINOV2_EMBED_DIM = 384

# Locked Thresholds — NEVER tune for Demo Kit or post-hoc optimization
THRESHOLDS = {
    "exact": 1.0,
    "phash": 0.6825396825396827,
    "dinov2": 0.7462902665138245,
}

# Locked Temporal Affine Alignment specification (VF-AI-002)
ALIGN_SPEEDS = (0.5, 0.67, 0.8, 1.0, 1.25, 1.5, 2.0)
MIN_MATCHED_FRAMES = 3
MIN_QUERY_COVERAGE = 0.80
TOP_K_PER_METHOD = 5  # Max 15 unioned candidates per query

REQUIRED_LIMITATIONS = [
    "whole_query_affine_80pct",
    "min_3_sampled_frames",
    "short_insert_not_supported",
    "no_audio",
    "not_ownership_proof",
]

# Upload & Reference Policy Defaults
DEFAULT_UPLOAD_MAX_DURATION_SECONDS = 60.0
DEFAULT_UPLOAD_MAX_BYTES = 100 * 1024 * 1024  # 100 MiB
DEFAULT_GALLERY_MAX_DURATION_SECONDS = 90.0  # Covers 10 verified Dataset v1.0 sources in 60.5s-82.1s
DEFAULT_MAX_WIDTH = 1920
DEFAULT_MAX_HEIGHT = 1920

# Worker Lease / Retry Policy
DEFAULT_LEASE_SECONDS = 120
DEFAULT_HEARTBEAT_INTERVAL_SECONDS = 30
DEFAULT_MAX_ATTEMPTS = 3
RETRY_BACKOFF_SECONDS = [5, 20, 60]

POLICY_VERSION = "vf-copyright-policy-v1-candidate-only"

# Firebase Production Configuration (VF-AI-006)
DEFAULT_FIREBASE_PROJECT_ID = os.environ.get("VF_FIREBASE_PROJECT_ID", "mytiktokclone-f9789")
DEFAULT_FIREBASE_STORAGE_BUCKET = os.environ.get(
    "VF_FIREBASE_STORAGE_BUCKET",
    "mytiktokclone-f9789.firebasestorage.app",
)
DEFAULT_GALLERY_INDEX_VERSION = os.environ.get(
    "VF_GALLERY_INDEX_VERSION",
    "vf-gallery-v1.0-521bfa20896f",
)

# WP7 Cloudinary Non-Destructive Delivery Transformations (raw sourceUri preserved for SHA-256)
CLOUDINARY_PLAYBACK_TRANSFORM = "f_mp4,vc_h264,q_auto:good,br_1500k,h_720,c_limit"
CLOUDINARY_THUMBNAIL_TRANSFORM = "so_0,f_jpg,q_auto:good,w_480,c_limit"
