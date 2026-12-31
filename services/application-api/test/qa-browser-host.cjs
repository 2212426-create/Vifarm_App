'use strict';
// Real Admin SDK adapters, strictly demo emulators; no production credentials.
const assert = require('node:assert/strict');
const path = require('node:path');
const fs = require('node:fs');
const { initializeTestEnvironment } = require('@firebase/rules-unit-testing');
const { initializeApp, deleteApp } = require('firebase-admin/app');
const { getAuth } = require('firebase-admin/auth');
const { getFirestore, FieldValue } = require('firebase-admin/firestore');
const { getDatabase } = require('firebase-admin/database');
const { createService } = require('../src/service.cjs');
const { createOutlineService } = require('../src/outline.cjs');
const { createApp } = require('../src/server.cjs');
const root = path.resolve(__dirname, '../../..');

async function main() {
  const projectId = 'demo-vifarm-recovery';
  assert.equal(process.env.GCLOUD_PROJECT, projectId);
  assert.equal(process.env.FIRESTORE_EMULATOR_HOST, '127.0.0.1:8187');
  assert.equal(process.env.FIREBASE_DATABASE_EMULATOR_HOST, '127.0.0.1:9007');
  assert.equal(process.env.FIREBASE_AUTH_EMULATOR_HOST, '127.0.0.1:9097');
  const rules = await initializeTestEnvironment({ projectId,
    firestore: { host: '127.0.0.1', port: 8187, rules: fs.readFileSync(path.join(root, 'firebase/firestore.rules'), 'utf8') },
    database: { host: '127.0.0.1', port: 9007, rules: fs.readFileSync(path.join(root, 'firebase/database.rules.json'), 'utf8') } });
  // Reset only this disposable, explicitly guarded demo Emulator namespace.
  // Previous integration fixtures contain intentionally unavailable media.
  await rules.clearFirestore(); await rules.clearDatabase();
  const app = initializeApp({ projectId, databaseURL: `http://127.0.0.1:9007/?ns=${projectId}-default-rtdb` }, 'browser-qa');
  const db = getFirestore(app), rtdb = getDatabase(app), auth = getAuth(app);
  const output = path.join(root, '.tooling/qa-business'); fs.mkdirSync(output, { recursive: true });
  for (const role of ['buyer', 'seller', 'outsider', 'admin']) {
    const uid = `qa_${role}`;
    try { await auth.createUser({ uid, email: `qa-${role}@emulator.invalid`, password: 'emulator-only-password', emailVerified: true }); }
    catch (e) { if (e.code !== 'auth/uid-already-exists') throw e; }
    await db.doc(`users/${uid}`).set({ userId: uid, username: uid, role: role === 'admin' ? 'admin' : 'user', status: 'active', lifecycleState: 'active', isPrivate: false, createdAt: Date.now() });
    await db.doc(`profiles/${uid}`).set({ userId: uid, username: uid, fullname: `QA ${role}`, usernameKey: uid, likes: 0, followers: 0, following: 0, isPrivate: false });
    await db.doc(`username_keys/${uid}`).set({ uid });
  }
  await db.doc('stores/qa-store').set({ storeId: 'qa-store', ownerId: 'qa_seller', storeName: 'QA Farm', contactName: 'QA Seller', phone: '0900000000', address: 'QA Farm Address', region: 'QA Province', status: 'approved', operatingStatus: 'active', storeType: 'individual', fulfillmentMethods: ['pickup', 'agreed_delivery'], createdAt: Date.now(), updatedAt: Date.now() });
  await db.doc('videos/qa-video').set({ videoId: 'qa-video', authorId: 'qa_seller', username: 'qa_seller', isPublic: true, status: 'active', moderationStatus: 'approved', totalLikes: 0, totalComments: 0, watchCount: 0, timestamp: Date.now(), videoUri: '', description: 'QA video', hashtags: [] });
  await rtdb.ref('security_controls').set({ chatMembershipReady: true, chatSecurityEpoch: 'qa-browser-1' });
  const logs = [];
  const dependencies = { db, rtdb, auth, FieldValue, log: e => logs.push(e) };
  const service = { ...createService(dependencies), ...createOutlineService(dependencies) };
  const server = createApp({ auth, service, origins: ['http://127.0.0.1:8082', 'http://127.0.0.1:3000'], identity: { projectId, outboxEnabled: true, qaOnly: true }, log: e => logs.push(e) }).listen(0, '127.0.0.1');
  await new Promise(resolve => server.once('listening', resolve));
  let busy = false;
  const worker = setInterval(async () => { if (busy) return; busy = true; try { await service.processEvents(); } catch (e) { logs.push({ event: 'qa.outbox_error', code: e.code ?? e.name }); } finally { busy = false; } }, 500);
  try {
    const run = require(path.join(root, 'scripts/qa/qa_browser_acceptance.cjs'));
    await run({ apiBase: `http://127.0.0.1:${server.address().port}`, output,
      approveProduct: async id => { const ref = db.doc(`products/${id}`); const p = (await ref.get()).data(); assert.equal(p.sellerId, 'qa_seller'); assert.equal(p.moderationStatus, 'pending'); await ref.update({ moderationStatus: 'approved' }); },
      snapshot: async id => {
        const notifications = Object.values((await rtdb.ref('Notifications/qa_seller').get()).val() ?? {});
        return { stock: (await db.doc(`products/${id}`).get()).data().stock,
        orders: (await db.collection('orders').where('buyerId', '==', 'qa_buyer').get()).size,
        receipts: (await db.collection('carts/qa_buyer/checkouts').get()).size,
        likes: (await db.doc('videos/qa-video').get()).data().totalLikes,
        comments: (await db.doc('videos/qa-video').get()).data().totalComments,
        following: (await db.collection('profiles/qa_buyer/following').get()).size,
        followers: (await db.collection('profiles/qa_seller/followers').get()).size,
        saved: (await db.collection('users/qa_buyer/saved_techniques').get()).size,
        notificationActions: [...new Set(notifications.map(n => n.action))].sort(),
        notificationCount: notifications.length,
        notificationUnread: notifications.filter(n => !n.isRead).length,
        pendingSocial: (await db.collection('social_events').where('status','==','pending').get()).size,
        pendingOrders: (await db.collection('notification_outbox').where('status','==','pending').get()).size,
        pendingChat: Object.values((await rtdb.ref('chat_delivery_events').get()).val() ?? {}).filter(e => e.status === 'pending').length,
      }; } });
  } finally {
    clearInterval(worker);
    await new Promise(resolve => server.close(resolve));
    fs.writeFileSync(path.join(output, 'api-log.json'), JSON.stringify(logs, null, 2));
    await deleteApp(app); await rules.cleanup();
  }
}
main().then(() => process.exit(0)).catch(e => { console.error(e.stack); process.exit(1); });
