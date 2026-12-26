"""Import Dataset v1.0 Gallery (100 verified sources), build idempotent private index & report."""
from __future__ import annotations

import hashlib
import json
import statistics
import time
import zipfile
from datetime import datetime, timezone
from pathlib import Path
from typing import Any

from config import (
    DEFAULT_DATASET_DIR,
    DEFAULT_GALLERY_MAX_DURATION_SECONDS,
    DEFAULT_MODEL_DIR,
    DEFAULT_RUNTIME_DIR,
    DEFAULT_UPLOAD_MAX_BYTES,
    DINOV2_FORMAT_VERSION,
    DINOV2_REVISION,
    DINOV2_WEIGHTS_SHA256,
    PHASH_VERSION,
    PIPELINE_VERSION,
    POLICY_VERSION,
    SAMPLE_FPS,
    SERVICE_DIR,
)
from pipeline import LockedDinov2Loader, extract_features, sha256_file
from store import CoordinatorStore


def _verify_root_checksum(dataset_dir: Path, filename: str) -> str:
    chk_file = dataset_dir / "CHECKSUMS.sha256"
    actual = sha256_file(dataset_dir / filename)
    if chk_file.exists():
        for line in chk_file.read_text(encoding="utf-8").splitlines():
            line = line.strip()
            if not line:
                continue
            exp_h, rel = line.split("  ", 1)
            if rel == filename:
                assert actual == exp_h, f"Archive checksum mismatch for {filename}: expected {exp_h}, got {actual}"
                return actual
    raise FileNotFoundError(f"{filename} missing from CHECKSUMS.sha256")


def _safe_extract_zip(zip_path: Path, dest_dir: Path) -> None:
    dest_dir.mkdir(parents=True, exist_ok=True)
    resolved_dest = dest_dir.resolve()
    with zipfile.ZipFile(zip_path, "r") as z:
        for info in z.infolist():
            target = (resolved_dest / info.filename).resolve()
            if not target.is_relative_to(resolved_dest):
                raise ValueError(f"Unsafe ZIP traversal member: {info.filename}")
        z.extractall(resolved_dest)


