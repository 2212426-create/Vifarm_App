"""Execute 7 Demo Kit E2E runs & 103-query + 76-HN Benchmark Compatibility via real Worker."""
from __future__ import annotations

import collections
import csv
import json
import shutil
import statistics
import time
import urllib.error
import urllib.request
import zipfile
from datetime import datetime, timezone
import sys
from pathlib import Path

_SERVICE_DIR = Path(__file__).resolve().parents[1]
if str(_SERVICE_DIR) not in sys.path:
    sys.path.insert(0, str(_SERVICE_DIR))
from typing import Any

from config import (
    DEFAULT_DATASET_DIR,
    DEFAULT_GALLERY_MAX_DURATION_SECONDS,
    DEFAULT_MODEL_DIR,
    DEFAULT_RUNTIME_DIR,
    DEFAULT_UPLOAD_MAX_BYTES,
    PIPELINE_VERSION,
    SAMPLE_FPS,
    SERVICE_DIR,
    THRESHOLDS,
    TOP_K_PER_METHOD,
)
from gallery_indexer import _safe_extract_zip, _verify_root_checksum
from pipeline import (
    LockedDinov2Loader,
    extract_features,
    match_against_gallery,
    match_pair,
    sha256_file,
)
from server import DEFAULT_WORKER_SECRET, start_background_server
from store import CoordinatorStore
from worker import CopyrightWorker


def _http_json(url: str, method: str = "GET", body: dict | None = None, headers: dict | None = None) -> tuple[int, dict]:
    data = json.dumps(body).encode("utf-8") if body is not None else None
    req = urllib.request.Request(url, data=data, method=method)
    req.add_header("Content-Type", "application/json")
    for k, v in (headers or {}).items():
        req.add_header(k, v)
    try:
        with urllib.request.urlopen(req, timeout=30) as resp:
            return resp.status, json.loads(resp.read().decode("utf-8"))
    except urllib.error.HTTPError as err:
        return err.code, json.loads(err.read().decode("utf-8"))


def _calc_confusion(rows: list[dict[str, Any]], pred_key: str) -> dict[str, Any]:
    tp = sum(1 for r in rows if r["positive"] and r[pred_key])
    fp = sum(1 for r in rows if (not r["positive"]) and r[pred_key])
    fn = sum(1 for r in rows if r["positive"] and (not r[pred_key]))
    tn = sum(1 for r in rows if (not r["positive"]) and (not r[pred_key]))
    prec = (tp / (tp + fp)) if (tp + fp) else None
    rec = (tp / (tp + fn)) if (tp + fn) else None
    f1 = (2 * tp / (2 * tp + fp + fn)) if (2 * tp + fp + fn) else None
    return {
        "TP": tp,
        "FP": fp,
        "FN": fn,
        "TN": tn,
        "precision": round(prec, 6) if prec is not None else None,
        "recall": round(rec, 6) if rec is not None else None,
        "f1": round(f1, 6) if f1 is not None else None,
    }


