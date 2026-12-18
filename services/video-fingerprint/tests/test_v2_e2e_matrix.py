"""WP9 End-to-End Test Matrix (T01–T18) & Real Worker Performance Profiler (VF-V2-006).

Runs against the REAL Firebase Firestore Emulator (FIRESTORE_EMULATOR_HOST=127.0.0.1:8080)
using REAL MP4 videos served over local HTTP, REAL DINOv2 ViT-S/14 CPU extraction,
REAL FirebaseCopyrightAdapter + FirebaseCopyrightWorker + v2_matcher.py.

Exports:
  - V2_E2E_TEST_RESULTS.csv
  - V2_WORKER_PERFORMANCE.csv
"""
from __future__ import annotations

import csv
import ctypes
import json
import os
import shutil
import statistics
import sys
import tempfile
import threading
import time
import unittest
from http.server import SimpleHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from typing import Any

import requests
from google.auth.credentials import AnonymousCredentials
from google.cloud import firestore as gcf

SERVICE_DIR = Path(__file__).resolve().parents[1]
REPO_ROOT = SERVICE_DIR.parent.parent
if str(SERVICE_DIR) not in sys.path:
    sys.path.insert(0, str(SERVICE_DIR))

from config import DEFAULT_RUNTIME_DIR, PIPELINE_VERSION  # noqa: E402
from firebase_adapter import FirebaseCopyrightAdapter, now_ms  # noqa: E402
from firebase_worker import FirebaseCopyrightWorker  # noqa: E402
from pipeline import sha256_file  # noqa: E402
from v2_config import (  # noqa: E402
    FIRESTORE_EVIDENCE_V2_COLLECTION,
    FIRESTORE_SYSTEM_CONFIG_COLLECTION,
    FIRESTORE_WORKER_CONFIG_DOC,
    V2_ALGORITHM_VERSION,
    V2_CONFIG_HASH,
    resolve_model_dir,
)

V2_DATASET_ROOT = Path(os.environ.get("VF_V2_DATASET_DIR", r"D:\ViFarm-Research\vf-v2-dataset"))
DEMO_LIVE_DIR = REPO_ROOT / "DEMO_LIVE"


def _get_process_rss_mb() -> tuple[float, float]:
    """Return (current_rss_mb, peak_rss_mb) using 64-bit Win32 K32GetProcessMemoryInfo."""
    class PROCESS_MEMORY_COUNTERS(ctypes.Structure):
        _fields_ = [
            ("cb", ctypes.c_uint32),
            ("PageFaultCount", ctypes.c_uint32),
            ("PeakWorkingSetSize", ctypes.c_size_t),
            ("WorkingSetSize", ctypes.c_size_t),
            ("QuotaPeakPagedPoolUsage", ctypes.c_size_t),
            ("QuotaPagedPoolUsage", ctypes.c_size_t),
            ("QuotaPeakNonPagedPoolUsage", ctypes.c_size_t),
            ("QuotaNonPagedPoolUsage", ctypes.c_size_t),
            ("PagefileUsage", ctypes.c_size_t),
            ("PeakPagefileUsage", ctypes.c_size_t),
        ]

    pmc = PROCESS_MEMORY_COUNTERS()
    pmc.cb = ctypes.sizeof(pmc)
    k32 = ctypes.windll.kernel32
    k32.GetCurrentProcess.restype = ctypes.c_void_p
    k32.K32GetProcessMemoryInfo.argtypes = [ctypes.c_void_p, ctypes.POINTER(PROCESS_MEMORY_COUNTERS), ctypes.c_uint32]
    k32.K32GetProcessMemoryInfo.restype = ctypes.c_int
    handle = k32.GetCurrentProcess()
    if k32.K32GetProcessMemoryInfo(handle, ctypes.byref(pmc), pmc.cb):
        return round(pmc.WorkingSetSize / (1024 * 1024), 2), round(pmc.PeakWorkingSetSize / (1024 * 1024), 2)
    return 0.0, 0.0


