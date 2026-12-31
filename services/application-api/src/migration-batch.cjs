'use strict';
const {digest}=require('./domain.cjs');
const {prefixes}=require('./migration.cjs');
const {decodeFields}=require('./inventory-firestore-rest.cjs');
const {validChatEpoch}=require('./legacy-contracts.cjs');
const plain=doc=>doc?decodeFields(doc.fields??{}):null;
const toProto=value=>Array.isArray(value)?{arrayValue:{values:value.map(toProto)}}:typeof value==='string'?{stringValue:value}:typeof value==='boolean'?{booleanValue:value}:Number.isSafeInteger(value)?{integerValue:String(value)}:value===null?{nullValue:null}:null;
function prepareBatch(snapshot) {
  if(snapshot.projectId!=='mytiktokclone-f9789')throw Error('Unexpected project');
  const patches=[],blocked=[],checks=[], collections=snapshot.collections??{};
  const get=(c,id)=>collections[c]?.documents?.[id];
  const full=c=>collections[c]?.complete===true;
  const block=(path,reason)=>blocked.push({path,reason});
  function patch(path,doc,changes,references=[]) {
    if(!Object.keys(changes).length)return;
    if(!doc.updateTime){block(path,'missing-server-updateTime');return;}
    const before={},after={};
    for(const [field,value] of Object.entries(changes)){before[field]=Object.hasOwn(doc.fields??{},field)?{exists:true,value:doc.fields[field]}:{exists:false};after[field]=toProto(value);if(after[field]===null)throw Error('Unsupported patch value');}
    patches.push({kind:'firestore',path,preimageHash:digest(doc.fields??{}),updateTime:doc.updateTime,before,after,references,
      rollback:{restore:before,requiresRecordedPostimage:true}});
  }
  for(const c of ['products','stores','profiles','videos','reports'])for(const [id,doc]of Object.entries(collections[c]?.documents??{})) {
    const d=plain(doc),changes={},refs=[],p=`${c}/${id}`;
    const textFields={products:['name','category','region'],stores:['storeName','region'],profiles:['username','fullname'],videos:['description','username','crop','technicalTopic']}[c];
    if(textFields&&!Array.isArray(d.searchPrefixes))changes.searchPrefixes=prefixes(textFields.map(k=>d[k]).concat(Array.isArray(d.hashtags)?d.hashtags:[]));
    if(c==='products') {
      const old=get('stores',d.storeId);
      if(!old){
        if(!full('stores'))block(p,'stores-coverage-incomplete');
        else {
          const matches=Object.entries(collections.stores.documents).filter(([,s])=>plain(s).ownerId===d.sellerId);
          if(matches.length===1&&matches[0][1].updateTime&&snapshot.auth?.[d.sellerId]?.disabled===false&&plain(get('users',d.sellerId))){
            const [storeId,store]=matches[0];changes.storeId=storeId;refs.push({path:`stores/${storeId}`,updateTime:store.updateTime,hash:digest(store.fields)});
          }else block(p,'store-owner-not-unique-or-auth-unverified');
        }
      }else if(plain(old).ownerId!==d.sellerId)block(p,'existing-store-owned-by-different-seller');
    }
    if(c==='videos') {
      // Missing fields are not proof that a video is public or approved.
      for(const f of ['status','isPublic','mediaState'])if(d[f]==null)block(p,`missing-${f}-needs-moderation-evidence`);
      if(d.timestamp==null)block(p,'missing-timestamp-createdAt-is-not-proven-upload-time');
      if(d.isPublic===true&&(d.status!=='active'||d.moderationStatus!=='approved'||![null,undefined,'validated','ready','published'].includes(d.mediaState)))block(p,'public-gate-conflict-needs-moderation-review');
    }
    if(c==='reports'&&d.createdAt==null&&Number.isSafeInteger(d.timestamp)&&d.timestamp>0)changes.createdAt=d.timestamp;
    patch(p,doc,changes,refs);
  }
  for(const [id,doc]of Object.entries(collections.orders?.documents??{})) {
    const d=plain(doc),p=`orders/${id}`;
    const receiptPath=`carts/${d.buyerId}/checkouts/${d.checkoutId}`;
    const receipt=snapshot.receipts?.[receiptPath],r=plain(receipt);
    const actions=snapshot.orderActions?.[id];
    checks.push({path:p,kind:'order-reconciliation',status:d.status??null,inventoryState:d.inventoryState??null,inventoryReserved:d.inventoryReserved??null,
      receiptFound:!!receipt,receiptReferencesOrder:Array.isArray(r?.orderIds)&&r.orderIds.includes(id),actionCount:Object.keys(actions?.documents??{}).length,actionsComplete:actions?.complete===true});
    // Even a receipt is insufficient to infer reservation/restoration history.
    if(!receipt||!Array.isArray(r.orderIds)||!r.orderIds.includes(id))block(p,'no-authentic-checkout-receipt-for-this-order');
    else if(d.contractVersion!==1||d.receiptPath!==receiptPath)block(p,'receipt-found-but-inventory-ledger-and-terminal-actions-need-review');
  }
  const controls=snapshot.rtdb?.controls??{},proofs=snapshot.rtdb?.roomProofs??{};
  for(const [roomId,proof]of Object.entries(proofs)) {
    const p=`ChatMembers/${roomId}`,prior=snapshot.rtdb.members?.[roomId];
    if(!prior||typeof prior.first!=='string'||typeof prior.second!=='string'){block(p,'no-explicit-legacy-membership');continue;}
    const pair=[prior.first,prior.second].sort();
    if(pair[0]===pair[1]||roomId!==pair.join('_')){block(p,'room-identity-conflict');continue;}
    if(!validChatEpoch(controls.chatSecurityEpoch)){block(p,'missing-or-invalid-security-epoch');continue;}
    const active=pair.every(uid=>{const u=plain(get('users',uid));return snapshot.auth?.[uid]?.disabled===false&&u&&['active','warned'].includes(u.status??'active')&&(u.lifecycleState??'active')==='active';});
    if(!active||!proof.complete||proof.messageCount<1||!proof.onlyPair||!proof.bothPreviewsMatch){block(p,'auth-transcript-or-two-preview-evidence-incomplete');continue;}
    if(prior.schemaVersion===2&&prior.verified===true){checks.push({path:p,kind:'already-v2'});continue;}
    patches.push({kind:'rtdb',path:p,preimageHash:digest(prior),before:prior,
      after:{first:pair[0],second:pair[1],schemaVersion:2,verified:true,active:false,securityEpoch:controls.chatSecurityEpoch,expiresAtMs:0},
      evidence:{transcriptHash:proof.transcriptHash,messageCount:proof.messageCount,previewHashes:proof.previewHashes,epochHash:digest(controls.chatSecurityEpoch)},
      rollback:{restore:prior,requiresRecordedPostimage:true},activation:'Inactive until authenticated Node session issues a fresh short lease. No historical notification replay.'});
  }
  for(const proposal of patches.filter(p=>p.kind==='rtdb'&&p.path.startsWith('ChatMembers/'))) {
    const proof=proofs[proposal.path.slice('ChatMembers/'.length)];
    for(const preview of proof.previewPatches??[]) {
      const pair=[proposal.after.first,proposal.after.second];
      if(!pair.some((uid,i)=>preview.path===`ChatList/${uid}/${pair[1-i]}`))throw Error('Unexpected preview path');
      const fields=Object.keys(preview.after??{});
      if(fields.some(f=>!['roomId','messageId'].includes(f))||fields.some(f=>preview.before?.[f]?.exists!==false))throw Error('Unsafe preview patch');
      if(preview.after.roomId!==undefined&&preview.after.roomId!==proposal.path.slice('ChatMembers/'.length))throw Error('Preview room differs');
      patches.push({kind:'rtdb-fields',...preview,rollback:{restore:preview.before,requiresRecordedPostimage:true}});
    }
  }
  for(const [id,doc]of Object.entries(collections.users?.documents??{})) {
    if(!get('profiles',id)&&full('profiles'))block(`users/${id}`,'profile-missing-owner-bootstrap-review');
    if(!snapshot.auth?.[id])block(`users/${id}`,'auth-account-unverified');
  }
  // Observational integrity checks, not instructions to create relationships.
  for(const c of ['comments','products','videos','quote_requests','orders'])for(const [id,doc]of Object.entries(collections[c]?.documents??{})){
    const d=plain(doc);for(const [field,target]of Object.entries(({comments:{authorId:'users',videoId:'videos'},products:{sellerId:'users'},videos:{authorId:'users'},quote_requests:{buyerId:'users',sellerId:'users',productId:'products'},orders:{buyerId:'users',sellerId:'users'}})[c])){
      if(typeof d[field]!=='string'||(full(target)&&!get(target,d[field])))block(`${c}/${id}`,`unverified-relation-${field}-to-${target}`);
    }
  }
  for(const [id,doc]of Object.entries(collections.carts?.documents??{})) {
    const d=plain(doc);
    if(d.userId!==id||full('users')&&!get('users',id))block(`carts/${id}`,'cart-owner-unverified');
    for(const row of Array.isArray(d.items)?d.items:[]) {
      const product=plain(get('products',row.productId));
      if(!product||product.sellerId!==row.sellerId)block(`carts/${id}`,'cart-item-product-or-seller-unverified');
    }
  }
  for(const [id,raw]of Object.entries(collections.chats?.documents??{})) {
    const d=plain(raw),members=d.memberIds;
    const owner=Object.hasOwn(d,'ownerId')?d.ownerId:d.createdBy;
    const revision=Object.hasOwn(d,'ownershipRevision')?d.ownershipRevision:0;
    if(typeof d.createdBy!=='string'||!d.createdBy||typeof owner!=='string'||!owner||!Number.isSafeInteger(revision)||revision<0||!Array.isArray(members)||new Set(members).size!==members.length||!members.includes(owner))block(`chats/${id}`,'group-members-or-creator-conflict');
    else for(const uid of members)if(full('users')&&!get('users',uid)||snapshot.auth?.[uid]?.disabled!==false)block(`chats/${id}`,'group-member-account-unverified');
  }
  for(const [path,group]of Object.entries(snapshot.graph??{})) {
    if(!group.complete)block(path,'nested-coverage-incomplete');
    const [collection,owner,child]=path.split('/');
    for(const [id,raw]of Object.entries(group.documents??{})) {
      const d=plain(raw);
      if(collection==='profiles') {
        const target=['followers','following'].includes(child)?'users':'videos';
        if(full(target)&&!get(target,id))block(`${path}/${id}`,'nested-relation-target-missing');
      }else if(collection==='chats'&&child==='messages') {
        const room=plain(get('chats',owner));
        // A removed historical member may be legitimate: flag for review, never add it back.
        if(!room?.memberIds?.includes(d.senderId))block(`${path}/${id}`,'historical-group-sender-not-current-member-review');
      }
    }
  }
  for(const [owner,bucket]of Object.entries(snapshot.rtdb?.notifications??{})) {
    if(full('users')&&!get('users',owner))block(`Notifications/${owner}`,'notification-owner-missing');
    for(const [id,n]of Object.entries(bucket.records??{}))for(const [field,target]of Object.entries({fromUid:'users',videoId:'videos',commentId:'comments',orderId:'orders',groupId:'chats'})) {
      if(typeof n[field]==='string'&&n[field]&&full(target)&&!get(target,n[field]))block(`Notifications/${owner}/${id}`,`notification-target-missing-${field}`);
    }
  }
  const manifest={formatVersion:1,projectId:snapshot.projectId,mode:'REVIEW_ONLY',snapshotDigest:digest(snapshot),patches,blocked,checks,
    invariants:['No deletes','No role/IAM changes','No stock or receipt synthesis','No automatic publication/moderation decision','No message body backups','No production apply before approval'],
    productionApplyEnabled:false};
  return {...manifest,manifestDigest:digest(manifest)};
}
function publicSummary(manifest,alias) {
  return {formatVersion:manifest.formatVersion,projectId:manifest.projectId,mode:manifest.mode,snapshotDigest:manifest.snapshotDigest,manifestDigest:manifest.manifestDigest,
    patches:manifest.patches.map(p=>({record:alias(p.path),kind:p.kind,fields:p.kind==='rtdb'?['membership-v2-inactive']:Object.keys(p.after),beforeAfterInPrivateManifest:true})),
    blocked:manifest.blocked.map(b=>({record:alias(b.path),reason:b.reason})),counts:{patches:manifest.patches.length,blocked:manifest.blocked.length},productionApplyEnabled:false};
}
module.exports={prepareBatch,publicSummary};
