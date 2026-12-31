'use strict';
const {requireValue:check,id}=require('./domain.cjs');
const collections=new Set(['social_events','notification_outbox','chat_delivery_events']);
function scopedDelivery(options){
  if(options===undefined)return null;
  check(options&&typeof options==='object'&&!Array.isArray(options),'outbox-scope','Explicit delivery scope required',400);
  check(Object.keys(options).every(k=>['selection','allowedActorUids','allowedRecipientUids','dryRun'].includes(k)),'outbox-scope','Unknown scope option',400);
  check(options.dryRun===undefined||typeof options.dryRun==='boolean','outbox-scope','Invalid dry-run option',400);
  for(const key of ['selection','allowedActorUids','allowedRecipientUids'])check(Array.isArray(options[key])&&options[key].length>0&&options[key].length<=20,'outbox-scope','Bounded event and account lists required',400);
  const selection=options.selection.map(x=>{
    check(x&&collections.has(x.collection),'outbox-scope','Unknown event collection',400);
    return {collection:x.collection,id:id(x.id)};
  });
  check(new Set(selection.map(x=>x.collection+'/'+x.id)).size===selection.length,'outbox-scope','Duplicate event selection',400);
  const actors=new Set(options.allowedActorUids.map(id)),recipients=new Set(options.allowedRecipientUids.map(id));
  return {selection,dryRun:options.dryRun!==false,allows:(actor,target)=>actors.has(actor)&&recipients.has(target),allowsActor:actor=>actors.has(actor)};
}
function eventPayload(collection,event,actorName){
  check(['social_events','notification_outbox'].includes(collection),'event','Unknown Firestore notification source');
  const allowed=collection==='social_events'?['follow','like','comment']:['order','quote','store'];
  check(allowed.includes(event.type)&&event.targetUid!==event.actorUid,'event','Invalid event source or recipient');
  id(event.actorUid);id(event.targetUid);
  const actions={follow:['0','follow'],like:['2','like'],comment:['1','comment'],order:['order'],
    quote:['quote_requested','quote_quoted','quote_accepted','quote_rejected'],
    store:['store_approved','store_rejected','store_needs_changes','store_review']};
  const defaults={follow:'0',like:'2',comment:'1',order:'order',quote:'quote_rejected',store:'store_review'};
  check(event.action===undefined||actions[event.type].includes(String(event.action)),'event-action','Event action does not match its type');
  const action=['follow','like','comment'].includes(event.type)?defaults[event.type]:(event.action??defaults[event.type]);
  const key={like:'videoId',comment:'videoId',order:'orderId',quote:'quoteId',store:'storeId'}[event.type];
  if(key)id(event[key]);
  const timestamp=event.createdAt?.toMillis?.()??event.createdAt;
  check(Number.isFinite(timestamp)&&timestamp>=0,'event-timestamp','Invalid event timestamp');
  return {fromUid:event.actorUid,fromUsername:actorName??'',action,...(key?{[key]:event[key]}:{}),timestamp,isRead:false};
}
function sameNotification(old,next){
  return old&&['fromUid','action','videoId','orderId','quoteId','storeId','roomId'].every(key=>String(old[key]??'')===String(next[key]??''));
}
async function deliverNotification(rtdb,collection,eventId,targetUid,payload,dryRun){
  id(eventId);id(targetUid);
  const prefix={social_events:'social',notification_outbox:'outbox',chat_delivery_events:'chat'}[collection];
  check(prefix,'event','Unknown notification source');
  const legacyKey=collection==='chat_delivery_events'?`chat_${eventId}`:eventId;
  const legacy=rtdb.ref(`Notifications/${targetUid}/${legacyKey}`);
  const existing=(await legacy.get()).val();
  const ref=sameNotification(existing,payload)?legacy:rtdb.ref(`Notifications/${targetUid}/${prefix}_${eventId}`);
  if(dryRun)return;
  await ref.transaction(old=>{
    check(old==null||sameNotification(old,payload),'notification-conflict','Existing notification belongs to a different event');
    return old??payload;
  });
}
module.exports={scopedDelivery,eventPayload,deliverNotification};
