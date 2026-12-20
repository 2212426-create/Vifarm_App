"""Automated Security Rules verification suite for ViFarm Firestore & Storage Rules (WP6)."""
from __future__ import annotations

import csv
import json
import os
import sys
import urllib.parse
from pathlib import Path
from typing import Any

import requests
from google.auth.credentials import AnonymousCredentials
from google.cloud import firestore as gcf

PROJECT_ID = os.environ.get("GCLOUD_PROJECT", "mytiktokclone-f9789")
AUTH_URL = "http://127.0.0.1:9099"
FS_URL = "http://127.0.0.1:8080"
ST_URL = "http://127.0.0.1:9199"
BUCKET = f"{PROJECT_ID}.firebasestorage.app"

os.environ.setdefault("FIRESTORE_EMULATOR_HOST", "127.0.0.1:8080")
ADMIN_DB = gcf.Client(project=PROJECT_ID, credentials=AnonymousCredentials())


def fs_doc_url(doc_path: str) -> str:
    return f"{FS_URL}/v1/projects/{PROJECT_ID}/databases/(default)/documents/{doc_path}"


def fs_query_url() -> str:
    return f"{FS_URL}/v1/projects/{PROJECT_ID}/databases/(default)/documents:runQuery"


def to_fs_value(v: Any) -> dict[str, Any]:
    if v is None:
        return {"nullValue": None}
    if isinstance(v, bool):
        return {"booleanValue": v}
    if isinstance(v, int):
        return {"integerValue": str(v)}
    if isinstance(v, float):
        return {"doubleValue": v}
    if isinstance(v, str):
        return {"stringValue": v}
    if isinstance(v, list):
        return {"arrayValue": {"values": [to_fs_value(x) for x in v]}}
    if isinstance(v, dict):
        return {"mapValue": {"fields": {k: to_fs_value(val) for k, val in v.items()}}}
    return {"stringValue": str(v)}


def to_fs_doc(data: dict[str, Any]) -> dict[str, Any]:
    return {"fields": {k: to_fs_value(v) for k, v in data.items()}}


def create_auth_user(email: str, password: str = "TestPass123!") -> tuple[str, str]:
    r = requests.post(
        f"{AUTH_URL}/identitytoolkit.googleapis.com/v1/accounts:signUp?key=fake-key",
        json={"email": email, "password": password, "returnSecureToken": True},
        timeout=10,
    )
    r.raise_for_status()
    d = r.json()
    return d["localId"], d["idToken"]


def fs_set_owner(doc_path: str, data: dict[str, Any]) -> None:
    ADMIN_DB.document(doc_path).set(data)


def fs_request(
    method: str,
    doc_path: str,
    token: str | None = None,
    data: dict[str, Any] | None = None,
    update_mask: list[str] | None = None,
) -> requests.Response:
    headers = {}
    if token:
        headers["Authorization"] = f"Bearer {token}"
    params = {}
    if update_mask:
        params["updateMask.fieldPaths"] = update_mask
    if method == "CREATE":
        col_path, doc_id = doc_path.rsplit("/", 1)
        url = fs_doc_url(col_path)
        params["documentId"] = doc_id
        return requests.post(url, headers=headers, params=params, json=to_fs_doc(data or {}), timeout=10)
    if method == "PATCH":
        return requests.patch(fs_doc_url(doc_path), headers=headers, params=params, json=to_fs_doc(data or {}), timeout=10)
    if method == "GET":
        return requests.get(fs_doc_url(doc_path), headers=headers, timeout=10)
    if method == "DELETE":
        return requests.delete(fs_doc_url(doc_path), headers=headers, timeout=10)
    raise ValueError(method)


