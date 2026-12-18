"""WP2 Production Isolation Gate Proof (VF-V2-009-R2).

Proves fail-closed `allowed_video_ids` isolation across:
  1. `reconcile_missing_jobs()` — skips all real user `analysis_requests` & pending `videos`
  2. `claim_next_job()` — refuses to claim non-allowlisted `analysis_jobs` even via `target_job_id`
  3. `sync_dynamic_protected_sources()` — skips all existing real `protected_sources` with 0 writes/downloads
  4. `read_only_doctor` — writes 0 documents to `system_config/copyright_worker_status`
"""
from __future__ import annotations

import copy
import os
import sys
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

import numpy as np

SERVICE_DIR = Path(__file__).resolve().parents[1]
if str(SERVICE_DIR) not in sys.path:
    sys.path.insert(0, str(SERVICE_DIR))

from firebase_adapter import FirebaseCopyrightAdapter


class _Snap:
    def __init__(self, col_ref, doc_id: str, data: dict | None):
        self.id = doc_id
        self._data = copy.deepcopy(data) if data is not None else None
        self.exists = data is not None
        self.reference = _DocRef(col_ref, doc_id)

    def to_dict(self):
        return copy.deepcopy(self._data) if self._data is not None else None


class _DocRef:
    def __init__(self, col_ref, doc_id: str):
        self._col = col_ref
        self._id = doc_id

    def collection(self, sub: str):
        key = f"{self._col._name}/{self._id}/{sub}"
        return self._col._db.collection(key)

    def get(self, transaction=None):
        return _Snap(self._col, self._id, self._col._store.get(self._id))

    def set(self, payload: dict, merge: bool = False):
        self._col._db.write_log.append((self._col._name, self._id, "set"))
        if merge and self._id in self._col._store:
            self._col._store[self._id].update(copy.deepcopy(payload))
        else:
            self._col._store[self._id] = copy.deepcopy(payload)

    def update(self, payload: dict):
        self._col._db.write_log.append((self._col._name, self._id, "update"))
        self._col._store[self._id].update(copy.deepcopy(payload))

    def delete(self):
        self._col._db.write_log.append((self._col._name, self._id, "delete"))
        self._col._store.pop(self._id, None)


class _FakeTx:
    def __init__(self):
        self._max_attempts = 1
        self._id = None
        self._read_only = False

    def _begin(self, retry_id=None):
        self._id = b"fake-tx"

    def _commit(self):
        return []

    def _rollback(self):
        pass

    def _clean_up(self):
        pass

    def set(self, ref, payload, merge=False):
        ref.set(payload, merge=merge)

    def update(self, ref, payload):
        ref.update(payload)

    def delete(self, ref):
        ref.delete()


class _ColRef:
    def __init__(self, db, name: str):
        self._db = db
        self._name = name
        self._store = db._cols.setdefault(name, {})

    def document(self, doc_id: str):
        return _DocRef(self, doc_id)

    def where(self, *args, **kwargs):
        return self

    def limit(self, n: int):
        return self

    def stream(self):
        return [_Snap(self, k, v) for k, v in list(self._store.items())]


class _FakeDB:
    def __init__(self, initial: dict[str, dict[str, dict]]):
        self._cols = copy.deepcopy(initial)
        self.write_log: list[tuple[str, str, str]] = []

    def collection(self, name: str):
        return _ColRef(self, name)

    def transaction(self):
        return _FakeTx()