def run_demo_kit(
    *,
    dataset_dir: Path,
    store: CoordinatorStore,
    worker: CopyrightWorker,
) -> list[dict[str, Any]]:
    demo_zip = dataset_dir / "DEMO_KIT.zip"
    demo_zip_sha = _verify_root_checksum(dataset_dir, "DEMO_KIT.zip")
    demo_dir = store.runtime_dir / "datasets" / "demo_kit"
    if not (demo_dir / "DEMO_CASES.json").exists():
        _safe_extract_zip(demo_zip, demo_dir)

    cases_meta = json.loads((demo_dir / "DEMO_CASES.json").read_text(encoding="utf-8"))
    idx_ver = store.get_active_index_version()
    assert idx_ver, "Active gallery index required before Demo Kit run"
    gallery_items = worker.get_gallery_items(idx_ver)

    srv, base_url, _ = start_background_server(store, worker.model_loader)
    _, adm_login = _http_json(
        f"{base_url}/api/v1/auth/login",
        "POST",
        body={"username": "admin_demo", "password": "vf_admin_pass_1"},
    )
    admin_token = adm_login["token"]
    demo_storage = store.storage_root / "demo_queries"
    demo_storage.mkdir(parents=True, exist_ok=True)

    csv_rows: list[dict[str, Any]] = []
    detailed_logs: list[dict[str, Any]] = []

    try:
        for case in cases_meta["cases"]:
            demo_id = case["demo_id"]
            src_id = str(case["source_id"])
            q_rel = case["query_path_in_kit"]
            q_src_path = demo_dir / q_rel
            q_sha = sha256_file(q_src_path)
            assert q_sha == case["query_sha256"], f"SHA mismatch on Demo Kit query {demo_id}"

            staged_q = demo_storage / f"{demo_id}_{Path(q_rel).name}"
            shutil.copy2(q_src_path, staged_q)

            video_id = f"q_{demo_id.lower()}"
            up_code, up_res = _http_json(
                f"{base_url}/api/v1/videos/upload-complete",
                "POST",
                body={
                    "videoId": video_id,
                    "authorId": f"demo_uploader_{demo_id.lower()}",
                    "storageObject": str(staged_q),
                    "objectGeneration": "demo-v1",
                    "title": case["title"],
                    "expectedSha256": q_sha,
                    "maxDurationSeconds": DEFAULT_GALLERY_MAX_DURATION_SECONDS,
                },
                headers={"X-Worker-Secret": DEFAULT_WORKER_SECRET},
            )
            assert up_code == 201, f"Upload-complete failed for {demo_id}: {up_res}"
            assert up_res["isPublic"] is False and up_res["moderationStatus"] == "pending_review"

            t0 = time.perf_counter()
            w_out = worker.process_one(target_job_id=up_res["jobId"])
            wall_ms = (time.perf_counter() - t0) * 1000.0
            assert w_out and w_out.get("commit", {}).get("ok"), f"Worker failed on {demo_id}: {w_out}"

            # Check public feed still does NOT contain unapproved video!
            _, pub_feed = _http_json(f"{base_url}/api/v1/feed/public")
            assert video_id not in {v["video_id"] for v in pub_feed["videos"]}

            # Fetch Admin result & queue item via HTTP API
            r_code, admin_res = _http_json(
                f"{base_url}/api/v1/admin/results/{up_res['jobId']}",
                "GET",
                headers={"Authorization": f"Bearer {admin_token}"},
            )
            assert r_code == 200
            q_code, queue_res = _http_json(
                f"{base_url}/api/v1/admin/moderation/queue",
                "GET",
                headers={"Authorization": f"Bearer {admin_token}"},
            )
            assert q_code == 200
            q_item = next(it for it in queue_res["items"] if it["video_id"] == video_id)

            # Direct focal reference pair scores (even if below threshold, e.g. DEMO_07!)
            query_blobs = {a["kind"]: a for a in admin_res["featureArtifacts"]}
            # Load features via PrivateBlobStore strictly inside script to audit exact ref score
            p_blob = store.blobs.phash_dir / Path(query_blobs["phash"]["uri"]).name
            d_blob = store.blobs.dino_dir / Path(query_blobs["dinov2_cls"]["uri"]).name
            q_feat = store.blobs.load_feature_pair(p_blob, d_blob)
            ref_item = next(g for g in gallery_items if g["source_video_id"] == src_id)
            ref_pair = match_pair(q_feat, ref_item["features"])

            bg_id = case.get("background_source_id")
            bg_pair = None
            if bg_id:
                bg_item = next(g for g in gallery_items if g["source_video_id"] == str(bg_id))
                bg_pair = match_pair(q_feat, bg_item["features"])

            cands = admin_res["candidates"]
            cand_ids = [c["sourceVideoId"] for c in cands]
            focal_detected = src_id in cand_ids

            if case["expected_relation"].startswith("positive_exact") or case["expected_relation"] == "positive_copy":
                actual_outcome = "PASS_DETECTED" if focal_detected else "FAIL_MISSED"
            elif case["expected_relation"].startswith("negative_"):
                actual_outcome = "FP_CANDIDATE_WARNING" if focal_detected else "TN_CLEAR"
            else:
                # short insert 3s: focal missed honestly, background detected
                bg_det = (str(bg_id) in cand_ids) if bg_id else False
                actual_outcome = "FN_FOCAL_MISSED_BG_DETECTED" if (not focal_detected and bg_det) else ("FN_FOCAL_MISSED" if not focal_detected else "DETECTED")

            row = {
                "demo_id": demo_id,
                "category": case["category"],
                "query_video_id": video_id,
                "reference_source_id": src_id,
                "background_source_id": bg_id or "",
                "job_id": up_res["jobId"],
                "job_status": "completed",
                "moderation_status": q_item["moderation_status"],
                "is_public": q_item["is_public"],
                "conclusion": admin_res["conclusion"],
                "review_signal": q_item["review_signal"],
                "exact_score_ref": round(ref_pair["exact_score"], 6),
                "phash_score_ref": round(ref_pair["phash_score"], 6),
                "dinov2_score_ref": round(ref_pair["dinov2_score"], 6),
                "focal_matched_by": "|".join(ref_pair["matched_by"]) if ref_pair["matched_by"] else "none",
                "candidate_ids": "|".join(cand_ids),
                "candidate_count": len(cands),
                "expected_relation": case["expected_relation"],
                "actual_outcome": actual_outcome,
                "limitations": "|".join(admin_res["limitations"]),
                "processing_ms": round(wall_ms, 2),
            }
            csv_rows.append(row)
            detailed_logs.append({
                "demo_id": demo_id,
                "demo_zip_sha256": demo_zip_sha,
                "row": row,
                "focal_pair_detail": {
                    "exact": ref_pair["exact_score"],
                    "phash": ref_pair["phash_score"],
                    "dinov2": ref_pair["dinov2_score"],
                    "matched_by": ref_pair["matched_by"],
                    "dinov2_align": ref_pair["dinov2_align"],
                    "phash_align": ref_pair["phash_align"],
                },
                "background_pair_detail": {
                    "source_id": bg_id,
                    "exact": bg_pair["exact_score"],
                    "phash": bg_pair["phash_score"],
                    "dinov2": bg_pair["dinov2_score"],
                    "matched_by": bg_pair["matched_by"],
                } if bg_pair else None,
                "admin_result": admin_res,
            })
            print(f"[demo_kit] {demo_id}: outcome={actual_outcome} cands={cand_ids} ref=({row['exact_score_ref']}, {row['phash_score_ref']}, {row['dinov2_score_ref']})", flush=True)
    finally:
        srv.shutdown()
        srv.server_close()

    csv_path = SERVICE_DIR / "DEMO_CASE_RESULTS.csv"
    with csv_path.open("w", newline="", encoding="utf-8") as f:
        writer = csv.DictWriter(f, fieldnames=list(csv_rows[0].keys()))
        writer.writeheader()
        writer.writerows(csv_rows)

    log_path = SERVICE_DIR / "logs" / "demo_kit_runs.json"
    log_path.parent.mkdir(parents=True, exist_ok=True)
    log_path.write_text(json.dumps(detailed_logs, ensure_ascii=False, indent=2), encoding="utf-8")
    return csv_rows


