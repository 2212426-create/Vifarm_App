'use strict';
// One incident, fixed project/documents. No database writes, membership grants,
// Rules changes, message bodies in output, worker or migration execution.
const fs = require('node:fs');
const path = require('node:path');
const { createRequire } = require('node:module');
const root = path.resolve(__dirname, '../..');
const load = createRequire(path.join(root, 'services/application-api/package.json'));
const { initializeApp, applicationDefault, deleteApp } = load('firebase-admin/app');
const { getFirestore } = load('firebase-admin/firestore');
const { getAuth } = load('firebase-admin/auth');
const { digest } = load('./src/domain.cjs');
const { reservationEvidence, reservationReceiptPath, validChatEpoch } = load('./src/legacy-contracts.cjs');
const project = 'mytiktokclone-f9789';
const seller = 'occwZFk0lCSeTt2EjHOOrG8E4vG2';
const buyer = 'n0tpxji7SQb6Bq6Lla3LyGAnO9N2';
const storeId = 'DLY5YT6uZrFQbd4FG7iG';
const orderId = `w8b608xzvEhPPAbF7wup_${seller}`;
const pair = [buyer, seller].sort(), roomId = pair.join('_');
const output = path.join(root, '.tooling/chrome-acceptance/four-core-host-readonly.json');
const bounded = (promise, timeoutMs = 12000) => Promise.race([promise, new Promise((_, reject) => {
  const timer = setTimeout(() => reject(Object.assign(Error('Read timed out'), { code: 'read-timeout' })), timeoutMs);
  timer.unref();
})]);
async function inspectApprovedOrders() {
  const folder = path.join(root, '.tooling/chrome-acceptance');
  const ledger = JSON.parse(fs.readFileSync(path.join(folder, 'commerce-a-d-execution.json'), 'utf8'));
  if (ledger.projectId !== project || ledger.buyerUid !== buyer || ledger.sellerUid !== seller || ledger.productId !== 'tSFUxuc0OASmAhCxS88N') throw Error('Approved order ledger mismatch');
  const cases = ['A', 'B', 'C', 'D'].map(key => ({ key, ...ledger.cases[key] }));
  if (cases.some(c => !/^[a-f0-9]{40}$/.test(c.orderId ?? '')) || new Set(cases.map(c => c.orderId)).size !== 4) throw Error('Four distinct recorded new test orders required');
  const health = await (await fetch('http://127.0.0.1:8081/health', { signal: AbortSignal.timeout(5000) })).json();
  if (health.projectId !== project || health.outboxEnabled !== false) throw Error('Unexpected project/Outbox state');
  const app = initializeApp({ projectId: project, credential: applicationDefault() }, 'approved-order-readonly-audit');
  try {
    const db = getFirestore(app), result = { projectId: project, mode: 'APPROVED_ORDERS_READ_ONLY', databaseWrites: 0, outboxEnabled: false, observedAt: new Date().toISOString(), orders: [] };
    if (process.argv.includes('--approved-outbox-only')) {
      const expected = cases.flatMap(item => [
        { scenario: item.key, orderId: item.orderId, actionId: 'created', actorUid: buyer },
        ...item.steps.map(step => ({ scenario: item.key, orderId: item.orderId, actionId: step.requestId, actorUid: step.actor === 'Seller' ? seller : buyer })),
      ]).map(item => ({ ...item, id: `order_${item.orderId}_${item.actionId}`, targetUid: item.actorUid === buyer ? seller : buyer }));
      if (expected.length !== 22 || new Set(expected.map(item => item.id)).size !== 22) throw Error('Expected 22 unique approved event keys');
      const docs = await bounded(db.getAll(...expected.map(item => db.doc(`notification_outbox/${item.id}`))), 35000);
      const events = docs.map((doc, index) => {
        const e = doc.data(), wanted = expected[index];
        return { scenario: wanted.scenario, id: doc.id, exists: doc.exists, type: e?.type, orderId: e?.orderId,
          actorUid: e?.actorUid, targetUid: e?.targetUid, status: e?.status, attempts: e?.attempts ?? 0,
          expectedActionId: wanted.actionId, keyMatches: doc.id === wanted.id,
          contractMatches: doc.exists && doc.id === wanted.id && e?.type === 'order' && e?.orderId === wanted.orderId && e?.actorUid === wanted.actorUid && e?.targetUid === wanted.targetUid };
      });
      const audit = { projectId: project, mode: 'APPROVED_OUTBOX_ONLY_READ_ONLY', databaseWrites: 0, outboxEnabled: false, observedAt: new Date().toISOString(),
        events, count: events.length, uniqueKeys: new Set(events.map(e => e.id)).size,
        allContractMatches: events.every(e => e.contractMatches), allPendingUnattempted: events.every(e => e.exists && e.status === 'pending' && e.attempts === 0) };
      fs.writeFileSync(path.join(folder, 'commerce-a-d-outbox-only-audit.json'), JSON.stringify(audit, null, 2));
      console.log(JSON.stringify({ ...audit, events: undefined }));
      return;
    }
    for (const item of cases) {
      const doc = await db.doc(`orders/${item.orderId}`).get(), o = doc.data();
      if (!o || o.buyerId !== buyer || o.sellerId !== seller || o.items?.length !== 1 || o.items[0].productId !== ledger.productId || o.items[0].quantity !== 1 || o.itemTotal !== 50000 || o.shippingFee !== 5000 || o.grandTotal !== 55000) throw Error('Approved order scope mismatch');
      const expectedPath = `carts/${buyer}/checkouts/${o.checkoutId}`;
      if (o.receiptPath !== expectedPath || !/^[A-Za-z0-9_-]{1,128}$/.test(o.checkoutId)) throw Error('Unexpected original receipt path');
      const receipt = (await db.doc(expectedPath).get()).data();
      const actions = await doc.ref.collection('actions').limit(20).get();
      if (actions.size === 20 || actions.docs.some(a => ![buyer, seller].includes(a.data().actorUid))) throw Error('Incomplete or foreign-actor history');
      const eventIds = actions.docs.map(a => `order_${item.orderId}_${a.id}`);
      const events = await db.getAll(...eventIds.map(id => db.doc(`notification_outbox/${id}`)));
      result.orders.push({ scenario: item.key, orderId: item.orderId, status: o.status, itemTotal: o.itemTotal, shippingFee: o.shippingFee, grandTotal: o.grandTotal,
        inventoryState: o.inventoryState, inventoryReserved: o.inventoryReserved,
        receipt: { path: expectedPath, exists: !!receipt, contractVersion: receipt?.contractVersion, buyerMatches: receipt?.buyerId === buyer, orderIdsMatch: receipt?.orderIds?.length === 1 && receipt.orderIds[0] === item.orderId, fingerprintPresent: typeof receipt?.fingerprint === 'string' },
        timeline: o.shipmentTimeline, actions: actions.docs.map(a => ({ id: a.id, actorUid: a.data().actorUid, status: a.data().status, createdAt: a.data().createdAt })),
        outbox: events.map(e => ({ id: e.id, exists: e.exists, status: e.data()?.status, orderMatches: e.data()?.orderId === item.orderId, actorUid: e.data()?.actorUid, targetUid: e.data()?.targetUid, attempts: e.data()?.attempts ?? 0 })) });
    }
    result.stock = (await db.doc(`products/${ledger.productId}`).get()).data()?.stock;
    result.cartItems = (await db.doc(`carts/${buyer}`).get()).data()?.items ?? [];
    fs.writeFileSync(path.join(folder, 'commerce-a-d-host-readonly-audit.json'), JSON.stringify(result, null, 2));
    console.log(JSON.stringify({ projectId: project, mode: result.mode, orders: result.orders.map(o => ({ scenario: o.scenario, orderId: o.orderId, status: o.status, receiptMatches: o.receipt.orderIdsMatch && o.receipt.buyerMatches, actionCount: o.actions.length, outboxCount: o.outbox.length, allOutboxPending: o.outbox.every(e => e.exists && e.status === 'pending' && e.orderMatches && e.attempts === 0) })), stock: result.stock, databaseWrites: 0 }));
  } finally { await deleteApp(app); }
}
async function inspectApprovedF19() {
  const folder = path.join(root, '.tooling/chrome-acceptance');
  const readLocal = name => {
    const bytes = fs.readFileSync(path.join(folder, name));
    return JSON.parse(bytes.toString(bytes[0] === 255 && bytes[1] === 254 ? 'utf16le' : 'utf8').replace(/^\uFEFF/, ''));
  };
  const ledger = readLocal('f19-execution.json');
  if (ledger.projectId !== project || ledger.sellerUid !== seller || ledger.buyerUid !== buyer || ledger.storeId !== storeId ||
      ledger.verifiedOperations !== 10 || ledger.steps.length !== 10 || ledger.steps.some(s => s.state !== 'VERIFIED') ||
      !/^[A-Za-z0-9]{20}$/.test(ledger.productId ?? '') || ledger.requests.length !== 2 ||
      ledger.requests.some(q => !/^[A-Za-z0-9]{20}$/.test(q.id)) || ledger.requests[0].id === ledger.requests[1].id ||
      ledger.orderId !== `quote_${ledger.requests[0].id}`) throw Error('Completed approved F19 ledger required');
  const health = await (await fetch('http://127.0.0.1:8081/health', { signal: AbortSignal.timeout(5000) })).json();
  if (health.projectId !== project || health.outboxEnabled !== false) throw Error('Unexpected project/Outbox state');
  const app = initializeApp({ projectId: project, credential: applicationDefault(), databaseURL: `https://${project}-default-rtdb.firebaseio.com` }, 'approved-f19-readonly-audit');
  try {
    const db = getFirestore(app), { getDatabase } = load('firebase-admin/database'), rtdb = getDatabase(app);
    const product = (await bounded(db.doc(`products/${ledger.productId}`).get(), 35000)).data();
    if (product?.sellerId !== seller || product.storeId !== storeId || product.saleType !== 'quote_required') throw Error('F19 product scope mismatch');
    const originalProducts = await db.getAll(...ledger.baselineProducts.map(p => db.doc(`products/${p.id}`)));
    const oldProductsUnchanged = originalProducts.every((p, i) => p.exists && digest(p.data()) === ledger.baselineProducts[i].sha256);
    const cart = (await db.doc(`carts/${buyer}`).get()).data();
    const cartUnchanged = digest(cart?.items ?? []) === digest(ledger.baselineCartItems);
    const quoteDocs = await db.getAll(...ledger.requests.map(q => db.doc(`quote_requests/${q.id}`)));
    const quotes = quoteDocs.map(d => {
      const q = d.data();
      if (!q || q.buyerId !== buyer || q.sellerId !== seller || q.productId !== ledger.productId || q.quantity !== 1) throw Error('F19 quote scope mismatch');
      return { id: d.id, status: q.status, quantity: q.quantity, currentVersion: q.currentVersion, versions: q.versions, orderId: q.orderId ?? null, acceptedVersion: q.acceptedVersion ?? null };
    });
    const orderRef = db.doc(`orders/${ledger.orderId}`), o = (await orderRef.get()).data();
    if (!o || o.buyerId !== buyer || o.sellerId !== seller || o.quoteId !== ledger.requests[0].id || o.items?.length !== 1 || o.items[0].productId !== ledger.productId) throw Error('F19 order scope mismatch');
    const receiptPath = `carts/${buyer}/checkouts/quote_${ledger.requests[0].id}`;
    if (o.receiptPath !== receiptPath) throw Error('F19 original receipt path mismatch');
    const receipt = (await db.doc(receiptPath).get()).data();
    const secondReceiptExists = (await db.doc(`carts/${buyer}/checkouts/quote_${ledger.requests[1].id}`).get()).exists;
    const actions = await orderRef.collection('actions').limit(4).get();
    const audits = await db.collection('audit_logs').where('targetId', '==', ledger.productId).limit(3).get();
    const rejectAck = readLocal('f19-reject2-api-ack.json').verification;
    const rejectAction = rejectAck.requests?.[0]?.requestId, cancelAction = ledger.steps[8].actionId;
    if (!/^[A-Za-z0-9_-]{1,128}$/.test(rejectAction ?? '') || !/^[A-Za-z0-9_-]{1,128}$/.test(cancelAction ?? '')) throw Error('Recorded F19 action IDs required');
    const expected = [
      { id: `order_${ledger.orderId}_created`, type: 'order', orderId: ledger.orderId },
      { id: `quote_${ledger.requests[1].id}_${rejectAction}`, type: 'quote', quoteId: ledger.requests[1].id },
      { id: `order_${ledger.orderId}_${cancelAction}`, type: 'order', orderId: ledger.orderId },
    ];
    const eventDocs = await db.getAll(...expected.map(e => db.doc(`notification_outbox/${e.id}`)));
    const outbox = eventDocs.map((d, i) => {
      const e = d.data(), want = expected[i];
      return { id: d.id, exists: d.exists, type: e?.type, status: e?.status, attempts: e?.attempts ?? 0,
        actorUid: e?.actorUid, targetUid: e?.targetUid,
        contractMatches: d.exists && d.id === want.id && e?.type === want.type && e?.actorUid === buyer && e?.targetUid === seller &&
          (want.orderId ? e?.orderId === want.orderId : e?.quoteId === want.quoteId && e?.action === 'quote_rejected') };
    });
    const old = readLocal('chat-main-buyer-five-after-reload.json').verification;
    if (old.count !== 5 || !old.complete || old.messages.length !== 5) throw Error('Accepted five-message preimage required');
    const transcript = (await bounded(rtdb.ref(`Chats/${roomId}`).orderByChild('timestamp').limitToLast(40).get(), 20000)).val() ?? {};
    const rows = Object.entries(transcript), previous = new Map(old.messages.map(m => [m.id, m.contentSha256]));
    const contentHash = v => digest({ senderId: v.senderId, receiverId: v.receiverId, timestamp: v.timestamp, message: v.message, type: v.type, metadata: v.metadata ?? null });
    const oldFivePreserved = [...previous].every(([id, hash]) => transcript[id] && contentHash(transcript[id]) === hash);
    const added = rows.filter(([id]) => !previous.has(id));
    const buyerNotice = `🏷️ Đã gửi yêu cầu báo giá cho: ${ledger.productName}`, sellerNotice = 'Người bán đã gửi báo giá mới. Vui lòng xem chi tiết.';
    const noticeKinds = { buyerRequests: added.filter(([, m]) => m.senderId === buyer && m.receiverId === seller && m.message === buyerNotice).length,
      sellerOffers: added.filter(([, m]) => m.senderId === seller && m.receiverId === buyer && m.message === sellerNotice).length };
    const chatDeliveryEvents = [];
    for (const [id, message] of added) {
      const e = (await rtdb.ref(`chat_delivery_events/${id}`).get()).val();
      chatDeliveryEvents.push({ id, exists: !!e, status: e?.status,
        contractMatches: !!e && e.messageId === id && e.roomId === roomId && e.actorUid === message.senderId });
    }
    const latest = rows.toSorted((a, b) => b[1].timestamp - a[1].timestamp)[0];
    const inbox = [];
    for (const [uid, peer] of [[buyer, seller], [seller, buyer]]) {
      const p = (await rtdb.ref(`ChatList/${uid}/${peer}`).get()).val();
      inbox.push({ uid, messageId: p?.messageId, timestamp: p?.timestamp, isRead: p?.isRead, latestMatches: !!latest && p?.messageId === latest[0] && p?.lastMessage === latest[1].message });
    }
    const report = { projectId: project, mode: 'APPROVED_F19_READ_ONLY', databaseWrites: 0, outboxEnabled: false, observedAt: new Date().toISOString(),
      productId: ledger.productId, product: { status: product.status, moderationStatus: product.moderationStatus, stock: product.stock, referencePrice: product.referencePrice, imagesCount: product.images?.length },
      oldProductsUnchanged, originalSkuStock: originalProducts.find(d => d.id === 'tSFUxuc0OASmAhCxS88N')?.data()?.stock, cartUnchanged,
      quotes, order: { id: ledger.orderId, status: o.status, itemTotal: o.itemTotal, shippingFee: o.shippingFee, grandTotal: o.grandTotal, inventoryState: o.inventoryState, inventoryReserved: o.inventoryReserved, timeline: o.shipmentTimeline },
      receipt: { path: receiptPath, exists: !!receipt, fingerprintMatches: receipt?.fingerprint === ledger.receiptFingerprint, orderIdsMatch: receipt?.orderIds?.length === 1 && receipt.orderIds[0] === ledger.orderId, buyerMatches: receipt?.buyerId === buyer, secondReceiptExists },
      actions: actions.docs.map(d => ({ id: d.id, actorUid: d.data().actorUid, status: d.data().status })),
      audits: audits.docs.map(d => ({ id: d.id, adminUid: d.data().adminUid, action: d.data().action, targetId: d.data().targetId })), outbox,
      chat: { count: rows.length, oldFivePreserved, addedCount: added.length, noticeKinds, exactFourApprovedNotices: added.length === 4 && noticeKinds.buyerRequests === 2 && noticeKinds.sellerOffers === 2,
        messages: added.map(([id, m]) => ({ id, senderId: m.senderId, receiverId: m.receiverId, timestamp: m.timestamp, contentSha256: contentHash(m) })), deliveryEvents: chatDeliveryEvents, inbox } };
    fs.writeFileSync(path.join(folder, 'f19-host-readonly-audit.json'), JSON.stringify(report, null, 2));
    console.log(JSON.stringify({ ...report, actions: report.actions.length, audits: report.audits.length, quotes: report.quotes.map(q => ({ id: q.id, status: q.status, versions: q.versions.length, orderId: q.orderId })), outbox: { count: outbox.length, allContractMatches: outbox.every(e => e.contractMatches), allPending: outbox.every(e => e.status === 'pending' && e.attempts === 0) }, chat: { ...report.chat, messages: undefined } }));
  } finally { await deleteApp(app); }
}
async function main() {
  if (process.argv[2] !== project) throw Error('Explicit expected project ID required');
  for (const key of ['FIRESTORE_EMULATOR_HOST', 'FIREBASE_DATABASE_EMULATOR_HOST', 'FIREBASE_AUTH_EMULATOR_HOST']) {
    if (process.env[key]) throw Error('Refusing mixed Emulator/primary inspection');
  }
  if (process.argv.includes('--approved-f19')) {
    await inspectApprovedF19();
    if (process.argv.includes('--approved-outbox-only')) await inspectApprovedOrders();
    return;
  }
  if (process.argv.includes('--approved-orders') || process.argv.includes('--approved-outbox-only')) return inspectApprovedOrders();
  const credential = applicationDefault();
  const app = initializeApp({ projectId: project, credential, databaseURL: `https://${project}-default-rtdb.firebaseio.com` }, 'core-readonly-inspection');
  const db = getFirestore(app), auth = getAuth(app);
  const chatOnly = process.argv.includes('--chat-only');
  const prior = chatOnly && fs.existsSync(output) ? JSON.parse(fs.readFileSync(output, 'utf8')) : {};
  if (prior.projectId && prior.projectId !== project) throw Error('Unexpected previous report project');
  const report = { ...prior, projectId: project, mode: 'READ_ONLY', productionWrites: 0, observedAt: new Date().toISOString() };
  async function section(name, fn) {
    try { report[name] = await bounded(fn(), name === 'chatReview' ? 45000 : 12000); }
    catch (error) { report[name] = { error: String(error.code ?? error.status ?? 'read-unavailable'), ...(error.apiStatus ? { apiStatus: error.apiStatus, reasons: error.reasons } : {}) }; }
  }
  async function readRtdb(relative, query = {}) {
    const token = await credential.getAccessToken();
    const url = new URL(`https://${project}-default-rtdb.firebaseio.com/${relative.split('/').map(encodeURIComponent).join('/')}.json`);
    for (const [key, value] of Object.entries(query)) url.searchParams.set(key, String(value));
    const response = await fetch(url, { method: 'GET', headers: { Authorization: `Bearer ${token.access_token}` }, redirect: 'error', signal: AbortSignal.timeout(8000) });
    if (!response.ok) throw Object.assign(Error('Scoped RTDB read failed'), { code: `rtdb-http-${response.status}` });
    return response.json();
  }
  try {
    if (!chatOnly) await section('order', async () => {
      const doc = await db.doc(`orders/${orderId}`).get(), o = doc.data();
      if (!o || o.sellerId !== seller || o.buyerId !== buyer) throw Object.assign(Error('Order participant mismatch'), { code: 'participant-mismatch' });
      const receiptPath = reservationReceiptPath(o), receipt = receiptPath ? (await db.doc(receiptPath).get()).data() : null;
      return { orderId, status: o.status, contractVersion: o.contractVersion, reservationEvidence: reservationEvidence(o, orderId, receipt, Date.now()), receiptExists: !!receipt };
    });
    if (!chatOnly) await section('shipping', async () => {
      const s = (await db.doc(`stores/${storeId}`).get()).data();
      if (s?.ownerId !== seller) throw Object.assign(Error('Store owner mismatch'), { code: 'owner-mismatch' });
      return { storeId, ownerMatches: true, status: s.status, operatingStatus: s.operatingStatus, shippingConfiguration: s.shippingConfiguration ?? null };
    });
    await section('chatReview', async () => {
      const member = await readRtdb(`ChatMembers/${roomId}`);
      if (member?.first !== pair[0] || member?.second !== pair[1]) return { roomId, pairMatches: false, proposal: null };
      const controls = await readRtdb('security_controls');
      const accounts = await Promise.all(pair.map(async uid => {
        const [doc, user] = await Promise.all([db.doc(`users/${uid}`).get(), auth.getUser(uid)]);
        const d = doc.data();
        return { uid, active: !!d && ['active', 'warned'].includes(d.status ?? 'active') && (d.lifecycleState ?? 'active') === 'active' && !user.disabled };
      }));
      const transcript = await readRtdb(`Chats/${roomId}`, { orderBy: JSON.stringify('$key'), limitToFirst: 201 }) ?? {};
      const rows = Object.entries(transcript).sort(([a], [b]) => a.localeCompare(b));
      const complete = rows.length < 201;
      const onlyPair = rows.every(([, m]) => m && m.senderId !== m.receiverId && pair.includes(m.senderId) && pair.includes(m.receiverId));
      let latest;
      for (const [id, m] of rows) if (Number.isFinite(m?.timestamp) && (!latest || m.timestamp > latest.timestamp || (m.timestamp === latest.timestamp && id > latest.id))) latest = { id, timestamp: m.timestamp, message: m.message, type: m.type ?? 'text' };
      const previews = [];
      for (const [uid, peer] of [[pair[0], pair[1]], [pair[1], pair[0]]]) {
        const location = `ChatList/${uid}/${peer}`, p = await readRtdb(location);
        const matches = !!latest && !!p && p.id === peer && (!p.roomId || p.roomId === roomId) && p.timestamp === latest.timestamp && p.lastMessage === latest.message && (!p.messageId || p.messageId === latest.id) && (!p.lastMessageType || p.lastMessageType === latest.type);
        const after = {};
        if (matches && p.roomId === undefined) after.roomId = roomId;
        if (matches && p.messageId === undefined) after.messageId = latest.id;
        previews.push({ path: location, matches, preimageHash: digest(p), proposedMissingFields: after });
      }
      const validEpoch = controls?.chatMembershipReady === true && validChatEpoch(controls.chatSecurityEpoch);
      const stableMember = digest(await readRtdb(`ChatMembers/${roomId}`)) === digest(member);
      const alreadyCanonical = member.verified === true && member.schemaVersion === 2;
      const ready = !alreadyCanonical && validEpoch && accounts.every(a => a.active) && complete && rows.length > 0 && onlyPair && previews.every(p => p.matches) && stableMember;
      return { roomId, pairMatches: true, accounts, memberBefore: member, memberPreimageHash: digest(member), securityEpoch: controls?.chatSecurityEpoch ?? null,
        proof: { complete, messageCount: rows.length, onlyPair, stableMember, alreadyCanonical, transcriptHash: digest(rows), previews },
        proposal: ready ? { path: `ChatMembers/${roomId}`, before: member, after: { first: pair[0], second: pair[1], verified: true, schemaVersion: 2, active: false, securityEpoch: controls.chatSecurityEpoch, expiresAtMs: 0 }, previewPatches: previews.filter(p => Object.keys(p.proposedMissingFields).length > 0), applied: false } : null };
    });
    if (!chatOnly) await section('deployedFirestorePolicy', async () => {
      const token = await credential.getAccessToken();
      const read = async url => {
        const response = await fetch(url, { headers: { Authorization: `Bearer ${token.access_token}` }, redirect: 'error', signal: AbortSignal.timeout(10000) });
        if (!response.ok) {
          const failure = await response.json().catch(() => ({}));
          const reasons = (failure.error?.details ?? []).map(d => d.reason).filter(v => typeof v === 'string' && /^[A-Z0-9_-]{1,100}$/.test(v));
          throw Object.assign(Error('Policy read denied'), { code: `http-${response.status}`, apiStatus: failure.error?.status, reasons });
        }
        return response.json();
      };
      const release = await read(`https://firebaserules.googleapis.com/v1/projects/${project}/releases/cloud.firestore`);
      if (typeof release.rulesetName !== 'string' || !release.rulesetName.startsWith(`projects/${project}/rulesets/`)) throw Error('Unexpected Rules release');
      const ruleset = await read(`https://firebaserules.googleapis.com/v1/${release.rulesetName}`);
      const source = (ruleset.source?.files ?? []).map(f => f.content ?? '').join('\n');
      const local = fs.readFileSync(path.join(root, 'firebase/firestore.rules'), 'utf8');
      // Evidence copy only, outside every Firebase deployment configuration.
      const snapshotFile = '.tooling/chrome-acceptance/four-core-deployed-firestore-policy.txt';
      fs.writeFileSync(path.join(root, snapshotFile), source);
      return { release: release.name, ruleset: release.rulesetName, updateTime: release.updateTime,
        snapshotFile,
        sameAsLocalAfterLineEndings: source.replace(/\r\n/g, '\n').trim() === local.replace(/\r\n/g, '\n').trim(),
        declaresShippingConfiguration: source.includes('shippingConfiguration'), shippingOnlyUpdateBranch: /hasOnly\(\s*\[\s*['"]shippingConfiguration['"]\s*\]\s*\)/.test(source), sourceHash: digest(source) };
    });
  } finally {
    fs.mkdirSync(path.dirname(output), { recursive: true });
    fs.writeFileSync(output, JSON.stringify(report, null, 2));
    await deleteApp(app).catch(() => {});
  }
  console.log(JSON.stringify(report, null, 2));
}
main().catch(error => { console.error(JSON.stringify({ mode: 'READ_ONLY', productionWrites: 0, error: String(error.code ?? error.name ?? 'inspection-unavailable') })); process.exitCode = 1; });
