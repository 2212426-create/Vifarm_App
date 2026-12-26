"""Locked VF-AI-001/VF-AI-002 Hybrid Copyright Detection Pipeline (SHA-256 + pHash + DINOv2 ViT-S/14)."""
from __future__ import annotations

import hashlib
import math
import time
from dataclasses import dataclass
from pathlib import Path
from typing import Any

import cv2
import numpy as np

from config import (
    ALIGN_SPEEDS,
    DEFAULT_MAX_HEIGHT,
    DEFAULT_MAX_WIDTH,
    DEFAULT_MODEL_DIR,
    DEFAULT_UPLOAD_MAX_BYTES,
    DEFAULT_UPLOAD_MAX_DURATION_SECONDS,
    DINOV2_FORMAT_VERSION,
    DINOV2_PREPROCESSING_ID,
    DINOV2_REVISION,
    DINOV2_WEIGHTS_SHA256,
    MIN_MATCHED_FRAMES,
    MIN_QUERY_COVERAGE,
    PHASH_VERSION,
    PIPELINE_VERSION,
    POLICY_VERSION,
    SAMPLE_FPS,
    THRESHOLDS,
    TOP_K_PER_METHOD,
)

cv2.setNumThreads(1)

POPCOUNT = np.array([i.bit_count() for i in range(256)], dtype=np.uint8)


class PipelineError(Exception):
    """Structured fail-closed worker pipeline error."""

    def __init__(self, code: str, retryable: bool, phase: str, safe_message: str):
        super().__init__(safe_message)
        self.code = code
        self.retryable = retryable
        self.phase = phase
        self.safe_message = safe_message

    def to_dict(self) -> dict[str, Any]:
        return {
            "code": self.code,
            "retryable": self.retryable,
            "phase": self.phase,
            "safeMessage": self.safe_message,
        }


def sha256_file(path: Path | str) -> str:
    h = hashlib.sha256()
    with Path(path).open("rb") as f:
        for chunk in iter(lambda: f.read(1024 * 1024), b""):
            h.update(chunk)
    return h.hexdigest()


@dataclass
class MediaProbe:
    size_bytes: int
    width: int
    height: int
    source_fps: float
    frame_count: int
    duration_seconds: float


class LockedDinov2Loader:
    """Thread-safe offline loader enforcing locked DINOv2 revision and weights SHA-256."""

    def __init__(self, model_dir: Path | str = DEFAULT_MODEL_DIR):
        self.model_dir = Path(model_dir)
        self._model = None
        self._load_seconds: float | None = None
        self._weights_sha256: str | None = None

    @property
    def load_seconds(self) -> float | None:
        return self._load_seconds

    def verify_artifacts(self) -> tuple[Path, Path]:
        hub_dir = self.model_dir / f"facebookresearch_dinov2_{DINOV2_REVISION}"
        weights_path = self.model_dir / "checkpoints" / "dinov2_vits14_pretrain.pth"
        if not hub_dir.exists() or not (hub_dir / "hubconf.py").exists():
            raise PipelineError(
                "MODEL_LOAD_FAILED",
                retryable=True,
                phase="model_load",
                safe_message=f"Locked DINOv2 hub snapshot missing for revision {DINOV2_REVISION}",
            )
        if not weights_path.exists():
            raise PipelineError(
                "MODEL_LOAD_FAILED",
                retryable=True,
                phase="model_load",
                safe_message="Locked DINOv2 checkpoint file missing",
            )
        actual_sha = sha256_file(weights_path)
        if actual_sha != DINOV2_WEIGHTS_SHA256:
            raise PipelineError(
                "MODEL_VERSION_MISMATCH",
                retryable=False,
                phase="model_load",
                safe_message=(
                    f"Weights SHA-256 mismatch: expected {DINOV2_WEIGHTS_SHA256}, got {actual_sha}"
                ),
            )
        self._weights_sha256 = actual_sha
        return hub_dir, weights_path

    def get_model(self):
        if self._model is not None:
            return self._model
        hub_dir, weights_path = self.verify_artifacts()
        try:
            import torch

            t0 = time.perf_counter()
            torch.set_num_threads(4)
            net = torch.hub.load(
                str(hub_dir),
                "dinov2_vits14",
                source="local",
                pretrained=False,
            )
            state_dict = torch.load(str(weights_path), map_location="cpu", weights_only=True)
            net.load_state_dict(state_dict)
            self._model = net.eval().cpu()
            self._load_seconds = time.perf_counter() - t0
            return self._model
        except PipelineError:
            raise
        except Exception as exc:
            raise PipelineError(
                "MODEL_LOAD_FAILED",
                retryable=True,
                phase="model_load",
                safe_message=f"Failed to initialize DINOv2 ViT-S/14 offline model: {type(exc).__name__}",
            ) from exc


