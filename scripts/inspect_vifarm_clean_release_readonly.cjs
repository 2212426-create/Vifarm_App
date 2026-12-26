'use strict';
// Server-only, registry-locked inventory. No write APIs, workers, media fetches
// or global collection scans. Query truncation/error is never treated as empty.
const fs=require('node:fs'),path=require('node:path'),crypto=require('node:crypto'),{createRequire}=require('node:module');
const {scope,root,evidence}=require('./clean_release_scope.cjs');
const load=createRequire(path.join(root,'services/application-api/package.json'));
const fields=['ownerId','createdBy','authorId','actorUid','recipientUid','targetUid','userId','buyerId','sellerId','storeId','status','lifecycleState','privacy','closed','ownershipRevision','memberIds','isPublic','moderationStatus','mediaState','analysisStatus','revision','version','weight','startsAt','endsAt','productId','quoteId','orderId','checkoutId','receiptPath','documentIds','relatedJournalId','contractVersion','assetVersion','sourcePublicId'];
function typed(v){
 if(v===null)return ['null'];if(Buffer.isBuffer(v)||v instanceof Uint8Array)return ['bytes',Buffer.from(v).toString('base64')];
 if(v instanceof Date)return ['date',v.toISOString()];if(v?.constructor?.name==='Timestamp'&&typeof v.seconds==='number'&&typeof v.nanoseconds==='number')return ['timestamp',v.seconds,v.nanoseconds];
 if(v?.constructor?.name==='DocumentReference'&&v.firestore&&typeof v.path==='string')return ['reference',v.path];
 if(v?.constructor?.name==='GeoPoint')return ['geopoint',v.latitude,v.longitude];
 if(Array.isArray(v))return ['array',v.map(typed)];
 if(typeof v==='object'){if(Object.getPrototypeOf(v)!==Object.prototype&&Object.getPrototypeOf(v)!==null)throw Error('Unknown Firestore type');return ['map',Object.keys(v).sort().map(k=>[k,typed(v[k])])];}
 if(['string','boolean','number','bigint'].includes(typeof v))return [typeof v,Object.is(v,-0)?'-0':typeof v==='number'&&!Number.isFinite(v)||typeof v==='bigint'?String(v):v];
 throw Error('Unknown Firestore value');
}
function summary(d){
 const v=d.data()??{};
 return {path:d.ref.path,exists:d.exists,updateTime:d.updateTime?.toDate().toISOString()??null,versionStamp:d.updateTime?typed(d.updateTime):null,
  fields:Object.fromEntries(fields.filter(k=>Object.hasOwn(v,k)).map(k=>[k,typed(v[k])])),fieldNames:Object.keys(v).sort(),
  snapshotSha256:crypto.createHash('sha256').update(JSON.stringify(typed(v))).digest('hex')};
}
async function pool(items,fn){let cursor=0;await Promise.all(Array.from({length:Math.min(4,items.length)},async()=>{while(cursor<items.length){const i=cursor++;await fn(items[i]);}}));}
async function main(){
 const plan=scope();
 if(['--check-scope','--manifest'].includes(process.argv[2])){
  fs.writeFileSync(path.join(evidence,'clean-release-locked-read-plan.json'),JSON.stringify({scopeSha256:plan.lockedHash,registeredPaths:plan.paths,dependencyQueries:plan.queries,rtdbReads:plan.rtdb},null,2));
  console.log(JSON.stringify({status:'LOCKED_SCOPE_VALID',registeredPaths:68,scopeSha256:plan.lockedHash,dependencyQueries:plan.queries.length,rtdbReads:plan.rtdb.length,databaseWrites:0}));return;
 }
 if(process.argv[2]!=='mytiktokclone-f9789')throw Error('Exact project required');
 for(const key of ['FIRESTORE_EMULATOR_HOST','FIREBASE_DATABASE_EMULATOR_HOST','FIREBASE_AUTH_EMULATOR_HOST','FIREBASE_CONFIG'])if(process.env[key])throw Error('Mixed/emulator environment refused');
 const {initializeApp,applicationDefault,deleteApp}=load('firebase-admin/app');
 const app=initializeApp({projectId:'mytiktokclone-f9789',databaseURL:'https://mytiktokclone-f9789-default-rtdb.firebaseio.com',credential:applicationDefault()},'clean-release-locked-server-read');
 const db=load('firebase-admin/firestore').getFirestore(app),rtdb=load('firebase-admin/database').getDatabase(app);
 const result={projectId:'mytiktokclone-f9789',scopeSha256:plan.lockedHash,startedAt:new Date().toISOString(),databaseWrites:0,mediaRequests:0,registered:[],children:[],queries:[],rtdb:[],auth:[],notificationCandidates:[],errors:[],limits:['No claim about inbound references outside the locked predicates','Media assets: registered metadata only, no provider download/delete','Unregistered dependents are not automatically acceptance data']};
 const output=path.join(evidence,'clean-release-server-audit.json');
 const save=()=>fs.writeFileSync(output,JSON.stringify(result,null,2));
 const timeout=setTimeout(()=>{result.status='PARTIAL_TIMEOUT';save();console.log(JSON.stringify({status:result.status,output,databaseWrites:0}));process.exit(1)},55000);
 let docBudget=2500;
 async function guarded(label,fn){try{await fn();}catch(e){result.errors.push({scope:label,code:e.code??null,name:e.name??'Error'});}}
 try{
  // ADC SDK reads go to Firestore/RTDB servers, not client offline cache.
  await pool(plan.paths.filter(p=>!p.includes(':')),p=>guarded(p,async()=>{
   const ref=db.doc(p),snap=await ref.get();result.registered.push(summary(snap));
   if(p.split('/').length!==2)return;
   for(const collection of await ref.listCollections()){
    const items=await collection.limit(101).get();docBudget-=items.size;if(docBudget<0)throw Error('Dependency document budget exhausted');
    result.children.push({path:collection.path,complete:items.size<101,docs:items.docs.map(summary)});
    // Registration requests may contain document refs one level further down.
    if(p.startsWith('store_registration_private/'))for(const item of items.docs)for(const nested of await item.ref.listCollections()){
     const children=await nested.limit(101).get();docBudget-=children.size;if(docBudget<0)throw Error('Dependency document budget exhausted');
     result.children.push({path:nested.path,complete:children.size<101,docs:children.docs.map(summary)});
    }
   }
  }));
  await pool(plan.queries,q=>guarded(q.collection+':'+q.field+':'+q.value,async()=>{
   const snap=await db.collection(q.collection).where(q.field,q.op,q.value).limit(q.limit).get();docBudget-=snap.size;if(docBudget<0)throw Error('Dependency document budget exhausted');
   let docs=snap.docs;
   const itemCheck=q.reason.startsWith('bounded seller');
   let unknownItemSchemas=0;
   if(itemCheck)docs=docs.filter(d=>{const items=d.data().items;if(!Array.isArray(items)){unknownItemSchemas++;return false;}return items.some(i=>plan.products.includes(i.productId));});
   result.queries.push({...q,complete:snap.size<q.limit,matchedDocuments:snap.size,unknownItemSchemas,docs:docs.map(summary)});
  }));
  await pool(plan.rtdb,q=>guarded('RTDB:'+q.path,async()=>{
   const ref=rtdb.ref(q.path),snap=await(q.exact?ref:ref.orderByKey().limitToLast(q.limit)).get(),raw=snap.val();
   const values=q.exact?(raw?[[q.path.split('/').at(-1),raw]]:[]):raw&&typeof raw==='object'?Object.entries(raw):[];
   const rows=values.map(([id,v])=>({id,keys:v&&typeof v==='object'?Object.keys(v).sort():[],fields:v&&typeof v==='object'?Object.fromEntries(['action','fromUid','actorUid','recipientUid','targetUid','sender','receiver','senderId','receiverId','type','videoId','orderId','quoteId','roomId','messageId','isRead','status','timestamp'].filter(k=>Object.hasOwn(v,k)).map(k=>[k,v[k]])):{scalar:v}}));
   result.rtdb.push({...q,exists:snap.exists(),complete:q.exact||rows.length<q.limit,snapshotSha256:crypto.createHash('sha256').update(JSON.stringify(typed(raw))).digest('hex'),rows});
   const recipient=q.path.split('/')[1];
   if(q.path.startsWith('Notifications/')&&plan.pair.includes(recipient))for(const row of rows){
    const actor=row.fields.fromUid;
    if(String(row.fields.action)==='0'&&plan.pair.includes(actor)&&actor!==recipient){
     const profile=await db.doc('profiles/'+actor).get(),account=await db.doc('users/'+actor).get();
     result.notificationCandidates.push({id:row.id,path:q.path+'/'+row.id,recipientUid:recipient,actorUid:actor,isRead:row.fields.isRead===true,profileExists:profile.exists,accountStatus:account.data()?.status??null,verifiedTarget:profile.exists&&account.exists&&['active','warned'].includes(account.data()?.status??'active')&&(account.data()?.lifecycleState??'active')==='active'});
    }
   }
  }));
  await pool(plan.oldUsers,uid=>guarded('Auth:'+uid,async()=>{const u=await load('firebase-admin/auth').getAuth(app).getUser(uid);result.auth.push({uid,disabled:u.disabled,providerIds:u.providerData.map(p=>p.providerId)});}));
  result.status=result.errors.length||result.children.some(c=>!c.complete)||result.queries.some(q=>!q.complete||q.unknownItemSchemas)||result.rtdb.some(q=>!q.complete)?'PARTIAL_REQUIRES_REVIEW':'BOUNDED_SERVER_READ_COMPLETE';
  result.completedAt=new Date().toISOString();save();
  if(result.status!=='BOUNDED_SERVER_READ_COMPLETE')process.exitCode=1;
  console.log(JSON.stringify({status:result.status,registeredDocuments:result.registered.length,childCollections:result.children.length,dependencyQueries:result.queries.length,rtdbPaths:result.rtdb.length,authAccounts:result.auth.length,errors:result.errors,notificationCandidates:result.notificationCandidates,scopeSha256:plan.lockedHash,databaseWrites:0,output}));
 }finally{clearTimeout(timeout);save();await deleteApp(app);}
}
module.exports={typed,summary};
if(require.main===module)main().catch(e=>{console.error(JSON.stringify({status:'READ_BLOCKED',code:e.code??null,name:e.name,databaseWrites:0}));process.exitCode=1});
