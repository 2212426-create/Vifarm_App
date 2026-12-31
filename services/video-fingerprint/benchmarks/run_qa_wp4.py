"""Independent QA Resilience & Data Safety Verification Suite (VF-AI-005 WP4)."""
from __future__ import annotations

import csv
import json
import os
import shutil
import sqlite3
import sys
import tempfile
import threading
import time
import urllib.error
import urllib.request
import zipfile
from pathlib import Path
from typing import Any

SERVICE_DIR = Path(__file__).resolve().parents[1]
REPO_ROOT = SERVICE_DIR.parent.parent
sys.path.insert(0, str(SERVICE_DIR))

from config import DEFAULT_MODEL_DIR, DEFAULT_RUNTIME_DIR
from pipeline import LockedDinov2Loader
from server import DEFAULT_WORKER_SECRET, start_background_server
from store import CoordinatorStore
from worker import CopyrightWorker


def http_json(
    base_url: str,
    method: str,
    path: str,
    *,
    token: str | None = None,
    payload: dict[str, Any] | None = None,
    raw_bytes: bytes | None = None,
    content_type: str = "application/json",
) -> tuple[int, Any]:
    url = f"{base_url.rstrip('/')}{path}"
    headers: dict[str, str] = {}
    data: bytes | None = None
    if payload is not None:
        data = json.dumps(payload).encode("utf-8")
        headers["Content-Type"] = "application/json"
    elif raw_bytes is not None:
        data = raw_bytes
        headers["Content-Type"] = content_type
    if token:
        headers["Authorization"] = f"Bearer {token}"
    req = urllib.request.Request(url, data=data, headers=headers, method=method)
    try:
        with urllib.request.urlopen(req, timeout=30) as resp:
            raw = resp.read()
            if (resp.headers.get("Content-Type", "").startswith("application/json")) or raw.startswith(b"{"):
                return resp.status, json.loads(raw.decode("utf-8"))
            return resp.status, raw
    except urllib.error.HTTPError as err:
        raw = err.read()
        try:
            return err.code, json.loads(raw.decode("utf-8"))
        except Exception:
            return err.code, {"raw": raw.decode("utf-8", errors="replace")}


def login_demo(base_url: str, username: str, password: str) -> str:
    code, body = http_json(
        base_url, "POST", "/api/v1/auth/login",
        payload={"username": username, "password": password},
    )
    assert code == 200, f"Login failed: {code} {body}"
    return body["token"]


def upload_and_enqueue(
    base_url: str,
    token: str,
    mp4_path: Path,
    *,
    video_id: str,
    title: str,
    is_copyright_protected: bool = False,
) -> tuple[int, dict[str, Any]]:
    raw = mp4_path.read_bytes()
    code, media_res = http_json(
        base_url, "POST", "/api/v1/media/upload",
        token=token, raw_bytes=raw, content_type="video/mp4",
    )
    assert code == 201, f"media/upload failed: {code} {media_res}"
    return http_json(
        base_url, "POST", "/api/v1/videos/upload-complete",
        token=token,
        payload={
            "videoId": video_id,
            "storageObject": media_res["storageObject"],
            "objectGeneration": media_res["objectGeneration"],
            "title": title,
            "description": f"QA WP4 {title}",
            "hashtags": ["qa"],
            "topic": "farming_experience",
            "isCopyrightProtected": is_copyright_protected,
            "expectedSha256": media_res["serverSha256"],
        },
    )


