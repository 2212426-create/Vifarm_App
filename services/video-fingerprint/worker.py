"""Real CPU Copyright Worker executing locked VF-AI-001/002 extraction & gallery matching."""
from __future__ import annotations

import json
import logging
import os
import threading
import time
from pathlib import Path
from typing import Any, Callable

from config import (
    DEFAULT_HEARTBEAT_INTERVAL_SECONDS,
    DEFAULT_LEASE_SECONDS,
    DEFAULT_MODEL_DIR,
    DEFAULT_UPLOAD_MAX_BYTES,
    DINOV2_REVISION,
    DINOV2_WEIGHTS_SHA256,
    PIPELINE_VERSION,
    POLICY_VERSION,
    REQUIRED_LIMITATIONS,
)
from pipeline import (
    LockedDinov2Loader,
    PipelineError,
    extract_features,
    match_against_gallery,
)
from store import CoordinatorStore, utc_iso

logger = logging.getLogger("vf.copyright.worker")


class CrashBeforeCommitError(RuntimeError):
    """Test-only fault simulation exception raised cleanly before atomic commit."""


class CopyrightWorker:
    """Claims queued jobs from CoordinatorStore, runs real extraction + matching, commits atomically."""

    def __init__(
        self,
        store: CoordinatorStore,
        *,
        worker_id: str | None = None,
        model_dir: Path | str = DEFAULT_MODEL_DIR,
        lease_seconds: float = DEFAULT_LEASE_SECONDS,
        heartbeat_interval: float = DEFAULT_HEARTBEAT_INTERVAL_SECONDS,
        max_bytes: int = DEFAULT_UPLOAD_MAX_BYTES,
    ):
        self.store = store
        self.worker_id = worker_id or f"worker-{os.getpid()}"
        self.model_loader = LockedDinov2Loader(model_dir=model_dir)
        self.lease_seconds = float(lease_seconds)
        self.heartbeat_interval = float(heartbeat_interval)
        self.max_bytes = int(max_bytes)
        self._gallery_cache: dict[str, tuple[tuple[int, str], list[dict[str, Any]]]] = {}

    def preload_model(self) -> None:
        self.model_loader.get_model()

    def _dynamic_stamp(self) -> tuple[int, str]:
        conn = self.store._connect()
        try:
            row = conn.execute(
                "SELECT COUNT(*) AS c, COALESCE(MAX(updated_at), '') AS m FROM dynamic_protected_sources WHERE status='active'"
            ).fetchone()
            return (int(row["c"]), str(row["m"])) if row else (0, "")
        finally:
            conn.close()

    def get_gallery_items(self, index_version: str, force_refresh: bool = False) -> list[dict[str, Any]]:
        stamp = self._dynamic_stamp()
        cached = self._gallery_cache.get(index_version)
        if force_refresh or cached is None or cached[0] != stamp:
            self._gallery_cache[index_version] = (stamp, self.store.load_active_gallery(index_version, include_dynamic=True))
        return self._gallery_cache[index_version][1]

    def process_one(
        self,
        *,
        target_job_id: str | None = None,
        now_epoch: float | None = None,
        before_commit_hook: Callable[[dict[str, Any]], None] | None = None,
        after_commit_before_ack_hook: Callable[[dict[str, Any]], None] | None = None,
    ) -> dict[str, Any] | None:
        job = self.store.claim_next_job(
            self.worker_id,
            now_epoch=now_epoch,
            lease_seconds=self.lease_seconds,
            target_job_id=target_job_id,
        )
        if not job:
            return None

        job_id = job["job_id"]
        claim_token = job["claim_token"]
        lease_epoch = int(job["lease_epoch"])
        t_start = time.perf_counter()

        # Background heartbeat thread while running CPU inference
        stop_hb = threading.Event()
        lease_lost_flag = threading.Event()

        def _hb_loop() -> None:
            while not stop_hb.wait(self.heartbeat_interval):
                res = self.store.heartbeat(
                    job_id=job_id,
                    claim_token=claim_token,
                    lease_epoch=lease_epoch,
                    lease_seconds=self.lease_seconds,
                )
                if not res.get("ok"):
                    lease_lost_flag.set()
                    break

        hb_thread = threading.Thread(target=_hb_loop, daemon=True)
        hb_thread.start()

        try:
            if job["pipeline_version"] != PIPELINE_VERSION:
                raise PipelineError(
                    "FEATURE_VERSION_MISMATCH",
                    False,
                    "validate_job",
                    f"Unsupported pipelineVersion {job['pipeline_version']}",
                )

            video_path = self.store.resolve_allowed_storage_path(job["storage_object"])
            extracted = extract_features(
                video_path,
                self.model_loader,
                expected_sha256=job.get("expected_sha256"),
                max_duration_seconds=float(job.get("max_duration_seconds", 90.0)),
                max_bytes=self.max_bytes,
            )

            if lease_lost_flag.is_set():
                return {"jobId": job_id, "status": "LEASE_LOST", "aborted": True}

            artifacts = self.store.blobs.save_features(extracted["sha256"], extracted)
            self.store.record_staged_blobs(job_id, artifacts)

            query_feat = {
                "sha256": extracted["sha256"],
                "duration": extracted["media"]["durationSeconds"],
                "sample_fps": extracted["media"]["sampleFps"],
                "times": extracted["times"],
                "hashes": extracted["phash"]["hashes"],
                "mirrored_hashes": extracted["phash"]["mirrored_hashes"],
                "embeddings": extracted["dinov2"]["embeddings"],
            }

            idx_version = job["reference_index_version"]
            gallery_items = self.get_gallery_items(idx_version, force_refresh=False)
            match_out = match_against_gallery(
                query_video_id=job["video_id"],
                query_feat=query_feat,
                gallery_items=gallery_items,
            )

            total_ms = (time.perf_counter() - t_start) * 1000.0
            candidates = match_out["candidates"]
            conclusion = "similarity_candidates_found" if candidates else "no_match_above_threshold"

            snap_row = self.store._connect().execute(
                "SELECT manifest_sha256 FROM gallery_snapshots WHERE index_version=?",
                (idx_version,),
            ).fetchone()

            result_payload = {
                "resultId": job_id,
                "jobId": job_id,
                "videoId": job["video_id"],
                "assetVersion": int(job["asset_version"]),
                "analysisGeneration": int(job["analysis_generation"]),
                "pipelineVersion": job["pipeline_version"],
                "analysisStatus": "completed",
                "sha256": extracted["sha256"],
                "media": extracted["media"],
                "featureArtifacts": artifacts,
                "referenceSnapshot": {
                    "indexVersion": idx_version,
                    "manifestSha256": snap_row["manifest_sha256"] if snap_row else "",
                    "eligibleSourceCount": len(gallery_items),
                    "scannedSourceCount": match_out["scanned_source_count"],
                    "excludedQueryVideoId": match_out["excluded_query_video_id"],
                    "policyVersion": POLICY_VERSION,
                },
                "candidates": candidates,
                "conclusion": conclusion,
                "limitations": list(REQUIRED_LIMITATIONS),
                "timingsMs": {
                    "download": 0.0,
                    "hash": extracted["timings_ms"]["hash"],
                    "decodeAndFeatures": extracted["timings_ms"]["decodeAndFeatures"],
                    "query": match_out["query_ms"],
                    "total": round(total_ms, 3),
                    "modelLoad": extracted["timings_ms"]["modelLoad"],
                },
                "error": None,
                "createdAt": utc_iso(),
            }

            if before_commit_hook is not None:
                before_commit_hook({"job": job, "result_payload": result_payload, "artifacts": artifacts})

            if lease_lost_flag.is_set():
                return {"jobId": job_id, "status": "LEASE_LOST", "aborted": True}

            commit_res = self.store.commit_success(
                job_id=job_id,
                claim_token=claim_token,
                lease_epoch=lease_epoch,
                result_payload=result_payload,
                now_epoch=now_epoch,
            )

            # Refresh gallery cache once automatically if INDEX_STALE occurred
            if not commit_res.get("ok") and commit_res.get("code") == "INDEX_STALE":
                self._gallery_cache.pop(idx_version, None)

            if commit_res.get("ok") and after_commit_before_ack_hook is not None:
                after_commit_before_ack_hook({"job": job, "commit_res": commit_res, "result_payload": result_payload})

            return {
                "jobId": job_id,
                "videoId": job["video_id"],
                "commit": commit_res,
                "conclusion": conclusion,
                "candidateCount": len(candidates),
                "timingsMs": result_payload["timingsMs"],
                "result": result_payload,
            }

        except PipelineError as pe:
            fail_res = self.store.commit_failure(
                job_id=job_id,
                claim_token=claim_token,
                lease_epoch=lease_epoch,
                error_obj=pe.to_dict(),
                now_epoch=now_epoch,
            )
            return {"jobId": job_id, "videoId": job["video_id"], "failed": True, "error": pe.to_dict(), "commitFailure": fail_res}

        except PermissionError as pe:
            err_obj = {"code": "STORAGE_PATH_FORBIDDEN", "retryable": False, "phase": "storage", "safeMessage": str(pe)}
            fail_res = self.store.commit_failure(
                job_id=job_id,
                claim_token=claim_token,
                lease_epoch=lease_epoch,
                error_obj=err_obj,
                now_epoch=now_epoch,
            )
            return {"jobId": job_id, "videoId": job["video_id"], "failed": True, "error": err_obj, "commitFailure": fail_res}

        finally:
            stop_hb.set()
            hb_thread.join(timeout=2.0)

    def _write_worker_status(self, status: str) -> None:
        status_path = self.store.runtime_dir / "worker_status.json"
        payload = {
            "workerId": self.worker_id,
            "pid": os.getpid(),
            "status": status,
            "modelVerified": bool(self.model_loader.get_model() is not None),
            "dinov2Revision": DINOV2_REVISION,
            "dinov2WeightsSha256": DINOV2_WEIGHTS_SHA256,
            "pipelineVersion": PIPELINE_VERSION,
            "updatedAtEpoch": round(time.time(), 3),
            "updatedAtIso": utc_iso(),
        }
        tmp = status_path.with_suffix(".tmp")
        tmp.write_text(json.dumps(payload, ensure_ascii=False, indent=2), encoding="utf-8")
        tmp.replace(status_path)

    def run_daemon(self, poll_interval: float = 1.0, max_jobs: int | None = None) -> int:
        self.preload_model()
        self._write_worker_status("ready")
        print(f"WORKER_READY worker_id={self.worker_id} pid={os.getpid()}", flush=True)
        processed = 0
        while True:
            self.store.reconcile_missing_jobs()
            out = self.process_one()
            if out is None:
                self._write_worker_status("ready")
                time.sleep(poll_interval)
                continue
            processed += 1
            self._write_worker_status("ready")
            if max_jobs is not None and processed >= max_jobs:
                break
        return processed
