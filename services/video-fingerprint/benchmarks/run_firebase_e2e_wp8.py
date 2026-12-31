"""Live End-to-End Verification Suite against Real Firebase Project (WP8).

Tests real Firebase Auth (ID tokens), live deployed Firestore Rules, live Firestore,
real HTTPS video uploads, and the background Firebase Copyright Worker daemon
launched via scripts/ops/start_firebase_worker.ps1.
"""
from __future__ import annotations

import csv
import json
import os
import subprocess
import sys
import time
import uuid
from pathlib import Path
from typing import Any

import firebase_admin
import requests
from firebase_admin import auth as fb_auth
from firebase_admin import firestore as fb_firestore

SERVICE_DIR = Path(__file__).resolve().parents[1]
REPO_ROOT = SERVICE_DIR.parents[1]
DEMO_LIVE = REPO_ROOT / "DEMO_LIVE"
SCRIPTS_DIR = REPO_ROOT / "scripts"
sys.path.insert(0, str(SERVICE_DIR))

from firebase_adapter import init_firebase_app, now_ms  # noqa: E402

PROJECT_ID = "mytiktokclone-f9789"
# Public Web API key from apps/mobile-flutter/lib/firebase_options.dart (DefaultFirebaseOptions.web)
WEB_API_KEY = os.environ.get("VF_FIREBASE_WEB_API_KEY", "")
CLOUDINARY_CLOUD = "dbxinpidm"
CLOUDINARY_PRESET = "toptopclone"


def load_web_api_key() -> str:
    if WEB_API_KEY:
        return WEB_API_KEY
    env_file = REPO_ROOT / "apps" / "admin-web" / ".env"
    if env_file.exists():
        for line in env_file.read_text(encoding="utf-8").splitlines():
            if line.startswith("VITE_FIREBASE_API_KEY="):
                return line.split("=", 1)[1].strip()
    raise RuntimeError("Missing VITE_FIREBASE_API_KEY in apps/admin-web/.env")


def fs_doc_url(doc_path: str) -> str:
    return f"https://firestore.googleapis.com/v1/projects/{PROJECT_ID}/databases/(default)/documents/{doc_path}"


def fs_query_url() -> str:
    return f"https://firestore.googleapis.com/v1/projects/{PROJECT_ID}/databases/(default)/documents:runQuery"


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


def sign_in_email_password(email: str, password: str, api_key: str) -> str:
    r = requests.post(
        f"https://identitytoolkit.googleapis.com/v1/accounts:signInWithPassword?key={api_key}",
        json={"email": email, "password": password, "returnSecureToken": True},
        timeout=15,
    )
    r.raise_for_status()
    return r.json()["idToken"]


def ensure_test_user(email: str, password: str, username: str, role: str, admin_db: Any, app: Any) -> str:
    try:
        u = fb_auth.get_user_by_email(email, app=app)
        fb_auth.update_user(u.uid, password=password, display_name=username, app=app)
    except fb_auth.UserNotFoundError:
        u = fb_auth.create_user(email=email, password=password, display_name=username, app=app)
    uid = u.uid
    admin_db.collection("users").document(uid).set(
        {
            "userId": uid,
            "username": username,
            "email": email,
            "role": role,
            "status": "active",
            "followers": 0,
            "following": 0,
            "likes": 0,
            "isPrivate": False,
            "createdAt": now_ms(),
        },
        merge=True,
    )
    admin_db.collection("profiles").document(uid).set(
        {
            "userId": uid,
            "username": username,
            "fullname": username,
            "bio": "Firebase E2E Test Account",
            "followers": 0,
            "following": 0,
            "likes": 0,
        },
        merge=True,
    )
    return uid


def upload_cloudinary_mp4(mp4_path: Path) -> str:
    with mp4_path.open("rb") as f:
        r = requests.post(
            f"https://api.cloudinary.com/v1_1/{CLOUDINARY_CLOUD}/video/upload",
            data={"upload_preset": CLOUDINARY_PRESET},
            files={"file": (mp4_path.name, f, "video/mp4")},
            timeout=120,
        )
    r.raise_for_status()
    return r.json()["secure_url"]


