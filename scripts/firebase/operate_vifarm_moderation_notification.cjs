'use strict';
// Exact-decision bridge for the existing canonical audit adapter. Never a backlog worker.
const fs=require('node:fs'),path=require('node:path'),assert=require('node:assert/strict');
const {createHash}=require('node:crypto'),{createRequire}=require('node:module');
const root=path.resolve(__dirname, '../..');
const sha=bytes=>createHash('sha256').update(bytes).digest('hex');
function implementationHash(){
  const h=createHash('sha256');
  for(const file of ['scripts/firebase/operate_vifarm_moderation_notification.cjs','services/application-api/src/moderation-notifications.cjs','services/application-api/src/domain.cjs'])h.update(fs.readFileSync(path.join(root,file)));
  return h.digest('hex');
}
async function main(){
  const args=process.argv.slice(2),apply=args.length===4;
  assert.ok(args.length===2||apply,'Use --audit-id ID (read-only), or --scope FILE --apply-approved SHA256');
  assert.equal(args[0],apply?'--scope':'--audit-id');
  let scope,auditId=args[1],reservation;
  if(apply){
    assert.equal(args[2],'--apply-approved');
    const raw=fs.readFileSync(path.resolve(args[1]));assert.equal(sha(raw),args[3],'Exact separate approval hash required');
    scope=JSON.parse(raw);assert.equal(scope.projectId,'mytiktokclone-f9789');
    assert.equal(scope.implementationSha256,implementationHash(),'Moderation implementation changed');
    assert.equal(scope.eventType,'moderation');assert.equal(scope.maxNotifications,1);
    for(const key of ['auditIds','notificationIds','actorUids','recipientUids'])assert.ok(Array.isArray(scope[key])&&scope[key].length===1);
    assert.ok(Number.isFinite(scope.notBefore)&&Number.isFinite(scope.expiresAt)&&scope.notBefore<=Date.now()&&scope.expiresAt>Date.now()&&scope.expiresAt-scope.notBefore<=3600000);
    auditId=scope.auditIds[0];
    const directory=path.join(root,'.tooling/host-runtime');fs.mkdirSync(directory,{recursive:true});
    reservation=path.join(directory,`moderation-delivery-${args[3]}.json`);
    assert.ok(!fs.existsSync(reservation),'Reserved scope must be reconciled; never automatically retry');
  }
  assert.match(auditId,/^[A-Za-z0-9_-]{1,128}$/);
  for(const key of ['FIRESTORE_EMULATOR_HOST','FIREBASE_AUTH_EMULATOR_HOST','FIREBASE_DATABASE_EMULATOR_HOST','NODE_OPTIONS','NODE_DEBUG'])assert.ok(!process.env[key],'Mixed/debug environment refused');
  const health=await fetch('http://127.0.0.1:8081/health',{signal:AbortSignal.timeout(3000)});
  assert.ok(health.ok);const h=await health.json();
  assert.equal(h.service,'vifarm-application-api');assert.equal(h.projectId,'mytiktokclone-f9789');assert.equal(h.localRuntime,true);assert.equal(h.outboxEnabled,false);
  assert.equal(h.sourceRevision,require('../../services/application-api/src/runtime.cjs').revision());
  const load=createRequire(path.join(root,'services/application-api/package.json'));
  const {applicationDefault,initializeApp,deleteApp}=load('firebase-admin/app');
  const credential=applicationDefault();await credential.getAccessToken();
  const app=initializeApp({projectId:h.projectId,credential,databaseURL:`https://${h.projectId}-default-rtdb.firebaseio.com`},'vifarm-exact-moderation-delivery');
  try{
    const db=load('firebase-admin/firestore').getFirestore(app),rtdb=load('firebase-admin/database').getDatabase(app);
    const service=require('../../services/application-api/src/moderation-notifications.cjs').createModerationNotifications({db,rtdb});
    const prepared=await service.prepare(auditId);
    if(!apply){
      console.log(JSON.stringify({status:'DECISION_PREPARED_READ_ONLY',...prepared,implementationSha256:implementationHash(),productionWrites:0,activationRequires:'Separate exact-ID scope, bounded time and explicit approval; existing session approval does not cover this action.'}));return;
    }
    // Validate exact identity and scope before reserving a single attempt.
    await service.deliver(auditId,{...scope,dryRun:true});
    fs.writeFileSync(reservation,JSON.stringify({status:'RESERVED',auditId,notificationId:prepared.notificationId}),{flag:'wx'});
    try{
      const result=await service.deliver(auditId,{...scope,dryRun:false});
      fs.writeFileSync(reservation,JSON.stringify({status:'DELIVERY_ACK',...result}));
      console.log(JSON.stringify({status:'DELIVERY_ACK',...result,sourceWrites:0,globalOutbox:false}));
    }catch(error){
      fs.writeFileSync(reservation,JSON.stringify({status:'RECONCILIATION_REQUIRED',auditId,notificationId:prepared.notificationId}));throw error;
    }
  }finally{await deleteApp(app);}
}
if(require.main===module)main().catch(()=>{console.error('Moderation delivery stopped. No automatic retry. Reconcile any reservation and exact notification before another attempt.');process.exitCode=1;});
module.exports={implementationHash};
