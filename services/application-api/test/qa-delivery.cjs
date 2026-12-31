'use strict';
// Explicit bounded QA invocation; never enables the API/launcher outbox daemon.
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { validateQa } = require('./qa-environment.cjs');
async function run() {
  validateQa(process.env); // Before SDK initialization and writes.
  const output = path.resolve(__dirname, '../../../.tooling/qa-environment');
  const state = JSON.parse(fs.readFileSync(path.join(output, 'runtime.json')));
  const endpoint = new URL(state.apiBase);
  assert.equal(endpoint.protocol, 'http:'); assert.equal(endpoint.hostname, '127.0.0.1');
  assert.notEqual(endpoint.port, '8081');
  const health = await (await fetch(`${endpoint.origin}/health`, { signal: AbortSignal.timeout(4000) })).json();
  assert.equal(health.qaOnly, true); assert.equal(health.projectId, 'demo-vifarm-recovery');
  assert.equal(health.runtimeId, state.runtimeId); assert.equal(health.outboxEnabled, false);
  assert.equal(health.sourceRevision, require('../src/runtime.cjs').revision());
  const { initializeApp, deleteApp } = require('firebase-admin/app');
  const { getFirestore, FieldValue } = require('firebase-admin/firestore');
  const { getDatabase } = require('firebase-admin/database');
  const { getAuth } = require('firebase-admin/auth');
  const app = initializeApp({ projectId: health.projectId, databaseURL: 'http://127.0.0.1:9007/?ns=demo-vifarm-recovery-default-rtdb' }, `qa-delivery-${Date.now()}`);
  const results = [], logs = [];
  try {
    const db = getFirestore(app), rtdb = getDatabase(app), auth = getAuth(app);
    const makeService = () => require('../src/service.cjs').createService({ db, rtdb, auth, FieldValue, log: e => logs.push(e) });
    const ref = db.collection('notification_outbox').doc(`qa_delivery_${Date.now()}`);
    await ref.create({ type: 'quote', action: 'quote_rejected', quoteId: 'qa_delivery_quote', actorUid: 'qa_seller', targetUid: 'qa_buyer',
      createdAt: FieldValue.serverTimestamp(), status: 'pending', qaFixture: true });
    const notice = rtdb.ref(`Notifications/qa_buyer/${ref.id}`);
    // Simulate interruption after RTDB commit and before Firestore ACK using the
    // same canonical event key. A restarted worker must retain the read state.
    await notice.set({ fromUid: 'qa_seller', fromUsername: 'qa_seller', action: 'quote_rejected', quoteId: 'qa_delivery_quote', timestamp: Date.now(), isRead: true });
    const original = (await notice.get()).val();
    const first = await makeService().processEvents();
    assert.equal((await ref.get()).data().status, 'delivered');
    assert.deepEqual((await notice.get()).val(), original);
    results.push({ name: 'Restart after notification commit before event ACK preserves read state and existing payload', result: 'PASS' });
    const second = await makeService().processEvents();
    assert.deepEqual((await notice.get()).val(), original);
    results.push({ name: 'Second pass does not duplicate the delivered event', result: 'PASS' });
    const delivered = [];
    for (const uid of ['qa_buyer', 'qa_seller']) {
      const data = (await rtdb.ref(`Notifications/${uid}`).get()).val() ?? {};
      const notices = Object.values(data);
      delivered.push({ uid, count: notices.length, actions: [...new Set(notices.map(n => n.action))].sort() });
    }
    // Business events from Acceptance must have a real target notification.
    const pending = await db.collection('notification_outbox').where('status', '==', 'delivered').get();
    const orderEvent = pending.docs.find(d => d.data().type === 'order' && d.data().actorUid?.startsWith('qa_'));
    assert.ok(orderEvent, 'Run Acceptance first to create actual order events');
    const order = orderEvent.data();
    const orderNotice = (await rtdb.ref(`Notifications/${order.targetUid}/${orderEvent.id}`).get()).val();
    assert.equal(orderNotice.orderId, order.orderId); assert.equal(orderNotice.action, 'order');
    results.push({ name: 'Actual checkout/status event delivered to the intended participant with orderId', result: 'PASS' });
    const chatEvents = (await rtdb.ref('chat_delivery_events').get()).val() ?? {};
    const chat = Object.entries(chatEvents).find(([, e]) => e.actorUid === 'qa_buyer' && e.status === 'delivered');
    assert.ok(chat, 'Run Acceptance first to create chat events');
    assert.equal((await rtdb.ref(`Notifications/qa_seller/chat_${chat[0]}/action`).get()).val(), '3');
    results.push({ name: 'Actual two-account SDK chat event delivered with stable notification key', result: 'PASS' });
    fs.writeFileSync(path.join(output, 'delivery.json'), JSON.stringify({ executedAt: new Date().toISOString(), projectId: health.projectId,
      sourceRevision: health.sourceRevision, layer: 'bounded one-shot Emulator worker; not production or browser UI',
      outboxDaemonEnabled: false, results, first, second, delivered, errorCodes: logs.filter(e => e.error).map(e => e.error.code) }, null, 2));
    for (const r of results) console.log('PASS', r.name);
  } finally { await deleteApp(app); }
}
run().then(() => process.exit(0)).catch(e => { console.error(e.message); process.exit(1); });
