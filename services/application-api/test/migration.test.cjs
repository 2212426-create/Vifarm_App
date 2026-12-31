const { test } = require('node:test');
const assert = require('node:assert/strict');
const { plan } = require('../src/migration.cjs');
test('migration only derives unambiguous relationships and search terms', () => {
  const input = { collections: { stores: { s: { ownerId: 'seller', storeName: 'Vườn' } }, products: { p: { sellerId: 'seller', name: 'Cà phê' } }, orders: { old: { status: 'completed' } } } };
  const before = JSON.stringify(input), result = plan(input);
  assert.equal(JSON.stringify(input), before);
  assert.equal(result.patches.find(p => p.path === 'products/p').changes.storeId, 's');
  assert.equal(result.blocked.filter(p => p.path === 'products/p').length, 4);
  assert.equal(result.patches.some(p => p.path.startsWith('orders/')), false);
  assert.equal(result.patches.some(p => 'stock' in p.changes), false);
  assert.equal(plan({ collections: { products: { p: { sellerId: 'seller' } } } }).blocked.some(p => p.reason === 'missing-or-ambiguous-store'), true);
});