def probe_video(
    path: Path | str,
    *,
    max_duration_seconds: float = DEFAULT_UPLOAD_MAX_DURATION_SECONDS,
    max_bytes: int = DEFAULT_UPLOAD_MAX_BYTES,
    max_width: int = DEFAULT_MAX_WIDTH,
    max_height: int = DEFAULT_MAX_HEIGHT,
) -> MediaProbe:
    p = Path(path)
    if not p.exists() or not p.is_file():
        raise PipelineError("INVALID_MEDIA", False, "probe", "Video file not found in allowed storage")
    size_bytes = p.stat().st_size
    if size_bytes <= 0:
        raise PipelineError("INVALID_MEDIA", False, "probe", "Video file is empty (0 bytes)")
    if max_bytes and size_bytes > max_bytes:
        raise PipelineError(
            "MEDIA_LIMIT_EXCEEDED",
            False,
            "probe",
            f"Video size {size_bytes} bytes exceeds limit {max_bytes} bytes",
        )

    cap = cv2.VideoCapture(str(p))
    if not cap.isOpened():
        raise PipelineError("INVALID_MEDIA", False, "probe", "Unable to open video container")
    try:
        fps = float(cap.get(cv2.CAP_PROP_FPS) or 0.0)
        count = int(cap.get(cv2.CAP_PROP_FRAME_COUNT) or 0)
        width = int(cap.get(cv2.CAP_PROP_FRAME_WIDTH) or 0)
        height = int(cap.get(cv2.CAP_PROP_FRAME_HEIGHT) or 0)
    finally:
        cap.release()

    if fps <= 0.0 or count <= 0 or width <= 0 or height <= 0:
        raise PipelineError(
            "NO_DECODABLE_FRAMES",
            False,
            "probe",
            "Video has invalid FPS, frame count, or dimensions",
        )

    duration = count / fps
    if max_duration_seconds and duration > max_duration_seconds:
        raise PipelineError(
            "MEDIA_LIMIT_EXCEEDED",
            False,
            "probe",
            f"Video duration {duration:.2f}s exceeds limit {max_duration_seconds:.2f}s (no silent truncation)",
        )
    if (max_width and width > max_width) or (max_height and height > max_height):
        raise PipelineError(
            "MEDIA_LIMIT_EXCEEDED",
            False,
            "probe",
            f"Resolution {width}x{height} exceeds limit {max_width}x{max_height}",
        )
    return MediaProbe(
        size_bytes=size_bytes,
        width=width,
        height=height,
        source_fps=fps,
        frame_count=count,
        duration_seconds=duration,
    )


def _compute_phash_hex(frame_bgr: np.ndarray) -> str:
    gray = cv2.cvtColor(frame_bgr, cv2.COLOR_BGR2GRAY)
    small = cv2.resize(gray, (32, 32), interpolation=cv2.INTER_AREA).astype(np.float32)
    coeff = cv2.dct(small)[:8, :8].reshape(-1)[1:]  # discard DC; 63 meaningful bits
    return np.packbits(coeff > np.median(coeff)).tobytes().hex()


