"""Production Copyright V2 Local-Global Matcher (VF-V2-006 WP2).

Self-contained port of the frozen V2 algorithm (`SW2s_086_082_floor_035` +
`Frame-Peak Top-15 Retrieval`) with ZERO dependency on `research/` packages
and ZERO hardcoded research paths.

Preserves exact parity with:
  - research/vf_v2_local_matching/sliding_window.py
  - research/vf_v2_local_matching/localization.py
  - research/vf_v2_local_matching/hybrid_matcher.py
  - research/vf_v2_benchmark/extended_eval.py::FramePeakCandidateIndex

Strict invariants:
  - Exact SHA-256 matching is unchanged from V1.
  - pHash is NEVER used as a hard gate for DINOv2.
  - Global score is NEVER used as a hard gate blocking Local Matching.
  - A single high-similarity frame NEVER triggers a match (>= 2 frames required).
  - Similarity score is NEVER interpreted as legal copyright violation probability;
    all V2 matches are strictly `reviewSignal = "candidate_only"`.
"""
from __future__ import annotations

import math
import time
from dataclasses import dataclass, field
from typing import Any

import numpy as np

from config import (
    ALIGN_SPEEDS,
    MIN_MATCHED_FRAMES,
    MIN_QUERY_COVERAGE,
    PIPELINE_VERSION,
    POLICY_VERSION,
    THRESHOLDS,
)
from pipeline import POPCOUNT
from v2_config import (
    V2_ALGORITHM_VERSION,
    V2_CONFIG_HASH,
    V2_FRAME_FLOOR,
    V2_LOCAL_SCORE_THRESHOLD,
    V2_MAX_CANDIDATES_PER_EVIDENCE,
    V2_MAX_EVIDENCE_FRAME_PAIRS_PER_SEGMENT,
    V2_MAX_SEGMENTS_PER_CANDIDATE,
    V2_MERGE_MAX_GAP_SEC,
    V2_MERGE_OFFSET_TOL_SEC,
    V2_MERGE_SPEED_TOL,
    V2_MIN_MATCHED_FRAMES,
    V2_MIN_STRONG_RATIO,
    V2_NMS_CONTAINMENT_THRESHOLD,
    V2_NMS_IOU_THRESHOLD,
    V2_PHASH_SANITY_FLOOR,
    V2_REQUIRED_LIMITATIONS,
    V2_STRIDE_FRAMES,
    V2_TOP_K_RETRIEVAL,
    V2_WINDOW_SECONDS,
)


@dataclass(frozen=True)
class V2DetectedSegment:
    """Standardized V2 localized evidence segment (WP4/WP5 contract)."""

    reference_video_id: str
    query_start: float
    query_end: float
    reference_start: float
    reference_end: float
    similarity_score: float
    method: str
    model_version: str
    matched_frames: int = 0
    playback_speed: float = 1.0
    query_coverage: float = 0.0
    reference_coverage: float = 0.0
    evidence_frame_pairs: tuple[tuple[int, int, float], ...] = field(default_factory=tuple)
    evidence_timestamps: tuple[tuple[float, float, float], ...] = field(default_factory=tuple)
    orientation: str = "normal"
    branch: str = ""
    background_contrast: float = 0.0

    def to_dict(
        self,
        *,
        max_evidence_pairs: int = V2_MAX_EVIDENCE_FRAME_PAIRS_PER_SEGMENT,
    ) -> dict[str, Any]:
        pairs = list(self.evidence_frame_pairs)
        ts_pairs = list(self.evidence_timestamps)
        if max_evidence_pairs > 0 and len(pairs) > max_evidence_pairs:
            idx = np.linspace(0, len(pairs) - 1, num=max_evidence_pairs, dtype=int)
            pairs = [pairs[i] for i in idx]
            if len(ts_pairs) == len(self.evidence_frame_pairs):
                ts_pairs = [ts_pairs[i] for i in idx]

        return {
            "reference_video_id": self.reference_video_id,
            "query_start": round(float(self.query_start), 4),
            "query_end": round(float(self.query_end), 4),
            "reference_start": round(float(self.reference_start), 4),
            "reference_end": round(float(self.reference_end), 4),
            "similarity_score": round(float(self.similarity_score), 6),
            "method": self.method,
            "model_version": self.model_version,
            "matched_frames": int(self.matched_frames),
            "playback_speed": round(float(self.playback_speed), 4),
            "query_coverage": round(float(self.query_coverage), 4),
            "reference_coverage": round(float(self.reference_coverage), 4),
            "evidence_frame_pairs": [
                {
                    "qFrame": int(q),
                    "rFrame": int(r),
                    "qSec": round(float(ts_pairs[i][0]), 3) if i < len(ts_pairs) else float(q),
                    "rSec": round(float(ts_pairs[i][1]), 3) if i < len(ts_pairs) else float(r),
                    "score": round(float(s), 6),
                }
                for i, (q, r, s) in enumerate(pairs)
            ],
            "orientation": self.orientation,
            "branch": self.branch,
            "background_contrast": round(float(self.background_contrast), 6),
        }


