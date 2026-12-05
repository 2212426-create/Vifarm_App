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

    # SEC-08d: Query videos WITH ONLY moderationStatus=='approved' (for legacy docs missing isPublic)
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
    check("SEC-08D", "firestore.queries", "Allow moderationStatus=='approved' query on videos", True, r_q_mod_only)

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

    # SEC-23: Storage rules - owner can upload pending video, other user cannot read/write it, client cannot write videos/public
    up_headers = {"Authorization": f"Firebase {tok_a}", "Content-Type": "video/mp4"}
    r = requests.post(
        f"{ST_URL}/v0/b/{BUCKET}/o?name=" + urllib.parse.quote(f"videos/pending/{uid_a}/test.mp4", safe=""),
        headers=up_headers,
        data=b"\x00\x00\x00\x18ftypmp42",
        timeout=10,
    )
    check("SEC-23", "storage.rules", "Owner can upload video to videos/pending/{uid}/", True, r)

    r = requests.get(
        f"{ST_URL}/v0/b/{BUCKET}/o/" + urllib.parse.quote(f"videos/pending/{uid_a}/test.mp4", safe="") + "?alt=media",
        headers={"Authorization": f"Firebase {tok_b}"},
        timeout=10,
    )
    check("SEC-24", "storage.rules", "Block other user reading pending video in Storage", False, r)

    r = requests.post(
        f"{ST_URL}/v0/b/{BUCKET}/o?name=" + urllib.parse.quote("videos/public/evil.mp4", safe=""),
        headers=up_headers,
        data=b"\x00\x00\x00\x18ftypmp42",
        timeout=10,
    )
    check("SEC-25", "storage.rules", "Block client uploading directly to videos/public/", False, r)

    csv_path = Path(r"d:\Vifarm_App\FIREBASE_SECURITY_RESULTS.csv")
    with csv_path.open("w", newline="", encoding="utf-8") as f:
        writer = csv.DictWriter(f, fieldnames=["gate_id", "category", "description", "expected", "actual", "status", "detail"])
        writer.writeheader()
        writer.writerows(results)

    failed = [x for x in results if x["status"] != "PASS"]
    print(f"\nSecurity Rules Summary: {len(results) - len(failed)}/{len(results)} PASS, {len(failed)} FAIL")
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(run_suite())
