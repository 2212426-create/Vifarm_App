"""Firebase Admin SDK Adapter for ViFarm Copyright Worker (VF-AI-006).

Connects Python Worker directly to Firebase (Firestore + optional Firebase Storage)
using Application Default Credentials (ADC) or an external Service Account JSON key.
Keeps SQLite/disk strictly as a local feature-vector cache; Firestore is authoritative.
"""
from __future__ import annotations

import hashlib
import json
import os
import re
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
    CLOUDINARY_PLAYBACK_TRANSFORM,
    CLOUDINARY_THUMBNAIL_TRANSFORM,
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
from v2_config import (
    DEFAULT_PROCESSING_MODE,
    FIRESTORE_EVIDENCE_V2_COLLECTION,
    FIRESTORE_SYSTEM_CONFIG_COLLECTION,
    FIRESTORE_WORKER_CONFIG_DOC,
    V2_ALGORITHM_VERSION,
    V2_CONFIG_HASH,
    V2_REQUIRED_LIMITATIONS,
    VALID_PROCESSING_MODES,
    resolve_processing_mode,
)
from v2_matcher import FramePeakRetriever


def now_ms() -> int:
    return int(time.time() * 1000)


_CLOUDINARY_VIDEO_RE = re.compile(
    r"^(https?://res\.cloudinary\.com/[^/]+/video/upload/)(.+)$",
    re.IGNORECASE,
)


def classify_protected_source_error(exc: Exception) -> tuple[str, str]:
    """Classify protected_source indexing error into `unsupported` vs `indexing_failed`."""
    msg = str(exc).strip() or type(exc).__name__
    low = msg.lower()
    if "exceeds limit" in low or ("duration" in low and "exceed" in low) or ("file size" in low and "exceed" in low):
        return "unsupported", msg
    return "indexing_failed", f"{type(exc).__name__}: {msg}"


def build_cloudinary_delivery_urls(source_uri: str) -> dict[str, str]:
    """Derive non-destructive Cloudinary CDN playback & thumbnail URLs.

    Preserves ``sourceVideoUri`` untouched so exact SHA-256 and visual
    fingerprinting always operate on raw uploaded bytes. Non-Cloudinary URLs
    pass through unchanged with an empty ``thumbnailUrl``.
    """
    raw = str(source_uri or "").strip()
    if not raw:
        return {"sourceVideoUri": "", "playbackUrl": "", "thumbnailUrl": ""}

    match = _CLOUDINARY_VIDEO_RE.match(raw)
    if not match:
        return {"sourceVideoUri": raw, "playbackUrl": raw, "thumbnailUrl": ""}

    prefix, rest = match.group(1), match.group(2)
    # Strip any existing leading transformation segment so derivation is idempotent
    if "/" in rest:
        first_seg, tail = rest.split("/", 1)
        if not re.match(r"^v\d+$", first_seg) and (
            "," in first_seg
            or first_seg.startswith(("f_", "vc_", "q_", "so_", "br_", "h_", "w_", "c_"))
        ):
            rest = tail

    path_only = rest.split("?", 1)[0].split("#", 1)[0]
    if re.search(r"\.(mp4|mov|webm|mkv|avi|m4v)$", path_only, re.IGNORECASE):
        stem = path_only.rsplit(".", 1)[0]
    else:
        stem = path_only

    return {
        "sourceVideoUri": raw,
        "playbackUrl": f"{prefix}{CLOUDINARY_PLAYBACK_TRANSFORM}/{stem}.mp4",
        "thumbnailUrl": f"{prefix}{CLOUDINARY_THUMBNAIL_TRANSFORM}/{stem}.jpg",
    }


