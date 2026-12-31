"""Firebase transaction tests only: no model, feature extraction or gallery.
Uses unique documents in a dedicated demo namespace, without resetting databases.
"""
import os
from pathlib import Path
import sys
import tempfile
import unittest
import uuid
sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from qa_test_safety import require_adapter_test_environment
from google.auth.credentials import AnonymousCredentials
from google.cloud import firestore
from firebase_adapter import FirebaseCopyrightAdapter, now_ms

class AdapterLeaseContracts(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        project, _ = require_adapter_test_environment(os.environ)
        cls.db = firestore.Client(project=project, credentials=AnonymousCredentials())
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory(prefix='vf-adapter-contract-')
        self.addCleanup(self.tmp.cleanup)
        self.adapter = FirebaseCopyrightAdapter(project_id='demo-vifarm-research-contract', db_client=self.db, runtime_dir=self.tmp.name)
        self.key = 'contract-' + uuid.uuid4().hex
        self.job = {'jobId':self.key, 'videoId':self.key, 'claimToken':'test-lease', 'leaseEpoch':1, 'assetVersion':1, 'analysisGeneration':1}
        self.jref = self.db.collection('analysis_jobs').document(self.key)
        self.vref = self.db.collection('videos').document(self.key)
        self.rref = self.db.collection('analysis_requests').document(self.key + '_v1')
        for ref in [self.jref, self.vref, self.rref]: self.addCleanup(ref.delete)
        self.jref.set({**self.job, 'status':'processing', 'leaseExpiresAt':now_ms()+30000, 'attempt':1, 'maxAttempts':2})
        self.vref.set({'assetVersion':1,'analysisGeneration':1,'activeJobId':self.key,'mediaState':'pending_analysis','isPublic':False})
    def commit_retryable_failure(self):
        return self.adapter.commit_failure(job=self.job, error_obj={'code':'NETWORK_ERROR','retryable':True})
    def test_expired_lease_cannot_renew_or_fail(self):
        self.jref.update({'leaseExpiresAt':now_ms()-1})
        before=self.vref.get().to_dict()
        self.assertEqual(self.commit_retryable_failure()['code'], 'LEASE_LOST')
        self.assertEqual(self.adapter.heartbeat(job_id=self.key,claim_token='test-lease',lease_epoch=1)['code'],'LEASE_LOST')
        self.assertEqual(self.vref.get().to_dict(),before)
    def test_replacement_rejects_old_failure(self):
        self.vref.update({'assetVersion':2,'activeJobId':'replacement'})
        before=self.vref.get().to_dict()
        self.assertEqual(self.commit_retryable_failure()['code'],'ASSET_VERSION_STALE')
        self.assertEqual(self.vref.get().to_dict(),before)
    def test_deleted_video_is_not_recreated(self):
        self.vref.delete()
        self.assertEqual(self.commit_retryable_failure()['code'],'ASSET_NOT_FOUND')
        self.assertFalse(self.vref.get().exists)
    def test_retry_is_recorded_once(self):
        self.assertEqual(self.commit_retryable_failure()['status'],'failed')
        before=self.jref.get().to_dict()
        self.assertEqual(self.commit_retryable_failure()['code'],'LEASE_LOST')
        self.assertEqual(self.jref.get().to_dict(),before)
if __name__=='__main__': unittest.main()
