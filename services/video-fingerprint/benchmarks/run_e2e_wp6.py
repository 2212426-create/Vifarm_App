"""Live E2E Test Suite (WP6) for ViFarm Copyright Integration.

Runs end-to-end tests against a real HTTP Coordinator + real CPU Copyright Worker
using Dataset v1.0 Gallery (100 sources), Open-Set real MP4s, and Demo Kit cases.
Outputs `E2E_TEST_RESULTS.csv` and worker logs.
"""
from __future__ import annotations

import argparse
import concurrent.futures
import csv
import json
import os
import shutil
import sys
import tempfile
import threading
import time
import urllib.error
import urllib.request
import zipfile
from pathlib import Path
from typing import Any

import cv2
import numpy as np

SERVICE_DIR = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(SERVICE_DIR))

from config import DEFAULT_DATASET_DIR, DEFAULT_MODEL_DIR, DEFAULT_RUNTIME_DIR
from gallery_indexer import build_gallery_index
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
    extra_headers: dict[str, str] | None = None,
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
    if extra_headers:
        headers.update(extra_headers)
    req = urllib.request.Request(url, data=data, headers=headers, method=method)
    try:
        with urllib.request.urlopen(req, timeout=30) as resp:
            raw = resp.read()
            ctype = resp.headers.get("Content-Type", "")
            if "application/json" in ctype or raw.startswith(b"{"):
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
        base_url,
        "POST",
        "/api/v1/auth/login",
        payload={"username": username, "password": password},
    )
    assert code == 200, f"Login failed for {username}: {code} {body}"
    return body["token"]


def upload_and_enqueue(
    base_url: str,
    token: str,
    mp4_path: Path,
    *,
    video_id: str,
    title: str,
    is_copyright_protected: bool = False,
) -> tuple[int, dict[str, Any], float]:
    t0 = time.perf_counter()
    raw = mp4_path.read_bytes()
    code, media_res = http_json(
        base_url,
        "POST",
        "/api/v1/media/upload",
        token=token,
        raw_bytes=raw,
        content_type="video/mp4",
    )
    assert code == 201, f"media/upload failed: {code} {media_res}"
    code, enq_res = http_json(
        base_url,
        "POST",
        "/api/v1/videos/upload-complete",
        token=token,
        payload={
            "videoId": video_id,
            "storageObject": media_res["storageObject"],
            "objectGeneration": media_res["objectGeneration"],
            "title": title,
            "description": f"E2E WP6 {title} #nongnghiep",
            "hashtags": ["nongnghiep"],
            "topic": "farming_experience",
            "isCopyrightProtected": is_copyright_protected,
            "expectedSha256": media_res["serverSha256"],
        },
    )
    return code, enq_res, (time.perf_counter() - t0) * 1000.0


def poll_until_done(
    base_url: str,
    token: str,
    video_id: str,
    timeout_sec: float = 90.0,
) -> dict[str, Any]:
    deadline = time.perf_counter() + timeout_sec
    last: dict[str, Any] = {}
    while time.perf_counter() < deadline:
        code, body = http_json(base_url, "GET", f"/api/v1/videos/{video_id}/status", token=token)
        assert code == 200, f"status failed for {video_id}: {code} {body}"
        last = body
        if body.get("analysisStatus") in ("completed", "error") or body.get("jobStatus") in ("completed", "failed", "dead_letter"):
            return body
        time.sleep(0.35)
    raise TimeoutError(f"Timeout polling video {video_id}: last={last}")


