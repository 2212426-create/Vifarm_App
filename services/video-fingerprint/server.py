"""Local HTTP API Server for ViFarm Copyright Coordinator, Auth, Media & Admin Queue."""
from __future__ import annotations

import hashlib
import os
import re
import threading
import uuid
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from typing import Any
from urllib.parse import parse_qs, urlparse

from config import (
    DEFAULT_COORDINATOR_HOST,
    DEFAULT_COORDINATOR_PORT,
    DEFAULT_RUNTIME_DIR,
    DEFAULT_UPLOAD_MAX_BYTES,
    DEFAULT_UPLOAD_MAX_DURATION_SECONDS,
    DINOV2_REVISION,
    DINOV2_WEIGHTS_SHA256,
    DYNAMIC_INDEX_VERSION,
    PIPELINE_VERSION,
    THRESHOLDS,
)
from pipeline import LockedDinov2Loader, PipelineError
from store import CoordinatorStore, utc_iso
from v2_config import DEFAULT_PROCESSING_MODE, V2_ALGORITHM_VERSION, V2_CONFIG_HASH, V2_REQUIRED_LIMITATIONS
from v2_matcher import FramePeakRetriever, match_against_gallery_v2

DEFAULT_WORKER_SECRET = os.environ.get("VF_WORKER_SECRET", "vf-local-worker-secret")
_ALLOWED_LOCAL_ORIGIN_RE = re.compile(r"^https?://(localhost|127\.0\.0\.1|10\.0\.2\.2)(:\d+)?$")


