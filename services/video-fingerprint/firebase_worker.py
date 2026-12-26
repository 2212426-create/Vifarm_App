"""Firebase Copyright Worker Daemon (VF-AI-006).

Polls Firestore for eligible analysis requests/videos, downloads media from
Firebase Storage or verified media URI, runs the locked SHA-256 + pHash + DINOv2
Hybrid Union pipeline, syncs dynamic protected sources, and writes results back
to Firestore atomically.
"""
from __future__ import annotations

import json
import logging
import os
import threading
import time
from pathlib import Path
from typing import Any, Callable

from config import (
    DEFAULT_FIREBASE_PROJECT_ID,
    DEFAULT_FIREBASE_STORAGE_BUCKET,
    DEFAULT_HEARTBEAT_INTERVAL_SECONDS,
    DEFAULT_LEASE_SECONDS,
    DEFAULT_MODEL_DIR,
    DEFAULT_RUNTIME_DIR,
    DEFAULT_UPLOAD_MAX_BYTES,
    DEFAULT_UPLOAD_MAX_DURATION_SECONDS,
    DINOV2_REVISION,
    DINOV2_WEIGHTS_SHA256,
    DYNAMIC_INDEX_VERSION,
    PIPELINE_VERSION,
)
from firebase_adapter import FirebaseCopyrightAdapter
from pipeline import (
    LockedDinov2Loader,
    PipelineError,
    extract_features,
    match_against_gallery,
)
from store import utc_iso
from v2_config import (
    DEFAULT_PROCESSING_MODE,
    V2_ALGORITHM_VERSION,
    V2_CONFIG_HASH,
    resolve_model_dir,
    resolve_processing_mode,
)
from v2_matcher import match_against_gallery_v2

logger = logging.getLogger("vf.copyright.firebase_worker")