def clamp_interval(start: float, end: float, duration: float) -> tuple[float, float]:
    dur = max(0.0, float(duration))
    s = max(0.0, min(float(start), dur))
    e = max(s, min(float(end), dur))
    return s, e


def compute_temporal_iou(a_start: float, a_end: float, b_start: float, b_end: float) -> float:
    if a_end < a_start or b_end < b_start:
        raise ValueError("Interval end must be >= start")
    inter = max(0.0, min(a_end, b_end) - max(a_start, b_start))
    union = (a_end - a_start) + (b_end - b_start) - inter
    return float(inter / union) if union > 0.0 else 0.0


def compute_interval_containment(
    inner_start: float, inner_end: float, outer_start: float, outer_end: float
) -> float:
    length = inner_end - inner_start
    if length <= 0.0:
        return 0.0
    inter = max(0.0, min(inner_end, outer_end) - max(inner_start, outer_start))
    return float(inter / length)


def _hashes_to_bytes(hashes: list[str]) -> np.ndarray:
    if not hashes:
        return np.zeros((0, 8), dtype=np.uint8)
    return np.array([list(bytes.fromhex(h)) for h in hashes], dtype=np.uint8)


def _phash_similarity_matrix(q_bytes: np.ndarray, r_bytes: np.ndarray) -> np.ndarray:
    if q_bytes.shape[0] == 0 or r_bytes.shape[0] == 0:
        return np.zeros((q_bytes.shape[0], r_bytes.shape[0]), dtype=np.float32)
    dist = POPCOUNT[np.bitwise_xor(q_bytes[:, None, :], r_bytes[None, :, :])].sum(axis=2) / 63.0
    return (1.0 - dist).astype(np.float32)


def _v1_align_temporal_with_pairs(
    similarity: np.ndarray,
    q_times: np.ndarray,
    q_duration: float,
    q_fps: float,
    r_times: np.ndarray,
    r_duration: float,
    r_fps: float,
) -> dict[str, Any]:
    """Exact mirror of V1 align_temporal returning aligned frame pairs."""
    best: dict[str, Any] = {
        "score": 0.0,
        "query_interval": None,
        "source_interval": None,
        "speed": None,
        "coverage": 0.0,
        "matched_frames": 0,
        "pairs": [],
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
            pairs = [(int(qi), int(ri), float(similarity[qi, ri])) for qi, ri in zip(qids, ids)]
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
                "pairs": pairs,
            }
    return best


def build_segment_from_pairs(
    *,
    reference_video_id: str,
    evidence_pairs: list[tuple[int, int, float]],
    q_times: np.ndarray,
    q_duration: float,
    q_fps: float,
    r_times: np.ndarray,
    r_duration: float,
    r_fps: float,
    playback_speed: float,
    method: str,
    model_version: str,
    orientation: str = "normal",
    branch: str = "",
    similarity_matrix: np.ndarray | None = None,
    override_score: float | None = None,
) -> V2DetectedSegment:
    if not evidence_pairs:
        raise ValueError("evidence_pairs must be non-empty")

    by_q: dict[int, tuple[int, int, float]] = {}
    for q_idx, r_idx, sim in evidence_pairs:
        q_i, r_i, s_f = int(q_idx), int(r_idx), float(sim)
        if q_i not in by_q or s_f > by_q[q_i][2]:
            by_q[q_i] = (q_i, r_i, s_f)

    ordered = [by_q[q] for q in sorted(by_q.keys())]
    q_indices = [p[0] for p in ordered]
    r_indices = [p[1] for p in ordered]
    sims = [p[2] for p in ordered]

    q_start_raw = float(q_times[q_indices[0]])
    q_end_raw = float(q_times[q_indices[-1]]) + 1.0 / max(q_fps, 1e-6)
    r_start_raw = float(r_times[min(r_indices)])
    r_end_raw = float(r_times[max(r_indices)]) + 1.0 / max(r_fps, 1e-6)

    q_start, q_end = clamp_interval(q_start_raw, q_end_raw, q_duration)
    r_start, r_end = clamp_interval(r_start_raw, r_end_raw, r_duration)

    score = float(override_score) if override_score is not None else float(np.mean(sims))
    matched_frames = len(ordered)
    q_cov = max(0.0, min(1.0, float((q_end - q_start) / q_duration))) if q_duration > 0 else 0.0
    r_cov = max(0.0, min(1.0, float((r_end - r_start) / r_duration))) if r_duration > 0 else 0.0

    contrast = 0.0
    if similarity_matrix is not None and similarity_matrix.shape[1] > 1:
        row_means = []
        r_len = similarity_matrix.shape[1]
        for q_i, r_i, s_f in ordered:
            row = similarity_matrix[q_i]
            mask = np.ones(r_len, dtype=bool)
            mask[max(0, r_i - 1) : min(r_len, r_i + 2)] = False
            if np.any(mask):
                row_means.append(s_f - float(np.mean(row[mask])))
        if row_means:
            contrast = float(np.mean(row_means))

    ev_ts = tuple(
        (float(q_times[q_i]), float(r_times[r_i]), float(s_f))
        for q_i, r_i, s_f in ordered
    )

    return V2DetectedSegment(
        reference_video_id=reference_video_id,
        query_start=q_start,
        query_end=q_end,
        reference_start=r_start,
        reference_end=r_end,
        similarity_score=score,
        method=method,
        model_version=model_version,
        matched_frames=matched_frames,
        playback_speed=float(playback_speed),
        query_coverage=q_cov,
        reference_coverage=r_cov,
        evidence_frame_pairs=tuple(ordered),
        evidence_timestamps=ev_ts,
        orientation=orientation,
        branch=branch,
        background_contrast=contrast,
    )


