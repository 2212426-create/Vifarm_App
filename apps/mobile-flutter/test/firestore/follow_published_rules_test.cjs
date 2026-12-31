// Full user-supplied Published policy vs complete hotfix. Emulator only.
const fs = require('node:fs');
const path = require('node:path');
const { initializeTestEnvironment, assertSucceeds, assertFails } = require('@firebase/rules-unit-testing');
const {doc,collection,getDoc,getDocFromServer,getDocsFromServer,getCountFromServer,
  query,where,orderBy,limit,setDoc,updateDoc,writeBatch,runTransaction} = require('firebase/firestore');
const root = path.resolve(__dirname,'../..');
const sessionCandidate = process.env.VIFARM_AUTH_SESSION_CONTRACT === '1';
const productionCandidate = process.env.VIFARM_FOLLOW_RULES === 'production';
const out = path.join(root,productionCandidate ? 'docs/system-qa/evidence/search-follow-restore/follow-contract' : sessionCandidate ? 'docs/system-qa/evidence/auth-session/follow-regression' : 'docs/system-qa/evidence/follow-hotfix');
const results = [];
const projectId = 'demo-vifarm-follow';
function exactQuery(db, authors) {
  return query(collection(db,'videos'),where('isPublic','==',true),where('moderationStatus','==','approved'),
    where('status','==','active'),...(authors?[where('authorId','in',authors)]:[]),orderBy('timestamp','desc'),limit(50));
}
async function check(phase,name,fn) {
  try { await fn(); results.push({phase,name,status:'PASS'});console.log(`PASS [${phase}] ${name}`); }
  catch(e) { results.push({phase,name,status:'FAIL',code:e.code,message:e.message});throw e; }
}
async function seed(env) {
  await env.clearFirestore();
  await env.withSecurityRulesDisabled(async ctx=>{
    const db=ctx.firestore();
    for (const uid of ['a','b','c','private-user','private-profile','banned','admin','mod','dump']) {
      await setDoc(doc(db,`users/${uid}`),{userId:uid,role:uid==='admin'?'admin':uid==='mod'?'moderator':'user',status:uid==='banned'?'banned':'active',isPrivate:uid==='private-user',followers:987,following:654});
      await setDoc(doc(db,`profiles/${uid}`),{userId:uid,username:uid,isPrivate:uid==='private-profile',followers:987,following:654});
    }
    for (const [id,change] of Object.entries({public:{},private:{isPublic:false},hidden:{status:'hidden'},inactive:{status:'inactive'},deleted:{status:'deleted'},pending:{moderationStatus:'pending'},rejected:{moderationStatus:'rejected'},missingPublic:{isPublic:null},missingStatus:{status:null}})) {
      await setDoc(doc(db,`videos/${id}`),{videoId:id,authorId:'b',isPublic:true,status:'active',moderationStatus:'approved',timestamp:10,videoUri:'https://example.invalid/emulator-only.mp4',...change});
    }
    await setDoc(doc(db,'chats/g'),{createdBy:'a',memberIds:['a','b'],isGroup:true,groupName:'Emulator only',closed:false});
    await setDoc(doc(db,'chats/g/messages/m'),{senderId:'a',type:'text',message:'Fixture only'});
    await setDoc(doc(db,'orders/o'),{buyerId:'a',sellerId:'b',status:'confirmed'});
    await setDoc(doc(db,'following/forged'),{actorId:'b',targetId:'c'});
    await setDoc(doc(db,'stores/s'),{ownerId:'b',status:'approved'});
    await setDoc(doc(db,'profiles/a/following/b'),{userID:'b'});
    await setDoc(doc(db,'profiles/b/followers/a'),{userID:'a'});
  });
}
// Same read order, deterministic paths and payload as ProfileRepository._setFollow.
async function setFollow(db,actor,target,follow) {
  return runTransaction(db,async tx=>{
    const p=await tx.get(doc(db,`profiles/${target}`));
    if(follow&&!p.exists())throw Error('Missing target');
    await tx.get(doc(db,`profiles/${actor}/following/${target}`));
    if(follow) {
      tx.set(doc(db,`profiles/${actor}/following/${target}`),{userID:target});
      tx.set(doc(db,`profiles/${target}/followers/${actor}`),{userID:actor});
    } else {
      tx.delete(doc(db,`profiles/${actor}/following/${target}`));
      tx.delete(doc(db,`profiles/${target}/followers/${actor}`));
    }
  });
}
async function count(db,uid,relation) {return (await getCountFromServer(collection(db,`profiles/${uid}/${relation}`))).data().count;}
async function regression(env,phase) {
  const a=env.authenticatedContext('a').firestore(),c=env.authenticatedContext('c').firestore(),mod=env.authenticatedContext('mod').firestore();
  const observations=[];
  for (const [name,success,operation] of [
    ['own cart write',true,()=>setDoc(doc(a,'carts/a'),{items:[]})],
    ['foreign cart write',false,()=>setDoc(doc(c,'carts/a'),{items:[]})],
    ['owner user bio fields remain whitelisted',true,()=>updateDoc(doc(a,'users/a'),{username:'A renamed'})],
    ['self role escalation',false,()=>updateDoc(doc(a,'users/a'),{role:'admin'})],
    ['public profile get',true,()=>getDocFromServer(doc(c,'profiles/b'))],
    ['member group message read',true,()=>getDocFromServer(doc(a,'chats/g/messages/m'))],
    ['outsider group message read',false,()=>getDocFromServer(doc(c,'chats/g/messages/m'))],
    ['own order read',true,()=>getDocFromServer(doc(a,'orders/o'))],
    ['foreign order read',false,()=>getDocFromServer(doc(c,'orders/o'))],
    ['store read preserved',true,()=>getDocFromServer(doc(a,'stores/s'))],
    ['creator cannot self-approve',false,()=>updateDoc(doc(env.authenticatedContext('b').firestore(),'videos/pending'),{moderationStatus:'approved'})],
    ['moderator moderation preserved',true,()=>updateDoc(doc(mod,'videos/rejected'),{moderationStatus:'approved'})],
    ['owner address list policy',(sessionCandidate || productionCandidate) && phase === 'hotfix',()=>getDocsFromServer(collection(a,'users/a/addresses'))],
  ]) {
    await check(phase,'regression: '+name,()=>success?assertSucceeds(operation()):assertFails(operation()));
    observations.push({name,success});
  }
  return observations;
}
async function main() {
  if(process.env.FIRESTORE_EMULATOR_HOST!=='127.0.0.1:8186')throw Error('Dedicated local emulator required');
  fs.mkdirSync(out,{recursive:true});
  const setup=async file=>initializeTestEnvironment({projectId,firestore:{host:'127.0.0.1',port:8186,rules:fs.readFileSync(path.join(__dirname,file),'utf8')}});
  let env=await setup('rules/firestore.published.rules');let baselineRegression;
  try {
    await seed(env); const a=env.authenticatedContext('a').firestore();
    for (const [name,op] of [
      ['Following list denied despite parent read',()=>getDocsFromServer(query(collection(a,'profiles/a/following'),limit(50)))],
      ['Followers list denied',()=>getDocsFromServer(collection(a,'profiles/a/followers'))],
      ['Follow status document get denied',()=>getDocFromServer(doc(a,'profiles/a/following/b'))],
      ['Follow repository first failed read',()=>setFollow(a,'a','b',true)],
      ['Unfollow repository first failed read',()=>setFollow(a,'a','b',false)],
      ['profile counter write denied',()=>updateDoc(doc(a,'profiles/b'),{followers:1})],
      ['users counter write denied',()=>updateDoc(doc(a,'users/a'),{following:1})],
      ['Following feed fails at relationships',async()=>{const s=await getDocsFromServer(collection(a,'profiles/a/following'));await getDocsFromServer(exactQuery(a,s.docs.map(d=>d.id)));}],
    ]) await check('published-repro',name,()=>assertFails(op()));
    await check('published-repro','legacy root arbitrary write reproducible',()=>assertSucceeds(setDoc(doc(a,'following/forged'),{actorId:'b',targetId:'c'})));
    baselineRegression=await regression(env,'published');
  } finally {await env.cleanup();}
  env=await setup(productionCandidate ? 'firestore.production-candidate.rules' : sessionCandidate ? 'rules/firestore.auth-session-hotfix.rules' : 'rules/firestore.follow-hotfix.rules');
  try {
    await seed(env);
    const a=env.authenticatedContext('a').firestore(),b=env.authenticatedContext('b').firestore(),c=env.authenticatedContext('c').firestore(),guest=env.unauthenticatedContext().firestore();
    for (const [name,op] of [
      ['own Following exact query',()=>getDocsFromServer(query(collection(a,'profiles/a/following'),limit(50)))],
      ['own Followers exact query',()=>getDocsFromServer(query(collection(b,'profiles/b/followers'),limit(50)))],
      ['own relation status get',()=>getDocFromServer(doc(a,'profiles/a/following/b'))],
      ['authenticated public-profile graph read',()=>getDocsFromServer(collection(c,'profiles/b/followers'))],
      ['private graph owner can read',()=>getDocsFromServer(collection(env.authenticatedContext('private-user').firestore(),'profiles/private-user/followers'))],
      ['public Follow author query',()=>getDocsFromServer(exactQuery(a,['b']))],
      ['public For You query unchanged',()=>getDocsFromServer(exactQuery(a))],
      ['guest public feed query',()=>getDocsFromServer(exactQuery(guest))],
      ['owner pending video read preserved',()=>getDocFromServer(doc(b,'videos/pending'))],
    ])await check('hotfix',name,()=>assertSucceeds(op()));
    await check('hotfix','idempotent repeated Follow with derived counters',async()=>{
      await setFollow(a,'a','b',true);await setFollow(a,'a','b',true);
      if(await count(a,'a','following')!==1||await count(b,'b','followers')!==1)throw Error('Counter drift');
      if((await getDocFromServer(doc(a,'users/a'))).data().following!==654)throw Error('Stored counter unexpectedly rewritten');
    });
    await check('hotfix','concurrent same-UID clients follow once',async()=>{
      await Promise.all([setFollow(a,'a','c',true),setFollow(env.authenticatedContext('a').firestore(),'a','c',true)]);
      if(await count(a,'a','following')!==2||await count(c,'c','followers')!==1)throw Error('Concurrent count drift');
    });
    await check('hotfix','unfollow twice leaves zero, no negative counters',async()=>{
      await setFollow(a,'a','b',false);await setFollow(a,'a','b',false);
      if((await getDocFromServer(doc(a,'profiles/a/following/b'))).exists()||(await getDocFromServer(doc(b,'profiles/b/followers/a'))).exists()||await count(b,'b','followers')!==0)throw Error('Unfollow drift');
    });
    await check('hotfix','follow after unfollow succeeds',()=>assertSucceeds(setFollow(a,'a','b',true)));
    await check('hotfix','follow/unfollow competing transactions remain mirrored',async()=>{
      await Promise.all([setFollow(a,'a','b',true),setFollow(env.authenticatedContext('a').firestore(),'a','b',false)]);
      if((await getDocFromServer(doc(a,'profiles/a/following/b'))).exists()!==(await getDocFromServer(doc(b,'profiles/b/followers/a'))).exists())throw Error('Split graph');
    });
    for (const [name,op] of [
      ['guest graph write denied',()=>setFollow(guest,'a','b',true)],
      ['impersonated follow denied',()=>setFollow(c,'a','b',true)],
      ['impersonated unfollow denied',()=>setFollow(c,'a','c',false)],
      ['self follow denied',()=>setFollow(a,'a','a',true)],
      ['reserved sentinel follow denied',()=>setFollow(a,'a','dump',true)],
      ['banned actor denied',()=>setFollow(env.authenticatedContext('banned').firestore(),'banned','b',true)],
      ['banned target denied',()=>setFollow(a,'a','banned',true)],
      ['one-sided Following create denied',()=>setDoc(doc(a,'profiles/a/following/private-user'),{userID:'private-user'})],
      ['one-sided Followers create denied',()=>setDoc(doc(a,'profiles/private-user/followers/a'),{userID:'a'})],
      ['one-sided delete denied',async()=>{await setFollow(a,'a','b',true);const batch=writeBatch(a);batch.delete(doc(a,'profiles/b/followers/a'));await batch.commit();}],
      ['arbitrary profile counter denied',()=>updateDoc(doc(a,'profiles/b'),{followers:99999})],
      ['negative own profile counter denied',()=>updateDoc(doc(a,'profiles/a'),{following:-1})],
      ['users mirror counter denied',()=>updateDoc(doc(a,'users/a'),{following:99999})],
      ['private users flag graph list denied',()=>getDocsFromServer(collection(c,'profiles/private-user/following'))],
      ['private profiles flag graph list denied',()=>getDocsFromServer(collection(c,'profiles/private-profile/followers'))],
      ['guest graph list denied',()=>getDocsFromServer(collection(guest,'profiles/b/followers'))],
      ['legacy root create denied',()=>setDoc(doc(a,'following/new-forged'),{actorId:'b'})],
      ['legacy root update denied',()=>updateDoc(doc(a,'following/forged'),{actorId:'c'})],
    ])await check('hotfix-negative',name,()=>assertFails(op()));
    // Explicit batch tests verify rejection rolls back both mirrors as well.
    for(const field of ['role','email','followers','following']) {
      await check('hotfix-negative',`Follow batch cannot mutate unrelated ${field}`,async()=>{
        const batch=writeBatch(a);batch.set(doc(a,'profiles/a/following/private-profile'),{userID:'private-profile'});batch.set(doc(a,'profiles/private-profile/followers/a'),{userID:'a'});
        batch.update(doc(a,'users/b'),{[field]:field==='followers'||field==='following'?100:'malicious'});
        await assertFails(batch.commit());
        if((await getDocFromServer(doc(a,'profiles/a/following/private-profile'))).exists())throw Error('Rejected batch leaked relation');
      });
    }
    await check('hotfix-negative','arbitrary metadata / mismatch denied',async()=>{
      const batch=writeBatch(a);batch.set(doc(a,'profiles/a/following/b'),{userID:'c',role:'admin'});batch.set(doc(a,'profiles/b/followers/a'),{userID:'a'});await assertFails(batch.commit());
    });
    await check('hotfix-negative','deleting one existing side denied',async()=>{
      await setFollow(a,'a','b',true);const batch=writeBatch(a);batch.delete(doc(a,'profiles/a/following/b'));await assertFails(batch.commit());
    });
    await check('hotfix-negative','guest direct pair write denied without repository reads',async()=>{
      const batch=writeBatch(guest);batch.set(doc(guest,'profiles/a/following/b'),{userID:'b'});batch.set(doc(guest,'profiles/b/followers/a'),{userID:'a'});await assertFails(batch.commit());
    });
    await check('hotfix-negative','legacy root third-party delete denied',async()=>{
      const batch=writeBatch(c);batch.delete(doc(c,'following/forged'));await assertFails(batch.commit());
    });
    for(const id of ['private','hidden','inactive','deleted','pending','rejected','missingPublic','missingStatus']) {
      await check('hotfix-negative',`outsider cannot read ${id} video`,()=>assertFails(getDocFromServer(doc(a,`videos/${id}`))));
    }
    await check('hotfix','follow private target does not reveal private graph/video',async()=>{
      await setFollow(a,'a','private-user',true);
      await assertFails(getDocsFromServer(collection(a,'profiles/private-user/following')));
    });
    await check('hotfix','repair legacy one-sided relation atomically',async()=>{
      await env.withSecurityRulesDisabled(ctx=>setDoc(doc(ctx.firestore(),'profiles/a/following/private-profile'),{userID:'private-profile'}));
      await setFollow(a,'a','private-profile',true);
      if(!(await getDocFromServer(doc(env.authenticatedContext('private-profile').firestore(),'profiles/private-profile/followers/a'))).exists())throw Error('Mirror missing');
    });
    await check('hotfix','unfollow orphaned deleted target',async()=>{
      await env.withSecurityRulesDisabled(async ctx=>{await setDoc(doc(ctx.firestore(),'profiles/a/following/deleted-account'),{userID:'deleted-account'});await setDoc(doc(ctx.firestore(),'profiles/deleted-account/followers/a'),{userID:'a'});});
      await setFollow(a,'a','deleted-account',false);
    });
    const after=await regression(env,'hotfix');
    const unchanged = observations => observations.filter(x => x.name !== 'owner address list policy');
    if(JSON.stringify(unchanged(after))!==JSON.stringify(unchanged(baselineRegression)))throw Error('Unrelated policy outcomes changed');
  } finally {await env.cleanup();fs.writeFileSync(path.join(out,'rules-results.json'),JSON.stringify(results,null,2));}
  console.log(`FULL PUBLISHED/FOLLOW HOTFIX: ${results.length} PASS; no production deployment`);
}
main().catch(e=>{console.error(e);fs.writeFileSync(path.join(out,'rules-results.json'),JSON.stringify(results,null,2));process.exitCode=1;});