def build_gallery_index(
    *,
    dataset_dir: Path | str = DEFAULT_DATASET_DIR,
    runtime_dir: Path | str = DEFAULT_RUNTIME_DIR,
    model_dir: Path | str = DEFAULT_MODEL_DIR,
    report_path: Path | str | None = None,
    log_path: Path | str | None = None,
) -> dict[str, Any]:
    ds_dir = Path(dataset_dir)
    rt_dir = Path(runtime_dir)
    rt_dir.mkdir(parents=True, exist_ok=True)

    gal_zip = ds_dir / "ViFarm_Dataset_v1.0_Gallery.zip"
    gal_zip_sha = _verify_root_checksum(ds_dir, "ViFarm_Dataset_v1.0_Gallery.zip")

    extract_dir = rt_dir / "datasets" / "gallery_v1"
    if not (extract_dir / "manifest.json").exists():
        _safe_extract_zip(gal_zip, extract_dir)

    # Verify every video inside unpacked Gallery against internal checksums.sha256
    internal_checks = [
        line.strip().split("  ", 1)
        for line in (extract_dir / "checksums.sha256").read_text(encoding="utf-8").splitlines()
        if line.strip()
    ]
    for exp_sha, rel in internal_checks:
        f_path = extract_dir / rel
        if not f_path.exists():
            raise FileNotFoundError(f"Missing extracted gallery video: {f_path}")
        if sha256_file(f_path) != exp_sha:
            raise ValueError(f"Gallery video SHA-256 mismatch: {rel}")

    manifest_raw = (extract_dir / "manifest.json").read_bytes()
    manifest_sha = hashlib.sha256(manifest_raw).hexdigest()
    manifest = json.loads(manifest_raw.decode("utf-8"))

    # Also read SPLIT_MANIFEST to verify 0 overlap with Open-Set IDs
    split_manifest = json.loads((extract_dir / "SPLIT_MANIFEST.json").read_text(encoding="utf-8"))
    openset_ids = {
        row["source_id"] if isinstance(row, dict) else str(row)
        for row in split_manifest.get("splits", {}).get("open_set_only", [])
    }

    assert len(manifest) == 100, f"Expected 100 Gallery sources, got {len(manifest)}"
    for row in manifest:
        assert row["source_id"] not in openset_ids, f"Open-set source leaked into gallery: {row['source_id']}"
        assert row.get("origin") not in ("open_set", "open_set_only", "stage_c_stress", "stress_batch06"), row

    index_version = f"vf-gallery-v1.0-{manifest_sha[:12]}"
    store = CoordinatorStore(rt_dir)
    loader = LockedDinov2Loader(model_dir=model_dir)
    loader.get_model()

    store.register_gallery_snapshot(
        index_version=index_version,
        manifest_sha256=manifest_sha,
        eligible_source_count=len(manifest),
        policy_version=POLICY_VERSION,
    )

    records_to_upsert: list[dict[str, Any]] = []
    success_items: list[dict[str, Any]] = []
    failures: list[dict[str, Any]] = []
    per_video_seconds: list[float] = []
    total_video_bytes = 0
    total_frames_sampled = 0
    phash_blob_bytes = 0
    dino_blob_bytes = 0

    t_all0 = time.perf_counter()
    for idx, row in enumerate(manifest, start=1):
        sid = str(row["source_id"])
        vid_path = (extract_dir / row["archive_file"]).resolve()
        total_video_bytes += vid_path.stat().st_size
        t0 = time.perf_counter()
        try:
            extracted = extract_features(
                vid_path,
                loader,
                expected_sha256=row["sha256"],
                sample_fps=SAMPLE_FPS,
                max_duration_seconds=DEFAULT_GALLERY_MAX_DURATION_SECONDS,
                max_bytes=DEFAULT_UPLOAD_MAX_BYTES,
            )
            artifacts = store.blobs.save_features(extracted["sha256"], extracted)
            phash_art = next(a for a in artifacts if a["kind"] == "phash")
            dino_art = next(a for a in artifacts if a["kind"] == "dinov2_cls")
            phash_blob_bytes += int(phash_art["sizeBytes"])
            dino_blob_bytes += int(dino_art["sizeBytes"])
            total_frames_sampled += int(extracted["media"]["sampledFrameCount"])

            rec = {
                "index_version": index_version,
                "source_video_id": sid,
                "source_asset_version": 1,
                "source_sha256": extracted["sha256"],
                "label": row["label"],
                "category": row.get("category"),
                "author": row.get("author"),
                "license": row.get("license"),
                "duration_seconds": extracted["media"]["durationSeconds"],
                "sampled_frame_count": extracted["media"]["sampledFrameCount"],
                "pipeline_version": PIPELINE_VERSION,
                "reference_feature_version": DINOV2_FORMAT_VERSION,
                "phash_blob_uri": phash_art["uri"],
                "phash_blob_path": phash_art["localPath"],
                "phash_blob_sha256": phash_art["sha256"],
                "dino_blob_uri": dino_art["uri"],
                "dino_blob_path": dino_art["localPath"],
                "dino_blob_sha256": dino_art["sha256"],
                "origin_kind": row.get("origin", "gallery"),
            }
            records_to_upsert.append(rec)
            elapsed = time.perf_counter() - t0
            per_video_seconds.append(elapsed)
            success_items.append({
                "source_id": sid,
                "label": row["label"],
                "sha256": extracted["sha256"],
                "duration_seconds": round(extracted["media"]["durationSeconds"], 4),
                "sampled_frames": extracted["media"]["sampledFrameCount"],
                "phash_blob_bytes": phash_art["sizeBytes"],
                "dino_blob_bytes": dino_art["sizeBytes"],
                "elapsed_seconds": round(elapsed, 4),
            })
            if idx % 20 == 0 or idx == len(manifest):
                print(f"[gallery_indexer] {idx}/{len(manifest)} processed", flush=True)
        except Exception as exc:
            failures.append({"source_id": sid, "error": str(exc)})

    total_extract_s = time.perf_counter() - t_all0

    # Pass 1 upsert
    pass1_inserted = 0
    pass1_updated = 0
    for rec in records_to_upsert:
        if store.upsert_gallery_source(rec):
            pass1_inserted += 1
        else:
            pass1_updated += 1

    conn = store._connect()
    try:
        rows_after_pass1 = int(
            conn.execute("SELECT COUNT(*) AS c FROM gallery_index WHERE index_version=?", (index_version,)).fetchone()["c"]
        )
    finally:
        conn.close()

    # Pass 2 idempotency verification: re-indexing MUST produce 0 duplicate rows!
    pass2_inserted = 0
    pass2_updated = 0
    for rec in records_to_upsert:
        if store.upsert_gallery_source(rec):
            pass2_inserted += 1
        else:
            pass2_updated += 1

    conn = store._connect()
    try:
        rows_after_pass2 = int(
            conn.execute("SELECT COUNT(*) AS c FROM gallery_index WHERE index_version=?", (index_version,)).fetchone()["c"]
        )
        label_counts = {
            r["label"]: int(r["c"])
            for r in conn.execute(
                "SELECT label, COUNT(*) AS c FROM gallery_index WHERE index_version=? AND status='active' GROUP BY label",
                (index_version,),
            ).fetchall()
        }
    finally:
        conn.close()

    assert pass2_inserted == 0 and rows_after_pass1 == rows_after_pass2 == len(records_to_upsert), (
        f"Idempotency check failed: pass2_inserted={pass2_inserted}, r1={rows_after_pass1}, r2={rows_after_pass2}"
    )

    report = {
        "generated_at_utc": datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"),
        "index_version": index_version,
        "pipeline_version": PIPELINE_VERSION,
        "phash_version": PHASH_VERSION,
        "dinov2_revision": DINOV2_REVISION,
        "dinov2_weights_sha256": DINOV2_WEIGHTS_SHA256,
        "dinov2_format_version": DINOV2_FORMAT_VERSION,
        "sample_fps": SAMPLE_FPS,
        "gallery_zip_path": str(gal_zip),
        "gallery_zip_sha256": gal_zip_sha,
        "manifest_sha256": manifest_sha,
        "source_count_expected": len(manifest),
        "indexed_success_count": len(success_items),
        "indexed_failure_count": len(failures),
        "failures": failures,
        "label_distribution": label_counts,
        "open_set_excluded_verified": True,
        "stress_variants_excluded_verified": True,
        "idempotency_check": {
            "pass1_inserted": pass1_inserted,
            "pass1_updated": pass1_updated,
            "rows_after_pass1": rows_after_pass1,
            "pass2_inserted": pass2_inserted,
            "pass2_updated": pass2_updated,
            "rows_after_pass2": rows_after_pass2,
            "duplicate_rows_detected": rows_after_pass2 - rows_after_pass1,
            "passed": (pass2_inserted == 0 and rows_after_pass1 == rows_after_pass2 == 100),
        },
        "storage_metrics": {
            "raw_gallery_mp4_bytes": total_video_bytes,
            "raw_gallery_mp4_mb": round(total_video_bytes / (1024 * 1024), 3),
            "phash_blobs_bytes": phash_blob_bytes,
            "dinov2_npy_blobs_bytes": dino_blob_bytes,
            "total_feature_blobs_bytes": phash_blob_bytes + dino_blob_bytes,
            "total_feature_blobs_mb": round((phash_blob_bytes + dino_blob_bytes) / (1024 * 1024), 3),
            "coordinator_db_bytes": store.db_path.stat().st_size,
            "total_sampled_frames": total_frames_sampled,
        },
        "timing_metrics": {
            "model_load_seconds": round(loader.load_seconds or 0.0, 4),
            "total_indexing_seconds": round(total_extract_s, 3),
            "mean_per_video_seconds": round(statistics.mean(per_video_seconds), 4) if per_video_seconds else 0.0,
            "p95_per_video_seconds": round(
                sorted(per_video_seconds)[min(len(per_video_seconds) - 1, int(0.95 * len(per_video_seconds)))], 4
            )
            if per_video_seconds
            else 0.0,
        },
        "sources": success_items,
    }

    rep_out = Path(report_path) if report_path else (SERVICE_DIR / "GALLERY_INDEX_REPORT.json")
    rep_out.write_text(json.dumps(report, ensure_ascii=False, indent=2), encoding="utf-8")

    log_out = Path(log_path) if log_path else (SERVICE_DIR / "logs" / "gallery_index.log")
    log_out.parent.mkdir(parents=True, exist_ok=True)
    log_out.write_text(
        "\n".join([
            f"[{report['generated_at_utc']}] index_version={index_version}",
            f"verified_zip_sha256={gal_zip_sha}",
            f"indexed_success={len(success_items)} indexed_failure={len(failures)}",
            f"label_distribution={label_counts}",
            f"idempotency_pass={report['idempotency_check']['passed']} rows_pass1={rows_after_pass1} rows_pass2={rows_after_pass2}",
            f"raw_mp4_mb={report['storage_metrics']['raw_gallery_mp4_mb']} feature_blobs_mb={report['storage_metrics']['total_feature_blobs_mb']}",
            f"total_frames_sampled={total_frames_sampled} total_indexing_s={report['timing_metrics']['total_indexing_seconds']}",
        ])
        + "\n",
        encoding="utf-8",
    )
    return report


if __name__ == "__main__":
    out = build_gallery_index()
    print(json.dumps({k: v for k, v in out.items() if k != "sources"}, ensure_ascii=False, indent=2))
