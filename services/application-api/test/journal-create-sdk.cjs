'use strict';
// Cross-client regression for the Flutter createJournal reconciliation query.
// Requires the existing exact demo-only Auth/Firestore/API environment.
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const firebase = require('firebase/compat/app').default;
require('firebase/compat/auth');
require('firebase/compat/firestore');

async function main() {
  const root = path.resolve(__dirname, '../../..');
  const state = JSON.parse(fs.readFileSync(path.join(root, '.tooling/qa-environment/runtime.json')));
  const api = new URL(state.apiBase);
  assert.equal(api.hostname, '127.0.0.1');
  assert.notEqual(api.port, '8081');
  const health = await (await fetch(api.origin + '/health')).json();
  assert.equal(health.projectId, 'demo-vifarm-recovery');
  assert.equal(health.qaOnly, true);
  assert.equal(health.outboxEnabled, false);
  const app = firebase.initializeApp({ projectId: health.projectId, apiKey: 'demo-emulator-key' }, 'journal-query-' + Date.now());
  try {
    app.auth().useEmulator('http://127.0.0.1:9097', { disableWarnings: true });
    app.firestore().useEmulator('127.0.0.1', 8187);
    await app.auth().signInWithEmailAndPassword('qa-seller@emulator.invalid', 'emulator-only-password');
    const db = app.firestore(), id = 'query_regression_' + Date.now();
    const own = db.collection('journals').where('ownerId', '==', 'qa_seller');
    await assert.rejects(
      () => own.where(firebase.firestore.FieldPath.documentId(), '==', id).get({ source: 'server' }),
      error => error.code === 'permission-denied',
      'The old exact-key query must reproduce the missing-resource denial',
    );
    const lookup = () => own.where('id', '==', id).get({ source: 'server' });
    assert.equal((await lookup()).size, 0);
    const data = { id, ownerId: 'qa_seller', ownerName: 'QA Seller', name: 'Journal create query regression',
      farmLocation: 'Isolated plot', crop: 'Vegetables', region: 'QA Province',
      startDate: new Date().setHours(0, 0, 0, 0), description: '', status: 'in_progress',
      privacy: 'private', createdAt: Date.now(), mutationRevision: 0 };
    await db.doc('journals/' + id).set(data);
    const retry = await lookup();
    assert.equal(retry.size, 1);
    assert.deepEqual(retry.docs[0].data(), data);
    await app.auth().signInWithEmailAndPassword('qa-buyer@emulator.invalid', 'emulator-only-password');
    await assert.rejects(() => db.doc('journals/' + id).get({ source: 'server' }), error => error.code === 'permission-denied');
    await assert.rejects(() => db.collection('journals').where('ownerId', '==', 'qa_seller').where('id', '==', id).get({ source: 'server' }), error => error.code === 'permission-denied');
    console.log('JOURNAL_CREATE_QUERY_SDK_PASS: old missing-key denial; stored-id first read; create; retry; private outsider denial');
  } finally { await app.delete(); }
}
main().catch(error => { console.error(error); process.exitCode = 1; });
