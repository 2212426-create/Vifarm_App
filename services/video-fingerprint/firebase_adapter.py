"""Firebase Admin SDK Adapter for ViFarm Copyright Worker (VF-AI-006).

Connects Python Worker directly to Firebase (Firestore + optional Firebase Storage)
using Application Default Credentials (ADC) or an external Service Account JSON key.
Keeps SQLite/disk strictly as a local feature-vector cache; Firestore is authoritative.
"""
from __future__ import annotations

import hashlib
import json
import os
import shutil
import tempfile
import time
import uuid
from dataclasses import dataclass
from pathlib import Path
from typing import Any

import firebase_admin
import google.auth
import requests
from firebase_admin import credentials, firestore
from google.cloud import firestore as gcf

from config import (
    DEFAULT_FIREBASE_PROJECT_ID,
    DEFAULT_FIREBASE_STORAGE_BUCKET,
    DEFAULT_GALLERY_INDEX_VERSION,
    DEFAULT_HEARTBEAT_INTERVAL_SECONDS,
    DEFAULT_LEASE_SECONDS,
    DEFAULT_MAX_ATTEMPTS,
    DEFAULT_RUNTIME_DIR,
    DEFAULT_UPLOAD_MAX_BYTES,
    DEFAULT_UPLOAD_MAX_DURATION_SECONDS,
    DINOV2_FORMAT_VERSION,
    DINOV2_REVISION,
    DINOV2_WEIGHTS_SHA256,
    DYNAMIC_INDEX_VERSION,
    PHASH_VERSION,
    PIPELINE_VERSION,
    POLICY_VERSION,
    REQUIRED_LIMITATIONS,
    RETRY_BACKOFF_SECONDS,
)
from pipeline import LockedDinov2Loader, PipelineError, extract_features
from store import CoordinatorStore, PrivateBlobStore, compute_job_id, utc_iso


def now_ms() -> int:
    return int(time.time() * 1000)


@dataclass
class FirebaseInitInfo:
    project_id: str
    credential_mode: str  # "service_account" | "adc"
    credential_source: str
    storage_bucket: str | None
    storage_available: bool


def init_firebase_app(
    *,
    project_id: str = DEFAULT_FIREBASE_PROJECT_ID,
    storage_bucket: str | None = DEFAULT_FIREBASE_STORAGE_BUCKET,
    credentials_path: str | None = None,
) -> tuple[firebase_admin.App, FirebaseInitInfo]:
    """Initialize Firebase Admin SDK using Service Account JSON (outside repo) or ADC."""
    cred_path = (
        credentials_path
        or os.environ.get("VF_FIREBASE_CREDENTIALS")
        or os.environ.get("GOOGLE_APPLICATION_CREDENTIALS")
    )
    cred_mode = "adc"
    cred_source = "Application Default Credentials (gcloud)"

    if cred_path:
        p = Path(cred_path).expanduser().resolve()
        if not p.exists():
            raise FileNotFoundError(f"Firebase credentials file not found: {p}")
        data = json.loads(p.read_text(encoding="utf-8"))
        file_proj = data.get("project_id")
        if file_proj and file_proj != project_id:
            raise ValueError(
                f"Credentials project_id '{file_proj}' does not match expected '{project_id}'"
            )
        cred_obj = credentials.Certificate(str(p))
        cred_mode = "service_account"
        cred_source = str(p)
    else:
        adc_creds, adc_proj = google.auth.default(
            scopes=["https://www.googleapis.com/auth/cloud-platform"]
        )
        quota_proj = getattr(adc_creds, "quota_project_id", None)
        detected = adc_proj or quota_proj
        if detected and detected != project_id:
            raise ValueError(
                f"ADC project '{detected}' does not match expected '{project_id}'"
            )
        cred_obj = credentials.ApplicationDefault()

    options: dict[str, Any] = {"projectId": project_id}
    if storage_bucket:
        options["storageBucket"] = storage_bucket

    app_name = f"vifarm-{project_id}"
    try:
        app = firebase_admin.get_app(app_name)
    except ValueError:
        app = firebase_admin.initialize_app(cred_obj, options=options, name=app_name)

    # Probe Storage bucket non-destructively (Spark projects may not have Blaze Storage enabled)
    storage_available = False
    resolved_bucket: str | None = None
    if storage_bucket:
        try:
            from firebase_admin import storage as fb_storage

            b = fb_storage.bucket(name=storage_bucket, app=app)
            if b.exists():
                storage_available = True
                resolved_bucket = storage_bucket
        except Exception:
            storage_available = False
            resolved_bucket = None

    return app, FirebaseInitInfo(
        project_id=project_id,
        credential_mode=cred_mode,
        credential_source=cred_source,
        storage_bucket=resolved_bucket,
        storage_available=storage_available,
    )


