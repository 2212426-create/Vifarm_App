'use strict';
// One-shot, explicit test events only. Importing this module never starts a worker.
const fs=require('node:fs'),path=require('node:path'),assert=require('node:assert/strict');
const {createRequire}=require('node:module');
const root=path.resolve(__dirname, '../..');
const requireApi=createRequire(path.join(root,'services/application-api/package.json'));
const project='mytiktokclone-f9789';
const accounts=['X1jnsQqL03NhM8J5frY1GVOwUNJ2','nXddG0E0wRdufq1XFtzR08Ieyy32'];
const room=accounts.slice().sort().join('_');
const validId=x=>typeof x==='string'&&/^[A-Za-z0-9_-]{1,128}$/.test(x);
function validateManifest(m,now=Date.now()){
  assert.equal(m.projectId,project,'Project guard');
  assert.ok(Number.isFinite(m.createdAtMs)&&m.createdAtMs<=now+5000,'Creation time guard');
  assert.ok(Number.isFinite(m.expiresAtMs)&&m.expiresAtMs>now&&m.expiresAtMs<=m.createdAtMs+3600000,'One-hour selection expiry guard');
  assert.ok(/^[a-f0-9]{64}$/.test(m.sourceRevision),'Revision required');
  assert.ok(Number.isInteger(m.maxEvents)&&m.maxEvents>0&&m.maxEvents<=20,'Event cap guard');
  assert.ok(Array.isArray(m.selection)&&m.selection.length>0&&m.selection.length<=m.maxEvents,'Explicit selection guard');
  assert.equal(new Set(m.selection.map(e=>e.id)).size,m.selection.length,'Unique event IDs required');
  for(const e of m.selection){
    assert.equal(e.collection,'chat_delivery_events','Only selected new chat events approved');
    assert.ok(validId(e.id),'Event ID guard');assert.equal(e.roomId,room,'Test conversation guard');
    assert.ok(accounts.includes(e.actorUid)&&accounts.includes(e.targetUid)&&e.actorUid!==e.targetUid,'Account allowlist guard');
    assert.ok(Number.isFinite(e.timestamp)&&e.timestamp>=m.createdAtMs-2000&&e.timestamp<=m.expiresAtMs,'New event timestamp guard');
  }
  return m;
}
async function runSelection({manifest,rtdb,service,health,revision,apply=false,now=Date.now}){
  const m=validateManifest(manifest,now());
  const checkRuntime=async()=>{const h=await health();
    assert.equal(h.service,'vifarm-application-api');assert.equal(h.contractVersion,1);
    assert.equal(h.projectId,project);assert.equal(h.localRuntime,true);assert.equal(h.outboxEnabled,false);
    assert.equal(h.sourceRevision,revision);assert.equal(h.sourceRevision,m.sourceRevision);
    return h;
  };
  const h=await checkRuntime();
  async function verify(){
    const states=[];
    // Deliberately no collection query, pending-event query or root read.
    for(const e of m.selection){
      const event=(await rtdb.ref('chat_delivery_events/'+e.id).get()).val();
      assert.ok(event&&['pending','delivered'].includes(event.status),'Selected event state guard');
      assert.equal(event.actorUid,e.actorUid);assert.equal(event.roomId,room);assert.equal(event.messageId,e.id);
      assert.equal(event.createdAt,e.timestamp);
      const msg=(await rtdb.ref('Chats/'+room+'/'+e.id).get()).val();
      assert.ok(msg&&msg.type==='text'&&typeof msg.message==='string'&&msg.message.startsWith('[VIFARM TEST] Notification scope '),'First-party test message guard');
      assert.equal(msg.senderId,e.actorUid);assert.equal(msg.receiverId,e.targetUid);assert.equal(msg.timestamp,e.timestamp);
      const note=(await rtdb.ref('Notifications/'+e.targetUid+'/chat_'+e.id).get()).val();
      if(note){assert.equal(note.fromUid,e.actorUid);assert.equal(note.roomId,room);assert.equal(note.action,'3');assert.equal(note.timestamp,e.timestamp);}
      assert.ok(event.status==='delivered'?!!note:!note,'Partial/previous delivery requires investigation');
      states.push({id:e.id,status:event.status,isRead:note?.isRead??null});
    }
    return states;
  }
  const before=await verify();
  const base={projectId:project,runtimeId:h.runtimeId,sourceRevision:revision,selectedCount:m.selection.length,globalOutboxEnabled:false,backlogQueries:0};
  if(before.every(x=>x.status==='delivered'))return {...base,outcome:'ALREADY_VERIFIED',states:before};
  assert.ok(before.every(x=>x.status==='pending'),'Mixed delivery state refused');
  const scope={selection:m.selection.map(({collection,id})=>({collection,id})),allowedActorUids:accounts,allowedRecipientUids:accounts,dryRun:true};
  const dry=await service.processEvents(scope);
  assert.deepEqual(dry,{scanned:m.selection.length,delivered:0,failed:0,skipped:0,planned:m.selection.length},'All selected events must pass dry run');
  assert.deepEqual(await verify(),before,'Dry run must not mutate selected events or notifications');
  if(!apply)return {...base,outcome:'DRY_RUN_PASS',dryRun:dry,states:before};
  validateManifest(m,now());await checkRuntime();
  const result=await service.processEvents({...scope,dryRun:false});
  const after=await verify();
  assert.equal(result.delivered,m.selection.length,'Incomplete delivery: do not automatically retry');
  assert.equal(result.failed,0);assert.equal(result.skipped,0);
  assert.ok(after.every(x=>x.status==='delivered'),'Delivery read-back required');
  const replay=await service.processEvents({...scope,dryRun:false});
  assert.equal(replay.scanned,0);assert.equal(replay.delivered,0);
  assert.deepEqual(await verify(),after,'Replay must preserve read state');
  await checkRuntime();
  return {...base,outcome:'VERIFIED',dryRun:dry,apply:result,replay,states:after};
}
async function main(){
  assert.ok(process.argv.slice(2).every(x=>x==='--apply'),'Only --apply is supported');
  for(const k of ['FIRESTORE_EMULATOR_HOST','FIREBASE_AUTH_EMULATOR_HOST','FIREBASE_DATABASE_EMULATOR_HOST','FIREBASE_STORAGE_EMULATOR_HOST','FIREBASE_EMULATOR_HUB','STORAGE_EMULATOR_HOST','NODE_OPTIONS','NODE_DEBUG'])assert.ok(!process.env[k],'Mixed/debug environment refused');
  assert.notEqual(process.env.VIFARM_OUTBOX_ENABLED,'true','Global worker must remain OFF');
  const manifest=JSON.parse(fs.readFileSync(path.join(root,'.tooling/chrome-acceptance/scoped-outbox-selection.json'),'utf8'));
  validateManifest(manifest);
  const revision=require('../../services/application-api/src/runtime.cjs').revision();
  const health=async()=>{const r=await fetch('http://127.0.0.1:8081/health',{signal:AbortSignal.timeout(5000)});assert.ok(r.ok);return r.json();};
  // Authenticate before initializing SDK transports; never log credentials/errors.
  const {applicationDefault,initializeApp,deleteApp}=requireApi('firebase-admin/app');
  const credential=applicationDefault();await credential.getAccessToken();
  const app=initializeApp({projectId:project,databaseURL:'https://'+project+'-default-rtdb.firebaseio.com',credential},'vifarm-scoped-outbox');
  try{
    const db=requireApi('firebase-admin/firestore').getFirestore(app);
    const rtdb=requireApi('firebase-admin/database').getDatabase(app);
    const service=require('../../services/application-api/src/service.cjs').createService({db,rtdb,auth:requireApi('firebase-admin/auth').getAuth(app),log:()=>{}});
    const receipt=await runSelection({manifest,rtdb,service,health,revision,apply:process.argv.includes('--apply')});
    const file=path.join(root,'.tooling/chrome-acceptance/scoped-outbox-receipt.json');
    fs.writeFileSync(file,JSON.stringify({...receipt,verifiedAt:new Date().toISOString()},null,2));
    console.log(JSON.stringify({receipt:file,...receipt}));
  }finally{await deleteApp(app);}
}
module.exports={validateManifest,runSelection};
if(require.main===module){const timer=setTimeout(()=>{console.error('Scoped delivery timed out. Inspect selected events before retry; daemon remains OFF.');process.exit(1)},45000);main().then(()=>{clearTimeout(timer);process.exit(0)}).catch(e=>{clearTimeout(timer);console.error(JSON.stringify({outcome:'STOPPED',code:e.code??e.name,details:e.code==='ERR_ASSERTION'?e.message:'SDK/network operation failed; no credential output. Inspect selected event state before any retry.'}));process.exit(1)});}