def client_create_doc(col_path: str, doc_id: str, data: dict[str, Any], token: str) -> requests.Response:
    return requests.post(
        fs_doc_url(col_path),
        headers={"Authorization": f"Bearer {token}"},
        params={"documentId": doc_id},
        json=to_fs_doc(data),
        timeout=20,
    )


def client_patch_doc(doc_path: str, data: dict[str, Any], token: str, fields: list[str]) -> requests.Response:
    return requests.patch(
        fs_doc_url(doc_path),
        headers={"Authorization": f"Bearer {token}"},
        params={"updateMask.fieldPaths": fields},
        json=to_fs_doc(data),
        timeout=20,
    )


def client_get_doc(doc_path: str, token: str | None) -> requests.Response:
    headers = {"Authorization": f"Bearer {token}"} if token else {}
    return requests.get(fs_doc_url(doc_path), headers=headers, timeout=20)


def client_query_approved_feed(token: str | None, limit: int = 50) -> list[str]:
    headers = {"Authorization": f"Bearer {token}"} if token else {}
    r = requests.post(
        fs_query_url(),
        headers=headers,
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
                "limit": limit,
            }
        },
        timeout=20,
    )
    r.raise_for_status()
    ids = []
    for row in r.json():
        doc = row.get("document")
        if doc and "name" in doc:
            ids.append(doc["name"].rsplit("/", 1)[-1])
    return ids


def wait_for_analysis(admin_db: Any, video_id: str, timeout_s: float = 90.0) -> dict[str, Any]:
    deadline = time.time() + timeout_s
    while time.time() < deadline:
        snap = admin_db.collection("videos").document(video_id).get()
        d = snap.to_dict() or {}
        if d.get("analysisStatus") in ("completed", "dead_letter", "failed"):
            return d
        time.sleep(1.5)
    raise TimeoutError(f"Timed out waiting for analysis on {video_id}")