def evaluate_auto_hold(
    *,
    video_id: str,
    upload_author_id: str,
    upload_sha256: str,
    video_doc: dict[str, Any],
    enriched_candidates: list[dict[str, Any]],
    ref_lookup: dict[str, dict[str, Any]],
) -> dict[str, Any] | None:
    """WP1 Auto Hold eligibility: ONLY exact SHA-256 byte match vs active, verified, non-exempt protected_sources.

    Never auto-restricts on pHash or DINOv2 similarity alone, never claims legal
    ownership, and preserves same-owner and explicit Admin exemptions.
    """
    if bool(video_doc.get("copyrightExemptionGranted")):
        exempt_sha = str(video_doc.get("copyrightExemptionSha256") or "").strip()
        if not exempt_sha or exempt_sha == upload_sha256:
            return None

    for cand in enriched_candidates:
        if cand.get("exactByteMatch") is not True:
            continue
        if cand.get("sourceKind") != "dynamic_protected":
            continue
        src_id = str(cand.get("sourceVideoId") or "")
        ref = ref_lookup.get(src_id, {})
        if ref.get("rights_verified", True) is not True:
            continue
        if ref.get("allow_auto_hold", True) is not True:
            continue

        src_author_id = str(ref.get("author_id") or cand.get("sourceAuthorId") or "").strip()
        if (
            upload_author_id
            and src_author_id
            and upload_author_id == src_author_id
            and not bool(ref.get("block_same_owner_reupload", False))
        ):
            continue

        if upload_author_id and upload_author_id in (ref.get("exempt_author_ids") or ()):
            continue
        if video_id in (ref.get("exempt_video_ids") or ()):
            continue
        if upload_sha256 and upload_sha256 in (ref.get("exempt_sha256s") or ()):
            continue

        return cand
    return None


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
        if data.get("type") == "authorized_user":
            loaded, _ = google.auth.load_credentials_from_file(
                str(p), scopes=["https://www.googleapis.com/auth/cloud-platform"])
            quota = getattr(loaded, "quota_project_id", None)
            if quota and quota != project_id:
                raise ValueError("ADC quota project differs from the worker project")
            class AdcFileCredential(credentials.Base):
                def get_credential(self):
                    return loaded
            cred_obj = AdcFileCredential()
        else:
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
        warm_cloudinary: bool = False,
        reference_read_only: bool = False,
        allowed_video_ids: Any = None,
    ):
        self.project_id = project_id
        self.runtime_dir = Path(runtime_dir).resolve()
        if reference_read_only and db_client is None and not (self.runtime_dir / "coordinator.db").is_file():
            raise PipelineError("REFERENCE_GALLERY_INCOMPLETE", False, "reference_preflight",
                                "Existing verified runtime/coordinator.db is required; an empty gallery will not be created.")
        self.runtime_dir.mkdir(parents=True, exist_ok=True)
        self.cache_dir = self.runtime_dir / "firebase_cache"
        self.cache_dir.mkdir(parents=True, exist_ok=True)
        self.downloads_dir = self.cache_dir / "downloads"
        self.downloads_dir.mkdir(parents=True, exist_ok=True)
        self.blobs = PrivateBlobStore(self.cache_dir)
        self.gallery_index_version = gallery_index_version
        self.max_bytes = int(max_bytes)
        self.max_duration_seconds = float(max_duration_seconds)
        self.warm_cloudinary = bool(warm_cloudinary)
        self.reference_read_only = bool(reference_read_only)
        self.allowed_video_ids: frozenset[str] | None = (
            frozenset(str(x).strip() for x in allowed_video_ids if str(x).strip())
            if allowed_video_ids is not None
            else None
        )
        self.read_only_doctor: bool = False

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

        self._local_store = CoordinatorStore(self.runtime_dir, read_only=self.reference_read_only)
        self._gallery_cache: list[dict[str, Any]] | None = None
        self._dynamic_cache_stamp: tuple[tuple[str, int, int, str], ...] | None = None
        self._dynamic_cache_items: list[dict[str, Any]] = []
        self._dynamic_coverage_summary: dict[str, Any] = {
            "totalRegistered": 0,
            "indexed": 0,
            "unsupported": 0,
            "indexing_failed": 0,
            "registered": 0,
            "sources": [],
        }
        self._v2_retriever_stamp: tuple[tuple[str, str], ...] | None = None
        self._v2_retriever: FramePeakRetriever | None = None

    def get_v2_retriever(self, gallery_items: list[dict[str, Any]]) -> FramePeakRetriever:
        """Build or reuse cached FramePeakRetriever for the current reference snapshot."""
        stamp = tuple(
            sorted(
                (str(g["source_video_id"]), str(g.get("source_sha256") or ""))
                for g in gallery_items
            )
        )
        if self._v2_retriever is None or self._v2_retriever_stamp != stamp:
            self._v2_retriever = FramePeakRetriever(gallery_items)
            self._v2_retriever_stamp = stamp
        return self._v2_retriever

    def get_effective_processing_mode(
        self,
        local_mode: str = DEFAULT_PROCESSING_MODE,
    ) -> tuple[str, str]:
        """Resolve live processingMode (Firestore override -> env/CLI -> safe fallback).

        Allows instant zero-code rollback to `V1_ONLY` by setting
        `system_config/copyright_worker.processingMode = "V1_ONLY"` in Firestore.
        """
        try:
            snap = (
                self.db.collection(FIRESTORE_SYSTEM_CONFIG_COLLECTION)
                .document(FIRESTORE_WORKER_CONFIG_DOC)
                .get()
            )
            if snap.exists:
                data = snap.to_dict() or {}
                remote_raw = str(data.get("processingMode") or "").strip().upper()
                if remote_raw in VALID_PROCESSING_MODES:
                    return remote_raw, "firestore_system_config"
        except Exception:
            pass
        return resolve_processing_mode(local_mode, default="V1_ONLY"), "worker_env_or_cli"

    def is_video_allowed(self, video_id: str | None) -> bool:
        """Fail-closed Production Isolation Gate (WP2): exact videoId allowlist when set."""
        if self.allowed_video_ids is None:
            return True
        vid = str(video_id or "").strip()
        return bool(vid) and vid in self.allowed_video_ids

    def publish_worker_heartbeat(self, payload: dict[str, Any]) -> None:
        """Best-effort live worker status snapshot in Firestore for Admin Inspector."""
        if getattr(self, "read_only_doctor", False):
            return
        try:
            self.db.collection(FIRESTORE_SYSTEM_CONFIG_COLLECTION).document(
                "copyright_worker_status"
            ).set(payload, merge=True)
        except Exception:
            pass

    def check_health(self) -> dict[str, Any]:
        """Verify Firestore connectivity, project ID, and local Gallery v1.0 cache."""
        _ = list(self.db.collection("videos").limit(1).stream())
        gallery = self.load_frozen_gallery()
        if self.reference_read_only:
            connection = self._local_store._connect()
            try:
                snapshot = connection.execute(
                    "SELECT eligible_source_count, status, manifest_sha256 FROM gallery_snapshots WHERE index_version=?",
                    (self.gallery_index_version,),
                ).fetchone()
            finally:
                connection.close()
            if not snapshot or snapshot["status"] != "active" or not gallery or snapshot["eligible_source_count"] != len(gallery):
                raise PipelineError("REFERENCE_GALLERY_INCOMPLETE", False, "reference_preflight",
                                    "The complete locked gallery cache is required; no reduced reference set is allowed.")
            pinned = json.loads(Path(__file__).with_name("GALLERY_INDEX_REPORT.json").read_text(encoding="utf-8"))
            expected = {str(row["source_id"]): row["sha256"] for row in pinned["sources"]}
            actual = {str(row["source_video_id"]): row["source_sha256"] for row in gallery}
            if (pinned["index_version"] != self.gallery_index_version
                    or pinned["manifest_sha256"] != snapshot["manifest_sha256"]
                    or pinned["source_count_expected"] != len(gallery) or actual != expected):
                raise PipelineError("REFERENCE_GALLERY_PROVENANCE", False, "reference_preflight",
                                    "Gallery source identities, hashes or manifest differ from the locked report.")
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
            "v2AlgorithmVersion": V2_ALGORITHM_VERSION,
            "v2ConfigHash": V2_CONFIG_HASH,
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

    def cache_analyzed_asset(self, job: dict[str, Any], extracted: dict[str, Any]) -> None:
        """Keep this successfully committed query's features; no extra decoding/sync."""
        job_id = compute_job_id(job["videoId"], job["assetVersion"], PIPELINE_VERSION, job["analysisGeneration"])
        if job_id != job["jobId"] or extracted["pipeline_version"] != PIPELINE_VERSION:
            raise ValueError("Analyzed asset cache identity mismatch")
        artifacts = self.blobs.save_features(extracted["sha256"], extracted)
        phash = next(a for a in artifacts if a["kind"] == "phash")
        dino = next(a for a in artifacts if a["kind"] == "dinov2_cls")
        record = {"jobId": job_id, "videoId": job["videoId"], "assetVersion": job["assetVersion"],
                  "pipelineVersion": PIPELINE_VERSION, "sha256": extracted["sha256"],
                  "phashPath": phash["localPath"], "phashSha256": phash["sha256"],
                  "dinoPath": dino["localPath"], "dinoSha256": dino["sha256"]}
        directory = self.cache_dir / "analyzed_assets"
        directory.mkdir(parents=True, exist_ok=True)
        target = directory / f"{job_id}.json"
        temporary = target.with_suffix(".tmp")
        temporary.write_text(json.dumps(record), encoding="utf-8")
        temporary.replace(target)

    def _cached_analyzed_asset(self, vid: str, version: int, sha: str, video: dict[str, Any]) -> dict[str, Any] | None:
        job_id = compute_job_id(vid, version, PIPELINE_VERSION, int(video.get("analysisGeneration", 1)))
        if not sha or video.get("activeJobId") != job_id or video.get("analysisStatus") != "completed":
            return None
        try:
            record = json.loads((self.cache_dir / "analyzed_assets" / f"{job_id}.json").read_text(encoding="utf-8"))
            if (record.get("jobId") == job_id and record.get("videoId") == vid and
                    record.get("assetVersion") == version and record.get("sha256") == sha and
                    record.get("pipelineVersion") == PIPELINE_VERSION):
                return record
        except (OSError, ValueError):
            pass
        return None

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
            if not self.is_video_allowed(vid):
                continue
            v_snap = self.db.collection("videos").document(vid).get()
            if not v_snap.exists:
                if self.reference_read_only:
                    continue  # Same eligibility as normal sync, without revocation writes.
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
                if self.reference_read_only:
                    continue  # A replaced version is not a valid reference in either mode.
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
                    pdata.get("rightsVerified") is not False,
                    pdata.get("allowAutoHold") is not False,
                    bool(pdata.get("blockSameOwnerReupload", False)),
                    tuple(sorted(str(x) for x in (pdata.get("exemptAuthorIds") or []))),
                    tuple(sorted(str(x) for x in (pdata.get("exemptVideoIds") or []))),
                    tuple(sorted(str(x) for x in (pdata.get("exemptSha256s") or []))),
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
        coverage_sources: list[dict[str, Any]] = []
        counts = {"indexed": 0, "unsupported": 0, "indexing_failed": 0, "registered": 0}
        for vid, pdata, vdata in valid_entries:
            av = int(pdata.get("assetVersion", 1))
            sha = str(pdata.get("sha256") or vdata.get("sha256") or "")
            entry = cached_sources.get(vid)
            if not entry and self.reference_read_only:
                entry = self._cached_analyzed_asset(vid, av, sha, vdata)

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
                if self.reference_read_only:
                    raise PipelineError(
                        "REFERENCE_CACHE_REQUIRED", False, "reference_preflight",
                        f"Verified reference features required for {vid} v{av}; no source download or reference write was performed.",
                    )
                media_job = {
                    "videoId": vid,
                    "assetVersion": av,
                    "storageObject": pdata.get("storageObject") or vdata.get("storageObject") or "",
                    "storageBucket": pdata.get("storageBucket") or vdata.get("storageBucket") or self.init_info.storage_bucket,
                    "sourceVideoUri": pdata.get("sourceVideoUri") or vdata.get("sourceVideoUri") or "",
                    "videoUri": pdata.get("videoUri") or vdata.get("videoUri") or "",
                    "expectedSha256": sha or None,
                }
                local_media: Path | None = None
                try:
                    local_media = self.download_video_asset(media_job)
                    extracted = extract_features(
                        local_media,
                        model_loader,
                        expected_sha256=sha or None,
                        max_duration_seconds=self.max_duration_seconds,
                        max_bytes=self.max_bytes,
                    )
                except Exception as exc:
                    idx_status, idx_reason = classify_protected_source_error(exc)
                    counts[idx_status] = counts.get(idx_status, 0) + 1
                    coverage_sources.append({
                        "sourceVideoId": vid,
                        "assetVersion": av,
                        "indexingStatus": idx_status,
                        "protectedInMatcher": False,
                        "reason": idx_reason,
                    })
                    print(
                        f"[WARN] Protected source={vid} (assetVersion={av}) -> "
                        f"indexingStatus={idx_status} (isolated; other sources unaffected): {idx_reason}",
                        flush=True,
                    )
                    if not getattr(self, "read_only_doctor", False):
                        try:
                            self.db.collection("protected_sources").document(vid).set(
                                {
                                    "featureSyncStatus": idx_status,
                                    "indexingStatus": idx_status,
                                    "indexingReason": idx_reason,
                                    "protectedInMatcher": False,
                                    "maxSupportedDurationSeconds": self.max_duration_seconds,
                                    "indexingCheckedAtMs": now_ms(),
                                },
                                merge=True,
                            )
                        except Exception:
                            pass
                    continue
                finally:
                    if local_media is not None:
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
                if not getattr(self, "read_only_doctor", False):
                    self.db.collection("protected_sources").document(vid).set(
                        {
                            "featureSyncStatus": "synced",
                            "indexingStatus": "indexed",
                            "indexingReason": None,
                            "protectedInMatcher": True,
                            "maxSupportedDurationSeconds": self.max_duration_seconds,
                            "sha256": extracted["sha256"],
                            "durationSeconds": extracted["media"]["durationSeconds"],
                            "sampledFrameCount": extracted["media"]["sampledFrameCount"],
                            "pipelineVersion": PIPELINE_VERSION,
                            "indexVersion": DYNAMIC_INDEX_VERSION,
                            "syncedAtMs": now_ms(),
                            "indexingCheckedAtMs": now_ms(),
                        },
                        merge=True,
                    )

            counts["indexed"] += 1
            coverage_sources.append({
                "sourceVideoId": vid,
                "assetVersion": av,
                "indexingStatus": "indexed",
                "protectedInMatcher": True,
                "reason": "indexed_in_dynamic_matcher",
            })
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
                    "video_uri": vdata.get("sourceVideoUri") or vdata.get("videoUri") or entry.get("videoUri") or "",
                    "storage_object": vdata.get("storageObject") or entry.get("storageObject") or "",
                    "rights_verified": pdata.get("rightsVerified") is not False,
                    "allow_auto_hold": pdata.get("allowAutoHold") is not False,
                    "block_same_owner_reupload": bool(pdata.get("blockSameOwnerReupload", False)),
                    "exempt_author_ids": tuple(str(x) for x in (pdata.get("exemptAuthorIds") or [])),
                    "exempt_video_ids": tuple(str(x) for x in (pdata.get("exemptVideoIds") or [])),
                    "exempt_sha256s": tuple(str(x) for x in (pdata.get("exemptSha256s") or [])),
                    "features": feat,
                }
            )

        manifest["sources"] = cached_sources
        manifest["updatedAtIso"] = utc_iso()
        if not self.reference_read_only:
            self._save_dynamic_manifest(manifest)
        self._dynamic_cache_stamp = stamp
        self._dynamic_cache_items = items
        self._dynamic_coverage_summary = {
            "totalRegistered": len(valid_entries),
            "indexed": counts["indexed"],
            "unsupported": counts["unsupported"],
            "indexing_failed": counts["indexing_failed"],
            "registered": counts["registered"],
            "sources": coverage_sources,
        }
        return items

    def get_all_reference_items(self, model_loader: LockedDinov2Loader) -> list[dict[str, Any]]:
        frozen = self.load_frozen_gallery()
        dynamic = self.sync_dynamic_protected_sources(model_loader)
        return list(frozen) + list(dynamic)

    def enqueue_analysis_request(self, request_id: str) -> str:
        """Accept one real client request; never scan requests or pending videos."""
        if not re.fullmatch(r"[A-Za-z0-9_-]{1,250}", request_id):
            raise ValueError("Invalid analysis request ID")
        request_ref = self.db.collection("analysis_requests").document(request_id)
        request = request_ref.get()
        data = request.to_dict() or {}
        video_id = str(data.get("videoId") or "")
        av = data.get("assetVersion")
        if (not request.exists or data.get("status") not in ("requested", "queued")
                or not re.fullmatch(r"[A-Za-z0-9_-]{1,220}", video_id)
                or type(av) is not int or av < 1 or request_id != f"{video_id}_v{av}"):
            raise ValueError("Request is missing, stale or not eligible")
        video = self.db.collection("videos").document(video_id).get()
        vdata = video.to_dict() or {}
        if (not video.exists or vdata.get("assetVersion", 1) != av
                or not data.get("authorId") or data["authorId"] != vdata.get("authorId")
                or vdata.get("isPublic") is not False):
            raise ValueError("Request owner/version/publication does not match the video")
        job_id = self._ensure_job_for_video_doc(video_id, vdata, req_ref=request_ref, require_request=True)
        if not job_id:
            raise ValueError("Video is not eligible for analysis")
        return job_id

    def _ensure_job_for_video_doc(self, video_id: str, vdata: dict[str, Any], req_ref: Any = None,
                                  require_request: bool = False) -> str | None:
        raw_source_uri = str(vdata.get("sourceVideoUri") or vdata.get("videoUri") or "").strip()
        video_uri = str(vdata.get("videoUri") or raw_source_uri).strip()
        storage_obj = str(vdata.get("storageObject") or "").strip()
        if not raw_source_uri and not storage_obj:
            return None

        mod_status = str(vdata.get("moderationStatus") or "").strip().lower()
        if mod_status not in ("pending", "pending_review"):
            return None

        av = int(vdata.get("assetVersion", 1))
        ag = int(vdata.get("analysisGeneration", 1))
        job_id = compute_job_id(video_id, av, PIPELINE_VERSION, ag)
        job_ref = self.db.collection("analysis_jobs").document(job_id)
        video_ref = self.db.collection("videos").document(video_id)
        old_job_id = str(vdata.get("activeJobId") or "").strip()
        old_job_ref = (
            self.db.collection("analysis_jobs").document(old_job_id)
            if old_job_id and old_job_id != job_id
            else None
        )
        author_id = str(vdata.get("authorId") or "").strip()
        summary_ref = self.db.collection("video_summaries").document(video_id)
        public_ref = (
            self.db.collection("profiles").document(author_id).collection("public_videos").document(video_id)
            if author_id
            else None
        )

        delivery = build_cloudinary_delivery_urls(raw_source_uri)
        tx = self.db.transaction()

        @gcf.transactional
        def _create_tx(transaction: gcf.Transaction) -> bool:
            current_video = video_ref.get(transaction=transaction)
            current = current_video.to_dict() or {}
            fields = ("authorId", "assetVersion", "analysisGeneration", "sourceVideoUri",
                      "videoUri", "storageObject", "moderationStatus", "mediaState", "activeJobId", "isPublic")
            if not current_video.exists or any(current.get(k) != vdata.get(k) for k in fields):
                raise ValueError("Video changed before enqueue; read back before retrying")
            request = req_ref.get(transaction=transaction).to_dict() or {} if req_ref is not None else {}
            if req_ref is not None and require_request:
                if (request.get("videoId") != video_id or request.get("authorId") != author_id
                        or request.get("assetVersion") != av
                        or request.get("status") not in ("requested", "queued")):
                    raise ValueError("Analysis request changed before enqueue")
            j_snap = job_ref.get(transaction=transaction)
            old_snap = old_job_ref.get(transaction=transaction) if old_job_ref is not None else None
            if j_snap.exists:
                job = j_snap.to_dict() or {}
                if (job.get("videoId") != video_id or job.get("assetVersion") != av
                        or job.get("authorId") != author_id or job.get("pipelineVersion") != PIPELINE_VERSION):
                    raise ValueError("Existing job identity differs from this request")
                if require_request and job.get("status") in ("completed", "superseded", "dead_letter") and request.get("status") == "requested":
                    raise ValueError("Existing terminal job needs reconciliation; request was not changed")
                if req_ref is not None and (request.get("status") != "queued" or request.get("jobId") != job_id):
                    transaction.set(
                        req_ref,
                        {"status": "queued", "jobId": job_id, "updatedAtMs": now_ms()},
                        merge=True,
                    )
                return False

            ts = now_ms()
            if old_snap is not None and old_snap.exists:
                old_d = old_snap.to_dict() or {}
                if old_d.get("status") in ("queued", "failed", "processing"):
                    transaction.update(
                        old_job_ref,
                        {
                            "status": "superseded",
                            "updatedAtMs": ts,
                            "error": {
                                "code": "ASSET_VERSION_STALE",
                                "retryable": False,
                                "phase": "reconcile",
                                "safeMessage": f"Superseded by assetVersion {av}",
                            },
                        },
                    )

            transaction.set(
                job_ref,
                {
                    "jobId": job_id,
                    "videoId": video_id,
                    "authorId": author_id,
                    "authorUsername": str(vdata.get("username") or ""),
                    "title": str(vdata.get("title") or vdata.get("description") or ""),
                    "assetVersion": av,
                    "analysisGeneration": ag,
                    "pipelineVersion": PIPELINE_VERSION,
                    "referenceIndexVersion": self.gallery_index_version,
                    "dynamicIndexVersion": DYNAMIC_INDEX_VERSION,
                    "storageBucket": vdata.get("storageBucket") or self.init_info.storage_bucket,
                    "storageObject": storage_obj,
                    "sourceVideoUri": delivery["sourceVideoUri"],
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
            video_updates: dict[str, Any] = {
                "activeJobId": job_id,
                "analysisStatus": "queued",
                "mediaState": "pending_analysis",
                "isPublic": False,
                "updatedAtMs": ts,
            }
            if delivery["sourceVideoUri"]:
                video_updates["sourceVideoUri"] = delivery["sourceVideoUri"]
                video_updates["playbackUrl"] = delivery["playbackUrl"]
                if delivery["thumbnailUrl"]:
                    video_updates["thumbnailUrl"] = delivery["thumbnailUrl"]
            transaction.set(video_ref, video_updates, merge=True)
            transaction.delete(summary_ref)
            if public_ref is not None:
                transaction.delete(public_ref)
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
            if not vid or not self.is_video_allowed(vid):
                continue
            v_snap = self.db.collection("videos").document(vid).get()
            if not v_snap.exists:
                req_snap.reference.set({"status": "orphaned", "updatedAtMs": now_ms()}, merge=True)
                continue
            vdata = v_snap.to_dict() or {}
            req_av = int(rdata.get("assetVersion", 1))
            vid_av = int(vdata.get("assetVersion", 1))
            if req_av < vid_av:
                req_snap.reference.set({"status": "superseded", "updatedAtMs": now_ms()}, merge=True)
                continue
            seen_videos.add(vid)
            jid = self._ensure_job_for_video_doc(vid, vdata, req_ref=req_snap.reference)
            if jid:
                created += 1

        # 2. Missing-job recovery directly from videos collection (including assetVersion replacements)
        vid_snaps = list(
            self.db.collection("videos")
            .where(filter=gcf.FieldFilter("mediaState", "==", "pending_analysis"))
            .limit(50)
            .stream()
        )
        for v_snap in vid_snaps:
            if v_snap.id in seen_videos or not self.is_video_allowed(v_snap.id):
                continue
            vdata = v_snap.to_dict() or {}
            av = int(vdata.get("assetVersion", 1))
            ag = int(vdata.get("analysisGeneration", 1))
            expected_job_id = compute_job_id(v_snap.id, av, PIPELINE_VERSION, ag)
            if vdata.get("activeJobId") != expected_job_id:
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
            cand_dict = cand.to_dict() or {}
            if not self.is_video_allowed(cand_dict.get("videoId")):
                continue
            job_ref = cand.reference
            tx = self.db.transaction()
            claim_token = uuid.uuid4().hex

            @gcf.transactional
            def _claim_tx(transaction: gcf.Transaction) -> dict[str, Any] | None:
                snap = job_ref.get(transaction=transaction)
                if not snap.exists:
                    return None
                d = snap.to_dict() or {}
                if not self.is_video_allowed(d.get("videoId")):
                    return None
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
            if not self.is_video_allowed(d.get("videoId")):
                return {"ok": False, "code": "ISOLATION_ALLOWLIST_DENIED"}
            if (
                d.get("status") != "processing"
                or d.get("claimToken") != claim_token
                or int(d.get("leaseEpoch", 0)) != int(lease_epoch)
                or int(d.get("leaseExpiresAt") or 0) <= now_ms()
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
        # Always download raw original asset for SHA-256 & fingerprinting (never playbackUrl)
        video_uri = str(job.get("sourceVideoUri") or job.get("videoUri") or "").strip()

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
        processing_mode: str = "V1_ONLY",
        mode_source: str = "worker_env_or_cli",
        v2_out: dict[str, Any] | None = None,
        v2_error: dict[str, Any] | None = None,
    ) -> dict[str, Any]:
        t_commit0 = time.perf_counter()
        job_id = str(job["jobId"])
        video_id = str(job["videoId"])
        if not self.is_video_allowed(video_id):
            return {"ok": False, "code": "ISOLATION_ALLOWLIST_DENIED"}
        claim_token = str(job["claimToken"])
        lease_epoch = int(job["leaseEpoch"])
        av = int(job.get("assetVersion", 1))
        ag = int(job.get("analysisGeneration", 1))
        effective_mode = resolve_processing_mode(processing_mode, default="V1_ONLY")

        # Enrich V1 candidates with source author/title/videoUri for Admin Web side-by-side comparison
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
        evidence_v2_ref = (
            self.db.collection(FIRESTORE_EVIDENCE_V2_COLLECTION).document(job_id)
            if effective_mode in ("V2_SHADOW", "V2_ASSISTED_REVIEW")
            else None
        )

        # Build compact versioned V2 Evidence document (NO 384-D embeddings stored in Firestore)
        evidence_v2_payload: dict[str, Any] | None = None
        if evidence_v2_ref is not None:
            v2_enriched_sources: list[dict[str, Any]] = []
            if v2_out is not None:
                for c2 in v2_out.get("candidates", []):
                    sid2 = str(c2["reference_video_id"])
                    ref2 = ref_lookup.get(sid2, {})
                    raw_ref_uri = str(ref2.get("video_uri") or "")
                    ref_delivery = build_cloudinary_delivery_urls(raw_ref_uri) if raw_ref_uri else {"playbackUrl": "", "sourceVideoUri": ""}
                    ref_feat2 = ref2.get("features") or {}
                    item2 = dict(c2)
                    item2["sourceAuthorId"] = ref2.get("author_id") or ref2.get("author") or ""
                    item2["sourceUsername"] = ref2.get("author_username") or ref2.get("author") or sid2
                    item2["sourceTitle"] = ref2.get("title") or ref2.get("category") or sid2
                    item2["sourceVideoUri"] = raw_ref_uri
                    item2["sourcePlaybackUrl"] = ref_delivery.get("playbackUrl") or raw_ref_uri
                    item2["sourceStorageObject"] = ref2.get("storage_object") or ""
                    item2["sourceDurationSeconds"] = round(float(ref_feat2.get("duration") or 0.0), 4)
                    item2["rightsVerified"] = bool(ref2.get("rights_verified", False)) if ref2.get("source_kind") == "dynamic_protected" else False
                    item2["protectionStatus"] = "active" if ref2.get("source_kind") == "dynamic_protected" else "gallery_reference"
                    v2_enriched_sources.append(item2)

            v2_top = v2_enriched_sources[0] if v2_enriched_sources else None
            v2_top_score = float(v2_top["scores"]["combined"]) if v2_top else 0.0
            v2_top_method = v2_top["matchedBy"][0] if (v2_top and v2_top.get("matchedBy")) else None
            v2_status = "completed" if (v2_out is not None and v2_error is None) else "error"
            v2_timings = (v2_out or {}).get("timingsMs") or {}
            v1_ids = sorted(str(c["sourceVideoId"]) for c in enriched_candidates)
            v2_ids = sorted(str(c["reference_video_id"]) for c in v2_enriched_sources)

            evidence_v2_payload = {
                "evidenceId": job_id,
                "analysisRequestId": f"{video_id}_v{av}",
                "jobId": job_id,
                "videoId": video_id,
                "authorId": str(job.get("authorId") or ""),
                "assetVersion": av,
                "analysisGeneration": ag,
                "algorithmVersion": V2_ALGORITHM_VERSION,
                "configHash": V2_CONFIG_HASH,
                "processingMode": effective_mode,
                "modeSource": mode_source,
                "analysisStatus": v2_status,
                "reviewSignal": "candidate_only",
                "policyNotice": "Similarity score is a technical matching signal only and NOT a legal probability of copyright infringement.",
                "queryDurationSeconds": round(float(extracted["media"]["durationSeconds"]), 4),
                "querySampledFrames": int(extracted["media"]["sampledFrameCount"]),
                "candidateSources": v2_enriched_sources,
                "candidateCount": len(v2_enriched_sources),
                "segmentCount": int((v2_out or {}).get("segmentCount", 0)),
                "highestScore": round(v2_top_score, 6),
                "highestMethod": v2_top_method,
                "conclusion": (v2_out or {}).get("conclusion", "v2_error" if v2_error else "no_match_above_threshold"),
                "retrievalMeta": {
                    "method": (v2_out or {}).get("retrievalMethod", "frame_peak_top2_local_aware_plus_exact_sha256"),
                    "topK": int((v2_out or {}).get("retrievalTopK", 15)),
                    "eligibleSourceCount": len(gallery_items),
                    "retrievedCandidateCount": int((v2_out or {}).get("retrievedCandidateCount", 0)),
                    "filteredPhashOnlyCount": int((v2_out or {}).get("filteredPhashOnlyCount", 0)),
                },
                "v1Comparison": {
                    "v1Conclusion": conclusion,
                    "v1CandidateCount": len(enriched_candidates),
                    "v1CandidateIds": v1_ids,
                    "v2CandidateIds": v2_ids,
                    "disagreement": v1_ids != v2_ids,
                },
                "processingLatency": {
                    "downloadMs": round(download_ms, 3),
                    "hashMs": extracted["timings_ms"]["hash"],
                    "extractionMs": extracted["timings_ms"]["decodeAndFeatures"],
                    "retrievalMs": float(v2_timings.get("retrieval", 0.0)),
                    "matchingMs": float(v2_timings.get("matching", 0.0)),
                    "localizationMs": float(v2_timings.get("localization", 0.0)),
                    "totalV2Ms": float(v2_timings.get("totalV2", 0.0)),
                    "totalWorkerMs": round(total_ms, 3),
                },
                "limitations": list(V2_REQUIRED_LIMITATIONS),
                "error": v2_error,
                "createdAt": iso,
                "createdAtMs": ts,
                "createdAtIso": iso,
            }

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
            "processingMode": effective_mode,
            "evidenceV2Id": job_id if evidence_v2_payload is not None else None,
            "v2AlgorithmVersion": V2_ALGORITHM_VERSION if evidence_v2_payload is not None else None,
            "v2ConfigHash": V2_CONFIG_HASH if evidence_v2_payload is not None else None,
            "v2AnalysisStatus": evidence_v2_payload["analysisStatus"] if evidence_v2_payload is not None else "skipped_v1_only",
            "v2CandidateCount": evidence_v2_payload["candidateCount"] if evidence_v2_payload is not None else 0,
            "v2SegmentCount": evidence_v2_payload["segmentCount"] if evidence_v2_payload is not None else 0,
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
            v_snap = video_ref.get(transaction=transaction)
            q_snap = queue_ref.get(transaction=transaction)

            if not j_snap.exists:
                return {"ok": False, "code": "JOB_NOT_FOUND"}
            jd = j_snap.to_dict() or {}
            if (
                jd.get("status") != "processing"
                or jd.get("claimToken") != claim_token
                or int(jd.get("leaseEpoch", 0)) != lease_epoch
                or int(jd.get("leaseExpiresAt") or 0) <= now_ms()
            ):
                return {"ok": False, "code": "LEASE_LOST"}

            if not v_snap.exists:
                transaction.update(
                    job_ref,
                    {
                        "status": "superseded",
                        "updatedAtMs": ts,
                        "error": {
                            "code": "ASSET_NOT_FOUND",
                            "retryable": False,
                            "phase": "commit",
                            "safeMessage": "Video document no longer exists",
                        },
                    },
                )
                return {"ok": False, "code": "ASSET_NOT_FOUND"}

            vd = v_snap.to_dict() or {}
            if int(vd.get("assetVersion", 1)) != av:
                transaction.update(
                    job_ref,
                    {
                        "status": "superseded",
                        "updatedAtMs": ts,
                        "error": {
                            "code": "ASSET_VERSION_STALE",
                            "retryable": False,
                            "phase": "commit",
                            "safeMessage": f"Asset version {av} superseded by {vd.get('assetVersion')}",
                        },
                    },
                )
                return {"ok": False, "code": "ASSET_VERSION_STALE"}

            if int(vd.get("analysisGeneration", 1)) != ag:
                transaction.update(
                    job_ref,
                    {
                        "status": "superseded",
                        "updatedAtMs": ts,
                        "error": {
                            "code": "ANALYSIS_SUPERSEDED",
                            "retryable": False,
                            "phase": "commit",
                            "safeMessage": f"Analysis generation {ag} superseded by {vd.get('analysisGeneration')}",
                        },
                    },
                )
                return {"ok": False, "code": "ANALYSIS_SUPERSEDED"}

            qd = (q_snap.to_dict() or {}) if q_snap.exists else {}
            author_id = str(vd.get("authorId") or job.get("authorId") or "").strip()
            raw_source_uri = str(
                vd.get("sourceVideoUri")
                or vd.get("videoUri")
                or job.get("sourceVideoUri")
                or job.get("videoUri")
                or ""
            ).strip()
            delivery = build_cloudinary_delivery_urls(raw_source_uri)

            prev_mod = str(vd.get("moderationStatus") or "pending_review").strip().lower()
            if prev_mod == "pending":
                prev_mod = "pending_review"

            auto_hold_cand: dict[str, Any] | None = None
            if prev_mod not in ("approved", "rejected"):
                auto_hold_cand = evaluate_auto_hold(
                    video_id=video_id,
                    upload_author_id=author_id,
                    upload_sha256=extracted["sha256"],
                    video_doc=vd,
                    enriched_candidates=enriched_candidates,
                    ref_lookup=ref_lookup,
                )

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
            if evidence_v2_ref is not None and evidence_v2_payload is not None:
                transaction.set(evidence_v2_ref, evidence_v2_payload)
            transaction.set(
                fp_ref,
                {
                    "videoId": video_id,
                    "authorId": author_id,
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

            prot_req = bool(
                vd.get("copyrightProtectionRequested") or vd.get("isCopyrightProtected")
            )
            curr_prot_status = str(
                vd.get("copyrightProtectionStatus")
                or ("pending_approval" if prot_req else "none")
            )

            video_updates: dict[str, Any] = {
                "activeJobId": job_id,
                "mediaState": "validated",
                "analysisStatus": "completed",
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
            }
            if delivery["sourceVideoUri"]:
                video_updates["sourceVideoUri"] = delivery["sourceVideoUri"]
                video_updates["playbackUrl"] = delivery["playbackUrl"]
            if delivery["thumbnailUrl"]:
                video_updates["thumbnailUrl"] = delivery["thumbnailUrl"]

            queue_updates: dict[str, Any] = {
                "videoId": video_id,
                "jobId": job_id,
                "authorId": author_id,
                "authorUsername": str(vd.get("username") or job.get("authorUsername") or ""),
                "title": str(vd.get("title") or vd.get("description") or job.get("title") or ""),
                "description": str(vd.get("description") or ""),
                "videoUri": str(vd.get("videoUri") or job.get("videoUri") or ""),
                "sourceVideoUri": delivery["sourceVideoUri"],
                "playbackUrl": delivery["playbackUrl"],
                "thumbnailUrl": delivery["thumbnailUrl"],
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
                "processingMode": effective_mode,
                "v2EvidenceId": job_id if evidence_v2_payload is not None else None,
                "v2AssetVersion": av if evidence_v2_payload is not None else None,
                "v2AlgorithmVersion": V2_ALGORITHM_VERSION if evidence_v2_payload is not None else None,
                "v2ConfigHash": V2_CONFIG_HASH if evidence_v2_payload is not None else None,
                "v2ProcessingMode": effective_mode,
                "v2AnalysisStatus": evidence_v2_payload["analysisStatus"] if evidence_v2_payload is not None else "skipped_v1_only",
                "v2CandidateCount": evidence_v2_payload["candidateCount"] if evidence_v2_payload is not None else 0,
                "v2SegmentCount": evidence_v2_payload["segmentCount"] if evidence_v2_payload is not None else 0,
                "v2TopScore": evidence_v2_payload["highestScore"] if evidence_v2_payload is not None else 0.0,
                "v2AssistedReviewEnabled": effective_mode == "V2_ASSISTED_REVIEW",
                "v2UpdatedAtMs": ts if evidence_v2_payload is not None else None,
                "createdAtMs": int(qd.get("createdAtMs") or ts),
                "updatedAtMs": ts,
            }

            if auto_hold_cand is not None:
                curr_mod = "copyright_restricted"
                curr_public = False
                src_id = str(auto_hold_cand["sourceVideoId"])
                src_author_id = str(auto_hold_cand.get("sourceAuthorId") or "")
                src_title = str(auto_hold_cand.get("sourceTitle") or src_id)
                auto_reason = (
                    f"Video trùng khớp chính xác từng byte (SHA-256) với nội dung đang được bảo vệ ({src_title}). "
                    "Video tạm thời bị hạn chế công khai để chờ xác minh quyền sử dụng hoặc thay thế video mới. "
                    "Lưu ý: trùng khớp SHA-256 không phải bằng chứng sở hữu pháp lý."
                )
                curr_appeal_status = str(vd.get("appealStatus") or "none")
                if curr_appeal_status not in ("none", "pending", "approved", "rejected"):
                    curr_appeal_status = "none"

                video_updates.update(
                    {
                        "moderationStatus": curr_mod,
                        "isPublic": False,
                        "decisionSource": "backend_auto_hold",
                        "autoDecisionReason": auto_reason,
                        "restrictedAtMs": ts,
                        "rejectedReason": auto_reason,
                        "autoMatchedSourceVideoId": src_id,
                        "autoMatchedSourceAuthorId": src_author_id,
                        "autoMatchedSourceTitle": src_title,
                        "autoMatchedSha256": extracted["sha256"],
                        "appealStatus": curr_appeal_status,
                    }
                )
                queue_updates.update(
                    {
                        "status": "copyright_restricted",
                        "moderationStatus": curr_mod,
                        "isPublic": False,
                        "decisionSource": "backend_auto_hold",
                        "autoDecisionReason": auto_reason,
                        "restrictedAtMs": ts,
                        "autoMatchedSourceVideoId": src_id,
                        "autoMatchedSourceTitle": src_title,
                    }
                )

                log_id = f"auto_hold_{video_id}_v{av}_{ts}"
                log_ref = self.db.collection("moderation_audit_logs").document(log_id)
                transaction.set(
                    log_ref,
                    {
                        "logId": log_id,
                        "videoId": video_id,
                        "appealId": None,
                        "assetVersion": av,
                        "action": "AUTO_HOLD_COPYRIGHT_RESTRICTED",
                        "actorType": "system_worker",
                        "actorUid": "backend_worker",
                        "actorLabel": "Copyright Worker (backend_auto_hold)",
                        "previousStatus": prev_mod,
                        "newStatus": curr_mod,
                        "reason": auto_reason,
                        "details": {
                            "decisionSource": "backend_auto_hold",
                            "matchedSourceVideoId": src_id,
                            "matchedSourceAuthorId": src_author_id,
                            "matchedSourceTitle": src_title,
                            "sha256": extracted["sha256"],
                            "jobId": job_id,
                        },
                        "createdAtMs": ts,
                    },
                )
            else:
                # Never auto-approve/reject or auto-restrict on pHash/DINOv2 similarity alone
                if prev_mod in ("approved", "rejected"):
                    curr_mod = prev_mod
                    curr_public = bool(vd.get("isPublic", False)) and curr_mod == "approved"
                else:
                    curr_mod = "pending_review"
                    curr_public = False

                video_updates.update(
                    {
                        "moderationStatus": curr_mod,
                        "isPublic": curr_public,
                        "decisionSource": None,
                        "autoDecisionReason": None,
                        "restrictedAtMs": None,
                        "autoMatchedSourceVideoId": None,
                        "autoMatchedSourceAuthorId": None,
                        "autoMatchedSourceTitle": None,
                        "autoMatchedSha256": None,
                    }
                )
                if prev_mod == "copyright_restricted":
                    video_updates["rejectedReason"] = ""

                q_status = "pending"
                if qd.get("assetVersion") == av and qd.get("status") in ("approved", "rejected"):
                    q_status = str(qd.get("status"))
                queue_updates.update(
                    {
                        "status": q_status,
                        "moderationStatus": curr_mod,
                        "isPublic": curr_public,
                    }
                )
                if q_status == "pending":
                    queue_updates.update(
                        {
                            "decisionSource": None,
                            "autoDecisionReason": None,
                            "restrictedAtMs": None,
                            "autoMatchedSourceVideoId": None,
                            "autoMatchedSourceTitle": None,
                        }
                    )

            transaction.set(video_ref, video_updates, merge=True)
            transaction.set(queue_ref, queue_updates, merge=True)
            transaction.set(
                req_ref,
                {"status": "completed", "jobId": job_id, "updatedAtMs": ts},
                merge=True,
            )

            if curr_mod != "approved":
                transaction.delete(self.db.collection("video_summaries").document(video_id))
                if author_id:
                    transaction.delete(
                        self.db.collection("profiles")
                        .document(author_id)
                        .collection("public_videos")
                        .document(video_id)
                    )

            return {
                "ok": True,
                "conclusion": conclusion,
                "candidateCount": len(enriched_candidates),
                "moderationStatus": curr_mod,
                "autoHoldTriggered": auto_hold_cand is not None,
                "delivery": delivery,
            }

        res = _commit_tx(tx)
        res["firestoreCommitMs"] = round((time.perf_counter() - t_commit0) * 1000.0, 3)
        res["resultPayload"] = result_payload
        res["evidenceV2Payload"] = evidence_v2_payload
        res["processingMode"] = effective_mode

        if (
            res.get("ok")
            and self.warm_cloudinary
            and not res.get("autoHoldTriggered")
        ):
            delivery = res.get("delivery") or {}
            pb_url = str(delivery.get("playbackUrl") or "")
            th_url = str(delivery.get("thumbnailUrl") or "")
            if pb_url and pb_url != delivery.get("sourceVideoUri") and "res.cloudinary.com" in pb_url:
                try:
                    requests.get(pb_url, headers={"Range": "bytes=0-1023"}, timeout=(3, 10))
                except Exception:
                    pass
            if th_url and "res.cloudinary.com" in th_url:
                try:
                    requests.head(th_url, timeout=(3, 8))
                except Exception:
                    pass

        return res

    def commit_failure(
        self,
        *,
        job: dict[str, Any],
        error_obj: dict[str, Any],
    ) -> dict[str, Any]:
        job_id = str(job["jobId"])
        video_id = str(job["videoId"])
        if not self.is_video_allowed(video_id):
            return {"ok": False, "code": "ISOLATION_ALLOWLIST_DENIED"}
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
            if not self.is_video_allowed(d.get("videoId")):
                return {"ok": False, "code": "ISOLATION_ALLOWLIST_DENIED"}
            if (
                d.get("status") != "processing"
                or d.get("claimToken") != claim_token
                or int(d.get("leaseEpoch", 0)) != lease_epoch
                or int(d.get("leaseExpiresAt") or 0) <= now_ms()
            ):
                return {"ok": False, "code": "LEASE_LOST"}

            # A failure must never invalidate a replacement upload/generation.
            video_snap = video_ref.get(transaction=transaction)
            vd = video_snap.to_dict() or {} if video_snap.exists else {}
            code = (
                "ASSET_NOT_FOUND" if not video_snap.exists or vd.get("mediaState") == "deleted"
                else "ASSET_VERSION_STALE" if int(vd.get("assetVersion", 1)) != av
                else "ANALYSIS_SUPERSEDED" if int(vd.get("analysisGeneration", 1)) != int(job.get("analysisGeneration", 1)) or vd.get("activeJobId") != job_id
                else None
            )
            if code:
                transaction.update(job_ref, {"status": "superseded", "updatedAtMs": now_ms()})
                return {"ok": False, "code": code}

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
