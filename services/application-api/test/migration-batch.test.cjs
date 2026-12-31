const {test}=require('node:test');
const assert=require('node:assert/strict');
const {prepareBatch,publicSummary}=require('../src/migration-batch.cjs');
const {digest}=require('../src/domain.cjs');
const field=v=>typeof v==='string'?{stringValue:v}:typeof v==='boolean'?{booleanValue:v}:{integerValue:String(v)};
const doc=v=>({updateTime:'2026-12-18T00:00:00Z',fields:Object.fromEntries(Object.entries(v).map(([k,v])=>[k,field(v)]))});
function base(){return {projectId:'mytiktokclone-f9789',auth:{a:{disabled:false},b:{disabled:false}},collections:{users:{complete:true,documents:{a:doc({status:'active'}),b:doc({status:'active'})}},stores:{complete:true,documents:{s:doc({ownerId:'a'})}},products:{complete:true,documents:{p:doc({sellerId:'a',storeId:'missing',name:'coffee'})}}}};}
test('store correction requires complete coverage, unique owner and real Auth; before and reference retained',()=>{
  const s=base(),before=JSON.stringify(s),m=prepareBatch(s),p=m.patches.find(p=>p.path==='products/p');
  assert.equal(JSON.stringify(s),before);assert.equal(p.after.storeId.stringValue,'s');assert.equal(p.before.storeId.value.stringValue,'missing');assert.equal(p.references[0].hash,digest(s.collections.stores.documents.s.fields));
  for(const change of [s=>s.collections.stores.complete=false,s=>s.auth.a.disabled=true,s=>s.collections.stores.documents.s2=doc({ownerId:'a'})]){const s=base();change(s);assert.equal(prepareBatch(s).patches.find(p=>p.path==='products/p')?.after.storeId,undefined);}
});
test('video publication and receipt/stock are never inferred; fractional report timestamp is blocked from conversion',()=>{
  const s=base();s.collections.videos={documents:{v:doc({isPublic:true,createdAt:123})}};s.collections.orders={documents:{o:doc({buyerId:'b',status:'cancelled',inventoryReserved:true})}};s.collections.reports={documents:{r:doc({timestamp:123.5})}};
  const m=prepareBatch(s);assert.equal(m.patches.some(p=>p.path.startsWith('orders/')),false);assert.equal(m.patches.find(p=>p.path==='reports/r'),undefined);
  assert.ok(m.blocked.some(b=>b.reason==='no-authentic-checkout-receipt-for-this-order'));assert.ok(m.blocked.some(b=>b.reason==='public-gate-conflict-needs-moderation-review'));
  assert.ok(m.patches.every(p=>!['status','isPublic','mediaState','timestamp','stock'].some(f=>Object.hasOwn(p.after,f))));
});
function chat(){const s=base();s.rtdb={controls:{chatSecurityEpoch:'epoch-1'},members:{a_b:{first:'a',second:'b'}},roomProofs:{a_b:{complete:true,messageCount:2,onlyPair:true,bothPreviewsMatch:true,transcriptHash:'digest',previewHashes:['a','b'],previewPatches:[{path:'ChatList/a/b',preimageHash:'digest',before:{roomId:{exists:false}},after:{roomId:'a_b'}}]}}};return s;}
test('membership requires all transcript, Auth and preview evidence; leases remain inactive',()=>{
 const s=chat(),m=prepareBatch(s),p=m.patches.find(p=>p.path==='ChatMembers/a_b');assert.equal(p.after.active,false);assert.equal(p.after.expiresAtMs,0);assert.equal(p.after.securityEpoch,'epoch-1');assert.deepEqual(p.rollback.restore,s.rtdb.members.a_b);
 const preview=m.patches.find(p=>p.path==='ChatList/a/b');assert.deepEqual(Object.keys(preview.after),['roomId']);assert.deepEqual(preview.rollback.restore,{roomId:{exists:false}});
 for(const f of ['complete','onlyPair','bothPreviewsMatch']){const s=chat();s.rtdb.roomProofs.a_b[f]=false;assert.equal(prepareBatch(s).patches.some(p=>p.path.startsWith('Chat')),false);}
 const again=structuredClone(s);again.rtdb.members.a_b=p.after;assert.equal(prepareBatch(again).patches.some(p=>p.path.startsWith('Chat')),false);
});
test('summary aliases identities and excludes raw field values and private evidence',()=>{
 const m=prepareBatch(chat()),s=JSON.stringify(publicSummary(m,()=> 'anonymous'));assert.equal(s.includes('ChatMembers/'),false);assert.equal(s.includes('epoch-1'),false);assert.equal(s.includes('coffee'),false);assert.equal(s.includes('transcriptHash'),false);assert.equal(m.productionApplyEnabled,false);
});

