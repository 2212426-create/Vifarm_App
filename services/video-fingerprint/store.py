"""ACID SQLite Coordinator, Private Feature Blob Store, Gallery Index & Moderation State."""
from __future__ import annotations

import base64
import hashlib
import hmac
import json
import sqlite3
import time
import uuid
from datetime import datetime, timezone
from pathlib import Path
from typing import Any

import numpy as np

from config import (
    DEFAULT_AUTH_SECRET,
    DEFAULT_MAX_ATTEMPTS,
    DEFAULT_RUNTIME_DIR,
    DEFAULT_TOKEN_TTL_SECONDS,
    DINOV2_FORMAT_VERSION,
    DINOV2_PREPROCESSING_ID,
    DINOV2_REVISION,
    DINOV2_WEIGHTS_SHA256,
    DYNAMIC_INDEX_VERSION,
    PHASH_VERSION,
    PIPELINE_VERSION,
    REQUIRED_LIMITATIONS,
    RETRY_BACKOFF_SECONDS,
)


def _hash_password(password: str, salt_hex: str) -> str:
    dk = hashlib.pbkdf2_hmac("sha256", password.encode("utf-8"), bytes.fromhex(salt_hex), 120_000)
    return dk.hex()


def utc_iso(epoch: float | None = None) -> str:
    dt = datetime.fromtimestamp(epoch if epoch is not None else time.time(), tz=timezone.utc)
    return dt.strftime("%Y-%m-%dT%H:%M:%S.%fZ")


def compute_job_id(
    video_id: str,
    asset_version: int,
    pipeline_version: str,
    analysis_generation: int,
) -> str:
    payload = json.dumps(
        [str(video_id), int(asset_version), str(pipeline_version), int(analysis_generation)],
        separators=(",", ":"),
        ensure_ascii=False,
    )
    return hashlib.sha256(payload.encode("utf-8")).hexdigest()


def _sha256_bytes(data: bytes) -> str:
    return hashlib.sha256(data).hexdigest()


class PrivateBlobStore:
    """Private content-addressed storage for pHash & DINOv2 embeddings (never directly client-readable)."""

    def __init__(self, runtime_dir: Path | str, *, create: bool = True):
        self.root = Path(runtime_dir).resolve()
        self.blobs_dir = self.root / "blobs"
        self.phash_dir = self.blobs_dir / "phash"
        self.dino_dir = self.blobs_dir / "dinov2"
        if create:
            self.phash_dir.mkdir(parents=True, exist_ok=True)
            self.dino_dir.mkdir(parents=True, exist_ok=True)

    def _atomic_write(self, dest: Path, data: bytes) -> str:
        dest.parent.mkdir(parents=True, exist_ok=True)
        tmp = dest.with_suffix(dest.suffix + f".tmp.{uuid.uuid4().hex[:8]}")
        tmp.write_bytes(data)
        tmp.replace(dest)
        return _sha256_bytes(dest.read_bytes())

    def save_features(self, video_sha256: str, extracted: dict[str, Any]) -> list[dict[str, Any]]:
        """Persist private pHash JSON and float32 DINOv2 NPY blobs with SHA-256 checksums."""
        pv = extracted["pipeline_version"]
        phash_payload = {
            "version": extracted["phash"]["version"],
            "sha256": video_sha256,
            "duration": extracted["media"]["durationSeconds"],
            "sample_fps": extracted["media"]["sampleFps"],
            "times": extracted["times"],
            "hashes": extracted["phash"]["hashes"],
            "mirrored_hashes": extracted["phash"]["mirrored_hashes"],
        }
        phash_bytes = json.dumps(phash_payload, ensure_ascii=False, separators=(",", ":")).encode("utf-8")
        phash_path = self.phash_dir / f"{video_sha256}-{pv}.json"
        phash_sha = self._atomic_write(phash_path, phash_bytes)

        emb = np.asarray(extracted["dinov2"]["embeddings"], dtype=np.float32)
        dino_npy_path = self.dino_dir / f"{video_sha256}-{pv}.npy"
        tmp_npy = dino_npy_path.with_suffix(f".tmp.{uuid.uuid4().hex[:8]}.npy")
        with tmp_npy.open("wb") as f:
            np.save(f, emb, allow_pickle=False)
        tmp_npy.replace(dino_npy_path)
        dino_sha = _sha256_bytes(dino_npy_path.read_bytes())

        dino_meta = {
            "version": DINOV2_FORMAT_VERSION,
            "revision": DINOV2_REVISION,
            "weights_sha256": DINOV2_WEIGHTS_SHA256,
            "preprocessing": DINOV2_PREPROCESSING_ID,
            "sha256": video_sha256,
            "duration": extracted["media"]["durationSeconds"],
            "sample_fps": extracted["media"]["sampleFps"],
            "times": extracted["times"],
            "shape": list(emb.shape),
            "dtype": "float32",
            "npy_sha256": dino_sha,
        }
        dino_meta_path = self.dino_dir / f"{video_sha256}-{pv}.meta.json"
        self._atomic_write(
            dino_meta_path,
            json.dumps(dino_meta, ensure_ascii=False, separators=(",", ":")).encode("utf-8"),
        )

        return [
            {
                "kind": "phash",
                "uri": f"private://blobs/phash/{phash_path.name}",
                "localPath": str(phash_path),
                "sha256": phash_sha,
                "sizeBytes": phash_path.stat().st_size,
                "shape": [len(extracted["phash"]["hashes"])],
                "dtype": "hex63_pair",
                "formatVersion": PHASH_VERSION,
                "pipelineVersion": pv,
            },
            {
                "kind": "dinov2_cls",
                "uri": f"private://blobs/dinov2/{dino_npy_path.name}",
                "localPath": str(dino_npy_path),
                "sha256": dino_sha,
                "sizeBytes": dino_npy_path.stat().st_size,
                "shape": list(emb.shape),
                "dtype": "float32",
                "formatVersion": DINOV2_FORMAT_VERSION,
                "modelRevision": DINOV2_REVISION,
                "weightsSha256": DINOV2_WEIGHTS_SHA256,
                "preprocessingId": DINOV2_PREPROCESSING_ID,
                "pipelineVersion": pv,
            },
        ]

    def load_feature_pair(
        self,
        phash_path: str | Path,
        dino_npy_path: str | Path,
        expected_phash_sha: str | None = None,
        expected_dino_sha: str | None = None,
    ) -> dict[str, Any]:
        p_path = Path(phash_path)
        d_path = Path(dino_npy_path)
        p_raw = p_path.read_bytes()
        if expected_phash_sha and _sha256_bytes(p_raw) != expected_phash_sha:
            raise ValueError(f"pHash blob checksum mismatch: {p_path}")
        d_raw = d_path.read_bytes()
        if expected_dino_sha and _sha256_bytes(d_raw) != expected_dino_sha:
            raise ValueError(f"DINOv2 blob checksum mismatch: {d_path}")

        pdata = json.loads(p_raw.decode("utf-8"))
        with d_path.open("rb") as f:
            emb = np.load(f, allow_pickle=False)
        return {
            "sha256": pdata["sha256"],
            "duration": float(pdata["duration"]),
            "sample_fps": float(pdata["sample_fps"]),
            "times": pdata["times"],
            "hashes": pdata["hashes"],
            "mirrored_hashes": pdata["mirrored_hashes"],
            "embeddings": emb,
        }