def build_variant_video(src_mp4: Path, dst_mp4: Path) -> None:
    """Create a real re-encoded & watermarked variant using OpenCV so SHA-256 differs."""
    cap = cv2.VideoCapture(str(src_mp4))
    assert cap.isOpened(), f"Cannot open {src_mp4}"
    fps = float(cap.get(cv2.CAP_PROP_FPS) or 25.0)
    w = int(cap.get(cv2.CAP_PROP_FRAME_WIDTH) or 320)
    h = int(cap.get(cv2.CAP_PROP_FRAME_HEIGHT) or 240)
    out = cv2.VideoWriter(str(dst_mp4), cv2.VideoWriter_fourcc(*"mp4v"), fps, (w, h))
    assert out.isOpened(), f"Cannot open VideoWriter for {dst_mp4}"
    try:
        while True:
            ok, frame = cap.read()
            if not ok:
                break
            cv2.putText(frame, "REUP-WM", (16, max(36, h - 20)), cv2.FONT_HERSHEY_SIMPLEX, 0.8, (255, 255, 255), 2)
            out.write(frame)
    finally:
        cap.release()
        out.release()


def build_overlength_video(src_mp4: Path, dst_mp4: Path, target_seconds: float = 65.0) -> None:
    """Create a real 65-second MP4 from the first decoded frame of src_mp4 to test >60s cap."""
    cap = cv2.VideoCapture(str(src_mp4))
    assert cap.isOpened()
    ok, frame = cap.read()
    cap.release()
    assert ok and frame is not None
    small = cv2.resize(frame, (160, 120))
    fps = 2.0
    total_frames = int(target_seconds * fps)
    out = cv2.VideoWriter(str(dst_mp4), cv2.VideoWriter_fourcc(*"mp4v"), fps, (160, 120))
    assert out.isOpened()
    try:
        for _ in range(total_frames):
            out.write(small)
    finally:
        out.release()