def run_benchmark_compatibility(
    *,
    dataset_dir: Path,
    store: CoordinatorStore,
    worker: CopyrightWorker,
) -> dict[str, Any]:
    st_zip = dataset_dir / "ViFarm_Dataset_v1.0_StressTest.zip"
    os_zip = dataset_dir / "ViFarm_Dataset_v1.0_OpenSet.zip"
    st_sha = _verify_root_checksum(dataset_dir, "ViFarm_Dataset_v1.0_StressTest.zip")
    os_sha = _verify_root_checksum(dataset_dir, "ViFarm_Dataset_v1.0_OpenSet.zip")

    st_dir = store.runtime_dir / "datasets" / "stress_v1"
    os_dir = store.runtime_dir / "datasets" / "openset_v1"
    if not (st_dir / "stress_manifest.json").exists():
        _safe_extract_zip(st_zip, st_dir)
    if not (os_dir / "queries_manifest.json").exists():
        _safe_extract_zip(os_zip, os_dir)

    # Verify extracted file checksums
    for folder in (st_dir, os_dir):
        for line in (folder / "checksums.sha256").read_text(encoding="utf-8").splitlines():
            line = line.strip()
            if not line:
                continue
            exp_h, rel = line.split("  ", 1)
            assert sha256_file(folder / rel) == exp_h, f"Checksum mismatch in {folder}: {rel}"

    st_cases = json.loads((st_dir / "stress_manifest.json").read_text(encoding="utf-8"))
    os_cases = json.loads((os_dir / "queries_manifest.json").read_text(encoding="utf-8"))
    hn_data = json.loads((st_dir / "HARD_NEGATIVES.json").read_text(encoding="utf-8"))

    idx_ver = store.get_active_index_version()
    assert idx_ver
    gallery_items = worker.get_gallery_items(idx_ver)
    gal_by_id = {g["source_video_id"]: g for g in gallery_items}

    all_queries = [(st_dir / c["archive_file"], c) for c in st_cases] + [(os_dir / c["archive_file"], c) for c in os_cases]
    assert len(all_queries) == 103, f"Expected 103 benchmark queries, got {len(all_queries)}"

    stress_rows: list[dict[str, Any]] = []
    openset_rows: list[dict[str, Any]] = []
    # Recall@1 / Recall@5 tracking on 83 positive stress queries
    rank_stats = {
        "exact_r1": 0, "exact_r5": 0,
        "phash_r1": 0, "phash_r5": 0,
        "dinov2_r1": 0, "dinov2_r5": 0,
        "hybrid_thresholded_r1": 0, "hybrid_thresholded_r5": 0,
        "hybrid_priority_unfiltered_r1": 0, "hybrid_priority_unfiltered_r5": 0,
    }
    extract_ms_list: list[float] = []
    match_ms_list: list[float] = []

    t_bench0 = time.perf_counter()
    for i, (q_path, c) in enumerate(all_queries, start=1):
        ext = extract_features(
            q_path,
            worker.model_loader,
            expected_sha256=c["sha256"],
            sample_fps=SAMPLE_FPS,
            max_duration_seconds=DEFAULT_GALLERY_MAX_DURATION_SECONDS,
            max_bytes=DEFAULT_UPLOAD_MAX_BYTES,
        )
        extract_ms_list.append(ext["timings_ms"]["hash"] + ext["timings_ms"]["decodeAndFeatures"])

        q_feat = {
            "sha256": ext["sha256"],
            "duration": ext["media"]["durationSeconds"],
            "sample_fps": ext["media"]["sampleFps"],
            "times": ext["times"],
            "hashes": ext["phash"]["hashes"],
            "mirrored_hashes": ext["phash"]["mirrored_hashes"],
            "embeddings": ext["dinov2"]["embeddings"],
        }
        # Evaluate against all 100 gallery items with unique query id (never self-excluding gallery items)
        m_out = match_against_gallery(
            query_video_id=f"bench_{c['case_id']}",
            query_feat=q_feat,
            gallery_items=gallery_items,
            top_k_per_method=TOP_K_PER_METHOD,
        )
        match_ms_list.append(m_out["query_ms"])

        top_ids = {cand["sourceVideoId"]: cand["matchedBy"] for cand in m_out["candidates"]}
        pos_set = set(c.get("positive_sources", []))
        raw_pairs = m_out["raw_pairs"]

        # Exact Top-K sets per method
        e_topk = {r["sourceVideoId"] for r in sorted([r for r in raw_pairs if r["exact_hit"]], key=lambda r: (-r["exact_score"], r["sourceVideoId"]))[:TOP_K_PER_METHOD]}
        p_topk = {r["sourceVideoId"] for r in sorted([r for r in raw_pairs if r["phash_hit"]], key=lambda r: (-r["phash_score"], r["sourceVideoId"]))[:TOP_K_PER_METHOD]}
        d_topk = {r["sourceVideoId"] for r in sorted([r for r in raw_pairs if r["dinov2_hit"]], key=lambda r: (-r["dinov2_score"], r["sourceVideoId"]))[:TOP_K_PER_METHOD]}

        # Recall@1 / @5 distinction on the 83 stress queries
        if c["kind"] != "open_set":
            # Single-method ranking without threshold (when score > 0)
            e_rank = [r for r in sorted(raw_pairs, key=lambda r: (-r["exact_score"], r["sourceVideoId"])) if r["exact_score"] > 0]
            p_rank = [r for r in sorted(raw_pairs, key=lambda r: (-r["phash_score"], r["sourceVideoId"])) if r["phash_score"] > 0]
            d_rank = [r for r in sorted(raw_pairs, key=lambda r: (-r["dinov2_score"], r["sourceVideoId"])) if r["dinov2_score"] > 0]

            if e_rank and e_rank[0]["sourceVideoId"] in pos_set:
                rank_stats["exact_r1"] += 1
            if any(r["sourceVideoId"] in pos_set for r in e_rank[:5]):
                rank_stats["exact_r5"] += 1
            if p_rank and p_rank[0]["sourceVideoId"] in pos_set:
                rank_stats["phash_r1"] += 1
            if any(r["sourceVideoId"] in pos_set for r in p_rank[:5]):
                rank_stats["phash_r5"] += 1
            if d_rank and d_rank[0]["sourceVideoId"] in pos_set:
                rank_stats["dinov2_r1"] += 1
            if any(r["sourceVideoId"] in pos_set for r in d_rank[:5]):
                rank_stats["dinov2_r5"] += 1

            # Production thresholded candidates list (exact > dinov2 >= thr > phash >= thr)
            if m_out["candidates"] and m_out["candidates"][0]["sourceVideoId"] in pos_set:
                rank_stats["hybrid_thresholded_r1"] += 1
            if any(cand["sourceVideoId"] in pos_set for cand in m_out["candidates"][:5]):
                rank_stats["hybrid_thresholded_r5"] += 1

            # Unfiltered priority rank (Exact > DINOv2 > pHash without threshold gating)
            hyb_unfiltered = sorted(
                raw_pairs,
                key=lambda r: (-int(r["exact_hit"]), -r["dinov2_score"], -r["phash_score"], r["sourceVideoId"]),
            )
            if hyb_unfiltered and hyb_unfiltered[0]["sourceVideoId"] in pos_set:
                rank_stats["hybrid_priority_unfiltered_r1"] += 1
            if any(r["sourceVideoId"] in pos_set for r in hyb_unfiltered[:5]):
                rank_stats["hybrid_priority_unfiltered_r5"] += 1

        for r in raw_pairs:
            sid = r["sourceVideoId"]
            rec = {
                "case_id": c["case_id"],
                "kind": c["kind"],
                "source_id": sid,
                "positive": sid in pos_set,
                "score_exact": r["exact_score"],
                "score_phash": r["phash_score"],
                "score_dinov2": r["dinov2_score"],
                "pred_exact": r["exact_hit"],
                "pred_phash": r["phash_hit"],
                "pred_dinov2": r["dinov2_hit"],
                "pred_hybrid": r["hybrid_hit"],
                "pred_hybrid_topk": sid in top_ids,
                "pred_exact_topk": sid in e_topk,
                "pred_phash_topk": sid in p_topk,
                "pred_dinov2_topk": sid in d_topk,
            }
            if c["kind"] == "open_set":
                openset_rows.append(rec)
            else:
                stress_rows.append(rec)

        if i % 25 == 0 or i == len(all_queries):
            print(f"[benchmark] {i}/{len(all_queries)} queries completed", flush=True)

    # Hard-negative 76 directed pairs
    hn_rows = []
    for p in hn_data["pairs_directed"]:
        qa = gal_by_id[str(p["query_source"])]
        rb = gal_by_id[str(p["reference_source"])]
        res = match_pair(qa["features"], rb["features"])
        hn_rows.append({
            "query_source": str(p["query_source"]),
            "reference_source": str(p["reference_source"]),
            "exact_hit": res["exact_hit"],
            "phash_hit": res["phash_hit"],
            "dinov2_hit": res["dinov2_hit"],
            "hybrid_hit": res["hybrid_hit"],
            "score_dinov2": res["dinov2_score"],
            "score_phash": res["phash_score"],
        })

    # Compare vs offline VF-DATA-006-R1 raw scores if present
    offline_ext = json.loads((dataset_dir / "EXTENDED_TEST_RESULTS.json").read_text(encoding="utf-8"))
    raw_offline_idx: dict[str, dict[tuple[str, str], float]] = {}
    for m in ("exact", "phash", "embedding"):
        rpath = dataset_dir / "logs" / f"raw_{m}_pairs.json"
        if rpath.exists():
            rlist = json.loads(rpath.read_text(encoding="utf-8"))
            raw_offline_idx[m] = {(r["case_id"], r["candidate_id"]): float(r["score"]) for r in rlist}

    max_score_delta = {"exact": 0.0, "phash": 0.0, "dinov2": 0.0}
    if raw_offline_idx:
        for r in stress_rows + openset_rows:
            k = (r["case_id"], r["source_id"])
            if k in raw_offline_idx.get("exact", {}):
                max_score_delta["exact"] = max(max_score_delta["exact"], abs(r["score_exact"] - raw_offline_idx["exact"][k]))
            if k in raw_offline_idx.get("phash", {}):
                max_score_delta["phash"] = max(max_score_delta["phash"], abs(r["score_phash"] - raw_offline_idx["phash"][k]))
            if k in raw_offline_idx.get("embedding", {}):
                max_score_delta["dinov2"] = max(max_score_delta["dinov2"], abs(r["score_dinov2"] - raw_offline_idx["embedding"][k]))

    worker_metrics = {
        "exact_pre_topk": _calc_confusion(stress_rows, "pred_exact"),
        "exact_post_topk": _calc_confusion(stress_rows, "pred_exact_topk"),
        "phash_pre_topk": _calc_confusion(stress_rows, "pred_phash"),
        "phash_post_topk": _calc_confusion(stress_rows, "pred_phash_topk"),
        "dinov2_pre_topk": _calc_confusion(stress_rows, "pred_dinov2"),
        "dinov2_post_topk": _calc_confusion(stress_rows, "pred_dinov2_topk"),
        "hybrid_pre_topk": _calc_confusion(stress_rows, "pred_hybrid"),
        "hybrid_post_topk": _calc_confusion(stress_rows, "pred_hybrid_topk"),
    }

    offline_hybrid = offline_ext["methods"]["hybrid"]["overall_stress_pre_topk"]["confusion_matrix"]
    worker_hybrid = {k: worker_metrics["hybrid_pre_topk"][k] for k in ("TP", "FP", "FN", "TN")}
    exact_parity = worker_hybrid == offline_hybrid

    os_query_false_accepts = sum(
        1 for c in os_cases
        if any(r["pred_hybrid"] for r in openset_rows if r["case_id"] == c["case_id"])
    )

    out_report = {
        "generated_at_utc": datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"),
        "pipeline_version": PIPELINE_VERSION,
        "index_version": idx_ver,
        "archives_verified": {
            "StressTest_zip_sha256": st_sha,
            "OpenSet_zip_sha256": os_sha,
        },
        "total_queries_run": len(all_queries),
        "stress_query_count": len(st_cases),
        "openset_query_count": len(os_cases),
        "gallery_source_count": len(gallery_items),
        "hard_negative_directed_pairs": len(hn_rows),
        "worker_metrics_stress_8300_pairs": worker_metrics,
        "offline_vf_data_006_r1_baseline_hybrid": {
            "confusion_matrix": offline_hybrid,
            "precision": round(offline_ext["methods"]["hybrid"]["overall_stress_pre_topk"]["precision"], 6),
            "recall": round(offline_ext["methods"]["hybrid"]["overall_stress_pre_topk"]["recall"], 6),
            "f1": round(offline_ext["methods"]["hybrid"]["overall_stress_pre_topk"]["f1"], 6),
        },
        "parity_with_offline_research": {
            "confusion_matrix_exact_match": exact_parity,
            "max_abs_score_delta_across_10300_pairs": max_score_delta,
        },
        "ranking_vs_thresholded_detection_on_83_stress": {
            "note": "Thresholded detection recall@1 evaluates produced candidates >= thresholds; unfiltered retrieval recall@1 evaluates raw score rank without lowering thresholds.",
            "exact_ranking_recall_at_1": round(rank_stats["exact_r1"] / len(st_cases), 6),
            "phash_ranking_recall_at_1": round(rank_stats["phash_r1"] / len(st_cases), 6),
            "dinov2_ranking_recall_at_1": round(rank_stats["dinov2_r1"] / len(st_cases), 6),
            "hybrid_thresholded_candidate_recall_at_1": round(rank_stats["hybrid_thresholded_r1"] / len(st_cases), 6),
            "hybrid_thresholded_candidate_recall_at_5": round(rank_stats["hybrid_thresholded_r5"] / len(st_cases), 6),
            "hybrid_unfiltered_priority_rank_recall_at_1": round(rank_stats["hybrid_priority_unfiltered_r1"] / len(st_cases), 6),
            "counts": rank_stats,
        },
        "openset_holdout_2000_pairs": {
            "query_false_accepts": os_query_false_accepts,
            "pair_false_positives_hybrid": sum(1 for r in openset_rows if r["pred_hybrid"]),
        },
        "hard_negative_76_directed_pairs": {
            "exact_fp": sum(1 for r in hn_rows if r["exact_hit"]),
            "phash_fp": sum(1 for r in hn_rows if r["phash_hit"]),
            "dinov2_fp": sum(1 for r in hn_rows if r["dinov2_hit"]),
            "hybrid_fp": sum(1 for r in hn_rows if r["hybrid_hit"]),
            "flagged_pairs": [r for r in hn_rows if r["hybrid_hit"]],
        },
        "timing_ms": {
            "total_wall_seconds": round(time.perf_counter() - t_bench0, 3),
            "mean_extract_ms": round(statistics.mean(extract_ms_list), 2),
            "p95_extract_ms": round(sorted(extract_ms_list)[int(0.95 * len(extract_ms_list))], 2),
            "mean_match_100_gallery_ms": round(statistics.mean(match_ms_list), 2),
            "p95_match_100_gallery_ms": round(sorted(match_ms_list)[int(0.95 * len(match_ms_list))], 2),
        },
    }

    (SERVICE_DIR / "WORKER_BENCHMARK_RESULTS.json").write_text(
        json.dumps(out_report, ensure_ascii=False, indent=2),
        encoding="utf-8",
    )
    (SERVICE_DIR / "logs" / "benchmark_compat.log").write_text(
        "\n".join([
            f"[{out_report['generated_at_utc']}] queries={len(all_queries)} exact_parity={exact_parity}",
            f"hybrid_pre_topk={worker_metrics['hybrid_pre_topk']}",
            f"hybrid_post_topk={worker_metrics['hybrid_post_topk']}",
            f"max_abs_score_delta={max_score_delta}",
            f"openset_query_FA={os_query_false_accepts}/20 hard_neg_hybrid_FP={out_report['hard_negative_76_directed_pairs']['hybrid_fp']}/76",
            f"ranking_vs_thresholded={out_report['ranking_vs_thresholded_detection_on_83_stress']}",
        ])
        + "\n",
        encoding="utf-8",
    )
    return out_report


def main() -> None:
    store = CoordinatorStore(DEFAULT_RUNTIME_DIR)
    worker = CopyrightWorker(store, worker_id="vf-ai-003-eval-worker", model_dir=DEFAULT_MODEL_DIR)
    worker.preload_model()

    print("=== RUNNING 7 DEMO KIT CASES THROUGH REAL WORKER + HTTP COORDINATOR ===")
    run_demo_kit(dataset_dir=DEFAULT_DATASET_DIR, store=store, worker=worker)

    print("=== RUNNING 103-QUERY + 76-HN BENCHMARK COMPATIBILITY ===")
    rep = run_benchmark_compatibility(dataset_dir=DEFAULT_DATASET_DIR, store=store, worker=worker)
    print(json.dumps({
        "hybrid_pre_topk": rep["worker_metrics_stress_8300_pairs"]["hybrid_pre_topk"],
        "parity": rep["parity_with_offline_research"],
        "openset_FA": rep["openset_holdout_2000_pairs"],
        "hn_FP": rep["hard_negative_76_directed_pairs"]["hybrid_fp"],
    }, ensure_ascii=False, indent=2))


if __name__ == "__main__":
    main()
