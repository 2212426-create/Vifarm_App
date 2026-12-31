'use strict';
// Read-only host inventory. ADC stays in its existing Windows location.
const fs = require('node:fs');
const path = require('node:path');
const crypto = require('node:crypto');
const PROJECT = 'mytiktokclone-f9789';
const COLLECTIONS = 'users profiles username_keys videos likes comments reports stores products carts orders quote_requests chats social_events notification_outbox application_events analytics_daily campaigns user_interests farm_journals journals saved_videos saved_techniques ads analysis_requests copyright_appeals moderation_audit_logs analysis_results'.split(' ');
const BRANCHES = 'ChatMembers Chats ChatList Notifications account_access security_controls chat_delivery_events presence typing Users server_config'.split(' ');
const FIELDS = new Set(('userId uid authorId senderId receiverId createdBy ownerId ownershipRevision sellerId buyerId storeId productId videoId commentId parentId quoteId checkoutId receiptPath contractVersion inventoryState inventoryReserved status lifecycleState role isPrivate isPublic moderationStatus mediaState analysisStatus assetVersion analysisGeneration timestamp createdAt updatedAt updatedAtMs createdAtMs reviewedAt restrictedAtMs expiresAt expiresAtMs issuedAtMs startsAt endsAt version revision offer acceptedQuote items variants variantId quantity stock minOrderQuantity quantityStep isDecimalAllowed listedPrice referencePrice saleType price unit name username fullname email phone contactPhone deliveryAddress deliveryAddressSnapshot address addresses latitude longitude location region category description content message type lastMessage lastMessageType messageId roomId memberIds isGroup groupName closed isRead seenBy totalLikes totalComments totalReplies watchCount followers following likes replyIds isDeleted deletedAt hashtags taggedProductIds searchPrefixes images videoUri sourceVideoUri playbackUrl thumbnailUri thumbnailUrl avatar avatarUrl photoUrl title topic crop growthStage relatedJournalId allowDownload allowDuet isSponsored isCopyrightProtected copyrightProtectionStatus copyrightProtectionRequested provenance originDescription qualityDescription verificationStatus operatingStatus shippingConfiguration shippingMethods methods id fee pickupAddress provinces conditions preparationTime shippingMethod shippingMethodName shippingFee itemTotal grandTotal paymentMethod shipmentTimeline first second verified schemaVersion epoch securityEpoch sequence allowed tokensValidAfterSec chatMembershipReady chatSecurityEpoch actorUid targetUid notificationEventId eventId action fromUid fromUsername fromAvatarUri reason targetType reporterId jobId activeJobId requestId conclusion analysisSummary candidateCount limitations profileImage bio storeName storeDescription updatedBy weight regions session uploads sessions qualifiedViews registrations newReports campaignClicks day kind watchedMs durationSeconds activeAppealId appealStatus participants members lastSeen online').split(/\s+/));
const EMULATORS = 'FIRESTORE_EMULATOR_HOST FIREBASE_AUTH_EMULATOR_HOST FIREBASE_DATABASE_EMULATOR_HOST FIREBASE_STORAGE_EMULATOR_HOST FIREBASE_EMULATOR_HUB STORAGE_EMULATOR_HOST FIREBASE_DATABASE_URL FIREBASE_CONFIG'.split(' ');
const safeField = k => FIELDS.has(k) || k === '__name__' ? k : '[dynamic-field-redacted]';
const sha = s => crypto.createHash('sha256').update(s).digest('hex');
function type(v) { return v===null?'null':Array.isArray(v)?'array':v?.toMillis?'timestamp':v?.get && v?.path?'reference':Buffer.isBuffer(v)?'bytes':typeof v; }
function schema(d, prefix='', fields={}, depth=0) {
  if (!d || type(d)!=='object' || depth>3) return fields;
  for(const [raw,v] of Object.entries(d)) {
    const key=safeField(raw), label=prefix+key, t=type(v);
    fields[label]??={}; fields[label][t]=(fields[label][t]??0)+1;
    if(key.startsWith('[')) continue;
    if(t==='object') schema(v,label+'.',fields,depth+1);
    if(t==='array') for(const x of v.slice(0,5)) if(type(x)==='object') schema(x,label+'[].',fields,depth+1);
  }
  return fields;
}
function safeError(e) {
  const n=Number(e.status??e.code);
  const result={status:Number.isFinite(n)?n:null,category:[401,403,7,16].includes(n)?'permission-or-auth':[408,504,4].includes(n)||e.name==='TimeoutError'?'timeout':'read-failed'};
  // Only fixed diagnostic labels/codes escape. Never serialize request URLs,
  // messages, SDK responses, ADC fields or arbitrary Error properties.
  const codes=[e.code,e.cause?.code,e.cause?.cause?.code];
  const code=codes.find(c=>['EPERM','EACCES','ENOTFOUND','EAI_AGAIN','ECONNREFUSED','ECONNRESET','ETIMEDOUT','ENETUNREACH','UND_ERR_CONNECT_TIMEOUT','CERT_HAS_EXPIRED','UNABLE_TO_VERIFY_LEAF_SIGNATURE'].includes(c));
  if(code){result.code=code;result.category=['EPERM','EACCES'].includes(code)?'local-access-denied':'network-or-tls';}
  if(['credential-refresh','service-request'].includes(e.inventoryPhase))result.phase=e.inventoryPhase;
  return result;
}
function validateEnvironment(project, env=process.env) {
  if(project!==PROJECT) throw Error('Only approved project allowed');
  for(const k of EMULATORS) if(env[k]) throw Error(`Conflicting runtime variable: ${k}`);
  for(const k of ['GCLOUD_PROJECT','GOOGLE_CLOUD_PROJECT','FIREBASE_PROJECT_ID']) if(env[k]&&env[k]!==PROJECT) throw Error(`Conflicting project variable: ${k}`);
}
function readUrl(raw) {
  const u=new URL(raw), hosts=['cloudresourcemanager.googleapis.com','firebaserules.googleapis.com','firestore.googleapis.com','firebasedatabase.googleapis.com'];
  if(u.protocol!=='https:'||u.username||u.password||u.searchParams.has('auth')||u.searchParams.has('access_token')) throw Error('Unsafe URL');
  if(hosts.includes(u.hostname)) { if(!u.pathname.includes(`/projects/${PROJECT}/`) && !u.pathname.endsWith(`/projects/${PROJECT}`)) throw Error('Unexpected project'); }
  else if(!new RegExp(`^${PROJECT}-default-rtdb\\.(firebaseio\\.com|[a-z0-9-]+\\.firebasedatabase\\.app)$`).test(u.hostname)) throw Error('Unexpected host');
  return u;
}
async function deadline(promise,ms=25000) {
  let timer;
  try{return await Promise.race([promise,new Promise((_,reject)=>{timer=setTimeout(()=>{const e=Error('Read deadline');e.name='TimeoutError';reject(e);},ms);})]);}
  finally{clearTimeout(timer);}
}
function issues(name,d) {
  const found=[];
  for(const k of ({users:['role','status'],videos:['authorId','status','moderationStatus'],products:['sellerId','storeId','status','moderationStatus'],stores:['ownerId','status'],orders:['buyerId','sellerId','receiptPath'],quote_requests:['buyerId','sellerId']}[name]??[])) if(typeof d[k]!=='string'||!d[k]) found.push(`missing_or_invalid_${k}`);
  if(name==='products') {
    for(const k of ['stock','quantityStep','minOrderQuantity']) if(!Number.isFinite(d[k])||d[k]<(k==='stock'?0:Number.MIN_VALUE)) found.push(`invalid_${k}`);
    if(d.saleType==='fixed_price'&&(!Number.isFinite(d.listedPrice)||d.listedPrice<0)) found.push('invalid_listedPrice');
  }
  if(name==='videos') {
    if(typeof d.isPublic!=='boolean') found.push('invalid_isPublic');
    if(!Number.isFinite(d.timestamp)) found.push('non_numeric_or_missing_timestamp');
    if(d.mediaState==null) found.push('legacy_missing_mediaState');
    if(d.isPublic===true&&(d.status!=='active'||d.moderationStatus!=='approved'||![null,undefined,'validated','ready','published'].includes(d.mediaState))) found.push('public_gate_conflict');
    const t=d.taggedProductIds;
    if(t!=null&&(!Array.isArray(t)||t.length>5||new Set(t).size!==t.length)) found.push('invalid_taggedProductIds');
  }
  if(name==='orders'&&d.contractVersion!==1) found.push('legacy_contractVersion');
  return found;
}
function redactPolicy(s) {
  return s.replace(/-----BEGIN[^\n]*PRIVATE KEY-----[\s\S]*?-----END[^\n]*PRIVATE KEY-----/g,'[PRIVATE_KEY_REDACTED]')
    .replace(/ya29\.[A-Za-z0-9._-]+/g,'[TOKEN_REDACTED]').replace(/AIza[A-Za-z0-9_-]{20,}/g,'[API_KEY_REDACTED]')
    .replace(/[A-Z0-9._%+-]+@[A-Z0-9.-]+\.[A-Z]{2,}/gi,'[EMAIL_REDACTED]')
    .replace(/(["'])([A-Za-z0-9_-]{20,})\1/g,(match,quote,literal)=>FIELDS.has(literal)?match:quote+'[LONG_LITERAL_REDACTED]'+quote);
}
function policyObject(value) {
  if(typeof value==='string')return redactPolicy(value);
  if(Array.isArray(value))return value.map(policyObject);
  if(value && typeof value==='object')return Object.fromEntries(Object.entries(value).map(([key,v])=>[
    /^[A-Za-z0-9_-]{20,}$/.test(key)&&!FIELDS.has(key)?'[literal-key-redacted]':redactPolicy(key),policyObject(v)]));
  return value;
}
async function main() {
  const [project,output]=process.argv.slice(2); validateEnvironment(project);
  const policiesOnly=process.argv.includes('--policies-only');
  if(!output||!process.env.GOOGLE_APPLICATION_CREDENTIALS) throw Error('Launcher arguments missing');
  const adc=JSON.parse(fs.readFileSync(process.env.GOOGLE_APPLICATION_CREDENTIALS,'utf8').replace(/^\uFEFF/,''));
  if(adc.type!=='authorized_user'||(adc.quota_project_id&&adc.quota_project_id!==PROJECT)) throw Error('Unexpected Windows ADC');
  const {initializeApp,applicationDefault,deleteApp}=require('firebase-admin/app');
  const {getAuth}=require('firebase-admin/auth');
  const credential=applicationDefault(), app=initializeApp({projectId:PROJECT,credential});
  const {createReadOnlyFirestore}=require('./inventory-firestore-rest.cjs');
  const db=createReadOnlyFirestore(PROJECT,get);
  const report={projectId:PROJECT,startedAt:new Date().toISOString(),mode:'READ_ONLY',sampleLimit:30,
    privacy:{documentValues:false,documentIds:false,tokens:false,rawErrors:false,productionWrites:0},
    coverage:policiesOnly?'Policy/index completion only; no Firestore, Auth or RTDB business data is sampled.':'Bounded samples, not an exhaustive audit. Missing fields/relations are candidates for review, never automatic migration.',sections:{}};
  // Cloud Resource Manager metadata is a separate permission from Firestore,
  // Auth and RTDB. The approved project constant plus the validated ADC quota
  // project provide the identity gate even when metadata discovery is denied.
  report.identity={projectId:PROJECT,source:'approved constant + Windows ADC quota project',verified:true};
  const save=()=>fs.writeFileSync(output,JSON.stringify(report,null,2)+'\n');
  const artifact=(name,data)=>fs.writeFileSync(path.join(path.dirname(output),name),typeof data==='string'?data:JSON.stringify(data,null,2)+'\n',{flag:'wx'});
  async function get(raw,readBody) {
    const url=readUrl(raw);
    let token;
    try {token=await deadline(credential.getAccessToken());}
    catch(e){e.inventoryPhase='credential-refresh';throw e;}
    if(readBody && (url.hostname!=='firestore.googleapis.com' || !/:(runAggregationQuery|listCollectionIds)$/.test(url.pathname)))throw Error('Non-read RPC refused');
    let r;
    try {r=await fetch(url,{method:readBody?'POST':'GET',redirect:'error',headers:{Authorization:`Bearer ${token.access_token}`,...(readBody?{'Content-Type':'application/json'}:{})},body:readBody?JSON.stringify(readBody):undefined,signal:AbortSignal.timeout(25000)});}
    catch(e){e.inventoryPhase='service-request';throw e;}
    if(!r.ok) {const e=Error('Read failed');e.status=r.status;e.inventoryPhase='service-request';throw e;}
    let length=0;const chunks=[];
    try {for await(const chunk of r.body){length+=chunk.length;if(length>8*1024*1024)throw Error('Response bound exceeded');chunks.push(Buffer.from(chunk));}}
    finally {if(!r.body.locked)await r.body.cancel().catch(()=>{});}
    return JSON.parse(Buffer.concat(chunks).toString('utf8'));
  }
  async function section(name,fn) {
    report.sections[name]={status:'RUNNING'};report.progress={section:name,updatedAt:new Date().toISOString()};save();
    try {report.sections[name]={status:'OK',data:await fn()};}
    catch(e){report.sections[name]={status:'UNAVAILABLE',error:safeError(e)};}
    save();
  }
  const cache=new Map();let relationReads=0;
  async function link(collection,id) {
    if(!COLLECTIONS.includes(collection)||typeof id!=='string'||!id||id.length>256||/[/\x00-\x1f]/.test(id)) return {status:'invalid-reference'};
    const key=`${collection}/${id}`;
    if(!cache.has(key)) {
      if(++relationReads>500)return {status:'not-checked-budget'};
      cache.set(key,db.doc(key).get().then(s=>({status:s.exists?'exists':'dangling',data:s.data()})).catch(()=>({status:'unavailable'})));
    }
    return cache.get(key);
  }
  try {
    await section('project',async()=>{const p=await get(`https://cloudresourcemanager.googleapis.com/v1/projects/${PROJECT}`);if(p.projectId!==PROJECT||p.lifecycleState!=='ACTIVE')throw Error('Project mismatch');return {verifiedProject:p.projectId,lifecycleState:p.lifecycleState};});
    if(report.sections.project.status!=='OK') {
      report.sections.project.identityFallback={
        verified:true,
        basis:'approved project constant and ADC quota project; Cloud Resource Manager metadata unavailable',
      };
      save();
    }
    if(!policiesOnly) {
    await section('firestore',async()=>{
      const out={collections:{},knownCollections:[],otherCollectionCount:0};
      report.sections.firestore.data=out;save();
      try {for(const c of await db.listCollections())if(COLLECTIONS.includes(c.id))out.knownCollections.push(c.id);else out.otherCollectionCount++;}catch(e){out.discoveryError=safeError(e);}
      for(const name of COLLECTIONS) {
        const ref=db.collection(name),entry={fields:{},sampleIssues:{},relationChecks:{},nested:{},enumCounts:{},sampled:0};out.collections[name]=entry;
        const bump=(target,k)=>{target[k]=(target[k]??0)+1;};
        report.progress={section:'firestore',collection:name,operation:'count',updatedAt:new Date().toISOString()};save();
        try {entry.count=(await ref.count().get()).data().count;}catch(e){entry.countError=safeError(e);}
        report.progress.operation='sample';save();
        try {
          const snap=await ref.limit(30).get();entry.sampled=snap.size;
          for(const doc of snap.docs) {
            const d=doc.data();schema(d,'',entry.fields);for(const i of issues(name,d))bump(entry.sampleIssues,i);
            for(const [field,allowed] of Object.entries({status:['active','warned','banned','disabled','pending','approved','rejected','hidden','pending_confirmation','confirmed','preparing','ready_for_pickup','shipping','delivered','completed','cancelled'],moderationStatus:['pending','pending_review','approved','rejected','copyright_restricted'],mediaState:['pending_analysis','validated','ready','published','analyzing','restricted','invalid'],role:['user','admin','moderator','viewer'],inventoryState:['reserved','released','consumed'],saleType:['fixed_price','quote_required']})) {
              if(d[field]===undefined)continue;
              entry.enumCounts[field]??={};bump(entry.enumCounts[field],allowed.includes(d[field])?d[field]:'[other-value]');
            }
            const relations=({products:{storeId:'stores',sellerId:'users'},stores:{ownerId:'users'},videos:{authorId:'users'},comments:{videoId:'videos',authorId:'users'},orders:{buyerId:'users',sellerId:'users'},quote_requests:{buyerId:'users',sellerId:'users'}})[name]??{};
            for(const [field,target]of Object.entries(relations)) {
              const r=await link(target,d[field]);bump(entry.relationChecks,`${field}_to_${target}_${r.status}`);
              if(name==='products'&&field==='storeId'&&r.data&&r.data.ownerId!==d.sellerId)bump(entry.sampleIssues,'store_seller_mismatch');
            }
            if(name==='videos'&&Array.isArray(d.taggedProductIds))for(const pid of d.taggedProductIds.slice(0,5)) {const r=await link('products',pid);bump(entry.relationChecks,`taggedProductIds_${r.status}`);if(r.data&&(r.data.sellerId!==d.authorId||r.data.status!=='active'||r.data.moderationStatus!=='approved'))bump(entry.sampleIssues,'tagged_product_owner_or_state_conflict');}
            if(name==='users') {
              try { const u=await deadline(getAuth(app).getUser(doc.id));bump(entry.relationChecks,u.disabled?'auth_disabled':'auth_exists'); }
              catch(e){bump(entry.relationChecks,e.code==='auth/user-not-found'?'auth_missing':'auth_read_unavailable');}
            }
            if(name==='orders') {
              const receipt=`carts/${d.buyerId}/checkouts/${d.checkoutId}`;
              if(receipt!==d.receiptPath||!/^carts\/[^/]+\/checkouts\/[^/]+$/.test(receipt))bump(entry.sampleIssues,'receipt_path_contract_mismatch');
              else if(relationReads++<500)try{if(!(await db.doc(receipt).get()).exists)bump(entry.sampleIssues,'receipt_missing');}catch{bump(entry.sampleIssues,'receipt_read_unavailable');}
            }
          }
          for(const child of ({profiles:['followers','following','liked_videos','saved_videos'],users:['addresses'],carts:['checkouts'],orders:['actions'],chats:['messages']})[name]??[]) {
            const nested={sampled:0,parentsSampled:0,fields:{}};entry.nested[child]=nested;
            for(const parent of snap.docs.slice(0,3))try{const s=await parent.ref.collection(child).limit(5).get();nested.parentsSampled++;nested.sampled+=s.size;for(const row of s.docs)schema(row.data(),'',nested.fields);}catch(e){nested.error=safeError(e);}
          }
          entry.status=entry.countError?'PARTIAL':'OK';
        }catch(e){entry.status='UNAVAILABLE';entry.error=safeError(e);}
        save();
      }
      out.relationReads=relationReads;out.relationReadBudget=500;return out;
    });
    await section('authentication',async()=>{
      const out={count:0,disabled:0,verifiedEmail:0,providers:{},complete:false,pageLimit:100};let token;
      for(let i=0;i<100;i++) {const page=await deadline(getAuth(app).listUsers(1000,token));for(const u of page.users){out.count++;if(u.disabled)out.disabled++;if(u.emailVerified)out.verifiedEmail++;for(const p of u.providerData??[]){const key=['password','google.com','phone','facebook.com','apple.com','github.com','twitter.com','microsoft.com'].includes(p.providerId)?p.providerId:'other';out.providers[key]=(out.providers[key]??0)+1;}}token=page.pageToken;if(!token){out.complete=true;break;}}
      return out;
    });
    }
    let databaseUrl=`https://${PROJECT}-default-rtdb.firebaseio.com`;
    await section('rtdbInstance',async()=>{
      const result=await get(`https://firebasedatabase.googleapis.com/v1beta/projects/${PROJECT}/locations/-/instances`);
      const i=(result.instances??[]).find(x=>x.name?.endsWith(`/${PROJECT}-default-rtdb`)&&x.state!=='DELETED');
      if(!i?.databaseUrl)throw Error('Canonical RTDB not found');databaseUrl=readUrl(i.databaseUrl).origin;return {canonicalUrl:databaseUrl};
    });
    if(!policiesOnly) await section('rtdb',async()=>{
      const out={branches:{},outerLimit:5,innerLimit:5,countsAreSamples:true};
      for(const branch of BRANCHES) {
        try {
          // Shallow reads contain keys/booleans only. No full private tree is downloaded.
          const shallow=await get(`${databaseUrl}/${branch}.json?shallow=true&timeout=10s`);
          const keys=Object.keys(shallow??{}),entry={status:'OK',childCount:keys.length,sampled:0,fields:{},issues:{}};
          for(const key of keys.slice(0,5)) {
            const url=`${databaseUrl}/${branch}/${encodeURIComponent(key)}.json`;
            const nested=['Chats','ChatList','Notifications'].includes(branch);
            const value=await get(`${url}${nested?'?orderBy=%22%24key%22&limitToFirst=5&timeout=10s':'?timeout=10s'}`);
            if(['Chats','ChatList','Notifications'].includes(branch))for(const d of Object.values(value??{})){entry.sampled++;schema(d,'',entry.fields);}
            else {entry.sampled++;schema(value,'',entry.fields);if(branch==='ChatMembers'&&(value?.schemaVersion!==2||value?.verified!==true||typeof value?.first!=='string'||typeof value?.second!=='string'))entry.issues.legacy_membership=(entry.issues.legacy_membership??0)+1;}
          }
          out.branches[branch]=entry;
        }catch(e){out.branches[branch]={status:'UNAVAILABLE',error:safeError(e)};}
      }
      return out;
    });
    await section('publishedRtdbRules',async()=>{const r=await get(`${databaseUrl}/.settings/rules.json`);const text=JSON.stringify(policyObject(r),null,2);artifact('published-rtdb-rules.json',text);return {file:'published-rtdb-rules.json',sha256:sha(text),sanitized:true};});
    await section('publishedRules',async()=>{
      const out={releases:[],complete:true};let token,index=0;
      do {
        const page=await get(`https://firebaserules.googleapis.com/v1/projects/${PROJECT}/releases?pageSize=100${token?'&pageToken='+encodeURIComponent(token):''}`);
        for(const r of page.releases??[]) {
          const suffix=r.name?.split('/releases/')[1];if(!/^(cloud\.firestore|firebase\.firestore|firebase\.storage)(\/|$)/.test(suffix??'')||!r.rulesetName?.startsWith(`projects/${PROJECT}/rulesets/`))continue;
          const item={service:suffix.includes('firestore')?'firestore':'storage',files:[]};out.releases.push(item);
          try{const set=await get(`https://firebaserules.googleapis.com/v1/${r.rulesetName}`);for(const f of set.source?.files??[]){const file=`published-${item.service}-${++index}.rules`,text=redactPolicy(f.content??'');artifact(file,text);item.files.push({file,sha256:sha(text),sanitized:true});}item.status='OK';}catch(e){item.status='UNAVAILABLE';item.error=safeError(e);}
        }
        token=page.nextPageToken;if(out.releases.length>1000){out.complete=false;break;}
      }while(token);
      out.firestoreReleaseFound=out.releases.some(r=>r.service==='firestore');
      if(!out.firestoreReleaseFound)out.complete=false;
      return out;
    });
    await section('indexes',async()=>{
      const out={indexes:[],fields:[]};
      for(const kind of ['indexes','fields']) {
        try {
        let token;
        do{const query=new URLSearchParams({...(kind==='fields'?{filter:'indexConfig.usesAncestorConfig=false OR ttlConfig:*'}:{}),...(token?{pageToken:token}:{})});const page=await get(`https://firestore.googleapis.com/v1/projects/${PROJECT}/databases/(default)/collectionGroups/-/${kind}${query.size?'?'+query:''}`);
          for(const d of page[kind]??[]){const group=d.name?.split('/collectionGroups/')[1]?.split('/')[0];out[kind].push(kind==='indexes'?{collectionGroup:COLLECTIONS.includes(group)?group:'[other-collection]',queryScope:d.queryScope,state:d.state,fields:(d.fields??[]).map(f=>({fieldPath:f.fieldPath.split('.').map(safeField).join('.'),order:f.order,arrayConfig:f.arrayConfig}))}:{collectionGroup:COLLECTIONS.includes(group)?group:'[other-collection]',field:safeField(d.name?.split('/fields/')[1]??''),ttlEnabled:!!d.ttlConfig,indexConfig:d.indexConfig?{usesAncestorConfig:d.indexConfig.usesAncestorConfig,indexCount:d.indexConfig.indexes?.length}:null});}token=page.nextPageToken;
        }while(token);
        }catch(e){out[kind+'Error']=safeError(e);out.complete=false;}
      }return out;
    });
    const incomplete=JSON.stringify(report.sections);
    report.status=/UNAVAILABLE|PARTIAL|"complete":false|"discoveryError"|"[^"]*Error":|"error":|unavailable|not-checked-budget|not_checked_budget/.test(incomplete)?'PARTIAL':'COMPLETE_WITH_SAMPLED_DATA';
  }catch(e){report.status='BLOCKED';report.error=safeError(e);}
  finally{report.completedAt=new Date().toISOString();save();await db.terminate().catch(()=>{});await deleteApp(app).catch(()=>{});}
  console.log(JSON.stringify({status:report.status,projectId:PROJECT,productionWrites:0}));
  if(report.status==='BLOCKED')process.exitCode=2;
}
module.exports={PROJECT,COLLECTIONS,BRANCHES,validateEnvironment,schema,type,issues,safeError,readUrl,redactPolicy,policyObject,deadline};
if(require.main===module)main().catch(()=>{console.error('Inventory failed to start. Credentials and raw errors are not printed.');process.exitCode=2;});