def run_suite(
    base_url: str,
    dataset_dir: Path,
    csv_out: Path,
) -> list[dict[str, Any]]:
    tok_a = login_demo(base_url, "creator_a", "vf_demo_pass_a")
    tok_b = login_demo(base_url, "creator_b", "vf_demo_pass_b")
    tok_adm = login_demo(base_url, "admin_demo", "vf_admin_pass_1")

    demo_cases_path = dataset_dir / "DEMO_CASES.json"
    demo_kit_zip = dataset_dir / "DEMO_KIT.zip"
    openset_zip = dataset_dir / "ViFarm_Dataset_v1.0_OpenSet.zip"
    demo_meta = json.loads(demo_cases_path.read_text(encoding="utf-8"))

    results: list[dict[str, Any]] = []
    temp_dir = Path(tempfile.mkdtemp(prefix="vf_e2e_wp6_"))
    try:
        with zipfile.ZipFile(demo_kit_zip, "r") as zf:
            zf.extractall(temp_dir / "demo_kit")
        with zipfile.ZipFile(openset_zip, "r") as zf:
            openset_rel = "sources/agriculture/156720340.mp4"
            zf.extract(openset_rel, temp_dir / "openset")
        orig_openset = temp_dir / "openset" / openset_rel
        reup_wm = temp_dir / "openset_wm_variant.mp4"
        over_65s = temp_dir / "overlength_65s.mp4"
        corrupt_mp4 = temp_dir / "corrupt_stream.mp4"
        build_variant_video(orig_openset, reup_wm)
        build_overlength_video(orig_openset, over_65s, target_seconds=65.0)
        corrupt_mp4.write_bytes(b"INVALID_MP4_HEADER_CORRUPT_BYTES" * 200)

        def record(tc_id: str, group: str, expected: str, actual: str, passed: bool, elapsed_ms: float, job_id: str = "", notes: str = "") -> None:
            row = {
                "test_id": tc_id,
                "category": group,
                "expected": expected,
                "actual": actual,
                "passed": "PASS" if passed else "FAIL",
                "elapsed_ms": round(elapsed_ms, 2),
                "job_id": job_id,
                "notes": notes,
            }
            results.append(row)
            print(f"[{row['passed']}] {tc_id} ({elapsed_ms:.0f}ms): {actual}")

        # ------------------------------------------------------------------
        # WP3 Flow: Clean Open-Set Upload -> Admin Approve+Protect -> Reup Catch -> Revoke
        # ------------------------------------------------------------------
        t0 = time.perf_counter()
        v_clean_id = f"e2e_wp3_orig_{int(time.time())}"
        _, enq1, _ = upload_and_enqueue(
            base_url, tok_a, orig_openset,
            video_id=v_clean_id,
            title="WP3 Video Goc Creator A",
            is_copyright_protected=True,
        )
        st1 = poll_until_done(base_url, tok_a, v_clean_id)
        _, pub_before = http_json(base_url, "GET", "/api/v1/feed/public")
        pub_ids_before = {item["videoId"] for item in pub_before["videos"]}
        ok1 = (
            st1.get("conclusion") == "no_match_above_threshold"
            and st1.get("candidateCount") == 0
            and st1.get("moderationStatus") == "pending_review"
            and st1.get("isPublic") is False
            and v_clean_id not in pub_ids_before
            and st1.get("copyrightProtectionStatus") == "pending_approval"
        )
        record(
            "E2E-01_WP3_CLEAN_ORIGINAL_PENDING",
            "wp3_dynamic_protection",
            "no_match_above_threshold, isPublic=false, pending_approval",
            f"conclusion={st1.get('conclusion')}, isPublic={st1.get('isPublic')}, cp={st1.get('copyrightProtectionStatus')}",
            ok1,
            (time.perf_counter() - t0) * 1000.0,
            job_id=enq1["jobId"],
        )

        # E2E-02: Admin approves with dynamic copyright protection enabled
        t0 = time.perf_counter()
        code, dec = http_json(
            base_url, "POST", f"/api/v1/admin/moderation/{v_clean_id}/decide",
            token=tok_adm,
            payload={"decision": "approved", "note": "WP3 Approve + Protect", "registerProtection": True},
        )
        _, pub_after = http_json(base_url, "GET", "/api/v1/feed/public")
        pub_ids_after = {item["videoId"] for item in pub_after["videos"]}
        stream_code, _ = http_json(base_url, "GET", f"/api/v1/media/public/{v_clean_id}")
        _, prot_list = http_json(base_url, "GET", "/api/v1/admin/protected-sources", token=tok_adm)
        active_prot_ids = {p["source_video_id"] for p in prot_list.get("items", []) if p["status"] == "active"}
        ok2 = (
            code == 200
            and dec.get("isPublic") is True
            and dec.get("copyrightProtectionStatus") == "protected"
            and v_clean_id in pub_ids_after
            and stream_code == 200
            and v_clean_id in active_prot_ids
        )
        record(
            "E2E-02_WP3_ADMIN_APPROVE_AND_PROTECT",
            "wp3_dynamic_protection",
            "isPublic=true, stream=200, in vf-protected-dynamic-v1",
            f"isPublic={dec.get('isPublic')}, stream={stream_code}, cp={dec.get('copyrightProtectionStatus')}",
            ok2,
            (time.perf_counter() - t0) * 1000.0,
            job_id=enq1["jobId"],
        )

        # E2E-03: Creator B exact re-upload caught dynamically & isolated from Public Feed
        t0 = time.perf_counter()
        v_reup_exact = f"e2e_wp3_reup_exact_{int(time.time())}"
        _, enq3, _ = upload_and_enqueue(
            base_url, tok_b, orig_openset,
            video_id=v_reup_exact,
            title="WP3 Creator B Exact Reup",
            is_copyright_protected=False,
        )
        st3 = poll_until_done(base_url, tok_b, v_reup_exact)
        _, adm_q3 = http_json(base_url, "GET", "/api/v1/admin/moderation/queue", token=tok_adm)
        match_q3 = next((x for x in adm_q3["items"] if x["video_id"] == v_reup_exact), None)
        dyn_cands3 = [c for c in (match_q3 or {}).get("candidates", []) if c.get("sourceKind") == "dynamic_protected"]
        ok3 = (
            st3.get("conclusion") == "similarity_candidates_found"
            and st3.get("isPublic") is False
            and len(dyn_cands3) >= 1
            and dyn_cands3[0].get("sourceVideoId") == v_clean_id
        )
        record(
            "E2E-03_WP3_CREATOR_B_EXACT_REUP_CAUGHT",
            "wp3_dynamic_protection",
            "caught against dynamic_protected, isPublic=false",
            f"conclusion={st3.get('conclusion')}, dynCands={len(dyn_cands3)}, isPublic={st3.get('isPublic')}",
            ok3,
            (time.perf_counter() - t0) * 1000.0,
            job_id=enq3["jobId"],
        )

        # Reject exact reup cleanly
        http_json(
            base_url, "POST", f"/api/v1/admin/moderation/{v_reup_exact}/decide",
            token=tok_adm, payload={"decision": "rejected", "note": "Trung lap noi dung Creator A"},
        )

        # E2E-04: Creator B watermarked/re-encoded variant caught visually by Worker
        t0 = time.perf_counter()
        v_reup_wm = f"e2e_wp3_reup_wm_{int(time.time())}"
        _, enq4, _ = upload_and_enqueue(
            base_url, tok_b, reup_wm,
            video_id=v_reup_wm,
            title="WP3 Creator B Watermark Variant",
            is_copyright_protected=False,
        )
        st4 = poll_until_done(base_url, tok_b, v_reup_wm)
        _, adm_q4 = http_json(base_url, "GET", "/api/v1/admin/moderation/queue", token=tok_adm)
        match_q4 = next((x for x in adm_q4["items"] if x["video_id"] == v_reup_wm), None)
        dyn_cands4 = [c for c in (match_q4 or {}).get("candidates", []) if c.get("sourceKind") == "dynamic_protected"]
        ok4 = (
            st4.get("conclusion") == "similarity_candidates_found"
            and st4.get("isPublic") is False
            and len(dyn_cands4) >= 1
            and dyn_cands4[0].get("sourceVideoId") == v_clean_id
        )
        record(
            "E2E-04_WP3_CREATOR_B_VARIANT_CAUGHT",
            "wp3_dynamic_protection",
            "visual match against dynamic_protected, candidate_only",
            f"conclusion={st4.get('conclusion')}, matchedBy={(dyn_cands4[0].get('matchedBy') if dyn_cands4 else [])}",
            ok4,
            (time.perf_counter() - t0) * 1000.0,
            job_id=enq4["jobId"],
        )

        # ------------------------------------------------------------------
        # 7 Demo Kit Cases via live Coordinator + Worker HTTP upload
        # ------------------------------------------------------------------
        for case in demo_meta["cases"]:
            demo_id = case["demo_id"]
            src_file = temp_dir / "demo_kit" / case["query_path_in_kit"]
            vid = f"e2e_{demo_id.lower()}_{int(time.time())}"
            t0 = time.perf_counter()
            _, enq_d, _ = upload_and_enqueue(
                base_url, tok_a, src_file,
                video_id=vid,
                title=demo_id,
                is_copyright_protected=False,
            )
            st_d = poll_until_done(base_url, tok_a, vid)
            _, res_d = http_json(base_url, "GET", f"/api/v1/admin/results/{enq_d['jobId']}", token=tok_adm)
            cands = res_d.get("candidates", [])
            cand_ids = [c.get("sourceVideoId") for c in cands]
            ref_id = case["source_id"]

            if demo_id == "DEMO_07_SHORT_INSERT_MISSED":
                passed = (
                    st_d.get("moderationStatus") == "pending_review"
                    and ref_id not in cand_ids
                    and "short_insert_not_supported" in (st_d.get("limitations") or [])
                )
            else:
                passed = (
                    st_d.get("moderationStatus") == "pending_review"
                    and st_d.get("isPublic") is False
                    and ref_id in cand_ids
                )
            record(
                f"E2E_{demo_id}",
                case["category"],
                f"ref={ref_id} detected={demo_id != 'DEMO_07_SHORT_INSERT_MISSED'}, pending_review",
                f"conclusion={st_d.get('conclusion')}, cands={cand_ids}, isPublic={st_d.get('isPublic')}",
                passed,
                (time.perf_counter() - t0) * 1000.0,
                job_id=enq_d["jobId"],
                notes=f"limitations={','.join(st_d.get('limitations') or [])}",
            )

        # ------------------------------------------------------------------
        # E2E-12: Admin revokes dynamic protection -> reupload no longer matches Creator A
        # ------------------------------------------------------------------
        t0 = time.perf_counter()
        rc, rev_res = http_json(
            base_url, "POST", f"/api/v1/admin/copyright/{v_clean_id}/revoke",
            token=tok_adm, payload={"reason": "E2E WP3 Revoke Test"},
        )
        v_after_rev = f"e2e_wp3_after_rev_{int(time.time())}"
        _, enq_rev, _ = upload_and_enqueue(
            base_url, tok_b, orig_openset,
            video_id=v_after_rev,
            title="After Revoke Check",
            is_copyright_protected=False,
        )
        st_rev = poll_until_done(base_url, tok_b, v_after_rev)
        ok_rev = (
            rc == 200
            and rev_res.get("copyrightProtectionStatus") == "revoked"
            and st_rev.get("conclusion") == "no_match_above_threshold"
        )
        record(
            "E2E-12_WP3_REVOKE_PROTECTION",
            "wp3_revoke",
            "copyrightProtectionStatus=revoked, next upload no_match_above_threshold",
            f"status={rev_res.get('copyrightProtectionStatus')}, nextConclusion={st_rev.get('conclusion')}",
            ok_rev,
            (time.perf_counter() - t0) * 1000.0,
            job_id=enq_rev["jobId"],
        )

        # ------------------------------------------------------------------
        # E2E-13: Duplicate upload retry idempotency
        # ------------------------------------------------------------------
        t0 = time.perf_counter()
        idem_vid = f"e2e_idem_{int(time.time())}"
        _, m_res = http_json(
            base_url, "POST", "/api/v1/media/upload", token=tok_a,
            raw_bytes=orig_openset.read_bytes(), content_type="video/mp4",
        )
        payload_idem = {
            "videoId": idem_vid,
            "storageObject": m_res["storageObject"],
            "objectGeneration": m_res["objectGeneration"],
            "title": "Idempotency Check",
            "description": "idem",
            "hashtags": [],
            "topic": "farming_experience",
            "isCopyrightProtected": False,
        }
        c1, e1 = http_json(base_url, "POST", "/api/v1/videos/upload-complete", token=tok_a, payload=payload_idem)
        c2, e2 = http_json(base_url, "POST", "/api/v1/videos/upload-complete", token=tok_a, payload=payload_idem)
        ok_idem = (c1 == 201 and c2 == 201 and e1["jobId"] == e2["jobId"] and e2["createdNewJob"] is False)
        record(
            "E2E-13_DUPLICATE_RETRY_IDEMPOTENCY",
            "resilience",
            "same jobId returned, createdNewJob=false on retry",
            f"job1={e1['jobId']}, job2={e2['jobId']}, createdNewJob2={e2['createdNewJob']}",
            ok_idem,
            (time.perf_counter() - t0) * 1000.0,
            job_id=e1["jobId"],
        )

        # ------------------------------------------------------------------
        # E2E-14: Concurrent uploads by Creator A & Creator B
        # ------------------------------------------------------------------
        t0 = time.perf_counter()
        conc_a = f"e2e_conc_a_{int(time.time())}"
        conc_b = f"e2e_conc_b_{int(time.time())}"
        with concurrent.futures.ThreadPoolExecutor(max_workers=2) as pool:
            fa = pool.submit(upload_and_enqueue, base_url, tok_a, orig_openset, video_id=conc_a, title="Concurrent A")
            fb = pool.submit(upload_and_enqueue, base_url, tok_b, reup_wm, video_id=conc_b, title="Concurrent B")
            _, ea, _ = fa.result()
            _, eb, _ = fb.result()
        sa = poll_until_done(base_url, tok_a, conc_a)
        sb = poll_until_done(base_url, tok_b, conc_b)
        ok_conc = (
            ea["jobId"] != eb["jobId"]
            and sa.get("analysisStatus") == "completed"
            and sb.get("analysisStatus") == "completed"
        )
        record(
            "E2E-14_CONCURRENT_UPLOADS",
            "concurrency",
            "both complete with distinct jobIds without DB lock",
            f"jobA={ea['jobId']}, jobB={eb['jobId']}",
            ok_conc,
            (time.perf_counter() - t0) * 1000.0,
            job_id=f"{ea['jobId']}|{eb['jobId']}",
        )

        # ------------------------------------------------------------------
        # E2E-15: >60s upload duration cap enforced server-side
        # ------------------------------------------------------------------
        t0 = time.perf_counter()
        v_65 = f"e2e_over65s_{int(time.time())}"
        c_65, e_65, _ = upload_and_enqueue(
            base_url, tok_a, over_65s, video_id=v_65, title="Over 60s video",
        )
        ok_65 = False
        actual_65 = f"enqueueCode={c_65}"
        if c_65 == 400:
            ok_65 = True
            actual_65 = f"HTTP 400 {e_65.get('error')}"
        else:
            st_65 = poll_until_done(base_url, tok_a, v_65)
            actual_65 = f"jobStatus={st_65.get('jobStatus')}, err={st_65.get('safeError')}, isPublic={st_65.get('isPublic')}"
            ok_65 = (
                st_65.get("jobStatus") in ("failed", "dead_letter")
                and st_65.get("isPublic") is False
            )
        record(
            "E2E-15_DURATION_OVER_60S_REJECTED",
            "validation_and_error",
            "rejected or analysis failed with isPublic=false",
            actual_65,
            ok_65,
            (time.perf_counter() - t0) * 1000.0,
            job_id=e_65.get("jobId", ""),
        )

        # ------------------------------------------------------------------
        # E2E-16: Corrupted MP4 safe failure (stays locked, never public)
        # ------------------------------------------------------------------
        t0 = time.perf_counter()
        v_corr = f"e2e_corrupt_{int(time.time())}"
        _, enq_corr, _ = upload_and_enqueue(
            base_url, tok_a, corrupt_mp4, video_id=v_corr, title="Corrupted MP4",
        )
        st_corr = poll_until_done(base_url, tok_a, v_corr)
        ok_corr = (
            st_corr.get("mediaState") in ("invalid", "analysis_failed")
            and st_corr.get("isPublic") is False
            and st_corr.get("jobStatus") in ("failed", "dead_letter")
        )
        record(
            "E2E-16_CORRUPTED_VIDEO_SAFE_FAIL",
            "validation_and_error",
            "mediaState=invalid|analysis_failed, jobStatus=dead_letter|failed, isPublic=false",
            f"mediaState={st_corr.get('mediaState')}, jobStatus={st_corr.get('jobStatus')}, isPublic={st_corr.get('isPublic')}",
            ok_corr,
            (time.perf_counter() - t0) * 1000.0,
            job_id=enq_corr["jobId"],
        )

        # ------------------------------------------------------------------
        # E2E-17: Security & access isolation (WP5)
        # ------------------------------------------------------------------
        t0 = time.perf_counter()
        c_spoof, _ = http_json(
            base_url, "GET", "/api/v1/admin/moderation/queue",
            extra_headers={"X-Actor-Role": "admin", "X-Actor-Id": "attacker"},
        )
        c_cr_adm, _ = http_json(base_url, "GET", "/api/v1/admin/moderation/queue", token=tok_a)
        c_cross, _ = http_json(base_url, "GET", f"/api/v1/videos/{v_corr}/status", token=tok_b)
        c_priv_stream, _ = http_json(base_url, "GET", f"/api/v1/media/public/{v_reup_wm}")
        ok_sec = (c_spoof == 401 and c_cr_adm == 403 and c_cross == 403 and c_priv_stream == 403)
        record(
            "E2E-17_SECURITY_AUTH_ISOLATION",
            "security_wp5",
            "spoof=401, creator->admin=403, crossUser=403, pendingPublicMedia=403",
            f"spoof={c_spoof}, creator->admin={c_cr_adm}, crossUser={c_cross}, pendingMedia={c_priv_stream}",
            ok_sec,
            (time.perf_counter() - t0) * 1000.0,
        )

    finally:
        shutil.rmtree(temp_dir, ignore_errors=True)

    csv_out.parent.mkdir(parents=True, exist_ok=True)
    with csv_out.open("w", newline="", encoding="utf-8") as fh:
        writer = csv.DictWriter(
            fh,
            fieldnames=["test_id", "category", "expected", "actual", "passed", "elapsed_ms", "job_id", "notes"],
        )
        writer.writeheader()
        writer.writerows(results)
    return results