def _are_segments_mergeable(
    a: V2DetectedSegment,
    b: V2DetectedSegment,
    *,
    max_gap_sec: float = V2_MERGE_MAX_GAP_SEC,
    speed_tol: float = V2_MERGE_SPEED_TOL,
    offset_tol_sec: float = V2_MERGE_OFFSET_TOL_SEC,
) -> bool:
    if a.reference_video_id != b.reference_video_id:
        return False
    if a.orientation != b.orientation or a.branch != b.branch:
        return False
    if b.query_start > a.query_end + max_gap_sec + 1e-6:
        return False
    if abs(a.playback_speed - b.playback_speed) > speed_tol + 1e-6:
        return False

    avg_speed = 0.5 * (a.playback_speed + b.playback_speed)
    pred_b_ref_start = a.reference_start + avg_speed * (b.query_start - a.query_start)
    if abs(pred_b_ref_start - b.reference_start) > offset_tol_sec + 1e-6:
        return False

    pred_b_ref_end = a.reference_start + avg_speed * (b.query_end - a.query_start)
    if abs(pred_b_ref_end - b.reference_end) > offset_tol_sec + 1.0:
        return False

    if b.reference_end < a.reference_start - offset_tol_sec:
        return False
    if b.reference_start > a.reference_end + max_gap_sec * max(avg_speed, 1.0) + offset_tol_sec:
        return False
    return True


def merge_consistent_segments_v2(
    segments: list[V2DetectedSegment],
    *,
    q_times: np.ndarray,
    q_duration: float,
    q_fps: float,
    r_times: np.ndarray,
    r_duration: float,
    r_fps: float,
    similarity_matrix: np.ndarray | None = None,
    max_gap_sec: float = V2_MERGE_MAX_GAP_SEC,
    speed_tol: float = V2_MERGE_SPEED_TOL,
    offset_tol_sec: float = V2_MERGE_OFFSET_TOL_SEC,
) -> list[V2DetectedSegment]:
    if len(segments) <= 1:
        return list(segments)

    ordered = sorted(
        segments,
        key=lambda s: (
            s.reference_video_id,
            s.branch,
            s.orientation,
            s.query_start,
            s.query_end,
            -s.similarity_score,
        ),
    )

    clusters: list[list[V2DetectedSegment]] = []
    for seg in ordered:
        placed = False
        for cluster in clusters:
            if _are_segments_mergeable(
                cluster[-1],
                seg,
                max_gap_sec=max_gap_sec,
                speed_tol=speed_tol,
                offset_tol_sec=offset_tol_sec,
            ):
                cluster.append(seg)
                placed = True
                break
        if not placed:
            clusters.append([seg])

    merged_out: list[V2DetectedSegment] = []
    for cluster in clusters:
        if len(cluster) == 1:
            merged_out.append(cluster[0])
            continue
        all_pairs: list[tuple[int, int, float]] = []
        for s in cluster:
            all_pairs.extend(s.evidence_frame_pairs)
        best_rep = max(cluster, key=lambda s: (s.similarity_score, s.matched_frames))
        weights = [max(1, s.matched_frames) for s in cluster]
        avg_speed = float(np.average([s.playback_speed for s in cluster], weights=weights))
        merged_out.append(
            build_segment_from_pairs(
                reference_video_id=best_rep.reference_video_id,
                evidence_pairs=all_pairs,
                q_times=q_times,
                q_duration=q_duration,
                q_fps=q_fps,
                r_times=r_times,
                r_duration=r_duration,
                r_fps=r_fps,
                playback_speed=avg_speed,
                method=best_rep.method,
                model_version=best_rep.model_version,
                orientation=best_rep.orientation,
                branch=best_rep.branch,
                similarity_matrix=similarity_matrix,
            )
        )
    return merged_out


