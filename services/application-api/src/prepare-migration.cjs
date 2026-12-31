'use strict';
// Read-only production reconciliation. Raw preimages stay in the host's ACL-protected
// .tooling/private-migration directory; no private message body is persisted.
const fs=require('node:fs'),path=require('node:path'),crypto=require('node:crypto');
const {spawnSync}=require('node:child_process');
const {PROJECT,readUrl,validateEnvironment,deadline,safeError}=require('./inventory.cjs');
const {decodeFields}=require('./inventory-firestore-rest.cjs');
const {digest}=require('./domain.cjs');
const {prepareBatch,publicSummary}=require('./migration-batch.cjs');
const {rehearseBatch}=require('./migration-rehearsal.cjs');
const {privateDocument}=require('./migration-private-document.cjs');
async function main(){
  const [project,output]=process.argv.slice(2);validateEnvironment(project);
  const base=path.resolve(__dirname,'../../../.tooling/private-migration'),privateDir=path.resolve(process.env.VIFARM_PRIVATE_MIGRATION_DIR??'');
  if(!privateDir.toLowerCase().startsWith(base.toLowerCase()+path.sep)||!fs.statSync(privateDir).isDirectory())throw Error('Private backup location required');
  const {initializeApp,applicationDefault,deleteApp}=require('firebase-admin/app');
  const {getAuth}=require('firebase-admin/auth');
  const credential=applicationDefault(),app=initializeApp({projectId:PROJECT,credential});
  const publicDir=path.dirname(output),secret=crypto.randomBytes(32);
  const alias=p=>crypto.createHmac('sha256',secret).update(p).digest('hex').slice(0,20);
  const snapshot={projectId:PROJECT,collectedAt:new Date().toISOString(),collections:{},auth:{},authComplete:false,receipts:{},orderActions:{},graph:{},rtdb:{members:{},roomProofs:{},controls:{},notifications:{},coverage:{}}};
  const report={projectId:PROJECT,mode:'READ_ONLY',reportType:'MIGRATION_PREPARATION',status:'RUNNING',productionWrites:0,sections:{},progress:{}};
  const privateSave=(name,value)=>{const file=path.join(privateDir,name),temp=file+'.tmp';fs.writeFileSync(temp,JSON.stringify(value,null,2));fs.renameSync(temp,file);};
  const progress=(stage)=>{report.progress={stage,at:new Date().toISOString()};fs.writeFileSync(output,JSON.stringify(report,null,2));};
  async function read(raw,body){
    const u=readUrl(raw);if(body)throw Error('Reconciliation uses GET only');
    const token=await deadline(credential.getAccessToken());
    const r=await fetch(u,{method:'GET',redirect:'error',headers:{Authorization:`Bearer ${token.access_token}`},signal:AbortSignal.timeout(25000)});
    if(!r.ok)throw Object.assign(Error('Read unavailable'),{status:r.status});
    let size=0;const parts=[];for await(const chunk of r.body){size+=chunk.length;if(size>16*1024*1024)throw Error('Read size limit');parts.push(Buffer.from(chunk));}
    return JSON.parse(Buffer.concat(parts).toString('utf8'));
  }
  const root=`https://firestore.googleapis.com/v1/projects/${PROJECT}/databases/(default)/documents`;
  const enc=p=>p.split('/').map(encodeURIComponent).join('/');
  let reads=0;
  async function documents(relative,max=1000,redactMessages=false){
    const result={documents:{},complete:false};let token;
    do {
      if(++reads>5000)break;
      const page=await read(`${root}/${enc(relative)}?pageSize=100${token?'&pageToken='+encodeURIComponent(token):''}`);
      for(const d of page.documents??[]){
        const id=d.name.split('/').at(-1);
        result.documents[id]=privateDocument(d,redactMessages);
      }
      token=page.nextPageToken;
      if(!token){result.complete=true;break;}
    }while(Object.keys(result.documents).length<max);
    return result;
  }
  async function doc(relative){try{const d=await read(`${root}/${enc(relative)}`);return privateDocument(d);}catch(e){if(e.status===404)return null;throw e;}}
  try{
    progress('project-verification');const p=await read(`https://cloudresourcemanager.googleapis.com/v1/projects/${PROJECT}`);
    if(p.projectId!==PROJECT||p.lifecycleState!=='ACTIVE')throw Error('Project unavailable');
    let token;
    do{const page=await deadline(getAuth(app).listUsers(1000,token));for(const u of page.users)snapshot.auth[u.uid]={disabled:u.disabled===true};token=page.pageToken;}while(token&&Object.keys(snapshot.auth).length<100000);
    snapshot.authComplete=!token;
    for(const c of ['users','profiles','stores','products','videos','orders','carts','quote_requests','comments','likes','chats','reports']){
      progress('firestore-'+c);snapshot.collections[c]=await documents(c,1000,c==='chats');privateSave('preimages.json',snapshot);
    }
    for(const [id,raw]of Object.entries(snapshot.collections.orders.documents)){
      progress('order-evidence');const o=decodeFields(raw.fields??{});
      snapshot.orderActions[id]=await documents(`orders/${id}/actions`,1000);
      if(typeof o.buyerId==='string'&&typeof o.checkoutId==='string'&& !/[\/]/.test(o.buyerId+o.checkoutId)){
        const key=`carts/${o.buyerId}/checkouts/${o.checkoutId}`,receipt=await doc(key);if(receipt)snapshot.receipts[key]=receipt;
      }
    }
    for(const [collection,children]of [['profiles',['followers','following','liked_videos','saved_videos']],['chats',['messages']]])for(const id of Object.keys(snapshot.collections[collection].documents))for(const child of children){
      progress('relations-'+collection+'-'+child);
      snapshot.graph[`${collection}/${id}/${child}`]=await documents(`${collection}/${id}/${child}`,1000,child==='messages');
    }
    const database=`https://${PROJECT}-default-rtdb.firebaseio.com`;
    snapshot.rtdb.controls=(await read(database+'/security_controls.json'))??{};
    const notificationOwners=Object.keys((await read(database+'/Notifications.json?shallow=true'))??{});
    snapshot.rtdb.coverage.notificationsComplete=notificationOwners.length<=200;
    for(const uid of notificationOwners.slice(0,200)){
      const query=new URLSearchParams({orderBy:'"$key"',limitToFirst:'1001'});
      const records=await read(`${database}/Notifications/${encodeURIComponent(uid)}.json?${query}`);
      snapshot.rtdb.notifications[uid]={complete:Object.keys(records??{}).length<1001,records:Object.fromEntries(Object.entries(records??{}).map(([id,n])=>[id,Object.fromEntries(['fromUid','videoId','commentId','orderId','roomId','groupId','timestamp','isRead','action'].filter(k=>n&&n[k]!==undefined).map(k=>[k,n[k]]))]))};
    }
    const memberKeys=await read(database+'/ChatMembers.json?shallow=true'),roomKeys=await read(database+'/Chats.json?shallow=true');
    snapshot.rtdb.coverage.roomsComplete=Object.keys({...memberKeys,...roomKeys}).length<=200;
    for(const roomId of Object.keys({...memberKeys,...roomKeys}).slice(0,200)){
      progress('chat-attestation');
      const member=await read(`${database}/ChatMembers/${encodeURIComponent(roomId)}.json`);if(member)snapshot.rtdb.members[roomId]=member;
      const proof={complete:false,messageCount:0,onlyPair:true,bothPreviewsMatch:false};snapshot.rtdb.roomProofs[roomId]=proof;
      if(!member||typeof member.first!=='string'||typeof member.second!=='string'||member.first===member.second)continue;
      const pair=[member.first,member.second].sort(),hasher=crypto.createHash('sha256');let cursor,latest;
      for(let page=0;page<100;page++){
        const query=new URLSearchParams({orderBy:'"$key"',limitToFirst:'101',timeout:'10s'});if(cursor)query.set('startAt',JSON.stringify(cursor));
        const batch=await read(`${database}/Chats/${encodeURIComponent(roomId)}.json?${query}`);
        const rows=Object.entries(batch??{}).sort(([a],[b])=>(a<b?-1:a>b?1:0)).filter(([id])=>id!==cursor);
        for(const [id,m]of rows){
          proof.messageCount++;
          const matches=m&&m.senderId!==m.receiverId&&pair.includes(m.senderId)&&pair.includes(m.receiverId);
          if(!matches)proof.onlyPair=false;
          hasher.update(digest({id,message:m}));
          if(Number.isFinite(m?.timestamp)&&(!latest||m.timestamp>latest.timestamp||(m.timestamp===latest.timestamp&&id>latest.id)))latest={id,timestamp:m.timestamp,message:m.message,type:m.type};
        }
        if(Object.keys(batch??{}).length<101){proof.complete=true;break;}
        const next=rows.at(-1)?.[0];if(!next||next===cursor)break;cursor=next;
      }
      proof.transcriptHash=hasher.digest('hex');proof.previewHashes=[];proof.previewPatches=[];
      const previewChecks=[];
      for(const [uid,peer]of [[pair[0],pair[1]],[pair[1],pair[0]]]){
        const relative=`ChatList/${uid}/${peer}`,preview=await read(`${database}/${enc(relative)}.json`);
        proof.previewHashes.push(digest(preview));
        const matches=!!latest&&!!preview&&preview.id===peer&&(!preview.roomId||preview.roomId===roomId)&&preview.timestamp===latest.timestamp&&preview.lastMessage===latest.message&&(!preview.messageId||preview.messageId===latest.id)&&(!preview.lastMessageType||preview.lastMessageType===latest.type);
        previewChecks.push(matches);
        if(matches){const after={};for(const [key,value]of Object.entries({roomId,messageId:latest.id})){if(preview[key]===undefined)after[key]=value;}
          if(Object.keys(after).length)proof.previewPatches.push({path:relative,preimageHash:digest(preview),before:Object.fromEntries(Object.keys(after).map(k=>[k,{exists:false}])),after});}
      }
      proof.bothPreviewsMatch=previewChecks.every(Boolean);
      // Neither latest.message nor preview.lastMessage is placed in snapshot/proofs.
      privateSave('preimages.json',snapshot);
    }
    privateSave('preimages.json',snapshot);progress('dry-run-and-integrity');
    const manifest=prepareBatch(snapshot);
    for(const patch of manifest.patches.filter(p=>p.kind==='firestore')){
      const current=await doc(patch.path);if(!current||current.updateTime!==patch.updateTime||digest(current.fields??{})!==patch.preimageHash)throw Error('Concurrent record change; no review manifest finalized');
      for(const reference of patch.references){const current=await doc(reference.path);if(!current||current.updateTime!==reference.updateTime||digest(current.fields)!==reference.hash)throw Error('Reference changed');}
    }
    privateSave('offline-rehearsal.json',rehearseBatch(manifest,snapshot));
    privateSave('review-manifest.json',manifest);
    privateSave('backup-integrity.json',{snapshotDigest:manifest.snapshotDigest,backupFileSha256:crypto.createHash('sha256').update(fs.readFileSync(path.join(privateDir,'preimages.json'))).digest('hex'),manifestDigest:manifest.manifestDigest,verifiedAt:new Date().toISOString(),productionWrites:0});
    fs.writeFileSync(path.join(publicDir,'migration-summary.json'),JSON.stringify(publicSummary(manifest,alias),null,2));
    // Complete only missing policy/index evidence, without resampling business data.
    progress('policy-completion');spawnSync(process.execPath,[path.join(__dirname,'inventory.cjs'),PROJECT,path.join(publicDir,'policies.json'),'--policies-only'],{stdio:'ignore',timeout:240000,windowsHide:true});
    report.sections.coverage={collections:Object.fromEntries(Object.entries(snapshot.collections).map(([c,v])=>[c,{count:Object.keys(v.documents).length,complete:v.complete}])),authCount:Object.keys(snapshot.auth).length,authComplete:snapshot.authComplete,rooms:snapshot.rtdb.coverage};
    report.sections.migration={status:'OK',patchCount:manifest.patches.length,blockedCount:manifest.blocked.length,manifestDigest:manifest.manifestDigest,privateFiles:['preimages.json','review-manifest.json','backup-integrity.json','offline-rehearsal.json']};
    report.status='PREPARED_REVIEW_ONLY';
    let policy;try{policy=JSON.parse(fs.readFileSync(path.join(publicDir,'policies.json'),'utf8'));}catch{}
    if(!policy||policy.status==='BLOCKED'||policy.status==='PARTIAL')report.status='PARTIAL_REVIEW_ONLY';
    if(!Object.values(snapshot.collections).every(c=>c.complete)||!snapshot.authComplete||!Object.values(snapshot.graph).every(c=>c.complete)||!Object.values(snapshot.orderActions).every(c=>c.complete)||!snapshot.rtdb.coverage.roomsComplete||!snapshot.rtdb.coverage.notificationsComplete||!Object.values(snapshot.rtdb.notifications).every(c=>c.complete)||Object.values(snapshot.rtdb.roomProofs).some(p=>!p.complete))report.status='PARTIAL_REVIEW_ONLY';
  }catch(e){report.status='BLOCKED';report.error=safeError(e);privateSave('preimages.json',snapshot);}
  finally{report.completedAt=new Date().toISOString();fs.writeFileSync(output,JSON.stringify(report,null,2));await deleteApp(app).catch(()=>{});}
  console.log(JSON.stringify({projectId:PROJECT,status:report.status,productionWrites:0}));
  if(report.status==='BLOCKED')process.exitCode=2;
}
if(require.main===module)main().catch(()=>{console.error('Reconciliation failed before completion; no credential or private payload is printed.');process.exitCode=2;});
