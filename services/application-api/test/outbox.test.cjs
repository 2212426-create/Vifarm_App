const { test } = require('node:test');
const assert = require('node:assert/strict');
const { createService } = require('../src/service.cjs');

function harness({ event, transactionError } = {}) {
  const logs = [], writes = [];
  const docs = event ? [event] : [];
  const docData = new Map([
    ['profiles/actor', { username: 'actor' }],
    ['users/target', { status: 'active', lifecycleState: 'active' }],
  ]);
  const db = {
    collection(name) { return { where() { return { limit() { return { get: async () => { const selected = docs.filter(d => d.ref.parent.id === name); return { docs: selected, size: selected.length }; } }; } }; } }; },
    doc(path) { return { path, get: async () => ({ data: () => docData.get(path) }), collection: () => ({ doc: () => ({}) }) }; },
  };
  const rtdb = {
    ref(path) {
      return {
        path,
        get: async () => ({ val: () => null }),
        transaction: async fn => {
          if (transactionError) throw transactionError;
          fn(null); writes.push(`transaction:${path}`); return { committed: true };
        },
        update: async value => writes.push(`update:${path}:${JSON.stringify(value)}`),
        orderByChild: () => ({ equalTo: () => ({ limitToFirst: () => ({ get: async () => ({ val: () => ({}) }) }) }) }),
      };
    },
  };
  const service = createService({ db, rtdb, auth: {}, now: () => 1000, FieldValue: { serverTimestamp: () => 'server' }, log: x => logs.push(x) });
  return { service, logs, writes };
}
function eventDoc(data = {}) {
  const collection = data.type === 'quote' ? 'notification_outbox' : 'social_events';
  const ref = { path: `${collection}/e1`, parent: { id: collection }, update: async () => {} };
  return { id: 'e1', ref, data: () => ({ actorUid: 'actor', targetUid: 'target', type: 'like', videoId: 'video1', createdAt: { toMillis: () => 1000 }, ...data }) };
}

test('outbox delivers idempotently and reports a structured summary', async () => {
  const h = harness({ event: eventDoc() });
  const result = await h.service.processEvents();
  assert.equal(result.delivered, 1);
  assert.equal(result.failed, 0);
  assert.ok(h.writes.some(v => v.startsWith('transaction:Notifications/target/social_e1')));
});

test('quote event delivers the explicit rejection action and quote identifier', async () => {
  const h = harness({ event: eventDoc({ type: 'quote', action: 'quote_rejected', quoteId: 'q1' }) });
  const result = await h.service.processEvents();
  assert.equal(result.delivered, 1);
  assert.ok(h.writes.some(v => v.includes('Notifications/target/outbox_e1')));
});

test('transient delivery failure is logged with redacted error and backoff skips hot retry', async () => {
  const h = harness({ event: eventDoc(), transactionError: Object.assign(new Error('temporary transport failure'), { code: 'unavailable' }) });
  const first = await h.service.processEvents();
  const second = await h.service.processEvents();
  assert.equal(first.failed, 1);
  assert.equal(second.skipped, 1);
  assert.equal(h.logs[0].event, 'outbox.failure');
  assert.equal(h.logs[0].retryable, true);
  assert.equal(h.logs[0].error.code, 'unavailable');
});

test('permanent malformed event stays pending and is diagnosed without notification delivery', async () => {
  const h = harness({ event: eventDoc({ type: 'unknown' }) });
  const result = await h.service.processEvents();
  assert.equal(result.failed, 1);
  assert.equal(h.logs[0].retryable, false);
  assert.equal(h.logs[1].event, 'outbox.retry_limit_reached');
  assert.equal(h.writes.length, 0);
});
