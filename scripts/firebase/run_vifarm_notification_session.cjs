'use strict';
// Operator-scoped delivery for real application activity. No global queue scan.
const fs=require('node:fs'),path=require('node:path'),assert=require('node:assert/strict');
const {createHash}=require('node:crypto'),{createRequire}=require('node:module');
const root=path.resolve(__dirname, '../..');
function scope(file){
  const raw=fs.readFileSync(file),s=JSON.parse(raw),id=x=>typeof x==='string'&&/^[A-Za-z0-9_-]{1,128}$/.test(x);
  assert.equal(s.projectId,'mytiktokclone-f9789');
  for(const key of ['actorUids','recipientUids'])assert.ok(Array.isArray(s[key])&&s[key].length>0&&s[key].length<=3&&s[key].every(id)&&new Set(s[key]).size===s[key].length);
  assert.equal(s.recipientUids.length,2);
  assert.ok(s.recipientUids.every(x=>s.actorUids.includes(x)));
  assert.ok(Number.isInteger(s.maxEvents)&&s.maxEvents>0&&s.maxEvents<=20);
  assert.ok(Number.isInteger(s.durationMinutes)&&s.durationMinutes>0&&s.durationMinutes<=60);
  assert.ok(/^[a-f0-9]{64}$/.test(s.sourceRevision));
  assert.equal(s.runnerSha256,createHash('sha256').update(fs.readFileSync(__filename)).digest('hex'),'Reviewed runner source differs');
  assert.ok(Date.parse(s.approvalExpiresAt)>Date.now(),'Scope approval expired');
  return {s,sha256:createHash('sha256').update(raw).digest('hex')};
}
async function main(){
  const args=process.argv.slice(2);
  assert.ok(args.length===1||args.length===3,'Use scope.json [--apply-approved SHA256]');
  const {s,sha256}=scope(args[0]);
  const proposal={scopeSha256:sha256,...s,globalOutbox:false,maxNotificationNodes:s.maxEvents,maxEventStatusUpdates:s.maxEvents,
    discovery:'Only selected actors in social_events/notification_outbox; new messages in the exact participant room using its existing timestamp index. Initial history is baseline only.',
    excluded:'All pre-session pending events; other recipients; legacy notifications; media, Auth, audit and Rules writes.'};
  if(args.length===1){console.log(JSON.stringify({status:'PROPOSAL_ONLY',...proposal}));return;}
  assert.equal(args[1],'--apply-approved');assert.equal(args[2],sha256,'Exact reviewed scope hash required');
  for(const key of ['FIRESTORE_EMULATOR_HOST','FIREBASE_AUTH_EMULATOR_HOST','FIREBASE_DATABASE_EMULATOR_HOST','NODE_OPTIONS','NODE_DEBUG'])assert.ok(!process.env[key],'Mixed/debug environment refused');
  const health=async()=>{const r=await fetch('http://127.0.0.1:8081/health',{signal:AbortSignal.timeout(3000)});assert.ok(r.ok);const h=await r.json();assert.equal(h.service,'vifarm-application-api');assert.equal(h.projectId,s.projectId);assert.equal(h.sourceRevision,s.sourceRevision);assert.equal(h.localRuntime,true);assert.equal(h.outboxEnabled,false);return h;};
  await health();
  const stateDir=path.join(root,'.tooling/host-runtime');fs.mkdirSync(stateDir,{recursive:true});
  const receipt=path.join(stateDir,`notification-session-${sha256}.json`);
  fs.writeFileSync(receipt,JSON.stringify({status:'RESERVED',scopeSha256:sha256,at:new Date().toISOString()}),{flag:'wx'});
  const requireApi=createRequire(path.join(root,'services/application-api/package.json'));
  const {applicationDefault,initializeApp,deleteApp}=requireApi('firebase-admin/app');
  const credential=applicationDefault();await credential.getAccessToken();
  const app=initializeApp({projectId:s.projectId,credential,databaseURL:`https://${s.projectId}-default-rtdb.firebaseio.com`},'vifarm-notification-session');
  const db=requireApi('firebase-admin/firestore').getFirestore(app),rtdb=requireApi('firebase-admin/database').getDatabase(app);
  const service=require('../../services/application-api/src/service.cjs').createService({db,rtdb,auth:requireApi('firebase-admin/auth').getAuth(app),log:()=>{}});
  const seen=new Set(),detach=[];let ready=false,accepting=true,startedAt=0,accepted=0,delivered=0,failure=null,queue=Promise.resolve(),timer;
  let endSession;const ended=new Promise(resolve=>{endSession=resolve;});
  function stop(){if(!accepting)return;accepting=false;clearTimeout(timer);for(const off of detach)off();endSession();}
  function consider(collection,id,event){
    const key=`${collection}/${id}`;
    if(!ready){seen.add(key);return;}
    if(!accepting||seen.has(key))return;
    seen.add(key);
    const at=event.createdAt?.toMillis?.()??event.createdAt;
    if(event.status!=='pending'||!s.actorUids.includes(event.actorUid)||!Number.isFinite(at)||at<startedAt||at>Date.now()+5000)return;
    if(collection!=='chat_delivery_events'&&!s.recipientUids.includes(event.targetUid))return;
    if(accepted>=s.maxEvents){stop();return;}
    accepted++;
    queue=queue.then(async()=>{
      if(failure)return;
      await health();
      const selected={selection:[{collection,id}],allowedActorUids:s.actorUids,allowedRecipientUids:s.recipientUids,dryRun:true};
      const dry=await service.processEvents(selected);
      assert.deepEqual(dry,{scanned:1,delivered:0,failed:0,skipped:0,planned:1},'Selected event needs investigation; no automatic retry');
      await health();
      const result=await service.processEvents({...selected,dryRun:false});
      assert.deepEqual(result,{scanned:1,delivered:1,failed:0,skipped:0,planned:0},'Delivery ACK incomplete; reconcile exact event before retrying');
      delivered++;console.log(JSON.stringify({status:'DELIVERED_ACK',collection,id,delivered}));
      if(delivered>=s.maxEvents)stop();
    }).catch(error=>{failure=error.message;stop();});
  }
  process.once('SIGINT',stop);process.once('SIGTERM',stop);
  try{
    let startupTimer;
    const initialized=Promise.all(['social_events','notification_outbox'].flatMap(collection=>s.actorUids.map(actor=>new Promise((resolve,reject)=>{
      let initial=true;
      const off=db.collection(collection).where('actorUid','==',actor).onSnapshot(snapshot=>{
        for(const change of snapshot.docChanges())if(change.type!=='removed')consider(collection,change.doc.id,change.doc.data());
        if(initial){initial=false;resolve();}
      },error=>{if(initial)reject(error);else{failure='Scoped event listener failed';stop();}});
      detach.push(off);
    }))));
    try{await Promise.race([initialized,new Promise((_,reject)=>{startupTimer=setTimeout(()=>reject(Error('Scoped listeners did not become ready')),15000);})]);}finally{clearTimeout(startupTimer);}
    startedAt=Date.now();
    const room=s.recipientUids.slice().sort().join('_');
    const messages=rtdb.ref(`Chats/${room}`).orderByChild('timestamp').startAt(startedAt);
    const receive=snapshot=>{const m=snapshot.val();if(!m||!s.recipientUids.includes(m.senderId)||!s.recipientUids.includes(m.receiverId))return;
      rtdb.ref(`chat_delivery_events/${snapshot.key}`).get().then(snap=>{const e=snap.val();if(e?.roomId===room&&e.messageId===snapshot.key)consider('chat_delivery_events',snapshot.key,e);}).catch(()=>{failure='Exact chat event read failed';stop();});};
    const cancel=()=>{failure='Participant room listener failed';stop();};
    messages.on('child_added',receive,cancel);detach.push(()=>messages.off('child_added',receive));
    ready=true;timer=setTimeout(stop,s.durationMinutes*60000);
    console.log(JSON.stringify({status:'READY_NEW_EVENTS_ONLY',scopeSha256:sha256,startedAt,expiresAt:startedAt+s.durationMinutes*60000,maxEvents:s.maxEvents,globalOutbox:false}));
    await ended;await queue;
  }catch(_){failure='Scoped initialization or transport failed; no automatic retry';process.exitCode=1;}finally{
    stop();await deleteApp(app);
    const result={status:failure?'STOPPED_RECONCILIATION_REQUIRED':'CLOSED',scopeSha256:sha256,accepted,delivered,reason:failure,globalOutbox:false};
    fs.writeFileSync(receipt,JSON.stringify(result,null,2));console.log(JSON.stringify(result));
  }
}
if(require.main===module)main().catch(()=>{console.error('Session not started or stopped safely. Inspect scope/reservation and exact event ACK; no automatic retry. No credentials were logged.');process.exitCode=1;});
module.exports={scope};
