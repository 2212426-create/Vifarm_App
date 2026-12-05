"""Integration & contract tests for FirebaseCopyrightAdapter + FirebaseCopyrightWorker.

Run against Firestore Emulator (FIRESTORE_EMULATOR_HOST=127.0.0.1:8080) or live test env.
"""
from __future__ import annotations

import os
import sys
import tempfile
import threading
import unittest
from http.server import SimpleHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path

import requests
from google.auth.credentials import AnonymousCredentials
from google.cloud import firestore as gcf

SERVICE_DIR = Path(__file__).resolve().parents[1]
if str(SERVICE_DIR) not in sys.path:
    sys.path.insert(0, str(SERVICE_DIR))

from config import DEFAULT_MODEL_DIR, DEFAULT_RUNTIME_DIR, PIPELINE_VERSION  # noqa: E402
from firebase_adapter import FirebaseCopyrightAdapter, now_ms  # noqa: E402
from firebase_worker import FirebaseCopyrightWorker  # noqa: E402
from pipeline import sha256_file  # noqa: E402


DEMO_LIVE_DIR = Path(__file__).resolve().parents[3] / "DEMO_LIVE"


class _QuietHandler(SimpleHTTPRequestHandler):
    def log_message(self, format: str, *args) -> None:  # noqa: A002
        return


