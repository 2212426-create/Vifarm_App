"""Scoped orchestration contracts; no emulator, network, decoding or cloud writes."""
import sys
import sqlite3
import tempfile
import unittest
from pathlib import Path
from unittest.mock import Mock

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from firebase_adapter import FirebaseCopyrightAdapter
from pipeline import PipelineError
from store import CoordinatorStore
from store import compute_job_id
from config import PIPELINE_VERSION


class Snapshot:
    def __init__(self, key, data):
        self.id, self.data, self.exists = key, data, data is not None
        self.reference = Mock()
        self.reference.update.side_effect = AssertionError('reference write forbidden')
    def to_dict(self):
        return self.data


class ScopedOperation(unittest.TestCase):
    def test_read_only_gallery_connection_cannot_change_schema_or_index(self):
        with tempfile.TemporaryDirectory() as folder:
            CoordinatorStore(folder)
            store = CoordinatorStore(folder, read_only=True)
            connection = store._connect()
            try:
                with self.assertRaises(sqlite3.OperationalError):
                    connection.execute('CREATE TABLE forbidden_change(value)')
            finally:
                connection.close()

    def test_preflight_never_creates_an_empty_gallery(self):
        with tempfile.TemporaryDirectory() as folder:
            with self.assertRaises(PipelineError):
                FirebaseCopyrightAdapter(runtime_dir=folder, reference_read_only=True)
            self.assertFalse((Path(folder)/'coordinator.db').exists())

    def adapter(self, folder, entry=True):
        adapter = object.__new__(FirebaseCopyrightAdapter)
        adapter.reference_read_only = True
        adapter.allowed_video_ids = frozenset({'source'})
        adapter._dynamic_cache_stamp = None
        adapter._dynamic_cache_items = []
        adapter.db = Mock()
        protected = Snapshot('source', {'videoId':'source', 'assetVersion':1,
            'sha256':'a'*64, 'exemptAuthorIds':['licensed-author'], 'rightsVerified':True})
        video = Snapshot('source', {'assetVersion':1,'moderationStatus':'approved',
            'isPublic':True,'authorId':'owner'})
        adapter.db.collection.return_value.where.return_value.stream.return_value = [protected]
        adapter.db.collection.return_value.document.return_value.get.return_value = video
        path = Path(folder)/'cached-feature'
        path.write_bytes(b'isolated-existing-feature')
        manifest = {'sources':{'source':{'assetVersion':1,'sha256':'a'*64,
            'phashPath':str(path),'dinoPath':str(path),'phashSha256':'p','dinoSha256':'d'}}} if entry else {'sources':{}}
        adapter._load_dynamic_manifest = lambda: manifest
        adapter._save_dynamic_manifest = Mock(side_effect=AssertionError('manifest write forbidden'))
        adapter.blobs = Mock()
        adapter.blobs.load_feature_pair.return_value = {'existing':'features'}
        adapter.download_video_asset = Mock(side_effect=AssertionError('download forbidden'))
        return adapter, protected

    def test_complete_cached_reference_is_preserved_without_writes(self):
        with tempfile.TemporaryDirectory() as folder:
            adapter, protected = self.adapter(folder)
            items = adapter.sync_dynamic_protected_sources(None)
            self.assertEqual([item['source_video_id'] for item in items], ['source'])
            self.assertEqual(items[0]['exempt_author_ids'], ('licensed-author',))
            self.assertEqual(items[0]['features'], {'existing':'features'})
            protected.reference.update.assert_not_called()
            adapter.download_video_asset.assert_not_called()
            adapter._save_dynamic_manifest.assert_not_called()

    def test_missing_or_corrupt_reference_never_reduces_candidate_set(self):
        for existing in (False, True):
            with self.subTest(existing=existing), tempfile.TemporaryDirectory() as folder:
                adapter, _ = self.adapter(folder, existing)
                if existing:
                    adapter.blobs.load_feature_pair.side_effect = ValueError('digest mismatch')
                with self.assertRaises(PipelineError) as raised:
                    adapter.sync_dynamic_protected_sources(None)
                self.assertEqual(raised.exception.code, 'REFERENCE_CACHE_REQUIRED')
                adapter.download_video_asset.assert_not_called()

    def test_replaced_reference_is_excluded_without_mutating_its_record(self):
        with tempfile.TemporaryDirectory() as folder:
            adapter, protected = self.adapter(folder)
            adapter.db.collection.return_value.document.return_value.get.return_value = Snapshot('source',
                {'assetVersion':2,'moderationStatus':'approved','isPublic':True})
            self.assertEqual(adapter.sync_dynamic_protected_sources(None), [])
            protected.reference.update.assert_not_called()

    def test_protected_source_can_reuse_its_committed_query_cache_without_sync(self):
        with tempfile.TemporaryDirectory() as folder:
            adapter, _ = self.adapter(folder, entry=False)
            adapter.cache_dir = Path(folder)
            job_id = compute_job_id('source', 1, PIPELINE_VERSION, 1)
            feature = str(Path(folder)/'cached-feature')
            adapter.blobs.save_features.return_value = [
                {'kind':'phash','localPath':feature,'sha256':'p'},
                {'kind':'dinov2_cls','localPath':feature,'sha256':'d'},
            ]
            adapter.cache_analyzed_asset({'jobId':job_id,'videoId':'source','assetVersion':1,'analysisGeneration':1},
                {'pipeline_version':PIPELINE_VERSION,'sha256':'a'*64})
            video = adapter.db.collection.return_value.document.return_value.get.return_value.data
            video.update(activeJobId=job_id,analysisStatus='completed',analysisGeneration=1)
            items = adapter.sync_dynamic_protected_sources(None)
            self.assertEqual([item['source_video_id'] for item in items], ['source'])
            adapter.download_video_asset.assert_not_called()
            adapter._save_dynamic_manifest.assert_not_called()
            self.assertIsNone(adapter._cached_analyzed_asset('source',1,'b'*64,video))

    def test_request_owner_version_are_checked_before_enqueue(self):
        adapter = object.__new__(FirebaseCopyrightAdapter)
        adapter.allowed_video_ids = frozenset({'upload'})
        request = Snapshot('upload_v2', {'videoId':'upload','assetVersion':2,
            'authorId':'owner','status':'requested'})
        video = Snapshot('upload', {'assetVersion':2,'authorId':'other','isPublic':False})
        refs = {'analysis_requests':Mock(), 'videos':Mock()}
        refs['analysis_requests'].document.return_value.get.return_value = request
        refs['videos'].document.return_value.get.return_value = video
        adapter.db = Mock()
        adapter.db.collection.side_effect = refs.__getitem__
        adapter._ensure_job_for_video_doc = Mock(return_value='versioned-job')
        with self.assertRaises(ValueError): adapter.enqueue_analysis_request('upload_v2')
        adapter._ensure_job_for_video_doc.assert_not_called()
        video.data['authorId']='owner'
        self.assertEqual(adapter.enqueue_analysis_request('upload_v2'), 'versioned-job')
        self.assertTrue(adapter._ensure_job_for_video_doc.call_args.kwargs['require_request'])


if __name__ == '__main__':
    unittest.main()
