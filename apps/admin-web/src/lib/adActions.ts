import type {DocumentReference,Transaction} from 'firebase/firestore';
const key=(data:Record<string,unknown>)=>JSON.stringify(data,(_k,v)=>v&&typeof v==='object'&&!Array.isArray(v)?Object.fromEntries(Object.entries(v).sort(([a],[b])=>a.localeCompare(b))):v);
export async function applyAdAction(tx:Transaction,ref:DocumentReference,expected:Record<string,unknown>|null,
 action:'save'|'toggle'|'delete',payload:Record<string,unknown>|null,actor:{uid:string;role:string;email:string|null},audit:DocumentReference){
 if(actor.role!=='admin')throw Error('Administrator required');
 const snapshot=await tx.get(ref),current=snapshot.data();
 if(snapshot.exists() ? !expected || key(current!)!==key(expected) : expected!==null || action!=='save')throw Error('Ad changed; reload before editing');
 let update:Record<string,unknown>={};
 if(action==='save'){
  if(!payload)throw Error('Invalid ad configuration');
  const p={...payload};
  for(const field of ['title','advertiserName','videoUrl','targetUrl','thumbnail','ctaText']){
    if(typeof p[field]==='string')p[field]=String(p[field]).trim();
  }
  const https=(value:unknown)=>{try{const u=new URL(String(value));return u.protocol==='https:'&&!!u.hostname&&!u.username&&!u.password;}catch{return false;}};
  if(!p || !['title','advertiserName'].every(k=>typeof p[k]==='string'&&String(p[k]).trim()) ||
    !https(p.videoUrl)||!https(p.targetUrl)||(p.thumbnail!==''&&!https(p.thumbnail)) ||
    ![p.startDate,p.endDate].every(v=>Number.isSafeInteger(v)&&Number(v)>=0&&Number(v)<=8640000000000000)||Number(p.endDate)<=Number(p.startDate) ||
    ![p.budget,p.priority].every(v=>Number.isSafeInteger(v)&&Number(v)>=0)||!['active','paused','pending','expired'].includes(String(p.status)))throw Error('Invalid ad configuration');
  update={...p,updatedAt:Date.now()};
 }else if(action==='toggle'){
  if(!['active','paused'].includes(String(current!.status)))throw Error('Ad status changed');
  update={status:current!.status==='active'?'paused':'active',updatedAt:Date.now()};
 }
 if(action==='delete')tx.delete(ref);else tx.set(ref,update,{merge:true});
 tx.set(audit,{adminUid:actor.uid,adminId:actor.email??actor.uid,action:`AD_${action.toUpperCase()}`,targetId:ref.id,details:{previousStatus:current?.status??null,status:update.status??null},createdAt:Date.now()});
}
