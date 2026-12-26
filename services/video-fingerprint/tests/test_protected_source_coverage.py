"""Unit tests for WP4 Protected Source Coverage & Per-Source Fault Isolation."""
from __future__ import annotations

import sys
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

import numpy as np

SERVICE_DIR = Path(__file__).resolve().parents[1]
if str(SERVICE_DIR) not in sys.path:
    sys.path.insert(0, str(SERVICE_DIR))

from firebase_adapter import FirebaseCopyrightAdapter, classify_protected_source_error
from pipeline import PipelineError


class _FakeSnap:
    def __init__(self, doc_id: str, data: dict | None):
        self.id = doc_id
        self._data = data
        self.exists = data is not None

    def to_dict(self):
        return dict(self._data) if self._data is not None else None


class _FakeDocRef:
    def __init__(self, store: dict[str, dict], doc_id: str):
        self._store = store
        self._id = doc_id

    def get(self):
        return _FakeSnap(self._id, self._store.get(self._id))

    def set(self, payload: dict, merge: bool = False):
        if merge and self._id in self._store:
            self._store[self._id].update(payload)
        else:
            self._store[self._id] = dict(payload)


class _FakeCollection:
    def __init__(self, store: dict[str, dict]):
        self._store = store

    def document(self, doc_id: str):
        return _FakeDocRef(self._store, doc_id)

    def where(self, *args, **kwargs):
        return self

    def stream(self):
        return [_FakeSnap(k, v) for k, v in self._store.items()]


class _FakeDB:
    def __init__(self, initial: dict[str, dict[str, dict]]):
        self._cols = {k: {dk: dict(dv) for dk, dv in v.items()} for k, v in initial.items()}

    def collection(self, name: str):
        self._cols.setdefault(name, {})
        return _FakeCollection(self._cols[name])


class TestProtectedSourceCoverage(unittest.TestCase):
    def test_error_classification_distinguishes_unsupported_vs_failed(self):
        st1, r1 = classify_protected_source_error(
            PipelineError("MEDIA_TOO_LONG", False, "probe", "Video duration 72.40s exceeds limit 60.00s (no silent truncation)")
        )
        self.assertEqual(st1, "unsupported")
        self.assertIn("72.40s", r1)

        st2, r2 = classify_protected_source_error(RuntimeError("HTTP 503 upstream timeout"))
        self.assertEqual(st2, "indexing_failed")
        self.assertIn("RuntimeError", r2)

    def test_isolated_oversized_and_failed_sources_do_not_block_valid_source(self):
        db = _FakeDB({
            "protected_sources": {
                "src_over_60s": {"videoId": "src_over_60s", "status": "active", "assetVersion": 1, "videoUri": "https://example.test/long.mp4"},
                "src_corrupt": {"videoId": "src_corrupt", "status": "active", "assetVersion": 1, "videoUri": "https://example.test/broken.mp4"},
                "src_valid_27s": {"videoId": "src_valid_27s", "status": "active", "assetVersion": 1, "videoUri": "https://example.test/ok.mp4"},
            },
            "videos": {
                "src_over_60s": {"videoId": "src_over_60s", "assetVersion": 1, "authorId": "u1", "moderationStatus": "approved", "copyrightProtectionStatus": "protected"},
                "src_corrupt": {"videoId": "src_corrupt", "assetVersion": 1, "authorId": "u2", "moderationStatus": "approved", "copyrightProtectionStatus": "protected"},
                "src_valid_27s": {"videoId": "src_valid_27s", "assetVersion": 1, "authorId": "u3", "moderationStatus": "approved", "copyrightProtectionStatus": "protected"},
            },
        })

        with tempfile.TemporaryDirectory() as td:
            adapter = FirebaseCopyrightAdapter(
                project_id="test-proj",
                runtime_dir=Path(td),
                db_client=db,
            )

            def fake_download(job):
                p = Path(td) / f"{job['videoId']}.mp4"
                p.write_bytes(b"fake")
                return p

            def fake_extract(local_media, model_loader, **kwargs):
                name = Path(local_media).stem
                if name == "src_over_60s":
                    raise PipelineError("MEDIA_TOO_LONG", False, "probe", "Video duration 72.40s exceeds limit 60.00s (no silent truncation)")
                if name == "src_corrupt":
                    raise RuntimeError("Corrupt moov atom")
                return {
                    "pipeline_version": "vf-hybrid-union-1fps-v1",
                    "sha256": "a" * 64,
                    "times": [0.0, 1.0],
                    "media": {"durationSeconds": 27.13, "sampledFrameCount": 27, "sampleFps": 1.0, "width": 720, "height": 1280, "fps": 30.0},
                    "phash": {"version": "phash-dct63-v1", "hashes": ["0000000000000001", "0000000000000002"], "mirrored_hashes": ["0000000000000001", "0000000000000002"]},
                    "dinov2": {"embeddings": np.ones((2, 384), dtype=np.float32) / np.sqrt(384.0)},
                }

            with patch.object(adapter, "download_video_asset", side_effect=fake_download), \
                 patch("firebase_adapter.extract_features", side_effect=fake_extract):
                items = adapter.sync_dynamic_protected_sources(model_loader=None)

            # Only valid 27s source is active in matcher; oversized & corrupt are isolated!
            self.assertEqual(len(items), 1)
            self.assertEqual(items[0]["source_video_id"], "src_valid_27s")

            # Verify explicit Firestore statuses — unsupported/failed NEVER marked protectedInMatcher=True
            p_over = db._cols["protected_sources"]["src_over_60s"]
            p_err = db._cols["protected_sources"]["src_corrupt"]
            p_ok = db._cols["protected_sources"]["src_valid_27s"]

            self.assertEqual(p_over["indexingStatus"], "unsupported")
            self.assertFalse(p_over["protectedInMatcher"])
            self.assertIn("72.40s", p_over["indexingReason"])

            self.assertEqual(p_err["indexingStatus"], "indexing_failed")
            self.assertFalse(p_err["protectedInMatcher"])

            self.assertEqual(p_ok["indexingStatus"], "indexed")
            self.assertEqual(p_ok["featureSyncStatus"], "synced")
            self.assertTrue(p_ok["protectedInMatcher"])

            # Verify summary counts
            cov = adapter._dynamic_coverage_summary
            self.assertEqual(cov["totalRegistered"], 3)
            self.assertEqual(cov["indexed"], 1)
            self.assertEqual(cov["unsupported"], 1)
            self.assertEqual(cov["indexing_failed"], 1)


if __name__ == "__main__":
    unittest.main()
