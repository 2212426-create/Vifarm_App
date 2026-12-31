'use strict';
// Exact approved campaign baseline only. No data/policy write methods.
const fs=require('node:fs'),path=require('node:path'),{createRequire}=require('node:module');
const root=path.resolve(__dirname, '../..'),load=createRequire(path.join(root,'services/application-api/package.json'));
const projectId='mytiktokclone-f9789',campaignId='vifarm_test_campaign_integration_a',adminUid='oDEFLz0xmtSE77uN4FzvoGBdWXu1';
async function main(){
  if(process.argv[2]!==projectId)throw Error('Exact project required');
  const health=await(await fetch('http://127.0.0.1:8081/health',{signal:AbortSignal.timeout(4000)})).json();
  const revision=load('./src/runtime.cjs').revision();
  if(health.projectId!==projectId||health.sourceRevision!==revision||health.outboxEnabled!==false)throw Error('Runtime identity/revision/Outbox mismatch');
  const {initializeApp,applicationDefault,deleteApp}=load('firebase-admin/app'),{getFirestore}=load('firebase-admin/firestore');
  const app=initializeApp({projectId,credential:applicationDefault()},'approved-campaign-baseline-readonly');
  const timeout=setTimeout(()=>{console.error('READ_ONLY_TIMEOUT; no writes attempted');process.exit(1)},15000);
  try{
    const db=getFirestore(app);
    const [account,campaign,ads,audit]=await Promise.all([
      db.doc(`users/${adminUid}`).get(),db.doc(`campaigns/${campaignId}`).get(),
      db.collection('ads').where('campaignId','==',campaignId).limit(2).get(),
      db.collection('audit_logs').where('targetId','==',campaignId).limit(10).get(),
    ]);
    const a=account.data();if(a?.role!=='admin'||!['active','warned'].includes(a.status??'active'))throw Error('Expected active Admin not verified');
    const result={status:'READ_ONLY_VERIFIED',projectId,campaignId,adminUid,role:a.role,sourceRevision:revision,runtimeId:health.runtimeId,outboxEnabled:false,
      campaignExists:campaign.exists,campaign:campaign.exists?campaign.data():null,associatedAdsCount:ads.size,
      audit:audit.docs.map(d=>({id:d.id,...d.data()})),databaseWrites:0,observedAt:new Date().toISOString()};
    fs.writeFileSync(path.join(root,'.tooling/chrome-acceptance/integration-campaign-host-baseline.json'),JSON.stringify(result,null,2));
    console.log(JSON.stringify(result));
  }finally{clearTimeout(timeout);await deleteApp(app)}
}
main().catch(e=>{console.error(JSON.stringify({status:'READ_ONLY_BLOCKED',code:e.code??null,message:e.code==='EACCES'?'Existing host credentials not readable in this tool context':String(e.message).replace(/[A-Z]:\\[^\r\n]+credentials[^\r\n]*/gi,'[credential path]'),databaseWrites:0}));process.exitCode=1});