def temporal_nms_v2(
    segments: list[V2DetectedSegment],
    *,
    iou_threshold: float = V2_NMS_IOU_THRESHOLD,
    containment_threshold: float = V2_NMS_CONTAINMENT_THRESHOLD,
) -> list[V2DetectedSegment]:
    if len(segments) <= 1:
        return list(segments)

    by_ref: dict[str, list[V2DetectedSegment]] = {}
    for s in segments:
        by_ref.setdefault(s.reference_video_id, []).append(s)

    kept_all: list[V2DetectedSegment] = []
    for ref_id in sorted(by_ref.keys()):
        cands = sorted(
            by_ref[ref_id],
            key=lambda s: (
                s.similarity_score + 0.015 * min(s.matched_frames, 12),
                s.similarity_score,
                s.matched_frames,
                -(s.query_start),
            ),
            reverse=True,
        )
        kept: list[V2DetectedSegment] = []
        for cand in cands:
            suppressed = False
            for k in kept:
                q_iou = compute_temporal_iou(cand.query_start, cand.query_end, k.query_start, k.query_end)
                contain_in_k = compute_interval_containment(cand.query_start, cand.query_end, k.query_start, k.query_end)
                contain_k = compute_interval_containment(k.query_start, k.query_end, cand.query_start, cand.query_end)
                if q_iou >= iou_threshold or contain_in_k >= containment_threshold or contain_k >= containment_threshold:
                    suppressed = True
                    break
            if not suppressed:
                kept.append(cand)
        kept.sort(key=lambda s: (s.query_start, s.query_end))
        kept_all.extend(kept)
    return kept_all


def sliding_window_match_v2(
    similarity: np.ndarray,
    *,
    reference_video_id: str,
    q_times: np.ndarray,
    q_duration: float,
    q_fps: float,
    r_times: np.ndarray,
    r_duration: float,
    r_fps: float,
    window_seconds: float = V2_WINDOW_SECONDS,
    stride_frames: int = V2_STRIDE_FRAMES,
    speeds: tuple[float, ...] = ALIGN_SPEEDS,
    score_threshold: float = V2_LOCAL_SCORE_THRESHOLD,
    frame_floor: float = V2_FRAME_FLOOR,
    min_strong_ratio: float = V2_MIN_STRONG_RATIO,
    min_matched_frames: int = V2_MIN_MATCHED_FRAMES,
    branch: str = "dinov2",
    orientation: str = "normal",
    model_version: str = V2_ALGORITHM_VERSION,
) -> tuple[list[V2DetectedSegment], float, float]:
    """Frozen Sliding Window local matcher returning (segments, best_score, localization_ms)."""
    q_len, r_len = similarity.shape
    w_frames = max(2, int(round(window_seconds * q_fps)))
    min_frames = max(2, min_matched_frames)
    if q_len < w_frames or r_len < min_frames or w_frames < min_frames:
        return [], 0.0, 0.0

    min_strong_frames = max(2, int(math.ceil(min_strong_ratio * w_frames)))
    if w_frames == 2:
        min_strong_frames = 2

    method_label = f"local_sliding_window_{branch}_w{int(round(window_seconds))}s"

    row_max = similarity.max(axis=1)
    if int(np.sum(row_max >= frame_floor)) < min_strong_frames:
        return [], 0.0, 0.0

    raw_segments: list[V2DetectedSegment] = []
    best_score = 0.0
    q_starts = range(0, q_len - w_frames + 1, max(1, int(stride_frames)))
    k_range = np.arange(w_frames, dtype=np.int64)

    for speed in speeds:
        for q0 in q_starts:
            if int(np.sum(row_max[q0 : q0 + w_frames] >= frame_floor)) < min_strong_frames:
                continue
            dt = q_times[q0 : q0 + w_frames] - q_times[q0]
            rel_r = np.rint(dt * speed * r_fps).astype(np.int64)
            max_rel_r = int(rel_r[-1])
            if max_rel_r >= r_len:
                continue
            n_r0 = r_len - max_rel_r
            if n_r0 <= 0:
                continue

            r0_arr = np.arange(n_r0, dtype=np.int64)
            r_mat = r0_arr[:, None] + rel_r[None, :]
            q_idx = q0 + k_range[None, :]
            vals = similarity[q_idx, r_mat]

            strong_counts = (vals >= frame_floor).sum(axis=1)
            valid_mask = strong_counts >= min_strong_frames

            if w_frames >= 3 and np.any(valid_mask):
                weak_floor = frame_floor - 0.10
                very_weak = vals < weak_floor
                consec_weak = np.any(very_weak[:, :-1] & very_weak[:, 1:], axis=1)
                valid_mask = valid_mask & (~consec_weak)

            means = vals.mean(axis=1)
            if np.any(valid_mask):
                valid_means = np.where(valid_mask, means, -1.0)
                k_best = int(np.argmax(valid_means))
                sc_best = float(valid_means[k_best])
                if sc_best > best_score:
                    best_score = sc_best

                if sc_best >= score_threshold:
                    r_best_idx = r_mat[k_best]
                    v_best = vals[k_best]
                    pairs = [(int(q0 + k), int(r_best_idx[k]), float(v_best[k])) for k in range(w_frames)]
                    raw_segments.append(
                        build_segment_from_pairs(
                            reference_video_id=reference_video_id,
                            evidence_pairs=pairs,
                            q_times=q_times,
                            q_duration=q_duration,
                            q_fps=q_fps,
                            r_times=r_times,
                            r_duration=r_duration,
                            r_fps=r_fps,
                            playback_speed=float(speed),
                            method=method_label,
                            model_version=model_version,
                            orientation=orientation,
                            branch=branch,
                            similarity_matrix=similarity,
                        )
                    )

    if not raw_segments:
        return [], best_score, 0.0

    t_loc0 = time.perf_counter()
    merged = merge_consistent_segments_v2(
        raw_segments,
        q_times=q_times,
        q_duration=q_duration,
        q_fps=q_fps,
        r_times=r_times,
        r_duration=r_duration,
        r_fps=r_fps,
        similarity_matrix=similarity,
    )
    final_segments = temporal_nms_v2(merged)
    loc_ms = (time.perf_counter() - t_loc0) * 1000.0
    return final_segments, best_score, loc_ms


