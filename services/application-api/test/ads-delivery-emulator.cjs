'use strict';
const assert=require('node:assert/strict'),fs=require('node:fs'),path=require('node:path'),vm=require('node:vm');
const {initializeTestEnvironment,assertSucceeds,assertFails}=require('@firebase/rules-unit-testing');
const root=path.resolve(__dirname,'../../..');
const {transformSync}=require(path.join(root,'apps/admin-web/node_modules/esbuild'));
const mod={exports:{}};
vm.runInNewContext(transformSync(fs.readFileSync(path.join(root,'apps/admin-web/src/lib/adActions.ts'),'utf8'),{loader:'ts',format:'cjs'}).code,{module:mod,exports:mod.exports,Error,Date,URL});
const applyAdAction=(tx,...args)=>mod.exports.applyAdAction({
 get:async ref=>{const snapshot=await tx.get(ref);return {exists:()=>snapshot.exists,data:()=>snapshot.data()};},
 set:(ref,data,options)=>options?tx.set(ref,JSON.parse(JSON.stringify(data)),options):tx.set(ref,JSON.parse(JSON.stringify(data))),
 delete:(...args)=>tx.delete(...args),
},...args);
async function main(){
 assert.equal(process.env.FIRESTORE_EMULATOR_HOST,'127.0.0.1:8187');
 assert.ok(!process.env.GOOGLE_APPLICATION_CREDENTIALS);
 const projectId='demo-vifarm-ad-contract';
 const env=await initializeTestEnvironment({projectId,firestore:{host:'127.0.0.1',port:8187,rules:fs.readFileSync(path.join(root,'firebase/firestore.rules'),'utf8')}});
 const evidence=[];const pass=name=>{evidence.push({name,result:'PASS'});console.log('PASS',name)};
 try{
  await env.withSecurityRulesDisabled(async ctx=>{
   for(const uid of ['admin','buyer','other'])await ctx.firestore().doc('users/'+uid).set({status:'active',role:uid==='admin'?'admin':'user'});
  });
  const admin=env.authenticatedContext('admin').firestore(),buyer=env.authenticatedContext('buyer').firestore(),guest=env.unauthenticatedContext().firestore();
  const payload={title:'Isolated creative',description:'Isolated only',advertiserName:'Fixture',advertiserId:'admin',videoUrl:'https://media.vifarm-qa.test/ad.webm',thumbnail:'',targetUrl:'https://example.com/',startDate:Date.now()-60000,endDate:Date.now()+300000,status:'active',budget:0,priority:3,ctaText:'Open fixture'};
  const ref=admin.doc('ads/a'),actor={uid:'admin',role:'admin',email:null};
  await admin.runTransaction(tx=>applyAdAction(tx,ref,null,'save',payload,actor,admin.doc('audit_logs/create')));
  assert.equal((await buyer.doc('ads/a').get()).data().status,'active');pass('Real Admin action saves ad + audit; buyer reads the same collection/schema');
  for(const name of ['ad_impressions','ad_views','ad_clicks']){
   const body={adId:'a',userId:'buyer',timestamp:Date.now(),...(name==='ad_views'?{durationMs:2000}:{})};
   await assertFails(buyer.collection(name).add(body));
  }
  pass('BEFORE FIX: numeric timestamp is rejected for all three actual client payloads');
  const FieldValue={serverTimestamp:require('firebase/firestore').serverTimestamp};
  for(const name of ['ad_impressions','ad_views','ad_clicks']){
   await assertSucceeds(buyer.collection(name).add({adId:'a',userId:'buyer',timestamp:FieldValue.serverTimestamp(),...(name==='ad_views'?{durationMs:2000}:{})}));
   const rows=await admin.collection(name).where('adId','==','a').get();assert.equal(rows.size,1);assert.equal(typeof rows.docs[0].data().timestamp.toMillis,'function');
  }
  pass('AFTER FIX: server timestamps persist all three events; Admin queries see 1/1/1');
  await assertFails(buyer.collection('ad_views').add({adId:'a',userId:'buyer',durationMs:1999,timestamp:FieldValue.serverTimestamp()}));pass('View under 2000ms rejected');
  await assertFails(guest.collection('ad_clicks').add({adId:'a',userId:'guest',timestamp:FieldValue.serverTimestamp()}));
  await assertFails(buyer.collection('ad_clicks').add({adId:'a',userId:'other',timestamp:FieldValue.serverTimestamp()}));pass('Guest and spoofed user metrics rejected');
  await assertFails(buyer.doc('ads/a').update({status:'paused'}));pass('Buyer cannot manage ads');
  let current=(await ref.get()).data();
  await admin.runTransaction(tx=>applyAdAction(tx,ref,current,'toggle',null,actor,admin.doc('audit_logs/pause')));
  assert.equal((await buyer.doc('ads/a').get()).data().status,'paused');
  await assertFails(buyer.collection('ad_impressions').add({adId:'a',userId:'buyer',timestamp:FieldValue.serverTimestamp()}));pass('Admin pause reaches buyer; Rules reject subsequent metric');
  current=(await ref.get()).data();
  for(const [name,startDate,endDate]of[['future',Date.now()+60000,Date.now()+120000],['expired',Date.now()-120000,Date.now()-60000]]){
   await admin.runTransaction(tx=>applyAdAction(tx,ref,current,'save',{...payload,startDate,endDate},actor,admin.doc('audit_logs/'+name)));
   current=(await ref.get()).data();await assertFails(buyer.collection('ad_views').add({adId:'a',userId:'buyer',durationMs:2000,timestamp:FieldValue.serverTimestamp()}));pass(name+' ad metric rejected');
  }
  await assert.rejects(()=>admin.runTransaction(tx=>applyAdAction(tx,ref,current,'save',{...payload,videoUrl:'http://invalid.example/video'},actor,admin.doc('audit_logs/invalid'))));pass('Admin action rejects insecure media');
  const result={projectId,evidence,productionWrites:0};fs.writeFileSync(path.join(root,'.tooling/ads-audit/rules-integration.json'),JSON.stringify(result,null,2));
  console.log(JSON.stringify({passed:evidence.length,productionWrites:0}));
 }finally{await env.cleanup();}
}
main().catch(e=>{console.error(e);process.exitCode=1});
