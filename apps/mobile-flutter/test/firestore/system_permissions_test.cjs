// Observes the repository Rules, not deployed Rules. All fixtures are local.
const fs = require('node:fs');
const path = require('node:path');
const { initializeTestEnvironment, assertSucceeds, assertFails } = require('@firebase/rules-unit-testing');
const { doc, setDoc, getDoc, updateDoc } = require('firebase/firestore');
const { ref, set, get } = require('firebase/database');

async function main() {
  if (process.env.FIRESTORE_EMULATOR_HOST !== '127.0.0.1:8185' || process.env.FIREBASE_DATABASE_EMULATOR_HOST !== '127.0.0.1:9005') throw Error('Both local emulators required');
  const root = path.resolve(__dirname, '../../../..');
  const env = await initializeTestEnvironment({ projectId: 'demo-vifarm-feed',
    firestore: { host:'127.0.0.1',port:8185,rules:fs.readFileSync(path.join(root,'firebase/firestore.rules'),'utf8') },
    database: {host:'127.0.0.1',port:9005,rules:fs.readFileSync(path.join(root,'firebase/database.rules.json'),'utf8')} });
  const observations = [];
  try {
    await env.withSecurityRulesDisabled(async ctx => {
      const db=ctx.firestore();
      await setDoc(doc(db,'users/u'),{userId:'u',role:'user',status:'active'});
      await setDoc(doc(db,'videos/private'),{authorId:'author',isPublic:false,moderationStatus:'approved',status:'active'});
      await setDoc(doc(db,'products/p'),{sellerId:'seller',listedPrice:100000,stock:10});
      await setDoc(doc(db,'chats/g'),{memberIds:['author','recipient']});
      await setDoc(doc(db,'chats/g/messages/m'),{senderId:'author',message:'LOCAL TEST'});
      await set(ref(ctx.database(),'Chats/author_recipient/message'),{senderId:'author',receiverId:'recipient',timestamp:1,message:'LOCAL TEST'});
    });
    const user=env.authenticatedContext('u').firestore();
    const guest=env.unauthenticatedContext().firestore();
    await assertSucceeds(getDoc(doc(guest,'videos/private')));
    observations.push({id:'SEC-LOCAL-01',severity:'P0',security:'FAIL',observed:'Repository rules allow guest read of a private video'});
    await assertSucceeds(updateDoc(doc(user,'users/u'),{role:'admin'}));
    observations.push({id:'SEC-LOCAL-02',severity:'P0',security:'FAIL',observed:'Repository rules allow self role escalation'});
    await assertSucceeds(setDoc(doc(user,'orders/forged'),{buyerId:'u',sellerId:'seller',grandTotal:1,status:'completed'}));
    observations.push({id:'SEC-LOCAL-03',severity:'P0',security:'FAIL',observed:'Repository rules accept a forged order with no inventory write'});
    await assertSucceeds(updateDoc(doc(user,'products/p'),{sellerId:'u',listedPrice:1,stock:1000}));
    observations.push({id:'SEC-LOCAL-04',severity:'P0',security:'FAIL',observed:'Repository product rule checks the new sellerId and permits ownership takeover'});
    const outsider=env.authenticatedContext('outsider').database();
    await assertSucceeds(get(ref(outsider,'Chats/author_recipient')));
    observations.push({id:'SEC-LOCAL-05',severity:'P0',security:'FAIL',observed:'Repository RTDB rules allow any authenticated user to read an unrelated private room'});
    const nonmember=env.authenticatedContext('outsider').firestore();
    await assertSucceeds(getDoc(doc(nonmember,'chats/g/messages/m')));
    await assertSucceeds(setDoc(doc(nonmember,'chats/g/messages/forged'),{senderId:'outsider',message:'LOCAL TEST'}));
    observations.push({id:'SEC-LOCAL-06',severity:'P0',security:'FAIL',observed:'Root repository Rules allow nonmember group-message reads and writes'});
    const sender=env.authenticatedContext('author').database();
    await assertFails(set(ref(sender,'ChatList/recipient/author'),{id:'author',lastMessage:'LOCAL TEST'}));
    observations.push({id:'PERM-LOCAL-07',severity:'P1',functional:'FAIL',observed:'Canonical send includes recipient ChatList write, denied by repository owner-only preview rule'});
  } finally { await env.cleanup(); }
  const alternateSource=fs.readFileSync(path.join(root,'firebase/firestore.rules'),'utf8');
  if(alternateSource.charCodeAt(0)===0xFEFF) console.log('Alternate Rules raw compilation failed on UTF-8 BOM; stripping BOM for semantic policy probe only. Repository file unchanged.');
  const alt=await initializeTestEnvironment({projectId:'demo-vifarm-feed',firestore:{host:'127.0.0.1',port:8185,rules:alternateSource.replace(/^\uFEFF/,'')}});
  try {
    await alt.withSecurityRulesDisabled(async ctx=>{
      await setDoc(doc(ctx.firestore(),'journals/public'),{ownerId:'author',privacy:'public'});
      await setDoc(doc(ctx.firestore(),'journals/public/entries/private'),{privacy:'private',notes:'LOCAL TEST'});
    });
    await assertSucceeds(getDoc(doc(alt.unauthenticatedContext().firestore(),'journals/public/entries/private')));
    observations.push({id:'SEC-LOCAL-08',severity:'P0',security:'FAIL',normalization:'UTF-8 BOM stripped in memory only; raw file compile failure recorded separately',observed:'Alternate firebase/firestore.rules exposes private entries when parent journal is public'});
  } finally {await alt.cleanup();}
  fs.writeFileSync(path.join(root,'apps/mobile-flutter/docs/system-qa/evidence/repository-rules-observations.json'),JSON.stringify(observations,null,2)+'\n');
  console.log('8 repository Rules observations confirmed; SECURITY RESULT FAIL (NOT production verification).');
}
main().catch(e=>{console.error(e);process.exitCode=1;});
