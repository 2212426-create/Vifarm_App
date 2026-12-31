'use strict';
// Reuses the application services; all seed writes are confined to demo emulators.
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { randomUUID } = require('node:crypto');
const projectId = 'demo-vifarm-recovery';
function validateQa(env) {
  assert.equal(env.GCLOUD_PROJECT, projectId, 'QA requires the exact demo project');
  for (const [key, value] of Object.entries({ FIRESTORE_EMULATOR_HOST: '127.0.0.1:8187',
    FIREBASE_AUTH_EMULATOR_HOST: '127.0.0.1:9097', FIREBASE_DATABASE_EMULATOR_HOST: '127.0.0.1:9007' })) {
    assert.equal(env[key], value, `QA requires ${key}=${value}`);
  }
  for (const key of ['GOOGLE_APPLICATION_CREDENTIALS', 'VF_FIREBASE_CREDENTIALS', 'VIFARM_STORE_DOCUMENT_BUCKET']) {
    assert.ok(!env[key], `QA refuses production/storage credential override ${key}`);
  }
  assert.ok(!env.VIFARM_OUTBOX_ENABLED || env.VIFARM_OUTBOX_ENABLED === 'false', 'QA Outbox must stay disabled');
  if (env.FIREBASE_STORAGE_EMULATOR_HOST) assert.equal(env.FIREBASE_STORAGE_EMULATOR_HOST, '127.0.0.1:9197');
}
async function seedQa({ db, auth, rtdb }) {
  for (const role of ['buyer', 'seller', 'outsider', 'admin', 'moderator', 'viewer']) {
    const uid = `qa_${role}`;
    try { await auth.getUser(uid); }
    catch (error) {
      if (error.code !== 'auth/user-not-found') throw error;
      await auth.createUser({ uid, email: `qa-${role}@emulator.invalid`, password: 'emulator-only-password', emailVerified: true });
    }
    const ref = db.doc(`users/${uid}`);
    if (!(await ref.get()).exists) {
      await ref.create({ userId: uid, username: uid, role: ['admin', 'moderator', 'viewer'].includes(role) ? role : 'user',
        status: 'active', lifecycleState: 'active', isPrivate: false, createdAt: Date.now(), qaFixture: true });
      await db.doc(`profiles/${uid}`).set({ userId: uid, username: uid, fullname: `QA ${role}`, usernameKey: uid,
        likes: 0, followers: 0, following: 0, isPrivate: false, qaFixture: true });
      await db.doc(`username_keys/${uid}`).set({ uid });
    }
  }
  const fixtures = {
    'stores/qa-store': { storeId: 'qa-store', ownerId: 'qa_seller', storeName: 'QA Farm', status: 'approved', operatingStatus: 'active',
      storeType: 'individual', address: 'QA fixture address', region: 'QA Province', contactName: 'QA Seller', phone: '0900000000',
      // Deliberately unconfigured: the Business E2E seller flow must create
      // shipping through the real UI before checkout.
      shippingConfiguration: null },
    'products/qa-product': { id: 'qa-product', sellerId: 'qa_seller', storeId: 'qa-store', name: 'QA crop', unit: 'kg',
      listedPrice: 10000, stock: 10, minOrderQuantity: 1, quantityStep: 1, isDecimalAllowed: false, variants: [], images: [],
      status: 'active', moderationStatus: 'approved', saleType: 'fixed_price' },
    'products/qa-quote-product': { id: 'qa-quote-product', sellerId: 'qa_seller', storeId: 'qa-store', name: 'QA negotiated crop', unit: 'kg',
      stock: 10, minOrderQuantity: 1, quantityStep: 1, isDecimalAllowed: false, variants: [], images: [],
      status: 'active', moderationStatus: 'approved', saleType: 'quote_required', referencePrice: 10000 },
    // Metadata-only fixture: never claim this exercises real video playback/research.
    'videos/qa-video': { videoId: 'qa-video', authorId: 'qa_seller', username: 'qa_seller', isPublic: true,
      status: 'active', moderationStatus: 'approved', totalLikes: 0, totalComments: 0, watchCount: 0,
      videoUri: '', description: 'QA metadata fixture — media unavailable', hashtags: [] },
  };
  for (const [key, value] of Object.entries(fixtures)) {
    const ref = db.doc(key);
    if (!(await ref.get()).exists) await ref.create({ ...value, qaFixture: true, timestamp: Date.now(), createdAt: Date.now(), updatedAt: Date.now() });
  }
  await rtdb.ref('security_controls').transaction(old => old ?? { chatMembershipReady: true, chatSecurityEpoch: 'qa-isolated-v1' });
}
async function startQa() {
  validateQa(process.env); // Must run before SDK initialization or any IO.
  const { initializeApp, deleteApp } = require('firebase-admin/app');
  const { getAuth } = require('firebase-admin/auth');
  const { getFirestore, FieldValue } = require('firebase-admin/firestore');
  const { getDatabase } = require('firebase-admin/database');
  const { createService } = require('../src/service.cjs');
  const { createOutlineService } = require('../src/outline.cjs');
  const { createApp } = require('../src/server.cjs');
  const { revision } = require('../src/runtime.cjs');
  const app = initializeApp({ projectId, databaseURL: `http://127.0.0.1:9007/?ns=${projectId}-default-rtdb` }, `qa-${randomUUID()}`);
  const db = getFirestore(app), auth = getAuth(app), rtdb = getDatabase(app);
  try {
    await seedQa({ db, auth, rtdb });
    const output = path.resolve(__dirname, '../../../.tooling/qa-environment');
    fs.mkdirSync(output, { recursive: true });
    const log = event => fs.appendFileSync(path.join(output, 'api.jsonl'), `${JSON.stringify(event)}\n`);
    const deps = { db, auth, rtdb, FieldValue, log };
    const storageEnabled = process.env.FIREBASE_STORAGE_EMULATOR_HOST === '127.0.0.1:9197';
    const bucket = storageEnabled ? require('firebase-admin/storage').getStorage(app).bucket('demo-vifarm-recovery.appspot.com') : null;
    const verifyQaStorage = async () => { validateQa(process.env); assert.equal(process.env.FIREBASE_STORAGE_EMULATOR_HOST, '127.0.0.1:9197'); return true; };
    const service = { ...createService(deps), ...createOutlineService({ ...deps, analyze: async () => {
      throw new (require('../src/domain.cjs').ContractError)('qa-external-unavailable', 'External AI is not configured for isolated QA', 503);
    } }),
      ...require('../src/store-registration.cjs').createStoreRegistrationService({ db, bucket, ...(storageEnabled ? { verifyBucketPrivacy: verifyQaStorage } : {}) }),
      ready: async () => { await Promise.all([db.doc('users/qa_buyer').get(), rtdb.ref('security_controls').get()]); } };
    const identity = { qaOnly: true, projectId, sourceRevision: revision(), runtimeId: randomUUID(), outboxEnabled: false };
    // Preserve the QA endpoint across restarts so built clients remain valid.
    // An occupied port fails; it is never adopted or stopped implicitly.
    let port = 0;
    const stateFile = path.join(output, 'runtime.json');
    if (fs.existsSync(stateFile)) {
      const previous = JSON.parse(fs.readFileSync(stateFile));
      const u = new URL(previous.apiBase);
      assert.equal(previous.qaOnly, true); assert.equal(previous.projectId, projectId);
      assert.equal(u.hostname, '127.0.0.1'); assert.equal(u.protocol, 'http:');
      port = Number(u.port);
      assert.ok(Number.isInteger(port) && port >= 1024 && port <= 65535 && ![8081,8082,3000,8187,9097,9007,9197,4417,4517,9150].includes(port));
    }
    const api = require('express')();
    if (storageEnabled) api.use('/qa/media', require('./qa-media.cjs').qaMedia({ bucket, auth, account: service.account, validate: () => validateQa(process.env) }));
    api.use(createApp({ auth, service, identity, origins: ['http://127.0.0.1:8082', 'http://localhost:8082', 'http://127.0.0.1:3000', 'http://localhost:3000', 'http://127.0.0.1:3001', 'http://localhost:3001'], log }));
    const server = api.listen(port, '127.0.0.1');
    await new Promise((resolve, reject) => { server.once('listening', resolve); server.once('error', reject); });
    const apiBase = `http://127.0.0.1:${server.address().port}`;
    fs.writeFileSync(path.join(output, 'runtime.json'), JSON.stringify({ ...identity, processId: process.pid, apiBase, startedAt: new Date().toISOString() }, null, 2));
    console.log(`QA READY ${apiBase} project=${projectId} outbox=false; fixtures are demo-only, not research media`);
    const stop = () => server.close(() => { deleteApp(app).finally(() => process.exit(0)); });
    process.once('SIGINT', stop); process.once('SIGTERM', stop);
    return { server, app, apiBase };
  } catch (error) { await deleteApp(app); throw error; }
}
module.exports = { validateQa, seedQa, startQa };
if (require.main === module) startQa().catch(e => { console.error(e.code ?? e.message); process.exitCode = 1; });