def extract_features(
    path: Path | str,
    model_loader: LockedDinov2Loader,
    *,
    expected_sha256: str | None = None,
    sample_fps: float = SAMPLE_FPS,
    max_duration_seconds: float = DEFAULT_UPLOAD_MAX_DURATION_SECONDS,
    max_bytes: int = DEFAULT_UPLOAD_MAX_BYTES,
) -> dict[str, Any]:
    """Fail-closed single-pass decode + pHash (phash-dct63-v2) + DINOv2 ViT-S/14 CLS embeddings."""
    if sample_fps <= 0:
        raise ValueError("sample_fps must be positive")
    p = Path(path)

    t_hash0 = time.perf_counter()
    actual_sha256 = sha256_file(p) if p.exists() and p.is_file() else ""
    hash_ms = (time.perf_counter() - t_hash0) * 1000.0
    if not actual_sha256:
        raise PipelineError("INVALID_MEDIA", False, "hash", "Video file unreadable or missing")
    if expected_sha256 and actual_sha256.lower() != expected_sha256.lower():
        raise PipelineError(
            "SHA256_MISMATCH",
            False,
            "hash",
            f"Asset SHA-256 mismatch: expected {expected_sha256}, actual {actual_sha256}",
        )

    probe = probe_video(
        p,
        max_duration_seconds=max_duration_seconds,
        max_bytes=max_bytes,
    )

    # Ensure model loads before scanning frames so weight tampering fails fast
    import torch

    net = model_loader.get_model()

    t_feat0 = time.perf_counter()
    cap = cv2.VideoCapture(str(p))
    if not cap.isOpened():
        raise PipelineError("INVALID_MEDIA", False, "decode", "Cannot reopen video container")

    mean = np.array([0.485, 0.456, 0.406], dtype=np.float32)[None, None, :]
    std = np.array([0.229, 0.224, 0.225], dtype=np.float32)[None, None, :]

    times: list[float] = []
    hashes: list[str] = []
    mirrored_hashes: list[str] = []
    vectors: list[np.ndarray] = []
    batch: list[np.ndarray] = []

    def flush_batch() -> None:
        if not batch:
            return
        tensor = torch.from_numpy(np.stack(batch))
        with torch.inference_mode():
            out = torch.nn.functional.normalize(net(tensor), dim=1)
        vectors.append(out.numpy().astype(np.float32))
        batch.clear()

    try:
        for t in np.arange(0, probe.duration_seconds, 1.0 / sample_fps):
            frame_index = min(int(round(t * probe.source_fps)), probe.frame_count - 1)
            cap.set(cv2.CAP_PROP_POS_FRAMES, frame_index)
            ok, frame = cap.read()
            if not ok or frame is None:
                raise PipelineError(
                    "NO_DECODABLE_FRAMES",
                    False,
                    "decode",
                    f"Frame decode failed at index {frame_index} ({t:.3f}s)",
                )
            times.append(float(frame_index / probe.source_fps))
            hashes.append(_compute_phash_hex(frame))
            mirrored_hashes.append(_compute_phash_hex(cv2.flip(frame, 1)))

            rgb = cv2.cvtColor(cv2.resize(frame, (224, 224), interpolation=cv2.INTER_AREA), cv2.COLOR_BGR2RGB)
            tensor = ((rgb.astype(np.float32) / 255.0 - mean) / std).transpose(2, 0, 1)
            batch.append(tensor)
            if len(batch) == 16:
                flush_batch()
        flush_batch()
    finally:
        cap.release()

    if not times:
        raise PipelineError("NO_DECODABLE_FRAMES", False, "decode", "Zero sampled frames extracted")

    embeddings = np.concatenate(vectors, axis=0).astype(np.float32)
    feat_ms = (time.perf_counter() - t_feat0) * 1000.0

    return {
        "pipeline_version": PIPELINE_VERSION,
        "sha256": actual_sha256,
        "media": {
            "sizeBytes": probe.size_bytes,
            "durationSeconds": probe.duration_seconds,
            "width": probe.width,
            "height": probe.height,
            "sourceFps": probe.source_fps,
            "sampledFrameCount": len(times),
            "sampleFps": sample_fps,
        },
        "times": times,
        "phash": {
            "version": PHASH_VERSION,
            "hashes": hashes,
            "mirrored_hashes": mirrored_hashes,
        },
        "dinov2": {
            "version": DINOV2_FORMAT_VERSION,
            "revision": DINOV2_REVISION,
            "weights_sha256": DINOV2_WEIGHTS_SHA256,
            "preprocessing": DINOV2_PREPROCESSING_ID,
            "embeddings": embeddings,  # shape (N, 384), float32 L2-normalized
        },
        "timings_ms": {
            "hash": round(hash_ms, 3),
            "decodeAndFeatures": round(feat_ms, 3),
            "modelLoad": round((model_loader.load_seconds or 0.0) * 1000.0, 3),
        },
    }


