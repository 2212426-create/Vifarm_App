"""Dataset-independent coordinator contracts. No media decoding or inference.

The .bin objects and index identifier are explicit storage-contract fixtures,
not gallery assets, extracted features, model outputs or research evidence.
"""
from pathlib import Path
import sys
import tempfile
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from store import CoordinatorStore


class StoreContracts(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory(prefix="vifarm-contract-")
        self.addCleanup(self.temp.cleanup)
        self.store = CoordinatorStore(Path(self.temp.name))
        self.asset = self.store.storage_root / "contract-only.bin"
        self.asset.write_bytes(b"storage contract only; no inference")

    def upload(self, **extra):
        return self.store.upload_complete(
            video_id="contract-video", author_id="contract-owner",
            storage_object=str(self.asset), reference_index_version="contract-index-only",
            now_epoch=1000, **extra)

    def claim(self, worker="worker-A", now=1000):
        return self.store.claim_next_job(worker, now_epoch=now, lease_seconds=30)

    def failure(self, claim, now=1001, retryable=False):
        return self.store.commit_failure(
            job_id=claim["job_id"], claim_token=claim["claim_token"],
            lease_epoch=claim["lease_epoch"], now_epoch=now,
            error_obj={"code": "INVALID_MEDIA", "retryable": retryable})

    def test_duplicate_upload_enqueues_once(self):
        first, second = self.upload(), self.upload()
        self.assertTrue(first["createdNewJob"])
        self.assertFalse(second["createdNewJob"])
        self.assertEqual(first["jobId"], second["jobId"])
        self.assertIsNotNone(self.claim())
        self.assertIsNone(self.claim("worker-B", 1001))

    def test_expired_worker_cannot_commit_failure(self):
        self.upload()
        claim = self.claim()
        before = self.store.get_video_record("contract-video")
        self.assertEqual(self.failure(claim, now=1031), {"ok": False, "code": "LEASE_LOST"})
        self.assertEqual(self.store.get_video_record("contract-video"), before)
        self.assertIsNone(self.store.get_analysis_result(claim["job_id"]))
        recovered = self.claim("worker-B", 1032)
        self.assertEqual(recovered["lease_epoch"], claim["lease_epoch"] + 1)

    def test_reclaimed_lease_rejects_previous_attempt(self):
        self.upload()
        old = self.claim()
        new = self.claim("worker-B", 1031)
        self.assertEqual(self.failure(old, now=1032)["code"], "LEASE_LOST")
        self.assertTrue(self.failure(new, now=1033)["ok"])

    def test_retry_wait_and_max_attempts(self):
        self.upload(max_attempts=2)
        first = self.claim()
        retry = self.failure(first, retryable=True)
        self.assertEqual(retry["status"], "retry_wait")
        self.assertIsNone(self.claim(now=retry["nextAttemptAt"] - 0.1))
        second = self.claim(now=retry["nextAttemptAt"])
        end = self.failure(second, now=retry["nextAttemptAt"] + 1, retryable=True)
        self.assertEqual(end["status"], "dead_letter")
        self.assertIsNone(self.claim(now=2000))

    def test_replaced_asset_rejects_old_failure(self):
        self.upload()
        old = self.claim()
        replaced = self.upload(object_generation="gen-2")
        before = self.store.get_video_record("contract-video")
        self.assertFalse(self.failure(old)["ok"])
        self.assertEqual(self.store.get_video_record("contract-video"), before)
        self.assertEqual(replaced["assetVersion"], 2)
        self.assertIsNone(self.store.get_analysis_result(old["job_id"]))

    def test_deleted_asset_rejects_old_failure(self):
        self.upload()
        old = self.claim()
        self.store.soft_delete_video("contract-video", now_epoch=1001)
        self.assertFalse(self.failure(old, now=1002)["ok"])
        self.assertEqual(self.store.get_video_record("contract-video")["media_state"], "deleted")


class AdapterTestSafety(unittest.TestCase):
    def test_only_dedicated_emulator_namespace_can_be_reset(self):
        from qa_test_safety import require_adapter_test_environment
        valid = {"GCLOUD_PROJECT": "demo-vifarm-research-contract", "FIRESTORE_EMULATOR_HOST": "127.0.0.1:8187"}
        self.assertEqual(require_adapter_test_environment(valid), (valid["GCLOUD_PROJECT"], valid["FIRESTORE_EMULATOR_HOST"]))
        for changes in ({"GCLOUD_PROJECT": "demo-vifarm-recovery"}, {"GCLOUD_PROJECT": "mytiktokclone-f9789"},
                        {"FIRESTORE_EMULATOR_HOST": "remote.example:8187"}, {"GOOGLE_APPLICATION_CREDENTIALS": "credential.json"}):
            with self.subTest(changes=changes), self.assertRaises(RuntimeError):
                require_adapter_test_environment({**valid, **changes})


if __name__ == "__main__":
    unittest.main()
