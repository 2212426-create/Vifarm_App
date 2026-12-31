'use strict';
// Read-only preflight by default. The reviewed runner is left byte-for-byte intact.
const path=require('node:path'),assert=require('node:assert/strict'),{createRequire}=require('node:module'),{spawn}=require('node:child_process');
const root=path.resolve(__dirname, '../..'),runner=path.join(__dirname,'run_vifarm_notification_session.cjs');
async function main(){
  const args=process.argv.slice(2);
  assert.ok(args.length===0||args.length===1&&args[0]==='--preflight'||args.length===2&&args[0]==='--activate-approved','Use --preflight or --activate-approved SHA256');
  const file=path.join(root,'.tooling/host-runtime/notification-session.proposed.json');
  const {s,sha256}=require(runner).scope(file);
  if(args[0]==='--activate-approved')assert.equal(args[1],sha256,'Exact approved scope hash required');
  assert.equal(require('../../services/application-api/src/runtime.cjs').revision(),s.sourceRevision,'Local API implementation differs from approved scope');
  for(const key of ['FIRESTORE_EMULATOR_HOST','FIREBASE_AUTH_EMULATOR_HOST','FIREBASE_DATABASE_EMULATOR_HOST','NODE_OPTIONS','NODE_DEBUG'])assert.ok(!process.env[key],'Mixed/debug environment refused');
  const response=await fetch('http://127.0.0.1:8081/health',{signal:AbortSignal.timeout(3000)});
  assert.ok(response.ok);const h=await response.json();
  assert.equal(h.service,'vifarm-application-api');assert.equal(h.projectId,s.projectId);assert.equal(h.sourceRevision,s.sourceRevision);assert.equal(h.outboxEnabled,false);assert.equal(h.localRuntime,true);
  const fs=require('node:fs');
  assert.ok(!fs.existsSync(path.join(root,`.tooling/host-runtime/notification-session-${sha256}.json`)),'Scope already reserved; reconcile before any further activation');
  const load=createRequire(path.join(root,'services/application-api/package.json'));
  const {applicationDefault,initializeApp,deleteApp}=load('firebase-admin/app');
  const credential=applicationDefault();await credential.getAccessToken();
  const app=initializeApp({projectId:s.projectId,credential},'vifarm-notification-preflight');
  try{
    const db=load('firebase-admin/firestore').getFirestore(app),auth=load('firebase-admin/auth').getAuth(app);
    for(const uid of s.actorUids){
      const [doc,user]=await Promise.all([db.doc(`users/${uid}`).get(),auth.getUser(uid)]),a=doc.data();
      assert.ok(doc.exists&&['active','warned'].includes(a.status??'active')&&(a.lifecycleState??'active')==='active'&&!user.disabled,'Selected account is unavailable');
      if(!s.recipientUids.includes(uid))assert.equal(a.role,'admin','Selected Admin role changed');
    }
  }finally{await deleteApp(app);}
  console.log(JSON.stringify({status:'PREFLIGHT_VERIFIED',scopeSha256:sha256,runtimeId:h.runtimeId,globalOutbox:false,
    sessionStarted:false,productionWrites:0,maxEvents:s.maxEvents,durationMinutes:s.durationMinutes}));
  if(args[0]==='--activate-approved'){
    const child=spawn(process.execPath,[runner,file,'--apply-approved',sha256],{stdio:'inherit',windowsHide:true});
    await new Promise((resolve,reject)=>{child.on('error',reject);child.on('exit',code=>{process.exitCode=code??1;resolve();});});
  }
}
main().catch(error=>{console.error(JSON.stringify({status:'PREFLIGHT_BLOCKED',code:error.code??error.name,
  reason:/10013|oauth2\.googleapis\.com|EPERM|EACCES/.test(error.message??'')?'Host ADC/network access required; no session was started.':'Check scope expiry/hash, runtime, account identity and existing reservation. No credentials were logged.',sessionStarted:false}));process.exitCode=1;});