def _normalize_embeddings(arr: np.ndarray) -> np.ndarray:
    emb = np.asarray(arr, dtype=np.float32)
    if emb.ndim != 2 or emb.shape[0] == 0:
        return np.zeros((0, 384), dtype=np.float32)
    norms = np.linalg.norm(emb, axis=1, keepdims=True)
    if float(np.max(np.abs(norms - 1.0))) <= 1e-4:
        return emb
    return (emb / np.maximum(norms, 1e-8)).astype(np.float32)


class FramePeakRetriever:
    """Local-aware Frame-Peak Top-K candidate retriever (NEVER uses global score as hard gate)."""

    def __init__(self, gallery_items: list[dict[str, Any]]) -> None:
        self.items_by_id: dict[str, dict[str, Any]] = {}
        self.sha_to_ids: dict[str, list[str]] = {}
        emb_chunks: list[np.ndarray] = []
        source_slices: list[tuple[str, int, int]] = []
        cursor = 0

        for item in sorted(gallery_items, key=lambda g: str(g["source_video_id"])):
            sid = str(item["source_video_id"])
            feat = item["features"]
            emb = _normalize_embeddings(feat["embeddings"])
            self.items_by_id[sid] = item
            sha = str(item.get("source_sha256") or feat.get("sha256") or "")
            if sha:
                self.sha_to_ids.setdefault(sha, []).append(sid)
            n = emb.shape[0]
            if n > 0:
                emb_chunks.append(emb)
                source_slices.append((sid, cursor, cursor + n))
                cursor += n

        self.all_embeddings = (
            np.concatenate(emb_chunks, axis=0).astype(np.float32)
            if emb_chunks
            else np.zeros((0, 384), dtype=np.float32)
        )
        self.source_slices = source_slices

    def retrieve(
        self,
        *,
        query_video_id: str,
        query_feat: dict[str, Any],
        top_k: int = V2_TOP_K_RETRIEVAL,
    ) -> tuple[list[dict[str, Any]], dict[str, float], float]:
        t0 = time.perf_counter()
        q_emb = _normalize_embeddings(query_feat["embeddings"])
        q_sha = str(query_feat.get("sha256") or "")
        scores: dict[str, float] = {}

        if q_emb.shape[0] > 0 and self.all_embeddings.shape[0] > 0:
            sim_all = np.matmul(q_emb, self.all_embeddings.T)
            q_len = sim_all.shape[0]
            for sid, s0, s1 in self.source_slices:
                if sid == query_video_id:
                    continue
                block = sim_all[:, s0:s1]
                row_max = block.max(axis=1)
                if q_len >= 2:
                    top2 = np.partition(row_max, -2)[-2:]
                    sc = float(top2.mean())
                else:
                    sc = float(row_max.max())
                scores[sid] = sc

        for eid in self.sha_to_ids.get(q_sha, []):
            if eid != query_video_id:
                scores[eid] = 2.0

        ranked = sorted(scores.keys(), key=lambda s: (-scores[s], s))
        selected_ids = ranked[: min(int(top_k), len(ranked))]
        selected_items = [self.items_by_id[sid] for sid in selected_ids]
        ms = (time.perf_counter() - t0) * 1000.0
        return selected_items, scores, ms


