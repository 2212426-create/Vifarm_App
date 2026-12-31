'use strict';
const {test}=require('node:test');const assert=require('node:assert/strict');const fs=require('node:fs/promises');const os=require('node:os');const path=require('node:path');
const {createStoreRegistrationService}=require('../src/store-registration.cjs');const {LocalPrivateStorage}=require('../src/local-private-storage.cjs');
function memory(){
 const records=new Map([
  ['users/seller',{status:'active',role:'user',username:'seller'}],['users/admin',{status:'active',role:'admin',username:'admin'}],['users/outsider',{status:'active',role:'user',username:'outsider'}],['stores/test-store',{ownerId:'seller',status:'draft',version:1,operatingStatus:'active'}]
 ]);let queue=Promise.resolve();const copy=x=>x===undefined?undefined:structuredClone(x);
 const db={
  doc(p){
   return {path:p,id:p.split('/').at(-1),get:async()=>({exists:records.has(p),id:p.split('/').at(-1),data:()=>copy(records.get(p))}),collection(n){
    const prefix=p+'/'+n+'/';return {doc:i=>db.doc(prefix+i),orderBy(){return this},limit(){return this},get:async()=>({docs:[...records].filter(([k])=>k.startsWith(prefix)&&!k.slice(prefix.length).includes('/')).map(([k,v])=>({id:k.slice(prefix.length),data:()=>copy(v)}))})};
   }};
  },
  runTransaction(fn){
   const result=queue.then(async()=>{const writes=[];const tx={get:async r=>r.get(),set:(r,d,o)=>writes.push(()=>records.set(r.path,copy(o?.merge?{...records.get(r.path),...d}:d))),update:(r,d)=>writes.push(()=>records.set(r.path,{...records.get(r.path),...copy(d)}))};const out=await fn(tx);writes.forEach(w=>w());return out});queue=result.catch(()=>{});return result;
  }
 };return {db,records};
}
test('Local E2E registration uses private bytes, owner/reviewer access and real review contract',async()=>{
 const root=await fs.mkdtemp(path.join(os.tmpdir(),'vifarm-private-e2e-'));const store=new LocalPrivateStorage(root);const h=memory();const service=createStoreRegistrationService({db:h.db,bucket:store,now:()=>1000});
 const pdf=Buffer.from('%PDF-1.4\n[VIFARM TEST] synthetic document only');const payload={requestId:'doc_test',mimeType:'application/pdf',contentBase64:pdf.toString('base64')};
 assert.deepEqual(await service.uploadStoreDocument('seller','test-store',payload),{documentId:'doc_test'});
 assert.equal((await service.readStoreDocument('seller','test-store','doc_test')).contentBase64,payload.contentBase64);
 assert.equal((await service.readStoreDocument('admin','test-store','doc_test')).contentBase64,payload.contentBase64);
 await assert.rejects(()=>service.readStoreDocument('outsider','test-store','doc_test'),e=>e.code==='forbidden');
 const profile={storeType:'business',businessSubtype:'coop',storeName:'[VIFARM TEST] Local Store',contactName:'[VIFARM TEST] Owner',phone:'0900000000',address:'Synthetic QA address',region:'Lam Dong',targetCategories:['fruit'],fulfillmentMethods:['pickup']};
 const submitted=await service.submitStoreRegistration('seller','test-store',{requestId:'submit_test',expectedVersion:1,profile,documentIds:['doc_test'],taxCode:'QA-ONLY',representative:'[VIFARM TEST] Representative'});assert.deepEqual(submitted,{storeId:'test-store',version:2,status:'pending'});
 const reviewed=await service.reviewStoreRegistration('admin','test-store',{requestId:'review_test',expectedVersion:2,action:'approved',reason:''});assert.deepEqual(reviewed,{storeId:'test-store',status:'approved',version:2});
 assert.equal(h.records.get('stores/test-store').status,'approved');assert.equal(h.records.get('stores/test-store').verificationDocs,undefined);await fs.rm(root,{recursive:true,force:true});
});