class TestFirebaseAdapterAndWorker(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        if not os.environ.get("FIRESTORE_EMULATOR_HOST"):
            raise unittest.SkipTest("FIRESTORE_EMULATOR_HOST not set; run under firebase emulators:exec")
        cls.project_id = os.environ.get("GCLOUD_PROJECT", "mytiktokclone-f9789")
        cls.db = gcf.Client(project=cls.project_id, credentials=AnonymousCredentials())

        # Local HTTP server serving DEMO_LIVE MP4s to test real HTTPS media download
        handler = lambda *args, **kwargs: _QuietHandler(*args, directory=str(DEMO_LIVE_DIR), **kwargs)
        cls.httpd = ThreadingHTTPServer(("127.0.0.1", 0), handler)
        cls.port = cls.httpd.server_address[1]
        cls.http_thread = threading.Thread(target=cls.httpd.serve_forever, daemon=True)
        cls.http_thread.start()

    @classmethod
    def tearDownClass(cls) -> None:
        if hasattr(cls, "httpd"):
            cls.httpd.shutdown()
            cls.httpd.server_close()

    def setUp(self) -> None:
        emu = os.environ["FIRESTORE_EMULATOR_HOST"]
        requests.delete(
            f"http://{emu}/emulator/v1/projects/{self.project_id}/databases/(default)/documents",
            timeout=10,
        )
        self.tmp_dir = Path(tempfile.mkdtemp(prefix="vf_fb_test_"))
        # Copy/share existing runtime coordinator.db if present for Gallery v1.0 index
        src_db = DEFAULT_RUNTIME_DIR / "coordinator.db"
        if src_db.exists():
            import shutil

            shutil.copy2(src_db, self.tmp_dir / "coordinator.db")
            src_blobs = DEFAULT_RUNTIME_DIR / "blobs"
            if src_blobs.exists():
                shutil.copytree(src_blobs, self.tmp_dir / "blobs", dirs_exist_ok=True)
        self.adapter = FirebaseCopyrightAdapter(
            project_id=self.project_id,
            runtime_dir=self.tmp_dir,
            db_client=self.db,
        )
        self.worker = FirebaseCopyrightWorker(
            self.adapter,
            worker_id="test-fb-worker",
            model_dir=DEFAULT_MODEL_DIR,
            lease_seconds=30.0,
            heartbeat_interval=5.0,
        )

    def _media_url(self, filename: str) -> str:
        return f"http://127.0.0.1:{self.port}/{filename}"

    def test_01_idempotent_reconcile_and_missing_job_recovery(self) -> None:
        vid = "test_vid_reconcile_1"
        self.db.collection("videos").document(vid).set({
            "videoId": vid,
            "authorId": "creator_a",
            "username": "nongsach_a",
            "title": "A Original",
            "videoUri": self._media_url("A_original.mp4"),
            "assetVersion": 1,
            "analysisGeneration": 1,
            "moderationStatus": "pending_review",
            "mediaState": "pending_analysis",
            "analysisStatus": "queued",
            "isPublic": False,
            "copyrightProtectionRequested": True,
            "copyrightProtectionStatus": "pending_approval",
            "timestamp": now_ms(),
        })
        # Even without analysis_requests doc, reconcile_missing_jobs recovers it!
        c1 = self.adapter.reconcile_missing_jobs()
        c2 = self.adapter.reconcile_missing_jobs()
        self.assertGreaterEqual(c1, 1)
        self.assertEqual(c2, 0)  # Strictly idempotent

        v_doc = self.db.collection("videos").document(vid).get().to_dict()
        self.assertTrue(v_doc["activeJobId"])
        self.assertFalse(v_doc["isPublic"])

    def test_02_dynamic_protection_flow_and_revoke(self) -> None:
        self.worker.preload_all()
        vid_a = "test_vid_dyn_a"
        vid_b = "test_vid_dyn_b_watermark"
        vid_c = "test_vid_dyn_c_unrelated"

        # 1. Creator A uploads A_original.mp4 (not in Gallery v1.0)
        self.db.collection("videos").document(vid_a).set({
            "videoId": vid_a,
            "authorId": "creator_a",
            "username": "nongsach_a",
            "title": "A Original",
            "videoUri": self._media_url("A_original.mp4"),
            "assetVersion": 1,
            "analysisGeneration": 1,
            "moderationStatus": "pending_review",
            "mediaState": "pending_analysis",
            "analysisStatus": "queued",
            "isPublic": False,
            "copyrightProtectionRequested": True,
            "copyrightProtectionStatus": "pending_approval",
            "timestamp": now_ms(),
        })
        self.adapter.reconcile_missing_jobs()
        out_a = self.worker.process_one()
        self.assertIsNotNone(out_a)
        self.assertEqual(out_a["conclusion"], "no_match_above_threshold")

        # Pending video MUST stay pending_review & isPublic=False after Worker finishes
        va_doc = self.db.collection("videos").document(vid_a).get().to_dict()
        self.assertEqual(va_doc["moderationStatus"], "pending_review")
        self.assertFalse(va_doc["isPublic"])

        # 2. Admin approves & activates dynamic protection on A
        self.db.collection("videos").document(vid_a).update({
            "moderationStatus": "approved",
            "isPublic": True,
            "copyrightProtectionStatus": "protected",
        })
        self.db.collection("protected_sources").document(vid_a).set({
            "videoId": vid_a,
            "authorId": "creator_a",
            "authorUsername": "nongsach_a",
            "title": "A Original",
            "videoUri": self._media_url("A_original.mp4"),
            "sha256": va_doc["sha256"],
            "assetVersion": 1,
            "status": "active",
            "updatedAtMs": now_ms(),
        })

        # 3. Creator B uploads B_watermark.mp4 -> must match A in vf-protected-dynamic-v1!
        self.db.collection("videos").document(vid_b).set({
            "videoId": vid_b,
            "authorId": "creator_b",
            "username": "nhavuon_b",
            "title": "B Watermark",
            "videoUri": self._media_url("B_watermark.mp4"),
            "assetVersion": 1,
            "analysisGeneration": 1,
            "moderationStatus": "pending_review",
            "mediaState": "pending_analysis",
            "analysisStatus": "queued",
            "isPublic": False,
            "copyrightProtectionRequested": False,
            "copyrightProtectionStatus": "none",
            "timestamp": now_ms(),
        })
        self.adapter.reconcile_missing_jobs()
        out_b = self.worker.process_one()
        self.assertIsNotNone(out_b)
        self.assertEqual(out_b["conclusion"], "similarity_candidates_found")
        cands = out_b["result"]["candidates"]
        self.assertTrue(any(c["sourceVideoId"] == vid_a and c["sourceKind"] == "dynamic_protected" for c in cands))

        # 4. Admin revokes protection -> Worker drops it from dynamic index on next sync!
        self.db.collection("protected_sources").document(vid_a).update({
            "status": "revoked",
            "updatedAtMs": now_ms(),
        })
        dyn_items = self.adapter.sync_dynamic_protected_sources(self.worker.model_loader)
        self.assertFalse(any(d["source_video_id"] == vid_a for d in dyn_items))

        # 5. Creator B uploads C_unrelated.mp4 -> 0 candidates
        self.db.collection("videos").document(vid_c).set({
            "videoId": vid_c,
            "authorId": "creator_b",
            "username": "nhavuon_b",
            "title": "C Unrelated",
            "videoUri": self._media_url("C_unrelated.mp4"),
            "assetVersion": 1,
            "analysisGeneration": 1,
            "moderationStatus": "pending_review",
            "mediaState": "pending_analysis",
            "analysisStatus": "queued",
            "isPublic": False,
            "timestamp": now_ms(),
        })
        self.adapter.reconcile_missing_jobs()
        out_c = self.worker.process_one()
        self.assertEqual(out_c["conclusion"], "no_match_above_threshold")

    def test_03_lease_expiry_and_crash_recovery(self) -> None:
        self.worker.preload_all()
        vid = "test_vid_crash_1"
        self.db.collection("videos").document(vid).set({
            "videoId": vid,
            "authorId": "creator_a",
            "username": "nongsach_a",
            "title": "Crash Recovery Test",
            "videoUri": self._media_url("C_unrelated.mp4"),
            "assetVersion": 1,
            "analysisGeneration": 1,
            "moderationStatus": "pending_review",
            "mediaState": "pending_analysis",
            "analysisStatus": "queued",
            "isPublic": False,
            "timestamp": now_ms(),
        })
        self.adapter.reconcile_missing_jobs()
        # Simulate crashed worker that claimed the job and left an expired lease
        claimed = self.adapter.claim_next_job("dead-worker", lease_seconds=0.01)
        self.assertIsNotNone(claimed)
        job_id = claimed["jobId"]
        self.db.collection("analysis_jobs").document(job_id).update({
            "leaseExpiresAt": now_ms() - 5000,
        })
        # Healthy worker reclaims and completes cleanly
        recovered = self.worker.process_one()
        self.assertIsNotNone(recovered)
        self.assertEqual(recovered["jobId"], job_id)
        self.assertEqual(recovered["conclusion"], "no_match_above_threshold")
        job_doc = self.db.collection("analysis_jobs").document(job_id).get().to_dict()
        self.assertEqual(job_doc["status"], "completed")
        self.assertEqual(job_doc["leaseEpoch"], 2)


if __name__ == "__main__":
    unittest.main(verbosity=2)