def main() -> None:
    os.environ.setdefault("VF_WORKER_SECRET", DEFAULT_WORKER_SECRET)
    qa_runtime = SERVICE_DIR / "runtime_qa_wp4"
    if qa_runtime.exists():
        shutil.rmtree(qa_runtime)
    qa_runtime.mkdir(parents=True, exist_ok=True)

    # Restore from verified clean snapshot (or runtime/)
    clean_db = SERVICE_DIR / "runtime_clean_backup" / "coordinator.db"
    src_db = clean_db if clean_db.exists() else (DEFAULT_RUNTIME_DIR / "coordinator.db")
    shutil.copy2(src_db, qa_runtime / "coordinator.db")
    shutil.copytree(DEFAULT_RUNTIME_DIR / "blobs", qa_runtime / "blobs", dirs_exist_ok=True)

    demo_live = REPO_ROOT / "DEMO_LIVE"
    a_mp4 = demo_live / "A_original.mp4"
    b_exact_mp4 = demo_live / "B_exact_copy.mp4"
    b_wm_mp4 = demo_live / "B_watermark.mp4"
    assert a_mp4.exists() and b_wm_mp4.exists(), "DEMO_LIVE must exist before running WP4 QA"

    rows: list[dict[str, Any]] = []

    def add_row(tc_id: str, group: str, expected: str, actual: str, status: str, elapsed_ms: float, notes: str = "") -> None:
        rows.append({
            "test_id": tc_id,
            "group": group,
            "expected": expected,
            "actual": actual,
            "status": status,
            "elapsed_ms": round(elapsed_ms, 2),
            "notes": notes,
        })
        print(f"[{status}] {tc_id} ({elapsed_ms:.0f}ms): {actual}")

    loader = LockedDinov2Loader(DEFAULT_MODEL_DIR)
    loader.verify_artifacts()
    store = CoordinatorStore(qa_runtime)
    srv, base_url, _ = start_background_server(store, loader, host="127.0.0.1", port=0)

    try:
        tok_a = login_demo(base_url, "creator_a", "vf_demo_pass_a")
        tok_b = login_demo(base_url, "creator_b", "vf_demo_pass_b")
        tok_adm = login_demo(base_url, "admin_demo", "vf_admin_pass_1")

        # 1. Worker stopped BEFORE receiving job + policy blocks approving analyzing video
        t0 = time.perf_counter()
        vid_q = "qa_worker_stopped_before"
        c1, e1 = upload_and_enqueue(base_url, tok_a, a_mp4, video_id=vid_q, title="Stopped Worker Job", is_copyright_protected=True)
        code_premature, body_premature = http_json(
            base_url, "POST", f"/api/v1/admin/moderation/{vid_q}/decide",
            token=tok_adm, payload={"decision": "approved", "note": "Should be blocked"},
        )
        _, feed_pre = http_json(base_url, "GET", "/api/v1/feed/public")
        code_pub_stream_pre, _ = http_json(base_url, "GET", f"/api/v1/media/public/{vid_q}")
        ok_pre = (
            c1 == 201 and e1["jobStatus"] == "queued" and e1["isPublic"] is False
            and code_premature == 400
            and vid_q not in {v["videoId"] for v in feed_pre["videos"]}
            and code_pub_stream_pre == 403
        )
        add_row(
            "QA-RES-01_WORKER_STOPPED_BEFORE_JOB_AND_POLICY_BLOCK",
            "resilience_and_policy",
            "queued, approve_while_pending=400, feed=absent, stream=403",
            f"jobStatus={e1['jobStatus']}, prematureApprove={code_premature}, stream={code_pub_stream_pre}",
            "PASS" if ok_pre else "FAIL",
            (time.perf_counter() - t0) * 1000.0,
        )

        # Now start worker to process vid_q cleanly
        w1 = CopyrightWorker(store, worker_id="qa-w1", model_dir=DEFAULT_MODEL_DIR)
        w1.preload_model()
        out_q = w1.process_one()
        _, st_q = http_json(base_url, "GET", f"/api/v1/videos/{vid_q}/status", token=tok_a)
        add_row(
            "QA-RES-02_WORKER_CATCHES_QUEUED_AFTER_START",
            "resilience",
            "completed on start, pending_review, conclusion=no_match_above_threshold",
            f"job={out_q['jobId'] if out_q else None}, analysis={st_q.get('analysisStatus')}, conclusion={st_q.get('conclusion')}",
            "PASS" if (out_q and st_q.get("analysisStatus") == "completed" and st_q.get("conclusion") == "no_match_above_threshold") else "FAIL",
            (time.perf_counter() - t0) * 1000.0,
        )

        # 2. Worker stops MID-PROCESSING (claimed lease expires) -> restarted worker reclaims & finishes cleanly
        t0 = time.perf_counter()
        vid_mid = "qa_worker_mid_crash"
        _, e_mid = upload_and_enqueue(base_url, tok_a, b_wm_mp4, video_id=vid_mid, title="Mid-Crash Reclaim")
        # Claim job with expired lease and NEVER commit (simulating worker crash mid-inference)
        claimed = store.claim_next_job("qa-crashed-worker", lease_seconds=0.5, now_epoch=time.time() - 5.0)
        assert claimed and claimed["video_id"] == vid_mid and claimed["attempt"] == 1
        w_restarted = CopyrightWorker(store, worker_id="qa-w-restarted", model_dir=DEFAULT_MODEL_DIR)
        w_restarted.preload_model()
        out_mid = w_restarted.process_one()
        _, st_mid = http_json(base_url, "GET", f"/api/v1/videos/{vid_mid}/status", token=tok_a)
        job_row = store._connect().execute("SELECT attempt, worker_id, status FROM analysis_jobs WHERE job_id=?", (claimed["job_id"],)).fetchone()
        ok_mid = (
            job_row is not None
            and int(job_row["attempt"]) == 2
            and job_row["worker_id"] == "qa-w-restarted"
            and out_mid is not None
            and st_mid.get("analysisStatus") == "completed"
            and st_mid.get("isPublic") is False
        )
        add_row(
            "QA-RES-03_WORKER_STOP_MID_PROCESSING_RECLAIM",
            "resilience",
            "expired lease reclaimed at attempt=2 by restarted worker, analysis=completed, isPublic=false",
            f"attempt={job_row['attempt'] if job_row else None}, worker={job_row['worker_id'] if job_row else None}, analysis={st_mid.get('analysisStatus')}",
            "PASS" if ok_mid else "FAIL",
            (time.perf_counter() - t0) * 1000.0,
        )

        # 3. Coordinator restart persistence + WP3 approve + Worker restart preserves/reloads dynamic index
        t0 = time.perf_counter()
        c_dec, dec_a = http_json(
            base_url, "POST", f"/api/v1/admin/moderation/{vid_q}/decide",
            token=tok_adm, payload={"decision": "approved", "note": "QA Approve Protect", "registerProtection": True},
        )
        assert c_dec == 200 and dec_a["copyrightProtectionStatus"] == "protected"
        srv.shutdown()
        srv.server_close()
        # Boot brand new store & server against same qa_runtime DB (simulates Coordinator restart!)
        store2 = CoordinatorStore(qa_runtime)
        srv2, base_url2, _ = start_background_server(store2, loader, host="127.0.0.1", port=0)
        try:
            tok_adm2 = login_demo(base_url2, "admin_demo", "vf_admin_pass_1")
            tok_b2 = login_demo(base_url2, "creator_b", "vf_demo_pass_b")
            _, feed_restarted = http_json(base_url2, "GET", "/api/v1/feed/public")
            _, prot_restarted = http_json(base_url2, "GET", "/api/v1/admin/protected-sources", token=tok_adm2)
            ok_coord_restart = (
                vid_q in {v["videoId"] for v in feed_restarted["videos"]}
                and vid_q in {p["source_video_id"] for p in prot_restarted["items"] if p["status"] == "active"}
            )
            add_row(
                "QA-RES-04_COORDINATOR_RESTART_PERSISTENCE",
                "resilience",
                "public_videos & dynamic_protected_sources persist across server restart",
                f"inFeed={vid_q in {v['videoId'] for v in feed_restarted['videos']}}, inDynamic={vid_q in {p['source_video_id'] for p in prot_restarted['items']}}",
                "PASS" if ok_coord_restart else "FAIL",
                (time.perf_counter() - t0) * 1000.0,
            )

            # Upload B_watermark while Worker restarts with fresh process/instance -> verify dynamic index auto-loaded
            t0 = time.perf_counter()
            vid_reup = "qa_reup_after_restart"
            _, enq_reup = upload_and_enqueue(base_url2, tok_b2, b_wm_mp4, video_id=vid_reup, title="Reup B watermark")
            w2 = CopyrightWorker(store2, worker_id="qa-w2-restarted", model_dir=DEFAULT_MODEL_DIR)
            w2.preload_model()
            out_reup = w2.process_one()
            cands_reup = out_reup["result"]["candidates"] if out_reup else []
            ok_dyn_reup = any(c["sourceVideoId"] == vid_q and c["sourceKind"] == "dynamic_protected" for c in cands_reup)
            add_row(
                "QA-RES-05_WORKER_RESTART_RELOADS_DYNAMIC_INDEX",
                "resilience",
                "new worker instance catches B_watermark against protected A",
                f"cands={[c['sourceVideoId'] for c in cands_reup]}",
                "PASS" if ok_dyn_reup else "FAIL",
                (time.perf_counter() - t0) * 1000.0,
            )

            # 4. Revoke protection clears stale worker cache immediately on next check + policy blocks approving failed job
            t0 = time.perf_counter()
            c_rev, _ = http_json(
                base_url2, "POST", f"/api/v1/admin/copyright/{vid_q}/revoke",
                token=tok_adm2, payload={"reason": "QA Revoke Test"},
            )
            vid_post_rev = "qa_post_revoke_check"
            upload_and_enqueue(base_url2, tok_b2, b_exact_mp4, video_id=vid_post_rev, title="Post Revoke Exact")
            # Process with EXISTING w2 (tests _dynamic_stamp cache invalidation in same worker instance!)
            out_post_rev = w2.process_one()
            post_cands = out_post_rev["result"]["candidates"] if out_post_rev else ["UNEXPECTED"]
            add_row(
                "QA-SEC-01_REVOKE_INVALIDATES_STALE_CANDIDATE_CACHE",
                "data_safety",
                "revoked dynamic source omitted immediately from same worker instance",
                f"revokeCode={c_rev}, postRevokeCands={post_cands}",
                "PASS" if (c_rev == 200 and post_cands == []) else "FAIL",
                (time.perf_counter() - t0) * 1000.0,
            )

            # 5. Unavailable model fails safely -> policy blocks approving analysis_failed/invalid video
            t0 = time.perf_counter()
            bad_model_dir = qa_runtime / "missing_model_dir"
            bad_model_dir.mkdir(parents=True, exist_ok=True)
            vid_nomodel = "qa_model_unavailable"
            upload_and_enqueue(base_url2, tok_a, a_mp4, video_id=vid_nomodel, title="Missing Model Test")
            w_bad = CopyrightWorker(store2, worker_id="qa-w-nomodel", model_dir=bad_model_dir)
            out_bad = w_bad.process_one()
            # Force dead_letter by exhausting attempts or verify retry_wait + non-public + blocked approve
            c_app_bad, _ = http_json(
                base_url2, "POST", f"/api/v1/admin/moderation/{vid_nomodel}/decide",
                token=tok_adm2, payload={"decision": "approved", "note": "Cannot approve without completed analysis"},
            )
            _, st_bad = http_json(base_url2, "GET", f"/api/v1/videos/{vid_nomodel}/status", token=tok_a)
            ok_nomodel = (
                out_bad and out_bad.get("failed") is True
                and out_bad["error"]["code"] == "MODEL_LOAD_FAILED"
                and c_app_bad == 400
                and st_bad.get("isPublic") is False
            )
            add_row(
                "QA-RES-06_MODEL_UNAVAILABLE_SAFE_FAIL_AND_BLOCKED_APPROVE",
                "resilience_and_policy",
                "MODEL_LOAD_FAILED, admin approve blocked=400, isPublic=false",
                f"errCode={out_bad['error']['code'] if out_bad else None}, approveCode={c_app_bad}, isPublic={st_bad.get('isPublic')}",
                "PASS" if ok_nomodel else "FAIL",
                (time.perf_counter() - t0) * 1000.0,
            )

            # 6. Static check: zero mock copyright/auto-approve in Local Demo Flutter & Admin Web flow
            t0 = time.perf_counter()
            up_txt = (REPO_ROOT / "apps/mobile-flutter/lib/features/video_upload/providers/upload_provider.dart").read_text(encoding="utf-8")
            mod_txt = (REPO_ROOT / "apps/admin-web/src/pages/Moderation.tsx").read_text(encoding="utf-8")
            no_mock_ok = (
                "evaluateCopyrightRisk" not in up_txt
                and "mockAnalyzeVideo" not in up_txt
                and "ai_approved_auto" not in mod_txt
            )
            add_row(
                "QA-SEC-02_NO_MOCK_COPYRIGHT_OR_AUTO_APPROVE",
                "data_safety",
                "evaluateCopyrightRisk/mockAnalyzeVideo removed from UploadNotifier; no auto-approve in Moderation.tsx",
                f"clean={no_mock_ok}",
                "PASS" if no_mock_ok else "FAIL",
                (time.perf_counter() - t0) * 1000.0,
            )
        finally:
            srv2.shutdown()
            srv2.server_close()
    finally:
        if srv:
            try:
                srv.shutdown()
                srv.server_close()
            except Exception:
                pass
        shutil.rmtree(qa_runtime, ignore_errors=True)

    out_json = SERVICE_DIR / "qa_wp4_resilience_results.json"
    out_json.write_text(json.dumps(rows, indent=2, ensure_ascii=False), encoding="utf-8")
    passed = sum(1 for r in rows if r["status"] == "PASS")
    print(f"\nWP4 RESILIENCE & DATA SAFETY: {passed}/{len(rows)} PASSED -> {out_json}")
    if passed != len(rows):
        sys.exit(1)


if __name__ == "__main__":
    main()
