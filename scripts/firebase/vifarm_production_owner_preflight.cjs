'use strict';
// GET-only host metadata/Rules export. No deployment, IAM, object writes or DB reads.
const fs=require('node:fs'),path=require('node:path');
const {createRequire}=require('node:module');
const requireApi=createRequire(path.resolve(__dirname,'../../services/application-api/package.json'));
const {GoogleAuth}=requireApi('google-auth-library');
const {prepare}=require('./prepare_vifarm_rtdb_rules.cjs');
const root=path.resolve(__dirname, '../..'),project='mytiktokclone-f9789';
const run=path.join(root,'.tooling/production-owner',new Date().toISOString().replace(/[:.]/g,'-'));
function safe(e){
  const status=Number(e.response?.status)||null;
  const code=['EPERM','EACCES','ENOTFOUND','ECONNREFUSED','ETIMEDOUT','ECONNRESET'].includes(e.code)?e.code:undefined;
  const data=e.response?.data;
  const reasons=(data?.error?.errors||[]).map(v=>v.reason).concat((data?.error?.details||[]).map(v=>v.reason));
  const disabled=reasons.some(v=>['SERVICE_DISABLED','accessNotConfigured'].includes(v));
  return {status,code,category: disabled?'service-disabled':data?.error==='invalid_grant'||status===401?'authentication':status===403?'permission':
    ['EPERM','EACCES'].includes(code)?'local-access-restriction':code?'network':status===404?'not-found':'service-or-unknown'};
}
async function main(){
  for(const key of ['FIRESTORE_EMULATOR_HOST','FIREBASE_AUTH_EMULATOR_HOST','FIREBASE_DATABASE_EMULATOR_HOST','FIREBASE_STORAGE_EMULATOR_HOST','FIREBASE_EMULATOR_HUB','STORAGE_EMULATOR_HOST'])if(process.env[key])throw Error('Mixed emulator environment refused');
  const config=JSON.parse(fs.readFileSync(path.join(root,'apps/mobile-flutter/android/app/google-services.json'),'utf8'));
  if(config.project_info.project_id!==project)throw Error('Official Firebase project mismatch');
  const health=await fetch('http://127.0.0.1:8081/health',{signal:AbortSignal.timeout(5000)}).then(r=>r.json());
  if(health.projectId!==project||health.service!=='vifarm-application-api'||health.outboxEnabled!==false||health.qaOnly||health.sourceRevision!==require('../../services/application-api/src/runtime.cjs').revision())throw Error('Primary API identity/revision/Outbox guard failed');
  fs.mkdirSync(run,{recursive:true});
  const report={projectId:project,mode:'READ_ONLY_OWNER_PREFLIGHT',productionWrites:0,runtimeId:health.runtimeId,sourceRevision:health.sourceRevision,checks:{}};
  const save=(name,value)=>fs.writeFileSync(path.join(run,name),typeof value==='string'?value:JSON.stringify(value,null,2)+'\n',{flag:'wx'});
  const auth=new GoogleAuth({projectId:project,scopes:['https://www.googleapis.com/auth/cloud-platform','https://www.googleapis.com/auth/firebase.database','https://www.googleapis.com/auth/userinfo.email']});
  let client;
  try{client=await auth.getClient();await client.getAccessToken();}
  catch(e){report.checks.adc={ok:false,...safe(e)};save('owner-preflight.json',report);console.log(JSON.stringify({output:run,report}));process.exitCode=1;return;}
  async function get(name,url,select){
    try{const {data}=await client.request({url,method:'GET',timeout:15000,retry:false});report.checks[name]={ok:true,...await select(data)};}
    catch(e){report.checks[name]={ok:false,...safe(e)};}
  }
  await get('adcIdentity','https://www.googleapis.com/oauth2/v2/userinfo',d=>({email:d.email||null,verifiedEmail:d.verified_email===true,scope:'Same existing ADC file as official host launcher; not a new service account'}));
  await get('billing',`https://cloudbilling.googleapis.com/v1/projects/${project}/billingInfo`,d=>({billingEnabled:d.billingEnabled===true}));
  await get('buckets',`https://storage.googleapis.com/storage/v1/b?project=${project}&maxResults=20&fields=items(name,location,projectNumber,iamConfiguration),nextPageToken`,d=>({
    bounded:true,moreAvailable:!!d.nextPageToken,buckets:(d.items||[]).map(b=>({name:b.name,region:b.location,projectMatches:String(b.projectNumber)===String(config.project_info.project_number),
      publicAccessPrevention:b.iamConfiguration?.publicAccessPrevention,uniformBucketLevelAccess:b.iamConfiguration?.uniformBucketLevelAccess?.enabled===true}))}));
  await get('liveRules',`https://${project}-default-rtdb.firebaseio.com/.settings/rules.json`,d=>{
    if(!d?.rules)throw Error('Rules response missing');
    const live=path.join(run,'rtdb-live-export.json');save('rtdb-live-export.json',JSON.stringify(d,null,2)+'\n');
    const manifest=prepare(live,path.join(root,'firebase/database.rules.json'),path.join(run,'review'));
    return {export:'rtdb-live-export.json',manifest,requiresEmulatorRetestAndExplicitPublishApproval:true};
  });
  save('owner-preflight.json',report);
  console.log(JSON.stringify({output:run,report}));
  if(Object.values(report.checks).some(v=>!v.ok))process.exitCode=1;
}
module.exports={safe};
if(require.main===module) main().catch(()=>{console.error('Read-only preflight guard failed; no cloud write or service restart attempted.');process.exitCode=1;});
