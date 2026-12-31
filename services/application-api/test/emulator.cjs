// Only demo project, real Firestore/RTDB Rules and Auth Emulator. No production IO.
const fs = require('node:fs');
const path = require('node:path');
const assert = require('node:assert/strict');
const { initializeTestEnvironment, assertFails, assertSucceeds } = require('@firebase/rules-unit-testing');
const firebase = require('firebase/compat/app').default;
require('firebase/compat/firestore');
require('firebase/compat/database');
const { createService } = require('../src/service.cjs');
const root = path.resolve(__dirname, '../../..');
const evidence = [];
const passed = name => { evidence.push({ name, result: 'PASS' }); console.log('PASS', name); };
async function main() {
  const projectId = 'demo-vifarm-recovery';
  assert.equal(process.env.GCLOUD_PROJECT, projectId);
  assert.equal(process.env.FIRESTORE_EMULATOR_HOST, '127.0.0.1:8187');
  assert.equal(process.env.FIREBASE_DATABASE_EMULATOR_HOST, '127.0.0.1:9007');
  assert.equal(process.env.FIREBASE_AUTH_EMULATOR_HOST, '127.0.0.1:9097');
  // Keep RTDB clients on the namespace where initializeTestEnvironment loads Rules.
  // An explicit project-default-rtdb URL selects a different, unprotected namespace.
  const env = await initializeTestEnvironment({ projectId,
    firestore: { host: '127.0.0.1', port: 8187, rules: fs.readFileSync(path.join(root, 'firebase/firestore.rules'), 'utf8') },
    database: { host: '127.0.0.1', port: 9007, rules: fs.readFileSync(path.join(root, 'firebase/database.rules.json'), 'utf8') },
  });
  let completed = false;
  try {
    // Test identities exist only in this Auth Emulator. These are not real users.
    const accounts = {};
    for (const uid of ['buyer', 'seller', 'outsider', 'mod', 'admin', 'banned']) {
      const response = await fetch('http://127.0.0.1:9097/identitytoolkit.googleapis.com/v1/projects/demo-vifarm-recovery/accounts', {
        method: 'POST', headers: { Authorization: 'Bearer owner', 'Content-Type': 'application/json' },
        body: JSON.stringify({ localId: uid, email: `${uid}@emulator.invalid`, password: 'emulator-only-password', emailVerified: true }),
      });
      assert.equal(response.ok, true, await response.text()); accounts[uid] = true;
    }
    // Real Auth Emulator account lookup, rather than accepting arbitrary UIDs.
    const auth = { async getUser(uid) {
      const response = await fetch('http://127.0.0.1:9097/identitytoolkit.googleapis.com/v1/projects/demo-vifarm-recovery/accounts:lookup', {
        method: 'POST', headers: { Authorization: 'Bearer owner', 'Content-Type': 'application/json' }, body: JSON.stringify({ localId: [uid] }),
      });
      const u = (await response.json()).users?.[0];
      if (!u) throw Error('Missing Auth Emulator user');
      return { disabled: u.disabled === true, tokensValidAfterTime: new Date(Number(u.validSince ?? 0) * 1000).toISOString() };
    } };
    await env.withSecurityRulesDisabled(async ctx => {
      const db = ctx.firestore(), rt = ctx.database();
      for (const uid of Object.keys(accounts)) {
        await db.doc(`users/${uid}`).set({ userId: uid, role: uid === 'mod' ? 'moderator' : uid === 'admin' ? 'admin' : 'user', status: uid === 'banned' ? 'banned' : 'active', isPrivate: false });
        await db.doc(`profiles/${uid}`).set({ userId: uid, username: uid, likes: 0, followers: 0, following: 0, isPrivate: false });
      }
      await db.doc('videos/v').set({ authorId: 'seller', isPublic: true, moderationStatus: 'approved', status: 'active', totalLikes: 0, totalComments: 0, watchCount: 0 });
      await db.doc('videos/private').set({ authorId: 'seller', isPublic: false, moderationStatus: 'approved', status: 'active' });
      await db.doc('stores/store').set({ ownerId: 'seller', status: 'approved', operatingStatus: 'active', storeName: 'Emulator store', shippingConfiguration: { methods: [{ id: 'farm_pickup', name: 'Pickup', fee: 0 }], pickupAddress: 'Emulator pickup', provinces: [], conditions: '', preparationTime: '', revision: 1 } });
      await db.doc('products/p').set({ id: 'p', storeId: 'store', sellerId: 'seller', status: 'active', moderationStatus: 'approved', saleType: 'fixed_price', name: 'Emulator product', unit: 'kg', listedPrice: 10000, stock: 3, minOrderQuantity: 1, quantityStep: 1, isDecimalAllowed: false, variants: [] });
      await db.doc('carts/buyer').set({ userId: 'buyer', items: [{ productId: 'p', quantity: 2, variantId: null }] });
      await rt.ref('security_controls').set({ chatMembershipReady: true, chatSecurityEpoch: 1 });
      const service = createService({ db, rtdb: rt, auth, FieldValue: firebase.firestore.FieldValue });
      const result = await service.session('buyer', { auth_time: Math.floor(Date.now() / 1000) }, 'seller');
      assert.equal(result.roomId, 'buyer_seller');
      await assert.rejects(() => service.session('banned', { auth_time: 9999999999 }, 'seller'));
      passed('Trusted membership uses active Firestore and Auth Emulator accounts; banned denied');
      const input = { requestId: 'checkout1', items: [{ productId: 'p', quantity: 2, variantId: null }], shippingMethods: { seller: 'farm_pickup' }, contactPhone: '0900700000', deliveryAddress: '', unitPrice: 1, shippingFee: -999 };
      const checkoutQuote = await service.previewCheckout('buyer', input);
      assert.equal(checkoutQuote.grandTotal, 20000);
      assert.equal((await db.collection('orders').get()).size, 0);
      assert.equal((await db.doc('products/p').get()).data().stock, 3);
      const quotedInput = { ...input, checkoutQuoteId: checkoutQuote.checkoutQuoteId };
      const [first, retry] = await Promise.all([service.checkout('buyer', quotedInput), service.checkout('buyer', quotedInput)]);
      assert.deepEqual(first.orderIds, retry.orderIds);
      const orderId = first.orderIds[0];
      assert.equal((await db.doc(`orders/${orderId}`).get()).data().grandTotal, 20000);
      assert.equal((await db.doc('products/p').get()).data().stock, 1);
      await assert.rejects(() => service.checkout('buyer', { ...input, items: [{ productId: 'p', quantity: 1 }] }));
      await assert.rejects(() => service.checkout('buyer', { ...input, requestId: 'oversell' }));
      assert.equal((await db.collection('orders').get()).size, 1);
      await db.doc('carts/buyer').set({ items: [{ productId: 'p', quantity: 4, variantId: null }] });
      await assert.rejects(() => service.checkout('buyer', { ...input, requestId: 'stock-race', items: [{ productId: 'p', quantity: 4, variantId: null }] }), e => e.code === 'out-of-stock');
      assert.equal((await db.doc('products/p').get()).data().stock, 1);
      assert.equal((await db.doc('carts/buyer').get()).data().items[0].quantity, 4);
      passed('Concurrent checkout retry creates one order, server price, one reservation; payload reuse rejected');
      await assert.rejects(() => service.orderStatus('outsider', orderId, { requestId: 'forged', status: 'completed' }));
      await service.orderStatus('seller', orderId, { requestId: 'confirm', status: 'confirmed' });
      await service.orderStatus('buyer', orderId, { requestId: 'cancel', status: 'cancelled' });
      await service.orderStatus('buyer', orderId, { requestId: 'cancel', status: 'cancelled' });
      assert.equal((await db.doc('products/p').get()).data().stock, 3);
      passed('Participant transitions and cancellation restore inventory exactly once');
      const completed = await service.checkout('buyer', { ...input, requestId: 'complete-order' });
      for (const status of ['confirmed', 'preparing', 'ready_for_pickup', 'delivered']) {
        await service.orderStatus('seller', completed.orderIds[0], { requestId: `complete_${status}`, status });
      }
      await assert.rejects(() => service.orderStatus('seller', completed.orderIds[0], { requestId: 'seller-complete', status: 'completed' }));
      await service.orderStatus('buyer', completed.orderIds[0], { requestId: 'buyer-complete', status: 'completed' });
      await assert.rejects(() => service.orderStatus('buyer', completed.orderIds[0], { requestId: 'after-completion', status: 'cancelled' }));
      assert.equal((await db.doc('products/p').get()).data().stock, 1);
      passed('Pickup confirmation, preparation, ready, delivery, buyer completion; terminal cancel denied');
      const previewInput = { ...input, requestId: 'quote-validation', items: [{ productId: 'p', quantity: 1, variantId: null }] };
      const preview = await service.previewCheckout('buyer', previewInput);
      await db.doc('products/p').update({ listedPrice: 11000 });
      await assert.rejects(() => service.checkout('buyer', { ...previewInput, checkoutQuoteId: preview.checkoutQuoteId }), e => e.code === 'checkout-quote-changed');
      await db.doc('products/p').update({ listedPrice: 10000 });
      await db.doc(`carts/buyer/checkout_quotes/${preview.checkoutQuoteId}`).update({ expiresAtMs: Date.now() - 1 });
      await assert.rejects(() => service.checkout('buyer', { ...previewInput, checkoutQuoteId: preview.checkoutQuoteId }), e => e.code === 'checkout-quote-expired');
      assert.equal((await db.doc('products/p').get()).data().stock, 1);
      passed('Server checkout quote reserves no stock; changed price and expired quote reject without order writes');
      await db.doc('products/qp').set({ ...(await db.doc('products/p').get()).data(), id: 'qp', saleType: 'quote_required', stock: 2 });
      const offer = { version: 2, itemPrice: 7000, shippingFee: 13000, grandTotal: 20000, validUntil: Date.now() + 60000, notes: '', createdAt: Date.now() };
      await db.doc('quote_requests/q').set({ id: 'q', buyerId: 'buyer', sellerId: 'seller', productId: 'qp', quantity: 1, unit: 'kg', status: 'quoted', versions: [offer], currentVersion: 2 });
      await assert.rejects(() => service.checkout('buyer', { version: 1, contactPhone: '0900000000', deliveryAddress: 'Emulator delivery' }, 'q'));
      const acceptance = { version: 2, contactPhone: '0900000000', deliveryAddress: 'Emulator delivery' };
      const qorder = await service.checkout('buyer', acceptance, 'q');
      assert.deepEqual((await service.checkout('buyer', acceptance, 'q')).orderIds, qorder.orderIds);
      assert.equal((await db.doc(`orders/${qorder.orderIds[0]}`).get()).data().grandTotal, 20000);
      assert.equal((await db.doc('products/qp').get()).data().stock, 1);
      passed('Quote version validation, canonical quoted price/shipping, atomic acceptance and idempotent retry');
      await rt.ref('ChatMembers/buyer_outsider').set({ first: 'buyer', second: 'outsider' });
      await assert.rejects(() => service.session('buyer', { auth_time: Math.floor(Date.now() / 1000) }, 'outsider'), e => e.code === 'legacy-membership');
      passed('Unverified legacy membership cannot authorize historical chat');
      // Event processor runs against real emulator databases and preserves read state.
      await db.doc('social_events/test_delivery').set({ actorUid: 'buyer', targetUid: 'seller', type: 'follow', status: 'pending', createdAt: firebase.firestore.Timestamp.now() });
      await Promise.all([service.processEvents(), service.processEvents()]);
      const notifications = (await rt.ref('Notifications/seller').get()).val();
      assert.equal(Object.keys(notifications).filter(k => k === 'social_test_delivery').length, 1);
      assert.ok(Object.values(notifications).some(n => n.action === 'order'));
      assert.equal(notifications.social_test_delivery.action, '0');
      await rt.ref('Notifications/seller/social_test_delivery/isRead').set(true);
      await db.doc('social_events/test_delivery').update({ status: 'pending' });
      await service.processEvents();
      assert.equal((await rt.ref('Notifications/seller/social_test_delivery/isRead').get()).val(), true);
      passed('Concurrent outbox workers deliver one notification and preserve read ACK on crash replay');
      await require('./outline-emulator.cjs')({ db, rt, auth, base: service, FieldValue: firebase.firestore.FieldValue, passed, root });
    });
    const buyer = env.authenticatedContext('buyer', { auth_time: Math.floor(Date.now() / 1000) });
    const seller = env.authenticatedContext('seller', { auth_time: Math.floor(Date.now() / 1000) });
    const outsider = env.authenticatedContext('outsider', { auth_time: Math.floor(Date.now() / 1000) });
    const banned = env.authenticatedContext('banned');
    await assertFails(env.unauthenticatedContext().firestore().doc('videos/private').get());
    await assertFails(buyer.firestore().doc('users/buyer').update({ role: 'admin' }));
    await assertFails(buyer.firestore().doc('orders/forged').set({ buyerId: 'buyer', grandTotal: 1 }));
    await assertFails(buyer.firestore().doc('products/p').update({ stock: 999, sellerId: 'buyer' }));
    await assertFails(banned.firestore().doc('carts/banned').set({ items: [] }));
    await assertSucceeds(buyer.firestore().doc('carts/buyer').update({ updatedAt: 1 }));
    await assertSucceeds(env.authenticatedContext('admin').firestore().collection('users').get());
    await assertSucceeds(env.authenticatedContext('mod').firestore().collection('users').get());
    await assertFails(buyer.firestore().collection('users').get());
    passed('Guest privacy, roles, staff queries, banned cart, forged order and product takeover protections');
    await assertSucceeds(seller.firestore().doc('stores/store').update({ shippingConfiguration: { methods: [{ id: 'farm_pickup', name: 'Pickup', fee: 0 }], pickupAddress: 'Emulator pickup', provinces: [], conditions: '', preparationTime: '', revision: 2 } }));
    await assertFails(buyer.firestore().doc('stores/store').update({ shippingConfiguration: {} }));
    await assertFails(seller.firestore().doc('stores/store').update({ shippingConfiguration: { methods: [{ id: 'farm_pickup', name: 'Pickup', fee: -1 }], pickupAddress: 'Emulator pickup', provinces: [], conditions: '', preparationTime: '', revision: 2 } }));
    passed('Owner shipping configuration accepted; outsider and negative fees denied');
    const sellerStore = seller.firestore().doc('stores/store');
    const adminStore = env.authenticatedContext('admin').firestore().doc('stores/store');
    await assertSucceeds(sellerStore.update({ operatingStatus: 'closed' }));
    await assertSucceeds(sellerStore.update({ operatingStatus: 'active' }));
    await assertFails(sellerStore.update({ operatingStatus: 'suspended' }));
    await assertSucceeds(adminStore.update({ operatingStatus: 'suspended' }));
    await assertFails(sellerStore.update({ operatingStatus: 'active' }));
    await assertSucceeds(adminStore.update({ operatingStatus: 'active' }));
    passed('Seller closes/reopens own store; administrative suspension remains staff-only');
    const followBatch = buyer.firestore().batch();
    followBatch.set(buyer.firestore().doc('profiles/buyer/following/seller'), { userID: 'seller', notificationEventId: 'follow1' });
    followBatch.set(buyer.firestore().doc('profiles/seller/followers/buyer'), { userID: 'buyer', notificationEventId: 'follow1' });
    followBatch.set(buyer.firestore().doc('social_events/follow1'), { actorUid: 'buyer', targetUid: 'seller', type: 'follow', status: 'pending', createdAt: firebase.firestore.FieldValue.serverTimestamp() });
    await assertSucceeds(followBatch.commit());
    passed('Follow mirrors and authenticated follow outbox committed atomically');
    const upload = { videoId: 'upload1', authorId: 'buyer', videoUri: 'https://example.invalid/emulator.mp4', sourceVideoUri: 'https://example.invalid/emulator.mp4', mediaAccessMode: 'legacy_public', assetVersion: 1, analysisGeneration: 1, status: 'active', moderationStatus: 'pending_review', isPublic: false, totalLikes: 0, totalComments: 0, watchCount: 0, timestamp: Date.now(), hashtags: [], mediaState: 'pending_analysis', analysisStatus: 'queued' };
    await assertFails(buyer.firestore().doc('videos/upload1').set(upload));
    const uploadBatch = buyer.firestore().batch();
    uploadBatch.set(buyer.firestore().doc('videos/upload1'), upload);
    uploadBatch.set(buyer.firestore().doc('analysis_requests/upload1_v1'), { requestId: 'upload1_v1', videoId: 'upload1', authorId: 'buyer', assetVersion: 1, status: 'requested', createdAtMs: Date.now() });
    await assertSucceeds(uploadBatch.commit());
    await assertFails(buyer.firestore().doc('videos/upload1').update({ isPublic: true, moderationStatus: 'approved' }));
    passed('Pending upload and analysis intent must commit together; creator cannot approve or publish');
    await assertFails(buyer.firestore().doc('videos/upload1').update({ taggedProductIds: ['p'] }));
    await env.withSecurityRulesDisabled(async ctx => {
      await ctx.firestore().doc('products/owned').set({ id: 'owned', storeId: 'buyerStore', sellerId: 'buyer', status: 'active', moderationStatus: 'approved', createdAt: 1 });
      await ctx.firestore().doc('stores/buyerStore').set({ ownerId: 'buyer', status: 'approved', operatingStatus: 'active' });
    });
    await assertSucceeds(buyer.firestore().doc('videos/upload1').update({ taggedProductIds: ['owned'] }));
    await assertFails(buyer.firestore().doc('videos/upload1').update({ taggedProductIds: ['owned', 'owned'] }));
    const provenance = { version: 1, originDescription: 'Emulator origin', qualityDescription: 'Emulator quality', verificationStatus: 'self_declared' };
    await assertSucceeds(buyer.firestore().doc('products/owned').update({ provenance }));
    await assertFails(buyer.firestore().doc('products/owned').update({ provenance: { ...provenance, verificationStatus: 'verified' } }));
    await assertFails(buyer.firestore().doc('analytics_daily/forged').set({ sessions: 999 }));
    await assertFails(buyer.firestore().doc('campaigns/forged').set({ weight: 100 }));
    passed('Tagged product ownership, uniqueness, self-declared provenance and server-only analytics/campaign writes');
    // Exact Flutter like write contract: all four documents and outbox together.
    const db = buyer.firestore();
    const like = db.batch();
    like.set(db.doc('likes/v'), { buyer: true });
    like.update(db.doc('videos/v'), { totalLikes: 1 });
    like.update(db.doc('profiles/seller'), { likes: 1, lastLikeVideoId: 'v' });
    like.set(db.doc('profiles/buyer/liked_videos/v'), { authorId: 'seller', timestamp: Date.now(), notificationEventId: 'like1' });
    like.set(db.doc('social_events/like1'), { actorUid: 'buyer', targetUid: 'seller', type: 'like', status: 'pending', createdAt: firebase.firestore.FieldValue.serverTimestamp(), videoId: 'v' });
    await assertSucceeds(like.commit());
    await assertFails(db.doc('videos/v').update({ totalLikes: 99 }));
    passed('Four coupled like writes plus authenticated outbox accepted; counter forgery denied');
    async function comment(cid, parentId = '', deleted = false) {
      const b = db.batch(), delta = deleted ? -1 : 1;
      if (deleted) b.update(db.doc(`comments/${cid}`), { isDeleted: true, content: '', deletedAt: firebase.firestore.FieldValue.serverTimestamp() });
      else b.set(db.doc(`comments/${cid}`), { commentId: cid, videoId: 'v', authorId: 'buyer', content: 'Emulator comment', parentId, parentUsername: '', totalLikes: 0, totalReplies: 0, replyIds: [], isDeleted: false });
      b.update(db.doc('videos/v'), { totalComments: firebase.firestore.FieldValue.increment(delta), lastCommentId: cid });
      if (parentId) b.update(db.doc(`comments/${parentId}`), { totalReplies: firebase.firestore.FieldValue.increment(delta), lastReplyId: cid, replyIds: deleted ? firebase.firestore.FieldValue.arrayRemove(cid) : firebase.firestore.FieldValue.arrayUnion(cid) });
      return b.commit();
    }
    await assertSucceeds(comment('c'));
    await assertSucceeds(comment('reply', 'c'));
    await assertSucceeds(comment('reply', 'c', true));
    await assertFails(db.doc('comments/c').delete());
    assert.equal((await db.doc('videos/v').get()).data().totalComments, 1);
    passed('Comment, reply, soft-delete proof and counters; hard delete denied');
    await env.withSecurityRulesDisabled(async ctx => {
      const service = createService({ db: ctx.firestore(), rtdb: ctx.database(), auth, FieldValue: firebase.firestore.FieldValue });
      await service.session('buyer', { auth_time: Math.floor(Date.now() / 1000) }, 'seller');
    });
    await assertFails(buyer.database().ref('ChatMembers/buyer_seller').set({ first: 'buyer', second: 'seller' }));
    await assertFails(outsider.database().ref('Chats/buyer_seller').orderByChild('timestamp').limitToLast(40).get());
    const message = { senderId: 'buyer', receiverId: 'seller', message: 'Emulator message', type: 'text', timestamp: firebase.database.ServerValue.TIMESTAMP };
    const updates = { 'Chats/buyer_seller/m1': message };
    updates['chat_delivery_events/m1'] = { messageId: 'm1', roomId: 'buyer_seller', actorUid: 'buyer', status: 'pending', createdAt: firebase.database.ServerValue.TIMESTAMP };
    for (const [uid, peer] of [['buyer', 'seller'], ['seller', 'buyer']]) updates[`ChatList/${uid}/${peer}`] = { id: peer, roomId: 'buyer_seller', messageId: 'm1', lastMessage: message.message, lastMessageType: 'text', timestamp: firebase.database.ServerValue.TIMESTAMP, isRead: uid === 'buyer' };
    await assertSucceeds(buyer.database().ref().update(updates));
    await assertFails(buyer.database().ref('chat_delivery_events/forged').set({ eventId: 'forged', messageId: 'm1', roomId: 'buyer_seller', actorUid: 'outsider', status: 'pending', createdAt: firebase.database.ServerValue.TIMESTAMP }));
    await env.withSecurityRulesDisabled(async ctx => {
      const rt = ctx.database();
      const service = createService({ db: ctx.firestore(), rtdb: rt, auth, FieldValue: firebase.firestore.FieldValue });
      await Promise.all([service.processEvents(), service.processEvents()]);
      assert.equal((await rt.ref('Notifications/seller/chat_m1/action').get()).val(), '3');
      await rt.ref('Notifications/seller/chat_m1/isRead').set(true);
      await rt.ref('chat_delivery_events/m1/status').set('pending');
      await service.processEvents();
      assert.equal((await rt.ref('Notifications/seller/chat_m1/isRead').get()).val(), true);
    });
    passed('Chat notification outbox committed with message; forgery denied; concurrent delivery and replay preserve ACK');
    await assertSucceeds(seller.database().ref('Chats/buyer_seller').orderByChild('timestamp').limitToLast(40).get());
    await assertSucceeds(seller.database().ref('Chats/buyer_seller/m1/seenBy/seller').set(firebase.database.ServerValue.TIMESTAMP));
    await assertSucceeds(seller.database().ref('ChatList/seller/buyer/isRead').set(true));
    await assertFails(outsider.database().ref('Notifications/seller').get());
    await assertFails(buyer.database().ref('Notifications/seller/forged').set({ action: '0' }));
    passed('Direct message and atomic previews, receiver ACK, outsider denial, immutable trusted membership');
    await env.withSecurityRulesDisabled(async ctx => {
      const service=createService({db:ctx.firestore(),rtdb:ctx.database(),auth,FieldValue:firebase.firestore.FieldValue});
      const input={peerId:'seller',messageId:'m1',payload:{message:message.message,type:'text',metadata:message.metadata??null}};
      const before=(await ctx.database().ref('ChatList/seller/buyer').get()).val();
      assert.deepEqual(await service.chatReceipt('buyer',{auth_time:Math.floor(Date.now()/1000)},input),{committed:true,matches:true});
      await assert.rejects(()=>service.chatReceipt('outsider',{auth_time:Math.floor(Date.now()/1000)},input));
      assert.deepEqual((await ctx.database().ref('ChatList/seller/buyer').get()).val(),before);
    });
    passed('Trusted delivery receipt confirms canonical persisted message without resetting read preview; outsider denied');
    await env.withSecurityRulesDisabled(async ctx => { await ctx.database().ref('account_access/buyer/allowed').set(false); });
    await assertFails(buyer.database().ref('Chats/buyer_seller').orderByChild('timestamp').limitToLast(40).get());
    await assertFails(seller.database().ref('Chats/buyer_seller').orderByChild('timestamp').limitToLast(40).get());
    passed('Revoked participant lease blocks both participants from reading the room');
    const group = db.doc('chats/g');
    await assertSucceeds(group.set({ createdBy: 'buyer', isGroup: true, memberIds: ['buyer', 'seller'], groupName: 'Emulator group', closed: false }));
    await assertSucceeds(group.collection('messages').doc('g1').set({ senderId: 'buyer', message: 'Emulator group message', type: 'text', timestamp: Date.now() }));
    await assertFails(outsider.firestore().doc('chats/g/messages/g1').get());
    await assertSucceeds(group.update({ memberIds: ['buyer'] }));
    await assertFails(seller.firestore().doc('chats/g/messages/g1').get());
    passed('Group delivery, outsider denial and membership removal revoke reads');
    // Isolated pagination fixture: same query/cursor contract as Flutter ProductPager.
    const paginationCategory = 'pagination-fixture';
    await env.withSecurityRulesDisabled(async ctx => {
      const batch = ctx.firestore().batch();
      for (let i=0;i<235;i++) {
        const id = `page${String(i).padStart(3,'0')}`;
        batch.set(ctx.firestore().doc(`products/${id}`), { id, sellerId:'seller',
          category:paginationCategory, name:`Pagination ${i}`, status:'active',
          moderationStatus:'approved', listedPrice:100, stock:10, createdAt:1 });
      }
      await batch.commit();
    });
    const publicQuery = buyer.firestore().collection('products')
      .where('status','==','active').where('moderationStatus','==','approved')
      .where('category','==',paginationCategory).orderBy(firebase.firestore.FieldPath.documentId());
    const ids=[]; let cursor=null;
    for (;;) {
      const page=await (cursor ? publicQuery.startAfter(cursor) : publicQuery).limit(30).get({source:'server'});
      ids.push(...page.docs.map(d=>d.id));
      if(page.size<30)break;
      cursor=page.docs.at(-1).id;
    }
    assert.equal(ids.length,235); assert.equal(new Set(ids).size,235);
    assert.equal(ids.at(-1),'page234');
    passed('Marketplace cursor query reads all 235 equal-sort fixture products without duplicates or hard 200 cap');
    const sellerQuery=seller.firestore().collection('products').where('sellerId','==','seller')
      .where('category','==',paginationCategory).orderBy(firebase.firestore.FieldPath.documentId());
    assert.equal((await require('firebase/firestore').getCountFromServer(sellerQuery._delegate)).data().count,235);
    const sellerIds=[]; let sellerCursor=null;
    for (;;) {
      const page=await (sellerCursor ? sellerQuery.startAfter(sellerCursor) : sellerQuery).limit(30).get({source:'server'});
      sellerIds.push(...page.docs.map(d=>d.id));
      if(page.size<30)break;
      sellerCursor=page.docs.at(-1).id;
    }
    assert.deepEqual(sellerIds,ids);

    await env.withSecurityRulesDisabled(async ctx=>{
      const batch=ctx.firestore().batch();
      batch.delete(ctx.firestore().doc('products/page029'));
      batch.update(ctx.firestore().doc('products/page010'),{status:'hidden'});
      batch.update(ctx.firestore().doc('products/page011'),{moderationStatus:'rejected'});
      batch.update(ctx.firestore().doc('products/page012'),{stock:3,name:'Updated fixture'});
      batch.set(ctx.firestore().doc('products/page015a'),{sellerId:'seller',category:paginationCategory,
        status:'active',moderationStatus:'approved',name:'Inserted fixture',stock:1});
      await batch.commit();
    });
    const firstRange=await publicQuery.endAt('page029').get({source:'server'});
    assert(!firstRange.docs.some(d=>['page010','page011','page029'].includes(d.id)));
    assert(firstRange.docs.some(d=>d.id==='page015a'));
    assert.equal(firstRange.docs.find(d=>d.id==='page012').data().stock,3);
    const afterDeleted=await publicQuery.startAfter('page029').limit(30).get({source:'server'});
    assert.equal(afterDeleted.docs[0].id,'page030');
    const allSeller=await sellerQuery.get({source:'server'});
    assert.equal(allSeller.size,235);
    assert(allSeller.docs.some(d=>d.id==='page010'&&d.data().status==='hidden'));
    assert(allSeller.docs.some(d=>d.id==='page011'&&d.data().moderationStatus==='rejected'));
    const aggregate=require('firebase/firestore').getCountFromServer;
    const sellerBase=seller.firestore().collection('products').where('sellerId','==','seller').where('category','==',paginationCategory);
    assert.equal((await aggregate(sellerBase.where('stock','<=',5)._delegate)).data().count,2);
    assert.equal((await aggregate(sellerBase.where('status','==','active')._delegate)).data().count,234);
    passed('Seller/public queries reflect hide, reject, delete, insertion and stock change; deleted cursor preserves next page');
    completed = true;
  } finally {
    await env.cleanup();
    fs.writeFileSync(path.join(root, 'docs/report-evidence/emulator-results.json'), JSON.stringify({ executedAt: new Date().toISOString(), outcome: completed ? 'PASS' : 'FAIL', mode: 'demo emulators; service uses Firebase compat SDK adapter, production Admin SDK adapter not validated', tests: evidence }, null, 2));
  }
}
main().catch(e => { console.error(e); process.exitCode = 1; });