def run_suite() -> int:
    # Clear emulator Firestore state first
    requests.delete(f"{FS_URL}/emulator/v1/projects/{PROJECT_ID}/databases/(default)/documents", timeout=10)

    uid_a, tok_a = create_auth_user("creator_a@vifarm.test")
    uid_b, tok_b = create_auth_user("creator_b@vifarm.test")
    uid_admin, tok_admin = create_auth_user("admin@vifarm.test")

    fs_set_owner(f"users/{uid_a}", {"userId": uid_a, "username": "creator_a", "role": "user", "status": "active"})
    fs_set_owner(f"users/{uid_b}", {"userId": uid_b, "username": "creator_b", "role": "user", "status": "active"})
    fs_set_owner(f"users/{uid_admin}", {"userId": uid_admin, "username": "admin_vf", "role": "admin", "status": "active"})

    # Seed an approved video & summary by Creator A
    fs_set_owner("videos/vid_approved_a", {
        "videoId": "vid_approved_a",
        "authorId": uid_a,
        "username": "creator_a",
        "videoUri": "https://example.com/approved.mp4",
        "moderationStatus": "approved",
        "isPublic": True,
        "totalLikes": 0,
        "totalComments": 0,
        "watchCount": 1,
    })
    fs_set_owner("video_summaries/vid_approved_a", {
        "videoId": "vid_approved_a",
        "thumbnailUri": "https://example.com/approved.jpg",
        "watchCount": 1,
    })
    fs_set_owner(f"profiles/{uid_a}/public_videos/vid_approved_a", {
        "videoId": "vid_approved_a",
        "thumbnailUri": "https://example.com/approved.jpg",
        "watchCount": 1,
    })
    fs_set_owner("analysis_jobs/job_pending_a", {
        "jobId": "job_pending_a",
        "videoId": "vid_pending_a",
        "authorId": uid_a,
        "status": "queued",
    })
    fs_set_owner("analysis_results/job_pending_a", {
        "resultId": "job_pending_a",
        "jobId": "job_pending_a",
        "videoId": "vid_pending_a",
        "authorId": uid_a,
        "conclusion": "no_match_above_threshold",
    })

    results: list[dict[str, Any]] = []

    def check(gate_id: str, category: str, description: str, expected_allow: bool, resp: requests.Response) -> None:
        allowed = 200 <= resp.status_code < 300
        passed = allowed == expected_allow
        results.append({
            "gate_id": gate_id,
            "category": category,
            "description": description,
            "expected": "ALLOW" if expected_allow else "DENY",
            "actual": f"{'ALLOW' if allowed else 'DENY'} ({resp.status_code})",
            "status": "PASS" if passed else "FAIL",
            "detail": "" if passed else resp.text[:250],
        })
        print(f"[{'PASS' if passed else 'FAIL'}] {gate_id}: {description} -> HTTP {resp.status_code}")

    # SEC-01: Creator A creates valid pending video (isPublic=false)
    r = fs_request("CREATE", "videos/vid_pending_a", tok_a, {
        "videoId": "vid_pending_a",
        "authorId": uid_a,
        "username": "creator_a",
        "videoUri": "https://example.com/a.mp4",
        "moderationStatus": "pending_review",
        "isPublic": False,
        "mediaState": "pending_analysis",
        "analysisStatus": "queued",
        "copyrightProtectionRequested": True,
        "copyrightProtectionStatus": "pending_approval",
        "timestamp": 1796410000000,
    })
    check("SEC-01", "firestore.videos", "Creator creates valid pending_review video (isPublic=false)", True, r)

    # SEC-02: Creator B tries to self-approve on create
    r = fs_request("CREATE", "videos/vid_evil_b", tok_b, {
        "videoId": "vid_evil_b",
        "authorId": uid_b,
        "moderationStatus": "approved",
        "isPublic": True,
    })
    check("SEC-02", "firestore.videos", "Block creator creating pre-approved / public video", False, r)

    # SEC-03: Creator A tries to self-approve existing pending video
    r = fs_request("PATCH", "videos/vid_pending_a", tok_a, {
        "moderationStatus": "approved",
        "isPublic": True,
    }, update_mask=["moderationStatus", "isPublic"])
    check("SEC-03", "firestore.videos", "Block creator self-approving pending video", False, r)

    # SEC-04: Creator A tries to forge analysisSummary or copyrightProtectionStatus
    r = fs_request("PATCH", "videos/vid_pending_a", tok_a, {
        "copyrightProtectionStatus": "protected",
    }, update_mask=["copyrightProtectionStatus"])
    check("SEC-04", "firestore.videos", "Block creator forging copyrightProtectionStatus", False, r)

    # SEC-05: Creator B cannot read Creator A's pending video
    r = fs_request("GET", "videos/vid_pending_a", tok_b)
    check("SEC-05", "firestore.videos", "Block other user reading pending video", False, r)

    # SEC-06: Guest cannot read Creator A's pending video
    r = fs_request("GET", "videos/vid_pending_a", None)
    check("SEC-06", "firestore.videos", "Block unauthenticated guest reading pending video", False, r)

    # SEC-07: Creator A CAN read their own pending video
    r = fs_request("GET", "videos/vid_pending_a", tok_a)
    check("SEC-07", "firestore.videos", "Owner can read own pending video", True, r)

    # SEC-08: Guest CAN read approved public video
    r = fs_request("GET", "videos/vid_approved_a", None)
    check("SEC-08", "firestore.videos", "Guest can read approved public video", True, r)

    # SEC-08b: Query videos without moderationStatus filter must be denied for non-admin
    r_q_unfiltered = requests.post(
        fs_query_url(),
        headers={"Authorization": f"Bearer {tok_b}"},
        json={"structuredQuery": {"from": [{"collectionId": "videos"}], "limit": 10}},
        timeout=10,
    )
    check("SEC-08B", "firestore.queries", "Block unfiltered collection query on videos", False, r_q_unfiltered)

    # SEC-08c: Query videos WITH moderationStatus=='approved' AND isPublic==true must succeed
    r_q_approved = requests.post(
        fs_query_url(),
        headers={"Authorization": f"Bearer {tok_b}"},
        json={
            "structuredQuery": {
                "from": [{"collectionId": "videos"}],
                "where": {
                    "compositeFilter": {
                        "op": "AND",
                        "filters": [
                            {
                                "fieldFilter": {
                                    "field": {"fieldPath": "moderationStatus"},
                                    "op": "EQUAL",
                                    "value": {"stringValue": "approved"},
                                }
                            },
                            {
                                "fieldFilter": {
                                    "field": {"fieldPath": "isPublic"},
                                    "op": "EQUAL",
                                    "value": {"booleanValue": True},
                                }
                            },
                        ],
                    }
                },
                "limit": 10,
            }
        },
        timeout=10,
    )
    check("SEC-08C", "firestore.queries", "Allow approved+isPublic feed query on videos", True, r_q_approved)

    # SEC-08d: Query videos WITH ONLY moderationStatus=='approved' (omitting isPublic==true)
    # Strict policy (firebase/firestore.rules:100, origin/master PR #28/#29, live prod 2026-12-14):
    # missing isPublic is deliberately NOT assumed public, so non-admin queries MUST include isPublic==true.
    r_q_mod_only = requests.post(
        fs_query_url(),
        headers={"Authorization": f"Bearer {tok_b}"},
        json={
            "structuredQuery": {
                "from": [{"collectionId": "videos"}],
                "where": {
                    "fieldFilter": {
                        "field": {"fieldPath": "moderationStatus"},
                        "op": "EQUAL",
                        "value": {"stringValue": "approved"},
                    }
                },
                "limit": 10,
            }
        },
        timeout=10,
    )
    check("SEC-08D", "firestore.queries", "Deny moderationStatus-only query missing isPublic==true (strict policy)", False, r_q_mod_only)

    # SEC-08e: Regression check — approved video with isPublic==false must NOT be readable by other users
    fs_set_owner("videos/vid_approved_private_a", {
        "videoId": "vid_approved_private_a",
        "authorId": uid_a,
        "username": "creator_a",
        "videoUri": "https://example.com/private_approved.mp4",
        "moderationStatus": "approved",
        "isPublic": False,
    })
    r_priv_approved = fs_request("GET", "videos/vid_approved_private_a", tok_b)
    check("SEC-08E", "firestore.videos", "Deny non-owner reading approved video with isPublic=false", False, r_priv_approved)

    # SEC-09: Client CANNOT write analysis_jobs or analysis_results or video_fingerprints
    r = fs_request("CREATE", "analysis_jobs/job_fake", tok_a, {"jobId": "job_fake", "authorId": uid_a, "status": "completed"})
    check("SEC-09", "firestore.jobs", "Block client writing analysis_jobs", False, r)

    r = fs_request("CREATE", "analysis_results/res_fake", tok_a, {"resultId": "res_fake", "authorId": uid_a, "conclusion": "no_match"})
    check("SEC-10", "firestore.results", "Block client writing analysis_results", False, r)

    r = fs_request("CREATE", "video_fingerprints/fp_fake", tok_a, {"videoId": "vid_pending_a", "authorId": uid_a, "sha256": "deadbeef"})
    check("SEC-11", "firestore.fingerprints", "Block client writing video_fingerprints", False, r)

    # SEC-12: Creator B CANNOT read Creator A's analysis_results
    r = fs_request("GET", "analysis_results/job_pending_a", tok_b)
    check("SEC-12", "firestore.results", "Block other user reading analysis_results", False, r)

    # SEC-13: Creator A CAN read own analysis_results
    r = fs_request("GET", "analysis_results/job_pending_a", tok_a)
    check("SEC-13", "firestore.results", "Owner can read own analysis_results", True, r)

    # SEC-14: Client CANNOT write pending video into video_summaries or public_videos or moderation queue
    r = fs_request("CREATE", "video_summaries/vid_pending_a", tok_a, {"videoId": "vid_pending_a", "watchCount": 0})
    check("SEC-14", "firestore.summaries", "Block client creating video_summaries", False, r)

    r = fs_request("CREATE", f"profiles/{uid_a}/public_videos/vid_pending_a", tok_a, {"videoId": "vid_pending_a", "watchCount": 0})
    check("SEC-15", "firestore.public_videos", "Block client creating profiles/*/public_videos", False, r)

    r = fs_request("CREATE", "copyright_moderation_queue/vid_pending_a", tok_a, {"videoId": "vid_pending_a", "status": "approved"})
    check("SEC-16", "firestore.queue", "Block client writing copyright_moderation_queue", False, r)

    # SEC-17: Client CAN create idempotent analysis_requests for own video
    r = fs_request("CREATE", "analysis_requests/vid_pending_a_v1", tok_a, {
        "videoId": "vid_pending_a",
        "authorId": uid_a,
        "assetVersion": 1,
        "status": "requested",
    })
    check("SEC-17", "firestore.requests", "Creator can create idempotent analysis_requests", True, r)

    # SEC-18: Authenticated user CAN increment watchCount/totalLikes on approved video (existing module compat)
    r = fs_request("PATCH", "videos/vid_approved_a", tok_b, {"totalLikes": 1}, update_mask=["totalLikes"])
    check("SEC-18", "firestore.compat", "Signed-in user can like approved video", True, r)

    r = fs_request("PATCH", "video_summaries/vid_approved_a", tok_b, {"watchCount": 2}, update_mask=["watchCount"])
    check("SEC-19", "firestore.compat", "Signed-in user can increment watchCount on existing summary", True, r)

    # SEC-20: Non-admin CANNOT activate protected_sources
    r = fs_request("CREATE", "protected_sources/vid_pending_a", tok_a, {"videoId": "vid_pending_a", "authorId": uid_a, "status": "active"})
    check("SEC-20", "firestore.protected", "Block non-admin activating protected_sources", False, r)

    # SEC-21: Admin CAN approve video, write summary/public_videos, and activate protected_sources
    r = fs_request("PATCH", "videos/vid_pending_a", tok_admin, {
        "moderationStatus": "approved",
        "isPublic": True,
        "copyrightProtectionStatus": "protected",
        "reviewedBy": "admin@vifarm.test",
    }, update_mask=["moderationStatus", "isPublic", "copyrightProtectionStatus", "reviewedBy"])
    check("SEC-21", "firestore.admin", "Admin can approve pending video and grant protection", True, r)

    r = fs_request("CREATE", "protected_sources/vid_pending_a", tok_admin, {
        "videoId": "vid_pending_a",
        "authorId": uid_a,
        "status": "active",
    })
    check("SEC-22", "firestore.admin", "Admin can write protected_sources", True, r)

    # SEC-23/24/25: Storage rules via Firebase SDK Resumable Upload protocol (/v0/b/{bucket}/o)
    # Note: /upload/storage/v1/ is GCS Admin API (bypasses Storage Rules in Emulator), whereas /v0/b/
    # resumable upload enforces firebase/storage.rules with populated request.resource.size & contentType.
    # On Spark production, AppConstants.useFirebaseStorage=false (Cloudinary handles uploads); Storage rules
    # remain active for Emulator QA / future Blaze activation.
    def storage_resumable_upload(obj_name: str, token: str, payload: bytes, content_type: str = "video/mp4") -> requests.Response:
        r_start = requests.post(
            f"{ST_URL}/v0/b/{BUCKET}/o?name=" + urllib.parse.quote(obj_name, safe=""),
            headers={
                "Authorization": f"Firebase {token}",
                "X-Goog-Upload-Protocol": "resumable",
                "X-Goog-Upload-Command": "start",
                "X-Goog-Upload-Header-Content-Length": str(len(payload)),
                "X-Goog-Upload-Header-Content-Type": content_type,
                "Content-Type": "application/json",
            },
            json={"name": obj_name, "contentType": content_type},
            timeout=10,
        )
        if r_start.status_code != 200 or "X-Goog-Upload-URL" not in r_start.headers:
            return r_start
        return requests.put(
            r_start.headers["X-Goog-Upload-URL"],
            headers={
                "Authorization": f"Firebase {token}",
                "X-Goog-Upload-Command": "upload, finalize",
                "X-Goog-Upload-Offset": "0",
                "Content-Type": content_type,
            },
            data=payload,
            timeout=10,
        )

    r = storage_resumable_upload(f"videos/pending/{uid_a}/test.mp4", tok_a, b"\x00\x00\x00\x18ftypmp42")
    check("SEC-23", "storage.rules", "Owner can upload video to videos/pending/{uid}/ (legacy/Blaze Storage rules)", True, r)

    r = requests.get(
        f"{ST_URL}/v0/b/{BUCKET}/o/" + urllib.parse.quote(f"videos/pending/{uid_a}/test.mp4", safe="") + "?alt=media",
        headers={"Authorization": f"Firebase {tok_b}"},
        timeout=10,
    )
    check("SEC-24", "storage.rules", "Block other user reading pending video in Storage", False, r)

    r = storage_resumable_upload("videos/public/evil.mp4", tok_a, b"\x00\x00\x00\x18ftypmp42")
    check("SEC-25", "storage.rules", "Block client uploading directly to videos/public/", False, r)

    # Seed a copyright_restricted video owned by Creator A for WP1/WP3/WP4 rule tests
    fs_set_owner("videos/vid_restricted_a", {
        "videoId": "vid_restricted_a",
        "authorId": uid_a,
        "username": "creator_a",
        "videoUri": "https://res.cloudinary.com/dbxinpidm/video/upload/v1/raw.mp4",
        "sourceVideoUri": "https://res.cloudinary.com/dbxinpidm/video/upload/v1/raw.mp4",
        "assetVersion": 1,
        "moderationStatus": "copyright_restricted",
        "isPublic": False,
        "decisionSource": "backend_auto_hold",
        "autoDecisionReason": "Exact SHA-256 match",
        "restrictedAtMs": 1796410000100,
        "appealStatus": "none",
    })

    # SEC-26/27/28: copyright_restricted isolation
    r = fs_request("GET", "videos/vid_restricted_a", tok_b)
    check("SEC-26", "firestore.restricted", "Block other user reading copyright_restricted video", False, r)

    r = fs_request("GET", "videos/vid_restricted_a", None)
    check("SEC-27", "firestore.restricted", "Block guest reading copyright_restricted video", False, r)

    r = fs_request("GET", "videos/vid_restricted_a", tok_a)
    check("SEC-28", "firestore.restricted", "Owner can read own copyright_restricted video", True, r)

    # SEC-29/30/31/32: copyright_appeals creation, ownership & read isolation
    r = fs_request("CREATE", "copyright_appeals/app_a_1", tok_a, {
        "appealId": "app_a_1",
        "videoId": "vid_restricted_a",
        "authorId": uid_a,
        "authorUsername": "creator_a",
        "assetVersion": 1,
        "reason": "Day la video toi tu quay tai vuon nha",
        "evidenceNote": "File goc quay ngay 05/12/2026",
        "evidenceUrl": "https://example.com/proof.jpg",
        "status": "pending",
        "createdAtMs": 1796410000200,
        "updatedAtMs": 1796410000200,
    })
    check("SEC-29", "firestore.appeals", "Owner can create pending appeal for copyright_restricted video", True, r)

    r = fs_request("CREATE", "copyright_appeals/app_evil_b", tok_b, {
        "appealId": "app_evil_b",
        "videoId": "vid_restricted_a",
        "authorId": uid_b,
        "assetVersion": 1,
        "reason": "Hijack appeal",
        "status": "pending",
    })
    check("SEC-30", "firestore.appeals", "Block non-owner filing appeal on another user's video", False, r)

    r = fs_request("PATCH", "copyright_appeals/app_a_1", tok_a, {
        "status": "approved",
        "decisionReason": "Self approve",
    }, update_mask=["status", "decisionReason"])
    check("SEC-31", "firestore.appeals", "Block creator self-approving appeal", False, r)

    r = fs_request("GET", "copyright_appeals/app_a_1", tok_b)
    check("SEC-32", "firestore.appeals", "Block other user reading creator appeal", False, r)

    # SEC-33/34: Creator appeal marker on video & creator/admin audit log rules
    r = fs_request("PATCH", "videos/vid_restricted_a", tok_a, {
        "appealStatus": "pending",
        "activeAppealId": "app_a_1",
        "updatedAtMs": 1796410000250,
    }, update_mask=["appealStatus", "activeAppealId", "updatedAtMs"])
    check("SEC-33", "firestore.appeals", "Owner can set appealStatus=pending & activeAppealId on restricted video", True, r)

    r = fs_request("CREATE", "moderation_audit_logs/log_creator_1", tok_a, {
        "logId": "log_creator_1",
        "videoId": "vid_restricted_a",
        "appealId": "app_a_1",
        "assetVersion": 1,
        "action": "APPEAL_SUBMITTED",
        "actorType": "creator",
        "actorUid": uid_a,
        "actorLabel": "creator_a",
        "reason": "Creator submitted appeal",
        "createdAtMs": 1796410000260,
    })
    check("SEC-34A", "firestore.audit", "Owner can log APPEAL_SUBMITTED", True, r)

    r = fs_request("CREATE", "moderation_audit_logs/log_forged_admin", tok_a, {
        "logId": "log_forged_admin",
        "videoId": "vid_restricted_a",
        "action": "APPEAL_APPROVED",
        "actorType": "admin",
        "actorUid": uid_a,
        "reason": "Forged",
        "createdAtMs": 1796410000270,
    })
    check("SEC-34B", "firestore.audit", "Block creator forging admin audit log", False, r)

    # SEC-35/36: Replacement (assetVersion + 1) rules
    r = fs_request("PATCH", "videos/vid_restricted_a", tok_a, {
        "videoUri": "https://res.cloudinary.com/dbxinpidm/video/upload/v2/new.mp4",
        "assetVersion": 2,
        "mediaState": "pending_analysis",
        "analysisStatus": "queued",
        "moderationStatus": "approved",
        "isPublic": True,
        "updatedAtMs": 1796410000300,
    }, update_mask=["videoUri", "assetVersion", "mediaState", "analysisStatus", "moderationStatus", "isPublic", "updatedAtMs"])
    check("SEC-35A", "firestore.replacement", "Block creator self-approving via assetVersion replacement", False, r)

    r = fs_request("PATCH", "videos/vid_restricted_a", tok_a, {
        "videoUri": "https://res.cloudinary.com/dbxinpidm/video/upload/v2/new.mp4",
        "assetVersion": 3,
        "mediaState": "pending_analysis",
        "analysisStatus": "queued",
        "moderationStatus": "pending_review",
        "isPublic": False,
        "updatedAtMs": 1796410000300,
    }, update_mask=["videoUri", "assetVersion", "mediaState", "analysisStatus", "moderationStatus", "isPublic", "updatedAtMs"])
    check("SEC-35B", "firestore.replacement", "Block skipping assetVersion (1 -> 3)", False, r)

    r = fs_request("PATCH", "videos/vid_restricted_a", tok_a, {
        "videoUri": "https://res.cloudinary.com/dbxinpidm/video/upload/v2/new.mp4",
        "sourceVideoUri": "https://res.cloudinary.com/dbxinpidm/video/upload/v2/new.mp4",
        "assetVersion": 2,
        "replacedFromVersion": 1,
        "mediaState": "pending_analysis",
        "analysisStatus": "queued",
        "moderationStatus": "pending_review",
        "isPublic": False,
        "activeJobId": None,
        "autoDecisionReason": None,
        "restrictedAtMs": None,
        "decisionSource": None,
        "rejectedReason": "",
        "reviewNote": "",
        "appealStatus": "none",
        "activeAppealId": None,
        "updatedAtMs": 1796410000310,
    }, update_mask=[
        "videoUri", "sourceVideoUri", "assetVersion", "replacedFromVersion",
        "mediaState", "analysisStatus", "moderationStatus", "isPublic",
        "activeJobId", "autoDecisionReason", "restrictedAtMs", "decisionSource",
        "rejectedReason", "reviewNote", "appealStatus", "activeAppealId", "updatedAtMs",
    ])
    check("SEC-36A", "firestore.replacement", "Owner can replace video by incrementing assetVersion (+1) & resetting to pending", True, r)

    r = fs_request("CREATE", "analysis_requests/vid_restricted_a_v2", tok_a, {
        "requestId": "vid_restricted_a_v2",
        "videoId": "vid_restricted_a",
        "authorId": uid_a,
        "assetVersion": 2,
        "status": "requested",
        "createdAtMs": 1796410000320,
    })
    check("SEC-36B", "firestore.replacement", "Owner can create v2 analysis_requests", True, r)

    # SEC-37/38: Admin resolves appeal & writes immutable audit log
    r = fs_request("PATCH", "copyright_appeals/app_a_1", tok_admin, {
        "status": "approved",
        "decisionReason": "Verified original farmer footage",
        "exemptionNote": "Approved whitelist for creator_a",
        "reviewedBy": "admin@vifarm.test",
        "reviewedByUid": uid_admin,
        "reviewedAtMs": 1796410000400,
        "updatedAtMs": 1796410000400,
    }, update_mask=["status", "decisionReason", "exemptionNote", "reviewedBy", "reviewedByUid", "reviewedAtMs", "updatedAtMs"])
    check("SEC-37A", "firestore.admin", "Admin can approve copyright appeal", True, r)

    r = fs_request("CREATE", "moderation_audit_logs/log_admin_1", tok_admin, {
        "logId": "log_admin_1",
        "videoId": "vid_restricted_a",
        "appealId": "app_a_1",
        "assetVersion": 1,
        "action": "APPEAL_APPROVED",
        "actorType": "admin",
        "actorUid": uid_admin,
        "actorLabel": "admin@vifarm.test",
        "reason": "Verified original farmer footage",
        "createdAtMs": 1796410000410,
    })
    check("SEC-37B", "firestore.admin", "Admin can write moderation_audit_logs", True, r)

    r = fs_request("DELETE", "moderation_audit_logs/log_admin_1", tok_admin)
    check("SEC-38", "firestore.audit", "Block deleting moderation_audit_logs even by admin", False, r)

    # SEC-V2-01..06: Copyright V2 evidence & system_config security gates (WP8)
    fs_set_owner("copyright_evidence_v2/job_v2_test_1", {
        "evidenceId": "job_v2_test_1",
        "videoId": "vid_pending_a",
        "authorId": uid_a,
        "assetVersion": 1,
        "algorithmVersion": "vf-hybrid-local-v2.0-frozen-rc1",
        "processingMode": "V2_SHADOW",
        "analysisStatus": "completed",
    })
    fs_set_owner("system_config/copyright_worker", {
        "processingMode": "V2_SHADOW",
    })
    r = fs_request("GET", "copyright_evidence_v2/job_v2_test_1", tok_a)
    check("SEC-V2-01", "firestore.evidence_v2", "Block uploader reading copyright_evidence_v2", False, r)
    r = fs_request("GET", "copyright_evidence_v2/job_v2_test_1", tok_b)
    check("SEC-V2-02", "firestore.evidence_v2", "Block other user reading copyright_evidence_v2", False, r)
    r = fs_request("PATCH", "copyright_evidence_v2/job_v2_test_1", tok_a, {"analysisStatus": "tampered"}, update_mask=["analysisStatus"])
    check("SEC-V2-03", "firestore.evidence_v2", "Block user modifying copyright_evidence_v2", False, r)
    r = fs_request("GET", "copyright_evidence_v2/job_v2_test_1", tok_admin)
    check("SEC-V2-04", "firestore.evidence_v2", "Allow admin reading copyright_evidence_v2", True, r)
    r = fs_request("PATCH", "copyright_evidence_v2/job_v2_test_1", tok_admin, {"analysisStatus": "tampered"}, update_mask=["analysisStatus"])
    check("SEC-V2-05", "firestore.evidence_v2", "Block client-side writes to copyright_evidence_v2 (Worker Admin SDK only)", False, r)
    r = fs_request("PATCH", "system_config/copyright_worker", tok_a, {"processingMode": "V1_ONLY"}, update_mask=["processingMode"])
    check("SEC-V2-06", "firestore.system_config", "Block non-admin changing worker processingMode", False, r)
    r = fs_request("PATCH", "system_config/copyright_worker", tok_admin, {"processingMode": "V1_ONLY"}, update_mask=["processingMode"])
    check("SEC-V2-07", "firestore.system_config", "Allow admin switching worker processingMode (V1_ONLY rollback)", True, r)

    out_override = os.environ.get("VF_SECURITY_CSV_OUT", "").strip()
    csv_path = Path(out_override) if out_override else (Path(__file__).resolve().parents[2] / "FIREBASE_SECURITY_RESULTS.csv")
    csv_path.parent.mkdir(parents=True, exist_ok=True)
    with csv_path.open("w", newline="", encoding="utf-8") as f:
        writer = csv.DictWriter(f, fieldnames=["gate_id", "category", "description", "expected", "actual", "status", "detail"])
        writer.writeheader()
        writer.writerows(results)

    failed = [x for x in results if x["status"] != "PASS"]
    print(f"\nSecurity Rules Summary: {len(results) - len(failed)}/{len(results)} PASS, {len(failed)} FAIL")
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(run_suite())