def _phash_distance_matrix(query_hashes: list[str], ref_hashes: list[str]) -> np.ndarray:
    q = np.array([list(bytes.fromhex(h)) for h in query_hashes], dtype=np.uint8)
    r = np.array([list(bytes.fromhex(h)) for h in ref_hashes], dtype=np.uint8)
    return POPCOUNT[np.bitwise_xor(q[:, None, :], r[None, :, :])].sum(axis=2) / 63.0


def align_temporal(
    similarity: np.ndarray,
    q_times: np.ndarray,
    q_duration: float,
    q_fps: float,
    r_times: np.ndarray,
    r_duration: float,
    r_fps: float,
) -> dict[str, Any]:
    """Exact VF-AI-002 temporal affine alignment: t_source = offset + speed * t_query."""
    best = {
        "score": 0.0,
        "query_interval": None,
        "source_interval": None,
        "speed": None,
        "coverage": 0.0,
        "matched_frames": 0,
    }
    if len(q_times) < MIN_MATCHED_FRAMES or len(r_times) < MIN_MATCHED_FRAMES:
        return best

    r_len = len(r_times)
    q_len = len(q_times)
    q_idx_range = np.arange(q_len)[None, :]

    for speed in ALIGN_SPEEDS:
        offsets = np.arange(-int(q_times[-1] * speed * r_fps), r_len)
        index = np.rint(offsets[:, None] + q_times[None, :] * speed * r_fps).astype(int)
        valid = (index >= 0) & (index < r_len)
        counts = valid.sum(axis=1)
        scores = similarity[q_idx_range, np.clip(index, 0, r_len - 1)]
        scores = np.where(valid, scores, 0.0)
        means = scores.sum(axis=1) / q_len
        means[(counts < MIN_MATCHED_FRAMES) | (counts < MIN_QUERY_COVERAGE * q_len)] = -1.0
        k = int(np.argmax(means))
        if means[k] > best["score"]:
            qids = np.flatnonzero(valid[k])
            ids = index[k, qids]
            best = {
                "score": float(means[k]),
                "speed": float(speed),
                "coverage": float(counts[k] / q_len),
                "matched_frames": int(counts[k]),
                "query_interval": [
                    float(q_times[qids[0]]),
                    min(float(q_duration), float(q_times[qids[-1]] + 1.0 / q_fps)),
                ],
                "source_interval": [
                    float(r_times[ids[0]]),
                    min(float(r_duration), float(r_times[ids[-1]] + 1.0 / r_fps)),
                ],
            }
    return best


