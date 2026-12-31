const {test}=require('node:test'),assert=require('node:assert/strict'),crypto=require('node:crypto');
const {assertPlan,assertSnapshot,exact}=require('../../../scripts/apply_vifarm_approved_cleanup.cjs');
const {typed}=require('../../../scripts/firebase/inspect_vifarm_clean_release_readonly.cjs');
const plan=require('../../../.tooling/chrome-acceptance/clean-release-processing-package.json');
test('approved cleanup permits only twelve exact deletes, excluding the conditional review',()=>{
 const ops=assertPlan(plan);assert.equal(ops.length,7);assert.equal(ops.flatMap(o=>o.paths).length,12);assert.equal(exact.length,12);
 assert.ok(ops.every(o=>o.kind==='delete-independent-objects'));
});
test('changing approved IDs, content or operation budget is refused before network access',()=>{
 for(const mutate of [p=>p.operations[0].paths.push('users/unapproved'),p=>p.totals.totalFirestoreDocumentWrites++,p=>p.operations[0].preimages[0].snapshotSha256='0'.repeat(64)]){
  const copy=structuredClone(plan);mutate(copy);assert.throws(()=>assertPlan(copy));
 }
});
test('missing documents, changed fields/owners and nanosecond versions stop deletion',()=>{
 class Timestamp{constructor(seconds,nanoseconds){this.seconds=seconds;this.nanoseconds=nanoseconds;}}
 const snap={exists:true,ref:{path:'scope/object'},data:()=>({ownerId:'owner',name:'value'}),updateTime:new Timestamp(1,2)};
 const expected={snapshotSha256:crypto.createHash('sha256').update(JSON.stringify(typed(snap.data()))).digest('hex'),versionStamp:typed(snap.updateTime)};
 assertSnapshot(snap,expected);
 assert.throws(()=>assertSnapshot({...snap,exists:false},expected));
 assert.throws(()=>assertSnapshot({...snap,data:()=>({ownerId:'other',name:'value'})},expected));
 assert.throws(()=>assertSnapshot({...snap,updateTime:new Timestamp(1,3)},expected));
});