class TestProductionIsolationGate(unittest.TestCase):
    def _seed_realistic_production_db(self) -> _FakeDB:
        return _FakeDB({
            "videos": {
                # 2 real existing pending videos (exact IDs from live snapshot)
                "1796133218763": {"videoId": "1796133218763", "authorId": "real_user_1", "moderationStatus": "pending", "mediaState": "pending_analysis", "isPublic": True, "assetVersion": 1, "videoUri": "https://res.cloudinary.com/dbxinpidm/video/upload/real1.mp4"},
                "1797143211679000": {"videoId": "1797143211679000", "authorId": "real_user_2", "moderationStatus": "pending_review", "mediaState": "pending_analysis", "isPublic": False, "assetVersion": 1, "videoUri": "https://res.cloudinary.com/dbxinpidm/video/upload/real2.mp4"},
                # 3 real existing protected source videos
                "1796719243583": {"videoId": "1796719243583", "authorId": "real_user_1", "moderationStatus": "approved", "isPublic": True, "assetVersion": 1},
                "1796726846775": {"videoId": "1796726846775", "authorId": "real_user_1", "moderationStatus": "approved", "isPublic": True, "assetVersion": 1},
                "1796728343929": {"videoId": "1796728343929", "authorId": "real_user_3", "moderationStatus": "approved", "isPublic": True, "assetVersion": 1},
                # 2 explicitly allowlisted smoke test videos
                "vf_v2_009_r2_smoke_src": {"videoId": "vf_v2_009_r2_smoke_src", "authorId": "qa_owner", "moderationStatus": "approved", "isPublic": True, "assetVersion": 1, "videoUri": "https://example.test/smoke_src.mp4"},
                "vf_v2_009_r2_smoke_q1": {"videoId": "vf_v2_009_r2_smoke_q1", "authorId": "qa_uploader", "moderationStatus": "pending_review", "mediaState": "pending_analysis", "isPublic": False, "assetVersion": 1, "videoUri": "https://example.test/smoke_q1.mp4"},
            },
            "analysis_requests": {
                # 4 real existing requested docs
                "1796719243583_v1": {"videoId": "1796719243583", "authorId": "real_user_1", "status": "requested", "assetVersion": 1},
                "1796726846775_v1": {"videoId": "1796726846775", "authorId": "real_user_1", "status": "requested", "assetVersion": 1},
                "1796728343929_v1": {"videoId": "1796728343929", "authorId": "real_user_3", "status": "requested", "assetVersion": 1},
                "1797143211679000_v1": {"videoId": "1797143211679000", "authorId": "real_user_2", "status": "requested", "assetVersion": 1},
                # 1 allowlisted smoke request
                "vf_v2_009_r2_smoke_q1_v1": {"videoId": "vf_v2_009_r2_smoke_q1", "authorId": "qa_uploader", "status": "requested", "assetVersion": 1},
            },
            "analysis_jobs": {
                # Pre-existing real queued job (must NEVER be claimed!)
                "job_real_user_existing": {"jobId": "job_real_user_existing", "videoId": "1797143211679000", "authorId": "real_user_2", "status": "queued", "attempt": 0, "maxAttempts": 3, "leaseEpoch": 0, "createdAtMs": 1},
            },
            "protected_sources": {
                # 3 real existing protected sources (must NEVER be downloaded or mutated!)
                "1796719243583": {"videoId": "1796719243583", "status": "active", "featureSyncStatus": "pending", "assetVersion": 1},
                "1796726846775": {"videoId": "1796726846775", "status": "active", "featureSyncStatus": "pending", "assetVersion": 1},
                "1796728343929": {"videoId": "1796728343929", "status": "active", "featureSyncStatus": "pending", "assetVersion": 1},
                # 1 allowlisted smoke protected source
                "vf_v2_009_r2_smoke_src": {"videoId": "vf_v2_009_r2_smoke_src", "status": "active", "featureSyncStatus": "pending", "assetVersion": 1, "videoUri": "https://example.test/smoke_src.mp4"},
            },
            "system_config": {},
        })

    def test_allowlist_isolates_all_real_production_documents(self):
        db = self._seed_realistic_production_db()
        real_video_ids = {"1796133218763", "1797143211679000", "1796719243583", "1796726846775", "1796728343929"}
        real_req_ids = {"1796719243583_v1", "1796726846775_v1", "1796728343929_v1", "1797143211679000_v1"}
        real_prot_ids = {"1796719243583", "1796726846775", "1796728343929"}

        pre_real_videos = {k: copy.deepcopy(db._cols["videos"][k]) for k in real_video_ids}
        pre_real_reqs = {k: copy.deepcopy(db._cols["analysis_requests"][k]) for k in real_req_ids}
        pre_real_prots = {k: copy.deepcopy(db._cols["protected_sources"][k]) for k in real_prot_ids}
        pre_real_job = copy.deepcopy(db._cols["analysis_jobs"]["job_real_user_existing"])

        allowlist = {"vf_v2_009_r2_smoke_src", "vf_v2_009_r2_smoke_q1"}
        with tempfile.TemporaryDirectory() as td:
            adapter = FirebaseCopyrightAdapter(
                project_id="test-proj",
                runtime_dir=Path(td),
                db_client=db,
                allowed_video_ids=allowlist,
            )

            # 1. Reconcile must ONLY create job for allowlisted vf_v2_009_r2_smoke_q1
            created = adapter.reconcile_missing_jobs()
            self.assertEqual(created, 1)

            # 2. Claim must ONLY claim the allowlisted job — NEVER job_real_user_existing
            claimed_1 = adapter.claim_next_job("smoke-worker")
            self.assertIsNotNone(claimed_1)
            self.assertEqual(claimed_1["videoId"], "vf_v2_009_r2_smoke_q1")

            claimed_2 = adapter.claim_next_job("smoke-worker")
            self.assertIsNone(claimed_2)

            # Even explicit target_job_id targeting a real user job MUST be refused fail-closed!
            claimed_forced = adapter.claim_next_job("smoke-worker", target_job_id="job_real_user_existing")
            self.assertIsNone(claimed_forced)

            # Direct commit_failure / commit_result / heartbeat on non-allowlisted videoId MUST be denied!
            fail_denied = adapter.commit_failure(
                job={"jobId": "job_real_user_existing", "videoId": "1797143211679000", "claimToken": "x", "leaseEpoch": 1},
                error_obj={"code": "TEST", "retryable": False},
            )
            self.assertFalse(fail_denied["ok"])
            self.assertEqual(fail_denied["code"], "ISOLATION_ALLOWLIST_DENIED")

            hb_denied = adapter.heartbeat(job_id="job_real_user_existing", claim_token="x", lease_epoch=0)
            self.assertFalse(hb_denied["ok"])
            self.assertEqual(hb_denied["code"], "ISOLATION_ALLOWLIST_DENIED")

            # 3. Dynamic protected sync must ONLY download/index vf_v2_009_r2_smoke_src
            downloaded_ids: list[str] = []

            def fake_download(job):
                downloaded_ids.append(job["videoId"])
                p = Path(td) / f"{job['videoId']}.mp4"
                p.write_bytes(b"fake")
                return p

            def fake_extract(local_media, model_loader, **kwargs):
                return {
                    "pipeline_version": "vf-hybrid-union-1fps-v1",
                    "sha256": "b" * 64,
                    "times": [0.0, 1.0],
                    "media": {"durationSeconds": 12.0, "sampledFrameCount": 12, "sampleFps": 1.0, "width": 720, "height": 1280, "fps": 30.0},
                    "phash": {"version": "phash-dct63-v1", "hashes": ["0000000000000001", "0000000000000002"], "mirrored_hashes": ["0000000000000001", "0000000000000002"]},
                    "dinov2": {"embeddings": np.ones((2, 384), dtype=np.float32) / np.sqrt(384.0)},
                }

            with patch.object(adapter, "download_video_asset", side_effect=fake_download), \
                 patch("firebase_adapter.extract_features", side_effect=fake_extract):
                synced = adapter.sync_dynamic_protected_sources(model_loader=None)

            self.assertEqual(downloaded_ids, ["vf_v2_009_r2_smoke_src"])
            self.assertEqual([x["source_video_id"] for x in synced], ["vf_v2_009_r2_smoke_src"])

        # 4. Assert ZERO writes & byte-for-byte immutability on every single non-allowlisted real document!
        for k in real_video_ids:
            self.assertEqual(db._cols["videos"][k], pre_real_videos[k], f"Real video {k} was modified!")
        for k in real_req_ids:
            self.assertEqual(db._cols["analysis_requests"][k], pre_real_reqs[k], f"Real analysis_request {k} was modified!")
        for k in real_prot_ids:
            self.assertEqual(db._cols["protected_sources"][k], pre_real_prots[k], f"Real protected_source {k} was modified!")
        self.assertEqual(db._cols["analysis_jobs"]["job_real_user_existing"], pre_real_job)

        for col, doc_id, op in db.write_log:
            self.assertNotIn(doc_id, real_video_ids, f"Unexpected {op} on real {col}/{doc_id}")
            self.assertNotIn(doc_id, real_req_ids, f"Unexpected {op} on real {col}/{doc_id}")
            self.assertNotEqual(doc_id, "job_real_user_existing", f"Unexpected {op} on real job")

    def test_read_only_doctor_writes_zero_heartbeat_docs(self):
        db = self._seed_realistic_production_db()
        with tempfile.TemporaryDirectory() as td:
            adapter = FirebaseCopyrightAdapter(project_id="test-proj", runtime_dir=Path(td), db_client=db)
            adapter.read_only_doctor = True
            adapter.publish_worker_heartbeat({"workerId": "doc", "status": "ready"})
        self.assertEqual(db._cols["system_config"], {})
        self.assertEqual(db.write_log, [])


if __name__ == "__main__":
    unittest.main()