def match_pair(query_feat: dict[str, Any], ref_feat: dict[str, Any]) -> dict[str, Any]:
    """Compare one query against one eligible gallery source across Exact, pHash, and DINOv2."""
    q_sha = query_feat["sha256"]
    r_sha = ref_feat["sha256"]
    q_dur = float(query_feat["duration"])
    r_dur = float(ref_feat["duration"])

    # Branch A: Exact byte match
    exact_equal = q_sha == r_sha
    exact_score = 1.0 if exact_equal else 0.0

    # Branch B: pHash (normal + mirrored, dct63-v2)
    q_times = np.asarray(query_feat["times"], dtype=np.float64)
    r_times = np.asarray(ref_feat["times"], dtype=np.float64)
    q_fps = float(query_feat["sample_fps"])
    r_fps = float(ref_feat["sample_fps"])

    phash_best: dict[str, Any] = {"score": 0.0, "orientation": "normal"}
    if len(q_times) > 0 and len(r_times) > 0:
        phash_best = {"score": -1.0}
        for orientation, q_list in (
            ("normal", query_feat["hashes"]),
            ("mirrored", query_feat["mirrored_hashes"]),
        ):
            sim_p = 1.0 - _phash_distance_matrix(q_list, ref_feat["hashes"])
            cand = align_temporal(sim_p, q_times, q_dur, q_fps, r_times, r_dur, r_fps)
            if cand["score"] > phash_best["score"]:
                phash_best = dict(cand, orientation=orientation)

    # Branch C: DINOv2 ViT-S/14 CLS cosine similarity (NO pHash hard gate!)
    q_emb = np.asarray(query_feat["embeddings"], dtype=np.float32)
    r_emb = np.asarray(ref_feat["embeddings"], dtype=np.float32)
    if len(q_emb) > 0 and len(r_emb) > 0:
        sim_d = q_emb @ r_emb.T
        dino_best = align_temporal(sim_d, q_times, q_dur, q_fps, r_times, r_dur, r_fps)
    else:
        dino_best = {"score": 0.0}

    p_score = float(max(0.0, phash_best.get("score", 0.0)))
    d_score = float(max(0.0, dino_best.get("score", 0.0)))

    matched_by = []
    if exact_score >= THRESHOLDS["exact"]:
        matched_by.append("exact")
    if d_score >= THRESHOLDS["dinov2"]:
        matched_by.append("dinov2")
    if p_score >= THRESHOLDS["phash"]:
        matched_by.append("phash")

    return {
        "exact_score": exact_score,
        "phash_score": p_score,
        "dinov2_score": d_score,
        "matched_by": matched_by,
        "exact_hit": exact_score >= THRESHOLDS["exact"],
        "phash_hit": p_score >= THRESHOLDS["phash"],
        "dinov2_hit": d_score >= THRESHOLDS["dinov2"],
        "hybrid_hit": bool(matched_by),
        "phash_align": phash_best,
        "dinov2_align": dino_best,
    }


