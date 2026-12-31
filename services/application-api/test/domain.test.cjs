const { test } = require('node:test');
const assert = require('node:assert/strict');
const { reserve, transition, digest, active, id } = require('../src/domain.cjs');
const p = { name: 'Emulator product', unit: 'kg', listedPrice: 10000, stock: 3, minOrderQuantity: 0.5, quantityStep: 0.5, isDecimalAllowed: true };
test('canonical stock, fractional quantity, oversell and restore', () => {
  assert.equal(reserve(p, [{ productId: 'p', quantity: 1.5 }]).update.stock, 1.5);
  assert.throws(() => reserve(p, [{ quantity: 4 }]));
  assert.throws(() => reserve(p, [{ quantity: 0.7 }]));
  assert.throws(() => reserve({ ...p, stock: undefined }, [{ quantity: 1 }]));
  assert.equal(reserve(p, [{ quantity: 1 }], true).update.stock, 4);
});
test('stock reservations across repeated variant lines never oversell', () => {
  const product = { ...p, variants: [{ variantId: 'v', name: 'v', price: 1000, stock: 1 }] };
  assert.throws(() => reserve(product, [{ variantId: 'v', quantity: 1 }, { variantId: 'v', quantity: 1 }]));
  assert.throws(() => reserve(product, [{ quantity: 1 }]));
});

test('fractional checkout lines cannot silently round to free or unsafe totals', () => {
  const fractional = { ...p, listedPrice: 1, minOrderQuantity: 0.1, quantityStep: 0.1 };
  assert.throws(() => reserve(fractional, [{ productId: 'p', quantity: 0.1 }]), error => error.code === 'price');
  assert.throws(() => reserve({ ...p, listedPrice: Number.MAX_SAFE_INTEGER }, [{ productId: 'p', quantity: 2 }]), error => error.code === 'price');
  assert.equal(reserve(fractional, [{ productId: 'p', quantity: 0.5 }]).items[0].itemTotal, 1);
});

test('malformed legacy variants produce a reconciliation error, not a TypeError', () => {
  for (const variants of [{}, 'legacy-value', 3]) {
    assert.throws(() => reserve({ ...p, variants }, [{ productId: 'p', quantity: 1 }]),
      error => error.code === 'legacy-inventory');
  }
});

test('restock keeps the original quantity even if current prices are unavailable', () => {
  const withoutPrice = { ...p, listedPrice: undefined };
  assert.equal(reserve(withoutPrice, [{ productId: 'p', quantity: 0.5 }], true).update.stock, 3.5);
});

test('quantity increments start at the minimum selected by the Flutter product picker', () => {
  const product = { ...p, minOrderQuantity: 0.3, quantityStep: 0.2 };
  for (const quantity of [0.3, 0.5, 0.7, 0.3 + 3 * 0.2]) {
    assert.equal(reserve(product, [{ quantity }]).items[0].quantity, quantity);
  }
  for (const quantity of [0.2, 0.4, 0.6]) {
    assert.throws(() => reserve(product, [{ quantity }]), error => error.code === 'quantity');
  }
});
test('order participants and terminal transitions', () => {
  assert.equal(transition('delivered', 'completed', { buyer: true }), true);
  assert.equal(transition('delivered', 'completed', { seller: true }), false);
  assert.equal(transition('completed', 'cancelled', { buyer: true }), false);
  assert.equal(transition('confirmed', 'shipping', { buyer: true }), false);
  assert.equal(transition('preparing', 'ready_for_pickup', { seller: true, pickup: true }), true);
  assert.equal(transition('shipping', 'delivered', {}), false);
});
test('stable idempotency payload, identifiers and active lifecycle', () => {
  assert.equal(digest({ a: 1, b: 2 }), digest({ b: 2, a: 1 }));
  assert.notEqual(digest({ a: 1 }), digest({ a: 2 }));
  assert.throws(() => id('../outside'));
  assert.equal(active({ status: 'banned' }), false);
  assert.equal(active({ status: 'active', lifecycleState: 'deleted' }), false);
});
