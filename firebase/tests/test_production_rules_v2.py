"""Full Proposed Production Firestore Rules Security Verification Suite (VF-V2-009-R1 WP2).

Runs directly against the FULL 1,246-line proposed production ruleset
(1,217 live production lines from ruleset 80fef021 + 29 narrowed Copyright V2 lines).
"""
from __future__ import annotations

import csv
import datetime
import os
import sys
from pathlib import Path
from typing import Any

import requests
from google.auth.credentials import AnonymousCredentials
from google.cloud import firestore as gcf

PROJECT_ID = os.environ.get("GCLOUD_PROJECT", "mytiktokclone-f9789")
AUTH_URL = "http://127.0.0.1:9099"
FS_URL = "http://127.0.0.1:8080"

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
    params: dict[str, Any] = {}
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
    run_id = os.environ.get(
        "VF_RUN_ID",
        "vf_v2_009_r1_" + datetime.datetime.now(datetime.timezone.utc).strftime("%Y%m%dT%H%M%SZ"),
    )
    requests.delete(f"{FS_URL}/emulator/v1/projects/{PROJECT_ID}/databases/(default)/documents", timeout=10)

    uid_a, tok_a = create_auth_user("prod_creator_a@vifarm.test")
    uid_b, tok_b = create_auth_user("prod_creator_b@vifarm.test")
    uid_mod, tok_mod = create_auth_user("prod_moderator@vifarm.test")
    uid_admin, tok_admin = create_auth_user("prod_admin@vifarm.test")
    uid_banned_admin, tok_banned_admin = create_auth_user("prod_banned_admin@vifarm.test")

    fs_set_owner(f"users/{uid_a}", {"userId": uid_a, "username": "creator_a", "role": "user", "status": "active"})
    fs_set_owner(f"users/{uid_b}", {"userId": uid_b, "username": "creator_b", "role": "user", "status": "active"})
    fs_set_owner(f"users/{uid_mod}", {"userId": uid_mod, "username": "mod_vf", "role": "moderator", "status": "active"})
    fs_set_owner(f"users/{uid_admin}", {"userId": uid_admin, "username": "admin_vf", "role": "admin", "status": "active"})
    fs_set_owner(
        f"users/{uid_banned_admin}",
        {"userId": uid_banned_admin, "username": "banned_admin", "role": "admin", "status": "banned"},
    )

    # Seed representative production documents
    fs_set_owner("videos/vid_pub_active", {
        "videoId": "vid_pub_active",
        "authorId": uid_a,
        "moderationStatus": "approved",
        "isPublic": True,
        "status": "active",
    })
    fs_set_owner("videos/vid_approved_private", {
        "videoId": "vid_approved_private",
        "authorId": uid_a,
        "moderationStatus": "approved",
        "isPublic": False,
        "status": "active",
    })
    fs_set_owner("videos/vid_approved_deleted", {
        "videoId": "vid_approved_deleted",
        "authorId": uid_a,
        "moderationStatus": "approved",
        "isPublic": True,
        "status": "deleted",
    })
    fs_set_owner("videos/vid_pending", {
        "videoId": "vid_pending",
        "authorId": uid_a,
        "moderationStatus": "pending_review",
        "isPublic": False,
        "status": "active",
    })
    fs_set_owner("videos/vid_restricted", {
        "videoId": "vid_restricted",
        "authorId": uid_a,
        "moderationStatus": "copyright_restricted",
        "isPublic": False,
        "status": "active",
    })
    fs_set_owner("analysis_results/job_1", {
        "jobId": "job_1",
        "videoId": "vid_pending",
        "authorId": uid_a,
        "conclusion": "no_match_above_threshold",
    })
    fs_set_owner("copyright_evidence_v2/job_v2_1", {
        "evidenceId": "job_v2_1",
        "videoId": "vid_pending",
        "authorId": uid_a,
        "assetVersion": 1,
        "algorithmVersion": "vf-hybrid-local-v2.0-frozen-rc1",
        "processingMode": "V2_SHADOW",
        "analysisStatus": "completed",
    })
    fs_set_owner("system_config/copyright_worker_status", {
        "workerId": "worker-prod-1",
        "status": "ready",
        "processingMode": "V2_SHADOW",
        "updatedAtMs": 1796410000000,
    })
    fs_set_owner("system_config/unrelated_secret_doc", {
        "secretFlag": True,
    })
    fs_set_owner("moderation_audit_logs/log_1", {
        "logId": "log_1",
        "videoId": "vid_restricted",
        "actorUid": uid_admin,
        "action": "AUTO_HOLD",
    })

    results: list[dict[str, Any]] = []

    def check(gate_id: str, category: str, description: str, expected_allow: bool, resp: requests.Response) -> None:
        allowed = 200 <= resp.status_code < 300
        passed = allowed == expected_allow
        results.append({
            "run_id": run_id,
            "ruleset_target": "proposed_production_firestore_r1.rules (1246 lines)",
            "gate_id": gate_id,
            "category": category,
            "description": description,
            "expected": "ALLOW" if expected_allow else "DENY",
            "actual": f"{'ALLOW' if allowed else 'DENY'} ({resp.status_code})",
            "status": "PASS" if passed else "FAIL",
            "detail": "" if passed else resp.text[:250],
        })
        print(f"[{'PASS' if passed else 'FAIL'}] {gate_id}: {description} -> HTTP {resp.status_code}")

    # --- 1. Production videos read/query isolation (3-filter policy: approved + isPublic + active) ---
    check("PROD-VID-01", "prod.videos", "Guest can read approved+isPublic+active video", True, fs_request("GET", "videos/vid_pub_active", None))
    check("PROD-VID-02", "prod.videos", "Block other user reading approved video with isPublic=false", False, fs_request("GET", "videos/vid_approved_private", tok_b))
    check("PROD-VID-03", "prod.videos", "Block other user reading deleted video even if approved+isPublic", False, fs_request("GET", "videos/vid_approved_deleted", tok_b))
    check("PROD-VID-04", "prod.videos", "Block other user reading pending_review video", False, fs_request("GET", "videos/vid_pending", tok_b))
    check("PROD-VID-05", "prod.videos", "Block guest reading copyright_restricted video", False, fs_request("GET", "videos/vid_restricted", None))
    check("PROD-VID-06", "prod.videos", "Owner can read own pending_review & copyright_restricted videos", True, fs_request("GET", "videos/vid_restricted", tok_a))
    check("PROD-VID-07", "prod.videos", "Block creator self-approving pending video", False, fs_request("PATCH", "videos/vid_pending", tok_a, {"moderationStatus": "approved", "isPublic": True}, update_mask=["moderationStatus", "isPublic"]))
    check("PROD-VID-08", "prod.videos", "Block hard-deleting videos even by admin (tombstone policy)", False, fs_request("DELETE", "videos/vid_pending", tok_admin))

    # Query policy: 3-filter query ALLOWED; 2-filter (missing status) or 1-filter (missing isPublic) DENIED
    r_q3 = requests.post(
        fs_query_url(),
        headers={"Authorization": f"Bearer {tok_b}"},
        json={
            "structuredQuery": {
                "from": [{"collectionId": "videos"}],
                "where": {
                    "compositeFilter": {
                        "op": "AND",
                        "filters": [
                            {"fieldFilter": {"field": {"fieldPath": "moderationStatus"}, "op": "EQUAL", "value": {"stringValue": "approved"}}},
                            {"fieldFilter": {"field": {"fieldPath": "isPublic"}, "op": "EQUAL", "value": {"booleanValue": True}}},
                            {"fieldFilter": {"field": {"fieldPath": "status"}, "op": "EQUAL", "value": {"stringValue": "active"}}},
                        ],
                    }
                },
                "limit": 10,
            }
        },
        timeout=10,
    )
    check("PROD-VID-09", "prod.queries", "Allow 3-filter public feed query (approved + isPublic + active)", True, r_q3)

    r_q2 = requests.post(
        fs_query_url(),
        headers={"Authorization": f"Bearer {tok_b}"},
        json={
            "structuredQuery": {
                "from": [{"collectionId": "videos"}],
                "where": {
                    "compositeFilter": {
                        "op": "AND",
                        "filters": [
                            {"fieldFilter": {"field": {"fieldPath": "moderationStatus"}, "op": "EQUAL", "value": {"stringValue": "approved"}}},
                            {"fieldFilter": {"field": {"fieldPath": "isPublic"}, "op": "EQUAL", "value": {"booleanValue": True}}},
                        ],
                    }
                },
                "limit": 10,
            }
        },
        timeout=10,
    )
    check("PROD-VID-10", "prod.queries", "Deny 2-filter query missing status=='active' under live prod policy", False, r_q2)

    r_q1 = requests.post(
        fs_query_url(),
        headers={"Authorization": f"Bearer {tok_b}"},
        json={
            "structuredQuery": {
                "from": [{"collectionId": "videos"}],
                "where": {"fieldFilter": {"field": {"fieldPath": "moderationStatus"}, "op": "EQUAL", "value": {"stringValue": "approved"}}},
                "limit": 10,
            }
        },
        timeout=10,
    )
    check("PROD-VID-11", "prod.queries", "Deny 1-filter query missing isPublic & status", False, r_q1)

    # --- 2. Production analysis_results / protected_sources / audit logs regression ---
    check("PROD-CORE-01", "prod.results", "Block creator reading raw analysis_results under live prod policy", False, fs_request("GET", "analysis_results/job_1", tok_a))
    check("PROD-CORE-02", "prod.results", "Allow moderator reading analysis_results", True, fs_request("GET", "analysis_results/job_1", tok_mod))
    check("PROD-CORE-03", "prod.results", "Block client writing analysis_results", False, fs_request("PATCH", "analysis_results/job_1", tok_admin, {"conclusion": "tampered"}, update_mask=["conclusion"]))
    check("PROD-CORE-04", "prod.protected", "Block non-admin creating protected_sources", False, fs_request("CREATE", "protected_sources/vid_pending", tok_a, {"videoId": "vid_pending", "authorId": uid_a, "status": "active"}))
    check("PROD-CORE-05", "prod.protected", "Allow admin creating protected_sources", True, fs_request("CREATE", "protected_sources/vid_pending", tok_admin, {"videoId": "vid_pending", "authorId": uid_a, "status": "active"}))
    check("PROD-CORE-06", "prod.audit", "Block deleting immutable moderation_audit_logs even by admin", False, fs_request("DELETE", "moderation_audit_logs/log_1", tok_admin))

    # --- 3. Copyright V2 evidence_v2 gates ---
    check("PROD-V2-01", "v2.evidence", "Block guest reading copyright_evidence_v2", False, fs_request("GET", "copyright_evidence_v2/job_v2_1", None))
    check("PROD-V2-02", "v2.evidence", "Block uploader reading copyright_evidence_v2", False, fs_request("GET", "copyright_evidence_v2/job_v2_1", tok_a))
    check("PROD-V2-03", "v2.evidence", "Block other user reading copyright_evidence_v2", False, fs_request("GET", "copyright_evidence_v2/job_v2_1", tok_b))
    check("PROD-V2-04", "v2.evidence", "Block banned admin reading copyright_evidence_v2", False, fs_request("GET", "copyright_evidence_v2/job_v2_1", tok_banned_admin))
    check("PROD-V2-05", "v2.evidence", "Allow active moderator reading copyright_evidence_v2", True, fs_request("GET", "copyright_evidence_v2/job_v2_1", tok_mod))
    check("PROD-V2-06", "v2.evidence", "Allow active admin reading copyright_evidence_v2", True, fs_request("GET", "copyright_evidence_v2/job_v2_1", tok_admin))
    check("PROD-V2-07", "v2.evidence", "Block even admin writing copyright_evidence_v2 (Worker Admin SDK only)", False, fs_request("PATCH", "copyright_evidence_v2/job_v2_1", tok_admin, {"analysisStatus": "tampered"}, update_mask=["analysisStatus"]))
    check("PROD-V2-08", "v2.evidence", "Block even admin deleting copyright_evidence_v2", False, fs_request("DELETE", "copyright_evidence_v2/job_v2_1", tok_admin))

    # --- 4. Narrowed system_config/copyright_worker gates ---
    check(
        "PROD-CFG-01", "v2.system_config",
        "Block regular user creating system_config/copyright_worker",
        False,
        fs_request("CREATE", "system_config/copyright_worker", tok_a, {
            "processingMode": "V1_ONLY", "updatedBy": "a", "updatedByUid": uid_a, "updatedAtMs": 1796410001000,
        }),
    )
    check(
        "PROD-CFG-02", "v2.system_config",
        "Block moderator creating system_config/copyright_worker (Admin only)",
        False,
        fs_request("CREATE", "system_config/copyright_worker", tok_mod, {
            "processingMode": "V1_ONLY", "updatedBy": "mod", "updatedByUid": uid_mod, "updatedAtMs": 1796410001000,
        }),
    )
    check(
        "PROD-CFG-03", "v2.system_config",
        "Block admin creating system_config/copyright_worker with invalid processingMode",
        False,
        fs_request("CREATE", "system_config/copyright_worker", tok_admin, {
            "processingMode": "AUTO_DELETE_ALL", "updatedBy": "admin", "updatedByUid": uid_admin, "updatedAtMs": 1796410001000,
        }),
    )
    check(
        "PROD-CFG-04", "v2.system_config",
        "Block admin injecting worker heartbeat/status fields into system_config/copyright_worker",
        False,
        fs_request("CREATE", "system_config/copyright_worker", tok_admin, {
            "processingMode": "V2_SHADOW", "updatedBy": "admin", "updatedByUid": uid_admin, "updatedAtMs": 1796410001000,
            "workerId": "forged", "status": "ready",
        }),
    )
    check(
        "PROD-CFG-05", "v2.system_config",
        "Block admin forging another updatedByUid",
        False,
        fs_request("CREATE", "system_config/copyright_worker", tok_admin, {
            "processingMode": "V2_SHADOW", "updatedBy": "admin", "updatedByUid": uid_a, "updatedAtMs": 1796410001000,
        }),
    )
    check(
        "PROD-CFG-06", "v2.system_config",
        "Allow admin creating system_config/copyright_worker with valid V2_SHADOW payload",
        True,
        fs_request("CREATE", "system_config/copyright_worker", tok_admin, {
            "processingMode": "V2_SHADOW", "updatedBy": "prod_admin@vifarm.test", "updatedByUid": uid_admin, "updatedAtMs": 1796410001000,
        }),
    )
    check(
        "PROD-CFG-07", "v2.system_config",
        "Allow admin switching processingMode to V1_ONLY (instant rollback)",
        True,
        fs_request("PATCH", "system_config/copyright_worker", tok_admin, {
            "processingMode": "V1_ONLY", "updatedBy": "prod_admin@vifarm.test", "updatedByUid": uid_admin, "updatedAtMs": 1796410002000,
        }, update_mask=["processingMode", "updatedBy", "updatedByUid", "updatedAtMs"]),
    )
    check(
        "PROD-CFG-08", "v2.system_config",
        "Allow admin switching processingMode to V2_ASSISTED_REVIEW",
        True,
        fs_request("PATCH", "system_config/copyright_worker", tok_admin, {
            "processingMode": "V2_ASSISTED_REVIEW", "updatedBy": "prod_admin@vifarm.test", "updatedByUid": uid_admin, "updatedAtMs": 1796410003000,
        }, update_mask=["processingMode", "updatedBy", "updatedByUid", "updatedAtMs"]),
    )
    check(
        "PROD-CFG-09", "v2.system_config",
        "Block admin deleting system_config/copyright_worker",
        False,
        fs_request("DELETE", "system_config/copyright_worker", tok_admin),
    )
    check("PROD-CFG-10", "v2.system_config", "Allow moderator reading system_config/copyright_worker", True, fs_request("GET", "system_config/copyright_worker", tok_mod))
    check("PROD-CFG-11", "v2.system_config", "Block regular user reading system_config/copyright_worker", False, fs_request("GET", "system_config/copyright_worker", tok_a))

    # --- 5. Worker-managed heartbeat protection & zero wildcard leakage ---
    check("PROD-HB-01", "v2.heartbeat", "Allow moderator reading system_config/copyright_worker_status", True, fs_request("GET", "system_config/copyright_worker_status", tok_mod))
    check("PROD-HB-02", "v2.heartbeat", "Block regular user reading system_config/copyright_worker_status", False, fs_request("GET", "system_config/copyright_worker_status", tok_a))
    check("PROD-HB-03", "v2.heartbeat", "Block even admin tampering with worker-managed copyright_worker_status", False, fs_request("PATCH", "system_config/copyright_worker_status", tok_admin, {"status": "forged"}, update_mask=["status"]))
    check("PROD-HB-04", "v2.heartbeat", "Block even admin deleting worker-managed copyright_worker_status", False, fs_request("DELETE", "system_config/copyright_worker_status", tok_admin))
    check("PROD-WILD-01", "v2.no_wildcard", "Block even admin reading arbitrary system_config/unrelated_secret_doc", False, fs_request("GET", "system_config/unrelated_secret_doc", tok_admin))
    check("PROD-WILD-02", "v2.no_wildcard", "Block even admin writing arbitrary system_config/unrelated_secret_doc", False, fs_request("PATCH", "system_config/unrelated_secret_doc", tok_admin, {"secretFlag": False}, update_mask=["secretFlag"]))

    out_override = os.environ.get("VF_PROD_SECURITY_CSV_OUT", "").strip()
    csv_path = Path(out_override) if out_override else (Path(__file__).resolve().parents[2] / "V2_PRODUCTION_SECURITY_RESULTS.csv")
    csv_path.parent.mkdir(parents=True, exist_ok=True)
    with csv_path.open("w", newline="", encoding="utf-8") as f:
        writer = csv.DictWriter(
            f,
            fieldnames=["run_id", "ruleset_target", "gate_id", "category", "description", "expected", "actual", "status", "detail"],
        )
        writer.writeheader()
        writer.writerows(results)

    failed = [x for x in results if x["status"] != "PASS"]
    print(f"\nProduction Proposed Rules Security Summary ({run_id}): {len(results) - len(failed)}/{len(results)} PASS, {len(failed)} FAIL")
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(run_suite())
