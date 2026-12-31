'use strict';
const { test } = require('node:test');
const assert = require('node:assert/strict');
const { createOutlineService } = require('../src/outline.cjs');

function searchService(records) {
  const db = { collection(name) {
    assert.equal(name, 'products');
    const query = (filters = [], after, limit = Infinity) => ({
      where(field, op, value) { return query([...filters, row => op === 'array-contains' ? Array.isArray(row[field]) && row[field].includes(value) : row[field] === value], after, limit); },
      orderBy(field) { assert.equal(field, '__name__'); return this; },
      startAfter(cursor) { return query(filters, cursor, limit); },
      limit(size) { return query(filters, after, size); },
      async get() {
        const docs = [...records].sort(([a], [b]) => a < b ? -1 : a > b ? 1 : 0)
          .filter(([key, row]) => (!after || key > after) && filters.every(filter => filter(row)))
          .slice(0, limit).map(([id, row]) => ({ id, data: () => row }));
        return { docs, size: docs.length };
      },
    });
    return query();
  } };
  return createOutlineService({ db, auth: {}, rtdb: {}, FieldValue: {} });
}
const product = name => ({ name, status: 'active', moderationStatus: 'approved', searchPrefixes: ['da lat', 'dau-tay', 'farm'], internalNote: 'must not leak' });

test('related products tolerate legacy missing or malformed category without an invalid Firestore query', async () => {
  for (const category of [undefined, null, '', '  ', 7, [], {}]) {
    const db = { doc: () => ({get: async () => ({data: () => ({status:'active', moderationStatus:'approved', category})})}),
      collection: () => { throw Error('An invalid category must never enter a Firestore query'); } };
    const service = createOutlineService({db, auth:{}, rtdb:{}, FieldValue:{}});
    assert.deepEqual((await service.relatedProducts('buyer', 'legacy')).products, []);
  }
});

test('API search accepts the multiword/punctuation prefixes produced by Flutter', async () => {
  const service = searchService(new Map([['p', product('Dâu tây Đà Lạt')]]));
  for (const term of ['Đà Lạt', 'Đa\u0300 La\u0323t', '  #ĐÀ   LẠT  ', 'dau-tay']) {
    const result = await service.search('buyer', term);
    assert.deepEqual(result.products.map(row => row.id), ['p'], term);
    assert.equal(result.products[0].internalNote, undefined);
  }
});

test('search cursor orders ties by document identity and never repeats a page', async () => {
  const records = new Map(Array.from({ length: 21 }, (_, i) => [`p${String(i).padStart(2, '0')}`, product('Same name')]));
  records.set('p_hidden', { ...product('Hidden'), status: 'hidden' });
  records.set('p_pending', { ...product('Pending'), moderationStatus: 'pending' });
  const service = searchService(records);
  const first = await service.search('buyer', 'farm');
  const second = await service.search('buyer', 'farm', first.nextCursor);
  assert.equal(first.products.length, 20);
  assert.deepEqual(second.products.map(row => row.id), ['p20']);
  assert.equal(second.nextCursor, null);
  assert.equal(new Set([...first.products, ...second.products].map(row => row.id)).size, 21);
  for (const term of ['', '  ', '#', 'x'.repeat(61), null]) {
    await assert.rejects(() => service.search('buyer', term), e => e.code === 'validation');
  }
  await assert.rejects(() => service.search('buyer', 'farm', '../outside'), e => e.code === 'invalid-id');
});
