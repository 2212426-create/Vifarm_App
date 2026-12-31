const {test}=require('node:test');
const assert=require('node:assert/strict');
const {plan}=require('../src/migration.cjs');
test('observed dangling store links require complete source coverage and unique matching owner',()=>{
  const input={collections:{stores:{real:{ownerId:'seller'}},products:{p:{sellerId:'seller',storeId:'nonexistent',stock:5,listedPrice:100,quantityStep:1,minOrderQuantity:1}}}};
  let result=plan(input), patch=result.patches.find(p=>p.path==='products/p');
  assert.equal(patch.changes.storeId,undefined);
  assert.ok(result.blocked.some(p=>p.reason==='store-not-in-scoped-export-completeness-unproven'));
  result=plan({...input,coverage:{storesComplete:true}});patch=result.patches.find(p=>p.path==='products/p');
  assert.equal(patch.changes.storeId,'real');assert.equal(patch.references[0].path,'stores/real');
  assert.equal(patch.changes.stock,undefined);assert.equal(patch.changes.moderationStatus,undefined);
  const duplicate=structuredClone(input);duplicate.collections.stores.second={ownerId:'seller'};
  assert.ok(plan({...duplicate,coverage:{storesComplete:true}}).blocked.some(p=>p.reason==='missing-or-ambiguous-store'));
});
