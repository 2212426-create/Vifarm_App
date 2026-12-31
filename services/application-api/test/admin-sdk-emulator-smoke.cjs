'use strict';
const assert = require('node:assert/strict');
const { initializeApp } = require('firebase-admin/app');
const { getAuth } = require('firebase-admin/auth');
const { getFirestore, FieldValue } = require('firebase-admin/firestore');
const { getDatabase } = require('firebase-admin/database');

const projectId = process.env.GCLOUD_PROJECT;
assert.equal(projectId, 'demo-vifarm-recovery');
assert.ok(process.env.FIRESTORE_EMULATOR_HOST);
assert.ok(process.env.FIREBASE_AUTH_EMULATOR_HOST);
assert.ok(process.env.FIREBASE_DATABASE_EMULATOR_HOST);
const app = initializeApp({ projectId, databaseURL: 'http://127.0.0.1:9007/?ns=demo-vifarm-recovery-default-rtdb' });
const auth = getAuth(app), db = getFirestore(app), rtdb = getDatabase(app);

(async () => {
  const uid = `admin-sdk-smoke-${Date.now()}`;
  await auth.createUser({ uid, email: `${uid}@emulator.invalid`, password: 'emulator-only-password' });
  await db.doc(`admin_sdk_smoke/${uid}`).set({ uid, marker: 'emulator-only', count: FieldValue.increment(1) });
  const doc = await db.doc(`admin_sdk_smoke/${uid}`).get();
  assert.equal(doc.data().marker, 'emulator-only');
  assert.equal(doc.data().count, 1);
  await rtdb.ref(`admin_sdk_smoke/${uid}`).set({ marker: 'emulator-only' });
  assert.equal((await rtdb.ref(`admin_sdk_smoke/${uid}`).get()).val().marker, 'emulator-only');
  console.log(JSON.stringify({ result: 'PASS', adapter: 'firebase-admin', projectId, uid, firestore: true, rtdb: true, auth: true, dataScope: 'demo emulator only' }));
})().catch(error => { console.error(error); process.exitCode = 1; });