def match_against_gallery(
    query_video_id: str,
    query_feat: dict[str, Any],
    gallery_items: list[dict[str, Any]],
    *,
    top_k_per_method: int = TOP_K_PER_METHOD,
) -> dict[str, Any]:
    """
    Evaluate all eligible gallery sources independently across Exact, pHash, DINOv2,
    exclude self-match (same videoId), keep Top-K per method above threshold, and union.
    """
    t0 = time.perf_counter()
    raw_pairs: list[dict[str, Any]] = []
    scanned_count = 0
    excluded_self = False

    for ref in gallery_items:
        ref_vid = ref["source_video_id"]
        if ref_vid == query_video_id:
            excluded_self = True
            continue
        scanned_count += 1
        pair = match_pair(query_feat, ref["features"])
        pair["sourceVideoId"] = ref_vid
        pair["sourceAssetVersion"] = int(ref["source_asset_version"])
        pair["sourceSha256"] = ref["source_sha256"]
        pair["referenceFeatureVersion"] = ref["reference_feature_version"]
        pair["sourceKind"] = ref.get("source_kind", "gallery_v1")
        pair["referenceIndexVersion"] = ref.get("index_version", "")
        raw_pairs.append(pair)

    exact_hits = sorted(
        [r for r in raw_pairs if r["exact_hit"]],
        key=lambda r: (-r["exact_score"], -r["dinov2_score"], r["sourceVideoId"]),
    )[:top_k_per_method]
    dino_hits = sorted(
        [r for r in raw_pairs if r["dinov2_hit"]],
        key=lambda r: (-r["dinov2_score"], -r["phash_score"], r["sourceVideoId"]),
    )[:top_k_per_method]
    phash_hits = sorted(
        [r for r in raw_pairs if r["phash_hit"]],
        key=lambda r: (-r["phash_score"], -r["dinov2_score"], r["sourceVideoId"]),
    )[:top_k_per_method]

    selected_map: dict[tuple[str, int], dict[str, Any]] = {}
    for item in exact_hits + dino_hits + phash_hits:
        key = (item["sourceVideoId"], item["sourceAssetVersion"])
        selected_map[key] = item

    # Deterministic display priority for human moderators: Exact > DINOv2 >= thr > pHash-only
    def _priority_sort_key(r: dict[str, Any]):
        tier = 0 if r["exact_hit"] else (1 if r["dinov2_hit"] else 2)
        return (
            tier,
            -r["exact_score"],
            -r["dinov2_score"],
            -r["phash_score"],
            r["sourceVideoId"],
        )

    candidates_formatted: list[dict[str, Any]] = []
    for r in sorted(selected_map.values(), key=_priority_sort_key):
        segments = []
        if r["exact_hit"]:
            segments.append({
                "method": "exact",
                "queryStartSeconds": 0.0,
                "queryEndSeconds": round(float(query_feat["duration"]), 4),
                "sourceStartSeconds": 0.0,
                "sourceEndSeconds": round(float(next(
                    g["features"]["duration"] for g in gallery_items
                    if g["source_video_id"] == r["sourceVideoId"]
                )), 4),
                "speed": 1.0,
                "orientation": "normal",
                "queryCoverage": 1.0,
                "matchedFrames": int(len(query_feat["times"])),
            })
        if r["dinov2_hit"]:
            da = r["dinov2_align"]
            segments.append({
                "method": "dinov2",
                "queryStartSeconds": round(float(da["query_interval"][0]), 4),
                "queryEndSeconds": round(float(da["query_interval"][1]), 4),
                "sourceStartSeconds": round(float(da["source_interval"][0]), 4),
                "sourceEndSeconds": round(float(da["source_interval"][1]), 4),
                "speed": da["speed"],
                "orientation": "normal",
                "queryCoverage": round(float(da["coverage"]), 4),
                "matchedFrames": int(da["matched_frames"]),
            })
        if r["phash_hit"]:
            pa = r["phash_align"]
            segments.append({
                "method": "phash",
                "queryStartSeconds": round(float(pa["query_interval"][0]), 4),
                "queryEndSeconds": round(float(pa["query_interval"][1]), 4),
                "sourceStartSeconds": round(float(pa["source_interval"][0]), 4),
                "sourceEndSeconds": round(float(pa["source_interval"][1]), 4),
                "speed": pa["speed"],
                "orientation": pa.get("orientation", "normal"),
                "queryCoverage": round(float(pa["coverage"]), 4),
                "matchedFrames": int(pa["matched_frames"]),
            })

        candidates_formatted.append({
            "sourceVideoId": r["sourceVideoId"],
            "sourceAssetVersion": r["sourceAssetVersion"],
            "sourceSha256": r["sourceSha256"],
            "referenceFeatureVersion": r["referenceFeatureVersion"],
            "sourceKind": r.get("sourceKind", "gallery_v1"),
            "referenceIndexVersion": r.get("referenceIndexVersion", ""),
            "matchedBy": r["matched_by"],
            "exactByteMatch": bool(r["exact_hit"]),
            "scores": {
                "exact": float(r["exact_score"]) if math.isfinite(r["exact_score"]) else 0.0,
                "phash": float(r["phash_score"]) if math.isfinite(r["phash_score"]) else 0.0,
                "dinov2": float(r["dinov2_score"]) if math.isfinite(r["dinov2_score"]) else 0.0,
            },
            "thresholdsApplied": dict(THRESHOLDS),
            "policyVersion": POLICY_VERSION,
            "segments": segments,
            "reviewSignal": "candidate_only",
        })

    query_ms = (time.perf_counter() - t0) * 1000.0
    return {
        "candidates": candidates_formatted,
        "raw_pairs": raw_pairs,
        "scanned_source_count": scanned_count,
        "excluded_query_video_id": excluded_self,
        "query_ms": round(query_ms, 3),
    }
