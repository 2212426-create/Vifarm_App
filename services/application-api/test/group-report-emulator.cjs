 'use strict';
// Real current Rules and transactions, isolated demo namespace, text-only fixtures.
const fs=require('node:fs'), path=require('node:path'), vm=require('node:vm');
const assert=require('node:assert/strict');
const {randomUUID}=require('node:crypto');
const {initializeTestEnvironment,assertSucceeds,assertFails}=require('@firebase/rules-unit-testing');
const root=path.resolve(__dirname,'../../..');
const {transformSync}=require(path.join(root,'apps/admin-web/node_modules/esbuild'));
const moduleBoundary={exports:{}};
vm.runInNewContext(transformSync(fs.readFileSync(path.join(root,'apps/admin-web/src/lib/reportActions.ts'),'utf8'),{loader:'ts',format:'cjs'}).code,{module:moduleBoundary,exports:moduleBoundary.exports,Error});
const {applyReportAction}=moduleBoundary.exports;
function loadHelper(name) {
  const m={exports:{}};
  vm.runInNewContext(transformSync(fs.readFileSync(path.join(root,`apps/admin-web/src/lib/${name}.ts`),'utf8'),{loader:'ts',format:'cjs'}).code,{module:m,exports:m.exports,Error,Date,URL});
  return m.exports;
}
const {applyStaffUserAction}=loadHelper('staffActions');
const {applyProductAction}=loadHelper('productActions');
const {applyAdAction}=loadHelper('adActions');
const rows=[];
const pass=name=>{rows.push({name,result:'PASS'});console.log('PASS',name);};
async function main(){
  assert.equal(process.env.FIRESTORE_EMULATOR_HOST,'127.0.0.1:8217');
  assert.ok(!process.env.GOOGLE_APPLICATION_CREDENTIALS);
  const projectId='demo-vf-group-report-'+randomUUID().slice(0,8);
  const env=await initializeTestEnvironment({projectId,firestore:{host:'127.0.0.1',port:8217,rules:fs.readFileSync(path.join(root,'firebase/firestore.rules'),'utf8')}});
  let outcome='FAIL';
  try{
    await env.withSecurityRulesDisabled(async ctx=>{
      const db=ctx.firestore();
      for(const [uid,role]of Object.entries({owner:'user',member:'user',other:'user',admin:'admin',mod:'moderator',viewer:'viewer'})) await db.doc('users/'+uid).set({userId:uid,role,status:'active'});
      await db.doc('videos/v').set({videoId:'v',authorId:'owner',isPublic:true,moderationStatus:'approved',status:'active',assetVersion:1,videoUri:'fixture://never-requested'});
      for(const id of ['r','concurrent'])await db.doc('reports/'+id).set({reporterId:'member',targetType:'video',targetId:'v',reason:'Synthetic fixture',status:'pending'});
      await db.doc('products/p').set({id:'p',sellerId:'owner',name:'Text fixture',listedPrice:1000,stock:10,status:'hidden',moderationStatus:'pending'});
      await db.doc('ads/a').set({title:'Synthetic existing-media ad',advertiserName:'Fixture',videoUrl:'https://example.invalid/existing.mp4',thumbnail:'',targetUrl:'https://example.invalid',startDate:1,endDate:2,budget:100,priority:1,status:'paused'});
    });
    const db=uid=>env.authenticatedContext(uid).firestore();
    const owner=db('owner'),member=db('member'),other=db('other');
    const group=owner.doc('chats/g');
    await assertSucceeds(group.set({createdBy:'owner',memberIds:['owner','member'],isGroup:true,groupName:'Text-only fixture',closed:false}));
    await assertFails(member.doc('chats/g').update({memberIds:['owner','member','other']}));
    await assertSucceeds(group.update({memberIds:['owner','member','other']}));
    const message=member.doc('chats/g/messages/m');
    await assertSucceeds(message.set({senderId:'member',message:'Existing video reference',type:'video_share',timestamp:1,metadata:{videoId:'v'}}));
    await assertSucceeds(other.doc(message.path).update({'seenBy.other':2}));
    await assertFails(other.doc(message.path).update({'seenBy.other':3}));
    await assertSucceeds(member.doc(message.path).update({'seenBy.member':3}));
    pass('Group creator membership control, existing-video reference and immutable per-user read ACK');
    await assertSucceeds(group.update({memberIds:['owner','member']}));
    await assertFails(other.doc(message.path).get());
    await assertFails(other.doc(message.path).update({'seenBy.other':4}));
    await assertFails(other.doc('chats/g/messages/removed').set({senderId:'other',message:'forbidden',type:'text',timestamp:5}));
    await assertSucceeds(member.doc('chats/g').update({memberIds:['owner']}));
    await assertFails(member.doc('chats/g').get());
    await assertSucceeds(group.update({closed:true}));
    await assertFails(owner.doc('chats/g/messages/closed').set({senderId:'owner',message:'closed',type:'text',timestamp:6}));
    pass('Removal and self-leave revoke reads/writes; closed group blocks messages');
    for (const closing of [false,true]) {
      const ref=owner.doc('chats/race_'+closing);
      await ref.set({createdBy:'owner',memberIds:['owner','member'],isGroup:true,groupName:'Race fixture',closed:false});
      let release, ready;
      const waiting=new Promise(resolve=>{ready=resolve;});
      const gate=new Promise(resolve=>{release=resolve;});
      let attempt=0;
      const sending=member.runTransaction(async tx=>{
        const group=member.doc(ref.path);
        const snapshot=await tx.get(group);
        if(++attempt===1){ready();await gate;}
        const data=snapshot.data();
        if(data.closed || !data.memberIds.includes('member')) throw Error('Membership revoked');
        tx.set(group.collection('messages').doc('pending'),{senderId:'member',message:'In flight',type:'text',timestamp:7});
        tx.update(group,{lastMessage:'In flight',lastMessageAt:7});
      });
      const denied=assert.rejects(sending);
      await waiting;
      await ref.update(closing?{closed:true}:{memberIds:['owner']});
      release();await denied;
      assert.equal((await owner.doc(ref.path+'/messages/pending').get()).exists,false);
    }
    pass('Real transaction contention: removal/closure during pending send creates neither message nor stale preview');
    const adapter=tx=>({
      get:async ref=>{const snap=await tx.get(ref);return {exists:()=>snap.exists,data:()=>snap.data()};},
      update:(ref,data)=>tx.update(ref,JSON.parse(JSON.stringify(data))),
      set:(ref,data)=>tx.set(ref,JSON.parse(JSON.stringify(data))),
    });
    const handle=(client,id,action,uid)=>client.runTransaction(tx=>applyReportAction(adapter(tx),
      client.doc('reports/'+id),action,'fixture@example.invalid',id=>client.doc('videos/'+id),
      {ref:client.doc('audit_logs/report_'+id),uid,at:1}));
    for(const uid of ['viewer','member'])await assertFails(handle(db(uid),'r','resolved',uid));
    await env.withSecurityRulesDisabled(async ctx=>assert.equal((await ctx.firestore().doc('reports/r').get()).data().status,'pending'));
    pass('Viewer and ordinary user cannot write report/video transaction');
    await assertSucceeds(handle(db('admin'),'r','resolved','admin'));
    await env.withSecurityRulesDisabled(async ctx=>{
      assert.equal((await ctx.firestore().doc('reports/r').get()).data().status,'resolved');
      assert.equal((await ctx.firestore().doc('videos/v').get()).data().moderationStatus,'rejected');
      assert.equal((await ctx.firestore().doc('videos/v').get()).data().isPublic,false);
      assert.equal((await ctx.firestore().doc('audit_logs/report_r').get()).data().adminUid,'admin');
    });
    await assertFails(db('admin').doc('audit_logs/report_r').update({action:'EDITED'}));
    await assert.rejects(()=>handle(db('mod'),'r','dismissed','mod'),/Report changed/);
    pass('Actual Admin helper atomically resolves report and hides rejected video; stale action denied');
    const outcomes=await Promise.allSettled([handle(db('admin'),'concurrent','dismissed','admin'),handle(db('mod'),'concurrent','dismissed','mod')]);
    assert.equal(outcomes.filter(x=>x.status==='fulfilled').length,1);
    assert.equal(outcomes.filter(x=>x.status==='rejected').length,1);
    pass('Concurrent staff actions commit once; transaction retry rejects stale state');
    const admin=db('admin');
    const staff=(client,role,value,auditUid='admin',expected)=>client.runTransaction(tx=>applyStaffUserAction(adapter(tx),client.doc('users/other'),'role',value,
      {uid:auditUid,role,email:null},client.doc('audit_logs/role_'+value),expected));
    await assertFails(staff(admin,'admin','viewer','mod'));
    assert.equal((await admin.doc('users/other').get()).data().role,'user');
    await assertSucceeds(staff(admin,'admin','viewer','admin',{role:'user',status:'active'}));
    await assert.rejects(()=>staff(admin,'admin','moderator','admin',{role:'user',status:'active'}),/User changed/);
    await assert.rejects(()=>staff(db('mod'),'moderator','admin','mod'),/Not authorized/);
    await assertFails(admin.doc('audit_logs/role_viewer').update({action:'EDITED'}));
    pass('User role and authenticated immutable audit commit atomically; denied audit/stale/nonadmin roll back');
    const initial=(await admin.doc('products/p').get()).data();
    const product=(client,role,expected,action='approve',uid='admin')=>client.runTransaction(tx=>applyProductAction(adapter(tx),client.doc('products/p'),expected,action,'Synthetic reason',
      {uid,role,email:null},client.doc('audit_logs/product_'+action)));
    await assert.rejects(()=>product(db('viewer'),'viewer',initial),/Not authorized/);
    await assertFails(product(admin,'admin',initial,'approve','mod'));
    assert.equal((await admin.doc('products/p').get()).data().moderationStatus,'pending');
    await assertSucceeds(product(admin,'admin',initial));
    const approved=(await admin.doc('products/p').get()).data();
    assert.equal(approved.status,'hidden');assert.equal(approved.stock,10);
    await assert.rejects(()=>product(admin,'admin',initial),/Product changed/);
    await assertSucceeds(product(admin,'admin',approved,'toggle'));
    assert.equal((await admin.doc('products/p').get()).data().status,'active');
    await assertFails(db('viewer').doc('products/p').update({moderationStatus:'approved'}));
    pass('Product moderation preserves seller visibility/stock, rejects stale/unauthorized and atomically audits');
    const ad=(await admin.doc('ads/a').get()).data();
    const saveAd=(expected,budget,uid='admin')=>admin.runTransaction(tx=>applyAdAction(adapter(tx),admin.doc('ads/a'),expected,'save',{...ad,budget},
      {uid,role:'admin',email:null},admin.doc('audit_logs/ad_'+uid)));
    await assertFails(saveAd(ad,150,'mod'));
    assert.equal((await admin.doc('ads/a').get()).data().budget,100);
    await assertSucceeds(saveAd(ad,150));
    await assert.rejects(()=>saveAd(ad,200),/Ad changed/);
    const updated=(await admin.doc('ads/a').get()).data();
    await assert.rejects(()=>saveAd(updated,-1),/Invalid ad/);
    await assertFails(db('viewer').doc('ads/a').update({budget:0}));
    pass('Real ad metadata transaction validates budget, rejects stale/unauthorized and rolls back failed audit without media IO');
    outcome='PASS';
  }finally{
    fs.writeFileSync(path.join(root,'.tooling/chrome-acceptance/group-report-integration.json'),JSON.stringify({outcome,projectId,productionWrites:0,groups:rows},null,2));
    await env.cleanup();
  }
}
main().then(()=>process.exit(0)).catch(e=>{console.error(e);process.exit(1);});
