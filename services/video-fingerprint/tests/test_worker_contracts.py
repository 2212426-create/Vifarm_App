"""End-to-end & concurrency contract tests on REAL MP4 files (CPU-only, zero mocks)."""
from __future__ import annotations

import hashlib
import json
import shutil
import sqlite3
import tempfile
import threading
import time
import unittest
import urllib.error
import urllib.request
from pathlib import Path

import sys

SERVICE_DIR = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(SERVICE_DIR))

from config import DEFAULT_DATASET_DIR, DEFAULT_MODEL_DIR, DEFAULT_RUNTIME_DIR, DINOV2_REVISION, PIPELINE_VERSION
from pipeline import LockedDinov2Loader, PipelineError, extract_features, sha256_file
from server import DEFAULT_WORKER_SECRET, start_background_server
from store import CoordinatorStore, compute_job_id
from worker import CopyrightWorker, CrashBeforeCommitError

GALLERY_UNPACKED = DEFAULT_RUNTIME_DIR / "datasets/gallery_v1/videos/agriculture"
SAMPLE_SRC_SHORT = GALLERY_UNPACKED / "147697554.mp4"   # 29.3s
SAMPLE_SRC_OTHER = GALLERY_UNPACKED / "51833130.mp4"    # 8.32s combine harvester
SAMPLE_LONG_GT60 = GALLERY_UNPACKED / "106640528.mp4"   # 67.6s (>60s)


def _http_json(url: str, method: str = "GET", body: dict | None = None, headers: dict | None = None) -> tuple[int, dict]:
    data = json.dumps(body).encode("utf-8") if body is not None else None
    req = urllib.request.Request(url, data=data, method=method)
    req.add_header("Content-Type", "application/json")
    for k, v in (headers or {}).items():
        req.add_header(k, v)
    try:
        with urllib.request.urlopen(req, timeout=15) as resp:
            return resp.status, json.loads(resp.read().decode("utf-8"))
    except urllib.error.HTTPError as err:
        return err.code, json.loads(err.read().decode("utf-8"))


class WorkerContractTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        cls.tmp_root = Path(tempfile.mkdtemp(prefix="vf_ai_003_test_"))
        cls.loader = LockedDinov2Loader(DEFAULT_MODEL_DIR)
        cls.loader.get_model()
        cls.precomputed_sources = {}
        for sid, src_mp4 in [("147697554", SAMPLE_SRC_SHORT), ("106640528", SAMPLE_LONG_GT60)]:
            cls.precomputed_sources[sid] = (src_mp4, extract_features(src_mp4, cls.loader, max_duration_seconds=90.0))

    @classmethod
    def tearDownClass(cls) -> None:
        shutil.rmtree(cls.tmp_root, ignore_errors=True)

    def _setup_store_with_2_sources(self, name: str) -> tuple[CoordinatorStore, CopyrightWorker, Path]:
        rt = self.tmp_root / name
        store = CoordinatorStore(rt)
        worker = CopyrightWorker(store, worker_id="test-w1", model_dir=DEFAULT_MODEL_DIR, lease_seconds=30.0)
        worker.model_loader = self.loader

        idx_ver = "test-idx-v1"
        store.register_gallery_snapshot(idx_ver, "a" * 64, 2, "vf-policy-test")

        for sid, (src_mp4, ext) in self.precomputed_sources.items():
            dest_mp4 = store.storage_root / "gallery" / f"{sid}.mp4"
            dest_mp4.parent.mkdir(parents=True, exist_ok=True)
            shutil.copy2(src_mp4, dest_mp4)
            arts = store.blobs.save_features(ext["sha256"], ext)
            p_art = next(a for a in arts if a["kind"] == "phash")
            d_art = next(a for a in arts if a["kind"] == "dinov2_cls")
            store.upsert_gallery_source({
                "index_version": idx_ver,
                "source_video_id": sid,
                "source_asset_version": 1,
                "source_sha256": ext["sha256"],
                "label": "agriculture",
                "duration_seconds": ext["media"]["durationSeconds"],
                "sampled_frame_count": ext["media"]["sampledFrameCount"],
                "pipeline_version": PIPELINE_VERSION,
                "reference_feature_version": d_art["formatVersion"],
                "phash_blob_uri": p_art["uri"],
                "phash_blob_path": p_art["localPath"],
                "phash_blob_sha256": p_art["sha256"],
                "dino_blob_uri": d_art["uri"],
                "dino_blob_path": d_art["localPath"],
                "dino_blob_sha256": d_art["sha256"],
            })

        up_dir = store.storage_root / "uploads"
        up_dir.mkdir(parents=True, exist_ok=True)
        return store, worker, up_dir

    def test_01_idempotency_and_reconciliation(self) -> None:
        store, _, up_dir = self._setup_store_with_2_sources("c01")
        obj = up_dir / "v_idem.mp4"
        shutil.copy2(SAMPLE_SRC_SHORT, obj)

        r1 = store.upload_complete(video_id="vid_idem", author_id="u1", storage_object=str(obj))
        r2 = store.upload_complete(video_id="vid_idem", author_id="u1", storage_object=str(obj))
        self.assertTrue(r1["createdNewJob"])
        self.assertFalse(r2["createdNewJob"])
        self.assertEqual(r1["jobId"], r2["jobId"])

        # Metadata written when job creation skipped -> reconcile recovers missing job
        r3 = store.upload_complete(video_id="vid_missing_job", author_id="u1", storage_object=str(obj), skip_job_creation=True)
        self.assertIsNone(r3["jobId"])
        reconciled = store.reconcile_missing_jobs()
        self.assertEqual(len(reconciled), 1)
        expected_id = compute_job_id("vid_missing_job", 1, PIPELINE_VERSION, 1)
        self.assertEqual(reconciled[0], expected_id)

    def test_02_concurrent_claim_and_stale_worker_lease_lost(self) -> None:
        store, _, up_dir = self._setup_store_with_2_sources("c02")
        obj = up_dir / "v_race.mp4"
        shutil.copy2(SAMPLE_SRC_SHORT, obj)
        store.upload_complete(video_id="vid_race", author_id="u1", storage_object=str(obj))

        claims: list[dict | None] = []
        lock = threading.Lock()

        def grab(wid: str) -> None:
            res = store.claim_next_job(wid, now_epoch=1000.0, lease_seconds=60.0)
            with lock:
                claims.append(res)

        t1 = threading.Thread(target=grab, args=("worker-A",))
        t2 = threading.Thread(target=grab, args=("worker-B",))
        t1.start()
        t2.start()
        t1.join()
        t2.join()

        won = [c for c in claims if c is not None]
        self.assertEqual(len(won), 1)
        claim_a = won[0]

        # Advance clock past lease expiration -> another worker claims
        claim_b = store.claim_next_job("worker-other", now_epoch=1070.0, lease_seconds=60.0)
        self.assertIsNotNone(claim_b)
        self.assertEqual(claim_b["lease_epoch"], claim_a["lease_epoch"] + 1)

        # Stale worker-A heartbeat & late commit MUST be rejected
        hb_stale = store.heartbeat(
            job_id=claim_a["job_id"],
            claim_token=claim_a["claim_token"],
            lease_epoch=claim_a["lease_epoch"],
            now_epoch=1075.0,
        )
        self.assertFalse(hb_stale["ok"])
        self.assertEqual(hb_stale["code"], "LEASE_LOST")

        commit_stale = store.commit_success(
            job_id=claim_a["job_id"],
            claim_token=claim_a["claim_token"],
            lease_epoch=claim_a["lease_epoch"],
            result_payload={"referenceSnapshot": {"indexVersion": "test-idx-v1"}, "candidates": [], "conclusion": "no_match_above_threshold"},
            now_epoch=1076.0,
        )
        self.assertFalse(commit_stale["ok"])
        self.assertEqual(commit_stale["code"], "LEASE_LOST")

    def test_03_asset_version_and_analysis_generation_rejection(self) -> None:
        store, worker, up_dir = self._setup_store_with_2_sources("c03")
        obj1 = up_dir / "v_asset_v1.mp4"
        obj2 = up_dir / "v_asset_v2.mp4"
        shutil.copy2(SAMPLE_SRC_SHORT, obj1)
        shutil.copy2(SAMPLE_SRC_OTHER, obj2)

        r1 = store.upload_complete(video_id="vid_ver", author_id="u1", storage_object=str(obj1), object_generation="g1")

        # Simulate asset replacement right before worker commits v1!
        def tamper_version(ctx: dict) -> None:
            store.upload_complete(video_id="vid_ver", author_id="u1", storage_object=str(obj2), object_generation="g2")

        res1 = worker.process_one(target_job_id=r1["jobId"], before_commit_hook=tamper_version)
        self.assertFalse(res1["commit"]["ok"])
        self.assertEqual(res1["commit"]["code"], "ASSET_VERSION_STALE")

        # Process v2 and bump analysisGeneration mid-flight -> rejected with ANALYSIS_SUPERSEDED
        r2_id = store.get_client_video_status("vid_ver")
        self.assertEqual(r2_id["assetVersion"], 2)

        def bump_gen(ctx: dict) -> None:
            store.bump_analysis_generation("vid_ver")

        res2 = worker.process_one(before_commit_hook=bump_gen)
        self.assertFalse(res2["commit"]["ok"])
        self.assertEqual(res2["commit"]["code"], "ANALYSIS_SUPERSEDED")

        # Latest generation succeeds cleanly
        res3 = worker.process_one()
        self.assertTrue(res3["commit"]["ok"])

        # Soft delete between claim & commit -> ASSET_NOT_FOUND
        store.upload_complete(video_id="vid_del", author_id="u1", storage_object=str(obj1))
        res_del = worker.process_one(before_commit_hook=lambda _ctx: store.soft_delete_video("vid_del"))
        self.assertFalse(res_del["commit"]["ok"])
        self.assertEqual(res_del["commit"]["code"], "ASSET_NOT_FOUND")

    def test_04_crash_before_and_after_commit_recovery(self) -> None:
        store, worker, up_dir = self._setup_store_with_2_sources("c04")
        obj = up_dir / "v_crash.mp4"
        shutil.copy2(SAMPLE_SRC_SHORT, obj)
        up = store.upload_complete(video_id="vid_crash", author_id="u1", storage_object=str(obj))

        # Crash before commit -> staged blob logged, DB not corrupted, retry succeeds
        def crash_hook(_ctx: dict) -> None:
            raise CrashBeforeCommitError("Simulated crash after blob staging")

        with self.assertRaises(CrashBeforeCommitError):
            worker.process_one(target_job_id=up["jobId"], now_epoch=2000.0, before_commit_hook=crash_hook)

        conn = store._connect()
        staged_count = conn.execute("SELECT COUNT(*) AS c FROM staged_blobs WHERE job_id=? AND status='staged'", (up["jobId"],)).fetchone()["c"]
        res_count_before = conn.execute("SELECT COUNT(*) AS c FROM analysis_results WHERE job_id=?", (up["jobId"],)).fetchone()["c"]
        conn.close()
        self.assertEqual(staged_count, 2)
        self.assertEqual(res_count_before, 0)

        # Lease expired -> retry commits cleanly once & idempotent ack on replay!
        captured: dict = {}

        def capture_after(ctx: dict) -> None:
            captured.update(ctx)

        ok_res = worker.process_one(target_job_id=up["jobId"], now_epoch=2100.0, after_commit_before_ack_hook=capture_after)
        self.assertTrue(ok_res["commit"]["ok"])
        self.assertFalse(ok_res["commit"]["idempotentAck"])

        # Simulate crash after commit before ack -> winning worker retries commit_success -> idempotentAck=True, still 1 result row!
        ack_res = store.commit_success(
            job_id=captured["job"]["job_id"],
            claim_token=captured["job"]["claim_token"],
            lease_epoch=int(captured["job"]["lease_epoch"]),
            result_payload=captured["result_payload"],
            now_epoch=2101.0,
        )
        self.assertTrue(ack_res["ok"])
        self.assertTrue(ack_res["idempotentAck"])

    def test_05_index_stale_self_match_and_duplicate_other_id(self) -> None:
        store, worker, up_dir = self._setup_store_with_2_sources("c05")

        # Same bytes as gallery source 147697554, uploaded as same videoId -> self-match MUST be excluded!
        obj_self = up_dir / "147697554.mp4"
        shutil.copy2(SAMPLE_SRC_SHORT, obj_self)
        up_self = store.upload_complete(video_id="147697554", author_id="orig", storage_object=str(obj_self))
        out_self = worker.process_one(target_job_id=up_self["jobId"])
        self.assertTrue(out_self["commit"]["ok"])
        self.assertEqual(out_self["candidateCount"], 0)
        self.assertTrue(out_self["result"]["referenceSnapshot"]["excludedQueryVideoId"])

        # Same bytes uploaded as DIFFERENT videoId -> matches gallery source 147697554 via exact SHA-256!
        # First test INDEX_STALE if gallery source 147697554 is tombstoned right before commit
        up_dup = store.upload_complete(video_id="vid_dup_other", author_id="reup", storage_object=str(obj_self))
        out_stale = worker.process_one(
            target_job_id=up_dup["jobId"],
            before_commit_hook=lambda _c: store.tombstone_gallery_source("test-idx-v1", "147697554"),
        )
        self.assertFalse(out_stale["commit"]["ok"])
        self.assertEqual(out_stale["commit"]["code"], "INDEX_STALE")

    def test_06_http_flow_pending_privacy_role_guards_and_no_autoblock(self) -> None:
        store, worker, up_dir = self._setup_store_with_2_sources("c06")
        srv, base_url, _ = start_background_server(store, self.loader)
        try:
            obj = up_dir / "combine_hn.mp4"
            shutil.copy2(SAMPLE_SRC_OTHER, obj)

            # Spoofed client headers WITHOUT valid Bearer token MUST receive 401/403
            c1, _ = _http_json(f"{base_url}/api/v1/internal/blobs/anything", "GET", headers={"X-Actor-Role": "admin"})
            self.assertEqual(c1, 403)
            c2, _ = _http_json(f"{base_url}/api/v1/analysis_jobs", "POST", body={}, headers={"X-Actor-Role": "admin"})
            self.assertEqual(c2, 403)
            c3, _ = _http_json(f"{base_url}/api/v1/admin/moderation/vid_hn/decide", "POST", body={"decision": "approved"}, headers={"X-Actor-Role": "admin"})
            self.assertEqual(c3, 401)

            # Real login for creator_a & admin_demo -> server-issued HMAC tokens
            l_a, tok_a_res = _http_json(f"{base_url}/api/v1/auth/login", "POST", body={"username": "creator_a", "password": "vf_demo_pass_a"})
            self.assertEqual(l_a, 200)
            tok_a = tok_a_res["token"]

            l_adm, tok_adm_res = _http_json(f"{base_url}/api/v1/auth/login", "POST", body={"username": "admin_demo", "password": "vf_admin_pass_1"})
            self.assertEqual(l_adm, 200)
            tok_adm = tok_adm_res["token"]

            # Creator A cannot call Admin decide even with valid Creator Bearer token + spoofed X-Actor-Role!
            c4, _ = _http_json(
                f"{base_url}/api/v1/admin/moderation/vid_hn/decide",
                "POST",
                body={"decision": "approved"},
                headers={"Authorization": f"Bearer {tok_a}", "X-Actor-Role": "admin"},
            )
            self.assertEqual(c4, 403)

            # Upload media bytes via authenticated HTTP upload + upload-complete
            up_media_code, up_media = (lambda b: (lambda req: (lambda r: (r.status, json.loads(r.read().decode())))(urllib.request.urlopen(req, timeout=15)))(
                urllib.request.Request(f"{base_url}/api/v1/media/upload", data=b, method="POST", headers={"Authorization": f"Bearer {tok_a}", "Content-Type": "video/mp4"})
            ))(obj.read_bytes())
            self.assertEqual(up_media_code, 201)

            code, up_json = _http_json(
                f"{base_url}/api/v1/videos/upload-complete",
                "POST",
                body={
                    "videoId": "vid_hn",
                    "authorId": "spoofed_other_user",  # Server MUST ignore forged body authorId!
                    "storageObject": up_media["storageObject"],
                    "objectGeneration": up_media["objectGeneration"],
                    "expectedSha256": up_media["serverSha256"],
                    "title": "Combine test",
                },
                headers={"Authorization": f"Bearer {tok_a}"},
            )
            self.assertEqual(code, 201)
            self.assertFalse(up_json["isPublic"])

            out = worker.process_one(target_job_id=up_json["jobId"])
            self.assertTrue(out["commit"]["ok"])
            self.assertEqual(out["conclusion"], "similarity_candidates_found")  # DINO matches combine 106640528!

            # Pending video MUST NOT be leaked to public feed or public media stream and MUST NOT be auto-blocked!
            _, feed_before = _http_json(f"{base_url}/api/v1/feed/public")
            self.assertEqual(feed_before["videos"], [])
            try:
                urllib.request.urlopen(f"{base_url}/api/v1/media/public/vid_hn", timeout=10)
                self.fail("Unapproved video streamed via public endpoint!")
            except urllib.error.HTTPError as err:
                self.assertEqual(err.code, 403)

            # Authenticated creator sees own status (resolved server authorId == creator_a)
            st_code, client_stat = _http_json(
                f"{base_url}/api/v1/videos/vid_hn/status",
                headers={"Authorization": f"Bearer {tok_a}"},
            )
            self.assertEqual(st_code, 200)
            self.assertEqual(client_stat["authorId"], "creator_a")
            self.assertEqual(client_stat["moderationStatus"], "pending_review")
            self.assertFalse(client_stat["isPublic"])

            # Another creator (creator_b) CANNOT read creator_a's pending status!
            _, tok_b_res = _http_json(f"{base_url}/api/v1/auth/login", "POST", body={"username": "creator_b", "password": "vf_demo_pass_b"})
            tok_b = tok_b_res["token"]
            b_stat_code, _ = _http_json(
                f"{base_url}/api/v1/videos/vid_hn/status",
                headers={"Authorization": f"Bearer {tok_b}"},
            )
            self.assertEqual(b_stat_code, 403)

            # Admin sees full evidence & candidate_only signal in moderation queue
            q_code, queue_res = _http_json(
                f"{base_url}/api/v1/admin/moderation/queue?status=pending",
                "GET",
                headers={"Authorization": f"Bearer {tok_adm}"},
            )
            self.assertEqual(q_code, 200)
            self.assertEqual(queue_res["count"], 1)
            self.assertEqual(queue_res["items"][0]["review_signal"], "candidate_only")
            self.assertEqual(queue_res["items"][0]["candidates"][0]["sourceVideoId"], "106640528")

            # Admin explicitly approves -> now appears on public feed; reject removes it!
            dec_code, _ = _http_json(
                f"{base_url}/api/v1/admin/moderation/vid_hn/decide",
                "POST",
                body={"decision": "approved", "note": "Independent creator footage confirmed by human review"},
                headers={"Authorization": f"Bearer {tok_adm}"},
            )
            self.assertEqual(dec_code, 200)
            _, feed_after = _http_json(f"{base_url}/api/v1/feed/public")
            self.assertEqual([v["video_id"] for v in feed_after["videos"]], ["vid_hn"])

            _http_json(
                f"{base_url}/api/v1/admin/moderation/vid_hn/decide",
                "POST",
                body={"decision": "rejected", "note": "Re-rejected after audit"},
                headers={"Authorization": f"Bearer {tok_adm}"},
            )
            _, feed_revoked = _http_json(f"{base_url}/api/v1/feed/public")
            self.assertEqual(feed_revoked["videos"], [])
        finally:
            srv.shutdown()
            srv.server_close()

    def test_07_media_limit_corrupt_sha_mismatch_and_weights_tamper(self) -> None:
        store, worker, up_dir = self._setup_store_with_2_sources("c07")

        # 1. >60s clip rejected with MEDIA_LIMIT_EXCEEDED (no silent clipping!)
        long_obj = up_dir / "long_67s.mp4"
        shutil.copy2(SAMPLE_LONG_GT60, long_obj)
        up_long = store.upload_complete(
            video_id="vid_long60", author_id="u1", storage_object=str(long_obj), max_duration_seconds=60.0
        )
        out_long = worker.process_one(target_job_id=up_long["jobId"])
        self.assertTrue(out_long["failed"])
        self.assertEqual(out_long["error"]["code"], "MEDIA_LIMIT_EXCEEDED")

        # 2. Corrupt MP4 bytes -> NO_DECODABLE_FRAMES / INVALID_MEDIA
        corrupt_obj = up_dir / "corrupt.mp4"
        corrupt_obj.write_bytes(b"not-a-valid-mp4-container")
        up_bad = store.upload_complete(video_id="vid_bad", author_id="u1", storage_object=str(corrupt_obj))
        out_bad = worker.process_one(target_job_id=up_bad["jobId"])
        self.assertTrue(out_bad["failed"])
        self.assertIn(out_bad["error"]["code"], ("INVALID_MEDIA", "NO_DECODABLE_FRAMES"))

        # 3. Expected SHA-256 mismatch -> SHA256_MISMATCH
        ok_obj = up_dir / "ok.mp4"
        shutil.copy2(SAMPLE_SRC_SHORT, ok_obj)
        up_sha = store.upload_complete(video_id="vid_sha_bad", author_id="u1", storage_object=str(ok_obj), expected_sha256="0" * 64)
        out_sha = worker.process_one(target_job_id=up_sha["jobId"])
        self.assertTrue(out_sha["failed"])
        self.assertEqual(out_sha["error"]["code"], "SHA256_MISMATCH")

        # 4. Model weights tamper -> MODEL_VERSION_MISMATCH
        tamper_models = self.tmp_root / "tampered_models"
        (tamper_models / "checkpoints").mkdir(parents=True, exist_ok=True)
        (tamper_models / f"facebookresearch_dinov2_{DINOV2_REVISION}").mkdir(parents=True, exist_ok=True)
        (tamper_models / f"facebookresearch_dinov2_{DINOV2_REVISION}/hubconf.py").write_text("# stub", encoding="utf-8")
        (tamper_models / "checkpoints/dinov2_vits14_pretrain.pth").write_bytes(b"wrong weights")
        bad_loader = LockedDinov2Loader(tamper_models)
        with self.assertRaises(PipelineError) as ctx:
            bad_loader.verify_artifacts()
        self.assertEqual(ctx.exception.code, "MODEL_VERSION_MISMATCH")

    def test_08_retry_backoff_and_dead_letter_exhaustion(self) -> None:
        store, _, up_dir = self._setup_store_with_2_sources("c08")
        obj = up_dir / "v_retry.mp4"
        shutil.copy2(SAMPLE_SRC_SHORT, obj)
        up = store.upload_complete(video_id="vid_retry", author_id="u1", storage_object=str(obj), max_attempts=3)

        # Attempt 1 transient error -> retry_wait (+5s)
        c1 = store.claim_next_job("w1", now_epoch=1000.0, target_job_id=up["jobId"])
        f1 = store.commit_failure(
            job_id=up["jobId"],
            claim_token=c1["claim_token"],
            lease_epoch=c1["lease_epoch"],
            error_obj={"code": "STORAGE_UNAVAILABLE", "retryable": True, "phase": "download", "safeMessage": "Transient error 1"},
            now_epoch=1001.0,
        )
        self.assertEqual(f1["status"], "retry_wait")
        self.assertAlmostEqual(f1["nextAttemptAt"], 1006.0)
        self.assertIsNone(store.claim_next_job("w1", now_epoch=1003.0, target_job_id=up["jobId"]))  # backoff not elapsed

        # Attempt 2 transient error -> retry_wait (+20s)
        c2 = store.claim_next_job("w1", now_epoch=1006.5, target_job_id=up["jobId"])
        self.assertIsNotNone(c2)
        f2 = store.commit_failure(
            job_id=up["jobId"],
            claim_token=c2["claim_token"],
            lease_epoch=c2["lease_epoch"],
            error_obj={"code": "STORAGE_UNAVAILABLE", "retryable": True, "phase": "download", "safeMessage": "Transient error 2"},
            now_epoch=1007.0,
        )
        self.assertEqual(f2["status"], "retry_wait")
        self.assertAlmostEqual(f2["nextAttemptAt"], 1027.0)

        # Attempt 3 transient error exhausts max_attempts=3 -> dead_letter + failed result
        c3 = store.claim_next_job("w1", now_epoch=1028.0, target_job_id=up["jobId"])
        f3 = store.commit_failure(
            job_id=up["jobId"],
            claim_token=c3["claim_token"],
            lease_epoch=c3["lease_epoch"],
            error_obj={"code": "STORAGE_UNAVAILABLE", "retryable": True, "phase": "download", "safeMessage": "Transient error 3"},
            now_epoch=1029.0,
        )
        self.assertEqual(f3["status"], "dead_letter")
        res = store.get_analysis_result(up["jobId"])
        self.assertEqual(res["analysisStatus"], "failed")
        self.assertEqual(res["conclusion"], "analysis_unavailable")

    def test_09_wp3_dynamic_copyright_protection_and_revocation(self) -> None:
        """
        WP3 end-to-end:
        1. Creator A uploads a new unique Open-Set clip & requests copyright protection.
        2. Pending video A is NOT registered yet; Worker analyzes A cleanly (no match).
        3. Admin approves video A -> A is registered into SEPARATE dynamic_protected_sources
           WITHOUT touching frozen gallery_index (still 2 benchmark test sources).
        4. Creator B uploads a copy (even with protection flag OFF) -> Worker detects A!
        5. Video B stays pending_review / not public; Admin sees dynamic_protected candidate A.
        6. Admin revokes A's protection -> new upload C copying A no longer matches dynamic index.
        """
        store, worker, up_dir = self._setup_store_with_2_sources("c09")
        unique_clip = DEFAULT_RUNTIME_DIR / "datasets/openset_v1/sources/agriculture/121431188.mp4"
        if not unique_clip.exists():
            # Fallback to another unique verified openset clip inside datasets/openset_v1/sources
            candidates = list((DEFAULT_RUNTIME_DIR / "datasets/openset_v1/sources").rglob("*.mp4"))
            self.assertTrue(candidates, "Expected unpacked openset_v1 source clip")
            unique_clip = candidates[0]

        clip_a = up_dir / "creator_a_orig.mp4"
        shutil.copy2(unique_clip, clip_a)
        up_a = store.upload_complete(
            video_id="vid_creator_a",
            author_id="creator_a",
            storage_object=str(clip_a),
            title="Original Farmer A Clip",
            is_copyright_protected=True,
        )
        self.assertEqual(up_a["copyrightProtectionStatus"], "pending_approval")
        # Not yet approved -> dynamic index still empty!
        self.assertEqual(len(store.list_dynamic_protected_sources()), 0)

        out_a = worker.process_one(target_job_id=up_a["jobId"])
        self.assertTrue(out_a["commit"]["ok"])
        self.assertEqual(out_a["conclusion"], "no_match_above_threshold")

        # Admin approves A -> registers into vf-protected-dynamic-v1, keeps gallery_index untouched
        dec_a = store.admin_decide(
            actor_id="admin_1",
            actor_role="admin",
            video_id="vid_creator_a",
            decision="approved",
            note="Approved original content & copyright protection",
        )
        self.assertEqual(dec_a["copyrightProtectionStatus"], "protected")
        conn = store._connect()
        gal_count = conn.execute("SELECT COUNT(*) AS c FROM gallery_index").fetchone()["c"]
        conn.close()
        self.assertEqual(gal_count, 2)  # Frozen gallery untouched!
        self.assertEqual(len(store.list_dynamic_protected_sources()), 1)

        # Creator B uploads duplicate of A WITHOUT protection toggle
        clip_b = up_dir / "creator_b_reup.mp4"
        shutil.copy2(unique_clip, clip_b)
        up_b = store.upload_complete(
            video_id="vid_creator_b",
            author_id="creator_b",
            storage_object=str(clip_b),
            title="Reupload by B",
            is_copyright_protected=False,
        )
        out_b = worker.process_one(target_job_id=up_b["jobId"])
        self.assertTrue(out_b["commit"]["ok"])
        self.assertEqual(out_b["conclusion"], "similarity_candidates_found")
        cand_ids = [c["sourceVideoId"] for c in out_b["result"]["candidates"]]
        self.assertIn("vid_creator_a", cand_ids)
        cand_a = next(c for c in out_b["result"]["candidates"] if c["sourceVideoId"] == "vid_creator_a")
        self.assertEqual(cand_a["sourceKind"], "dynamic_protected")
        # Video B MUST stay unpublished until Admin review!
        self.assertFalse(store.get_client_video_status("vid_creator_b")["isPublic"])
        q_items = store.get_admin_moderation_queue(status_filter="pending")
        self.assertTrue(any(it["video_id"] == "vid_creator_b" and it["top_candidate_id"] == "vid_creator_a" for it in q_items))

        # Revoke protection for A -> subsequent upload C no longer matches dynamic source A
        store.revoke_copyright_protection(actor_id="admin_1", actor_role="admin", video_id="vid_creator_a")
        up_c = store.upload_complete(
            video_id="vid_creator_c",
            author_id="creator_b",
            storage_object=str(clip_b),
            title="Upload after revoke",
            is_copyright_protected=False,
        )
        out_c = worker.process_one(target_job_id=up_c["jobId"])
        self.assertTrue(out_c["commit"]["ok"])
        self.assertEqual(out_c["candidateCount"], 0)


if __name__ == "__main__":
    unittest.main(verbosity=2)
