const { test } = require('node:test');
const assert = require('node:assert/strict');
const { validateQa } = require('./qa-environment.cjs');
const valid = { GCLOUD_PROJECT: 'demo-vifarm-recovery', FIRESTORE_EMULATOR_HOST: '127.0.0.1:8187',
  FIREBASE_AUTH_EMULATOR_HOST: '127.0.0.1:9097', FIREBASE_DATABASE_EMULATOR_HOST: '127.0.0.1:9007' };
test('QA guards accept only exact demo loopback endpoints', () => {
  assert.doesNotThrow(() => validateQa(valid));
  for (const key of Object.keys(valid)) {
    assert.throws(() => validateQa({ ...valid, [key]: undefined }));
    assert.throws(() => validateQa({ ...valid, [key]: key === 'GCLOUD_PROJECT' ? 'mytiktokclone-f9789' : 'remote:8187' }));
  }
});
test('QA refuses credential overrides, private buckets and enabled Outbox', () => {
  for (const key of ['GOOGLE_APPLICATION_CREDENTIALS', 'VF_FIREBASE_CREDENTIALS', 'VIFARM_STORE_DOCUMENT_BUCKET', 'VIFARM_OUTBOX_ENABLED']) {
    assert.throws(() => validateQa({ ...valid, [key]: 'true' }));
  }
});
test('QA Storage host cannot point to a live or remote service', () => {
  assert.doesNotThrow(() => validateQa({ ...valid, FIREBASE_STORAGE_EMULATOR_HOST: '127.0.0.1:9197' }));
  assert.throws(() => validateQa({ ...valid, FIREBASE_STORAGE_EMULATOR_HOST: 'storage.googleapis.com' }));
});
