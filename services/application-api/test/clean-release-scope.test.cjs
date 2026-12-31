const {test}=require('node:test'),assert=require('node:assert/strict');
const {scope,assertRegisteredPaths}=require('../../../scripts/firebase/clean_release_scope.cjs');
const {typed}=require('../../../scripts/firebase/inspect_vifarm_clean_release_readonly.cjs');
test('68 registered paths are locked; ordering is harmless, additions/removals are refused',()=>{
 const {paths}=scope();assertRegisteredPaths(paths.slice().reverse());assert.throws(()=>assertRegisteredPaths(paths.slice(1)));assert.throws(()=>assertRegisteredPaths([...paths,'users/unregistered']));assert.throws(()=>assertRegisteredPaths([...paths.slice(1),paths[1]]));
});
test('dependency plan only uses bounded equality predicates for registered entities',()=>{
 const plan=scope(),known=new Set([...plan.paths.map(p=>p.split('/').at(-1)),...plan.oldUsers,...plan.pair]);
 for(const q of plan.queries){assert.ok(known.has(q.value));assert.ok(['==','array-contains'].includes(q.op));assert.equal(q.limit,101);}
 for(const q of plan.rtdb){assert.ok(!q.path.startsWith('/')&&q.path.includes('/'));assert.ok([1,101].includes(q.limit));}
});
test('snapshot preconditions preserve types, absent/null, timestamps and semantic key order',()=>{
 class Timestamp{constructor(seconds,nanoseconds){this.seconds=seconds;this.nanoseconds=nanoseconds;}}
 assert.deepEqual(typed({a:1,b:null}),typed({b:null,a:1}));assert.notDeepEqual(typed({}),typed({a:null}));assert.notDeepEqual(typed(1),typed('1'));
 assert.notDeepEqual(typed(new Timestamp(1,1)),typed(new Timestamp(1,2)));assert.notDeepEqual(typed({seconds:1,nanoseconds:1}),typed(new Timestamp(1,1)));assert.notDeepEqual(typed(-0),typed(0));
 class Unknown{}assert.throws(()=>typed(new Unknown()));
});