def main() -> None:
    parser = argparse.ArgumentParser(description="Run VF-AI-004 WP6 Live E2E Suite")
    parser.add_argument("--coordinator-url", default="")
    parser.add_argument("--runtime-dir", default=str(DEFAULT_RUNTIME_DIR))
    parser.add_argument("--dataset-dir", default=str(DEFAULT_DATASET_DIR))
    parser.add_argument("--model-dir", default=str(DEFAULT_MODEL_DIR))
    parser.add_argument("--csv-out", default=str(SERVICE_DIR / "E2E_TEST_RESULTS.csv"))
    args = parser.parse_args()

    os.environ.setdefault("VF_WORKER_SECRET", DEFAULT_WORKER_SECRET)

    if args.coordinator_url:
        rows = run_suite(args.coordinator_url, Path(args.dataset_dir), Path(args.csv_out))
    else:
        e2e_runtime = Path(args.runtime_dir).parent / "runtime_e2e_wp6"
        if e2e_runtime.exists():
            shutil.rmtree(e2e_runtime)
        e2e_runtime.mkdir(parents=True, exist_ok=True)
        # Build or copy clean indexed Gallery 100/100 into isolated E2E DB so demo coordinator.db stays spotless
        base_db = Path(args.runtime_dir) / "coordinator.db"
        base_blobs = Path(args.runtime_dir) / "blobs"
        if base_db.exists() and base_blobs.exists():
            shutil.copy2(base_db, e2e_runtime / "coordinator.db")
            shutil.copytree(base_blobs, e2e_runtime / "blobs", dirs_exist_ok=True)
        else:
            build_gallery_index(
                dataset_dir=Path(args.dataset_dir),
                runtime_dir=e2e_runtime,
                model_dir=Path(args.model_dir),
            )

        store = CoordinatorStore(e2e_runtime)
        loader = LockedDinov2Loader(args.model_dir)
        loader.verify_artifacts()
        srv, base_url, _ = start_background_server(store, loader, host="127.0.0.1", port=0)

        stop_evt = threading.Event()
        worker = CopyrightWorker(store, model_dir=args.model_dir)
        worker.preload_model()

        def worker_loop() -> None:
            while not stop_evt.is_set():
                out = worker.process_one()
                if out is None:
                    stop_evt.wait(0.2)

        wthread = threading.Thread(target=worker_loop, daemon=True)
        wthread.start()
        try:
            rows = run_suite(base_url, Path(args.dataset_dir), Path(args.csv_out))
        finally:
            stop_evt.set()
            wthread.join(timeout=5)
            srv.shutdown()
            srv.server_close()

    passed_count = sum(1 for r in rows if r["passed"] == "PASS")
    total = len(rows)
    print(f"\nE2E SUMMARY: {passed_count}/{total} PASSED -> {args.csv_out}")
    if passed_count != total:
        sys.exit(1)


if __name__ == "__main__":
    main()
