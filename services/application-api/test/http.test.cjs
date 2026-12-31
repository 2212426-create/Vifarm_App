const { test } = require('node:test');
const assert = require('node:assert/strict');
const { createApp } = require('../src/server.cjs');
const { ContractError } = require('../src/domain.cjs');

test('health advertises atomic drafts only for the versioned service contract',async()=>{
  for(const version of [undefined,2]) {
    const app=createApp({auth:{},log:()=>{},service:{saveStorePrivateDraft:async()=>{},atomicStoreDraftContract:version,quoteActionContract:version===2?1:undefined,methodShippingScopesContract:version}});
    const server=app.listen(0,'127.0.0.1');await new Promise(r=>server.once('listening',r));
    try {
      const response=await fetch(`http://127.0.0.1:${server.address().port}/health`);
      const capabilities=(await response.json()).capabilities;
      assert.equal(capabilities.atomicStoreDraft,version===2);
      assert.equal(capabilities.quoteActionPreimages,version===2);
      assert.equal(capabilities.methodShippingScopes,version===2);
    } finally {await new Promise(r=>server.close(r));}
  }
});

test('demo CLI with private bucket fails before listening unless Storage Emulator is explicit', () => {
  const { spawnSync } = require('node:child_process');
  const path = require('node:path');
  const env = { ...process.env, GCLOUD_PROJECT: 'demo-vifarm-recovery',
    FIREBASE_DATABASE_URL: 'http://127.0.0.1:9007/?ns=demo-vifarm-recovery-default-rtdb',
    FIRESTORE_EMULATOR_HOST: '127.0.0.1:8187', FIREBASE_AUTH_EMULATOR_HOST: '127.0.0.1:9097',
    FIREBASE_DATABASE_EMULATOR_HOST: '127.0.0.1:9007', VIFARM_STORE_DOCUMENT_BUCKET: 'demo-vifarm-recovery.appspot.com',
    VIFARM_LOCAL_RUNTIME: 'false', ALLOWED_ORIGINS: '' };
  delete env.FIREBASE_STORAGE_EMULATOR_HOST; delete env.STORAGE_EMULATOR_HOST;
  const result = spawnSync(process.execPath, [path.join(__dirname, '../src/server.cjs')], {env, encoding:'utf8', timeout:10000});
  assert.equal(result.status, 1);
  assert.match(result.stderr, /Demo private document storage requires the local Storage Emulator/);
});
test('HTTP boundary authenticates, validates JSON, limits users and enforces origins', async () => {
  let calls = 0;
  const app = createApp({ origins: ['https://qa.invalid'], log: () => {}, limits: { uid: 2 },
    auth: { verifyIdToken: async token => { if (token !== 'valid') throw Error(); return { uid: 'token-user' }; } },
    service: { account: async () => {}, ready: async () => {}, checkout: async (uid, body) => { calls++; assert.equal(uid, 'token-user'); return { uid, requestId: body.requestId }; } },
  });
  const server = app.listen(0, '127.0.0.1'); await new Promise(r => server.once('listening', r));
  const url = `http://127.0.0.1:${server.address().port}`;
  const post = (data, headers = {}) => fetch(url + '/v1/checkouts', { method: 'POST', headers: { 'Content-Type': 'application/json', ...headers }, body: JSON.stringify(data) });
  try {
    assert.equal((await fetch(url + '/ready')).status, 200);
    assert.equal((await post({})).status, 401);
    assert.equal((await post({}, { Authorization: 'Bearer bad' })).status, 401);
    assert.equal((await post([], { Authorization: 'Bearer valid' })).status, 422);
    assert.equal((await post({}, { Origin: 'https://outsider.invalid' })).status, 403);
    const headers = { Authorization: 'Bearer valid', Origin: 'https://qa.invalid' };
    const ok = await post({ uid: 'forged', requestId: 'one' }, headers);
    assert.equal(ok.status, 200); assert.equal((await ok.json()).uid, 'token-user');
    assert.equal(ok.headers.get('access-control-allow-origin'), 'https://qa.invalid');
    assert.ok(ok.headers.get('x-request-id'));
    assert.equal((await post({}, headers)).status, 200);
    assert.equal((await post({}, headers)).status, 429); assert.equal(calls, 2);
  } finally { await new Promise(r => server.close(r)); }
});
test('Readiness and account revocation fail closed', async () => {
  const app = createApp({ log: () => {}, auth: { verifyIdToken: async () => ({ uid: 'blocked' }) }, service: {
    ready: async () => { throw Error('offline'); }, account: async () => { throw new ContractError('forbidden', 'Account blocked', 403); },
  } });
  const server = app.listen(0, '127.0.0.1'); await new Promise(r => server.once('listening', r));
  try {
    const url = `http://127.0.0.1:${server.address().port}`;
    assert.equal((await fetch(url + '/ready')).status, 503);
    assert.equal((await fetch(url + '/v1/admin/session', { headers: { Authorization: 'Bearer valid' } })).status, 403);
  } finally { await new Promise(r => server.close(r)); }
});

test('checkout preview requires identity and uses preview handler without placing an order', async () => {
  let previews = 0, orders = 0;
  const app = createApp({ origins: ['http://127.0.0.1:8082'], log: () => {},
    auth: { verifyIdToken: async () => ({ uid: 'buyer' }) },
    service: { account: async () => {},
      previewCheckout: async (uid, body) => {
        previews++; assert.equal(uid, 'buyer'); assert.equal(body.requestId, 'preview');
        return { checkoutQuoteId: 'quote', expiresAtMs: 120000, grandTotal: 122500 };
      },
      checkout: async () => { orders++; },
    },
  });
  const server = app.listen(0, '127.0.0.1'); await new Promise(r => server.once('listening', r));
  const url = `http://127.0.0.1:${server.address().port}/v1/checkout/quote`;
  const post = headers => fetch(url, { method: 'POST', headers: { 'Content-Type': 'application/json', ...headers },
    body: JSON.stringify({ uid: 'forged', requestId: 'preview' }) });
  try {
    assert.equal((await post({})).status, 401);
    const response = await post({ Authorization: 'Bearer valid', Origin: 'http://127.0.0.1:8082' });
    assert.equal(response.status, 200);
    assert.equal((await response.json()).grandTotal, 122500);
    assert.equal(previews, 1); assert.equal(orders, 0);
  } finally { await new Promise(r => server.close(r)); }
});

test('quote rejection route authenticates the participant and forwards idempotent input', async () => {
  let received;
  const app = createApp({ origins: ['http://127.0.0.1:8082'], log: () => {},
    auth: { verifyIdToken: async () => ({ uid: 'buyer' }) },
    service: { account: async () => {}, rejectQuote: async (uid, quoteId, body) => {
      received = { uid, quoteId, body };
      return { status: 'rejected' };
    } },
  });
  const server = app.listen(0, '127.0.0.1'); await new Promise(r => server.once('listening', r));
  try {
    const response = await fetch(`http://127.0.0.1:${server.address().port}/v1/quotes/q_1/reject`, {
      method: 'POST',
      headers: { Authorization: 'Bearer valid', Origin: 'http://127.0.0.1:8082', 'Content-Type': 'application/json' },
      body: JSON.stringify({ requestId: 'reject_1', reason: 'Không phù hợp', expectedVersion: 2, expectedStatus: 'quoted' }),
    });
    assert.equal(response.status, 200);
    assert.deepEqual(received, { uid: 'buyer', quoteId: 'q_1', body: { requestId: 'reject_1', reason: 'Không phù hợp', expectedVersion: 2, expectedStatus: 'quoted' } });
  } finally { await new Promise(r => server.close(r)); }
});
