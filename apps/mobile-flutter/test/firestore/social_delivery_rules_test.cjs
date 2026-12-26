// Local demo fixtures, not production data or Admin-bypass acceptance.
const fs = require('node:fs');
const path = require('node:path');
const { initializeTestEnvironment, assertSucceeds, assertFails } = require('@firebase/rules-unit-testing');
const { doc, collection, getDoc, getDocs, setDoc, updateDoc, writeBatch, query, limit } = require('firebase/firestore');
async function main() {
  if (process.env.FIRESTORE_EMULATOR_HOST !== '127.0.0.1:8185') throw Error('Local emulator required');
  const env = await initializeTestEnvironment({projectId:'demo-vifarm-feed',firestore:{host:'127.0.0.1',port:8185,
    rules:fs.readFileSync(path.join(__dirname,'social_delivery_contract.rules'),'utf8')}});
  let count = 0;
  const check = async (name, fn) => { await fn(); count++; console.log('PASS '+name); };
  try {
    await env.withSecurityRulesDisabled(async ctx => {
      for (const uid of ['a','b','c']) {
        await setDoc(doc(ctx.firestore(),`profiles/${uid}`),{username:uid,isPrivate:false});
        await setDoc(doc(ctx.firestore(),`users/${uid}`),{role:'user'});
      }
      await setDoc(doc(ctx.firestore(),'stores/s'),{ownerId:'b',status:'approved'});
    });
    const a=env.authenticatedContext('a').firestore(), b=env.authenticatedContext('b').firestore(),
      c=env.authenticatedContext('c').firestore(), guest=env.unauthenticatedContext().firestore();
    const follow = db => { const batch=writeBatch(db); batch.set(doc(db,'profiles/a/following/b'),{userID:'b'}); batch.set(doc(db,'profiles/b/followers/a'),{userID:'a'}); return batch.commit(); };
    await check('atomic A follows B',()=>assertSucceeds(follow(a)));
    await check('A Following list exact limited query',()=>assertSucceeds(getDocs(query(collection(a,'profiles/a/following'),limit(50)))));
    await check('B Followers list',()=>assertSucceeds(getDocs(query(collection(b,'profiles/b/followers'),limit(50)))));
    await check('public author profile get hydration',()=>assertSucceeds(getDoc(doc(a,'profiles/b'))));
    await check('repeat deterministic Follow remains idempotent',()=>assertSucceeds(follow(a)));
    if ((await getDocs(collection(a,'profiles/a/following'))).size!==1) throw Error('Duplicate relation');
    await check('outsider relation list denied',()=>assertFails(getDocs(collection(c,'profiles/a/following'))));
    await check('outsider cannot impersonate A follow',()=>assertFails(follow(c)));
    await check('one-sided relation write denied',()=>assertFails(setDoc(doc(a,'profiles/a/following/c'),{userID:'c'})));
    await check('cross-user profile counter write denied',()=>assertFails(updateDoc(doc(a,'profiles/b'),{followers:999})));
    const unfollow=writeBatch(a); unfollow.delete(doc(a,'profiles/a/following/b')); unfollow.delete(doc(a,'profiles/b/followers/a'));
    await check('atomic unfollow',()=>assertSucceeds(unfollow.commit()));
    await check('empty own Following remains accessible',async()=>{const snap=await assertSucceeds(getDocs(collection(a,'profiles/a/following'))); if(snap.size!==0)throw Error('Not empty');});
    const address={id:'home',userId:'a',recipientName:'Test recipient',phone:'0900000000',province:'Test province',ward:'Test ward',district:'',detailAddress:'TEST ONLY',isDefault:true,createdAt:1,updatedAt:1};
    const save=writeBatch(a); save.set(doc(a,'users/a/addresses/home'),address); save.update(doc(a,'users/a'),{defaultDeliveryAddressId:'home',addressBookUpdatedAt:1});
    await check('owner saves private address plus pointer atomically',()=>assertSucceeds(save.commit()));
    await check('owner address list',()=>assertSucceeds(getDocs(collection(a,'users/a/addresses'))));
    await check('other user address get denied',()=>assertFails(getDoc(doc(b,'users/a/addresses/home'))));
    await check('other user address list denied',()=>assertFails(getDocs(collection(b,'users/a/addresses'))));
    await check('guest address read denied',()=>assertFails(getDoc(doc(guest,'users/a/addresses/home'))));
    await check('other user address update denied',()=>assertFails(updateDoc(doc(b,'users/a/addresses/home'),{phone:'0999999999'})));
    await check('other user address delete denied',async()=>{const batch=writeBatch(b);batch.delete(doc(b,'users/a/addresses/home'));await assertFails(batch.commit());});
    await check('address flow cannot escalate role',()=>assertFails(updateDoc(doc(a,'users/a'),{role:'admin'})));
    const config={methods:[{id:'farm_pickup',fee:0}],provinces:[],pickupAddress:'Test farm',conditions:'',revision:1};
    await check('owner shipping config update',()=>assertSucceeds(updateDoc(doc(b,'stores/s'),{shippingConfiguration:config})));
    await check('buyer cannot edit shipping config',()=>assertFails(updateDoc(doc(a,'stores/s'),{shippingConfiguration:config})));
    await check('buyer cannot create untrusted order',()=>assertFails(setDoc(doc(a,'orders/forged'),{buyerId:'a',sellerId:'b',grandTotal:0})));
    console.log(`SOCIAL DELIVERY CONTRACT: ${count} PASS; proposed fixture only, no Published verification`);
  } finally { await env.cleanup(); }
}
main().catch(e=>{console.error(e);process.exitCode=1;});