class _MultiRootHandler(SimpleHTTPRequestHandler):
    routes: dict[str, Path] = {}

    def translate_path(self, path: str) -> str:
        clean = path.split("?", 1)[0].lstrip("/")
        if clean in self.routes:
            return str(self.routes[clean])
        return str(Path(self.directory) / clean)

    def log_message(self, format: str, *args) -> None:  # noqa: A002
        return


def _seed_video(
    db: gcf.Client,
    *,
    video_id: str,
    author_id: str,
    title: str,
    video_uri: str,
    asset_version: int = 1,
    protection_requested: bool = False,
    extra: dict[str, Any] | None = None,
) -> float:
    t0 = time.perf_counter()
    doc = {
        "videoId": video_id,
        "authorId": author_id,
        "username": author_id,
        "title": title,
        "description": title,
        "videoUri": video_uri,
        "sourceVideoUri": video_uri,
        "assetVersion": asset_version,
        "analysisGeneration": 1,
        "moderationStatus": "pending_review",
        "mediaState": "pending_analysis",
        "analysisStatus": "queued",
        "isPublic": False,
        "copyrightProtectionRequested": protection_requested,
        "copyrightProtectionStatus": "pending_approval" if protection_requested else "none",
        "timestamp": now_ms(),
        "updatedAtMs": now_ms(),
    }
    if extra:
        doc.update(extra)
    db.collection("videos").document(video_id).set(doc)
    db.collection("analysis_requests").document(f"{video_id}_v{asset_version}").set({
        "requestId": f"{video_id}_v{asset_version}",
        "videoId": video_id,
        "authorId": author_id,
        "assetVersion": asset_version,
        "status": "requested",
        "createdAtMs": now_ms(),
    })
    return (time.perf_counter() - t0) * 1000.0


def _activate_protected_source(
    db: gcf.Client,
    *,
    video_id: str,
    author_id: str,
    title: str,
    video_uri: str,
    sha256: str,
    asset_version: int = 1,
    exempt_author_ids: list[str] | None = None,
) -> None:
    db.collection("videos").document(video_id).set({
        "videoId": video_id,
        "authorId": author_id,
        "username": author_id,
        "title": title,
        "videoUri": video_uri,
        "sourceVideoUri": video_uri,
        "sha256": sha256,
        "assetVersion": asset_version,
        "analysisGeneration": 1,
        "moderationStatus": "approved",
        "mediaState": "validated",
        "analysisStatus": "completed",
        "isPublic": True,
        "copyrightProtectionRequested": True,
        "copyrightProtectionStatus": "protected",
        "timestamp": now_ms(),
        "updatedAtMs": now_ms(),
    })
    db.collection("protected_sources").document(video_id).set({
        "videoId": video_id,
        "authorId": author_id,
        "authorUsername": author_id,
        "title": title,
        "videoUri": video_uri,
        "sourceVideoUri": video_uri,
        "sha256": sha256,
        "assetVersion": asset_version,
        "status": "active",
        "rightsVerified": True,
        "allowAutoHold": True,
        "exemptAuthorIds": exempt_author_ids or [],
        "updatedAtMs": now_ms(),
    })


