const {test}=require('node:test');
const assert=require('node:assert/strict');
const {createService}=require('../src/service.cjs');
const {validChatEpoch,reportTime,recentReports}=require('../src/legacy-contracts.cjs');
const {createReadOnlyFirestore}=require('../src/inventory-firestore-rest.cjs');
test('chat preserves opaque string epochs; numeric/string epochs are never coerced',async()=>{
  assert.ok(validChatEpoch('security_epoch_v1'));assert.ok(validChatEpoch(1));
  for(const e of ['',null,{},NaN,Infinity,-1,'unsafe/epoch'])assert.ok(!validChatEpoch(e));
  for(const epoch of [2,'epoch_2']) {
    const writes={};
    const rtdb={ref:p=>({get:async()=>({val:()=>p==='security_controls'?{chatMembershipReady:true,chatSecurityEpoch:epoch}:{first:'alice',second:'bob',verified:true,schemaVersion:2}}),transaction:async fn=>{writes[p]=fn({sequence:'bad_legacy_value'});},update:async data=>Object.assign(writes,data)})};
    const db={doc:()=>({get:async()=>({data:()=>({status:'active'})})})};
    const service=createService({db,rtdb,auth:{getUser:async()=>({disabled:false,tokensValidAfterTime:new Date(0).toISOString()})},FieldValue:{},now:()=>1000});
    await service.session('alice',{auth_time:10},'bob');
    assert.equal(writes['ChatMembers/alice_bob'].securityEpoch,epoch);
    assert.equal(writes['account_access/alice'].securityEpoch,epoch);
    assert.equal(writes['account_access/alice'].sequence,1);
    assert.equal(writes['account_access/alice'].expiresAtMs,56000);
  }
});
test('latest reports include actual legacy timestamp records, dedupe and remain bounded',async()=>{
  const docs=[{id:'old',data:()=>({timestamp:100})},{id:'new',data:()=>({createdAt:200})},{id:'both',data:()=>({timestamp:300,createdAt:300})}];
  const calls=[];
  const db={collection:name=>({orderBy:(field,order)=>({limit:n=>({get:async()=>{calls.push({name,field,order,n});return {docs:docs.filter(d=>d.data()[field])};}})})})};
  assert.deepEqual((await recentReports(db)).map(d=>d.id),['both','new','old']);
  assert.equal(reportTime({}),null);assert.equal(reportTime({timestamp:{toMillis:()=>123}}),123);
  assert.equal(calls.length,2);assert.ok(calls.every(c=>c.n===5));
});
test('Firestore inventory REST adapter handles real wire types, read aggregations and missing relations',async()=>{
  const calls=[];
  const db=createReadOnlyFirestore('mytiktokclone-f9789',async(url,body)=>{
    calls.push({url,body});
    if(url.endsWith(':listCollectionIds'))return {collectionIds:['users','videos']};
    if(url.endsWith(':runAggregationQuery'))return [{result:{aggregateFields:{count:{integerValue:'34'}}}}];
    if(url.includes('/missing'))throw Object.assign(Error('missing'),{status:404});
    if(url.includes('pageSize='))return {documents:[{name:'projects/p/databases/(default)/documents/users/a',fields:{createdAt:{timestampValue:'2026-01-01T00:00:00Z'},items:{arrayValue:{values:[{mapValue:{fields:{quantity:{integerValue:'2'}}}}]}}}}]};
    throw Error('Unexpected request');
  });
  assert.deepEqual(await db.listCollections(),[{id:'users'},{id:'videos'}]);
  assert.equal((await db.collection('users').count().get()).data().count,34);
  const page=await db.collection('users').limit(30).get();
  assert.equal(page.size,1);assert.equal(page.docs[0].data().items[0].quantity,2);
  assert.equal(typeof page.docs[0].data().createdAt.toMillis(),'number');
  assert.equal((await db.doc('users/missing').get()).exists,false);
  assert.equal(calls.filter(c=>c.body).length,2);
});
