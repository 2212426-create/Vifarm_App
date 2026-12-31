'use strict';
const {test}=require('node:test');const assert=require('node:assert/strict');
const {validateManifest,runSelection}=require('../../../scripts/firebase/run_vifarm_scoped_outbox.cjs');
const buyer='X1jnsQqL03NhM8J5frY1GVOwUNJ2',seller='nXddG0E0wRdufq1XFtzR08Ieyy32',room=buyer+'_'+seller,revision='a'.repeat(64),now=100000;
function harness(){
  const manifest={projectId:'mytiktokclone-f9789',createdAtMs:now-1000,expiresAtMs:now+30000,maxEvents:2,sourceRevision:revision,selection:[{collection:'chat_delivery_events',id:'test1',roomId:room,actorUid:buyer,targetUid:seller,timestamp:now}]};
  const values=new Map([
    ['chat_delivery_events/test1',{actorUid:buyer,roomId:room,messageId:'test1',createdAt:now,status:'pending'}],
    ['Chats/'+room+'/test1',{senderId:buyer,receiverId:seller,timestamp:now,type:'text',message:'[VIFARM TEST] Notification scope test'}],
  ]),reads=[],calls=[];
  const rtdb={ref:key=>({get:async()=>{reads.push(key);return {val:()=>values.get(key)??null}}})};
  const h={service:'vifarm-application-api',contractVersion:1,projectId:manifest.projectId,localRuntime:true,outboxEnabled:false,sourceRevision:revision,runtimeId:'test'};
  const service={processEvents:async scope=>{
    calls.push(scope);assert.deepEqual(scope.allowedActorUids,[buyer,seller]);assert.deepEqual(scope.allowedRecipientUids,[buyer,seller]);
    const pending=scope.selection.filter(e=>values.get('chat_delivery_events/'+e.id)?.status==='pending');
    if(scope.dryRun)return {scanned:pending.length,delivered:0,failed:0,skipped:0,planned:pending.length};
    for(const e of pending){values.get('chat_delivery_events/'+e.id).status='delivered';values.set('Notifications/'+seller+'/chat_'+e.id,{fromUid:buyer,roomId:room,action:'3',timestamp:now,isRead:false});}
    return {scanned:pending.length,delivered:pending.length,failed:0,skipped:0,planned:0};
  }};
  return {manifest,values,reads,calls,h,service,input:{manifest,rtdb,service,health:async()=>h,revision,now:()=>now}};
}
test('runner defaults to dry run and reads only exact selected event/message/notification paths',async()=>{
  const x=harness();const r=await runSelection(x.input);assert.equal(r.outcome,'DRY_RUN_PASS');assert.equal(x.calls.length,1);assert.equal(x.values.get('chat_delivery_events/test1').status,'pending');assert.ok(x.reads.every(k=>['chat_delivery_events/test1','Chats/'+room+'/test1','Notifications/'+seller+'/chat_test1'].includes(k)));
});
test('apply requires a clean dry run, verifies both writes and preserves read state on subsequent invocation',async()=>{
  const x=harness();assert.equal((await runSelection({...x.input,apply:true})).outcome,'VERIFIED');
  x.values.get('Notifications/'+seller+'/chat_test1').isRead=true;
  const count=x.calls.length;const r=await runSelection({...x.input,apply:true});assert.equal(r.outcome,'ALREADY_VERIFIED');assert.equal(r.states[0].isRead,true);assert.equal(x.calls.length,count);
});
test('runner refuses outsider, wrong room, excessive selection, expiry and missing explicit IDs',()=>{
  const x=harness();for(const edit of [m=>m.selection[0].targetUid='outsider',m=>m.selection[0].roomId='other',m=>m.maxEvents=21,m=>m.expiresAtMs=now-1,m=>m.selection=[]]){const m=structuredClone(x.manifest);edit(m);assert.throws(()=>validateManifest(m,now));}
});
test('runner refuses wrong runtime revision or globally enabled Outbox before any worker invocation',async()=>{
  for(const patch of [{outboxEnabled:true},{sourceRevision:'b'.repeat(64)},{projectId:'other'}]){const x=harness();Object.assign(x.h,patch);await assert.rejects(()=>runSelection({...x.input,apply:true}));assert.equal(x.calls.length,0);}
});
test('runner refuses a selected event whose actual actor differs, without processing another event',async()=>{
  const x=harness();x.values.get('chat_delivery_events/test1').actorUid='outsider';await assert.rejects(()=>runSelection({...x.input,apply:true}));assert.equal(x.calls.length,0);
});
test('failed dry run cannot proceed to apply',async()=>{
  const x=harness();x.service.processEvents=async scope=>{x.calls.push(scope);return {scanned:1,delivered:0,failed:1,skipped:0,planned:0}};
  await assert.rejects(()=>runSelection({...x.input,apply:true}));assert.equal(x.calls.length,1);assert.equal(x.calls[0].dryRun,true);
});
test('dry-run mutation and partial previous notification are refused before apply',async()=>{
  const x=harness();const original=x.service.processEvents;x.service.processEvents=async scope=>{const r=await original(scope);x.values.get('chat_delivery_events/test1').status='delivered';return r};
  await assert.rejects(()=>runSelection({...x.input,apply:true}));assert.equal(x.calls.length,1);
  const y=harness();y.values.set('Notifications/'+seller+'/chat_test1',{fromUid:buyer,roomId:room,action:'3',timestamp:now,isRead:true});await assert.rejects(()=>runSelection({...y.input,apply:true}));assert.equal(y.calls.length,0);
});