def match_pair_v2(
    *,
    query_video_id: str,
    query_feat: dict[str, Any],
    ref_video_id: str,
    ref_feat: dict[str, Any],
    local_model_version: str = V2_ALGORITHM_VERSION,
) -> dict[str, Any]:
    """Run Frozen V2 Hybrid Local-Global matching on a single (query, ref) pair."""
    q_sha = str(query_feat.get("sha256") or "")
    r_sha = str(ref_feat.get("sha256") or "")
    q_dur = float(query_feat["duration"])
    r_dur = float(ref_feat["duration"])
    q_fps = float(query_feat.get("sample_fps", 1.0))
    r_fps = float(ref_feat.get("sample_fps", 1.0))
    q_times = np.asarray(query_feat["times"], dtype=np.float64)
    r_times = np.asarray(ref_feat["times"], dtype=np.float64)

    # Tier 0: Exact SHA-256 (unchanged from V1)
    exact_hit = bool(q_sha and r_sha and q_sha == r_sha)
    exact_score = 1.0 if exact_hit else 0.0

    q_emb = _normalize_embeddings(query_feat["embeddings"])
    r_emb = _normalize_embeddings(ref_feat["embeddings"])
    sim_d = (
        np.matmul(q_emb, r_emb.T).astype(np.float32)
        if q_emb.shape[0] > 0 and r_emb.shape[0] > 0
        else np.zeros((len(q_times), len(r_times)), dtype=np.float32)
    )

    q_h_norm = _hashes_to_bytes(query_feat.get("hashes") or [])
    q_h_mir = _hashes_to_bytes(query_feat.get("mirrored_hashes") or [])
    r_h_norm = _hashes_to_bytes(ref_feat.get("hashes") or [])
    sim_pn = _phash_similarity_matrix(q_h_norm, r_h_norm)
    sim_pm = _phash_similarity_matrix(q_h_mir, r_h_norm)

    # Tier 1: Global V1 alignment (pHash normal/mirrored + DINOv2 independently)
    v1_phash_best: dict[str, Any] = {"score": -1.0, "orientation": "normal", "pairs": []}
    for orient, sim_p in (("normal", sim_pn), ("mirrored", sim_pm)):
        cand = _v1_align_temporal_with_pairs(sim_p, q_times, q_dur, q_fps, r_times, r_dur, r_fps)
        if cand["score"] > v1_phash_best["score"]:
            v1_phash_best = dict(cand, orientation=orient)

    v1_dino_best = _v1_align_temporal_with_pairs(sim_d, q_times, q_dur, q_fps, r_times, r_dur, r_fps)

    v1_p_score = float(max(0.0, v1_phash_best.get("score", 0.0)))
    v1_d_score = float(max(0.0, v1_dino_best.get("score", 0.0)))
    v1_p_hit = v1_p_score >= THRESHOLDS["phash"]
    v1_d_hit = v1_d_score >= THRESHOLDS["dinov2"]

    global_segments: list[V2DetectedSegment] = []
    if exact_hit:
        q_s, q_e = clamp_interval(0.0, q_dur, q_dur)
        r_s, r_e = clamp_interval(0.0, r_dur, r_dur)
        global_segments.append(
            V2DetectedSegment(
                reference_video_id=ref_video_id,
                query_start=q_s,
                query_end=q_e,
                reference_start=r_s,
                reference_end=r_e,
                similarity_score=1.0,
                method="exact_sha256",
                model_version=PIPELINE_VERSION,
                matched_frames=len(q_times),
                playback_speed=1.0,
                query_coverage=1.0,
                reference_coverage=1.0,
                orientation="normal",
                branch="exact",
                background_contrast=1.0,
            )
        )

    v1_dino_seg: V2DetectedSegment | None = None
    if v1_d_hit and v1_dino_best.get("pairs"):
        v1_dino_seg = build_segment_from_pairs(
            reference_video_id=ref_video_id,
            evidence_pairs=v1_dino_best["pairs"],
            q_times=q_times,
            q_duration=q_dur,
            q_fps=q_fps,
            r_times=r_times,
            r_duration=r_dur,
            r_fps=r_fps,
            playback_speed=float(v1_dino_best["speed"]),
            method="global_dinov2_v1",
            model_version=PIPELINE_VERSION,
            orientation="normal",
            branch="dinov2",
            similarity_matrix=sim_d,
            override_score=v1_d_score,
        )

    v1_phash_seg: V2DetectedSegment | None = None
    if v1_p_hit and v1_phash_best.get("pairs"):
        sim_p_used = sim_pn if v1_phash_best["orientation"] == "normal" else sim_pm
        v1_phash_seg = build_segment_from_pairs(
            reference_video_id=ref_video_id,
            evidence_pairs=v1_phash_best["pairs"],
            q_times=q_times,
            q_duration=q_dur,
            q_fps=q_fps,
            r_times=r_times,
            r_duration=r_dur,
            r_fps=r_fps,
            playback_speed=float(v1_phash_best["speed"]),
            method="global_phash_v1",
            model_version=PIPELINE_VERSION,
            orientation=str(v1_phash_best["orientation"]),
            branch="phash",
            similarity_matrix=sim_p_used,
            override_score=v1_p_score,
        )

    # Tier 2: Frozen Sliding Window 2s on DINOv2 (independent of pHash)
    local_dino_segs, local_dino_score, loc_ms = sliding_window_match_v2(
        sim_d,
        reference_video_id=ref_video_id,
        q_times=q_times,
        q_duration=q_dur,
        q_fps=q_fps,
        r_times=r_times,
        r_duration=r_dur,
        r_fps=r_fps,
        branch="dinov2",
        orientation="normal",
        model_version=local_model_version,
    )
    local_d_hit = len(local_dino_segs) > 0

    # Tier 3: Frozen DINOv2 Sanity Floor (0.35) on pHash-only matches
    effective_v1_p_hit = v1_p_hit
    effective_v1_d_hit = v1_d_hit
    effective_local_d_hit = local_d_hit
    phash_only_filtered = False

    if not exact_hit and not effective_v1_d_hit and not effective_local_d_hit and effective_v1_p_hit:
        aligned_dino_support = max(v1_d_score, local_dino_score)
        if v1_phash_seg is not None and v1_phash_seg.evidence_frame_pairs:
            d_vals = [float(sim_d[qi, ri]) for qi, ri, _ in v1_phash_seg.evidence_frame_pairs]
            aligned_dino_support = max(aligned_dino_support, float(np.mean(d_vals)))
        if aligned_dino_support < V2_PHASH_SANITY_FLOOR:
            effective_v1_p_hit = False
            phash_only_filtered = True

    matched_by: list[str] = []
    if exact_hit:
        matched_by.append("exact")
    if effective_v1_d_hit:
        matched_by.append("global_dinov2")
    if effective_local_d_hit:
        matched_by.append("local_dinov2_sliding_window")
    if effective_v1_p_hit:
        matched_by.append("global_phash")

    predicted_positive = bool(matched_by)

    # Tier 4: Assemble localized segments (prefer local segments over whole-query V1 box)
    t_nms0 = time.perf_counter()
    final_segments: list[V2DetectedSegment] = []
    if exact_hit:
        final_segments.extend(global_segments)
    elif predicted_positive:
        if effective_local_d_hit:
            final_segments = temporal_nms_v2(local_dino_segs)
        elif effective_v1_d_hit and v1_dino_seg is not None:
            final_segments = [v1_dino_seg]
        elif effective_v1_p_hit and v1_phash_seg is not None:
            final_segments = [v1_phash_seg]
    loc_ms += (time.perf_counter() - t_nms0) * 1000.0

    if exact_hit:
        combined_score = 1.0
    elif final_segments:
        combined_score = max(s.similarity_score for s in final_segments)
    else:
        combined_score = max(v1_d_score, v1_p_score, local_dino_score)

    return {
        "query_video_id": query_video_id,
        "reference_video_id": ref_video_id,
        "predicted_positive": predicted_positive,
        "matched_by": matched_by,
        "exact_hit": exact_hit,
        "exact_score": exact_score,
        "v1_phash_score": v1_p_score,
        "v1_dinov2_score": v1_d_score,
        "local_dinov2_score": local_dino_score,
        "combined_score": combined_score,
        "phash_only_filtered_by_floor": phash_only_filtered,
        "segments": final_segments,
        "localization_ms": loc_ms,
    }


