// Full candidate policy, authenticated client SDK assertions; demo Emulator only.
const fs=require('node:fs'),path=require('node:path'),crypto=require('node:crypto');
const {initializeTestEnvironment,assertSucceeds,assertFails}=require('@firebase/rules-unit-testing');
const {doc,collection,getDocFromServer,getDocsFromServer,setDoc,updateDoc,deleteDoc,writeBatch,getCountFromServer,query,where}=require('firebase/firestore');
const root=path.resolve(__dirname,'../..'),out=path.join(root,'docs/system-qa/evidence/auth-session');
fs.mkdirSync(out,{recursive:true});
const results=[];
async function test(name,fn){await fn();results.push({name,status:'PASS'});console.log('PASS '+name);}
const profile=uid=>({userId:uid,username:uid,fullname:uid,avatar:'',bio:'',followers:0,following:0,likes:0,isPrivate:false,birthdate:'',searchPrefixes:[uid]});
const account=uid=>({userId:uid,username:uid,role:'user',status:'active',isPrivate:false});
const address=(uid,id)=>({id,userId:uid,recipientName:'Test Recipient',phone:'0900000000',province:'Test province',district:'',ward:'Test ward',detailAddress:'Test only',isDefault:false,createdAt:1,updatedAt:1});
async function main(){
 if(process.env.FIRESTORE_EMULATOR_HOST!=='127.0.0.1:8186')throw Error('Dedicated demo Emulator required');
 const rules=fs.readFileSync(path.join(__dirname,'rules/firestore.auth-session-hotfix.rules'));
 const env=await initializeTestEnvironment({projectId:'demo-vifarm-auth-session',firestore:{host:'127.0.0.1',port:8186,rules:rules.toString()}});
 try{
  await env.clearFirestore();
  await env.withSecurityRulesDisabled(async ctx=>{const db=ctx.firestore();for(const uid of ['a','b']){await setDoc(doc(db,'users/'+uid),account(uid));await setDoc(doc(db,'profiles/'+uid),profile(uid));}
   await setDoc(doc(db,'videos/public'),{authorId:'b',isPublic:true,moderationStatus:'approved',status:'active'});
   await setDoc(doc(db,'videos/private'),{authorId:'b',isPublic:false,moderationStatus:'approved',status:'active'});
   await setDoc(doc(db,'stores/b'),{storeId:'b',ownerId:'b',status:'approved'});
  });
  const a=env.authenticatedContext('a').firestore(),b=env.authenticatedContext('b').firestore(),guest=env.unauthenticatedContext().firestore(),n=env.authenticatedContext('new').firestore();
  await test('new account and profile atomic bootstrap',async()=>{const batch=writeBatch(n);batch.set(doc(n,'users/new'),account('new'));batch.set(doc(n,'profiles/new'),profile('new'));await assertSucceeds(batch.commit());});
  await test('read own bootstrap docs from server',async()=>{await assertSucceeds(getDocFromServer(doc(a,'users/a')));await assertSucceeds(getDocFromServer(doc(a,'profiles/a')));});
  await test('legacy profile missing optional fields can edit own bio without migration',async()=>{
    await env.withSecurityRulesDisabled(async ctx=>{await setDoc(doc(ctx.firestore(),'users/legacy'),account('legacy'));await setDoc(doc(ctx.firestore(),'profiles/legacy'),{username:'Legacy'});});
    const db=env.authenticatedContext('legacy').firestore();await assertSucceeds(updateDoc(doc(db,'profiles/legacy'),{bio:'Legacy bio'}));
  });
  await test('oversized profile avatar rejected',()=>assertFails(updateDoc(doc(a,'profiles/a'),{avatarUrl:'x'.repeat(2049)})));
  await test('profile owner editable fields',()=>assertSucceeds(updateDoc(doc(a,'profiles/a'),{bio:'Owner bio',avatar:'https://example.invalid/avatar'})));
  await test('foreign profile write rejected',()=>assertFails(updateDoc(doc(b,'profiles/a'),{bio:'Forged'})));
  await test('guest profile creation rejected',()=>assertFails(setDoc(doc(guest,'profiles/guest'),profile('guest'))));
  await test('self role escalation rejected',()=>assertFails(updateDoc(doc(a,'users/a'),{role:'admin'})));
  await test('profile role injection rejected',()=>assertFails(updateDoc(doc(a,'profiles/a'),{role:'admin'})));
  await test('profile UID mutation rejected',()=>assertFails(updateDoc(doc(a,'profiles/a'),{userId:'b'})));
  await test('profile counter mutation rejected',()=>assertFails(updateDoc(doc(a,'profiles/a'),{followers:42})));
  await test('new profile forged counters rejected',async()=>{const db=env.authenticatedContext('forged').firestore();const batch=writeBatch(db);batch.set(doc(db,'users/forged'),account('forged'));batch.set(doc(db,'profiles/forged'),{...profile('forged'),followers:9});await assertFails(batch.commit());});
  await test('new profile foreign UID rejected',()=>assertFails(setDoc(doc(a,'profiles/foreign'),profile('foreign'))));
  await test('address create and server list owner',async()=>{await assertSucceeds(setDoc(doc(a,'users/a/addresses/x'),address('a','x')));await assertSucceeds(getDocsFromServer(collection(a,'users/a/addresses')));});
  await test('foreign address get and list denied',async()=>{await assertFails(getDocFromServer(doc(b,'users/a/addresses/x')));await assertFails(getDocsFromServer(collection(b,'users/a/addresses')));});
  await test('guest address list and create denied',async()=>{await assertFails(getDocsFromServer(collection(guest,'users/a/addresses')));await assertFails(setDoc(doc(guest,'users/a/addresses/y'),address('a','y')));});
  await test('foreign address CRUD denied',async()=>{await assertFails(setDoc(doc(b,'users/a/addresses/y'),address('a','y')));await assertFails(updateDoc(doc(b,'users/a/addresses/x'),{ward:'Forged'}));await assertFails(deleteDoc(doc(b,'users/a/addresses/x')));});
  await test('address owner update',()=>assertSucceeds(updateDoc(doc(a,'users/a/addresses/x'),{ward:'Updated ward',updatedAt:2})));
  await test('address forged owner rejected',()=>assertFails(setDoc(doc(a,'users/a/addresses/y'),address('b','y'))));
  await test('address malformed fields rejected',()=>assertFails(setDoc(doc(a,'users/a/addresses/y'),{...address('a','y'),phone:'bad',secret:'x'})));
  await test('address creation time immutable',()=>assertFails(updateDoc(doc(a,'users/a/addresses/x'),{createdAt:0})));
  await test('default pointer cannot target missing address',()=>assertFails(updateDoc(doc(a,'users/a'),{defaultDeliveryAddressId:'missing',addressBookUpdatedAt:2})));
  await test('set default and pointer atomically',async()=>{const batch=writeBatch(a);batch.update(doc(a,'users/a/addresses/x'),{isDefault:true,updatedAt:3});batch.update(doc(a,'users/a'),{defaultDeliveryAddressId:'x',addressBookUpdatedAt:3});await assertSucceeds(batch.commit());});
  await test('one-sided default flag rejected',()=>assertFails(setDoc(doc(a,'users/a/addresses/y'),{...address('a','y'),isDefault:true})));
  await test('cannot delete active default alone',()=>assertFails(deleteDoc(doc(a,'users/a/addresses/x'))));
  await test('cannot smuggle role with address metadata',()=>assertFails(updateDoc(doc(a,'users/a'),{defaultDeliveryAddressId:'x',addressBookUpdatedAt:4,role:'admin'})));
  await test('foreign default metadata rejected',()=>assertFails(updateDoc(doc(b,'users/a'),{defaultDeliveryAddressId:null,addressBookUpdatedAt:4})));
  await test('delete default clears pointer atomically',async()=>{const batch=writeBatch(a);batch.delete(doc(a,'users/a/addresses/x'));batch.update(doc(a,'users/a'),{defaultDeliveryAddressId:null,addressBookUpdatedAt:4});await assertSucceeds(batch.commit());});
  await test('own cart allowed; guest and foreign denied',async()=>{await assertSucceeds(setDoc(doc(a,'carts/a'),{items:[]}));await assertFails(setDoc(doc(guest,'carts/a'),{items:[]}));await assertFails(setDoc(doc(b,'carts/a'),{items:[]}));await assertFails(getDocFromServer(doc(b,'carts/a')));});
  await test('Follow pair and derived counters',async()=>{const batch=writeBatch(a);batch.set(doc(a,'profiles/a/following/b'),{userID:'b'});batch.set(doc(a,'profiles/b/followers/a'),{userID:'a'});await assertSucceeds(batch.commit());if((await getCountFromServer(collection(a,'profiles/a/following'))).data().count!==1)throw Error('Bad count');});
  await test('Follow impersonation rejected',async()=>{const batch=writeBatch(b);batch.delete(doc(b,'profiles/a/following/b'));batch.delete(doc(b,'profiles/b/followers/a'));await assertFails(batch.commit());});
  await test('Unfollow pair',async()=>{const batch=writeBatch(a);batch.delete(doc(a,'profiles/a/following/b'));batch.delete(doc(a,'profiles/b/followers/a'));await assertSucceeds(batch.commit());});
  await test('public video query; private direct read denied',async()=>{await assertSucceeds(getDocsFromServer(query(collection(guest,'videos'),where('isPublic','==',true),where('moderationStatus','==','approved'),where('status','==','active'))));await assertFails(getDocFromServer(doc(a,'videos/private')));});
  await test('seller cannot mutate foreign store',()=>assertFails(updateDoc(doc(a,'stores/b'),{storeName:'Forged'})));
 }finally{await env.cleanup();fs.writeFileSync(path.join(out,'rules-results.json'),JSON.stringify({sha256:crypto.createHash('sha256').update(rules).digest('hex'),results},null,2));}
 console.log('AUTH SESSION RULES: '+results.length+' PASS');
}
main().catch(e=>{console.error(e);process.exitCode=1});