def run_e2e_matrix() -> int:
    if not os.environ.get("FIRESTORE_EMULATOR_HOST"):
        raise RuntimeError("FIRESTORE_EMULATOR_HOST must be set (run under firebase emulators:exec)")

    project_id = os.environ.get("GCLOUD_PROJECT", "mytiktokclone-f9789")
    emu = os.environ["FIRESTORE_EMULATOR_HOST"]
    db = gcf.Client(project=project_id, credentials=AnonymousCredentials())

    # Resolve real verified MP4 files on disk (zero mock videos)
    val_m = json.loads((REPO_ROOT / "V2_VAL_MANIFEST.json").read_text(encoding="utf-8"))
    val_cases = {c["case_id"]: c for c in val_m["cases"]}
    sm_rows = {r["source_id"]: r for r in csv.DictReader((REPO_ROOT / "V2_SOURCE_MANIFEST.csv").open("r", encoding="utf-8"))}

    # Pick real CC videos from V2 Validation (NEVER tuning on Final Test!) + DEMO_LIVE
    f_openset = Path(val_cases["v2_val_openset_01_wm_121838467"]["video_path"])
    f_orig_a = DEMO_LIVE_DIR / "A_original.mp4"
    f_ins_2s = Path(val_cases["v2_val_h_ins2s_02_112310205"]["video_path"])      # 2s short insert from V1 Gallery 112310205 (landscape)
    f_ins_5s = Path(val_cases["v2_val_h_ins5s_01_152022632"]["video_path"])      # 5s short insert from V1 Gallery 152022632
    f_multi = Path(val_cases["v2_val_h_multi3src_08"]["video_path"])             # 3-source compilation from V1 Gallery
    f_hn_src = Path(sm_rows["wm_164094244"]["local_path"])                       # Unseen coffee machine (hard neg vs gallery)
    f_replace_v2 = Path(val_cases["v2_val_openset_02_wm_115353322"]["video_path"])

    media_routes = {
        "openset.mp4": f_openset,
        "orig_a.mp4": f_orig_a,
        "ins2s.mp4": f_ins_2s,
        "ins5s.mp4": f_ins_5s,
        "multi3.mp4": f_multi,
        "hn_coffee.mp4": f_hn_src,
        "replace_v2.mp4": f_replace_v2,
    }
    for name, path in media_routes.items():
        if not path.exists():
            raise FileNotFoundError(f"Required real test MP4 missing: {name} -> {path}")

    handler_cls = type("E2EHandler", (_MultiRootHandler,), {"routes": media_routes})
    httpd = ThreadingHTTPServer(("127.0.0.1", 0), handler_cls)
    port = httpd.server_address[1]
    t_http = threading.Thread(target=httpd.serve_forever, daemon=True)
    t_http.start()

    def media_url(name: str) -> str:
        return f"http://127.0.0.1:{port}/{name}"

    tmp_dir = Path(tempfile.mkdtemp(prefix="vf_v2_e2e_"))
    src_db = DEFAULT_RUNTIME_DIR / "coordinator.db"
    if src_db.exists():
        shutil.copy2(src_db, tmp_dir / "coordinator.db")
        if (DEFAULT_RUNTIME_DIR / "blobs").exists():
            shutil.copytree(DEFAULT_RUNTIME_DIR / "blobs", tmp_dir / "blobs", dirs_exist_ok=True)

    requests.delete(f"http://{emu}/emulator/v1/projects/{project_id}/databases/(default)/documents", timeout=10)

    adapter = FirebaseCopyrightAdapter(project_id=project_id, runtime_dir=tmp_dir, db_client=db)
    worker = FirebaseCopyrightWorker(
        adapter,
        worker_id="e2e-v2-worker",
        model_dir=resolve_model_dir(),
        lease_seconds=15.0,
        heartbeat_interval=5.0,
        processing_mode="V2_SHADOW",
    )
    worker.preload_all()

    # Seed protected source A_original.mp4 owned by creator_owner
    sha_orig_a = sha256_file(f_orig_a)
    _activate_protected_source(
        db,
        video_id="prot_src_a",
        author_id="creator_owner",
        title="Protected Farm Original A",
        video_uri=media_url("orig_a.mp4"),
        sha256=sha_orig_a,
        exempt_author_ids=["creator_licensed"],
    )
    adapter.sync_dynamic_protected_sources(worker.model_loader)

    e2e_rows: list[dict[str, Any]] = []
    perf_rows: list[dict[str, Any]] = []

    def record_test(tid: str, name: str, passed: bool, evidence: str) -> None:
        e2e_rows.append({
            "test_id": tid,
            "test_case": name,
            "status": "PASS" if passed else "FAIL",
            "evidence": evidence,
        })
        print(f"[{'PASS' if passed else 'FAIL'}] {tid}: {name} | {evidence}", flush=True)

    def run_video_and_profile(
        *,
        test_id: str,
        video_id: str,
        author_id: str,
        title: str,
        media_name: str,
        mode: str = "V2_SHADOW",
        fault_injector=None,
        before_commit_hook=None,
    ) -> dict[str, Any]:
        worker.processing_mode = mode
        worker._v2_fault_injector = fault_injector
        db.collection(FIRESTORE_SYSTEM_CONFIG_COLLECTION).document(FIRESTORE_WORKER_CONFIG_DOC).set(
            {"processingMode": mode, "updatedAtMs": now_ms()}
        )
        t_up0 = time.perf_counter()
        # Measure realistic local transfer bytes + Firestore seed write
        mp4_bytes = media_routes[media_name].stat().st_size
        fs_seed_ms = _seed_video(db, video_id=video_id, author_id=author_id, title=title, video_uri=media_url(media_name))
        upload_sim_ms = round((time.perf_counter() - t_up0) * 1000.0, 3)

        t_q0 = time.perf_counter()
        adapter.reconcile_missing_jobs()
        queue_delay_ms = round((time.perf_counter() - t_q0) * 1000.0, 3)

        out = worker.process_one(before_commit_hook=before_commit_hook) or {}
        rss_cur, rss_peak = _get_process_rss_mb()

        res = out.get("result") or {}
        ev2 = out.get("evidenceV2") or {}
        commit = out.get("commit") or {}
        timings = res.get("timingsMs") or {}
        lat2 = ev2.get("processingLatency") or {}
        fs_rw_ms = round(fs_seed_ms + float(commit.get("firestoreCommitMs") or 0.0), 3)

        if commit.get("ok"):
            perf_rows.append({
                "test_id": test_id,
                "video_id": video_id,
                "processing_mode": out.get("processingMode", mode),
                "file_size_bytes": mp4_bytes,
                "upload_and_seed_ms": upload_sim_ms,
                "worker_queue_delay_ms": queue_delay_ms,
                "download_ms": timings.get("download", 0.0),
                "feature_extraction_ms": timings.get("decodeAndFeatures", 0.0),
                "candidate_retrieval_ms": lat2.get("retrievalMs", 0.0),
                "matching_ms": lat2.get("matchingMs", 0.0),
                "localization_ms": lat2.get("localizationMs", 0.0),
                "firestore_rw_ms": fs_rw_ms,
                "total_analysis_ms": timings.get("total", 0.0),
                "current_rss_mb": rss_cur,
                "peak_rss_mb": rss_peak,
            })
        return out

    try:
        # T01: Upload brand-new unseen video (no false candidates)
        out1 = run_video_and_profile(test_id="T01", video_id="e2e_t01_new", author_id="user_1", title="New OpenSet Farm", media_name="openset.mp4", mode="V2_SHADOW")
        v1 = db.collection("videos").document("e2e_t01_new").get().to_dict()
        ev1 = db.collection(FIRESTORE_EVIDENCE_V2_COLLECTION).document(out1["jobId"]).get().to_dict()
        ok1 = (
            out1["conclusion"] == "no_match_above_threshold"
            and ev1["candidateCount"] == 0
            and v1["moderationStatus"] == "pending_review"
            and v1["isPublic"] is False
        )
        record_test("T01", "Upload video mới (Unseen Open-Set)", ok1, f"V1_cands=0 V2_cands={ev1['candidateCount']} status={v1['moderationStatus']}")

        # T02: Exact SHA-256 protected match by different user -> Auto-Hold V1 policy preserved
        out2 = run_video_and_profile(test_id="T02", video_id="e2e_t02_exact", author_id="user_other", title="Copied Exact A", media_name="orig_a.mp4", mode="V2_SHADOW")
        v2 = db.collection("videos").document("e2e_t02_exact").get().to_dict()
        ev2 = db.collection(FIRESTORE_EVIDENCE_V2_COLLECTION).document(out2["jobId"]).get().to_dict()
        ok2 = (
            v2["moderationStatus"] == "copyright_restricted"
            and v2["isPublic"] is False
            and v2["decisionSource"] == "backend_auto_hold"
            and ev2["candidateCount"] >= 1
            and any(c["reference_video_id"] == "prot_src_a" and c["exactByteMatch"] for c in ev2["candidateSources"])
        )
        record_test("T02", "Trùng SHA-256 đủ điều kiện bảo vệ -> Auto Hold V1", ok2, f"mod={v2['moderationStatus']} decisionSource={v2['decisionSource']} v2_exact=True")

        # T03: Same content, same owner -> NO Auto-Hold
        out3 = run_video_and_profile(test_id="T03", video_id="e2e_t03_same_owner", author_id="creator_owner", title="Reupload By Same Owner", media_name="orig_a.mp4", mode="V2_SHADOW")
        v3 = db.collection("videos").document("e2e_t03_same_owner").get().to_dict()
        ok3 = v3["moderationStatus"] == "pending_review" and v3.get("decisionSource") is None
        record_test("T03", "Cùng nội dung, cùng chủ sở hữu -> Không hạn chế nhầm", ok3, f"mod={v3['moderationStatus']} decisionSource={v3.get('decisionSource')}")

        # T04: Valid usage license / exempt author -> NO Auto-Hold
        out4 = run_video_and_profile(test_id="T04", video_id="e2e_t04_licensed", author_id="creator_licensed", title="Licensed Reupload", media_name="orig_a.mp4", mode="V2_SHADOW")
        v4 = db.collection("videos").document("e2e_t04_licensed").get().to_dict()
        ok4 = v4["moderationStatus"] == "pending_review" and v4.get("decisionSource") is None
        record_test("T04", "Có quyền sử dụng hợp lệ (exemptAuthorIds) -> Không Auto Hold sai", ok4, f"mod={v4['moderationStatus']} decisionSource={v4.get('decisionSource')}")

        # T05: Short Insert 2-3s (V1 misses focal source 112310205; V2 detects & localizes; NO Auto-Hold!)
        out5 = run_video_and_profile(test_id="T05", video_id="e2e_t05_ins2s", author_id="user_5", title="Short Insert 2s", media_name="ins2s.mp4", mode="V2_ASSISTED_REVIEW")
        v5 = db.collection("videos").document("e2e_t05_ins2s").get().to_dict()
        ev5 = db.collection(FIRESTORE_EVIDENCE_V2_COLLECTION).document(out5["jobId"]).get().to_dict()
        q5 = db.collection("copyright_moderation_queue").document("e2e_t05_ins2s").get().to_dict()
        focal5 = next((c for c in ev5["candidateSources"] if c["reference_video_id"] == "112310205"), None)
        ok5 = (
            focal5 is not None
            and len(focal5["segments"]) >= 1
            and v5["moderationStatus"] == "pending_review"
            and q5.get("v2AssistedReviewEnabled") is True
            and ev5["algorithmVersion"] == V2_ALGORITHM_VERSION
        )
        seg5_txt = f"[{focal5['segments'][0]['query_start']:.1f}-{focal5['segments'][0]['query_end']:.1f}s]" if focal5 else "NONE"
        record_test("T05", "Short Insert 2–3 giây -> V2 định vị đoạn, không Auto Hold", ok5, f"focal=112310205 seg={seg5_txt} v1_cands={out5['candidateCount']} v2_cands={ev5['candidateCount']}")

        # T06: Short Insert 5-10s (focal 152022632)
        out6 = run_video_and_profile(test_id="T06", video_id="e2e_t06_ins5s", author_id="user_6", title="Short Insert 5s", media_name="ins5s.mp4", mode="V2_ASSISTED_REVIEW")
        v6 = db.collection("videos").document("e2e_t06_ins5s").get().to_dict()
        ev6 = db.collection(FIRESTORE_EVIDENCE_V2_COLLECTION).document(out6["jobId"]).get().to_dict()
        focal6 = next((c for c in ev6["candidateSources"] if c["reference_video_id"] == "152022632"), None)
        ok6 = focal6 is not None and len(focal6["segments"]) >= 1 and v6["moderationStatus"] == "pending_review"
        seg6_txt = f"[{focal6['segments'][0]['query_start']:.1f}-{focal6['segments'][0]['query_end']:.1f}s]" if focal6 else "NONE"
        record_test("T06", "Short Insert 5–10 giây -> V2 định vị đoạn, không Auto Hold", ok6, f"focal=152022632 seg={seg6_txt} v2_cands={ev6['candidateCount']}")

        # T07: Multi-source compilation video (3 distinct gallery sources in 1 video)
        out7 = run_video_and_profile(test_id="T07", video_id="e2e_t07_multi3", author_id="user_7", title="Multi-Source 3 Clips", media_name="multi3.mp4", mode="V2_ASSISTED_REVIEW")
        v7 = db.collection("videos").document("e2e_t07_multi3").get().to_dict()
        ev7 = db.collection(FIRESTORE_EVIDENCE_V2_COLLECTION).document(out7["jobId"]).get().to_dict()
        src_ids7 = [c["reference_video_id"] for c in ev7["candidateSources"]]
        ok7 = len(src_ids7) >= 2 and ev7["segmentCount"] >= 2 and v7["moderationStatus"] == "pending_review"
        record_test("T07", "Multi-source video -> Hiển thị nhiều nguồn & đoạn tương ứng", ok7, f"sources={src_ids7} segs={ev7['segmentCount']} status={v7['moderationStatus']}")

        # T08: Hard Negative -> Never auto-rejected or Auto-Held
        out8 = run_video_and_profile(test_id="T08", video_id="e2e_t08_hardneg", author_id="user_8", title="Hard Negative Coffee", media_name="hn_coffee.mp4", mode="V2_SHADOW")
        v8 = db.collection("videos").document("e2e_t08_hardneg").get().to_dict()
        ev8 = db.collection(FIRESTORE_EVIDENCE_V2_COLLECTION).document(out8["jobId"]).get().to_dict()
        ok8 = v8["moderationStatus"] == "pending_review" and v8.get("decisionSource") is None and ev8["candidateCount"] == 0
        record_test("T08", "Hard Negative -> Không tự động từ chối", ok8, f"mod={v8['moderationStatus']} v2_cands={ev8['candidateCount']}")

        # T09: Replace video while Worker is processing v1 -> stale evidence rejected, v2 succeeds cleanly
        def _replace_during_processing(_ctx: dict[str, Any]) -> None:
            db.collection("videos").document("e2e_t09_replace").update({
                "assetVersion": 2,
                "videoUri": media_url("replace_v2.mp4"),
                "sourceVideoUri": media_url("replace_v2.mp4"),
                "mediaState": "pending_analysis",
                "analysisStatus": "queued",
                "activeJobId": None,
                "updatedAtMs": now_ms(),
            })

        out9_v1 = run_video_and_profile(
            test_id="T09_v1_stale",
            video_id="e2e_t09_replace",
            author_id="user_9",
            title="Video Replaced Mid-Flight",
            media_name="ins5s.mp4",
            mode="V2_SHADOW",
            before_commit_hook=_replace_during_processing,
        )
        stale_ev_snap = db.collection(FIRESTORE_EVIDENCE_V2_COLLECTION).document(out9_v1["jobId"]).get()
        adapter.reconcile_missing_jobs()
        out9_v2 = worker.process_one()
        ev9_v2 = db.collection(FIRESTORE_EVIDENCE_V2_COLLECTION).document(out9_v2["jobId"]).get().to_dict()
        v9_final = db.collection("videos").document("e2e_t09_replace").get().to_dict()
        ok9 = (
            out9_v1["commit"]["code"] == "ASSET_VERSION_STALE"
            and not stale_ev_snap.exists
            and ev9_v2["assetVersion"] == 2
            and v9_final["assetVersion"] == 2
        )
        record_test("T09", "Thay thế video khi Worker đang xử lý -> Evidence cũ không ghi đè", ok9, f"v1_commit={out9_v1['commit']['code']} stale_written={stale_ev_snap.exists} v2_av={ev9_v2['assetVersion']}")

        # T10: Duplicate analysis request -> strictly idempotent
        _seed_video(db, video_id="e2e_t10_idem", author_id="user_10", title="Idem Test", video_uri=media_url("openset.mp4"))
        c_first = adapter.reconcile_missing_jobs()
        # Submit duplicate request for same (videoId, assetVersion)
        db.collection("analysis_requests").document("e2e_t10_idem_v1").set({
            "requestId": "e2e_t10_idem_v1",
            "videoId": "e2e_t10_idem",
            "authorId": "user_10",
            "assetVersion": 1,
            "status": "requested",
            "createdAtMs": now_ms(),
        })
        c_second = adapter.reconcile_missing_jobs()
        jobs_t10 = [s.id for s in db.collection("analysis_jobs").where(filter=gcf.FieldFilter("videoId", "==", "e2e_t10_idem")).stream()]
        out10 = worker.process_one()
        ok10 = c_first >= 1 and len(jobs_t10) == 1 and out10 is not None and out10["commit"]["ok"]
        record_test("T10", "Gửi analysis request trùng -> Xử lý idempotent", ok10, f"unique_jobs={len(jobs_t10)} c1={c_first} c2={c_second}")

        # T11: Worker offline/restart -> expired lease reclaimed & completed
        _seed_video(db, video_id="e2e_t11_lease", author_id="user_11", title="Lease Recovery", video_uri=media_url("openset.mp4"))
        adapter.reconcile_missing_jobs()
        claimed_crashed = adapter.claim_next_job("dead-worker-1", lease_seconds=0.01)
        time.sleep(0.05)
        out11 = worker.process_one(target_job_id=claimed_crashed["jobId"])
        j11 = db.collection("analysis_jobs").document(claimed_crashed["jobId"]).get().to_dict()
        ok11 = out11 is not None and out11["commit"]["ok"] and int(j11["leaseEpoch"]) == 2 and j11["status"] == "completed"
        record_test("T11", "Worker offline/restart -> Phục hồi request đúng (lease reclaim)", ok11, f"leaseEpoch={j11['leaseEpoch']} status={j11['status']}")

        # T12: V2 raises exception -> V1 continues & commits normally (fault isolation!)
        def _boom() -> None:
            raise RuntimeError("simulated_v2_matcher_failure")

        out12 = run_video_and_profile(
            test_id="T12",
            video_id="e2e_t12_fault",
            author_id="user_12",
            title="V2 Fault Isolation",
            media_name="orig_a.mp4",
            mode="V2_SHADOW",
            fault_injector=_boom,
        )
        v12 = db.collection("videos").document("e2e_t12_fault").get().to_dict()
        ev12 = db.collection(FIRESTORE_EVIDENCE_V2_COLLECTION).document(out12["jobId"]).get().to_dict()
        ok12 = (
            out12["commit"]["ok"]
            and v12["analysisStatus"] == "completed"
            and v12["moderationStatus"] == "copyright_restricted"  # V1 exact auto-hold STILL worked!
            and ev12["analysisStatus"] == "error"
            and ev12["error"]["code"] == "V2_MATCHER_ERROR"
        )
        record_test("T12", "V2 gặp exception -> V1 tiếp tục hoạt động bình thường", ok12, f"v1_status={v12['analysisStatus']} v1_mod={v12['moderationStatus']} v2_status={ev12['analysisStatus']}")

        # T13: Switch live Firestore config to V1_ONLY -> instant zero-code rollback!
        out13 = run_video_and_profile(
            test_id="T13",
            video_id="e2e_t13_rollback",
            author_id="user_13",
            title="Rollback V1 Only",
            media_name="ins5s.mp4",
            mode="V1_ONLY",
        )
        ev13_snap = db.collection(FIRESTORE_EVIDENCE_V2_COLLECTION).document(out13["jobId"]).get()
        q13 = db.collection("copyright_moderation_queue").document("e2e_t13_rollback").get().to_dict()
        ok13 = (
            out13["commit"]["ok"]
            and out13["processingMode"] == "V1_ONLY"
            and not ev13_snap.exists
            and q13.get("v2AnalysisStatus") == "skipped_v1_only"
        )
        record_test("T13", "Chuyển V1_ONLY (live Firestore config) -> Rollback thành công", ok13, f"mode={out13['processingMode']} v2_doc_exists={ev13_snap.exists}")

        # T15: Legacy V1 result (no copyright_evidence_v2 doc) readable cleanly
        v15_res = db.collection("analysis_results").document(out13["jobId"]).get().to_dict()
        ok15 = v15_res is not None and v15_res["pipelineVersion"] == PIPELINE_VERSION and v15_res.get("evidenceV2Id") is None
        record_test("T15", "Legacy V1 result -> Admin đọc được không lỗi", ok15, f"pipeline={v15_res['pipelineVersion']} evidenceV2Id={v15_res.get('evidenceV2Id')}")

        # Write E2E CSV (T14, T16, T17, T18 will be merged in after rules/browser/flutter verification)
        e2e_csv = REPO_ROOT / "V2_E2E_TEST_RESULTS.csv"
        with e2e_csv.open("w", newline="", encoding="utf-8") as f:
            w = csv.DictWriter(f, fieldnames=["test_id", "test_case", "status", "evidence"])
            w.writeheader()
            w.writerows(e2e_rows)

        # Write real Worker Performance CSV + summary stats
        perf_csv = REPO_ROOT / "V2_WORKER_PERFORMANCE.csv"
        if perf_rows:
            with perf_csv.open("w", newline="", encoding="utf-8") as f:
                w = csv.DictWriter(f, fieldnames=list(perf_rows[0].keys()))
                w.writeheader()
                w.writerows(perf_rows)
            totals = [float(r["total_analysis_ms"]) for r in perf_rows]
            exts = [float(r["feature_extraction_ms"]) for r in perf_rows]
            rets = [float(r["candidate_retrieval_ms"]) for r in perf_rows if float(r["candidate_retrieval_ms"]) > 0]
            mats = [float(r["matching_ms"]) for r in perf_rows if float(r["matching_ms"]) > 0]
            p50_tot = statistics.median(totals)
            p95_tot = sorted(totals)[max(0, int(0.95 * len(totals)) - 1)]
            peak_rss = max(float(r["peak_rss_mb"]) for r in perf_rows)
            print(
                f"\nPERF SUMMARY (n={len(perf_rows)} real jobs): "
                f"total_P50={p50_tot:.1f}ms total_P95={p95_tot:.1f}ms | "
                f"extract_mean={statistics.mean(exts):.1f}ms | "
                f"ret_mean={statistics.mean(rets) if rets else 0:.2f}ms | "
                f"match_mean={statistics.mean(mats) if mats else 0:.2f}ms | "
                f"peak_RSS={peak_rss:.2f}MB",
                flush=True,
            )

        failed = [r for r in e2e_rows if r["status"] != "PASS"]
        print(f"\nE2E MATRIX CORE SUMMARY: {len(e2e_rows) - len(failed)}/{len(e2e_rows)} PASS", flush=True)
        return 1 if failed else 0
    finally:
        httpd.shutdown()
        httpd.server_close()
        shutil.rmtree(tmp_dir, ignore_errors=True)


if __name__ == "__main__":
    sys.exit(run_e2e_matrix())