class FirebaseCopyrightWorker:
    """Claims queued jobs from Firestore, runs locked V1 + optional V2 matching, commits atomically."""

    def __init__(
        self,
        adapter: FirebaseCopyrightAdapter,
        *,
        worker_id: str | None = None,
        model_dir: Path | str | None = None,
        lease_seconds: float = DEFAULT_LEASE_SECONDS,
        heartbeat_interval: float = DEFAULT_HEARTBEAT_INTERVAL_SECONDS,
        max_bytes: int = DEFAULT_UPLOAD_MAX_BYTES,
        max_duration_seconds: float = DEFAULT_UPLOAD_MAX_DURATION_SECONDS,
        processing_mode: str = DEFAULT_PROCESSING_MODE,
        v2_fault_injector: Callable[[], None] | None = None,
    ):
        self.adapter = adapter
        self.worker_id = worker_id or f"fb-worker-{os.getpid()}"
        self.model_loader = LockedDinov2Loader(model_dir=resolve_model_dir(model_dir))
        self.lease_seconds = float(lease_seconds)
        self.heartbeat_interval = float(heartbeat_interval)
        self.max_bytes = int(max_bytes)
        self.max_duration_seconds = float(max_duration_seconds)
        self.processing_mode = resolve_processing_mode(processing_mode, default="V1_ONLY")
        self._v2_fault_injector = v2_fault_injector
        self._last_error: str | None = None

    def preload_all(self) -> dict[str, Any]:
        self.model_loader.get_model()
        health = self.adapter.check_health()
        dynamic = self.adapter.sync_dynamic_protected_sources(self.model_loader)
        health["dynamicProtectedCount"] = len(dynamic)
        health["dynamicProtectedCoverage"] = dict(self.adapter._dynamic_coverage_summary)
        return health

    def process_one(
        self,
        *,
        target_job_id: str | None = None,
        before_commit_hook: Callable[[dict[str, Any]], None] | None = None,
    ) -> dict[str, Any] | None:
        job = self.adapter.claim_next_job(
            self.worker_id,
            lease_seconds=self.lease_seconds,
            target_job_id=target_job_id,
        )
        if not job:
            return None

        job_id = str(job["jobId"])
        claim_token = str(job["claimToken"])
        lease_epoch = int(job["leaseEpoch"])
        t_start = time.perf_counter()

        stop_hb = threading.Event()
        lease_lost_flag = threading.Event()

        def _hb_loop() -> None:
            while not stop_hb.wait(self.heartbeat_interval):
                try:
                    res = self.adapter.heartbeat(
                        job_id=job_id,
                        claim_token=claim_token,
                        lease_epoch=lease_epoch,
                        lease_seconds=self.lease_seconds,
                    )
                    if not res.get("ok"):
                        lease_lost_flag.set()
                        break
                except Exception as exc:
                    logger.warning("Heartbeat transient error for %s: %s", job_id, exc)

        hb_thread = threading.Thread(target=_hb_loop, daemon=True)
        hb_thread.start()

        downloaded_path: Path | None = None
        try:
            if job.get("pipelineVersion") != PIPELINE_VERSION:
                raise PipelineError(
                    "FEATURE_VERSION_MISMATCH",
                    False,
                    "validate_job",
                    f"Unsupported pipelineVersion {job.get('pipelineVersion')}",
                )

            t_dl_start = time.perf_counter()
            downloaded_path = self.adapter.download_video_asset(job)
            download_ms = (time.perf_counter() - t_dl_start) * 1000.0

            extracted = extract_features(
                downloaded_path,
                self.model_loader,
                expected_sha256=job.get("expectedSha256"),
                max_duration_seconds=float(
                    job.get("maxDurationSeconds") or self.max_duration_seconds
                ),
                max_bytes=self.max_bytes,
            )

            if lease_lost_flag.is_set():
                return {"jobId": job_id, "status": "LEASE_LOST", "aborted": True}

            gallery_items = self.adapter.get_all_reference_items(self.model_loader)
            query_feat = {
                "sha256": extracted["sha256"],
                "duration": extracted["media"]["durationSeconds"],
                "sample_fps": extracted["media"]["sampleFps"],
                "times": extracted["times"],
                "hashes": extracted["phash"]["hashes"],
                "mirrored_hashes": extracted["phash"]["mirrored_hashes"],
                "embeddings": extracted["dinov2"]["embeddings"],
            }
            match_out = match_against_gallery(
                query_video_id=str(job["videoId"]),
                query_feat=query_feat,
                gallery_items=gallery_items,
            )

            # WP3: Feature Flag & Fault-Isolated Copyright V2 Execution
            effective_mode, mode_source = self.adapter.get_effective_processing_mode(
                self.processing_mode
            )
            v2_out: dict[str, Any] | None = None
            v2_error: dict[str, Any] | None = None
            if effective_mode in ("V2_SHADOW", "V2_ASSISTED_REVIEW"):
                try:
                    if self._v2_fault_injector is not None:
                        self._v2_fault_injector()
                    retriever = self.adapter.get_v2_retriever(gallery_items)
                    v2_out = match_against_gallery_v2(
                        query_video_id=str(job["videoId"]),
                        query_feat=query_feat,
                        gallery_items=gallery_items,
                        retriever=retriever,
                    )
                except Exception as v2_exc:
                    # Fault isolation: V2 failure MUST NEVER block or corrupt V1!
                    logger.warning(
                        "Isolated Copyright V2 error for job %s (V1 continues unaffected): %s",
                        job_id,
                        v2_exc,
                    )
                    v2_error = {
                        "code": "V2_MATCHER_ERROR",
                        "retryable": False,
                        "phase": "v2_match",
                        "safeMessage": f"V2 matcher isolated error: {type(v2_exc).__name__}",
                    }
                    v2_out = None

            if before_commit_hook is not None:
                before_commit_hook({
                    "job": job,
                    "extracted": extracted,
                    "match_out": match_out,
                    "v2_out": v2_out,
                    "v2_error": v2_error,
                    "processing_mode": effective_mode,
                })

            if lease_lost_flag.is_set():
                return {"jobId": job_id, "status": "LEASE_LOST", "aborted": True}

            total_ms = (time.perf_counter() - t_start) * 1000.0
            commit_res = self.adapter.commit_success(
                job=job,
                extracted=extracted,
                match_out=match_out,
                gallery_items=gallery_items,
                download_ms=download_ms,
                total_ms=total_ms,
                processing_mode=effective_mode,
                mode_source=mode_source,
                v2_out=v2_out,
                v2_error=v2_error,
            )
            if commit_res.get("ok"):
                try:
                    self.adapter.cache_analyzed_asset(job, extracted)
                except Exception as cache_error:
                    # Never turn an acknowledged successful result into a failed
                    # job because a local cache write failed after commit.
                    logger.warning("Analyzed asset cache unavailable: %s", type(cache_error).__name__)
            return {
                "jobId": job_id,
                "videoId": job["videoId"],
                "commit": commit_res,
                "conclusion": commit_res.get("conclusion"),
                "candidateCount": commit_res.get("candidateCount", 0),
                "processingMode": effective_mode,
                "v2Error": v2_error,
                "result": commit_res.get("resultPayload"),
                "evidenceV2": commit_res.get("evidenceV2Payload"),
            }
        except PipelineError as pe:
            fail_res = self.adapter.commit_failure(job=job, error_obj=pe.to_dict())
            return {
                "jobId": job_id,
                "videoId": job.get("videoId"),
                "failed": True,
                "error": pe.to_dict(),
                "commitFailure": fail_res,
            }
        except Exception as exc:
            err_obj = {
                "code": "WORKER_INTERNAL_ERROR",
                "retryable": True,
                "phase": "process",
                "safeMessage": f"Unexpected worker error: {type(exc).__name__}",
            }
            fail_res = self.adapter.commit_failure(job=job, error_obj=err_obj)
            return {
                "jobId": job_id,
                "videoId": job.get("videoId"),
                "failed": True,
                "error": err_obj,
                "commitFailure": fail_res,
            }
        finally:
            stop_hb.set()
            hb_thread.join(timeout=2.0)
            if downloaded_path is not None:
                downloaded_path.unlink(missing_ok=True)

    def write_status(self, status: str, *, health: dict[str, Any] | None = None, error: str | None = None) -> None:
        status_path = self.adapter.runtime_dir / "firebase_worker_status.json"
        effective_mode, mode_source = self.adapter.get_effective_processing_mode(self.processing_mode)
        payload = {
            "workerId": self.worker_id,
            "pid": os.getpid(),
            "status": status,
            "projectId": self.adapter.project_id,
            "credentialMode": self.adapter.init_info.credential_mode,
            "storageAvailable": self.adapter.init_info.storage_available,
            "modelVerified": bool(self.model_loader._model is not None),
            "dinov2Revision": DINOV2_REVISION,
            "dinov2WeightsSha256": DINOV2_WEIGHTS_SHA256,
            "pipelineVersion": PIPELINE_VERSION,
            "v2AlgorithmVersion": V2_ALGORITHM_VERSION,
            "v2ConfigHash": V2_CONFIG_HASH,
            "processingMode": effective_mode,
            "modeSource": mode_source,
            "dynamicIndexVersion": DYNAMIC_INDEX_VERSION,
            "galleryCount": health.get("galleryCount") if health else len(self.adapter.load_frozen_gallery()),
            "dynamicProtectedCount": len(self.adapter._dynamic_cache_items),
            "lastError": error,
            "updatedAtEpoch": round(time.time(), 3),
            "updatedAtMs": int(time.time() * 1000),
            "updatedAtIso": utc_iso(),
        }
        tmp = status_path.with_suffix(".tmp")
        tmp.write_text(json.dumps(payload, ensure_ascii=False, indent=2), encoding="utf-8")
        tmp.replace(status_path)
        self.adapter.publish_worker_heartbeat(payload)

    def run_daemon(self, poll_interval: float = 2.0, max_jobs: int | None = None) -> int:
        health = self.preload_all()
        self.write_status("ready", health=health)
        print(
            f"FIREBASE_WORKER_READY project={self.adapter.project_id} "
            f"worker_id={self.worker_id} pid={os.getpid()} "
            f"gallery={health.get('galleryCount')} dynamic={health.get('dynamicProtectedCount')} "
            f"storage_available={health.get('storageAvailable')}",
            flush=True,
        )
        processed = 0
        backoff = poll_interval
        while True:
            try:
                self.adapter.reconcile_missing_jobs()
                self.adapter.sync_dynamic_protected_sources(self.model_loader)
                out = self.process_one()
                self._last_error = None
                backoff = poll_interval
                if out is None:
                    self.write_status("ready", health=health)
                    time.sleep(poll_interval)
                    continue
                processed += 1
                print(
                    f"FIREBASE_JOB_DONE job_id={out.get('jobId')} video_id={out.get('videoId')} "
                    f"conclusion={out.get('conclusion', out.get('error', {}).get('code', 'failed'))}",
                    flush=True,
                )
                self.write_status("ready", health=health)
                if max_jobs is not None and processed >= max_jobs:
                    break
            except KeyboardInterrupt:
                self.write_status("stopped", health=health)
                break
            except Exception as exc:
                self._last_error = f"{type(exc).__name__}: {exc}"
                logger.exception("Network/Firestore loop error; retrying in %.1fs", backoff)
                self.write_status("reconnecting", health=health, error=self._last_error)
                time.sleep(backoff)
                backoff = min(backoff * 2.0, 30.0)
        return processed


def build_default_firebase_worker(
    *,
    runtime_dir: Path | str = DEFAULT_RUNTIME_DIR,
    model_dir: Path | str | None = None,
    project_id: str = DEFAULT_FIREBASE_PROJECT_ID,
    storage_bucket: str | None = DEFAULT_FIREBASE_STORAGE_BUCKET,
    credentials_path: str | None = None,
    worker_id: str | None = None,
    processing_mode: str = DEFAULT_PROCESSING_MODE,
) -> FirebaseCopyrightWorker:
    adapter = FirebaseCopyrightAdapter(
        project_id=project_id,
        storage_bucket=storage_bucket,
        credentials_path=credentials_path,
        runtime_dir=runtime_dir,
        warm_cloudinary=True,
    )
    return FirebaseCopyrightWorker(
        adapter,
        worker_id=worker_id,
        model_dir=model_dir,
        processing_mode=processing_mode,
    )
