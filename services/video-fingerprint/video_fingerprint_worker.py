"""ViFarm Video Fingerprint & Copyright Moderation Worker CLI (VF-AI-003-R1)."""
from __future__ import annotations

import argparse
import json
from pathlib import Path
from typing import Any

import cv2
import numpy as np

from config import (
    DEFAULT_DATASET_DIR,
    DEFAULT_FIREBASE_PROJECT_ID,
    DEFAULT_FIREBASE_STORAGE_BUCKET,
    DEFAULT_MODEL_DIR,
    DEFAULT_RUNTIME_DIR,
)
from firebase_adapter import FirebaseCopyrightAdapter
from firebase_worker import FirebaseCopyrightWorker
from gallery_indexer import build_gallery_index
from pipeline import LockedDinov2Loader, extract_features, sha256_file
from server import run_server
from store import CoordinatorStore
from v2_config import DEFAULT_PROCESSING_MODE, VALID_PROCESSING_MODES
from worker import CopyrightWorker


def get_video_duration(video_path: str | Path) -> float:
    """Get video duration in seconds via OpenCV (fail-closed -> 0.0 on unreadable file)."""
    cap = cv2.VideoCapture(str(video_path))
    if not cap.isOpened():
        return 0.0
    try:
        fps = float(cap.get(cv2.CAP_PROP_FPS) or 0.0)
        frame_count = int(cap.get(cv2.CAP_PROP_FRAME_COUNT) or 0)
        return (frame_count / fps) if fps > 0 and frame_count > 0 else 0.0
    finally:
        cap.release()


def extract_keyframes(video_path: str | Path, num_frames: int = 5) -> list[np.ndarray]:
    """Legacy compatible helper returning real decoded frames without blank fallback."""
    cap = cv2.VideoCapture(str(video_path))
    if not cap.isOpened():
        raise ValueError(f"Cannot open video {video_path}")
    try:
        frame_count = int(cap.get(cv2.CAP_PROP_FRAME_COUNT) or 0)
        if frame_count <= 0:
            raise ValueError(f"Video has no decodable frames: {video_path}")
        percentages = np.linspace(0.1, 0.9, num=max(1, num_frames))
        frames: list[np.ndarray] = []
        for p in percentages:
            idx = min(int(frame_count * float(p)), frame_count - 1)
            cap.set(cv2.CAP_PROP_POS_FRAMES, idx)
            ok, frame = cap.read()
            if not ok or frame is None:
                raise ValueError(f"Frame decode failed at index {idx}: {video_path}")
            frames.append(frame)
        return frames
    finally:
        cap.release()


def compute_phash(image: np.ndarray, hash_size: int = 8) -> str:
    """Compute locked phash-dct63-v2 (63 meaningful AC DCT bits packed into hex)."""
    gray = cv2.cvtColor(image, cv2.COLOR_BGR2GRAY)
    small = cv2.resize(gray, (32, 32), interpolation=cv2.INTER_AREA).astype(np.float32)
    coeff = cv2.dct(small)[:hash_size, :hash_size].reshape(-1)[1:]
    return np.packbits(coeff > np.median(coeff)).tobytes().hex()


def generate_video_dna(video_path: str | Path) -> dict[str, Any] | None:
    """Extract real locked SHA-256 + pHash + DINOv2 metadata (no mock audio hash)."""
    loader = LockedDinov2Loader()
    extracted = extract_features(video_path, loader)
    return {
        "pipeline_version": extracted["pipeline_version"],
        "sha256": extracted["sha256"],
        "duration_seconds": round(extracted["media"]["durationSeconds"], 4),
        "sample_fps": extracted["media"]["sampleFps"],
        "sampled_frame_count": extracted["media"]["sampledFrameCount"],
        "keyframes_phash": extracted["phash"]["hashes"],
        "mirrored_phash": extracted["phash"]["mirrored_hashes"],
        "dinov2_revision": extracted["dinov2"]["revision"],
        "dinov2_weights_sha256": extracted["dinov2"]["weights_sha256"],
        "dinov2_shape": list(extracted["dinov2"]["embeddings"].shape),
        "audio_fingerprint_supported": False,
    }


