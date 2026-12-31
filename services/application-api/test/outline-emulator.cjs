// Called by emulator.cjs inside the demo-only privileged test context.
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const os = require('node:os');
const { createApp } = require('../src/server.cjs');
const { createOutlineService } = require('../src/outline.cjs');
module.exports = async function run({ db, rt, auth, base, FieldValue, passed, root }) {
  const at = Date.now();
  const service = { ...base, ...createOutlineService({ db, rtdb: rt, auth, FieldValue,
    // Compat QA adapter, NOT a production aggregation benchmark.
    aggregateCount: async q => (await q.get()).size, now: () => at,
  }) };
  await db.doc('users/viewer').set({ role: 'viewer', status: 'active' });
  await db.doc('products/p').update({ searchPrefixes: ['emulator'], category: 'fruit', region: 'Lam Dong' });
  const tokens = [];
  for (let i = 0; i < 20; i++) {
    const response = await fetch('http://127.0.0.1:9097/identitytoolkit.googleapis.com/v1/accounts:signUp?key=emulator-only', {
      method: 'POST', headers: { 'Content-Type': 'application/json' }, body: JSON.stringify({ email: `load${i}@emulator.invalid`, password: 'emulator-only-password', returnSecureToken: true }),
    });
    assert.equal(response.status, 200); const user = await response.json(); tokens.push(user.idToken);
    await db.doc(`users/${user.localId}`).set({ status: 'active', role: 'user' });
  }
  const tokenAuth = { async verifyIdToken(token) {
    const response = await fetch('http://127.0.0.1:9097/identitytoolkit.googleapis.com/v1/accounts:lookup?key=emulator-only', {
      method: 'POST', headers: { 'Content-Type': 'application/json' }, body: JSON.stringify({ idToken: token }),
    });
    const user = (await response.json()).users?.[0];
    if (!response.ok || !user || user.disabled) throw Error('Invalid emulator token');
    return { uid: user.localId, auth_time: at / 1000 };
  } };
  const screenshots = process.env.QA_SCREENSHOTS === '1';
  const app = createApp({ service, auth: tokenAuth, origins: screenshots ? ['http://127.0.0.1:8087'] : [], log: () => {} });
  const server = app.listen(screenshots ? 8086 : 0, '127.0.0.1'); await new Promise(r => server.once('listening', r));
  let web;
  const url = `http://127.0.0.1:${server.address().port}`;
  try {
    const headers = { Authorization: `Bearer ${tokens[0]}`, 'Content-Type': 'application/json' };
    assert.equal((await fetch(url + '/v1/admin/analytics', { headers })).status, 403);
    assert.equal((await fetch(url + '/v1/search?q=emulator')).status, 401);
    assert.equal((await fetch(url + '/ready')).status, 200);
    const body = JSON.stringify({ kind: 'session_start' });
    const responses = await Promise.all([1, 2].map(() => fetch(url + '/v1/analytics/events', { method: 'POST', headers, body }).then(r => r.json())));
    assert.equal(responses.filter(r => r.duplicate === false).length, 1);
    assert.equal(responses.filter(r => r.duplicate === true).length, 1);
    const stats = await service.analytics('viewer');
    assert.equal(stats.days.at(-1).visits, 1); assert.equal(stats.days[0].visits, null);
    assert.equal(stats.totals.users,(await db.collection('users').get()).size);
    assert.equal(stats.totals.videos,(await db.collection('videos').get()).size);
    assert.equal(stats.totals.reports,(await db.collection('reports').get()).size);
    assert.equal(stats.totals.pendingReports,(await db.collection('reports').where('status','==','pending').get()).size);
    await assert.rejects(() => service.saveCampaign('viewer', 'blocked', {}), e => e.status === 403);
    const campaign = { name: 'Emulator campaign', status: 'active', startsAt: at - 1000, endsAt: at + 60000, weight: 2, regions: ['Lam Dong'], hashtags: ['#dalat'] };
    await service.saveCampaign('admin', 'active', campaign);
    await service.saveCampaign('admin', 'expired', { ...campaign, startsAt: at - 60000, endsAt: at - 1000 });
    assert.deepEqual((await service.campaigns('buyer')).campaigns.map(c => c.id), ['active']);
    assert.equal((await service.adminCampaigns('viewer')).campaigns.length, 2);
    await assert.rejects(() => service.adminCampaigns('buyer'), e => e.status === 403);
    assert.equal((await fetch(url + '/v1/ai/video-analysis', { method: 'POST', headers, body: JSON.stringify({ mode: 'moderation_text', description: 'Emulator text' }) })).status, 403);
    passed('HTTP uses real Auth Emulator tokens; outsider/admin/viewer, campaign expiry and telemetry dedupe verified');
    const rows = [];
    // Five waves, each 20 distinct authenticated users. Dataset is emulator fixtures.
    for (let wave = 0; wave < 5; wave++) await Promise.all(tokens.map(async (token, session) => {
      const start = performance.now();
      const r = await fetch(url + '/v1/search?q=emulator', { headers: { Authorization: `Bearer ${token}` } });
      const body = await r.json();
      rows.push({ wave, session, ms: performance.now() - start, status: r.status, items: body.products?.length ?? 0 });
    }));
    const sorted = rows.map(r => r.ms).sort((a, b) => a - b);
    const result = { executedAt: new Date().toISOString(), environment: 'Local Firebase Emulators; compat privileged adapter; Auth REST token lookup; NOT production Admin SDK or Flutter timing', workload: '5 waves x 20 distinct authenticated sessions, HTTP product prefix search, 1 matching fixture', platform: `${os.platform()} ${os.release()}`, cpu: os.cpus()[0]?.model, logicalCpus: os.cpus().length, totalMemoryBytes: os.totalmem(), samples: rows.length, concurrency: 20, p50Ms: sorted[Math.ceil(sorted.length * .5) - 1], p95Ms: sorted[Math.ceil(sorted.length * .95) - 1], errors: rows.filter(r => r.status !== 200 || r.items !== 1).length, rows };
    fs.writeFileSync(path.join(root, 'docs/report-evidence/search-20-sessions.json'), JSON.stringify(result, null, 2));
    fs.writeFileSync(path.join(root, 'docs/report-evidence/search-20-sessions.csv'), 'wave,session,ms,status,items\n' + rows.map(r => `${r.wave},${r.session},${r.ms},${r.status},${r.items}`).join('\n'));
    assert.equal(result.errors, 0); passed('Measured 100 real HTTP search requests over 20 distinct Auth Emulator sessions');
    if (screenshots) {
      const express = require('express'); const site = express(); site.use(express.static(path.join(root, 'apps/admin-web/dist-qa')));
      web = site.listen(8087, '127.0.0.1'); await new Promise(r => web.once('listening', r));
      await require('./capture-admin.cjs')(root);
      passed('Chrome Admin sign-in with Auth Emulator account and server-authorized analytics screenshot');
    }
  } finally { if (web) await new Promise(r => web.close(r)); await new Promise(r => server.close(r)); }
};
