// Exact restored query shapes, complete existing candidate, Emulator only.
const fs=require('node:fs'),path=require('node:path'),crypto=require('node:crypto');
const {initializeTestEnvironment,assertSucceeds,assertFails}=require('@firebase/rules-unit-testing');
const {doc,collection,query,where,orderBy,documentId,limit,startAfter,getDocsFromServer,getDocFromServer,setDoc,writeBatch}=require('firebase/firestore');
const root=path.resolve(__dirname,'../..'),results=[];
async function main(){
 if(process.env.FIRESTORE_EMULATOR_HOST!=='127.0.0.1:8186')throw Error('Dedicated demo Emulator required');
 const policy=fs.readFileSync(path.join(__dirname,'firestore.production-candidate.rules'));
 const env=await initializeTestEnvironment({projectId:'demo-vifarm-search-restore',firestore:{host:'127.0.0.1',port:8186,rules:policy.toString()}});
 async function test(name,fn){await fn();results.push({name,status:'PASS'});console.log('PASS '+name);}
 try{
  await env.clearFirestore();
  await env.withSecurityRulesDisabled(async ctx=>{
   const db=ctx.firestore(),batch=writeBatch(db);
   for(let i=0;i<110;i++)batch.set(doc(db,'profiles/p'+String(i).padStart(3,'0')),{username:'Legacy '+i,fullname:'Public name'});
   batch.set(doc(db,'users/a'),{userId:'a',role:'user',status:'active'});
   batch.set(doc(db,'profiles/a/following/p001'),{userID:'p001'});
   batch.set(doc(db,'profiles/a/following/missing'),{userID:'missing'});
   batch.set(doc(db,'videos/public'),{authorId:'a',description:'Public content',isPublic:true,status:'active',moderationStatus:'approved'});
   batch.set(doc(db,'videos/private'),{authorId:'a',description:'Private content',isPublic:false,status:'active',moderationStatus:'approved'});
   batch.set(doc(db,'videos/restricted'),{authorId:'a',description:'Restricted content',isPublic:true,status:'active',moderationStatus:'copyright_restricted'});
   await batch.commit();
  });
  const guest=env.unauthenticatedContext().firestore(),a=env.authenticatedContext('a').firestore();
  await test('Public profiles legacy scan uses bounded document-ID cursor, no account/PII collection',async()=>{
   const first=await assertSucceeds(getDocsFromServer(query(collection(guest,'profiles'),orderBy(documentId()),limit(50))));
   const next=await assertSucceeds(getDocsFromServer(query(collection(guest,'profiles'),orderBy(documentId()),startAfter(first.docs.at(-1)),limit(50))));
   if(first.size!==50||next.size!==50||first.metadata.fromCache||next.metadata.fromCache)throw Error('Bad server pages');
   const ids=new Set(first.docs.map(x=>x.id));if(next.docs.some(x=>ids.has(x.id)))throw Error('Repeated cursor');
   await assertFails(getDocsFromServer(collection(guest,'users')));
  });
  await test('Restored public-video scan proves moderation/privacy/status before fetching',async()=>{
   const s=await assertSucceeds(getDocsFromServer(query(collection(guest,'videos'),where('isPublic','==',true),where('status','==','active'),where('moderationStatus','==','approved'),orderBy(documentId()),limit(50))));
   if(s.docs.map(x=>x.id).join(',')!=='public')throw Error('Invalid result');
   await assertFails(getDocFromServer(doc(guest,'videos/private')));await assertFails(getDocFromServer(doc(guest,'videos/restricted')));
  });
  await test('Historical UID batch resolver can read public member metadata with missing member',async()=>{
   const rel=await assertSucceeds(getDocsFromServer(query(collection(a,'profiles/a/following'),limit(51))));
   const ids=rel.docs.map(x=>x.id);
   const members=await assertSucceeds(getDocsFromServer(query(collection(a,'profiles'),where(documentId(),'in',ids))));
   if(members.size!==1||members.docs[0].id!=='p001')throw Error('Unexpected member metadata');
  });
 }finally{
  await env.cleanup();
  fs.writeFileSync(path.join(root,'docs/system-qa/evidence/search-follow-restore/search-contract.json'),JSON.stringify({sha256:crypto.createHash('sha256').update(policy).digest('hex'),results},null,2));
 }
 console.log('SEARCH RESTORE CONTRACT: '+results.length+' PASS');
}
main().catch(e=>{console.error(e);process.exitCode=1});