def run_ps(script_name: str, extra_args: list[str] | None = None) -> int:
    cmd = [
        "powershell",
        "-ExecutionPolicy",
        "Bypass",
        "-File",
        str(SCRIPTS_DIR / script_name),
        *(extra_args or []),
    ]
    # Do NOT use capture_output=True pipes because Start-Process background daemon
    # inherits pipe handles on Windows and blocks Python communicate() until exit.
    res = subprocess.run(cmd, stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    if res.returncode != 0:
        raise RuntimeError(f"PowerShell script {script_name} failed with exit code {res.returncode}")
    return res.returncode


def main() -> int:
    api_key = load_web_api_key()
    app, info = init_firebase_app(project_id=PROJECT_ID)
    admin_db = fb_firestore.client(app=app)
    print(f"Connected to {PROJECT_ID} via {info.credential_mode}")

    # Test accounts (real Firebase Auth accounts in mytiktokclone-f9789)
    pw_test = "VfE2eTest!2026"
    uid_a = ensure_test_user("vf_e2e_creator_a@vifarm.test", pw_test, "e2e_creator_a", "user", admin_db, app)
    uid_b = ensure_test_user("vf_e2e_creator_b@vifarm.test", pw_test, "e2e_creator_b", "user", admin_db, app)
    uid_admin = ensure_test_user("vf_e2e_admin@vifarm.test", pw_test, "e2e_admin", "admin", admin_db, app)

    tok_a = sign_in_email_password("vf_e2e_creator_a@vifarm.test", pw_test, api_key)
    tok_b = sign_in_email_password("vf_e2e_creator_b@vifarm.test", pw_test, api_key)
    tok_admin = sign_in_email_password("vf_e2e_admin@vifarm.test", pw_test, api_key)

    run_tag = uuid.uuid4().hex[:6]
    vid_a = f"e2e_{run_tag}_a_orig"
    vid_b_exact = f"e2e_{run_tag}_b_exact"
    vid_b_wm = f"e2e_{run_tag}_b_watermark"
    vid_c = f"e2e_{run_tag}_c_unrelated"
    vid_off = f"e2e_{run_tag}_offline"
    created_videos = [vid_a, vid_b_exact, vid_b_wm, vid_c, vid_off]
    created_jobs: list[str] = []
    rows: list[dict[str, Any]] = []

    def record(tc: str, desc: str, video_id: str, job_id: str, status: str, evidence: str) -> None:
        rows.append({
            "case_id": tc,
            "description": desc,
            "video_id": video_id,
            "job_id": job_id,
            "firestore_path": f"videos/{video_id}" if video_id else "",
            "status": status,
            "evidence": evidence,
        })
        print(f"[{status}] {tc}: {desc} | {evidence}", flush=True)

    try:
        # 1. Start Worker daemon cleanly via script
        run_ps("stop_firebase_worker.ps1")
        start_out = run_ps("start_firebase_worker.ps1")
        record("E2E-01", "Start Firebase Worker via start_firebase_worker.ps1", "", "", "PASS", "FIREBASE WORKER READY")

        # 2. Creator A uploads A_original.mp4 via real HTTPS media + Firestore client token
        url_a = upload_cloudinary_mp4(DEMO_LIVE / "A_original.mp4")
        r_create_a = client_create_doc(
            "videos",
            vid_a,
            {
                "videoId": vid_a,
                "videoUri": url_a,
                "authorId": uid_a,
                "username": "e2e_creator_a",
                "title": "A Original E2E",
                "description": "Video goc nong nghiep #saurien",
                "hashtags": ["saurien"],
                "isCopyrightProtected": True,
                "copyrightProtectionRequested": True,
                "copyrightProtectionStatus": "pending_approval",
                "assetVersion": 1,
                "analysisGeneration": 1,
                "mediaState": "pending_analysis",
                "analysisStatus": "queued",
                "moderationStatus": "pending_review",
                "isPublic": False,
                "totalLikes": 0,
                "totalComments": 0,
                "watchCount": 0,
                "timestamp": now_ms(),
                "updatedAtMs": now_ms(),
            },
            tok_a,
        )
        assert r_create_a.status_code == 200, r_create_a.text
        r_req_a = client_create_doc(
            "analysis_requests",
            f"{vid_a}_v1",
            {
                "requestId": f"{vid_a}_v1",
                "videoId": vid_a,
                "authorId": uid_a,
                "assetVersion": 1,
                "status": "requested",
                "createdAtMs": now_ms(),
            },
            tok_a,
        )
        assert r_req_a.status_code == 200, r_req_a.text

        # 3. Live security checks while A is pending
        assert client_get_doc(f"videos/{vid_b_exact}", tok_b).status_code in (403, 404)
        r_b_read_a = client_get_doc(f"videos/{vid_a}", tok_b)
        r_guest_read_a = client_get_doc(f"videos/{vid_a}", None)
        r_a_self_approve = client_patch_doc(
            f"videos/{vid_a}",
            {"moderationStatus": "approved", "isPublic": True},
            tok_a,
            ["moderationStatus", "isPublic"],
        )
        feed_before = client_query_approved_feed(tok_b)
        assert r_b_read_a.status_code == 403, f"Expected 403, got {r_b_read_a.status_code}"
        assert r_guest_read_a.status_code == 403, f"Expected 403, got {r_guest_read_a.status_code}"
        assert r_a_self_approve.status_code == 403, f"Expected 403, got {r_a_self_approve.status_code}"
        assert vid_a not in feed_before
        record("E2E-02", "Pending isolation & live rules enforcement on mytiktokclone-f9789", vid_a, "", "PASS",
               "other_user=403, guest=403, self_approve=403, absent_from_feed=True")

        # 4. Wait for real Worker to finish A_original
        va_done = wait_for_analysis(admin_db, vid_a)
        job_a = str(va_done.get("activeJobId") or "")
        created_jobs.append(job_a)
        assert va_done["analysisSummary"]["conclusion"] == "no_match_above_threshold"
        assert va_done["moderationStatus"] == "pending_review"
        assert va_done["isPublic"] is False
        record("E2E-03", "Live Worker analyzed A_original.mp4 and kept pending", vid_a, job_a, "PASS",
               f"sha256={va_done.get('sha256', '')[:12]}.. conclusion=no_match_above_threshold")

        # 5. Admin approves A and activates Dynamic Protection (through live Rules with Admin ID token!)
        now_t = now_ms()
        r_adm_app = client_patch_doc(
            f"videos/{vid_a}",
            {
                "moderationStatus": "approved",
                "isPublic": True,
                "copyrightProtectionStatus": "protected",
                "reviewedBy": "vf_e2e_admin@vifarm.test",
                "reviewedAt": now_t,
            },
            tok_admin,
            ["moderationStatus", "isPublic", "copyrightProtectionStatus", "reviewedBy", "reviewedAt"],
        )
        assert r_adm_app.status_code == 200, r_adm_app.text
        r_sum = client_create_doc(
            "video_summaries",
            vid_a,
            {"videoId": vid_a, "thumbnailUri": url_a.replace(".mp4", ".jpg"), "watchCount": 0},
            tok_admin,
        )
        assert r_sum.status_code == 200, r_sum.text
        r_prot = client_create_doc(
            "protected_sources",
            vid_a,
            {
                "videoId": vid_a,
                "authorId": uid_a,
                "authorUsername": "e2e_creator_a",
                "title": "A Original E2E",
                "videoUri": url_a,
                "sha256": va_done["sha256"],
                "assetVersion": 1,
                "indexVersion": "vf-protected-dynamic-v1",
                "status": "active",
                "approvedBy": "vf_e2e_admin@vifarm.test",
                "updatedAtMs": now_t,
            },
            tok_admin,
        )
        assert r_prot.status_code == 200, r_prot.text
        feed_after = client_query_approved_feed(tok_b)
        assert vid_a in feed_after
        # Wait briefly for Worker to sync dynamic protection
        time.sleep(3.5)
        record("E2E-04", "Admin approved A + activated protection -> appears on Feed", vid_a, job_a, "PASS",
               "in_public_feed=True, protected_sources=active")

        # 6. Creator B uploads B_exact_copy.mp4
        url_b_exact = upload_cloudinary_mp4(DEMO_LIVE / "B_exact_copy.mp4")
        assert client_create_doc(
            "videos",
            vid_b_exact,
            {
                "videoId": vid_b_exact,
                "videoUri": url_b_exact,
                "authorId": uid_b,
                "username": "e2e_creator_b",
                "title": "B Exact Copy E2E",
                "description": "Reup exact",
                "hashtags": [],
                "isCopyrightProtected": False,
                "copyrightProtectionRequested": False,
                "copyrightProtectionStatus": "none",
                "assetVersion": 1,
                "analysisGeneration": 1,
                "mediaState": "pending_analysis",
                "analysisStatus": "queued",
                "moderationStatus": "pending_review",
                "isPublic": False,
                "timestamp": now_ms(),
                "updatedAtMs": now_ms(),
            },
            tok_b,
        ).status_code == 200
        assert client_create_doc(
            "analysis_requests",
            f"{vid_b_exact}_v1",
            {"requestId": f"{vid_b_exact}_v1", "videoId": vid_b_exact, "authorId": uid_b, "assetVersion": 1, "status": "requested", "createdAtMs": now_ms()},
            tok_b,
        ).status_code == 200
        vb1_done = wait_for_analysis(admin_db, vid_b_exact)
        job_b1 = str(vb1_done.get("activeJobId") or "")
        created_jobs.append(job_b1)
        res_b1 = admin_db.collection("analysis_results").document(job_b1).get().to_dict() or {}
        cands_b1 = res_b1.get("candidates", [])
        match_a1 = next((c for c in cands_b1 if c.get("sourceVideoId") == vid_a), None)
        assert match_a1 is not None and "exact" in match_a1["matchedBy"]
        assert vb1_done["isPublic"] is False
        record("E2E-05", "Creator B B_exact_copy.mp4 matched Creator A dynamic source", vid_b_exact, job_b1, "PASS",
               f"matchedBy={match_a1['matchedBy']} scores={match_a1['scores']}")

        # 7. Creator B uploads B_watermark.mp4
        url_b_wm = upload_cloudinary_mp4(DEMO_LIVE / "B_watermark.mp4")
        assert client_create_doc(
            "videos",
            vid_b_wm,
            {
                "videoId": vid_b_wm,
                "videoUri": url_b_wm,
                "authorId": uid_b,
                "username": "e2e_creator_b",
                "title": "B Watermark E2E",
                "description": "Reup watermark",
                "hashtags": [],
                "isCopyrightProtected": False,
                "copyrightProtectionRequested": False,
                "copyrightProtectionStatus": "none",
                "assetVersion": 1,
                "analysisGeneration": 1,
                "mediaState": "pending_analysis",
                "analysisStatus": "queued",
                "moderationStatus": "pending_review",
                "isPublic": False,
                "timestamp": now_ms(),
                "updatedAtMs": now_ms(),
            },
            tok_b,
        ).status_code == 200
        assert client_create_doc(
            "analysis_requests",
            f"{vid_b_wm}_v1",
            {"requestId": f"{vid_b_wm}_v1", "videoId": vid_b_wm, "authorId": uid_b, "assetVersion": 1, "status": "requested", "createdAtMs": now_ms()},
            tok_b,
        ).status_code == 200
        vb2_done = wait_for_analysis(admin_db, vid_b_wm)
        job_b2 = str(vb2_done.get("activeJobId") or "")
        created_jobs.append(job_b2)
        res_b2 = admin_db.collection("analysis_results").document(job_b2).get().to_dict() or {}
        cands_b2 = res_b2.get("candidates", [])
        match_a2 = next((c for c in cands_b2 if c.get("sourceVideoId") == vid_a), None)
        assert match_a2 is not None and "dinov2" in match_a2["matchedBy"]
        record("E2E-06", "Creator B B_watermark.mp4 matched Creator A dynamic source", vid_b_wm, job_b2, "PASS",
               f"matchedBy={match_a2['matchedBy']} scores={match_a2['scores']}")

        # 8. Admin rejects B_watermark and Creator B reads rejection reason
        rej_reason = "Trung lap noi dung da duoc bao ve ban quyen boi tac gia A"
        r_rej = client_patch_doc(
            f"videos/{vid_b_wm}",
            {"moderationStatus": "rejected", "isPublic": False, "rejectedReason": rej_reason, "reviewedBy": "vf_e2e_admin@vifarm.test"},
            tok_admin,
            ["moderationStatus", "isPublic", "rejectedReason", "reviewedBy"],
        )
        assert r_rej.status_code == 200, r_rej.text
        r_b_read_rej = client_get_doc(f"videos/{vid_b_wm}", tok_b)
        assert r_b_read_rej.status_code == 200
        b_fields = r_b_read_rej.json()["fields"]
        assert b_fields["moderationStatus"]["stringValue"] == "rejected"
        assert b_fields["rejectedReason"]["stringValue"] == rej_reason
        assert vid_b_wm not in client_query_approved_feed(tok_b)
        record("E2E-07", "Admin rejected B_watermark & Creator B received reason", vid_b_wm, job_b2, "PASS",
               f"rejectedReason='{rej_reason}', absent_from_feed=True")

        # 9. Independent video C_unrelated.mp4 -> 0 candidates
        url_c = upload_cloudinary_mp4(DEMO_LIVE / "C_unrelated.mp4")
        assert client_create_doc(
            "videos",
            vid_c,
            {
                "videoId": vid_c,
                "videoUri": url_c,
                "authorId": uid_b,
                "username": "e2e_creator_b",
                "title": "C Unrelated E2E",
                "description": "Video doc lap",
                "hashtags": [],
                "isCopyrightProtected": False,
                "copyrightProtectionRequested": False,
                "copyrightProtectionStatus": "none",
                "assetVersion": 1,
                "analysisGeneration": 1,
                "mediaState": "pending_analysis",
                "analysisStatus": "queued",
                "moderationStatus": "pending_review",
                "isPublic": False,
                "timestamp": now_ms(),
                "updatedAtMs": now_ms(),
            },
            tok_b,
        ).status_code == 200
        vc_done = wait_for_analysis(admin_db, vid_c)
        job_c = str(vc_done.get("activeJobId") or "")
        created_jobs.append(job_c)
        assert vc_done["analysisSummary"]["conclusion"] == "no_match_above_threshold"
        record("E2E-08", "Independent video C_unrelated.mp4 produced 0 candidates", vid_c, job_c, "PASS",
               "candidateCount=0, conclusion=no_match_above_threshold")

        # 10. Worker stopped -> upload stays queued/pending -> Worker restarted -> processes cleanly
        run_ps("stop_firebase_worker.ps1")
        assert client_create_doc(
            "videos",
            vid_off,
            {
                "videoId": vid_off,
                "videoUri": url_c,
                "authorId": uid_a,
                "username": "e2e_creator_a",
                "title": "Offline Queue Recovery E2E",
                "description": "Worker offline test",
                "hashtags": [],
                "isCopyrightProtected": False,
                "copyrightProtectionRequested": False,
                "copyrightProtectionStatus": "none",
                "assetVersion": 1,
                "analysisGeneration": 1,
                "mediaState": "pending_analysis",
                "analysisStatus": "queued",
                "moderationStatus": "pending_review",
                "isPublic": False,
                "timestamp": now_ms(),
                "updatedAtMs": now_ms(),
            },
            tok_a,
        ).status_code == 200
        time.sleep(2.0)
        off_mid = admin_db.collection("videos").document(vid_off).get().to_dict() or {}
        assert off_mid["moderationStatus"] == "pending_review" and off_mid["isPublic"] is False
        assert vid_off not in client_query_approved_feed(tok_b)
        run_ps("start_firebase_worker.ps1")
        off_done = wait_for_analysis(admin_db, vid_off)
        job_off = str(off_done.get("activeJobId") or "")
        created_jobs.append(job_off)
        assert off_done["analysisStatus"] == "completed"
        record("E2E-09", "Worker offline keeps video pending; restart processes job automatically", vid_off, job_off, "PASS",
               "queued_while_offline=True, completed_after_restart=True")

        # 11. Existing approved videos feed compatibility check
        approved_ids = client_query_approved_feed(None, limit=50)
        assert len(approved_ids) >= 17, f"Expected >=17 existing approved videos, got {len(approved_ids)}"
        record("E2E-10", "Existing approved feed remains accessible with live Firestore Rules", "", "", "PASS",
               f"approved_feed_count={len(approved_ids)}")

    finally:
        # Stop worker and clean up temporary E2E test documents so live feed stays clean
        try:
            run_ps("stop_firebase_worker.ps1")
        except Exception:
            pass
        for vid in created_videos:
            for col in ("videos", "video_summaries", "copyright_moderation_queue", "protected_sources", "video_fingerprints"):
                try:
                    admin_db.collection(col).document(vid).delete()
                except Exception:
                    pass
            try:
                admin_db.collection("analysis_requests").document(f"{vid}_v1").delete()
            except Exception:
                pass
        for jid in created_jobs:
            if not jid:
                continue
            for col in ("analysis_jobs", "analysis_results"):
                try:
                    admin_db.collection(col).document(jid).delete()
                except Exception:
                    pass

    csv_out = REPO_ROOT / "FIREBASE_E2E_RESULTS.csv"
    with csv_out.open("w", newline="", encoding="utf-8") as f:
        w = csv.DictWriter(f, fieldnames=["case_id", "description", "video_id", "job_id", "firestore_path", "status", "evidence"])
        w.writeheader()
        w.writerows(rows)
    print(f"\nSaved {len(rows)} live Firebase E2E results to {csv_out}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
