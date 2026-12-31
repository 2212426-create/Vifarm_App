'use strict';
function validChatEpoch(value) {
  return (Number.isSafeInteger(value) && value >= 0) || (typeof value === 'string' && /^[A-Za-z0-9_-]{1,128}$/.test(value));
}
function reservationReceiptPath(order) {
  const valid = value => typeof value === 'string' && /^[A-Za-z0-9_-]{1,128}$/.test(value);
  return valid(order.buyerId) && valid(order.checkoutId)
    ? `carts/${order.buyerId}/checkouts/${order.checkoutId}` : null;
}

// Accept only the reviewed legacy transaction contract, not arbitrary v2 data.
// Normalization is in memory: no new receipt, metadata backfill or stock guess.
function reservationEvidence(order, orderId, receipt, at) {
  const reject = reason => ({ accepted: false, contract: null, reason });
  const path = reservationReceiptPath(order);
  if (!path || !receipt || !Array.isArray(receipt.orderIds) || !receipt.orderIds.includes(orderId)) return reject('original-receipt-required');
  if (order.contractVersion === 1) {
    return order.receiptPath === path && receipt.contractVersion === 1
      ? { accepted: true, contract: 'current-v1', reason: null }
      : reject('current-receipt-contract-mismatch');
  }
  if (order.contractVersion !== 2) return reject('unsupported-order-contract');
  if (order.legacyReservationSource !== 'checkout_receipt_and_legacy_transaction_contract' ||
      !Number.isSafeInteger(order.createdAt) || order.createdAt <= 0 ||
      !Number.isSafeInteger(order.legacyReservationReviewedAt) ||
      order.legacyReservationReviewedAt < order.createdAt || order.legacyReservationReviewedAt > at) return reject('reviewed-reservation-required');
  if ((order.receiptPath != null && order.receiptPath !== path) ||
      orderId !== `${order.checkoutId}_${order.sellerId}` || order.buyerId === order.sellerId ||
      receipt.buyerId !== order.buyerId || receipt.createdAt !== order.createdAt ||
      ![undefined, null, 2].includes(receipt.contractVersion) ||
      receipt.orderIds.length > 100 || receipt.orderIds.some(value => typeof value !== 'string' || !/^[A-Za-z0-9_-]{1,128}$/.test(value)) ||
      receipt.orderIds.length !== new Set(receipt.orderIds).size) return reject('legacy-receipt-contract-mismatch');
  if (!['reserved', 'released'].includes(order.inventoryState) ||
      order.inventoryReserved !== (order.inventoryState === 'reserved') ||
      (order.inventoryState === 'released') !== ['cancelled', 'returned'].includes(order.status)) return reject('reservation-state-mismatch');
  if (!Array.isArray(order.items) || !order.items.length || order.items.length > 100) return reject('legacy-snapshot-invalid');
  let total = 0;
  for (const row of order.items) {
    if (!row || typeof row.productId !== 'string' || !/^[A-Za-z0-9_-]{1,128}$/.test(row.productId) ||
        typeof row.unit !== 'string' || !row.unit.trim() ||
        !Number.isFinite(row.quantity) || row.quantity <= 0 || row.quantity > 1e9 || !Number.isSafeInteger(row.price) || row.price <= 0 ||
        !Number.isSafeInteger(row.itemTotal) || row.itemTotal <= 0 || Math.round(row.price * row.quantity) !== row.itemTotal) return reject('legacy-snapshot-invalid');
    total += row.itemTotal;
  }
  if (!Number.isSafeInteger(total) || total !== order.itemTotal ||
      !Number.isSafeInteger(order.shippingFee) || order.shippingFee < 0 ||
      !Number.isSafeInteger(order.grandTotal) || total + order.shippingFee !== order.grandTotal) return reject('legacy-totals-mismatch');
  return { accepted: true, contract: 'reviewed-v2', reason: null };
}
function reportTime(data) {
  for (const value of [data.timestamp, data.createdAt]) {
    const at=value?.toMillis?.() ?? value;
    if (Number.isFinite(at) && at>0) return at;
  }
  return null;
}
async function recentReports(db) {
  // Firestore orderBy excludes documents without the ordered field.
  // Query both real legacy/current contracts, merge at most 10 docs in memory.
  const pages=await Promise.all(['timestamp','createdAt'].map(field=>db.collection('reports').orderBy(field,'desc').limit(5).get()));
  const docs=new Map(); for(const page of pages)for(const doc of page.docs)docs.set(doc.id,doc);
  return [...docs.values()].sort((a,b)=>(reportTime(b.data())??0)-(reportTime(a.data())??0)).slice(0,5);
}
module.exports={validChatEpoch,reportTime,recentReports,reservationReceiptPath,reservationEvidence};
