'use strict';
// Explicitly authorized, single-project Rules deployment. Never writes DB data.
const fs=require('node:fs'),path=require('node:path'),assert=require('node:assert/strict');
const {createHash}=require('node:crypto');
const {createRequire}=require('node:module');
const {candidateFrom}=require('./prepare_vifarm_rtdb_rules.cjs');
const root=path.resolve(__dirname, '../..');
const project='mytiktokclone-f9789';
const approved='d2a03e02b68d913cbceb448184b017ac21149ec1384f633738e9bdf39ff0853f';
const backupHash='e5da7f772054e234cb2ff6dda30cd9fa8647333b25a54001faae1bdabd3d6c3f';
const folder=path.join(root,'.tooling/production-owner/2026-12-23T01-23-15-929Z/review');
const sha=v=>createHash('sha256').update(v).digest('hex');
const encode=v=>JSON.stringify(v,null,2)+'\n';
function guard(backup,candidate,live,rollback=false){
  assert.equal(sha(backup),backupHash,'Backup hash differs from approved baseline');
  assert.equal(sha(candidate),approved,'Candidate hash was not approved');
  const parsed=JSON.parse(backup),next=JSON.parse(candidate);
  assert.deepEqual(candidateFrom(parsed,next).candidate,next,'Unexpected changes outside the reviewed merge');
  assert.equal(sha(encode(live)),rollback?approved:backupHash,'Live Rules drift: refusing write');
  return rollback?JSON.parse(backup):next;
}
async function main(){
  const action=process.argv[2];
  assert.ok(['--publish','--rollback'].includes(action),'Explicit --publish or --rollback required');
  for(const key of ['FIREBASE_DATABASE_EMULATOR_HOST','FIREBASE_AUTH_EMULATOR_HOST','FIREBASE_EMULATOR_HUB','NODE_OPTIONS','NODE_DEBUG'])assert.ok(!process.env[key],`Conflicting environment ${key}`);
  const health=await fetch('http://127.0.0.1:8081/health',{signal:AbortSignal.timeout(5000)}).then(r=>r.json());
  assert.ok(health.projectId===project&&health.service==='vifarm-application-api'&&health.outboxEnabled===false&&!health.qaOnly&&health.sourceRevision===require('../../services/application-api/src/runtime.cjs').revision(),'Runtime identity guard failed');
  const backup=fs.readFileSync(path.join(folder,'rtdb-live-backup.json'));
  const candidate=fs.readFileSync(path.join(folder,'rtdb-candidate.json'));
  // Validate reviewed local artifacts before touching credentials/network.
  guard(backup,candidate,JSON.parse(action==='--rollback'?candidate:backup),action==='--rollback');
  const adc=path.join(process.env.APPDATA||'', 'gcloud/application_default_credentials.json');
  assert.ok(path.isAbsolute(adc),'Windows ADC path unavailable');
  if(process.env.GOOGLE_APPLICATION_CREDENTIALS)assert.equal(path.resolve(process.env.GOOGLE_APPLICATION_CREDENTIALS).toLowerCase(),path.resolve(adc).toLowerCase(),'Unexpected credential override');
  const requireApi=createRequire(path.join(root,'services/application-api/package.json'));
  const {GoogleAuth}=requireApi('google-auth-library');
  const {safe}=require('./vifarm_production_owner_preflight.cjs');
  let phase='adc',writeAttempted=false;
  const receipt={projectId:project,action,approvedCandidateSha256:approved,productionDataWrites:0};
  const endpoint=`https://${project}-default-rtdb.firebaseio.com/.settings/rules.json`;
  try{
    const client=await new GoogleAuth({projectId:project,keyFilename:adc,scopes:['https://www.googleapis.com/auth/firebase.database','https://www.googleapis.com/auth/userinfo.email']}).getClient();
    phase='live-read';
    const before=await client.request({url:endpoint,method:'GET',headers:{'X-Firebase-ETag':'true'},timeout:15000,retry:false});
    const target=guard(backup,candidate,before.data,action==='--rollback');
    receipt.liveBeforeSha256=sha(encode(before.data));
    const etag=before.headers.get?.('etag')||before.headers.etag;
    phase='rules-put';writeAttempted=true;
    await client.request({url:endpoint,method:'PUT',data:target,headers:etag?{'If-Match':etag}:{},timeout:15000,retry:false});
    phase='verify';
    const after=await client.request({url:endpoint,method:'GET',timeout:15000,retry:false});
    assert.deepEqual(after.data,target,'Post-publish verification failed');
    receipt.liveAfterSha256=sha(encode(after.data));
    receipt.outcome='VERIFIED';receipt.etagPrecondition=Boolean(etag);
  }catch(e){
    receipt.outcome=writeAttempted?'WRITE_ATTEMPTED_VERIFY_REQUIRED':'NOT_PUBLISHED';
    receipt.phase=phase;receipt.error=safe(e);
    if(e.code==='ERR_ASSERTION')receipt.error={category:'guard-or-verification-failed'};
    process.exitCode=1;
  }
  const output=path.join(folder,`rules-${action.slice(2)}-${Date.now()}.json`);
  fs.writeFileSync(output,encode(receipt),{flag:'wx'});
  console.log(JSON.stringify({output,receipt}));
}
module.exports={guard};
if(require.main===module)main().catch(()=>{console.error('Rules deployment stopped before cloud write: local artifact/runtime/environment guard failed.');process.exitCode=1;});
