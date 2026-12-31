'use strict';
const { requireValue: check, id, active, digest, reserve, transition } = require('./domain.cjs');
const { validChatEpoch, reservationReceiptPath, reservationEvidence } = require('./legacy-contracts.cjs');
const { scopedDelivery, eventPayload, deliverNotification } = require('./outbox-policy.cjs');
const { regionAllowed } = require('./shipping.cjs');

function createService({ db, rtdb, auth, now = Date.now, FieldValue = require('firebase-admin/firestore').FieldValue, log = event => console.error(JSON.stringify(event)) }) {
  const retryState = new Map();
  const MAX_ATTEMPTS = 8;
  const MAX_BACKOFF_MS = 60000;
  function safeText(value, limit) {
    return String(value ?? 'Unknown error')
      .replace(/Bearer\s+[A-Za-z0-9._-]+/gi, 'Bearer [redacted]')
      .replace(/(?:users|profiles|Notifications|Chats|ChatMembers|notification_outbox|social_events)\/[A-Za-z0-9_-]+/g, '[redacted-path]')
      .slice(0, limit);
  }
  function errorInfo(error) {
    const cause = error?.cause;
    return { name: error?.name ?? 'Error', code: error?.code ?? null, message: safeText(error?.message, 500), cause: cause ? { name: cause.name ?? 'Error', code: cause.code ?? null, message: safeText(cause.message, 300) } : null, stack: typeof error?.stack === 'string' ? safeText(error.stack.split('\n').slice(0, 8).join('\n'), 1800) : null };
  }
  function retryable(error) {
    const code = String(error?.code ?? '').toLowerCase();
    const name = String(error?.name ?? '').toLowerCase();
    return ['unavailable', 'deadline-exceeded', 'aborted', 'resource-exhausted', 'internal', 'unknown', 'econnreset', 'etimedout', 'enotfound'].includes(code) || ['unavailable', 'deadline', 'timeout', 'econnreset', 'network'].some(token => name.includes(token));
  }
  function scheduleFailure(key, context, error) {
    const prior = retryState.get(key) ?? { attempts: 0 };
    const attempts = prior.attempts + 1;
    const isRetryable = retryable(error);
    const delay = isRetryable
      ? Math.min(MAX_BACKOFF_MS, 1000 * (2 ** Math.min(attempts - 1, 6))) * (0.75 + Math.random() * 0.5)
      : 300000;
    retryState.set(key, { attempts, nextAt: now() + delay });
    log({ event: 'outbox.failure', retryable: isRetryable, attempts, nextRetryInMs: Math.round(delay), ...context, error: errorInfo(error) });
    if (!isRetryable || attempts >= MAX_ATTEMPTS) log({ event: 'outbox.retry_limit_reached', attempts, ...context, action: 'left_pending_for_manual_review' });
  }
  function canAttempt(key) { const state = retryState.get(key); return !state || state.nextAt <= now(); }
  function clearFailure(key) { retryState.delete(key); }
  async function account(uid) {
    const [doc, user] = await Promise.all([db.doc(`users/${id(uid)}`).get(), auth.getUser(uid)]);
    check(active(doc.data()) && !user.disabled, 'account-disabled', 'Account unavailable', 403);
    return { ...doc.data(), tokensValidAfterSec: Math.ceil(new Date(user.tokensValidAfterTime).getTime() / 1000) };
  }
  async function chatReceipt(uid, token, input) {
    const peerId = id(input.peerId), messageId = id(input.messageId);
    check(uid !== peerId, 'peer', 'Choose another account', 400);
    const self = await account(uid);
    check(token.auth_time >= self.tokensValidAfterSec, 'session-revoked', 'Sign in again', 401);
    await account(peerId);
    const pair = [uid, peerId].sort(), roomId = pair.join('_');
    const controls = (await rtdb.ref('security_controls').get()).val();
    const member = (await rtdb.ref(`ChatMembers/${roomId}`).get()).val();
    const leases=await Promise.all(pair.map(async userId=>(await rtdb.ref(`account_access/${userId}`).get()).val()));
    const leaseAllowed=(lease,index)=>lease?.allowed===true && lease.securityEpoch===controls?.chatSecurityEpoch &&
      Number.isSafeInteger(lease.sequence) && lease.sequence>0 && Number.isFinite(lease.issuedAtMs) && lease.issuedAtMs<=now() &&
      Number.isFinite(lease.expiresAtMs) && lease.expiresAtMs>now() && lease.expiresAtMs<=lease.issuedAtMs+60000 &&
      Number.isFinite(lease.tokensValidAfterSec) && (pair[index]!==uid || token.auth_time>=lease.tokensValidAfterSec);
    check(controls?.chatMembershipReady === true && validChatEpoch(controls.chatSecurityEpoch) &&
      member?.verified === true && member.schemaVersion === 2 && member.active === true &&
      member.securityEpoch === controls.chatSecurityEpoch && member.expiresAtMs > now() &&
      member.first === pair[0] && member.second === pair[1] && leases.every(leaseAllowed),
      'chat-access', 'Conversation unavailable', 403);
    const message = (await rtdb.ref(`Chats/${roomId}/${messageId}`).get()).val();
    if (!message) return {committed:false};
    check(message.senderId === uid && message.receiverId === peerId, 'message-owner', 'Message unavailable', 403);
    return {committed:true, matches:digest({message:message.message,type:message.type ?? 'text',metadata:message.metadata ?? null}) === digest(input.payload)};
  }
  async function session(uid, token, peerId) {
    const self = await account(uid);
    check(token.auth_time >= self.tokensValidAfterSec, 'session-revoked', 'Sign in again', 401);
    const controls = (await rtdb.ref('security_controls').get()).val();
    check(controls?.chatMembershipReady === true && validChatEpoch(controls.chatSecurityEpoch), 'chat-not-ready', 'Chat migration has not been activated', 503);
    const epoch = controls.chatSecurityEpoch;
    const lease = async userId => {
      const a = userId === uid ? self : await account(userId);
      const issuedAtMs = now();
      await rtdb.ref(`account_access/${userId}`).transaction(old => ({ allowed: true, issuedAtMs, expiresAtMs: issuedAtMs + 55000, sequence: (Number.isSafeInteger(old?.sequence) && old.sequence >= 0 ? old.sequence : 0) + 1, securityEpoch: epoch, tokensValidAfterSec: a.tokensValidAfterSec }));
    };
    await lease(uid);
    if (!peerId) return { expiresInMs: 40000 };
    id(peerId); check(uid !== peerId, 'peer', 'Choose another account', 400);
    await lease(peerId);
    const [first, second] = [uid, peerId].sort();
    const roomId = `${first}_${second}`;
    const existing = (await rtdb.ref(`ChatMembers/${roomId}`).get()).val();
    check(!existing || (existing.first === first && existing.second === second), 'membership-conflict', 'Legacy membership requires review');
    if (existing) {
      check(existing.verified === true && existing.schemaVersion === 2, 'legacy-membership', 'Legacy membership requires a reviewed migration');
    } else {
      check(!(await rtdb.ref(`Chats/${roomId}`).limitToFirst(1).get()).exists(), 'legacy-membership', 'Existing messages require membership reconciliation');
    }
    const expiresAtMs = now() + 55000;
    await rtdb.ref().update({
      [`ChatMembers/${roomId}`]: { first, second, verified: true, schemaVersion: 2, active: true, securityEpoch: epoch, expiresAtMs },
      [`presence_visibility/${uid}/${peerId}`]: { allowed: true, securityEpoch: epoch, roomId },
      [`presence_visibility/${peerId}/${uid}`]: { allowed: true, securityEpoch: epoch, roomId },
    });
    return { roomId, expiresInMs: 40000 };
  }

  // Participant-scoped preflight: read the existing evidence without issuing a
  // lease, creating membership, changing an order, or exposing message bodies.
  async function chatAccessState(uid, peerId) {
    await account(uid); id(peerId);
    check(uid !== peerId, 'peer', 'Choose another account', 400);
    await account(peerId);
    const pair = [uid, peerId].sort(), roomId = pair.join('_');
    const controls = (await rtdb.ref('security_controls').get()).val();
    const member = (await rtdb.ref(`ChatMembers/${roomId}`).get()).val();
    let blockedCode = null;
    if (controls?.chatMembershipReady !== true || !validChatEpoch(controls.chatSecurityEpoch)) blockedCode = 'chat-not-ready';
    else if (member && (member.first !== pair[0] || member.second !== pair[1])) blockedCode = 'membership-conflict';
    else if (member && (member.verified !== true || member.schemaVersion !== 2)) blockedCode = 'legacy-membership';
    else if (!member && (await rtdb.ref(`Chats/${roomId}`).limitToFirst(1).get()).exists()) blockedCode = 'legacy-membership';
    return { roomId, blockedCode, memberExists: !!member, memberFields: member && typeof member === 'object' ? Object.keys(member).sort() : [], pairMatches: !!member && member.first === pair[0] && member.second === pair[1], verified: member?.verified === true, schemaVersion: Number.isSafeInteger(member?.schemaVersion) ? member.schemaVersion : null };
  }

  async function orderProcessingState(uid, orderId) {
    await account(uid); id(orderId);
    const o = (await db.doc(`orders/${orderId}`).get()).data();
    check(o && [o.buyerId, o.sellerId].includes(uid), 'forbidden', 'Not an order participant', 403);
    const path = reservationReceiptPath(o);
    const receipt = path ? (await db.doc(path).get()).data() : null;
    const referencesOrder = Array.isArray(receipt?.orderIds) && receipt.orderIds.includes(orderId);
    const evidence = reservationEvidence(o, orderId, receipt, now());
    return { orderId, status: o.status, contractVersion: o.contractVersion ?? null, checkoutId: o.checkoutId ?? null, inventoryState: o.inventoryState ?? null, inventoryReserved: o.inventoryReserved ?? null, reservationEvidence: evidence, blockedCode: evidence.accepted ? null : 'legacy-order', receipt: { exists: !!receipt, contractVersion: receipt?.contractVersion ?? null, referencesOrder, buyerMatches: !!receipt && receipt.buyerId === o.buyerId, createdAtMatches: !!receipt && receipt.createdAt === o.createdAt, fields: receipt ? Object.keys(receipt).sort() : [] } };
  }

  async function checkout(uid, input, quoteId, preview = false) {
    await account(uid);
    const requestId = quoteId ? `quote_${id(quoteId)}` : id(input.requestId);
    const fingerprint = digest({ ...input, quoteId: quoteId ?? null });
    const receiptRef = db.doc(`carts/${uid}/checkouts/${requestId}`);
    return db.runTransaction(async tx => {
      const receipt = await tx.get(receiptRef);
      if (receipt.exists && !preview) { check(receipt.data().fingerprint === fingerprint, 'idempotency-conflict', 'Request ID already used'); return { orderIds: receipt.data().orderIds }; }
      const checkoutQuote = !quoteId && !preview && input.checkoutQuoteId
        ? (await tx.get(db.doc(`carts/${uid}/checkout_quotes/${id(input.checkoutQuoteId)}`))).data()
        : null;
      if (!quoteId && !preview && input.checkoutQuoteId) {
        check(checkoutQuote?.expiresAtMs > now() && checkoutQuote.requestId === requestId, 'checkout-quote-expired', 'Checkout quote expired; request a new quote');
      }
      const user = (await tx.get(db.doc(`users/${uid}`))).data();
      check(active(user), 'account-disabled', 'Account unavailable', 403);
      const cartRef = db.doc(`carts/${uid}`);
      const cart = (await tx.get(cartRef)).data();
      let quote, offer, quoteRef, rows;
      if (quoteId) {
        quoteRef = db.doc(`quote_requests/${quoteId}`); quote = (await tx.get(quoteRef)).data();
        check(quote?.buyerId === uid && quote.status === 'quoted', 'quote', 'Quote is unavailable');
        offer = Array.isArray(quote.versions) ? quote.versions.at(-1) : null;
        check(offer && offer.version === input.version && offer.version === quote.currentVersion && offer.validUntil > now(), 'quote-stale', 'Quote changed or expired');
        rows = [{ productId: quote.productId, variantId: quote.variantId, quantity: quote.quantity, quotePrice: offer.itemPrice }];
      } else {
        check(Array.isArray(input.items) && input.items.length > 0 && input.items.length <= 50 && Array.isArray(cart?.items), 'cart', 'Cart is empty or invalid', 400);
        rows = input.items.map(row => {
          check(row && typeof row === 'object' && !Array.isArray(row), 'cart', 'Invalid cart line', 400);
          return { productId: id(row.productId), variantId: row.variantId ? id(row.variantId) : null, quantity: row.quantity };
        });
        check(new Set(rows.map(r => `${r.productId}|${r.variantId}`)).size === rows.length, 'cart-duplicate', 'Duplicate cart line', 400);
        for (const row of rows) {
          const matches = cart.items.filter(x => x && x.productId === row.productId && (x.variantId || null) === row.variantId);
          check(matches.length === 1 && Number.isFinite(row.quantity) && matches[0].quantity >= row.quantity, 'cart-changed', 'Cart has changed');
        }
      }
      check(typeof input.contactPhone === 'string' && /^\+?[0-9]{9,15}$/.test(input.contactPhone.replace(/\s/g, '')), 'contact', 'Valid contact phone required', 400);
      check(typeof input.deliveryAddress === 'string' && input.deliveryAddress.length <= 2000, 'address', 'Invalid delivery address', 400);
      const products = new Map(), groups = new Map(), stockWrites = [];
      for (const productId of new Set(rows.map(x => id(x.productId)))) {
        const p = (await tx.get(db.doc(`products/${productId}`))).data();
        check(p && p.status === 'active' && p.moderationStatus === 'approved' && p.sellerId !== uid && p.saleType === (quote ? 'quote_required' : 'fixed_price'), 'product', 'Product is unavailable');
        check(typeof p.storeId === 'string' && p.storeId && typeof p.unit === 'string' && typeof p.name === 'string', 'legacy-product', 'Product requires schema reconciliation');
        let storeId = p.storeId;
        // Older products used the owner UID as storeId. Resolve that one known
        // alias only when no store exists there and ownership is unambiguous.
        // Read in the same transaction; never rewrite the product snapshot.
        if (storeId === p.sellerId && !(await tx.get(db.doc(`stores/${id(storeId)}`))).exists) {
          const owned = await tx.get(db.collection('stores').where('ownerId', '==', id(p.sellerId)).limit(2));
          check(owned.docs.length === 1, 'store', 'Store ownership requires reconciliation');
          storeId = owned.docs[0].id;
        }
        if (quote) check(p.sellerId === quote.sellerId && p.unit === quote.unit && !(p.variants?.length && !quote.variantId), 'quote-product', 'Quote product or variant has changed');
        products.set(productId, p);
        const planned = reserve(p, rows.filter(x => x.productId === productId));
        stockWrites.push([db.doc(`products/${productId}`), planned.update]);
        if (!groups.has(p.sellerId)) groups.set(p.sellerId, { storeId, items: [] });
        check(groups.get(p.sellerId).storeId === storeId, 'store', 'Multiple stores require separate checkout');
        groups.get(p.sellerId).items.push(...planned.items);
      }
      const orders = [], at = now();
      for (const [sellerId, group] of groups) {
        const seller = (await tx.get(db.doc(`users/${sellerId}`))).data();
        const store = (await tx.get(db.doc(`stores/${id(group.storeId)}`))).data();
        check(active(seller) && store?.ownerId === sellerId && store.status === 'approved' && (store.operatingStatus ?? 'active') === 'active', 'store', 'Store is unavailable');
        let method, config = store.shippingConfiguration;
        if (quote) {
          check(Number.isSafeInteger(offer.shippingFee) && offer.shippingFee >= 0, 'quote-fee', 'Invalid quote shipping fee');
          method = { id: 'agreed_quote', name: 'Theo báo giá đã chấp nhận', fee: offer.shippingFee };
        } else {
          const chosen = input.shippingMethods?.[sellerId];
          const matches = Array.isArray(config?.methods) ? config.methods.filter(x => x && typeof x === 'object' && typeof x.id === 'string' && x.id === chosen) : [];
          check(matches.length === 1 && Number.isSafeInteger(matches[0].fee ?? matches[0].baseFee) && (matches[0].fee ?? matches[0].baseFee) >= 0, 'shipping', 'Seller shipping terms are missing');
          method = { ...matches[0], fee: matches[0].fee ?? matches[0].baseFee };
          // Match Flutter's existing ShippingMethodModel name fallback. Fees,
          // coverage and ETA are never taken from catalogue defaults.
          if (typeof method.name !== 'string' || !method.name.trim()) {
            method.name = { standard: 'Giao hàng tiêu chuẩn', local_express: 'Giao nhanh nội vùng',
              seller_delivery: 'Nhà vườn tự giao', farm_pickup: 'Nhận trực tiếp tại nhà vườn' }[method.id];
          }
          check(typeof method.name === 'string' && method.name.trim(), 'shipping', 'Seller shipping method name is missing');
          const province = input.deliveryAddressSnapshot?.province;
          check(regionAllowed(config, method, province), 'shipping-region', 'Address is outside delivery area');
          if (config.coverageVersion === 2 && method.id !== 'farm_pickup') {
            const address = input.deliveryAddressSnapshot;
            check(address && ['province', 'ward', 'detailAddress', 'recipientName'].every(k =>
              typeof address[k] === 'string' && address[k].trim()), 'address', 'Complete delivery address required', 400);
          }
        }
        check(method.id === 'farm_pickup' || input.deliveryAddress.trim(), 'address', 'Delivery address required', 400);
        const orderId = quote ? `quote_${quoteId}` : digest({ uid, requestId, sellerId }).slice(0, 40);
        check(!(await tx.get(db.doc(`orders/${orderId}`))).exists, 'legacy-order', 'Existing order has no matching receipt');
        const itemTotal = group.items.reduce((s, x) => s + x.itemTotal, 0);
        const grandTotal = itemTotal + method.fee;
        check(Number.isSafeInteger(grandTotal) && (!quote || offer.grandTotal === grandTotal), 'total', 'Invalid total');
        const status = quote ? 'confirmed' : 'pending_seller_confirmation';
        orders.push({ id: orderId, buyerId: uid, buyerName: user.username ?? '', sellerId, sellerName: store.storeName, items: group.items, itemTotal, shippingFee: method.fee, grandTotal, shippingMethod: method.id, shippingMethodName: method.name, fulfillmentType: method.id === 'farm_pickup' ? 'pickup' : 'agreed_delivery', paymentMethod: method.id === 'farm_pickup' ? 'pickup_pay' : 'cod', contactPhone: input.contactPhone.trim(), deliveryAddress: method.id === 'farm_pickup' ? config.pickupAddress : input.deliveryAddress.trim(), deliveryAddressSnapshot: input.deliveryAddressSnapshot ?? {}, shippingConditionsSnapshot: quote ? { acceptedQuote: offer } : config, buyerNote: typeof input.buyerNote === 'string' ? input.buyerNote.slice(0, 2000) : '', status, ...(quote ? { quoteId, acceptedQuote: offer } : {}), checkoutId: requestId, inventoryReserved: true, contractVersion: 1, inventoryState: 'reserved', receiptPath: receiptRef.path, createdAt: at, updatedAt: at, shipmentTimeline: [{ status, description: quote ? 'Đơn hàng đã được hệ thống xác nhận.' : 'Đơn hàng được tạo, chờ người bán xác nhận.', timestamp: at }] });
      }
      const terms = orders.map(o => ({ sellerId: o.sellerId, storeId: groups.get(o.sellerId).storeId,
        items: o.items, shippingMethod: o.shippingMethod, itemTotal: o.itemTotal,
        shippingFee: o.shippingFee, grandTotal: o.grandTotal,
        shippingConditionsSnapshot: o.shippingConditionsSnapshot,
        deliveryAddress: o.deliveryAddress, contactPhone: o.contactPhone }));
      const totals = terms.reduce((sum, term) => ({
        itemTotal: sum.itemTotal + term.itemTotal,
        shippingFee: sum.shippingFee + term.shippingFee,
        grandTotal: sum.grandTotal + term.grandTotal,
      }), { itemTotal: 0, shippingFee: 0, grandTotal: 0 });
      check(Object.values(totals).every(Number.isSafeInteger), 'total', 'Checkout total exceeds the supported monetary range', 422);
      const termsFingerprint = digest(terms);
      if (preview) {
        const expiresAtMs = at + 120000;
        const checkoutQuoteId = digest({ uid, requestId, at, termsFingerprint }).slice(0, 40);
        tx.set(db.doc(`carts/${uid}/checkout_quotes/${checkoutQuoteId}`), {
          requestId, termsFingerprint, expiresAtMs, createdAtMs: at, contractVersion: 1,
        });
        return { checkoutQuoteId, expiresAtMs, groups: terms.map(({ sellerId, storeId, itemTotal, shippingFee, grandTotal, shippingMethod }) =>
          ({ sellerId, storeId, itemTotal, shippingFee, grandTotal, shippingMethod })),
          ...totals };
      }
      if (checkoutQuote) check(checkoutQuote.termsFingerprint === termsFingerprint, 'checkout-quote-changed', 'Price or shipping terms changed; request a new quote');
      // All reads precede all writes, including multi-seller reservations.
      for (const [ref, update] of stockWrites) tx.update(ref, update);
      for (const order of orders) {
        tx.set(db.doc(`orders/${order.id}`), order);
        tx.set(db.doc(`orders/${order.id}/actions/created`), { actorUid: uid, status: order.status, createdAt: at });
        tx.set(db.doc(`notification_outbox/order_${order.id}_created`), { actorUid: uid, targetUid: order.sellerId, type: 'order', orderId: order.id, status: 'pending', createdAt: FieldValue.serverTimestamp() });
      }
      if (quote) tx.update(quoteRef, { status: 'accepted', orderId: orders[0].id, acceptedVersion: offer.version, updatedAt: at });
      else tx.update(cartRef, { items: cart.items.flatMap(x => {
        const bought = rows.find(r => r.productId === x?.productId && (r.variantId || null) === (x.variantId || null));
        return !bought ? [x] : x.quantity > bought.quantity ? [{ ...x, quantity: x.quantity - bought.quantity }] : [];
      }), updatedAt: at });
      const orderIds = orders.map(x => x.id);
      tx.set(receiptRef, { buyerId: uid, orderIds, fingerprint, contractVersion: 1, createdAt: at });
      return { orderIds };
    });
  }

  async function rejectQuote(uid, quoteId, input = {}) {
    await account(uid);
    id(quoteId);
    id(input.requestId);
    check(Number.isSafeInteger(input.expectedVersion) && input.expectedVersion >= 1 && ['pending', 'quoted'].includes(input.expectedStatus),
      'quote-preimage', 'Reload the current quote before rejecting it', 422);
    const reason = typeof input.reason === 'string' ? input.reason.trim().slice(0, 1000) : '';
    const ref = db.doc(`quote_requests/${quoteId}`);
    const action = ref.collection('actions').doc(input.requestId);
    const fingerprint = digest({ uid, quoteId, reason, expectedVersion: input.expectedVersion, expectedStatus: input.expectedStatus });
    return db.runTransaction(async tx => {
      const [doc, prior] = await Promise.all([tx.get(ref), tx.get(action)]);
      const quote = doc.data();
      check(quote, 'quote-not-found', 'Quote request not found', 404);
      check([quote.buyerId, quote.sellerId].includes(uid), 'forbidden', 'Not a quote participant', 403);
      if (prior.exists) {
        check(prior.data().fingerprint === fingerprint, 'idempotency-conflict', 'Action ID already used');
        return { status: prior.data().status };
      }
      check(quote.currentVersion === input.expectedVersion && quote.status === input.expectedStatus,
        'quote-stale', 'Quote changed since it was loaded');
      const seller = uid === quote.sellerId;
      check(seller ? ['pending', 'quoted'].includes(quote.status) : quote.status === 'quoted', 'quote-state', 'Quote cannot be rejected in its current state');
      const at = now();
      tx.update(ref, {
        status: 'rejected',
        rejectedBy: uid,
        rejectedReason: reason,
        updatedAt: at,
      });
      tx.set(action, { actorUid: uid, fingerprint, status: 'rejected', createdAt: at });
      tx.set(db.doc(`notification_outbox/quote_${quoteId}_${input.requestId}`), {
        actorUid: uid,
        targetUid: seller ? quote.buyerId : quote.sellerId,
        type: 'quote',
        action: 'quote_rejected',
        quoteId,
        status: 'pending',
        createdAt: FieldValue.serverTimestamp(),
      });
      return { status: 'rejected' };
    });
  }

  async function orderStatus(uid, orderId, input) {
    await account(uid); id(orderId); id(input.requestId);
    const ref = db.doc(`orders/${orderId}`), action = ref.collection('actions').doc(input.requestId);
    const fingerprint = digest({ uid, status: input.status,
      ...(input.expectedTimelineLength != null ? {expectedTimelineLength: input.expectedTimelineLength} : {}) });
    return db.runTransaction(async tx => {
      const doc = await tx.get(ref), prior = await tx.get(action), o = doc.data();
      check(o && [o.buyerId, o.sellerId].includes(uid), 'forbidden', 'Not an order participant', 403);
      check(active((await tx.get(db.doc(`users/${uid}`))).data()), 'account-disabled', 'Account unavailable', 403);
      if (prior.exists) { check(prior.data().fingerprint === fingerprint, 'idempotency-conflict', 'Action ID already used'); return { status: prior.data().status }; }
      const timeline = o.shipmentTimeline ?? [];
      check(Array.isArray(timeline), 'legacy-order', 'Order history requires reconciliation');
      check(input.expectedTimelineLength == null ||
        (Number.isSafeInteger(input.expectedTimelineLength) && input.expectedTimelineLength >= 0 &&
          (o.status === input.status || timeline.length === input.expectedTimelineLength)),
        'order-version', 'Order history changed since it was loaded');
      check(input.expectedUpdatedAt == null ||
        (Number.isSafeInteger(input.expectedUpdatedAt) && input.expectedUpdatedAt >= 0 &&
          (o.status === input.status || o.updatedAt === input.expectedUpdatedAt)),
        'order-version', 'Order changed since it was loaded');
      check(transition(o.status, input.status, { buyer: uid === o.buyerId, seller: uid === o.sellerId, pickup: o.shippingMethod === 'farm_pickup' }), 'transition', 'Invalid order transition');
      const receiptPath = reservationReceiptPath(o);
      check(receiptPath, 'legacy-order', 'Original checkout identity requires reconciliation');
      const receipt = (await tx.get(db.doc(receiptPath))).data();
      const evidence = reservationEvidence(o, orderId, receipt, now());
      check(evidence.accepted, 'legacy-order', `Reservation evidence rejected: ${evidence.reason}`);
      const writes = [];
      if (['cancelled', 'returned'].includes(input.status) && o.inventoryState === 'reserved') {
        for (const pid of new Set(o.items.map(x => x.productId))) {
          const pref = db.doc(`products/${id(pid)}`), p = (await tx.get(pref)).data();
          check(p?.sellerId === o.sellerId, 'inventory', 'Reserved product requires reconciliation');
          writes.push([pref, reserve(p, o.items.filter(x => x.productId === pid), true).update]);
        }
      }
      for (const [pref, update] of writes) tx.update(pref, update);
      if (o.status !== input.status) {
        const at = now();
        tx.update(ref, { status: input.status, updatedAt: at, ...(['cancelled', 'returned'].includes(input.status) ? { inventoryReserved: false, inventoryState: 'released' } : {}),
          shipmentTimeline: [...timeline, { status: input.status, description: 'Cập nhật đơn hàng', actor: uid === o.sellerId ? 'Người bán' : 'Người mua', timestamp: at }] });
      }
      tx.set(action, { actorUid: uid, fingerprint, status: input.status, createdAt: now() });
      if (o.status !== input.status) tx.set(db.doc(`notification_outbox/order_${orderId}_${input.requestId}`), { actorUid: uid, targetUid: uid === o.buyerId ? o.sellerId : o.buyerId, type: 'order', orderId, status: 'pending', createdAt: FieldValue.serverTimestamp() });
      return { status: input.status };
    });
  }

  async function processEvents(options) {
    const scope = scopedDelivery(options), dryRun = scope?.dryRun === true;
    let firestoreEvents;
    if (scope) {
      const selected = await Promise.all(scope.selection.filter(x => x.collection !== 'chat_delivery_events').map(x => db.doc(`${x.collection}/${x.id}`).get()));
      firestoreEvents = selected.filter(x => x.exists && x.data()?.status === 'pending');
    } else {
      const events = await db.collection('social_events').where('status', '==', 'pending').limit(100).get();
      const orderEvents = await db.collection('notification_outbox').where('status', '==', 'pending').limit(100).get();
      firestoreEvents = [...events.docs, ...orderEvents.docs];
    }
    let delivered = 0, failed = 0, skipped = 0, planned = 0;
    for (const event of firestoreEvents) {
      const e = event.data();
      const key = `firestore:${event.ref.path}`;
      const context = { collection: event.ref.parent.id, eventId: event.id, type: typeof e.type === 'string' ? e.type : 'unknown', operation: 'notification_delivery' };
      if (scope && !scope.allows(e.actorUid, e.targetUid)) { skipped++; continue; }
      if (!dryRun && !canAttempt(key)) { skipped++; continue; }
      try {
        const payload = eventPayload(context.collection, e, '');
        const [actor, target] = await Promise.all([db.doc(`profiles/${id(e.actorUid)}`).get(), db.doc(`users/${id(e.targetUid)}`).get()]);
        if (!active(target.data())) { skipped++; if (!dryRun) clearFailure(key); continue; }
        payload.fromUsername = actor.data()?.username ?? '';
        await deliverNotification(rtdb, context.collection, event.id, e.targetUid, payload, dryRun);
        if (dryRun) { planned++; continue; }
        await event.ref.update({ status: 'delivered', deliveredAt: FieldValue.serverTimestamp() });
        clearFailure(key); delivered++;
      } catch (error) { failed++; if (!dryRun) scheduleFailure(key, context, error); else log({ event: 'outbox.dry_run_invalid', ...context, error: errorInfo(error) }); }
    }
    let chatEvents;
    if (scope) {
      const selected = await Promise.all(scope.selection.filter(x => x.collection === 'chat_delivery_events').map(async x => [x.id, (await rtdb.ref(`chat_delivery_events/${x.id}`).get()).val()]));
      chatEvents = selected.filter(([,e]) => e?.status === 'pending');
    } else {
      const pending = await rtdb.ref('chat_delivery_events').orderByChild('status').equalTo('pending').limitToFirst(100).get();
      chatEvents = Object.entries(pending.val() ?? {});
    }
    for (const [eventId, e] of chatEvents) {
      const key = `rtdb:chat_delivery_events/${eventId}`;
      const context = { collection: 'chat_delivery_events', eventId, type: 'chat', operation: 'chat_notification_delivery' };
      if (scope && !scope.allowsActor(e.actorUid)) { skipped++; continue; }
      if (!dryRun && !canAttempt(key)) { skipped++; continue; }
      try {
        check(typeof e.roomId === 'string' && /^[A-Za-z0-9_-]{1,300}$/.test(e.roomId), 'event-room', 'Invalid event room');
        id(e.messageId); id(e.actorUid);
        const [message, membership] = await Promise.all([rtdb.ref(`Chats/${e.roomId}/${e.messageId}`).get(), rtdb.ref(`ChatMembers/${e.roomId}`).get()]);
        const m = message.val(), room = membership.val();
        // A scoped run must never acknowledge or invalidate an event before
        // its actual recipient is confirmed to be in the approved account set.
        if (scope && !scope.allows(e.actorUid, m?.receiverId)) { skipped++; continue; }
        if (!m || room?.verified !== true || room.schemaVersion !== 2 || room.active !== true || e.messageId !== eventId || m.senderId === m.receiverId || m.senderId !== e.actorUid || ![room.first, room.second].includes(m.senderId) || ![room.first, room.second].includes(m.receiverId) || !Number.isFinite(m.timestamp)) {
          log({ event: 'outbox.permanent_invalid', ...context, reason: 'chat_schema_or_membership' });
          if (!dryRun) { await rtdb.ref(`chat_delivery_events/${eventId}`).update({ status: 'invalid' }); clearFailure(key); } else failed++;
          continue;
        }
        if (scope && !scope.allows(m.senderId, m.receiverId)) { skipped++; continue; }
        const actor = (await db.doc(`profiles/${id(m.senderId)}`).get()).data();
        const target = (await db.doc(`users/${id(m.receiverId)}`).get()).data();
        if (!active(target)) { skipped++; if (!dryRun) clearFailure(key); continue; }
        await deliverNotification(rtdb, 'chat_delivery_events', eventId, m.receiverId, { fromUid: m.senderId, fromUsername: actor?.username ?? '', action: '3', timestamp: m.timestamp, roomId: e.roomId, isRead: false }, dryRun);
        if (dryRun) { planned++; continue; }
        await rtdb.ref(`chat_delivery_events/${eventId}`).update({ status: 'delivered' });
        clearFailure(key); delivered++;
      } catch (error) { failed++; if (!dryRun) scheduleFailure(key, context, error); else log({ event: 'outbox.dry_run_invalid', ...context, error: errorInfo(error) }); }
    }
    return { scanned: firestoreEvents.length + chatEvents.length, delivered, failed, skipped, planned };
  }
  return { methodShippingScopesContract: 2, quoteActionContract: 1, account, session, chatReceipt, chatAccessState, orderProcessingState, checkout, previewCheckout: (uid, input) => checkout(uid, input, undefined, true), rejectQuote, orderStatus, processEvents };
}
module.exports = { createService };
