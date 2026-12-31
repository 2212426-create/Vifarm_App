'use strict';
const crypto = require('node:crypto');
class ContractError extends Error {
  constructor(code, message, status = 409) { super(message); this.code = code; this.status = status; }
}
const requireValue = (ok, code, message, status) => { if (!ok) throw new ContractError(code, message, status); };
function id(value) {
  requireValue(typeof value === 'string' && /^[A-Za-z0-9_-]{1,128}$/.test(value), 'invalid-id', 'Invalid identifier', 400);
  return value;
}
function active(user) { return !!user && ['active', 'warned'].includes(user.status ?? 'active') && (user.lifecycleState ?? 'active') === 'active'; }
function digest(data) {
  const stable = x => Array.isArray(x) ? x.map(stable) : x && typeof x === 'object' ? Object.fromEntries(Object.keys(x).sort().map(k => [k, stable(x[k])])) : x;
  return crypto.createHash('sha256').update(JSON.stringify(stable(data)) ?? 'undefined').digest('hex');
}
function reserve(product, rows, restore = false) {
  requireValue(Array.isArray(product.variants ?? []), 'legacy-inventory', 'Variant identifiers require reconciliation');
  const variants = (product.variants ?? []).map(v => ({ ...v }));
  requireValue(new Set(variants.map(v => v.variantId)).size === variants.length && variants.every(v => typeof v.variantId === 'string' && v.variantId), 'legacy-inventory', 'Variant identifiers require reconciliation');
  let stock = product.stock;
  requireValue(Number.isFinite(stock) && stock >= 0, 'legacy-inventory', 'Missing canonical stock');
  const items = [];
  for (const row of rows) {
    const q = row.quantity;
    const variant = variants.find(v => v.variantId === row.variantId);
    requireValue(Number.isFinite(q) && q > 0 && q <= 1e9, 'quantity', 'Invalid quantity');
    requireValue(variants.length ? !!variant : !row.variantId, 'variant', 'Variant no longer available');
    const step = product.quantityStep;
    const min = product.minOrderQuantity;
    if (!restore) {
      requireValue(Number.isFinite(step) && step > 0 && Number.isFinite(min) && min > 0, 'legacy-quantity', 'Missing quantity policy');
      const increments = (q - min) / step;
      requireValue(q >= min && Number.isFinite(increments) && Math.abs(increments - Math.round(increments)) <= 1e-6 && (product.isDecimalAllowed === true || Number.isInteger(q)), 'quantity', 'Quantity violates minimum or step');
    }
    const source = variant ?? { stock };
    requireValue(Number.isFinite(source.stock) && source.stock >= 0, 'legacy-inventory', 'Missing variant stock');
    source.stock += restore ? q : -q;
    requireValue(source.stock >= -1e-8, 'out-of-stock', 'Not enough stock');
    source.stock = Math.max(0, source.stock);
    if (!variant) stock = source.stock;
    const price = row.quotePrice ?? variant?.price ?? product.listedPrice;
    if (!restore) requireValue(Number.isSafeInteger(price) && price > 0, 'price', 'Missing canonical price');
    const itemTotal = Math.round(price * q);
    if (!restore) requireValue(Number.isSafeInteger(itemTotal) && itemTotal > 0, 'price', 'Line total must be positive and within the supported monetary range', 422);
    items.push({ productId: row.productId, productName: product.name, productImage: product.images?.[0] ?? '', variantId: row.variantId ?? null, variantName: variant?.name ?? null, unit: product.unit, price, quantity: q, itemTotal });
  }
  return { update: { stock, ...(variants.length ? { variants } : {}) }, items };
}
function transition(from, to, { buyer = false, seller = false, pickup = false }) {
  if (!buyer && !seller) return false;
  if (from === to) return true;
  if (to === 'cancelled') return ['pending_seller_confirmation', 'pending_buyer_confirmation', 'confirmed', 'preparing', 'ready_for_pickup'].includes(from);
  if (to === 'completed') return buyer && from === 'delivered';
  if (to === 'return_requested') return ['shipping', 'delivered', 'delivery_failed'].includes(from);
  if (!seller) return false;
  if (from === 'return_requested' && to === 'returned') return true;
  if (from === 'pending_seller_confirmation' && to === 'confirmed') return true;
  if (from === 'confirmed' && to === 'preparing') return true;
  return pickup ? (from === 'preparing' && to === 'ready_for_pickup') || (from === 'ready_for_pickup' && to === 'delivered') :
    (['confirmed', 'preparing', 'delivery_failed'].includes(from) && to === 'shipping') || (from === 'shipping' && ['delivered', 'delivery_failed'].includes(to));
}
module.exports = { ContractError, requireValue, id, active, digest, reserve, transition };