def match_against_gallery_v2(
    *,
    query_video_id: str,
    query_feat: dict[str, Any],
    gallery_items: list[dict[str, Any]],
    retriever: FramePeakRetriever | None = None,
    top_k_retrieval: int = V2_TOP_K_RETRIEVAL,
    max_candidates: int = V2_MAX_CANDIDATES_PER_EVIDENCE,
    max_segments_per_candidate: int = V2_MAX_SEGMENTS_PER_CANDIDATE,
    local_model_version: str = V2_ALGORITHM_VERSION,
) -> dict[str, Any]:
    """Run full 7-stage Frozen V2 retrieval + hybrid local-global matching pipeline."""
    t_total0 = time.perf_counter()
    index = retriever if retriever is not None else FramePeakRetriever(gallery_items)
    selected_refs, retrieval_scores, retrieval_ms = index.retrieve(
        query_video_id=query_video_id,
        query_feat=query_feat,
        top_k=top_k_retrieval,
    )

    t_match0 = time.perf_counter()
    total_loc_ms = 0.0
    hits: list[dict[str, Any]] = []
    filtered_phash_count = 0

    for ref in selected_refs:
        ref_vid = str(ref["source_video_id"])
        if ref_vid == query_video_id:
            continue
        pair = match_pair_v2(
            query_video_id=query_video_id,
            query_feat=query_feat,
            ref_video_id=ref_vid,
            ref_feat=ref["features"],
            local_model_version=local_model_version,
        )
        total_loc_ms += float(pair["localization_ms"])
        if pair["phash_only_filtered_by_floor"]:
            filtered_phash_count += 1
        if not pair["predicted_positive"]:
            continue

        pair["sourceAssetVersion"] = int(ref.get("source_asset_version", 1))
        pair["sourceSha256"] = str(ref.get("source_sha256") or ref["features"].get("sha256") or "")
        pair["referenceFeatureVersion"] = str(ref.get("reference_feature_version") or "")
        pair["sourceKind"] = str(ref.get("source_kind", "gallery_v1"))
        pair["referenceIndexVersion"] = str(ref.get("index_version", ""))
        pair["retrievalPeakScore"] = round(float(retrieval_scores.get(ref_vid, 0.0)), 6)
        hits.append(pair)

    matching_ms = (time.perf_counter() - t_match0) * 1000.0

    # Deterministic priority: Exact > Local/Global DINOv2 > Global pHash
    def _sort_key(r: dict[str, Any]):
        tier = 0 if r["exact_hit"] else (1 if ("local_dinov2_sliding_window" in r["matched_by"] or "global_dinov2" in r["matched_by"]) else 2)
        return (
            tier,
            -float(r["combined_score"]),
            -float(r["local_dinov2_score"]),
            -float(r["v1_dinov2_score"]),
            -float(r["v1_phash_score"]),
            r["reference_video_id"],
        )

    hits.sort(key=_sort_key)
    hits = hits[:max_candidates]

    candidates_out: list[dict[str, Any]] = []
    total_segments = 0
    for h in hits:
        segs = h["segments"][:max_segments_per_candidate]
        total_segments += len(segs)
        candidates_out.append({
            "reference_video_id": h["reference_video_id"],
            "sourceVideoId": h["reference_video_id"],
            "sourceAssetVersion": h["sourceAssetVersion"],
            "sourceSha256": h["sourceSha256"],
            "referenceFeatureVersion": h["referenceFeatureVersion"],
            "sourceKind": h["sourceKind"],
            "referenceIndexVersion": h["referenceIndexVersion"],
            "matchedBy": h["matched_by"],
            "exactByteMatch": bool(h["exact_hit"]),
            "retrievalPeakScore": h["retrievalPeakScore"],
            "scores": {
                "exact": round(float(h["exact_score"]), 6),
                "phash": round(float(h["v1_phash_score"]), 6),
                "dinov2Global": round(float(h["v1_dinov2_score"]), 6),
                "dinov2Local": round(float(h["local_dinov2_score"]), 6),
                "combined": round(float(h["combined_score"]), 6),
            },
            "segments": [s.to_dict() for s in segs],
            "segmentCount": len(segs),
            "reviewSignal": "candidate_only",
            "policyVersion": POLICY_VERSION,
        })

    total_v2_ms = (time.perf_counter() - t_total0) * 1000.0
    return {
        "algorithmVersion": V2_ALGORITHM_VERSION,
        "configHash": V2_CONFIG_HASH,
        "retrievalMethod": "frame_peak_top2_local_aware_plus_exact_sha256",
        "retrievalTopK": int(top_k_retrieval),
        "eligibleSourceCount": len(gallery_items),
        "retrievedCandidateCount": len(selected_refs),
        "filteredPhashOnlyCount": filtered_phash_count,
        "candidates": candidates_out,
        "candidateCount": len(candidates_out),
        "segmentCount": total_segments,
        "conclusion": "similarity_candidates_found" if candidates_out else "no_match_above_threshold",
        "reviewSignal": "candidate_only",
        "limitations": list(V2_REQUIRED_LIMITATIONS),
        "timingsMs": {
            "retrieval": round(retrieval_ms, 3),
            "matching": round(max(0.0, matching_ms - total_loc_ms), 3),
            "localization": round(total_loc_ms, 3),
            "totalV2": round(total_v2_ms, 3),
        },
    }