class FirebaseCopyrightAdapter:
    """Firestore + Storage + local cache adapter for ViFarm Copyright Worker."""

    def __init__(
        self,
        *,
        project_id: str = DEFAULT_FIREBASE_PROJECT_ID,
        storage_bucket: str | None = DEFAULT_FIREBASE_STORAGE_BUCKET,
        credentials_path: str | None = None,
        runtime_dir: Path | str = DEFAULT_RUNTIME_DIR,
        gallery_index_version: str = DEFAULT_GALLERY_INDEX_VERSION,
        max_bytes: int = DEFAULT_UPLOAD_MAX_BYTES,
        max_duration_seconds: float = DEFAULT_UPLOAD_MAX_DURATION_SECONDS,
        db_client: Any = None,
    ):
        self.project_id = project_id
        self.runtime_dir = Path(runtime_dir).resolve()
        self.runtime_dir.mkdir(parents=True, exist_ok=True)
        self.cache_dir = self.runtime_dir / "firebase_cache"
        self.cache_dir.mkdir(parents=True, exist_ok=True)
        self.downloads_dir = self.cache_dir / "downloads"
        self.downloads_dir.mkdir(parents=True, exist_ok=True)
        self.blobs = PrivateBlobStore(self.cache_dir)
        self.gallery_index_version = gallery_index_version
        self.max_bytes = int(max_bytes)
        self.max_duration_seconds = float(max_duration_seconds)

        if db_client is not None:
            self.app = None
            self.db = db_client
            self.init_info = FirebaseInitInfo(
                project_id=project_id,
                credential_mode="injected",
                credential_source="injected_db_client",
                storage_bucket=storage_bucket,
                storage_available=False,
            )
        else:
            self.app, self.init_info = init_firebase_app(
                project_id=project_id,
                storage_bucket=storage_bucket,
                credentials_path=credentials_path,
            )
            self.db = firestore.client(app=self.app)

        self._local_store = CoordinatorStore(self.runtime_dir)
        self._gallery_cache: list[dict[str, Any]] | None = None
        self._dynamic_cache_stamp: tuple[tuple[str, int, int, str], ...] | None = None
        self._dynamic_cache_items: list[dict[str, Any]] = []

    def check_health(self) -> dict[str, Any]:
        """Verify Firestore connectivity, project ID, and local Gallery v1.0 cache."""
        _ = list(self.db.collection("videos").limit(1).stream())
        gallery = self.load_frozen_gallery()
        return {
            "ok": True,
            "projectId": self.project_id,
            "credentialMode": self.init_info.credential_mode,
            "credentialSource": self.init_info.credential_source,
            "storageAvailable": self.init_info.storage_available,
            "storageBucket": self.init_info.storage_bucket,
            "galleryIndexVersion": self.gallery_index_version,
            "galleryCount": len(gallery),
            "dynamicIndexVersion": DYNAMIC_INDEX_VERSION,
            "pipelineVersion": PIPELINE_VERSION,
            "dinov2Revision": DINOV2_REVISION,
            "dinov2WeightsSha256": DINOV2_WEIGHTS_SHA256,
        }

    def load_frozen_gallery(self) -> list[dict[str, Any]]:
        if self._gallery_cache is None:
            self._gallery_cache = self._local_store.load_active_gallery(
                self.gallery_index_version,
                include_dynamic=False,
            )
        return self._gallery_cache

    def _dynamic_index_file(self) -> Path:
        return self.cache_dir / "dynamic_protected_cache.json"

    def _load_dynamic_manifest(self) -> dict[str, Any]:
        p = self._dynamic_index_file()
        if not p.exists():
            return {"sources": {}}
        try:
            return json.loads(p.read_text(encoding="utf-8"))
        except Exception:
            return {"sources": {}}

    def _save_dynamic_manifest(self, data: dict[str, Any]) -> None:
        p = self._dynamic_index_file()
        tmp = p.with_suffix(".tmp")
        tmp.write_text(json.dumps(data, ensure_ascii=False, indent=2), encoding="utf-8")
        tmp.replace(p)

    def sync_dynamic_protected_sources(self, model_loader: LockedDinov2Loader) -> list[dict[str, Any]]:
        """Sync active protected_sources from Firestore into vf-protected-dynamic-v1 cache.

        Handles activation, revocation, video deletion, and assetVersion replacement.
        """
        active_snaps = list(
            self.db.collection("protected_sources")
            .where(filter=gcf.FieldFilter("status", "==", "active"))
            .stream()
        )
        valid_entries: list[tuple[str, dict[str, Any], dict[str, Any]]] = []
        for snap in active_snaps:
            pdata = snap.to_dict() or {}
            vid = str(pdata.get("videoId") or snap.id)
            v_snap = self.db.collection("videos").document(vid).get()
            if not v_snap.exists:
                # Source video deleted -> auto-revoke stale protection entry
                snap.reference.update(
                    {
                        "status": "revoked",
                        "revokeReason": "Source video deleted",
                        "updatedAtMs": now_ms(),
                    }
                )
                continue
            vdata = v_snap.to_dict() or {}
            if vdata.get("moderationStatus") != "approved" or vdata.get("isPublic") is False:
                continue
            protected_av = int(pdata.get("assetVersion", 1))
            video_av = int(vdata.get("assetVersion", 1))
            if protected_av != video_av:
                # Asset replaced -> requires re-analysis & re-approval before re-protecting
                snap.reference.update(
                    {
                        "status": "stale_asset_replaced",
                        "updatedAtMs": now_ms(),
                    }
                )
                continue
            valid_entries.append((vid, pdata, vdata))

        stamp = tuple(
            sorted(
                (
                    vid,
                    int(pdata.get("assetVersion", 1)),
                    int(pdata.get("updatedAtMs", 0) or 0),
                    str(pdata.get("sha256") or vdata.get("sha256") or ""),
                )
                for vid, pdata, vdata in valid_entries
            )
        )
        if self._dynamic_cache_stamp == stamp:
            return self._dynamic_cache_items

        manifest = self._load_dynamic_manifest()
        cached_sources: dict[str, Any] = manifest.get("sources", {})
        active_ids = {vid for vid, _, _ in valid_entries}
        # Prune revoked/deleted entries from local cache index
        for stale_id in list(cached_sources.keys()):
            if stale_id not in active_ids:
                cached_sources.pop(stale_id, None)

        items: list[dict[str, Any]] = []
        for vid, pdata, vdata in valid_entries:
            av = int(pdata.get("assetVersion", 1))
            sha = str(pdata.get("sha256") or vdata.get("sha256") or "")
            entry = cached_sources.get(vid)

            needs_extract = (
                not entry
                or int(entry.get("assetVersion", 0)) != av
                or (sha and entry.get("sha256") != sha)
                or not Path(entry.get("phashPath", "")).exists()
                or not Path(entry.get("dinoPath", "")).exists()
            )
            if not needs_extract:
                try:
                    feat = self.blobs.load_feature_pair(
                        entry["phashPath"],
                        entry["dinoPath"],
                        expected_phash_sha=entry.get("phashSha256"),
                        expected_dino_sha=entry.get("dinoSha256"),
                    )
                except Exception:
                    needs_extract = True

            if needs_extract:
                media_job = {
                    "videoId": vid,
                    "assetVersion": av,
                    "storageObject": pdata.get("storageObject") or vdata.get("storageObject") or "",
                    "storageBucket": pdata.get("storageBucket") or vdata.get("storageBucket") or self.init_info.storage_bucket,
                    "videoUri": pdata.get("videoUri") or vdata.get("videoUri") or "",
                    "expectedSha256": sha or None,
                }
                local_media = self.download_video_asset(media_job)
                try:
                    extracted = extract_features(
                        local_media,
                        model_loader,
                        expected_sha256=sha or None,
                        max_duration_seconds=self.max_duration_seconds,
                        max_bytes=self.max_bytes,
                    )
                finally:
                    local_media.unlink(missing_ok=True)
                artifacts = self.blobs.save_features(extracted["sha256"], extracted)
                ph_art = next(a for a in artifacts if a["kind"] == "phash")
                dn_art = next(a for a in artifacts if a["kind"] == "dinov2_cls")
                entry = {
                    "videoId": vid,
                    "assetVersion": av,
                    "sha256": extracted["sha256"],
                    "phashPath": ph_art["localPath"],
                    "phashSha256": ph_art["sha256"],
                    "dinoPath": dn_art["localPath"],
                    "dinoSha256": dn_art["sha256"],
                    "authorId": pdata.get("authorId") or vdata.get("authorId") or "",
                    "authorUsername": pdata.get("authorUsername") or vdata.get("username") or "",
                    "title": pdata.get("title") or vdata.get("title") or vdata.get("description") or "",
                    "videoUri": vdata.get("videoUri") or pdata.get("videoUri") or "",
                    "storageObject": vdata.get("storageObject") or pdata.get("storageObject") or "",
                }
                cached_sources[vid] = entry
                feat = self.blobs.load_feature_pair(
                    entry["phashPath"],
                    entry["dinoPath"],
                    expected_phash_sha=entry["phashSha256"],
                    expected_dino_sha=entry["dinoSha256"],
                )
                self.db.collection("protected_sources").document(vid).set(
                    {
                        "featureSyncStatus": "synced",
                        "sha256": extracted["sha256"],
                        "durationSeconds": extracted["media"]["durationSeconds"],
                        "sampledFrameCount": extracted["media"]["sampledFrameCount"],
                        "pipelineVersion": PIPELINE_VERSION,
                        "indexVersion": DYNAMIC_INDEX_VERSION,
                        "syncedAtMs": now_ms(),
                    },
                    merge=True,
                )

            items.append(
                {
                    "source_video_id": vid,
                    "source_asset_version": av,
                    "source_sha256": entry["sha256"],
                    "reference_feature_version": DINOV2_FORMAT_VERSION,
                    "source_kind": "dynamic_protected",
                    "index_version": DYNAMIC_INDEX_VERSION,
                    "label": "dynamic_protected",
                    "author_id": entry.get("authorId") or vdata.get("authorId") or "",
                    "author_username": entry.get("authorUsername") or vdata.get("username") or "",
                    "title": entry.get("title") or vdata.get("title") or vdata.get("description") or "",
                    "video_uri": vdata.get("videoUri") or entry.get("videoUri") or "",
                    "storage_object": vdata.get("storageObject") or entry.get("storageObject") or "",
                    "features": feat,
                }
            )

        manifest["sources"] = cached_sources
        manifest["updatedAtIso"] = utc_iso()
        self._save_dynamic_manifest(manifest)
        self._dynamic_cache_stamp = stamp
        self._dynamic_cache_items = items
        return items

    def get_all_reference_items(self, model_loader: LockedDinov2Loader) -> list[dict[str, Any]]:
        frozen = self.load_frozen_gallery()
        dynamic = self.sync_dynamic_protected_sources(model_loader)
        return list(frozen) + list(dynamic)

    def _ensure_job_for_video_doc(self, video_id: str, vdata: dict[str, Any], req_ref: Any = None) -> str | None:
        video_uri = str(vdata.get("videoUri") or "").strip()
        storage_obj = str(vdata.get("storageObject") or "").strip()
        if not video_uri and not storage_obj:
            return None

        mod_status = str(vdata.get("moderationStatus") or "").strip().lower()
        if mod_status not in ("pending", "pending_review"):
            return None

        av = int(vdata.get("assetVersion", 1))
        ag = int(vdata.get("analysisGeneration", 1))
        job_id = compute_job_id(video_id, av, PIPELINE_VERSION, ag)
        job_ref = self.db.collection("analysis_jobs").document(job_id)
        video_ref = self.db.collection("videos").document(video_id)

        tx = self.db.transaction()

        @gcf.transactional
        def _create_tx(transaction: gcf.Transaction) -> bool:
            j_snap = job_ref.get(transaction=transaction)
            if j_snap.exists:
                if req_ref is not None:
                    transaction.set(
                        req_ref,
                        {"status": "queued", "jobId": job_id, "updatedAtMs": now_ms()},
                        merge=True,
                    )
                return False

            ts = now_ms()
            transaction.set(
                job_ref,
                {
                    "jobId": job_id,
                    "videoId": video_id,
                    "authorId": str(vdata.get("authorId") or ""),
                    "authorUsername": str(vdata.get("username") or ""),
                    "title": str(vdata.get("title") or vdata.get("description") or ""),
                    "assetVersion": av,
                    "analysisGeneration": ag,
                    "pipelineVersion": PIPELINE_VERSION,
                    "referenceIndexVersion": self.gallery_index_version,
                    "dynamicIndexVersion": DYNAMIC_INDEX_VERSION,
                    "storageBucket": vdata.get("storageBucket") or self.init_info.storage_bucket,
                    "storageObject": storage_obj,
                    "videoUri": video_uri,
                    "expectedSha256": vdata.get("expectedSha256"),
                    "maxDurationSeconds": float(
                        vdata.get("maxDurationSeconds", self.max_duration_seconds)
                    ),
                    "copyrightProtectionRequested": bool(
                        vdata.get("copyrightProtectionRequested") or vdata.get("isCopyrightProtected")
                    ),
                    "status": "queued",
                    "attempt": 0,
                    "maxAttempts": DEFAULT_MAX_ATTEMPTS,
                    "claimToken": None,
                    "leaseEpoch": 0,
                    "leaseExpiresAt": None,
                    "heartbeatAt": None,
                    "nextRetryAt": None,
                    "workerId": None,
                    "error": None,
                    "createdAtMs": ts,
                    "updatedAtMs": ts,
                    "createdAtIso": utc_iso(),
                },
            )
            transaction.set(
                video_ref,
                {
                    "activeJobId": job_id,
                    "analysisStatus": "queued",
                    "mediaState": "pending_analysis",
                    "isPublic": False,
                    "updatedAtMs": ts,
                },
                merge=True,
            )
            if req_ref is not None:
                transaction.set(
                    req_ref,
                    {"status": "queued", "jobId": job_id, "updatedAtMs": ts},
                    merge=True,
                )
            return True

        _create_tx(tx)
        return job_id

    def reconcile_missing_jobs(self) -> int:
        """Discover eligible analysis_requests and unqueued pending_analysis videos, idempotently."""
        created = 0
        seen_videos: set[str] = set()

        # 1. Explicit idempotent client requests
        req_snaps = list(
            self.db.collection("analysis_requests")
            .where(filter=gcf.FieldFilter("status", "==", "requested"))
            .limit(50)
            .stream()
        )
        for req_snap in req_snaps:
            rdata = req_snap.to_dict() or {}
            vid = str(rdata.get("videoId") or "")
            if not vid:
                continue
            v_snap = self.db.collection("videos").document(vid).get()
            if not v_snap.exists:
                req_snap.reference.set({"status": "orphaned", "updatedAtMs": now_ms()}, merge=True)
                continue
            seen_videos.add(vid)
            jid = self._ensure_job_for_video_doc(vid, v_snap.to_dict() or {}, req_ref=req_snap.reference)
            if jid:
                created += 1

        # 2. Missing-job recovery directly from videos collection
        vid_snaps = list(
            self.db.collection("videos")
            .where(filter=gcf.FieldFilter("mediaState", "==", "pending_analysis"))
            .limit(50)
            .stream()
        )
        for v_snap in vid_snaps:
            if v_snap.id in seen_videos:
                continue
            vdata = v_snap.to_dict() or {}
            if not vdata.get("activeJobId"):
                av = int(vdata.get("assetVersion", 1))
                req_ref = self.db.collection("analysis_requests").document(f"{v_snap.id}_v{av}")
                jid = self._ensure_job_for_video_doc(v_snap.id, vdata, req_ref=req_ref)
                if jid:
                    created += 1
        return created

    def claim_next_job(
        self,
        worker_id: str,
        *,
        lease_seconds: float = DEFAULT_LEASE_SECONDS,
        target_job_id: str | None = None,
    ) -> dict[str, Any] | None:
        """Transactionally claim a queued, retryable, or lease-expired job."""
        ts = now_ms()
        lease_ms = int(lease_seconds * 1000)
        candidates: list[Any] = []

        if target_job_id:
            snap = self.db.collection("analysis_jobs").document(target_job_id).get()
            if snap.exists:
                candidates.append(snap)
        else:
            q_queued = list(
                self.db.collection("analysis_jobs")
                .where(filter=gcf.FieldFilter("status", "==", "queued"))
                .limit(20)
                .stream()
            )
            q_retry = list(
                self.db.collection("analysis_jobs")
                .where(filter=gcf.FieldFilter("status", "==", "failed"))
                .limit(20)
                .stream()
            )
            q_proc = list(
                self.db.collection("analysis_jobs")
                .where(filter=gcf.FieldFilter("status", "==", "processing"))
                .limit(20)
                .stream()
            )
            candidates.extend(q_queued)
            for s in q_retry:
                d = s.to_dict() or {}
                if int(d.get("attempt", 0)) < int(d.get("maxAttempts", DEFAULT_MAX_ATTEMPTS)) and (
                    int(d.get("nextRetryAt") or 0) <= ts
                ):
                    candidates.append(s)
            for s in q_proc:
                d = s.to_dict() or {}
                if int(d.get("leaseExpiresAt") or 0) <= ts:
                    candidates.append(s)
            candidates.sort(key=lambda s: int((s.to_dict() or {}).get("createdAtMs", 0)))

        for cand in candidates:
            job_ref = cand.reference
            tx = self.db.transaction()
            claim_token = uuid.uuid4().hex

            @gcf.transactional
            def _claim_tx(transaction: gcf.Transaction) -> dict[str, Any] | None:
                snap = job_ref.get(transaction=transaction)
                if not snap.exists:
                    return None
                d = snap.to_dict() or {}
                st = d.get("status")
                attempt = int(d.get("attempt", 0))
                max_att = int(d.get("maxAttempts", DEFAULT_MAX_ATTEMPTS))
                now_inner = now_ms()

                eligible = (
                    st == "queued"
                    or (st == "failed" and attempt < max_att and int(d.get("nextRetryAt") or 0) <= now_inner)
                    or (st == "processing" and int(d.get("leaseExpiresAt") or 0) <= now_inner)
                )
                if not eligible:
                    return None

                new_epoch = int(d.get("leaseEpoch", 0)) + 1
                new_attempt = attempt + 1
                updates = {
                    "status": "processing",
                    "attempt": new_attempt,
                    "claimToken": claim_token,
                    "leaseEpoch": new_epoch,
                    "leaseExpiresAt": now_inner + lease_ms,
                    "heartbeatAt": now_inner,
                    "workerId": worker_id,
                    "updatedAtMs": now_inner,
                }
                transaction.update(job_ref, updates)
                vid = d.get("videoId")
                if vid:
                    transaction.set(
                        self.db.collection("videos").document(str(vid)),
                        {
                            "activeJobId": d.get("jobId"),
                            "mediaState": "analyzing",
                            "analysisStatus": "processing",
                            "updatedAtMs": now_inner,
                        },
                        merge=True,
                    )
                merged = dict(d)
                merged.update(updates)
                return merged

            claimed = _claim_tx(tx)
            if claimed is not None:
                return claimed
        return None

    def heartbeat(
        self,
        *,
        job_id: str,
        claim_token: str,
        lease_epoch: int,
        lease_seconds: float = DEFAULT_LEASE_SECONDS,
    ) -> dict[str, Any]:
        job_ref = self.db.collection("analysis_jobs").document(job_id)
        tx = self.db.transaction()

        @gcf.transactional
        def _hb_tx(transaction: gcf.Transaction) -> dict[str, Any]:
            snap = job_ref.get(transaction=transaction)
            if not snap.exists:
                return {"ok": False, "code": "JOB_NOT_FOUND"}
            d = snap.to_dict() or {}
            if (
                d.get("status") != "processing"
                or d.get("claimToken") != claim_token
                or int(d.get("leaseEpoch", 0)) != int(lease_epoch)
            ):
                return {"ok": False, "code": "LEASE_LOST"}
            ts = now_ms()
            new_exp = ts + int(lease_seconds * 1000)
            transaction.update(
                job_ref,
                {"leaseExpiresAt": new_exp, "heartbeatAt": ts, "updatedAtMs": ts},
            )
            return {"ok": True, "leaseExpiresAt": new_exp}

        return _hb_tx(tx)

    def download_video_asset(self, job: dict[str, Any]) -> Path:
        """Download real video bytes from Firebase Storage (if present) or verified HTTPS videoUri."""
        vid = str(job.get("videoId") or "unknown")
        av = int(job.get("assetVersion", 1))
        dest = self.downloads_dir / f"{vid}_v{av}_{uuid.uuid4().hex[:8]}.mp4"
        tmp = dest.with_suffix(".part")

        storage_obj = str(job.get("storageObject") or "").strip()
        storage_bucket = str(job.get("storageBucket") or self.init_info.storage_bucket or "").strip()
        video_uri = str(job.get("videoUri") or "").strip()

        if storage_obj and self.init_info.storage_available and storage_bucket:
            try:
                from firebase_admin import storage as fb_storage

                bucket = fb_storage.bucket(name=storage_bucket, app=self.app)
                blob = bucket.blob(storage_obj)
                if not blob.exists():
                    raise PipelineError(
                        "STORAGE_OBJECT_MISSING",
                        retryable=False,
                        phase="download",
                        safe_message=f"Storage object not found: {storage_obj}",
                    )
                blob.reload()
                if blob.size and int(blob.size) > self.max_bytes:
                    raise PipelineError(
                        "MEDIA_LIMIT_EXCEEDED",
                        False,
                        "download",
                        f"Storage object {blob.size} bytes exceeds max {self.max_bytes} bytes",
                    )
                blob.download_to_filename(str(tmp))
                tmp.replace(dest)
                return dest
            except PipelineError:
                tmp.unlink(missing_ok=True)
                raise
            except Exception as exc:
                tmp.unlink(missing_ok=True)
                raise PipelineError(
                    "STORAGE_DOWNLOAD_FAILED",
                    retryable=True,
                    phase="download",
                    safe_message=f"Failed to download from Firebase Storage: {type(exc).__name__}",
                ) from exc

        if not video_uri or not video_uri.startswith(("https://", "http://")):
            raise PipelineError(
                "MISSING_MEDIA_SOURCE",
                retryable=False,
                phase="download",
                safe_message="Video document has neither accessible Firebase Storage object nor valid videoUri",
            )

        try:
            with requests.get(video_uri, stream=True, timeout=(10, 90)) as resp:
                if resp.status_code == 404:
                    raise PipelineError(
                        "MEDIA_NOT_FOUND",
                        False,
                        "download",
                        "Remote video asset returned HTTP 404",
                    )
                if resp.status_code >= 500 or resp.status_code == 429:
                    raise PipelineError(
                        "MEDIA_DOWNLOAD_RETRYABLE",
                        True,
                        "download",
                        f"Remote media host temporary error HTTP {resp.status_code}",
                    )
                if resp.status_code >= 400:
                    raise PipelineError(
                        "MEDIA_DOWNLOAD_REJECTED",
                        False,
                        "download",
                        f"Remote media host returned HTTP {resp.status_code}",
                    )
                cl = resp.headers.get("Content-Length")
                if cl and cl.isdigit() and int(cl) > self.max_bytes:
                    raise PipelineError(
                        "MEDIA_LIMIT_EXCEEDED",
                        False,
                        "download",
                        f"Video Content-Length {cl} exceeds limit {self.max_bytes}",
                    )
                downloaded = 0
                with tmp.open("wb") as out_f:
                    for chunk in resp.iter_content(chunk_size=1024 * 256):
                        if not chunk:
                            continue
                        downloaded += len(chunk)
                        if downloaded > self.max_bytes:
                            raise PipelineError(
                                "MEDIA_LIMIT_EXCEEDED",
                                False,
                                "download",
                                f"Video stream exceeded max {self.max_bytes} bytes",
                            )
                        out_f.write(chunk)
            if downloaded <= 0:
                raise PipelineError("INVALID_MEDIA", False, "download", "Downloaded video is empty")
            tmp.replace(dest)
            return dest
        except PipelineError:
            tmp.unlink(missing_ok=True)
            raise
        except requests.RequestException as exc:
            tmp.unlink(missing_ok=True)
            raise PipelineError(
                "NETWORK_DOWNLOAD_ERROR",
                retryable=True,
                phase="download",
                safe_message=f"Network error downloading video: {type(exc).__name__}",
            ) from exc

    def commit_success(
        self,
        *,
        job: dict[str, Any],
        extracted: dict[str, Any],
        match_out: dict[str, Any],
        gallery_items: list[dict[str, Any]],
        download_ms: float,
        total_ms: float,
    ) -> dict[str, Any]:
        job_id = str(job["jobId"])
        video_id = str(job["videoId"])
        claim_token = str(job["claimToken"])
        lease_epoch = int(job["leaseEpoch"])
        av = int(job.get("assetVersion", 1))
        ag = int(job.get("analysisGeneration", 1))

        # Enrich candidates with source author/title/videoUri for Admin Web side-by-side comparison
        ref_lookup = {str(g["source_video_id"]): g for g in gallery_items}
        enriched_candidates: list[dict[str, Any]] = []
        for cand in match_out["candidates"]:
            src_id = str(cand["sourceVideoId"])
            ref = ref_lookup.get(src_id, {})
            scores = cand["scores"]
            max_score = max(float(scores["exact"]), float(scores["phash"]), float(scores["dinov2"]))
            enriched = dict(cand)
            enriched["scores"] = {
                "exact": float(scores["exact"]),
                "phash": float(scores["phash"]),
                "dinov2": float(scores["dinov2"]),
                "maxScore": round(max_score, 6),
            }
            enriched["sourceAuthorId"] = ref.get("author_id") or ref.get("author") or ""
            enriched["sourceUsername"] = ref.get("author_username") or ref.get("author") or src_id
            enriched["sourceTitle"] = ref.get("title") or ref.get("category") or src_id
            enriched["sourceVideoUri"] = ref.get("video_uri") or ""
            enriched["sourceStorageObject"] = ref.get("storage_object") or ""
            enriched_candidates.append(enriched)

        conclusion = "similarity_candidates_found" if enriched_candidates else "no_match_above_threshold"
        top_cand = enriched_candidates[0] if enriched_candidates else None
        highest_method = top_cand["matchedBy"][0] if (top_cand and top_cand.get("matchedBy")) else None
        highest_score = float(top_cand["scores"]["maxScore"]) if top_cand else 0.0

        ts = now_ms()
        iso = utc_iso()
        job_ref = self.db.collection("analysis_jobs").document(job_id)
        result_ref = self.db.collection("analysis_results").document(job_id)
        video_ref = self.db.collection("videos").document(video_id)
        queue_ref = self.db.collection("copyright_moderation_queue").document(video_id)
        fp_ref = self.db.collection("video_fingerprints").document(video_id)
        req_ref = self.db.collection("analysis_requests").document(f"{video_id}_v{av}")

        result_payload = {
            "resultId": job_id,
            "jobId": job_id,
            "videoId": video_id,
            "authorId": str(job.get("authorId") or ""),
            "assetVersion": av,
            "analysisGeneration": ag,
            "pipelineVersion": PIPELINE_VERSION,
            "analysisStatus": "completed",
            "sha256": extracted["sha256"],
            "media": extracted["media"],
            "referenceSnapshot": {
                "indexVersion": self.gallery_index_version,
                "dynamicIndexVersion": DYNAMIC_INDEX_VERSION,
                "eligibleSourceCount": len(gallery_items),
                "scannedSourceCount": match_out["scanned_source_count"],
                "excludedQueryVideoId": match_out["excluded_query_video_id"],
                "policyVersion": POLICY_VERSION,
            },
            "candidates": enriched_candidates,
            "candidateCount": len(enriched_candidates),
            "conclusion": conclusion,
            "highestMethod": highest_method,
            "highestScore": round(highest_score, 6),
            "limitations": list(REQUIRED_LIMITATIONS),
            "timingsMs": {
                "download": round(download_ms, 3),
                "hash": extracted["timings_ms"]["hash"],
                "decodeAndFeatures": extracted["timings_ms"]["decodeAndFeatures"],
                "query": match_out["query_ms"],
                "total": round(total_ms, 3),
                "modelLoad": extracted["timings_ms"]["modelLoad"],
            },
            "error": None,
            "createdAtMs": ts,
            "createdAtIso": iso,
        }

        analysis_summary = {
            "jobId": job_id,
            "conclusion": conclusion,
            "candidateCount": len(enriched_candidates),
            "highestMethod": highest_method,
            "highestScore": round(highest_score, 6),
            "topMatchVideoId": top_cand["sourceVideoId"] if top_cand else None,
            "topMatchAuthorId": top_cand.get("sourceAuthorId") if top_cand else None,
            "topMatchUsername": top_cand.get("sourceUsername") if top_cand else None,
            "topMatchKind": top_cand.get("sourceKind") if top_cand else None,
            "topMatchScores": top_cand["scores"] if top_cand else None,
            "topMatchMatchedBy": top_cand["matchedBy"] if top_cand else [],
            "limitations": list(REQUIRED_LIMITATIONS),
            "pipelineVersion": PIPELINE_VERSION,
            "dinov2Revision": DINOV2_REVISION,
            "analyzedAtMs": ts,
        }

        tx = self.db.transaction()

        @gcf.transactional
        def _commit_tx(transaction: gcf.Transaction) -> dict[str, Any]:
            j_snap = job_ref.get(transaction=transaction)
            if not j_snap.exists:
                return {"ok": False, "code": "JOB_NOT_FOUND"}
            jd = j_snap.to_dict() or {}
            if (
                jd.get("status") != "processing"
                or jd.get("claimToken") != claim_token
                or int(jd.get("leaseEpoch", 0)) != lease_epoch
            ):
                return {"ok": False, "code": "LEASE_LOST"}

            v_snap = video_ref.get(transaction=transaction)
            vd = (v_snap.to_dict() or {}) if v_snap.exists else {}
            q_snap = queue_ref.get(transaction=transaction)
            qd = (q_snap.to_dict() or {}) if q_snap.exists else {}

            transaction.update(
                job_ref,
                {
                    "status": "completed",
                    "completedAtMs": ts,
                    "updatedAtMs": ts,
                    "error": None,
                },
            )
            transaction.set(result_ref, result_payload)
            transaction.set(
                fp_ref,
                {
                    "videoId": video_id,
                    "authorId": str(job.get("authorId") or vd.get("authorId") or ""),
                    "assetVersion": av,
                    "sha256": extracted["sha256"],
                    "phashVersion": PHASH_VERSION,
                    "dinov2FormatVersion": DINOV2_FORMAT_VERSION,
                    "dinov2Revision": DINOV2_REVISION,
                    "pipelineVersion": PIPELINE_VERSION,
                    "sampledFrameCount": extracted["media"]["sampledFrameCount"],
                    "durationSeconds": extracted["media"]["durationSeconds"],
                    "updatedAtMs": ts,
                },
            )

            # Never auto-approve/reject or auto-publish; keep pending_review + isPublic=False
            curr_mod = str(vd.get("moderationStatus") or "pending_review")
            if curr_mod not in ("approved", "rejected"):
                curr_mod = "pending_review"
            curr_public = bool(vd.get("isPublic", False)) and curr_mod == "approved"
            prot_req = bool(
                vd.get("copyrightProtectionRequested") or vd.get("isCopyrightProtected")
            )
            curr_prot_status = str(
                vd.get("copyrightProtectionStatus")
                or ("pending_approval" if prot_req else "none")
            )

            transaction.set(
                video_ref,
                {
                    "activeJobId": job_id,
                    "mediaState": "validated",
                    "analysisStatus": "completed",
                    "moderationStatus": curr_mod,
                    "isPublic": curr_public,
                    "sha256": extracted["sha256"],
                    "mediaMeta": extracted["media"],
                    "analysisSummary": analysis_summary,
                    "aiFlagged": bool(enriched_candidates),
                    "aiConfidence": round(highest_score * 100.0, 2),
                    "aiReviewed": True,
                    "copyrightProtectionRequested": prot_req,
                    "copyrightProtectionStatus": curr_prot_status,
                    "safeError": None,
                    "updatedAtMs": ts,
                },
                merge=True,
            )

            # Preserve moderation status if moderator already decided this same assetVersion
            q_status = "pending"
            if qd.get("assetVersion") == av and qd.get("status") in ("approved", "rejected"):
                q_status = str(qd.get("status"))

            transaction.set(
                queue_ref,
                {
                    "videoId": video_id,
                    "jobId": job_id,
                    "authorId": str(vd.get("authorId") or job.get("authorId") or ""),
                    "authorUsername": str(vd.get("username") or job.get("authorUsername") or ""),
                    "title": str(vd.get("title") or vd.get("description") or job.get("title") or ""),
                    "description": str(vd.get("description") or ""),
                    "videoUri": str(vd.get("videoUri") or job.get("videoUri") or ""),
                    "storageObject": str(vd.get("storageObject") or job.get("storageObject") or ""),
                    "assetVersion": av,
                    "analysisGeneration": ag,
                    "sha256": extracted["sha256"],
                    "media": extracted["media"],
                    "conclusion": conclusion,
                    "reviewSignal": "candidate_only",
                    "candidateCount": len(enriched_candidates),
                    "highestMethod": highest_method,
                    "highestScore": round(highest_score, 6),
                    "candidates": enriched_candidates,
                    "limitations": list(REQUIRED_LIMITATIONS),
                    "copyrightProtectionRequested": prot_req,
                    "copyrightProtectionStatus": curr_prot_status,
                    "status": q_status,
                    "createdAtMs": int(qd.get("createdAtMs") or ts),
                    "updatedAtMs": ts,
                },
                merge=True,
            )
            transaction.set(
                req_ref,
                {"status": "completed", "jobId": job_id, "updatedAtMs": ts},
                merge=True,
            )
            return {"ok": True, "conclusion": conclusion, "candidateCount": len(enriched_candidates)}

        res = _commit_tx(tx)
        res["resultPayload"] = result_payload
        return res

    def commit_failure(
        self,
        *,
        job: dict[str, Any],
        error_obj: dict[str, Any],
    ) -> dict[str, Any]:
        job_id = str(job["jobId"])
        video_id = str(job["videoId"])
        claim_token = str(job["claimToken"])
        lease_epoch = int(job["leaseEpoch"])
        av = int(job.get("assetVersion", 1))

        job_ref = self.db.collection("analysis_jobs").document(job_id)
        video_ref = self.db.collection("videos").document(video_id)
        req_ref = self.db.collection("analysis_requests").document(f"{video_id}_v{av}")
        tx = self.db.transaction()

        @gcf.transactional
        def _fail_tx(transaction: gcf.Transaction) -> dict[str, Any]:
            snap = job_ref.get(transaction=transaction)
            if not snap.exists:
                return {"ok": False, "code": "JOB_NOT_FOUND"}
            d = snap.to_dict() or {}
            if (
                d.get("status") != "processing"
                or d.get("claimToken") != claim_token
                or int(d.get("leaseEpoch", 0)) != lease_epoch
            ):
                return {"ok": False, "code": "LEASE_LOST"}

            attempt = int(d.get("attempt", 1))
            max_attempts = int(d.get("maxAttempts", DEFAULT_MAX_ATTEMPTS))
            retryable = bool(error_obj.get("retryable", False))
            ts = now_ms()

            if retryable and attempt < max_attempts:
                backoff_sec = RETRY_BACKOFF_SECONDS[min(attempt - 1, len(RETRY_BACKOFF_SECONDS) - 1)]
                next_retry = ts + int(backoff_sec * 1000)
                new_status = "failed"
                media_state = "pending_analysis"
                analysis_status = "retrying"
            else:
                next_retry = None
                new_status = "dead_letter"
                media_state = "invalid" if not retryable else "analysis_failed"
                analysis_status = "dead_letter"

            transaction.update(
                job_ref,
                {
                    "status": new_status,
                    "nextRetryAt": next_retry,
                    "error": error_obj,
                    "updatedAtMs": ts,
                },
            )
            transaction.set(
                video_ref,
                {
                    "mediaState": media_state,
                    "analysisStatus": analysis_status,
                    "isPublic": False,
                    "safeError": error_obj,
                    "updatedAtMs": ts,
                },
                merge=True,
            )
            if new_status == "dead_letter":
                transaction.set(
                    req_ref,
                    {"status": "failed", "jobId": job_id, "updatedAtMs": ts},
                    merge=True,
                )
            return {"ok": True, "status": new_status, "attempt": attempt}

        return _fail_tx(tx)
