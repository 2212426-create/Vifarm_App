// Supplemental release contracts. Local demo Emulator only, ordinary client SDK assertions.
const fs = require('node:fs'), path = require('node:path'), crypto = require('node:crypto');
const {initializeTestEnvironment, assertSucceeds, assertFails} = require('@firebase/rules-unit-testing');
const {doc, collection, query, where, documentId, limit, getDocFromServer,
  getDocsFromServer, setDoc, updateDoc, writeBatch} = require('firebase/firestore');
const root = path.resolve(__dirname, '../..');
const out = path.join(root, 'docs/system-qa/evidence/search-follow-restore/live-merge');
const results = [];
const account = uid => ({userId:uid, username:uid, role:'user', status:'active', isPrivate:false});
const profile = uid => ({userId:uid, username:uid, fullname:'Public '+uid, avatar:'https://example.invalid/avatar',
  bio:'', followers:0, following:0, likes:0, birthdate:'', isPrivate:false, searchPrefixes:[uid]});
const address = id => ({id, userId:'a', recipientName:'Test', phone:'0900000000', province:'Test', district:'',
  ward:'Test', detailAddress:'Emulator only', isDefault:false, createdAt:1, updatedAt:1});
async function test(name, fn) {
  try { await fn(); results.push({name,status:'PASS'}); console.log('PASS '+name); }
  catch(e) { results.push({name,status:'FAIL',message:e.message}); throw e; }
}
function block(source, header) {
  const start=source.indexOf('\n'+header);
  if(start<0)throw Error('Missing block '+header);
  let depth=1, i=start+1+header.length;
  for(;i<source.length;i++) {
    if(source[i]==='{')depth++;
    if(source[i]==='}' && --depth===0) return source.slice(start+1,i+1);
  }
  throw Error('Unclosed block '+header);
}
async function main() {
  if(process.env.FIRESTORE_EMULATOR_HOST!=='127.0.0.1:8186')throw Error('Dedicated demo Emulator required');
  const policy=fs.readFileSync(path.join(__dirname,'firestore.production-candidate.rules'));
  const live=fs.readFileSync(path.join(__dirname,'rules/firestore.live.rules'),'utf8');
  const env=await initializeTestEnvironment({projectId:'demo-vifarm-live-merge',firestore:{host:'127.0.0.1',port:8186,rules:policy.toString()}});
  try {
    await env.clearFirestore();
    await env.withSecurityRulesDisabled(async ctx=>{
      const db=ctx.firestore();
      for(const uid of ['a','b','private']) {
        await setDoc(doc(db,'users/'+uid),{...account(uid),isPrivate:uid==='private'});
        await setDoc(doc(db,'profiles/'+uid),{...profile(uid),isPrivate:uid==='private'});
      }
      await setDoc(doc(db,'profiles/orphan'),profile('orphan'));
      await setDoc(doc(db,'profiles/a/following/b'),{userID:'b'});
      await setDoc(doc(db,'profiles/b/followers/a'),{userID:'a'});
      for(const p of ['public_videos/v','video_summaries/v','profiles/b/public_videos/v'])
        await setDoc(doc(db,p),{videoId:'v',authorId:'b',watchCount:0,description:'Public fixture'});
    });
    const a=env.authenticatedContext('a').firestore(),b=env.authenticatedContext('b').firestore();
    const guest=env.unauthenticatedContext().firestore();
    await test('Own list limit=51 resolves public member avatar and names',async()=>{
      const rel=await assertSucceeds(getDocsFromServer(query(collection(a,'profiles/a/following'),limit(51))));
      const members=await assertSucceeds(getDocsFromServer(query(collection(a,'profiles'),where(documentId(),'in',rel.docs.map(d=>d.id)))));
      if(members.size!==1 || members.docs[0].id!=='b' || !members.docs[0].data().avatar || !members.docs[0].data().fullname)throw Error('Missing member metadata');
      await assertSucceeds(getDocFromServer(doc(a,'profiles/'+members.docs[0].id)));
      await assertSucceeds(getDocsFromServer(query(collection(b,'profiles/b/followers'),limit(51))));
    });
    await test('Private owner can list with limit=51; outsider cannot',async()=>{
      await assertSucceeds(getDocsFromServer(query(collection(env.authenticatedContext('private').firestore(),'profiles/private/followers'),limit(51))));
      await assertFails(getDocsFromServer(query(collection(a,'profiles/private/followers'),limit(51))));
    });
    await test('Missing account privacy metadata fails closed for outsider graph',()=>assertFails(getDocsFromServer(collection(a,'profiles/orphan/followers'))));
    await test('Public cache query paths remain readable',async()=>{
      for(const p of ['public_videos','video_summaries','profiles/b/public_videos'])
        await assertSucceeds(getDocsFromServer(query(collection(guest,p),limit(51))));
    });
    await test('Public cache watch-count updates remain permitted to signed-in clients',async()=>{
      for(const p of ['public_videos/v','video_summaries/v','profiles/b/public_videos/v'])
        await assertSucceeds(updateDoc(doc(a,p),{watchCount:1}));
    });
    await test('Cache publication still requires staff',()=>assertFails(setDoc(doc(a,'public_videos/forged'),{authorId:'a'})));
    await test('Unrelated top-level and nested public-cache blocks match supplied live snapshot',async()=>{
      for(const header of [
        '    match /stores/{storeId} {','    match /public_profiles/{userId} {',
        '    match /journals/{journalId} {','    match /products/{productId} {','    match /carts/{userId} {',
        '    match /quote_requests/{quoteId} {','    match /orders/{orderId} {','    match /comments/{commentId} {',
        '    match /reports/{reportId} {','    match /chats/{chatId} {','    match /user_interests/{userId} {',
        '    match /campaign_analytics/{id} {','    match /ads/{adId} {','    match /ad_impressions/{id} {',
        '    match /ad_views/{id} {','    match /ad_clicks/{id} {','    match /audit_logs/{logId} {',
        '    match /hashtags/{tagId} {','    match /tags/{tagId} {','    match /likes/{likeId} {',
        '    match /video_summaries/{videoId} {','    match /public_videos/{videoId} {',
        '    match /watched_videos/{id} {','    match /analysis_requests/{requestId} {',
        '    match /analysis_jobs/{jobId} {','    match /analysis_results/{jobId} {',
        '    match /copyright_moderation_queue/{id} {','    match /protected_sources/{videoId} {',
        '    match /video_fingerprints/{id} {','    match /copyright_appeals/{appealId} {',
        '    match /moderation_audit_logs/{logId} {','      match /public_videos/{videoId} {',
        '      match /watched_videos/{videoId} {'
      ]) if(block(live,header)!==block(policy.toString(),header))throw Error('Unexpected change: '+header);
      const v=block(live,'    match /videos/{videoId} {'),c=block(policy.toString(),'    match /videos/{videoId} {');
      if(v.slice(v.indexOf('      allow create:'))!==c.slice(c.indexOf('      allow create:')))throw Error('Copyright/write policy changed');
    });
    await test('New account cannot forge stored mirror counters',async()=>{
      const db=env.authenticatedContext('new-counter').firestore();
      for(const field of ['followers','following','likes'])
        await assertFails(setDoc(doc(db,'users/new-counter'),{...account('new-counter'),[field]:9}));
    });
    await test('New account cannot assign privileged role or foreign UID',async()=>{
      const db=env.authenticatedContext('new-role').firestore();
      await assertFails(setDoc(doc(db,'users/new-role'),{...account('new-role'),role:'admin'}));
      await assertFails(setDoc(doc(db,'users/new-role'),{...account('new-role'),userId:'b'}));
    });
    await test('New profile rejects malformed schema and negative/fractional counters',async()=>{
      const db=env.authenticatedContext('new-profile').firestore();
      await assertSucceeds(setDoc(doc(db,'users/new-profile'),account('new-profile')));
      for(const change of [{username:5},{isPrivate:'false'},{followers:-1},{following:0.5},{role:'admin'}])
        await assertFails(setDoc(doc(db,'profiles/new-profile'),{...profile('new-profile'),...change}));
    });
    await test('Address default switch cannot leave previous default flagged',async()=>{
      let batch=writeBatch(a);
      batch.set(doc(a,'users/a/addresses/first'),{...address('first'),isDefault:true});
      batch.update(doc(a,'users/a'),{defaultDeliveryAddressId:'first',addressBookUpdatedAt:1});
      await assertSucceeds(batch.commit());
      batch=writeBatch(a);
      batch.set(doc(a,'users/a/addresses/second'),{...address('second'),isDefault:true});
      batch.update(doc(a,'users/a'),{defaultDeliveryAddressId:'second',addressBookUpdatedAt:2});
      await assertFails(batch.commit());
      await assertFails(updateDoc(doc(a,'users/a'),{defaultDeliveryAddressId:null,addressBookUpdatedAt:2}));
    });
    await test('Atomic default switch clears previous flag and preserves both addresses',async()=>{
      const batch=writeBatch(a);
      batch.update(doc(a,'users/a/addresses/first'),{isDefault:false,updatedAt:2});
      batch.set(doc(a,'users/a/addresses/second'),{...address('second'),isDefault:true,updatedAt:2});
      batch.update(doc(a,'users/a'),{defaultDeliveryAddressId:'second',addressBookUpdatedAt:2});
      await assertSucceeds(batch.commit());
      if((await getDocFromServer(doc(a,'users/a/addresses/first'))).data().isDefault)throw Error('Old default retained');
    });
  } finally {
    await env.cleanup();
    fs.writeFileSync(path.join(out,'supplemental-contract.json'),JSON.stringify({sha256:crypto.createHash('sha256').update(policy).digest('hex'),results},null,2));
  }
  console.log('LIVE FOLLOW RELEASE SUPPLEMENT: '+results.length+' PASS');
}
main().catch(e=>{console.error(e);process.exitCode=1;});