test('offline rehearsal preserves preimages, is idempotent, round-trips rollback and rejects changed backup',()=>{
 const {rehearseBatch}=require('../src/migration-rehearsal.cjs');
 const s=chat(),before=JSON.stringify(s),m=prepareBatch(s),r=rehearseBatch(m,s);
 assert.equal(r.passed,true);assert.equal(r.productionWrites,0);assert.equal(r.remoteConcurrencyTested,false);
 assert.ok(r.results.some(r=>r.scope==='field-projection-only'));assert.ok(r.results.every(r=>r.rollbackRoundTrip&&r.idempotent));assert.equal(JSON.stringify(s),before);
 s.collections.products.documents.p.fields.name={stringValue:'changed'};assert.throws(()=>rehearseBatch(m,s));
});

test('private backup strips credential fields recursively and group message bodies',()=>{
 const {privateDocument}=require('../src/migration-private-document.cjs');
 const raw={name:'private/path',updateTime:'server-time',fields:{password:{stringValue:'never-save'},nested:{mapValue:{fields:{refreshToken:{stringValue:'never-save'},ok:{integerValue:'3'}}}},message:{stringValue:'private-message'},senderId:{stringValue:'a'}}};
 const sanitized=privateDocument(raw,true),text=JSON.stringify(sanitized);
 assert.equal(text.includes('never-save'),false);assert.equal(text.includes('private-message'),false);assert.equal(sanitized.fields.senderId.stringValue,'a');assert.equal(sanitized.updateTime,'server-time');assert.equal(raw.fields.password.stringValue,'never-save');
 assert.equal(privateDocument(raw).fields.nested.mapValue.fields.ok.integerValue,'3');
});


test('group ownership audit keeps original creator separate from current member-owner without a migration patch',()=>{
 const make=data=>({fields:Object.fromEntries(Object.entries(data).map(([k,v])=>[k,Array.isArray(v)?{arrayValue:{values:v.map(x=>({stringValue:x}))}}:field(v)]))});
 const snapshot={projectId:'mytiktokclone-f9789',auth:{a:{disabled:false},b:{disabled:false}},collections:{users:{complete:true,documents:{a:doc({status:'active'}),b:doc({status:'active'})}},chats:{documents:{g:make({createdBy:'a',ownerId:'b',ownershipRevision:1,memberIds:['b']})}}}};
 const result=prepareBatch(snapshot);
 assert.equal(result.blocked.some(x=>x.path==='chats/g'),false);
 assert.equal(result.patches.some(x=>x.path==='chats/g'),false);
 const legacy=structuredClone(snapshot);legacy.collections.chats.documents.g=make({createdBy:'a',memberIds:['a','b']});
 assert.equal(prepareBatch(legacy).blocked.some(x=>x.path==='chats/g'),false);
 const malformed=structuredClone(snapshot);malformed.collections.chats.documents.g.fields.ownerId={stringValue:'outsider'};
 assert.equal(prepareBatch(malformed).blocked.some(x=>x.path==='chats/g'),true);
});

test('group ownership audit metadata preserves creator owner and revision independently',()=>{
 const {privateDocument}=require('../src/migration-private-document.cjs');
 const input={fields:{createdBy:{stringValue:'a'},ownerId:{stringValue:'b'},ownershipRevision:{integerValue:'3'},message:{stringValue:'excluded'}}};
 const result=privateDocument(input,true);
 assert.deepEqual(result.fields,{createdBy:{stringValue:'a'},ownerId:{stringValue:'b'},ownershipRevision:{integerValue:'3'}});
 assert.equal(result.contentExcluded,true);
});