def make_handler(
    store: CoordinatorStore,
    model_loader: LockedDinov2Loader,
    *,
    worker_secret: str = DEFAULT_WORKER_SECRET,
):
    class CopyrightRequestHandler(BaseHTTPRequestHandler):
        protocol_version = "HTTP/1.1"

        def log_message(self, format: str, *args: Any) -> None:  # pragma: no cover
            return

        def _cors_headers(self) -> None:
            origin = self.headers.get("Origin", "")
            if origin and _ALLOWED_LOCAL_ORIGIN_RE.match(origin):
                self.send_header("Access-Control-Allow-Origin", origin)
                self.send_header("Vary", "Origin")
            else:
                # Allow same-host / mobile client testing only on local server
                self.send_header("Access-Control-Allow-Origin", "http://127.0.0.1:3000")
            self.send_header("Access-Control-Allow-Headers", "Authorization, Content-Type, X-Filename, Range")
            self.send_header("Access-Control-Allow-Methods", "GET, POST, OPTIONS")
            self.send_header("Access-Control-Expose-Headers", "Content-Range, Accept-Ranges, Content-Length")

        def _send_json(self, code: int, payload: Any) -> None:
            import json

            body = json.dumps(payload, ensure_ascii=False).encode("utf-8")
            self.send_response(code)
            self._cors_headers()
            self.send_header("Content-Type", "application/json; charset=utf-8")
            self.send_header("Content-Length", str(len(body)))
            self.end_headers()
            self.wfile.write(body)

        def _read_json(self) -> dict[str, Any]:
            import json

            length = int(self.headers.get("Content-Length", "0") or 0)
            raw = self.rfile.read(length) if length > 0 else b"{}"
            return json.loads(raw.decode("utf-8"))

        def _extract_bearer(self, parsed_query: dict[str, list[str]] | None = None) -> str | None:
            auth = self.headers.get("Authorization", "")
            if auth.lower().startswith("bearer "):
                return auth[7:].strip()
            if parsed_query and "token" in parsed_query and parsed_query["token"]:
                return parsed_query["token"][0].strip()
            return None

        def _authenticate_bearer(self, parsed_query: dict[str, list[str]] | None = None) -> dict[str, Any] | None:
            """
            Verify signed server HMAC token AND resolve current role/status from server DB.
            NEVER trusts client-declared headers such as X-Actor-Role.
            """
            token = self._extract_bearer(parsed_query)
            if not token:
                return None
            return store.verify_token(token)

        def _require_user(self, parsed_query: dict[str, list[str]] | None = None) -> dict[str, Any] | None:
            user = self._authenticate_bearer(parsed_query)
            if not user:
                self._send_json(401, {"error": "UNAUTHORIZED", "message": "Valid server Bearer token required"})
                return None
            return user

        def _require_creator(self) -> dict[str, Any] | None:
            user = self._require_user()
            if not user:
                return None
            if user["role"] not in ("user", "admin", "moderator"):
                self._send_json(403, {"error": "FORBIDDEN", "message": "Creator or staff role required"})
                return None
            return user

        def _require_admin(self, parsed_query: dict[str, list[str]] | None = None) -> dict[str, Any] | None:
            user = self._require_user(parsed_query)
            if not user:
                return None
            if user["role"] not in ("admin", "moderator"):
                self._send_json(403, {"error": "FORBIDDEN", "message": "Admin/Moderator authorization required"})
                return None
            return user

        def _require_worker(self) -> bool:
            secret = self.headers.get("X-Worker-Secret", "")
            if not secret or secret != worker_secret:
                self._send_json(403, {"error": "FORBIDDEN", "message": "Trusted worker authorization required"})
                return False
            return True

        def _stream_file(self, file_path: Path) -> None:
            if not file_path.exists() or not file_path.is_file():
                self._send_json(404, {"error": "MEDIA_NOT_FOUND"})
                return
            total_size = file_path.stat().st_size
            range_header = self.headers.get("Range")
            if range_header and range_header.startswith("bytes="):
                spec = range_header.replace("bytes=", "", 1).split(",")[0].strip()
                start_s, end_s = spec.split("-", 1)
                start = int(start_s) if start_s else 0
                end = int(end_s) if end_s else (total_size - 1)
                end = min(end, total_size - 1)
                if start >= total_size or start > end:
                    self.send_response(416)
                    self._cors_headers()
                    self.send_header("Content-Range", f"bytes */{total_size}")
                    self.end_headers()
                    return
                chunk_len = end - start + 1
                self.send_response(206)
                self._cors_headers()
                self.send_header("Content-Type", "video/mp4")
                self.send_header("Accept-Ranges", "bytes")
                self.send_header("Content-Range", f"bytes {start}-{end}/{total_size}")
                self.send_header("Content-Length", str(chunk_len))
                self.end_headers()
                with file_path.open("rb") as f:
                    f.seek(start)
                    remaining = chunk_len
                    while remaining > 0:
                        buf = f.read(min(65536, remaining))
                        if not buf:
                            break
                        self.wfile.write(buf)
                        remaining -= len(buf)
                return

            self.send_response(200)
            self._cors_headers()
            self.send_header("Content-Type", "video/mp4")
            self.send_header("Accept-Ranges", "bytes")
            self.send_header("Content-Length", str(total_size))
            self.end_headers()
            with file_path.open("rb") as f:
                while True:
                    buf = f.read(65536)
                    if not buf:
                        break
                    self.wfile.write(buf)

        def do_OPTIONS(self) -> None:  # noqa: N802
            self.send_response(204)
            self._cors_headers()
            self.send_header("Content-Length", "0")
            self.end_headers()

        def do_GET(self) -> None:  # noqa: N802
            parsed = urlparse(self.path)
            path = parsed.path
            qs = parse_qs(parsed.query)

            if path == "/health":
                try:
                    model_loader.verify_artifacts()
                    weights_ok = True
                except PipelineError:
                    weights_ok = False
                self._send_json(
                    200,
                    {
                        "status": "ok" if weights_ok else "model_error",
                        "mode": "local_demo_authoritative_sqlite",
                        "pipelineVersion": PIPELINE_VERSION,
                        "dinov2Revision": DINOV2_REVISION,
                        "weightsSha256": DINOV2_WEIGHTS_SHA256,
                        "weightsVerified": weights_ok,
                        "thresholds": THRESHOLDS,
                        "activeIndexVersion": store.get_active_index_version(),
                        "dynamicIndexVersion": DYNAMIC_INDEX_VERSION,
                        "maxUploadDurationSeconds": DEFAULT_UPLOAD_MAX_DURATION_SECONDS,
                        "maxUploadBytes": DEFAULT_UPLOAD_MAX_BYTES,
                    },
                )
                return

            if path == "/api/v1/auth/me":
                user = self._require_user()
                if not user:
                    return
                self._send_json(200, {"user": user})
                return

            # Private blob access MUST be rejected for all HTTP clients
            if path.startswith("/api/v1/internal/blobs"):
                self._send_json(403, {"error": "FORBIDDEN", "message": "Private feature blobs cannot be read via public/client API"})
                return

            if path == "/api/v1/feed/public":
                self._send_json(200, {"videos": store.get_public_feed()})
                return

            if path.startswith("/api/v1/media/public/"):
                video_id = path.rsplit("/", 1)[-1]
                v = store.get_video_record(video_id)
                if not v or not v["is_public"] or v["moderation_status"] != "approved" or v["media_state"] != "validated":
                    self._send_json(403, {"error": "FORBIDDEN", "message": "Video is not approved for public access"})
                    return
                self._stream_file(Path(v["storage_object"]))
                return

            if path.startswith("/api/v1/media/video/"):
                video_id = path.rsplit("/", 1)[-1]
                v = store.get_video_record(video_id)
                if not v or v["media_state"] == "deleted":
                    self._send_json(404, {"error": "NOT_FOUND"})
                    return
                if v["is_public"] and v["moderation_status"] == "approved" and v["media_state"] == "validated":
                    self._stream_file(Path(v["storage_object"]))
                    return
                user = self._require_user(qs)
                if not user:
                    return
                if user["userId"] != v["author_id"] and user["role"] not in ("admin", "moderator"):
                    self._send_json(403, {"error": "FORBIDDEN", "message": "Not authorized to stream unapproved video"})
                    return
                self._stream_file(Path(v["storage_object"]))
                return

            if path == "/api/v1/videos/mine":
                user = self._require_user()
                if not user:
                    return
                self._send_json(200, {"videos": store.get_creator_videos(user["userId"])})
                return

            if path.startswith("/api/v1/videos/") and path.endswith("/status"):
                parts = path.strip("/").split("/")
                if len(parts) == 5:
                    video_id = parts[3]
                    user = self._require_user()
                    if not user:
                        return
                    status = store.get_client_video_status(video_id)
                    if not status:
                        self._send_json(404, {"error": "NOT_FOUND"})
                        return
                    if user["userId"] != status["authorId"] and user["role"] not in ("admin", "moderator"):
                        self._send_json(403, {"error": "FORBIDDEN", "message": "Cannot read another user's private analysis status"})
                        return
                    self._send_json(200, status)
                    return

            if path == "/api/v1/admin/moderation/queue":
                if not self._require_admin():
                    return
                status_filter = qs.get("status", [None])[0]
                items = store.get_admin_moderation_queue(status_filter=status_filter)
                self._send_json(200, {"items": items, "count": len(items)})
                return

            if path == "/api/v1/admin/protected-sources":
                if not self._require_admin():
                    return
                items = store.list_dynamic_protected_sources()
                self._send_json(200, {"items": items, "count": len(items)})
                return

            if path.startswith("/api/v1/admin/results/"):
                if not self._require_admin():
                    return
                job_id = path.rsplit("/", 1)[-1]
                res = store.get_analysis_result(job_id)
                if not res:
                    self._send_json(404, {"error": "RESULT_NOT_FOUND"})
                    return
                self._send_json(200, res)
                return

            if path.startswith("/api/v1/admin/evidence-v2/"):
                if not self._require_admin():
                    return
                job_id = path.rsplit("/", 1)[-1]
                res = store.get_analysis_result(job_id)
                if not res:
                    self._send_json(404, {"error": "EVIDENCE_NOT_FOUND"})
                    return
                sha = str(res.get("sha256") or "")
                video_id = str(res.get("videoId") or "")
                pv = str(res.get("pipelineVersion") or PIPELINE_VERSION)
                ph_path = store.blobs.phash_dir / f"{sha}-{pv}.json"
                dn_path = store.blobs.dino_dir / f"{sha}-{pv}.npy"
                if not sha or not ph_path.exists() or not dn_path.exists():
                    self._send_json(404, {"error": "EVIDENCE_FEATURES_MISSING"})
                    return
                q_feat = store.blobs.load_feature_pair(ph_path, dn_path)
                idx_ver = store.get_active_index_version()
                gallery_items = store.load_active_gallery(idx_ver, include_dynamic=True) if idx_ver else []
                ref_lookup = {str(g["source_video_id"]): g for g in gallery_items}
                v2_out = match_against_gallery_v2(
                    query_video_id=video_id,
                    query_feat=q_feat,
                    gallery_items=gallery_items,
                    retriever=FramePeakRetriever(gallery_items),
                )
                v2_sources = []
                for c2 in v2_out.get("candidates", []):
                    sid2 = str(c2["reference_video_id"])
                    ref2 = ref_lookup.get(sid2, {})
                    rf2 = ref2.get("features") or {}
                    item2 = dict(c2)
                    item2["sourceAuthorId"] = ref2.get("author_id") or ref2.get("author") or ""
                    item2["sourceUsername"] = ref2.get("author_username") or ref2.get("author") or sid2
                    item2["sourceTitle"] = ref2.get("title") or ref2.get("category") or sid2
                    item2["sourceVideoUri"] = f"/api/v1/admin/media/source/{sid2}"
                    item2["sourcePlaybackUrl"] = f"/api/v1/admin/media/source/{sid2}"
                    item2["sourceDurationSeconds"] = round(float(rf2.get("duration") or 0.0), 4)
                    item2["rightsVerified"] = ref2.get("source_kind") == "dynamic_protected"
                    item2["protectionStatus"] = "active" if ref2.get("source_kind") == "dynamic_protected" else "gallery_reference"
                    v2_sources.append(item2)
                v1_ids = sorted(str(c.get("sourceVideoId") or "") for c in (res.get("candidates") or []))
                v2_ids = sorted(str(c["reference_video_id"]) for c in v2_sources)
                top2 = v2_sources[0] if v2_sources else None
                self._send_json(
                    200,
                    {
                        "evidenceId": job_id,
                        "analysisRequestId": f"{video_id}_v{res.get('assetVersion', 1)}",
                        "jobId": job_id,
                        "videoId": video_id,
                        "authorId": str(res.get("authorId") or ""),
                        "assetVersion": int(res.get("assetVersion", 1)),
                        "analysisGeneration": int(res.get("analysisGeneration", 1)),
                        "algorithmVersion": V2_ALGORITHM_VERSION,
                        "configHash": V2_CONFIG_HASH,
                        "processingMode": DEFAULT_PROCESSING_MODE,
                        "modeSource": "local_coordinator",
                        "analysisStatus": "completed",
                        "reviewSignal": "candidate_only",
                        "queryDurationSeconds": round(float((res.get("media") or {}).get("durationSeconds") or q_feat.get("duration") or 0.0), 4),
                        "querySampledFrames": int((res.get("media") or {}).get("sampledFrameCount") or len(q_feat.get("times") or [])),
                        "candidateSources": v2_sources,
                        "candidateCount": len(v2_sources),
                        "segmentCount": int(v2_out.get("segmentCount", 0)),
                        "highestScore": float(top2["scores"]["combined"]) if top2 else 0.0,
                        "highestMethod": top2["matchedBy"][0] if (top2 and top2.get("matchedBy")) else None,
                        "conclusion": v2_out.get("conclusion", "no_match_above_threshold"),
                        "v1Comparison": {
                            "v1Conclusion": str(res.get("conclusion") or "no_match_above_threshold"),
                            "v1CandidateCount": len(v1_ids),
                            "v1CandidateIds": v1_ids,
                            "v2CandidateIds": v2_ids,
                            "disagreement": v1_ids != v2_ids,
                        },
                        "processingLatency": {
                            "retrievalMs": v2_out["timingsMs"]["retrieval"],
                            "matchingMs": v2_out["timingsMs"]["matching"],
                            "localizationMs": v2_out["timingsMs"]["localization"],
                            "totalV2Ms": v2_out["timingsMs"]["totalV2"],
                        },
                        "limitations": list(V2_REQUIRED_LIMITATIONS),
                        "error": None,
                        "createdAt": utc_iso(),
                        "createdAtMs": int(__import__("time").time() * 1000),
                    },
                )
                return

            if path.startswith("/api/v1/admin/media/video/"):
                if not self._require_admin(qs):
                    return
                video_id = path.rsplit("/", 1)[-1]
                v = store.get_video_record(video_id)
                if not v or v["media_state"] == "deleted":
                    self._send_json(404, {"error": "NOT_FOUND"})
                    return
                self._stream_file(Path(v["storage_object"]))
                return

            if path.startswith("/api/v1/admin/media/source/"):
                if not self._require_admin(qs):
                    return
                source_id = path.rsplit("/", 1)[-1]
                src_path = store.get_source_media_path(source_id)
                if not src_path:
                    self._send_json(404, {"error": "SOURCE_MEDIA_NOT_FOUND"})
                    return
                self._stream_file(src_path)
                return

            self._send_json(404, {"error": "ROUTE_NOT_FOUND"})

        def do_POST(self) -> None:  # noqa: N802
            parsed = urlparse(self.path)
            path = parsed.path

            if path == "/api/v1/auth/login":
                body = self._read_json()
                username = str(body.get("username", ""))
                password = str(body.get("password", ""))
                user = store.authenticate_user(username, password)
                if not user:
                    self._send_json(401, {"error": "INVALID_CREDENTIALS", "message": "Sai tài khoản hoặc mật khẩu"})
                    return
                token, exp = store.issue_token(user["userId"])
                self._send_json(200, {"token": token, "expiresAt": exp, "user": user})
                return

            # Reject clients trying to directly forge jobs or results
            if path in ("/api/v1/analysis_jobs", "/api/v1/analysis_results"):
                self._send_json(403, {"error": "FORBIDDEN", "message": "Client cannot create/write analysis jobs or results directly"})
                return

            if path == "/api/v1/media/upload":
                user = self._require_creator()
                if not user:
                    return
                length = int(self.headers.get("Content-Length", "0") or 0)
                if length <= 0:
                    self._send_json(400, {"error": "EMPTY_UPLOAD", "message": "Empty video upload payload"})
                    return
                if length > DEFAULT_UPLOAD_MAX_BYTES:
                    self._send_json(413, {"error": "MEDIA_LIMIT_EXCEEDED", "message": "Video exceeds 100 MiB upload limit"})
                    return
                raw_bytes = self.rfile.read(length)
                h = hashlib.sha256(raw_bytes).hexdigest()
                obj_id = f"{uuid.uuid4().hex[:16]}.mp4"
                rel_obj = f"uploads/{user['userId']}/{obj_id}"
                dest = store.resolve_allowed_storage_path(rel_obj)
                dest.parent.mkdir(parents=True, exist_ok=True)
                dest.write_bytes(raw_bytes)
                self._send_json(
                    201,
                    {
                        "storageObject": rel_obj,
                        "objectGeneration": f"gen-{h[:12]}",
                        "serverSha256": h,
                        "sizeBytes": len(raw_bytes),
                    },
                )
                return

            if path == "/api/v1/videos/upload-complete":
                # Accept EITHER authenticated creator Bearer token OR trusted internal worker secret
                is_worker_backend = bool(self.headers.get("X-Worker-Secret")) and self.headers.get("X-Worker-Secret") == worker_secret
                user = None if is_worker_backend else self._require_creator()
                if not is_worker_backend and not user:
                    return
                body = self._read_json()
                author_id = str(body["authorId"]) if is_worker_backend else user["userId"]
                try:
                    if not is_worker_backend:
                        # Ensure creator only binds files inside their own upload directory
                        obj_rel = str(body["storageObject"])
                        allowed_prefix = store.resolve_allowed_storage_path(f"uploads/{author_id}")
                        resolved_obj = store.resolve_allowed_storage_path(obj_rel)
                        if not resolved_obj.is_relative_to(allowed_prefix):
                            self._send_json(403, {"error": "STORAGE_PATH_FORBIDDEN", "message": "Storage object does not belong to authenticated user"})
                            return
                    res = store.upload_complete(
                        video_id=body["videoId"],
                        author_id=author_id,
                        storage_object=body["storageObject"],
                        object_generation=body.get("objectGeneration", "gen-1"),
                        title=body.get("title", ""),
                        description=body.get("description", ""),
                        hashtags=body.get("hashtags", []),
                        topic=body.get("topic"),
                        is_copyright_protected=bool(body.get("isCopyrightProtected", False)),
                        expected_sha256=body.get("expectedSha256"),
                        max_duration_seconds=float(body.get("maxDurationSeconds", DEFAULT_UPLOAD_MAX_DURATION_SECONDS)),
                    )
                    self._send_json(201, res)
                except (KeyError, ValueError) as exc:
                    self._send_json(400, {"error": "BAD_REQUEST", "message": str(exc)})
                except PermissionError as exc:
                    self._send_json(403, {"error": "STORAGE_PATH_FORBIDDEN", "message": str(exc)})
                except FileNotFoundError as exc:
                    self._send_json(404, {"error": "OBJECT_NOT_FOUND", "message": str(exc)})
                return

            if path == "/api/v1/worker/claim":
                if not self._require_worker():
                    return
                body = self._read_json()
                worker_id = str(body.get("workerId") or "http-worker")
                job = store.claim_next_job(
                    worker_id,
                    lease_seconds=float(body.get("leaseSeconds", 120.0)),
                    target_job_id=body.get("targetJobId"),
                )
                self._send_json(200, {"job": job})
                return

            if path == "/api/v1/worker/heartbeat":
                if not self._require_worker():
                    return
                body = self._read_json()
                res = store.heartbeat(
                    job_id=body["jobId"],
                    claim_token=body["claimToken"],
                    lease_epoch=int(body["leaseEpoch"]),
                )
                self._send_json(200 if res.get("ok") else 409, res)
                return

            if path == "/api/v1/worker/commit":
                if not self._require_worker():
                    return
                body = self._read_json()
                res = store.commit_success(
                    job_id=body["jobId"],
                    claim_token=body["claimToken"],
                    lease_epoch=int(body["leaseEpoch"]),
                    result_payload=body["resultPayload"],
                )
                self._send_json(200 if res.get("ok") else 409, res)
                return

            if path.startswith("/api/v1/admin/moderation/") and path.endswith("/decide"):
                admin_user = self._require_admin()
                if not admin_user:
                    return
                parts = path.strip("/").split("/")
                if len(parts) != 6:
                    self._send_json(400, {"error": "INVALID_PATH"})
                    return
                video_id = parts[4]
                body = self._read_json()
                try:
                    res = store.admin_decide(
                        actor_id=admin_user["userId"],
                        actor_role=admin_user["role"],
                        video_id=video_id,
                        decision=body["decision"],
                        note=body.get("note", ""),
                        register_protection=body.get("registerProtection"),
                    )
                    self._send_json(200, res)
                except (KeyError, ValueError) as exc:
                    self._send_json(400, {"error": "BAD_REQUEST", "message": str(exc)})
                return

            if path.startswith("/api/v1/admin/copyright/") and path.endswith("/revoke"):
                admin_user = self._require_admin()
                if not admin_user:
                    return
                parts = path.strip("/").split("/")
                if len(parts) != 6:
                    self._send_json(400, {"error": "INVALID_PATH"})
                    return
                video_id = parts[4]
                body = self._read_json()
                res = store.revoke_copyright_protection(
                    actor_id=admin_user["userId"],
                    actor_role=admin_user["role"],
                    video_id=video_id,
                    reason=body.get("reason", "Thu hồi bảo vệ bản quyền"),
                )
                self._send_json(200, res)
                return

            self._send_json(404, {"error": "ROUTE_NOT_FOUND"})

    return CopyrightRequestHandler


def start_background_server(
    store: CoordinatorStore,
    model_loader: LockedDinov2Loader,
    host: str = DEFAULT_COORDINATOR_HOST,
    port: int = 0,
) -> tuple[ThreadingHTTPServer, str, threading.Thread]:
    handler = make_handler(store, model_loader)
    server = ThreadingHTTPServer((host, port), handler)
    actual_port = server.server_address[1]
    thread = threading.Thread(target=server.serve_forever, daemon=True)
    thread.start()
    return server, f"http://{host}:{actual_port}", thread


def run_server(
    runtime_dir: str = str(DEFAULT_RUNTIME_DIR),
    host: str = DEFAULT_COORDINATOR_HOST,
    port: int = DEFAULT_COORDINATOR_PORT,
) -> None:
    store = CoordinatorStore(runtime_dir)
    loader = LockedDinov2Loader()
    loader.verify_artifacts()
    handler = make_handler(store, loader)
    server = ThreadingHTTPServer((host, port), handler)
    print(f"ViFarm Copyright Coordinator API listening on http://{host}:{port}")
    try:
        server.serve_forever()
    finally:
        server.server_close()
