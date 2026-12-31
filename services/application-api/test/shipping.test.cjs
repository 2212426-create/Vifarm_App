'use strict';
const { test } = require('node:test');
const assert = require('node:assert/strict');
const { regionAllowed } = require('../src/shipping.cjs');
const fixtures = require('../../../test-fixtures/shipping-regions.json');
for (const [i, row] of fixtures.entries()) test(`Dart/Node region contract fixture ${i}`, () => {
  assert.equal(regionAllowed({coverageVersion:2,provinces:[]}, {id:'standard',provinces:[row.area]},row.province),row.allowed);
});
test('V1 preserves shared scope and V2 forbids global local delivery', () => {
  assert.equal(regionAllowed({provinces:['Lâm Đồng']},{id:'standard'},'Hải Phòng'),false);
  assert.equal(regionAllowed({provinces:['*']},{id:'local_express'},'Hải Phòng'),true, 'legacy is unchanged, not silently migrated');
  for (const id of ['local_express','seller_delivery']) {
    assert.throws(()=>regionAllowed({coverageVersion:2,provinces:[]},{id,provinces:['*']},'Hải Phòng'),e=>e.code==='shipping');
  }
  assert.equal(regionAllowed({coverageVersion:2,provinces:[],pickupAddress:'Fixture'}, {id:'farm_pickup'}, null), true);
  assert.equal(regionAllowed({coverageVersion:2,provinces:[],pickupAddress:''}, {id:'farm_pickup'}, 'Lâm Đồng'), false);
  assert.throws(()=>regionAllowed({coverageVersion:2,provinces:['*']},{id:'standard',provinces:['*']},'Hải Phòng'), e=>e.code==='shipping');
});
