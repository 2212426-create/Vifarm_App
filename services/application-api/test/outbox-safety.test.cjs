'use strict';
const {test}=require('node:test');
const assert=require('node:assert/strict');
const {createService}=require('../src/service.cjs');

function harness(events) {
  const records=new Map([
    ['profiles/actor',{username:'Actor'}],['users/actor',{status:'active'}],
    ['users/target',{status:'active'}],['users/outside',{status:'active'}],
    ...events.map(e=>[e.collection+'/'+e.id,{actorUid:'actor',targetUid:'target',createdAt:1000,status:'pending',...e.data}]),
  ]);
  const values=new Map(),reads=[],writes=[],logs=[];
  let failAck=false;
  const doc=key=>({path:key,id:key.split('/').at(-1),parent:{id:key.split('/')[0]},
    get:async()=>{reads.push(key);return {exists:records.has(key),id:key.split('/').at(-1),ref:doc(key),data:()=>records.get(key)};},
    update:async patch=>{if(failAck){failAck=false;throw Object.assign(Error('isolated ack outage'),{code:'unavailable'});}writes.push(key);records.set(key,{...records.get(key),...patch});},
  });
  const db={doc,collection(name){
    return {where(){return {limit(){return {get:async()=>({docs:await Promise.all(
      [...records].filter(([k,v])=>k.startsWith(name+'/')&&v.status==='pending').map(([k])=>doc(k).get())
    )})};}};}};
  }};
  const rt={ref:key=>({get:async()=>{reads.push(key);return {val:()=>values.get(key)??null};},
    transaction:async fn=>{const next=fn(values.get(key)??null);if(next!==undefined){values.set(key,next);writes.push(key);}return {committed:next!==undefined};},
    update:async patch=>{values.set(key,{...values.get(key),...patch});writes.push(key);},
    orderByChild:()=>({equalTo:()=>({limitToFirst:()=>({get:async()=>({val:()=>null})})})}),
  })};
  const make=()=>createService({db,rtdb:rt,auth:{},now:()=>1000,FieldValue:{serverTimestamp:()=>1000},log:e=>logs.push(e)});
  return {records,values,reads,writes,logs,make,failAck:()=>{failAck=true;}};
}
const social={collection:'social_events',id:'same',data:{type:'follow'}};
const order={collection:'notification_outbox',id:'same',data:{type:'order',orderId:'order1'}};
const scope=(selection,dryRun=true)=>({selection,allowedActorUids:['actor'],allowedRecipientUids:['target'],dryRun});

test('different event collections with the same ID create distinct notifications',async()=>{
  const h=harness([social,order]);const result=await h.make().processEvents();
  assert.equal(result.delivered,2);
  const notices=[...h.values].filter(([k])=>k.startsWith('Notifications/target/'));
  assert.equal(notices.length,2);
  assert.deepEqual(notices.map(([,v])=>v.action).sort(),['0','order']);
});
test('social event cannot spoof an order action or use the trusted-order event type',async()=>{
  const h=harness([{...social,data:{type:'follow',action:'order',orderId:'forged'}},{...social,id:'forged_type',data:{type:'order',orderId:'forged'}}]);
  const result=await h.make().processEvents();
  assert.equal(result.delivered,0);assert.equal(h.values.size,0);
});
test('legacy committed notification is reused on ACK retry without resetting isRead',async()=>{
  const h=harness([social]);
  const old={fromUid:'actor',fromUsername:'Old name',action:'0',timestamp:900,isRead:true};
  h.values.set('Notifications/target/same',old);
  await h.make().processEvents();
  assert.equal(h.values.size,1);assert.deepEqual(h.values.get('Notifications/target/same'),old);
  assert.equal(h.records.get('social_events/same').status,'delivered');
});
test('explicit scope dry run performs no writes and does not inspect unselected recipients',async()=>{
  const h=harness([social,{...order,id:'outside_event',data:{type:'order',orderId:'other',targetUid:'outside'}}]);
  const result=await h.make().processEvents(scope([{collection:'social_events',id:'same'}]));
  assert.equal(result.planned,1);assert.equal(result.delivered,0);assert.equal(h.writes.length,0);
  assert.equal(h.reads.includes('users/outside'),false);
});
test('scope refuses incomplete selections and skips an event whose recipient is outside approval',async()=>{
  const h=harness([{...social,data:{type:'follow',targetUid:'outside'}}]);
  await assert.rejects(()=>h.make().processEvents({dryRun:false}));
  const result=await h.make().processEvents(scope([{collection:'social_events',id:'same'}],false));
  assert.equal(result.delivered,0);assert.equal(h.writes.length,0);
  assert.equal(h.reads.includes('users/outside'),false);
});
test('restart after notification commit and failed event ACK does not duplicate or reset read state',async()=>{
  const h=harness([order]);h.failAck();
  assert.equal((await h.make().processEvents()).failed,1);
  const notice=[...h.values].find(([k])=>k.startsWith('Notifications/target/'));
  notice[1].isRead=true;
  await h.make().processEvents();
  assert.equal([...h.values.keys()].filter(k=>k.startsWith('Notifications/target/')).length,1);
  assert.equal(h.values.get(notice[0]).isRead,true);
});
