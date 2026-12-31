'use strict';
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { validateQa } = require('./qa-environment.cjs');
const { revision } = require('../src/runtime.cjs');
async function run() {
  validateQa(process.env);
  const output = path.resolve(__dirname, '../../../.tooling/qa-environment');
  const state = JSON.parse(fs.readFileSync(path.join(output, 'runtime.json')));
  const url = new URL(state.apiBase);
  assert.equal(url.hostname, '127.0.0.1'); assert.equal(url.protocol, 'http:'); assert.notEqual(url.port, '8081');
  const health = await (await fetch(`${url.origin}/health`)).json();
  assert.equal(health.qaOnly, true); assert.equal(health.projectId, 'demo-vifarm-recovery');
  assert.equal(health.sourceRevision, revision()); assert.equal(health.runtimeId, state.runtimeId); assert.equal(health.outboxEnabled, false);
  const result = [], tokens = {};
  const check = (name, details = {}) => { result.push({ name, result: 'PASS', ...details }); console.log('PASS', name); };
  const call = (role, endpoint, body) => fetch(`${url.origin}${endpoint}`, { method: body === undefined ? 'GET' : 'POST',
    headers: { Authorization: `Bearer ${tokens[role]}`, 'Content-Type': 'application/json' }, ...(body === undefined ? {} : { body: JSON.stringify(body) }) });
  try {
    assert.equal((await fetch(`${url.origin}/ready`)).status, 200); check('QA identity, current source revision, readiness; Outbox OFF');
    for (const role of ['buyer', 'seller', 'outsider', 'admin', 'moderator', 'viewer']) {
      const r = await fetch('http://127.0.0.1:9097/identitytoolkit.googleapis.com/v1/accounts:signInWithPassword?key=demo-emulator-key', {
        method: 'POST', headers: { 'Content-Type': 'application/json' }, body: JSON.stringify({ email: `qa-${role}@emulator.invalid`, password: 'emulator-only-password', returnSecureToken: true }) });
      assert.equal(r.status, 200); tokens[role] = (await r.json()).idToken;
      const session = await call(role, '/v1/admin/session');
      assert.equal(session.status, ['admin', 'moderator', 'viewer'].includes(role) ? 200 : 403);
    }
    check('Six Auth Emulator accounts; admin/moderator/viewer allowed, buyer/seller/outsider denied staff API');
    const campaign = { name: 'QA only', status: 'paused', startsAt: Date.now(), endsAt: Date.now() + 60000, weight: 1, regions: ['QA Province'], hashtags: [] };
    for (const role of ['buyer', 'seller', 'outsider', 'moderator', 'viewer']) {
      assert.equal((await call(role, '/v1/admin/campaigns/qa-permission', campaign)).status, 403);
    }
    assert.equal((await call('admin', '/v1/admin/campaigns/qa-permission', campaign)).status, 200);
    check('Campaign mutation admin-only; moderator/viewer and normal users denied');
    assert.equal((await call('buyer', '/v1/ai/video-analysis', { mode: 'hashtags' })).status, 503);
    check('External AI fails closed in QA; no external provider called');
    for (const origin of ['http://localhost:8082', 'http://127.0.0.1:3000']) {
      const r = await fetch(`${url.origin}/v1/chat/session`, { method: 'OPTIONS', headers: { Origin: origin, 'Access-Control-Request-Method': 'POST', 'Access-Control-Request-Headers': 'authorization,content-type' } });
      assert.equal(r.status, 204); assert.equal(r.headers.get('access-control-allow-origin'), origin);
    }
    assert.equal((await fetch(`${url.origin}/v1/chat/session`, { method: 'OPTIONS', headers: { Origin: 'http://localhost:52680' } })).status, 403);
    check('QA exact CORS permits canonical origins and denies obsolete random port');
    for (const role of ['buyer', 'seller']) {
      const r = await call(role, '/v1/chat/session', { peerId: role === 'buyer' ? 'qa_seller' : 'qa_buyer' });
      assert.equal(r.status, 200); assert.equal((await r.json()).roomId, 'qa_buyer_qa_seller');
    }
    check('Two authenticated QA sessions renew verified direct-chat membership');
    const firebase = require('firebase/compat/app').default;
    require('firebase/compat/auth'); require('firebase/compat/firestore'); require('firebase/compat/database');
    const clients = {};
    try {
      for (const role of ['buyer', 'seller', 'outsider']) {
        const client = firebase.initializeApp({ projectId: health.projectId, apiKey: 'demo-emulator-key',
          databaseURL: 'http://127.0.0.1:9007/?ns=demo-vifarm-recovery-default-rtdb' }, `qa-client-${role}-${Date.now()}`);
        clients[role] = client;
        client.auth().useEmulator('http://127.0.0.1:9097', { disableWarnings: true });
        client.firestore().useEmulator('127.0.0.1', 8187);
        client.database().useEmulator('127.0.0.1', 9007);
        await client.auth().signInWithEmailAndPassword(`qa-${role}@emulator.invalid`, 'emulator-only-password');
      }
      const room = 'qa_buyer_qa_seller', messageId = `qa_${Date.now()}`;
      const timestamp = firebase.database.ServerValue.TIMESTAMP;
      const updates = {
        [`Chats/${room}/${messageId}`]: { senderId: 'qa_buyer', receiverId: 'qa_seller', message: 'QA fixture message', type: 'text', timestamp },
        [`chat_delivery_events/${messageId}`]: { roomId: room, messageId, actorUid: 'qa_buyer', status: 'pending', createdAt: timestamp },
      };
      for (const [uid, peer] of [['qa_buyer', 'qa_seller'], ['qa_seller', 'qa_buyer']]) {
        updates[`ChatList/${uid}/${peer}`] = { id: peer, roomId: room, messageId, lastMessage: 'QA fixture message', lastMessageType: 'text', timestamp, isRead: uid === 'qa_buyer' };
      }
      await clients.buyer.database().ref().update(updates);
      const read = () => clients.seller.database().ref(`Chats/${room}`).orderByChild('timestamp').limitToLast(40).get();
      assert.equal((await read()).child(messageId).exists(), true);
      await clients.seller.database().ref(`Chats/${room}/${messageId}/seenBy/qa_seller`).set(timestamp);
      await clients.seller.database().ref('ChatList/qa_seller/qa_buyer/isRead').set(true);
      await assert.rejects(() => clients.outsider.database().ref(`Chats/${room}`).orderByChild('timestamp').limitToLast(40).get());
      check('Real two-account SDK direct chat, atomic previews, recipient ACK; outsider read denied by RTDB Rules');
      const groupId = `qa_group_${Date.now()}`, group = clients.buyer.firestore().doc(`chats/${groupId}`);
      await group.set({ createdBy: 'qa_buyer', isGroup: true, memberIds: ['qa_buyer', 'qa_seller'], groupName: 'QA fixture group', closed: false });
      await group.collection('messages').doc('m1').set({ senderId: 'qa_buyer', type: 'text', message: 'QA group fixture', timestamp: Date.now() });
      await clients.seller.firestore().doc(`chats/${groupId}/messages/m1`).get({ source: 'server' });
      await assert.rejects(() => clients.outsider.firestore().doc(`chats/${groupId}/messages/m1`).get({ source: 'server' }));
      await assert.rejects(() => clients.seller.firestore().doc(`chats/${groupId}`).update({ memberIds: ['qa_seller'] }));
      await group.update({ memberIds: ['qa_buyer'] });
      await assert.rejects(() => clients.seller.firestore().doc(`chats/${groupId}/messages/m1`).get({ source: 'server' }));
      check('Real SDK group chat, creator/member rights, outsider and removed-member denied by Firestore Rules');
    } finally { await Promise.all(Object.values(clients).map(app => app.delete())); }
    const { initializeApp, deleteApp } = require('firebase-admin/app');
    const { getFirestore } = require('firebase-admin/firestore');
    const app = initializeApp({ projectId: health.projectId }, `acceptance-${Date.now()}`);
    try {
      const db = getFirestore(app);
      const product = db.doc('products/qa-product');
      const stock = (await product.get()).data().stock;
      await db.doc('carts/qa_buyer').set({ items: [{ productId: 'qa-product', variantId: null, quantity: 1 }], qaFixture: true });
      const input = { requestId: `qa_checkout_${Date.now()}`, contactPhone: '0900000000', deliveryAddress: '',
        items: [{ productId: 'qa-product', variantId: null, quantity: 1 }], shippingMethods: { qa_seller: 'farm_pickup' } };
      const preview = await call('buyer', '/v1/checkout/quote', input); assert.equal(preview.status, 200);
      const terms = await preview.json(); assert.equal(terms.grandTotal, 10000); assert.equal(terms.shippingFee, 0);
      assert.equal((await product.get()).data().stock, stock);
      const body = { ...input, checkoutQuoteId: terms.checkoutQuoteId };
      const placed = await call('buyer', '/v1/checkout', body); assert.equal(placed.status, 200);
      const placedBody = await placed.json(), orderId = placedBody.orderIds[0];
      const replay = await call('buyer', '/v1/checkout', body); assert.equal(replay.status, 200);
      assert.deepEqual(await replay.json(), placedBody);
      assert.equal((await product.get()).data().stock, stock - 1);
      assert.equal((await call('outsider', `/v1/orders/${orderId}/status`, { requestId: 'forged', status: 'cancelled' })).status, 403);
      assert.equal((await call('buyer', `/v1/orders/${orderId}/status`, { requestId: 'wrong', status: 'shipping' })).status, 409);
      assert.equal((await call('seller', `/v1/orders/${orderId}/status`, { requestId: 'confirm', status: 'confirmed' })).status, 200);
      const cancel = { requestId: 'cancel', status: 'cancelled' };
      assert.equal((await call('buyer', `/v1/orders/${orderId}/status`, cancel)).status, 200);
      assert.equal((await call('buyer', `/v1/orders/${orderId}/status`, cancel)).status, 200);
      assert.equal((await product.get()).data().stock, stock);
      assert.equal((await db.doc(`carts/qa_buyer/checkouts/${input.requestId}`).get()).exists, true);
      assert.equal((await db.doc(`notification_outbox/order_${orderId}_created`).get()).data().status, 'pending');
      check('Checkout preview/order/receipt/replay, role denial, seller confirmation, cancel replay restores stock once; event pending, no delivery',
        { orderId, requestId: input.requestId, stockBefore: stock, stockReserved: stock - 1, stockAfter: stock });
    } finally { await deleteApp(app); }
  } finally {
    fs.writeFileSync(path.join(output, 'acceptance.json'), JSON.stringify({ executedAt: new Date().toISOString(), projectId: health.projectId,
      sourceRevision: health.sourceRevision, layer: 'real Auth Emulator + application HTTP API; not browser E2E', outboxEnabled: false,
      results: result, complete: result.length === 9, excluded: ['video playback/media', 'Cloudinary upload', 'private storage', 'research dataset', 'browser UI', 'notification delivery'] }, null, 2));
  }
}
run().then(() => process.exit(0)).catch(e => { console.error(e.message); process.exit(1); });