def _parse_allowlist(raw_csv: str | None, file_path: str | None) -> set[str] | None:
    """Parse exact videoId allowlist for WP2 fail-closed Production Isolation Gate."""
    if not raw_csv and not file_path:
        return None
    ids: set[str] = set()
    if raw_csv:
        for tok in raw_csv.split(","):
            s = tok.strip()
            if s:
                ids.add(s)
    if file_path:
        p = Path(file_path)
        txt = p.read_text(encoding="utf-8").strip()
        if txt.startswith("["):
            for item in json.loads(txt):
                s = str(item).strip()
                if s:
                    ids.add(s)
        else:
            for line in txt.splitlines():
                s = line.strip()
                if s and not s.startswith("#"):
                    ids.add(s)
    if not ids:
        raise ValueError("Isolation allowlist flag was provided but resolved to 0 video IDs (fail-closed).")
    return ids


def main() -> None:
    parser = argparse.ArgumentParser(description="ViFarm Copyright Worker & Coordinator Service")
    parser.add_argument("--runtime-dir", default=str(DEFAULT_RUNTIME_DIR))
    sub = parser.add_subparsers(dest="cmd", required=True)

    p_idx = sub.add_parser("index-gallery", help="Import Dataset v1.0 Gallery ZIP and build idempotent index")
    p_idx.add_argument("--dataset-dir", default=str(DEFAULT_DATASET_DIR))
    p_idx.add_argument("--model-dir", default=str(DEFAULT_MODEL_DIR))

    p_srv = sub.add_parser("serve", help="Run HTTP Coordinator & Admin API")
    p_srv.add_argument("--host", default="127.0.0.1")
    p_srv.add_argument("--port", type=int, default=8010)

    p_wrk = sub.add_parser("worker", help="Run real CPU copyright worker")
    p_wrk.add_argument("--once", action="store_true", help="Process available jobs once and exit")
    p_wrk.add_argument("--model-dir", default=str(DEFAULT_MODEL_DIR))
    p_wrk.add_argument("--worker-id", default=None)

    p_dna = sub.add_parser("inspect-video", help="Inspect locked features for a single MP4 file")
    p_dna.add_argument("video")

    sub.add_parser("reset-demo", help="Reset demo tables/storage while preserving 100 Gallery sources and test users")

    p_fb_doc = sub.add_parser("firebase-doctor", help="Verify Firebase project, ADC/credentials, weights & gallery readiness")
    p_fb_doc.add_argument("--project-id", default=DEFAULT_FIREBASE_PROJECT_ID)
    p_fb_doc.add_argument("--storage-bucket", default=DEFAULT_FIREBASE_STORAGE_BUCKET)
    p_fb_doc.add_argument("--credentials", default=None)
    p_fb_doc.add_argument("--model-dir", default=str(DEFAULT_MODEL_DIR))
    p_fb_doc.add_argument("--mode", default=DEFAULT_PROCESSING_MODE, choices=list(VALID_PROCESSING_MODES))
    p_fb_doc.add_argument("--allowed-video-ids", default=None, help="Comma-separated exact videoId allowlist for isolated checks")
    p_fb_doc.add_argument("--allowlist-file", default=None, help="Path to JSON array or newline-delimited file of allowed videoIds")

    p_fb_wrk = sub.add_parser("firebase-worker", help="Run real CPU copyright worker connected to Firebase")
    p_fb_wrk.add_argument("--once", action="store_true", help="Reconcile and process available Firebase jobs once and exit")
    p_fb_wrk.add_argument("--project-id", default=DEFAULT_FIREBASE_PROJECT_ID)
    p_fb_wrk.add_argument("--storage-bucket", default=DEFAULT_FIREBASE_STORAGE_BUCKET)
    p_fb_wrk.add_argument("--credentials", default=None)
    p_fb_wrk.add_argument("--model-dir", default=str(DEFAULT_MODEL_DIR))
    p_fb_wrk.add_argument("--worker-id", default=None)
    p_fb_wrk.add_argument("--poll-interval", type=float, default=2.0)
    p_fb_wrk.add_argument("--request-id", default=None,
                         help="Accept exactly one real analysis_request and process its versioned job once.")
    p_fb_wrk.add_argument(
        "--target-job-id",
        default=None,
        help="Process exactly this existing Firestore job once; never reconcile or scan other jobs.",
    )
    p_fb_wrk.add_argument("--mode", default=DEFAULT_PROCESSING_MODE, choices=list(VALID_PROCESSING_MODES))
    p_fb_wrk.add_argument("--allowed-video-ids", default=None, help="Comma-separated exact videoId allowlist (WP2 Production Isolation Gate)")
    p_fb_wrk.add_argument("--allowlist-file", default=None, help="Path to JSON array or newline-delimited file of allowed videoIds")

    args = parser.parse_args()
    if args.cmd == "firebase-worker" and (args.target_job_id or args.request_id):
        if not args.once or (args.target_job_id and args.request_id):
            parser.error("Use --once with exactly one of --request-id or --target-job-id")
    if args.cmd == "index-gallery":
        rep = build_gallery_index(
            dataset_dir=Path(args.dataset_dir),
            runtime_dir=Path(args.runtime_dir),
            model_dir=Path(args.model_dir),
        )
        print(json.dumps(rep, ensure_ascii=False, indent=2))
    elif args.cmd == "serve":
        run_server(runtime_dir=args.runtime_dir, host=args.host, port=args.port)
    elif args.cmd == "worker":
        store = CoordinatorStore(args.runtime_dir)
        worker = CopyrightWorker(store, worker_id=args.worker_id, model_dir=args.model_dir)
        worker.preload_model()
        if args.once:
            count = 0
            while True:
                out = worker.process_one()
                if out is None:
                    break
                count += 1
                print(json.dumps({"jobId": out["jobId"], "videoId": out.get("videoId"), "status": out.get("conclusion", "failed")}, ensure_ascii=False))
            print(f"Processed {count} job(s).")
        else:
            worker.run_daemon()
    elif args.cmd == "inspect-video":
        print(json.dumps(generate_video_dna(args.video), ensure_ascii=False, indent=2))
    elif args.cmd == "reset-demo":
        store = CoordinatorStore(args.runtime_dir)
        print(json.dumps(store.reset_demo_state(), ensure_ascii=False, indent=2))
    elif args.cmd == "firebase-doctor":
        allowlist = _parse_allowlist(args.allowed_video_ids, args.allowlist_file)
        adapter = FirebaseCopyrightAdapter(
            project_id=args.project_id,
            storage_bucket=args.storage_bucket,
            credentials_path=args.credentials,
            runtime_dir=args.runtime_dir,
            reference_read_only=True,
            allowed_video_ids=allowlist,
        )
        adapter.read_only_doctor = True
        worker = FirebaseCopyrightWorker(adapter, model_dir=args.model_dir, processing_mode=args.mode)
        health = worker.preload_all()
        health["isolationAllowlistActive"] = allowlist is not None
        health["isolationAllowlistCount"] = len(allowlist) if allowlist is not None else None
        print(json.dumps(health, ensure_ascii=False, indent=2))
    elif args.cmd == "firebase-worker":
        allowlist = _parse_allowlist(args.allowed_video_ids, args.allowlist_file)
        adapter = FirebaseCopyrightAdapter(
            project_id=args.project_id,
            storage_bucket=args.storage_bucket,
            credentials_path=args.credentials,
            runtime_dir=args.runtime_dir,
            reference_read_only=bool(args.target_job_id or args.request_id),
            allowed_video_ids=allowlist,
        )
        worker = FirebaseCopyrightWorker(
            adapter,
            worker_id=args.worker_id,
            model_dir=args.model_dir,
            processing_mode=args.mode,
        )
        if args.once:
            health = worker.preload_all()
            worker.write_status("ready", health=health)
            target_job_id = args.target_job_id
            if args.request_id:
                target_job_id = adapter.enqueue_analysis_request(args.request_id)
            if not target_job_id:
                adapter.reconcile_missing_jobs()
            count = 0
            if target_job_id:
                out = worker.process_one(target_job_id=target_job_id)
                if out is not None:
                    count = 1
                    print(json.dumps({"jobId": out["jobId"], "videoId": out.get("videoId"), "status": out.get("conclusion", "failed")}, ensure_ascii=False))
                else:
                    state = adapter.db.collection("analysis_jobs").document(target_job_id).get().to_dict() or {}
                    print(json.dumps({"jobId": target_job_id, "processed": False,
                                      "jobStatus": state.get("status", "missing")}))
            else:
                while True:
                    out = worker.process_one()
                    if out is None:
                        break
                    count += 1
                    print(json.dumps({"jobId": out["jobId"], "videoId": out.get("videoId"), "status": out.get("conclusion", "failed")}, ensure_ascii=False))
            worker.write_status("stopped", health=health)
            print(f"Processed {count} Firebase job(s).")
        else:
            worker.run_daemon(poll_interval=args.poll_interval)


if __name__ == "__main__":
    main()