class CoordinatorStore:
    """SQLite WAL ACID coordinator for videos, gallery_index, analysis_jobs, results & admin queue."""

    def __init__(self, runtime_dir: Path | str = DEFAULT_RUNTIME_DIR, db_path: Path | str | None = None,
                 *, read_only: bool = False):
        self.runtime_dir = Path(runtime_dir).resolve()
        self.read_only = read_only
        if not read_only:
            self.runtime_dir.mkdir(parents=True, exist_ok=True)
        self.storage_root = self.runtime_dir / "storage"
        if not read_only:
            self.storage_root.mkdir(parents=True, exist_ok=True)
        self.db_path = Path(db_path).resolve() if db_path else (self.runtime_dir / "coordinator.db")
        self.blobs = PrivateBlobStore(self.runtime_dir, create=not read_only)
        if not read_only:
            self._init_db()

    def _connect(self) -> sqlite3.Connection:
        if self.read_only:
            conn = sqlite3.connect(self.db_path.as_uri() + "?mode=ro", uri=True, timeout=30.0)
            conn.row_factory = sqlite3.Row
            return conn
        conn = sqlite3.connect(str(self.db_path), timeout=30.0, isolation_level=None)
        conn.row_factory = sqlite3.Row
        conn.execute("PRAGMA journal_mode=WAL")
        conn.execute("PRAGMA synchronous=NORMAL")
        conn.execute("PRAGMA foreign_keys=ON")
        return conn

    def _init_db(self) -> None:
        conn = self._connect()
        try:
            conn.executescript(
                """
                CREATE TABLE IF NOT EXISTS videos (
                    video_id TEXT PRIMARY KEY,
                    author_id TEXT NOT NULL,
                    title TEXT DEFAULT '',
                    storage_object TEXT NOT NULL,
                    object_generation TEXT NOT NULL,
                    asset_version INTEGER NOT NULL DEFAULT 1,
                    analysis_generation INTEGER NOT NULL DEFAULT 1,
                    active_job_id TEXT,
                    expected_sha256 TEXT,
                    media_state TEXT NOT NULL DEFAULT 'uploaded',
                    moderation_status TEXT NOT NULL DEFAULT 'pending_review',
                    is_public INTEGER NOT NULL DEFAULT 0,
                    analysis_summary_json TEXT,
                    reviewed_by TEXT,
                    review_note TEXT,
                    created_at TEXT NOT NULL,
                    updated_at TEXT NOT NULL
                );

                CREATE TABLE IF NOT EXISTS public_videos (
                    video_id TEXT PRIMARY KEY,
                    author_id TEXT NOT NULL,
                    title TEXT DEFAULT '',
                    storage_object TEXT NOT NULL,
                    published_at TEXT NOT NULL,
                    FOREIGN KEY(video_id) REFERENCES videos(video_id)
                );

                CREATE TABLE IF NOT EXISTS gallery_snapshots (
                    index_version TEXT PRIMARY KEY,
                    manifest_sha256 TEXT NOT NULL,
                    eligible_source_count INTEGER NOT NULL,
                    policy_version TEXT NOT NULL,
                    status TEXT NOT NULL DEFAULT 'active',
                    created_at TEXT NOT NULL
                );

                CREATE TABLE IF NOT EXISTS gallery_index (
                    id INTEGER PRIMARY KEY AUTOINCREMENT,
                    index_version TEXT NOT NULL,
                    source_video_id TEXT NOT NULL,
                    source_asset_version INTEGER NOT NULL DEFAULT 1,
                    source_sha256 TEXT NOT NULL,
                    label TEXT NOT NULL,
                    category TEXT,
                    author TEXT,
                    license TEXT,
                    duration_seconds REAL NOT NULL,
                    sampled_frame_count INTEGER NOT NULL,
                    pipeline_version TEXT NOT NULL,
                    reference_feature_version TEXT NOT NULL,
                    phash_blob_uri TEXT NOT NULL,
                    phash_blob_path TEXT NOT NULL,
                    phash_blob_sha256 TEXT NOT NULL,
                    dino_blob_uri TEXT NOT NULL,
                    dino_blob_path TEXT NOT NULL,
                    dino_blob_sha256 TEXT NOT NULL,
                    status TEXT NOT NULL DEFAULT 'active',
                    created_at TEXT NOT NULL,
                    UNIQUE(index_version, source_video_id, source_asset_version)
                );

                CREATE TABLE IF NOT EXISTS analysis_jobs (
                    job_id TEXT PRIMARY KEY,
                    video_id TEXT NOT NULL,
                    asset_version INTEGER NOT NULL,
                    analysis_generation INTEGER NOT NULL,
                    pipeline_version TEXT NOT NULL,
                    reference_index_version TEXT NOT NULL,
                    storage_object TEXT NOT NULL,
                    object_generation TEXT NOT NULL,
                    expected_sha256 TEXT,
                    max_duration_seconds REAL NOT NULL DEFAULT 90.0,
                    status TEXT NOT NULL DEFAULT 'queued',
                    attempt INTEGER NOT NULL DEFAULT 0,
                    max_attempts INTEGER NOT NULL DEFAULT 3,
                    claim_token TEXT,
                    lease_epoch INTEGER NOT NULL DEFAULT 0,
                    lease_expires_at REAL,
                    next_attempt_at REAL,
                    worker_id TEXT,
                    last_committed_claim_token TEXT,
                    last_error_json TEXT,
                    created_at TEXT NOT NULL,
                    updated_at TEXT NOT NULL
                );

                CREATE TABLE IF NOT EXISTS analysis_results (
                    result_id TEXT PRIMARY KEY,
                    job_id TEXT NOT NULL UNIQUE,
                    video_id TEXT NOT NULL,
                    asset_version INTEGER NOT NULL,
                    analysis_generation INTEGER NOT NULL,
                    pipeline_version TEXT NOT NULL,
                    analysis_status TEXT NOT NULL,
                    conclusion TEXT NOT NULL,
                    sha256 TEXT,
                    payload_json TEXT NOT NULL,
                    created_at TEXT NOT NULL,
                    expires_at TEXT
                );

                CREATE TABLE IF NOT EXISTS copyright_moderation_queue (
                    queue_id TEXT PRIMARY KEY,
                    video_id TEXT NOT NULL UNIQUE,
                    job_id TEXT NOT NULL,
                    asset_version INTEGER NOT NULL,
                    analysis_generation INTEGER NOT NULL,
                    conclusion TEXT NOT NULL,
                    review_signal TEXT NOT NULL,
                    candidate_count INTEGER NOT NULL,
                    top_candidate_id TEXT,
                    highest_method TEXT,
                    status TEXT NOT NULL DEFAULT 'pending',
                    reviewed_by TEXT,
                    review_note TEXT,
                    reviewed_at TEXT,
                    created_at TEXT NOT NULL,
                    updated_at TEXT NOT NULL
                );

                CREATE TABLE IF NOT EXISTS staged_blobs (
                    blob_sha256 TEXT NOT NULL,
                    job_id TEXT NOT NULL,
                    local_path TEXT NOT NULL,
                    kind TEXT NOT NULL,
                    status TEXT NOT NULL DEFAULT 'staged',
                    created_at TEXT NOT NULL,
                    PRIMARY KEY(job_id, kind)
                );

                CREATE TABLE IF NOT EXISTS audit_logs (
                    log_id TEXT PRIMARY KEY,
                    actor_id TEXT NOT NULL,
                    actor_role TEXT NOT NULL,
                    action TEXT NOT NULL,
                    target_id TEXT NOT NULL,
                    details_json TEXT NOT NULL,
                    created_at TEXT NOT NULL
                );

                CREATE TABLE IF NOT EXISTS test_users (
                    user_id TEXT PRIMARY KEY,
                    username TEXT NOT NULL UNIQUE,
                    display_name TEXT NOT NULL,
                    role TEXT NOT NULL,
                    password_salt TEXT NOT NULL,
                    password_hash TEXT NOT NULL,
                    status TEXT NOT NULL DEFAULT 'active',
                    created_at TEXT NOT NULL
                );

                CREATE TABLE IF NOT EXISTS dynamic_protected_sources (
                    id INTEGER PRIMARY KEY AUTOINCREMENT,
                    index_version TEXT NOT NULL,
                    source_video_id TEXT NOT NULL,
                    source_asset_version INTEGER NOT NULL DEFAULT 1,
                    owner_user_id TEXT NOT NULL,
                    author_name TEXT NOT NULL,
                    title TEXT DEFAULT '',
                    source_sha256 TEXT NOT NULL,
                    storage_object TEXT NOT NULL,
                    duration_seconds REAL NOT NULL,
                    sampled_frame_count INTEGER NOT NULL,
                    pipeline_version TEXT NOT NULL,
                    reference_feature_version TEXT NOT NULL,
                    phash_blob_uri TEXT NOT NULL,
                    phash_blob_path TEXT NOT NULL,
                    phash_blob_sha256 TEXT NOT NULL,
                    dino_blob_uri TEXT NOT NULL,
                    dino_blob_path TEXT NOT NULL,
                    dino_blob_sha256 TEXT NOT NULL,
                    status TEXT NOT NULL DEFAULT 'active',
                    approved_by TEXT NOT NULL,
                    created_at TEXT NOT NULL,
                    updated_at TEXT NOT NULL,
                    UNIQUE(index_version, source_video_id, source_asset_version)
                );
                """
            )
            # Safe idempotent schema migration for existing coordinator.db
            vid_cols = {r["name"] for r in conn.execute("PRAGMA table_info(videos)").fetchall()}
            migrations = [
                ("description", "ALTER TABLE videos ADD COLUMN description TEXT DEFAULT ''"),
                ("hashtags_json", "ALTER TABLE videos ADD COLUMN hashtags_json TEXT DEFAULT '[]'"),
                ("topic", "ALTER TABLE videos ADD COLUMN topic TEXT"),
                ("copyright_protection_requested", "ALTER TABLE videos ADD COLUMN copyright_protection_requested INTEGER NOT NULL DEFAULT 0"),
                ("copyright_protection_status", "ALTER TABLE videos ADD COLUMN copyright_protection_status TEXT NOT NULL DEFAULT 'none'"),
            ]
            for col_name, ddl in migrations:
                if col_name not in vid_cols:
                    conn.execute(ddl)
            pub_cols = {r["name"] for r in conn.execute("PRAGMA table_info(public_videos)").fetchall()}
            if "copyright_protected" not in pub_cols:
                conn.execute("ALTER TABLE public_videos ADD COLUMN copyright_protected INTEGER NOT NULL DEFAULT 0")
            self._seed_demo_users_tx(conn)
        finally:
            conn.close()

    def _seed_demo_users_tx(self, conn: sqlite3.Connection) -> None:
        """Seed isolated Local Demo accounts (never pushed to production Firebase)."""
        now = utc_iso()
        demo_accounts = [
            ("creator_a", "creator_a", "Nông dân A (@nongsach_a)", "user", "vf_demo_pass_a", "1111111111111111"),
            ("creator_b", "creator_b", "Nhà vườn B (@nhavuon_b)", "user", "vf_demo_pass_b", "2222222222222222"),
            ("admin_1", "admin_demo", "Admin ViFarm", "admin", "vf_admin_pass_1", "3333333333333333"),
            ("mod_1", "mod_demo", "Moderator ViFarm", "moderator", "vf_mod_pass_1", "4444444444444444"),
            ("viewer_1", "viewer_demo", "Viewer Only", "viewer", "vf_viewer_pass_1", "5555555555555555"),
        ]
        for uid, uname, dname, role, pw, salt in demo_accounts:
            conn.execute(
                """
                INSERT OR IGNORE INTO test_users(
                    user_id, username, display_name, role, password_salt, password_hash, status, created_at
                ) VALUES (?, ?, ?, ?, ?, ?, 'active', ?)
                """,
                (uid, uname, dname, role, salt, _hash_password(pw, salt), now),
            )

    def authenticate_user(self, username: str, password: str) -> dict[str, Any] | None:
        conn = self._connect()
        try:
            row = conn.execute(
                "SELECT * FROM test_users WHERE username=? AND status='active'",
                (username.strip(),),
            ).fetchone()
            if not row:
                return None
            if not hmac.compare_digest(_hash_password(password, row["password_salt"]), row["password_hash"]):
                return None
            return {
                "userId": row["user_id"],
                "username": row["username"],
                "displayName": row["display_name"],
                "role": row["role"],
                "status": row["status"],
            }
        finally:
            conn.close()

    def issue_token(self, user_id: str, ttl_seconds: int = DEFAULT_TOKEN_TTL_SECONDS) -> tuple[str, str]:
        exp = int(time.time()) + int(ttl_seconds)
        payload_bytes = json.dumps({"sub": user_id, "exp": exp}, separators=(",", ":")).encode("utf-8")
        p_b64 = base64.urlsafe_b64encode(payload_bytes).decode("ascii").rstrip("=")
        sig = hmac.new(DEFAULT_AUTH_SECRET.encode("utf-8"), p_b64.encode("ascii"), hashlib.sha256).hexdigest()
        return f"{p_b64}.{sig}", utc_iso(exp)

    def verify_token(self, token: str) -> dict[str, Any] | None:
        if not token or "." not in token:
            return None
        try:
            p_b64, sig = token.split(".", 1)
            expected_sig = hmac.new(DEFAULT_AUTH_SECRET.encode("utf-8"), p_b64.encode("ascii"), hashlib.sha256).hexdigest()
            if not hmac.compare_digest(sig, expected_sig):
                return None
            pad = "=" * (-len(p_b64) % 4)
            claims = json.loads(base64.urlsafe_b64decode(p_b64 + pad).decode("utf-8"))
            if int(claims.get("exp", 0)) <= int(time.time()):
                return None
            uid = str(claims.get("sub", ""))
        except Exception:
            return None

        conn = self._connect()
        try:
            row = conn.execute(
                "SELECT user_id, username, display_name, role, status FROM test_users WHERE user_id=? AND status='active'",
                (uid,),
            ).fetchone()
            if not row:
                return None
            return {
                "userId": row["user_id"],
                "username": row["username"],
                "displayName": row["display_name"],
                "role": row["role"],
                "status": row["status"],
            }
        finally:
            conn.close()

    def resolve_allowed_storage_path(self, storage_object: str) -> Path:
        """Allowlist local storage object path only under storage_root (never arbitrary URLs)."""
        p = Path(storage_object)
        if not p.is_absolute():
            p = (self.storage_root / storage_object).resolve()
        else:
            p = p.resolve()
        if not p.is_relative_to(self.storage_root):
            raise PermissionError(f"Storage object escapes allowed bucket root: {storage_object}")
        return p

    # --- Gallery Index Management ---

    def get_active_index_version(self) -> str | None:
        conn = self._connect()
        try:
            row = conn.execute(
                "SELECT index_version FROM gallery_snapshots WHERE status='active' ORDER BY created_at DESC LIMIT 1"
            ).fetchone()
            return str(row["index_version"]) if row else None
        finally:
            conn.close()

    def register_gallery_snapshot(
        self,
        index_version: str,
        manifest_sha256: str,
        eligible_source_count: int,
        policy_version: str,
    ) -> None:
        now = utc_iso()
        conn = self._connect()
        try:
            conn.execute("BEGIN IMMEDIATE")
            conn.execute(
                """
                INSERT INTO gallery_snapshots(index_version, manifest_sha256, eligible_source_count, policy_version, status, created_at)
                VALUES(?, ?, ?, ?, 'active', ?)
                ON CONFLICT(index_version) DO UPDATE SET
                    manifest_sha256=excluded.manifest_sha256,
                    eligible_source_count=excluded.eligible_source_count,
                    status='active'
                """,
                (index_version, manifest_sha256, eligible_source_count, policy_version, now),
            )
            conn.execute("COMMIT")
        except Exception:
            conn.execute("ROLLBACK")
            raise
        finally:
            conn.close()

    def upsert_gallery_source(self, record: dict[str, Any]) -> bool:
        """Idempotently upsert one gallery source. Returns True if newly inserted, False if updated/existed."""
        if record.get("origin_kind") in ("open_set", "open_set_only", "stress_variant"):
            raise ValueError(f"Forbidden source kind for Gallery Index: {record.get('origin_kind')}")
        now = utc_iso()
        conn = self._connect()
        try:
            conn.execute("BEGIN IMMEDIATE")
            existing = conn.execute(
                """
                SELECT id FROM gallery_index
                WHERE index_version=? AND source_video_id=? AND source_asset_version=?
                """,
                (record["index_version"], record["source_video_id"], record.get("source_asset_version", 1)),
            ).fetchone()
            if existing:
                conn.execute(
                    """
                    UPDATE gallery_index SET
                        source_sha256=?, label=?, category=?, author=?, license=?,
                        duration_seconds=?, sampled_frame_count=?, pipeline_version=?,
                        reference_feature_version=?, phash_blob_uri=?, phash_blob_path=?,
                        phash_blob_sha256=?, dino_blob_uri=?, dino_blob_path=?, dino_blob_sha256=?,
                        status='active'
                    WHERE id=?
                    """,
                    (
                        record["source_sha256"],
                        record["label"],
                        record.get("category"),
                        record.get("author"),
                        record.get("license"),
                        float(record["duration_seconds"]),
                        int(record["sampled_frame_count"]),
                        record["pipeline_version"],
                        record["reference_feature_version"],
                        record["phash_blob_uri"],
                        record["phash_blob_path"],
                        record["phash_blob_sha256"],
                        record["dino_blob_uri"],
                        record["dino_blob_path"],
                        record["dino_blob_sha256"],
                        existing["id"],
                    ),
                )
                conn.execute("COMMIT")
                return False

            conn.execute(
                """
                INSERT INTO gallery_index(
                    index_version, source_video_id, source_asset_version, source_sha256,
                    label, category, author, license, duration_seconds, sampled_frame_count,
                    pipeline_version, reference_feature_version,
                    phash_blob_uri, phash_blob_path, phash_blob_sha256,
                    dino_blob_uri, dino_blob_path, dino_blob_sha256,
                    status, created_at
                ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, 'active', ?)
                """,
                (
                    record["index_version"],
                    record["source_video_id"],
                    int(record.get("source_asset_version", 1)),
                    record["source_sha256"],
                    record["label"],
                    record.get("category"),
                    record.get("author"),
                    record.get("license"),
                    float(record["duration_seconds"]),
                    int(record["sampled_frame_count"]),
                    record["pipeline_version"],
                    record["reference_feature_version"],
                    record["phash_blob_uri"],
                    record["phash_blob_path"],
                    record["phash_blob_sha256"],
                    record["dino_blob_uri"],
                    record["dino_blob_path"],
                    record["dino_blob_sha256"],
                    now,
                ),
            )
            conn.execute("COMMIT")
            return True
        except Exception:
            conn.execute("ROLLBACK")
            raise
        finally:
            conn.close()

    def load_active_gallery(self, index_version: str, include_dynamic: bool = True) -> list[dict[str, Any]]:
        conn = self._connect()
        try:
            rows = conn.execute(
                """
                SELECT * FROM gallery_index
                WHERE index_version=? AND status='active'
                ORDER BY source_video_id ASC
                """,
                (index_version,),
            ).fetchall()
            dyn_rows = (
                conn.execute(
                    """
                    SELECT * FROM dynamic_protected_sources
                    WHERE status='active'
                    ORDER BY created_at ASC, source_video_id ASC
                    """
                ).fetchall()
                if include_dynamic
                else []
            )
        finally:
            conn.close()

        items = []
        for row in rows:
            feats = self.blobs.load_feature_pair(
                row["phash_blob_path"],
                row["dino_blob_path"],
                expected_phash_sha=row["phash_blob_sha256"],
                expected_dino_sha=row["dino_blob_sha256"],
            )
            items.append({
                "source_video_id": row["source_video_id"],
                "source_asset_version": int(row["source_asset_version"]),
                "source_sha256": row["source_sha256"],
                "reference_feature_version": row["reference_feature_version"],
                "source_kind": "gallery_v1",
                "index_version": row["index_version"],
                "label": row["label"],
                "author": row["author"],
                "title": row["category"] or row["source_video_id"],
                "features": feats,
            })
        for row in dyn_rows:
            feats = self.blobs.load_feature_pair(
                row["phash_blob_path"],
                row["dino_blob_path"],
                expected_phash_sha=row["phash_blob_sha256"],
                expected_dino_sha=row["dino_blob_sha256"],
            )
            items.append({
                "source_video_id": row["source_video_id"],
                "source_asset_version": int(row["source_asset_version"]),
                "source_sha256": row["source_sha256"],
                "reference_feature_version": row["reference_feature_version"],
                "source_kind": "dynamic_protected",
                "index_version": row["index_version"],
                "label": "protected_creator_video",
                "author": row["author_name"],
                "title": row["title"] or row["source_video_id"],
                "features": feats,
            })
        return items

    def get_source_media_path(self, source_id: str) -> Path | None:
        """Resolve local MP4 path for an active Gallery v1.0 or Dynamic Protected source (Admin preview only)."""
        conn = self._connect()
        try:
            dyn = conn.execute(
                "SELECT storage_object FROM dynamic_protected_sources WHERE source_video_id=? AND status='active' ORDER BY id DESC LIMIT 1",
                (source_id,),
            ).fetchone()
            if dyn and Path(dyn["storage_object"]).exists():
                return Path(dyn["storage_object"])
            gal = conn.execute(
                "SELECT label, source_video_id FROM gallery_index WHERE source_video_id=? AND status='active' LIMIT 1",
                (source_id,),
            ).fetchone()
        finally:
            conn.close()
        if gal:
            p = self.runtime_dir / "datasets" / "gallery_v1" / "videos" / gal["label"] / f"{gal['source_video_id']}.mp4"
            if p.exists():
                return p
        return None

    def tombstone_gallery_source(self, index_version: str, source_video_id: str) -> None:
        conn = self._connect()
        try:
            conn.execute("BEGIN IMMEDIATE")
            conn.execute(
                "UPDATE gallery_index SET status='tombstoned' WHERE index_version=? AND source_video_id=?",
                (index_version, source_video_id),
            )
            conn.execute("COMMIT")
        except Exception:
            conn.execute("ROLLBACK")
            raise
        finally:
            conn.close()

    # --- Upload Complete & Reconciliation ---

    def upload_complete(
        self,
        *,
        video_id: str,
        author_id: str,
        storage_object: str,
        object_generation: str = "gen-1",
        title: str = "",
        description: str = "",
        hashtags: list[str] | None = None,
        topic: str | None = None,
        is_copyright_protected: bool = False,
        expected_sha256: str | None = None,
        reference_index_version: str | None = None,
        pipeline_version: str = PIPELINE_VERSION,
        max_attempts: int = DEFAULT_MAX_ATTEMPTS,
        max_duration_seconds: float = 60.0,
        skip_job_creation: bool = False,
        now_epoch: float | None = None,
    ) -> dict[str, Any]:
        """
        Server-verified upload completion.
        Creates/updates video (mediaState='uploaded', moderationStatus='pending_review', isPublic=False)
        and idempotently enqueues analysis_job without duplicating on repeated events.
        """
        resolved_path = self.resolve_allowed_storage_path(storage_object)
        if not resolved_path.exists():
            raise FileNotFoundError(f"Uploaded storage object not found: {storage_object}")

        ref_idx = reference_index_version or self.get_active_index_version()
        if not ref_idx:
            raise RuntimeError("No active gallery_snapshots entry exists; run gallery_indexer first")

        hashtags_json = json.dumps(hashtags or [], ensure_ascii=False)
        cp_req = 1 if is_copyright_protected else 0
        cp_status = "pending_approval" if is_copyright_protected else "none"
        now = utc_iso(now_epoch)
        conn = self._connect()
        try:
            conn.execute("BEGIN IMMEDIATE")
            existing_vid = conn.execute("SELECT * FROM videos WHERE video_id=?", (video_id,)).fetchone()
            if existing_vid:
                asset_version = int(existing_vid["asset_version"])
                analysis_gen = int(existing_vid["analysis_generation"])
                if existing_vid["storage_object"] != str(resolved_path) or existing_vid["object_generation"] != object_generation:
                    asset_version += 1
                    conn.execute(
                        "UPDATE analysis_jobs SET status='obsolete', updated_at=? WHERE video_id=? AND status IN ('queued','leased','retry_wait')",
                        (now, video_id),
                    )
                    conn.execute("DELETE FROM public_videos WHERE video_id=?", (video_id,))
                    conn.execute(
                        "UPDATE dynamic_protected_sources SET status='revoked', updated_at=? WHERE source_video_id=?",
                        (now, video_id),
                    )
                    conn.execute(
                        """
                        UPDATE videos SET
                            storage_object=?, object_generation=?, asset_version=?, expected_sha256=?,
                            title=?, description=?, hashtags_json=?, topic=?,
                            copyright_protection_requested=?, copyright_protection_status=?,
                            media_state='uploaded', moderation_status='pending_review', is_public=0,
                            active_job_id=NULL, updated_at=?
                        WHERE video_id=?
                        """,
                        (
                            str(resolved_path),
                            object_generation,
                            asset_version,
                            expected_sha256,
                            title,
                            description,
                            hashtags_json,
                            topic,
                            cp_req,
                            cp_status,
                            now,
                            video_id,
                        ),
                    )
            else:
                asset_version = 1
                analysis_gen = 1
                conn.execute(
                    """
                    INSERT INTO videos(
                        video_id, author_id, title, description, hashtags_json, topic,
                        copyright_protection_requested, copyright_protection_status,
                        storage_object, object_generation,
                        asset_version, analysis_generation, active_job_id, expected_sha256,
                        media_state, moderation_status, is_public, created_at, updated_at
                    ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, 1, 1, NULL, ?, 'uploaded', 'pending_review', 0, ?, ?)
                    """,
                    (
                        video_id,
                        author_id,
                        title,
                        description,
                        hashtags_json,
                        topic,
                        cp_req,
                        cp_status,
                        str(resolved_path),
                        object_generation,
                        expected_sha256,
                        now,
                        now,
                    ),
                )

            job_id = compute_job_id(video_id, asset_version, pipeline_version, analysis_gen)
            created_new_job = False
            if not skip_job_creation:
                cur = conn.execute(
                    """
                    INSERT OR IGNORE INTO analysis_jobs(
                        job_id, video_id, asset_version, analysis_generation,
                        pipeline_version, reference_index_version, storage_object, object_generation,
                        expected_sha256, max_duration_seconds, status, attempt, max_attempts,
                        created_at, updated_at
                    ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, 'queued', 0, ?, ?, ?)
                    """,
                    (
                        job_id,
                        video_id,
                        asset_version,
                        analysis_gen,
                        pipeline_version,
                        ref_idx,
                        str(resolved_path),
                        object_generation,
                        expected_sha256,
                        float(max_duration_seconds),
                        int(max_attempts),
                        now,
                        now,
                    ),
                )
                created_new_job = cur.rowcount == 1
                conn.execute(
                    "UPDATE videos SET active_job_id=?, updated_at=? WHERE video_id=?",
                    (job_id, now, video_id),
                )
            job_row = conn.execute("SELECT * FROM analysis_jobs WHERE job_id=?", (job_id,)).fetchone()
            conn.execute("COMMIT")
            return {
                "videoId": video_id,
                "assetVersion": asset_version,
                "analysisGeneration": analysis_gen,
                "jobId": job_id if not skip_job_creation else None,
                "createdNewJob": created_new_job,
                "jobStatus": job_row["status"] if job_row else None,
                "mediaState": "uploaded",
                "moderationStatus": "pending_review",
                "isPublic": False,
                "copyrightProtectionRequested": bool(cp_req),
                "copyrightProtectionStatus": cp_status,
            }
        except Exception:
            conn.execute("ROLLBACK")
            raise
        finally:
            conn.close()

    def reconcile_missing_jobs(
        self,
        *,
        pipeline_version: str = PIPELINE_VERSION,
        reference_index_version: str | None = None,
        now_epoch: float | None = None,
    ) -> list[str]:
        """Find uploaded videos missing active analysis_jobs and create deterministic queued jobs."""
        ref_idx = reference_index_version or self.get_active_index_version()
        if not ref_idx:
            return []
        now = utc_iso(now_epoch)
        created: list[str] = []
        conn = self._connect()
        try:
            conn.execute("BEGIN IMMEDIATE")
            rows = conn.execute(
                """
                SELECT v.* FROM videos v
                WHERE v.media_state = 'uploaded'
                  AND (
                    v.active_job_id IS NULL
                    OR NOT EXISTS (SELECT 1 FROM analysis_jobs j WHERE j.job_id = v.active_job_id)
                  )
                """
            ).fetchall()
            for v in rows:
                job_id = compute_job_id(v["video_id"], v["asset_version"], pipeline_version, v["analysis_generation"])
                conn.execute(
                    """
                    INSERT OR IGNORE INTO analysis_jobs(
                        job_id, video_id, asset_version, analysis_generation,
                        pipeline_version, reference_index_version, storage_object, object_generation,
                        expected_sha256, max_duration_seconds, status, attempt, max_attempts,
                        created_at, updated_at
                    ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, 90.0, 'queued', 0, ?, ?, ?)
                    """,
                    (
                        job_id,
                        v["video_id"],
                        int(v["asset_version"]),
                        int(v["analysis_generation"]),
                        pipeline_version,
                        ref_idx,
                        v["storage_object"],
                        v["object_generation"],
                        v["expected_sha256"],
                        DEFAULT_MAX_ATTEMPTS,
                        now,
                        now,
                    ),
                )
                conn.execute("UPDATE videos SET active_job_id=?, updated_at=? WHERE video_id=?", (job_id, now, v["video_id"]))
                created.append(job_id)
            conn.execute("COMMIT")
            return created
        except Exception:
            conn.execute("ROLLBACK")
            raise
        finally:
            conn.close()

    def bump_analysis_generation(
        self,
        video_id: str,
        *,
        reference_index_version: str | None = None,
        pipeline_version: str = PIPELINE_VERSION,
        now_epoch: float | None = None,
    ) -> dict[str, Any]:
        ref_idx = reference_index_version or self.get_active_index_version()
        now = utc_iso(now_epoch)
        conn = self._connect()
        try:
            conn.execute("BEGIN IMMEDIATE")
            v = conn.execute("SELECT * FROM videos WHERE video_id=?", (video_id,)).fetchone()
            if not v or v["media_state"] == "deleted":
                raise KeyError(f"Video not active: {video_id}")
            new_gen = int(v["analysis_generation"]) + 1
            new_job_id = compute_job_id(video_id, int(v["asset_version"]), pipeline_version, new_gen)
            conn.execute(
                "UPDATE analysis_jobs SET status='obsolete', updated_at=? WHERE video_id=? AND status IN ('queued','leased','retry_wait')",
                (now, video_id),
            )
            conn.execute(
                """
                INSERT INTO analysis_jobs(
                    job_id, video_id, asset_version, analysis_generation,
                    pipeline_version, reference_index_version, storage_object, object_generation,
                    expected_sha256, max_duration_seconds, status, attempt, max_attempts,
                    created_at, updated_at
                ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, 90.0, 'queued', 0, ?, ?, ?)
                """,
                (
                    new_job_id,
                    video_id,
                    int(v["asset_version"]),
                    new_gen,
                    pipeline_version,
                    ref_idx,
                    v["storage_object"],
                    v["object_generation"],
                    v["expected_sha256"],
                    DEFAULT_MAX_ATTEMPTS,
                    now,
                    now,
                ),
            )
            conn.execute(
                "UPDATE videos SET analysis_generation=?, active_job_id=?, updated_at=? WHERE video_id=?",
                (new_gen, new_job_id, now, video_id),
            )
            conn.execute("COMMIT")
            return {"videoId": video_id, "analysisGeneration": new_gen, "jobId": new_job_id}
        except Exception:
            conn.execute("ROLLBACK")
            raise
        finally:
            conn.close()

    def soft_delete_video(self, video_id: str, now_epoch: float | None = None) -> None:
        now = utc_iso(now_epoch)
        conn = self._connect()
        try:
            conn.execute("BEGIN IMMEDIATE")
            conn.execute("DELETE FROM public_videos WHERE video_id=?", (video_id,))
            conn.execute(
                "UPDATE dynamic_protected_sources SET status='revoked', updated_at=? WHERE source_video_id=?",
                (now, video_id),
            )
            conn.execute(
                "UPDATE videos SET media_state='deleted', is_public=0, copyright_protection_status='revoked', active_job_id=NULL, updated_at=? WHERE video_id=?",
                (now, video_id),
            )
            conn.execute(
                "UPDATE analysis_jobs SET status='obsolete', updated_at=? WHERE video_id=? AND status IN ('queued','leased','retry_wait')",
                (now, video_id),
            )
            conn.execute(
                "UPDATE copyright_moderation_queue SET status='rejected', review_note='Video deleted', updated_at=? WHERE video_id=?",
                (now, video_id),
            )
            conn.execute("COMMIT")
        except Exception:
            conn.execute("ROLLBACK")
            raise
        finally:
            conn.close()

    # --- Claim / Heartbeat / Commit / Fail ---

    def claim_next_job(
        self,
        worker_id: str,
        *,
        now_epoch: float | None = None,
        lease_seconds: float = 120.0,
        target_job_id: str | None = None,
    ) -> dict[str, Any] | None:
        now_ts = time.time() if now_epoch is None else float(now_epoch)
        now = utc_iso(now_ts)
        conn = self._connect()
        try:
            conn.execute("BEGIN IMMEDIATE")
            # Fail expired leases that already hit max_attempts cleanly into dead_letter
            expired_exhausted = conn.execute(
                """
                SELECT * FROM analysis_jobs
                WHERE status='leased' AND lease_expires_at <= ? AND attempt >= max_attempts
                """,
                (now_ts,),
            ).fetchall()
            for ej in expired_exhausted:
                err_obj = {
                    "code": "LEASE_EXPIRED_MAX_ATTEMPTS",
                    "retryable": False,
                    "phase": "lease",
                    "safeMessage": "Worker lease expired and maxAttempts exhausted",
                }
                conn.execute(
                    "UPDATE analysis_jobs SET status='dead_letter', claim_token=NULL, last_error_json=?, updated_at=? WHERE job_id=?",
                    (json.dumps(err_obj), now, ej["job_id"]),
                )
                self._insert_failed_result_tx(conn, dict(ej), "failed", err_obj, now)

            filter_sql = " AND job_id = ? " if target_job_id else ""
            params: list[Any] = [now_ts, now_ts]
            if target_job_id:
                params.append(target_job_id)

            candidates = conn.execute(
                f"""
                SELECT * FROM analysis_jobs
                WHERE (
                    status='queued'
                    OR (status='retry_wait' AND COALESCE(next_attempt_at, 0) <= ?)
                    OR (status='leased' AND lease_expires_at <= ? AND attempt < max_attempts)
                ) {filter_sql}
                ORDER BY CASE status WHEN 'queued' THEN 0 WHEN 'retry_wait' THEN 1 ELSE 2 END,
                         created_at ASC, job_id ASC
                """,
                params,
            ).fetchall()

            for job in candidates:
                v = conn.execute("SELECT * FROM videos WHERE video_id=?", (job["video_id"],)).fetchone()
                if (
                    not v
                    or v["media_state"] == "deleted"
                    or int(v["asset_version"]) != int(job["asset_version"])
                    or int(v["analysis_generation"]) != int(job["analysis_generation"])
                    or v["active_job_id"] != job["job_id"]
                ):
                    conn.execute(
                        "UPDATE analysis_jobs SET status='obsolete', claim_token=NULL, updated_at=? WHERE job_id=?",
                        (now, job["job_id"]),
                    )
                    continue

                new_token = uuid.uuid4().hex
                new_epoch = int(job["lease_epoch"]) + 1
                new_attempt = int(job["attempt"]) + 1
                expires_at = now_ts + float(lease_seconds)
                conn.execute(
                    """
                    UPDATE analysis_jobs SET
                        status='leased',
                        claim_token=?,
                        lease_epoch=?,
                        attempt=?,
                        lease_expires_at=?,
                        next_attempt_at=NULL,
                        worker_id=?,
                        updated_at=?
                    WHERE job_id=?
                    """,
                    (new_token, new_epoch, new_attempt, expires_at, worker_id, now, job["job_id"]),
                )
                claimed = conn.execute("SELECT * FROM analysis_jobs WHERE job_id=?", (job["job_id"],)).fetchone()
                conn.execute("COMMIT")
                return dict(claimed)

            conn.execute("COMMIT")
            return None
        except Exception:
            conn.execute("ROLLBACK")
            raise
        finally:
            conn.close()

    def heartbeat(
        self,
        *,
        job_id: str,
        claim_token: str,
        lease_epoch: int,
        now_epoch: float | None = None,
        lease_seconds: float = 120.0,
    ) -> dict[str, Any]:
        now_ts = time.time() if now_epoch is None else float(now_epoch)
        now = utc_iso(now_ts)
        conn = self._connect()
        try:
            conn.execute("BEGIN IMMEDIATE")
            job = conn.execute("SELECT * FROM analysis_jobs WHERE job_id=?", (job_id,)).fetchone()
            if not job:
                conn.execute("COMMIT")
                return {"ok": False, "code": "JOB_NOT_FOUND"}
            if (
                job["status"] != "leased"
                or job["claim_token"] != claim_token
                or int(job["lease_epoch"]) != int(lease_epoch)
                or float(job["lease_expires_at"] or 0.0) <= now_ts
            ):
                conn.execute("COMMIT")
                return {"ok": False, "code": "LEASE_LOST"}
            v = conn.execute("SELECT * FROM videos WHERE video_id=?", (job["video_id"],)).fetchone()
            if (
                not v
                or v["media_state"] == "deleted"
                or int(v["asset_version"]) != int(job["asset_version"])
                or int(v["analysis_generation"]) != int(job["analysis_generation"])
                or v["active_job_id"] != job["job_id"]
            ):
                conn.execute(
                    "UPDATE analysis_jobs SET status='obsolete', claim_token=NULL, updated_at=? WHERE job_id=?",
                    (now, job_id),
                )
                conn.execute("COMMIT")
                return {"ok": False, "code": "ASSET_VERSION_STALE"}

            new_exp = now_ts + float(lease_seconds)
            conn.execute(
                "UPDATE analysis_jobs SET lease_expires_at=?, updated_at=? WHERE job_id=?",
                (new_exp, now, job_id),
            )
            conn.execute("COMMIT")
            return {"ok": True, "leaseExpiresAt": new_exp}
        except Exception:
            conn.execute("ROLLBACK")
            raise
        finally:
            conn.close()

    def record_staged_blobs(self, job_id: str, feature_artifacts: list[dict[str, Any]], now_epoch: float | None = None) -> None:
        now = utc_iso(now_epoch)
        conn = self._connect()
        try:
            conn.execute("BEGIN IMMEDIATE")
            for art in feature_artifacts:
                conn.execute(
                    """
                    INSERT INTO staged_blobs(blob_sha256, job_id, local_path, kind, status, created_at)
                    VALUES (?, ?, ?, ?, 'staged', ?)
                    ON CONFLICT(job_id, kind) DO UPDATE SET
                        blob_sha256=excluded.blob_sha256, local_path=excluded.local_path, status='staged'
                    """,
                    (art["sha256"], job_id, art["localPath"], art["kind"], now),
                )
            conn.execute("COMMIT")
        except Exception:
            conn.execute("ROLLBACK")
            raise
        finally:
            conn.close()

    def commit_success(
        self,
        *,
        job_id: str,
        claim_token: str,
        lease_epoch: int,
        result_payload: dict[str, Any],
        now_epoch: float | None = None,
    ) -> dict[str, Any]:
        """Atomic commit checking lease ownership, assetVersion, analysisGeneration, and gallery snapshot consistency."""
        now_ts = time.time() if now_epoch is None else float(now_epoch)
        now = utc_iso(now_ts)
        conn = self._connect()
        try:
            conn.execute("BEGIN IMMEDIATE")
            job = conn.execute("SELECT * FROM analysis_jobs WHERE job_id=?", (job_id,)).fetchone()
            if not job:
                conn.execute("COMMIT")
                return {"ok": False, "code": "JOB_NOT_FOUND"}

            # Crash-after-commit recovery ack ONLY for the exact winning worker attempt!
            if (
                job["status"] == "completed"
                and job["last_committed_claim_token"] == claim_token
                and int(job["lease_epoch"]) == int(lease_epoch)
            ):
                conn.execute("COMMIT")
                return {"ok": True, "idempotentAck": True, "resultId": job_id}

            if (
                job["status"] not in ("leased", "obsolete")
                or job["claim_token"] != claim_token
                or int(job["lease_epoch"]) != int(lease_epoch)
                or float(job["lease_expires_at"] or 0.0) <= now_ts
            ):
                conn.execute("COMMIT")
                return {"ok": False, "code": "LEASE_LOST"}

            v = conn.execute("SELECT * FROM videos WHERE video_id=?", (job["video_id"],)).fetchone()
            if not v or v["media_state"] == "deleted":
                conn.execute(
                    "UPDATE analysis_jobs SET status='obsolete', claim_token=NULL, updated_at=? WHERE job_id=?",
                    (now, job_id),
                )
                conn.execute("COMMIT")
                return {"ok": False, "code": "ASSET_NOT_FOUND"}
            if int(v["asset_version"]) != int(job["asset_version"]):
                conn.execute(
                    "UPDATE analysis_jobs SET status='obsolete', claim_token=NULL, updated_at=? WHERE job_id=?",
                    (now, job_id),
                )
                conn.execute("COMMIT")
                return {"ok": False, "code": "ASSET_VERSION_STALE"}
            if (
                job["status"] == "obsolete"
                or int(v["analysis_generation"]) != int(job["analysis_generation"])
                or v["active_job_id"] != job_id
            ):
                conn.execute(
                    "UPDATE analysis_jobs SET status='obsolete', claim_token=NULL, updated_at=? WHERE job_id=?",
                    (now, job_id),
                )
                conn.execute("COMMIT")
                return {"ok": False, "code": "ANALYSIS_SUPERSEDED"}

            # Revalidate every matched candidate source inside gallery_index or dynamic_protected_sources
            ref_idx = result_payload["referenceSnapshot"]["indexVersion"]
            for cand in result_payload.get("candidates", []):
                if cand.get("sourceKind") == "dynamic_protected":
                    g_row = conn.execute(
                        """
                        SELECT * FROM dynamic_protected_sources
                        WHERE index_version=? AND source_video_id=? AND source_asset_version=? AND status='active'
                        """,
                        (DYNAMIC_INDEX_VERSION, cand["sourceVideoId"], int(cand["sourceAssetVersion"])),
                    ).fetchone()
                else:
                    g_row = conn.execute(
                        """
                        SELECT * FROM gallery_index
                        WHERE index_version=? AND source_video_id=? AND source_asset_version=? AND status='active'
                        """,
                        (ref_idx, cand["sourceVideoId"], int(cand["sourceAssetVersion"])),
                    ).fetchone()
                if not g_row or g_row["source_sha256"] != cand["sourceSha256"]:
                    # Requeue cleanly on INDEX_STALE instead of publishing outdated source evidence
                    backoff = RETRY_BACKOFF_SECONDS[min(int(job["attempt"]) - 1, len(RETRY_BACKOFF_SECONDS) - 1)]
                    err_obj = {
                        "code": "INDEX_STALE",
                        "retryable": True,
                        "phase": "commit",
                        "safeMessage": f"Matched candidate {cand['sourceVideoId']} changed or was revoked before commit",
                    }
                    if int(job["attempt"]) >= int(job["max_attempts"]):
                        conn.execute(
                            "UPDATE analysis_jobs SET status='dead_letter', claim_token=NULL, last_error_json=?, updated_at=? WHERE job_id=?",
                            (json.dumps(err_obj), now, job_id),
                        )
                        self._insert_failed_result_tx(conn, dict(job), "failed", err_obj, now)
                    else:
                        conn.execute(
                            """
                            UPDATE analysis_jobs SET status='retry_wait', claim_token=NULL,
                                next_attempt_at=?, last_error_json=?, updated_at=?
                            WHERE job_id=?
                            """,
                            (now_ts + backoff, json.dumps(err_obj), now, job_id),
                        )
                    conn.execute("COMMIT")
                    return {"ok": False, "code": "INDEX_STALE"}

            # Strip local filesystem paths before persisting JSON contract payload (keep private URI only)
            sanitized_artifacts = []
            for a in result_payload.get("featureArtifacts", []):
                a_clean = {k: val for k, val in a.items() if k != "localPath"}
                sanitized_artifacts.append(a_clean)
            stored_payload = dict(result_payload)
            stored_payload["featureArtifacts"] = sanitized_artifacts
            stored_payload["createdAt"] = now

            conn.execute(
                """
                INSERT INTO analysis_results(
                    result_id, job_id, video_id, asset_version, analysis_generation,
                    pipeline_version, analysis_status, conclusion, sha256, payload_json, created_at
                ) VALUES (?, ?, ?, ?, ?, ?, 'completed', ?, ?, ?, ?)
                """,
                (
                    job_id,
                    job_id,
                    job["video_id"],
                    int(job["asset_version"]),
                    int(job["analysis_generation"]),
                    job["pipeline_version"],
                    stored_payload["conclusion"],
                    stored_payload.get("sha256"),
                    json.dumps(stored_payload, ensure_ascii=False),
                    now,
                ),
            )
            conn.execute(
                """
                UPDATE analysis_jobs SET
                    status='completed', claim_token=NULL, last_committed_claim_token=?, updated_at=?
                WHERE job_id=?
                """,
                (claim_token, now, job_id),
            )

            cands = stored_payload.get("candidates", [])
            top_cand = cands[0] if cands else None
            summary = {
                "jobId": job_id,
                "resultId": job_id,
                "assetVersion": int(job["asset_version"]),
                "analysisGeneration": int(job["analysis_generation"]),
                "pipelineVersion": job["pipeline_version"],
                "analysisStatus": "completed",
                "conclusion": stored_payload["conclusion"],
                "candidateCount": len(cands),
                "topCandidateId": top_cand["sourceVideoId"] if top_cand else None,
                "limitations": list(REQUIRED_LIMITATIONS),
                "updatedAt": now,
            }
            # Strictly keep moderation_status='pending_review' & is_public=0 (never auto-publish!)
            conn.execute(
                """
                UPDATE videos SET
                    media_state='validated',
                    moderation_status='pending_review',
                    is_public=0,
                    analysis_summary_json=?,
                    updated_at=?
                WHERE video_id=?
                """,
                (json.dumps(summary, ensure_ascii=False), now, job["video_id"]),
            )
            conn.execute("DELETE FROM public_videos WHERE video_id=?", (job["video_id"],))

            highest_method = top_cand["matchedBy"][0] if (top_cand and top_cand.get("matchedBy")) else None
            review_signal = "candidate_only" if cands else "clear_to_human_review"
            queue_id = f"q_{job['video_id']}"
            conn.execute(
                """
                INSERT INTO copyright_moderation_queue(
                    queue_id, video_id, job_id, asset_version, analysis_generation,
                    conclusion, review_signal, candidate_count, top_candidate_id,
                    highest_method, status, reviewed_by, review_note, reviewed_at, created_at, updated_at
                ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, 'pending', NULL, NULL, NULL, ?, ?)
                ON CONFLICT(video_id) DO UPDATE SET
                    job_id=excluded.job_id,
                    asset_version=excluded.asset_version,
                    analysis_generation=excluded.analysis_generation,
                    conclusion=excluded.conclusion,
                    review_signal=excluded.review_signal,
                    candidate_count=excluded.candidate_count,
                    top_candidate_id=excluded.top_candidate_id,
                    highest_method=excluded.highest_method,
                    status='pending',
                    reviewed_by=NULL,
                    review_note=NULL,
                    reviewed_at=NULL,
                    updated_at=excluded.updated_at
                """,
                (
                    queue_id,
                    job["video_id"],
                    job_id,
                    int(job["asset_version"]),
                    int(job["analysis_generation"]),
                    stored_payload["conclusion"],
                    review_signal,
                    len(cands),
                    top_cand["sourceVideoId"] if top_cand else None,
                    highest_method,
                    now,
                    now,
                ),
            )
            conn.execute("UPDATE staged_blobs SET status='committed' WHERE job_id=?", (job_id,))
            conn.execute("COMMIT")
            return {"ok": True, "idempotentAck": False, "resultId": job_id, "queueId": queue_id}
        except Exception:
            conn.execute("ROLLBACK")
            raise
        finally:
            conn.close()

    def _insert_failed_result_tx(
        self,
        conn: sqlite3.Connection,
        job: dict[str, Any],
        analysis_status: str,
        error_obj: dict[str, Any],
        now_iso: str,
    ) -> None:
        payload = {
            "resultId": job["job_id"],
            "jobId": job["job_id"],
            "videoId": job["video_id"],
            "assetVersion": int(job["asset_version"]),
            "analysisGeneration": int(job["analysis_generation"]),
            "pipelineVersion": job["pipeline_version"],
            "analysisStatus": analysis_status,
            "sha256": None,
            "media": None,
            "featureArtifacts": [],
            "referenceSnapshot": {
                "indexVersion": job["reference_index_version"],
            },
            "candidates": [],
            "conclusion": "analysis_unavailable",
            "limitations": list(REQUIRED_LIMITATIONS),
            "timingsMs": {},
            "error": error_obj,
            "createdAt": now_iso,
        }
        conn.execute(
            """
            INSERT OR IGNORE INTO analysis_results(
                result_id, job_id, video_id, asset_version, analysis_generation,
                pipeline_version, analysis_status, conclusion, sha256, payload_json, created_at
            ) VALUES (?, ?, ?, ?, ?, ?, ?, 'analysis_unavailable', NULL, ?, ?)
            """,
            (
                job["job_id"],
                job["job_id"],
                job["video_id"],
                int(job["asset_version"]),
                int(job["analysis_generation"]),
                job["pipeline_version"],
                analysis_status,
                json.dumps(payload, ensure_ascii=False),
                now_iso,
            ),
        )

    def commit_failure(
        self,
        *,
        job_id: str,
        claim_token: str,
        lease_epoch: int,
        error_obj: dict[str, Any],
        now_epoch: float | None = None,
    ) -> dict[str, Any]:
        now_ts = time.time() if now_epoch is None else float(now_epoch)
        now = utc_iso(now_ts)
        conn = self._connect()
        try:
            conn.execute("BEGIN IMMEDIATE")
            job = conn.execute("SELECT * FROM analysis_jobs WHERE job_id=?", (job_id,)).fetchone()
            if not job:
                conn.execute("COMMIT")
                return {"ok": False, "code": "JOB_NOT_FOUND"}
            if (
                job["status"] != "leased"
                or job["claim_token"] != claim_token
                or int(job["lease_epoch"]) != int(lease_epoch)
                or float(job["lease_expires_at"] or 0.0) <= now_ts
            ):
                conn.execute("COMMIT")
                return {"ok": False, "code": "LEASE_LOST"}

            retryable = bool(error_obj.get("retryable", False))
            attempt = int(job["attempt"])
            max_attempts = int(job["max_attempts"])
            if retryable and attempt < max_attempts:
                backoff = RETRY_BACKOFF_SECONDS[min(max(attempt - 1, 0), len(RETRY_BACKOFF_SECONDS) - 1)]
                conn.execute(
                    """
                    UPDATE analysis_jobs SET
                        status='retry_wait', claim_token=NULL, next_attempt_at=?, last_error_json=?, updated_at=?
                    WHERE job_id=?
                    """,
                    (now_ts + backoff, json.dumps(error_obj), now, job_id),
                )
                conn.execute("COMMIT")
                return {"ok": True, "status": "retry_wait", "nextAttemptAt": now_ts + backoff}

            conn.execute(
                "UPDATE analysis_jobs SET status='dead_letter', claim_token=NULL, last_error_json=?, updated_at=? WHERE job_id=?",
                (json.dumps(error_obj), now, job_id),
            )
            media_state = "invalid" if error_obj.get("code") in ("INVALID_MEDIA", "NO_DECODABLE_FRAMES", "MEDIA_LIMIT_EXCEEDED", "SHA256_MISMATCH") else "uploaded"
            conn.execute(
                "UPDATE videos SET media_state=?, is_public=0, updated_at=? WHERE video_id=?",
                (media_state, now, job["video_id"]),
            )
            self._insert_failed_result_tx(conn, dict(job), "failed", error_obj, now)
            conn.execute("COMMIT")
            return {"ok": True, "status": "dead_letter", "code": error_obj.get("code")}
        except Exception:
            conn.execute("ROLLBACK")
            raise
        finally:
            conn.close()

    # --- Query / Admin / Public Feed ---

    def get_public_feed(self) -> list[dict[str, Any]]:
        conn = self._connect()
        try:
            rows = conn.execute(
                """
                SELECT p.*, v.description, v.hashtags_json, v.topic,
                       v.copyright_protection_status, v.moderation_status, u.display_name AS author_display_name
                FROM public_videos p
                JOIN videos v ON v.video_id = p.video_id
                LEFT JOIN test_users u ON u.user_id = v.author_id
                WHERE v.is_public = 1 AND v.moderation_status = 'approved' AND v.media_state = 'validated'
                ORDER BY p.published_at DESC
                """
            ).fetchall()
            out = []
            for r in rows:
                d = dict(r)
                vid = d["video_id"]
                hashtags = json.loads(d.pop("hashtags_json", "[]") or "[]")
                cp_status = d.get("copyright_protection_status") or "none"
                preview_url = f"/api/v1/media/public/{vid}"
                d["hashtags"] = hashtags
                d["copyrightProtected"] = (cp_status == "protected") or bool(d.get("copyright_protected"))
                d["previewUrl"] = preview_url
                d["videoId"] = vid
                d["authorId"] = d.get("author_id", "")
                d["authorName"] = d.get("author_display_name") or d.get("author_id", "")
                d["playbackUrl"] = preview_url
                d["copyrightProtectionStatus"] = cp_status
                d["createdAt"] = d.get("published_at") or d.get("updated_at")
                out.append(d)
            return out
        finally:
            conn.close()

    def get_video_record(self, video_id: str) -> dict[str, Any] | None:
        conn = self._connect()
        try:
            row = conn.execute("SELECT * FROM videos WHERE video_id=?", (video_id,)).fetchone()
            return dict(row) if row else None
        finally:
            conn.close()

    def _build_client_status(self, conn: sqlite3.Connection, v: sqlite3.Row) -> dict[str, Any]:
        job = (
            conn.execute(
                "SELECT status, attempt, max_attempts, last_error_json FROM analysis_jobs WHERE job_id=?",
                (v["active_job_id"],),
            ).fetchone()
            if v["active_job_id"]
            else None
        )
        safe_error = None
        if job and job["last_error_json"]:
            err = json.loads(job["last_error_json"])
            safe_error = {
                "code": err.get("code"),
                "retryable": err.get("retryable"),
                "safeMessage": err.get("safeMessage"),
            }
        summary = json.loads(v["analysis_summary_json"]) if v["analysis_summary_json"] else None
        return {
            "videoId": v["video_id"],
            "authorId": v["author_id"],
            "title": v["title"],
            "description": v["description"],
            "topic": v["topic"],
            "assetVersion": int(v["asset_version"]),
            "analysisGeneration": int(v["analysis_generation"]),
            "mediaState": v["media_state"],
            "moderationStatus": v["moderation_status"],
            "isPublic": bool(v["is_public"]),
            "copyrightProtectionRequested": bool(v["copyright_protection_requested"]),
            "copyrightProtectionStatus": v["copyright_protection_status"],
            "jobId": v["active_job_id"],
            "jobStatus": job["status"] if job else None,
            "analysisStatus": summary.get("analysisStatus")
            if summary
            else ("failed" if job and job["status"] == "dead_letter" else "pending"),
            "conclusion": summary.get("conclusion") if summary else None,
            "candidateCount": summary.get("candidateCount", 0) if summary else 0,
            "limitations": summary.get("limitations", REQUIRED_LIMITATIONS) if summary else list(REQUIRED_LIMITATIONS),
            "reviewNote": v["review_note"],
            "safeError": safe_error,
            "previewUrl": f"/api/v1/media/video/{v['video_id']}",
            "createdAt": v["created_at"],
            "updatedAt": v["updated_at"],
        }

    def get_client_video_status(self, video_id: str) -> dict[str, Any] | None:
        conn = self._connect()
        try:
            v = conn.execute("SELECT * FROM videos WHERE video_id=?", (video_id,)).fetchone()
            if not v:
                return None
            return self._build_client_status(conn, v)
        finally:
            conn.close()

    def get_creator_videos(self, author_id: str) -> list[dict[str, Any]]:
        conn = self._connect()
        try:
            rows = conn.execute(
                "SELECT * FROM videos WHERE author_id=? AND media_state != 'deleted' ORDER BY updated_at DESC",
                (author_id,),
            ).fetchall()
            return [self._build_client_status(conn, v) for v in rows]
        finally:
            conn.close()

    def get_admin_moderation_queue(self, status_filter: str | None = None) -> list[dict[str, Any]]:
        conn = self._connect()
        try:
            sql = """
                SELECT q.*, v.author_id, v.title, v.description, v.topic, v.media_state,
                       v.moderation_status, v.is_public, v.copyright_protection_requested,
                       v.copyright_protection_status, u.display_name AS author_display_name,
                       r.payload_json
                FROM copyright_moderation_queue q
                JOIN videos v ON v.video_id = q.video_id
                LEFT JOIN test_users u ON u.user_id = v.author_id
                LEFT JOIN analysis_results r ON r.job_id = q.job_id
            """
            rows = (
                conn.execute(sql + " WHERE q.status = ? ORDER BY q.updated_at DESC", (status_filter,)).fetchall()
                if status_filter
                else conn.execute(sql + " ORDER BY q.updated_at DESC").fetchall()
            )
            gal_meta = {
                r["source_video_id"]: {"title": r["category"] or r["source_video_id"], "author": r["author"] or "Gallery v1.0", "label": r["label"]}
                for r in conn.execute("SELECT source_video_id, category, author, label FROM gallery_index WHERE status='active'").fetchall()
            }
            dyn_meta = {
                r["source_video_id"]: {"title": r["title"] or r["source_video_id"], "author": r["author_name"] or r["owner_user_id"], "label": "protected_creator_video", "ownerUserId": r["owner_user_id"]}
                for r in conn.execute("SELECT source_video_id, title, author_name, owner_user_id FROM dynamic_protected_sources WHERE status='active'").fetchall()
            }
            out = []
            for r in rows:
                d = dict(r)
                payload = json.loads(d.pop("payload_json")) if d.get("payload_json") else None
                cands = payload.get("candidates", []) if payload else []
                for c in cands:
                    sid = c["sourceVideoId"]
                    meta = dyn_meta.get(sid) if c.get("sourceKind") == "dynamic_protected" else (gal_meta.get(sid) or dyn_meta.get(sid))
                    if meta:
                        c["sourceTitle"] = meta["title"]
                        c["sourceAuthor"] = meta["author"]
                        c["sourceLabel"] = meta["label"]
                    c["sourcePreviewUrl"] = f"/api/v1/admin/media/source/{sid}"
                d["candidates"] = cands
                d["limitations"] = payload.get("limitations", REQUIRED_LIMITATIONS) if payload else list(REQUIRED_LIMITATIONS)
                d["timingsMs"] = payload.get("timingsMs", {}) if payload else {}
                d["analyzedAt"] = payload.get("createdAt") if payload else d.get("updated_at")
                d["error"] = payload.get("error") if payload else None
                d["previewUrl"] = f"/api/v1/admin/media/video/{d['video_id']}"
                out.append(d)
            return out
        finally:
            conn.close()

    def get_analysis_result(self, job_id: str) -> dict[str, Any] | None:
        conn = self._connect()
        try:
            row = conn.execute("SELECT payload_json FROM analysis_results WHERE job_id=?", (job_id,)).fetchone()
            return json.loads(row["payload_json"]) if row else None
        finally:
            conn.close()

    def list_dynamic_protected_sources(self) -> list[dict[str, Any]]:
        conn = self._connect()
        try:
            rows = conn.execute(
                "SELECT index_version, source_video_id, source_asset_version, owner_user_id, author_name, title, source_sha256, duration_seconds, sampled_frame_count, status, approved_by, created_at, updated_at FROM dynamic_protected_sources ORDER BY created_at DESC"
            ).fetchall()
            return [dict(r) for r in rows]
        finally:
            conn.close()

    def revoke_copyright_protection(
        self,
        *,
        actor_id: str,
        actor_role: str,
        video_id: str,
        reason: str = "Thu hồi bảo vệ bản quyền",
        now_epoch: float | None = None,
    ) -> dict[str, Any]:
        if actor_role not in ("admin", "moderator"):
            raise PermissionError(f"Actor role '{actor_role}' not authorized")
        now = utc_iso(now_epoch)
        conn = self._connect()
        try:
            conn.execute("BEGIN IMMEDIATE")
            conn.execute(
                "UPDATE dynamic_protected_sources SET status='revoked', updated_at=? WHERE source_video_id=?",
                (now, video_id),
            )
            conn.execute(
                "UPDATE videos SET copyright_protection_status='revoked', updated_at=? WHERE video_id=?",
                (now, video_id),
            )
            conn.execute(
                "UPDATE public_videos SET copyright_protected=0 WHERE video_id=?",
                (video_id,),
            )
            conn.execute(
                "INSERT INTO audit_logs(log_id, actor_id, actor_role, action, target_id, details_json, created_at) VALUES (?, ?, ?, 'REVOKE_COPYRIGHT_PROTECTION', ?, ?, ?)",
                (uuid.uuid4().hex, actor_id, actor_role, video_id, json.dumps({"reason": reason}, ensure_ascii=False), now),
            )
            conn.execute("COMMIT")
            return {"videoId": video_id, "copyrightProtectionStatus": "revoked"}
        except Exception:
            conn.execute("ROLLBACK")
            raise
        finally:
            conn.close()

    def admin_decide(
        self,
        *,
        actor_id: str,
        actor_role: str,
        video_id: str,
        decision: str,
        note: str = "",
        register_protection: bool | None = None,
        now_epoch: float | None = None,
    ) -> dict[str, Any]:
        if actor_role not in ("admin", "moderator"):
            raise PermissionError(f"Actor role '{actor_role}' is not authorized to make moderation decisions")
        if decision not in ("approved", "rejected"):
            raise ValueError(f"Invalid moderation decision: {decision}")

        now = utc_iso(now_epoch)
        conn = self._connect()
        try:
            conn.execute("BEGIN IMMEDIATE")
            v = conn.execute("SELECT * FROM videos WHERE video_id=?", (video_id,)).fetchone()
            if not v or v["media_state"] == "deleted":
                raise KeyError(f"Video not found or deleted: {video_id}")
            if decision == "approved" and v["media_state"] != "validated":
                raise ValueError(f"Cannot publish video {video_id} in media_state={v['media_state']}")

            should_register = (
                decision == "approved"
                and (bool(register_protection) if register_protection is not None else bool(v["copyright_protection_requested"]))
            )
            new_cp_status = v["copyright_protection_status"]
            if decision == "rejected":
                new_cp_status = "rejected" if v["copyright_protection_requested"] else "none"
                conn.execute(
                    "UPDATE dynamic_protected_sources SET status='revoked', updated_at=? WHERE source_video_id=?",
                    (now, video_id),
                )
            elif should_register:
                res_row = conn.execute(
                    "SELECT payload_json, sha256 FROM analysis_results WHERE job_id=? AND analysis_status='completed'",
                    (v["active_job_id"],),
                ).fetchone()
                if not res_row:
                    raise ValueError(f"Cannot register protection without completed analysis result for {video_id}")
                res_payload = json.loads(res_row["payload_json"])
                arts = {a["kind"]: a for a in res_payload.get("featureArtifacts", [])}
                ph_uri = arts["phash"]["uri"]
                dn_uri = arts["dinov2_cls"]["uri"]
                ph_path = str(self.blobs.phash_dir / Path(ph_uri).name)
                dn_path = str(self.blobs.dino_dir / Path(dn_uri).name)
                user_row = conn.execute("SELECT display_name FROM test_users WHERE user_id=?", (v["author_id"],)).fetchone()
                author_name = user_row["display_name"] if user_row else v["author_id"]

                conn.execute(
                    """
                    INSERT INTO dynamic_protected_sources(
                        index_version, source_video_id, source_asset_version, owner_user_id,
                        author_name, title, source_sha256, storage_object, duration_seconds,
                        sampled_frame_count, pipeline_version, reference_feature_version,
                        phash_blob_uri, phash_blob_path, phash_blob_sha256,
                        dino_blob_uri, dino_blob_path, dino_blob_sha256,
                        status, approved_by, created_at, updated_at
                    ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, 'active', ?, ?, ?)
                    ON CONFLICT(index_version, source_video_id, source_asset_version) DO UPDATE SET
                        source_sha256=excluded.source_sha256,
                        storage_object=excluded.storage_object,
                        phash_blob_uri=excluded.phash_blob_uri,
                        phash_blob_path=excluded.phash_blob_path,
                        phash_blob_sha256=excluded.phash_blob_sha256,
                        dino_blob_uri=excluded.dino_blob_uri,
                        dino_blob_path=excluded.dino_blob_path,
                        dino_blob_sha256=excluded.dino_blob_sha256,
                        status='active',
                        approved_by=excluded.approved_by,
                        updated_at=excluded.updated_at
                    """,
                    (
                        DYNAMIC_INDEX_VERSION,
                        video_id,
                        int(v["asset_version"]),
                        v["author_id"],
                        author_name,
                        v["title"] or video_id,
                        res_row["sha256"],
                        v["storage_object"],
                        float(res_payload["media"]["durationSeconds"]),
                        int(res_payload["media"]["sampledFrameCount"]),
                        res_payload["pipelineVersion"],
                        arts["dinov2_cls"]["formatVersion"],
                        ph_uri,
                        ph_path,
                        arts["phash"]["sha256"],
                        dn_uri,
                        dn_path,
                        arts["dinov2_cls"]["sha256"],
                        actor_id,
                        now,
                        now,
                    ),
                )
                new_cp_status = "protected"
                conn.execute(
                    "INSERT INTO audit_logs(log_id, actor_id, actor_role, action, target_id, details_json, created_at) VALUES (?, ?, ?, 'REGISTER_COPYRIGHT_PROTECTION', ?, ?, ?)",
                    (
                        uuid.uuid4().hex,
                        actor_id,
                        actor_role,
                        video_id,
                        json.dumps({"indexVersion": DYNAMIC_INDEX_VERSION, "assetVersion": int(v["asset_version"])}, ensure_ascii=False),
                        now,
                    ),
                )

            is_pub = 1 if decision == "approved" else 0
            conn.execute(
                """
                UPDATE videos SET
                    moderation_status=?, is_public=?, reviewed_by=?, review_note=?,
                    copyright_protection_status=?, updated_at=?
                WHERE video_id=?
                """,
                (decision, is_pub, actor_id, note, new_cp_status, now, video_id),
            )
            if decision == "approved":
                conn.execute(
                    """
                    INSERT INTO public_videos(video_id, author_id, title, storage_object, published_at, copyright_protected)
                    VALUES (?, ?, ?, ?, ?, ?)
                    ON CONFLICT(video_id) DO UPDATE SET
                        title=excluded.title, storage_object=excluded.storage_object,
                        published_at=excluded.published_at, copyright_protected=excluded.copyright_protected
                    """,
                    (video_id, v["author_id"], v["title"], v["storage_object"], now, 1 if new_cp_status == "protected" else 0),
                )
            else:
                conn.execute("DELETE FROM public_videos WHERE video_id=?", (video_id,))

            conn.execute(
                """
                UPDATE copyright_moderation_queue SET
                    status=?, reviewed_by=?, review_note=?, reviewed_at=?, updated_at=?
                WHERE video_id=?
                """,
                (decision, actor_id, note, now, now, video_id),
            )
            conn.execute(
                """
                INSERT INTO audit_logs(log_id, actor_id, actor_role, action, target_id, details_json, created_at)
                VALUES (?, ?, ?, ?, ?, ?, ?)
                """,
                (
                    uuid.uuid4().hex,
                    actor_id,
                    actor_role,
                    f"MODERATION_{decision.upper()}",
                    video_id,
                    json.dumps(
                        {"decision": decision, "note": note, "assetVersion": int(v["asset_version"]), "copyrightProtectionStatus": new_cp_status},
                        ensure_ascii=False,
                    ),
                    now,
                ),
            )
            conn.execute("COMMIT")
            return {
                "videoId": video_id,
                "moderationStatus": decision,
                "isPublic": bool(is_pub),
                "copyrightProtectionStatus": new_cp_status,
                "reviewedBy": actor_id,
            }
        except Exception:
            conn.execute("ROLLBACK")
            raise
        finally:
            conn.close()

    def reset_demo_state(self) -> dict[str, Any]:
        """Reset transient demo data cleanly while keeping frozen 100-source gallery and seeded test users."""
        conn = self._connect()
        removed_files = 0
        cleared_counts: dict[str, int] = {}
        try:
            conn.execute("BEGIN IMMEDIATE")
            gallery_blob_paths: set[str] = set()
            for r in conn.execute("SELECT phash_blob_path, dino_blob_path FROM gallery_index").fetchall():
                for key in ("phash_blob_path", "dino_blob_path"):
                    if r[key]:
                        p = Path(r[key]).resolve()
                        gallery_blob_paths.add(str(p))
                        if key == "dino_blob_path" and p.name.endswith(".npy"):
                            gallery_blob_paths.add(str(p.with_suffix(".meta.json").resolve()))

            for table in (
                "public_videos",
                "copyright_moderation_queue",
                "dynamic_protected_sources",
                "analysis_results",
                "analysis_jobs",
                "staged_blobs",
                "audit_logs",
                "videos",
            ):
                cur = conn.execute(f"DELETE FROM {table}")
                cleared_counts[table] = cur.rowcount if cur.rowcount >= 0 else 0

            gallery_active = int(
                conn.execute("SELECT COUNT(*) FROM gallery_index WHERE status='active'").fetchone()[0]
            )
            users_active = int(
                conn.execute("SELECT COUNT(*) FROM test_users WHERE status='active'").fetchone()[0]
            )
            conn.execute("COMMIT")
        except Exception:
            conn.execute("ROLLBACK")
            raise
        finally:
            conn.close()

        # Remove uploaded demo media files under runtime/storage
        if self.storage_root.exists():
            for fp in self.storage_root.rglob("*"):
                if fp.is_file():
                    fp.unlink(missing_ok=True)
                    removed_files += 1

        # Prune non-gallery blobs
        for d in (self.blobs.phash_dir, self.blobs.dino_dir):
            if d.exists():
                for fp in d.iterdir():
                    if fp.is_file() and str(fp.resolve()) not in gallery_blob_paths:
                        fp.unlink(missing_ok=True)
                        removed_files += 1

        worker_status = self.runtime_dir / "worker_status.json"
        worker_status.unlink(missing_ok=True)

        return {
            "resetOk": True,
            "clearedTables": cleared_counts,
            "removedFiles": removed_files,
            "preservedGallerySources": gallery_active,
            "preservedTestUsers": users_active,
        }
