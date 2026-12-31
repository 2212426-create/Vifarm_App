'use strict';
const {test}=require('node:test'),assert=require('node:assert/strict');
const fs=require('node:fs/promises'),os=require('node:os'),path=require('node:path'),crypto=require('node:crypto');
const {LocalPrivateStorage}=require('../src/local-private-storage.cjs');
const {createStoreRegistrationService,documentBytes}=require('../src/store-registration.cjs');
// In-memory metadata only: no Firebase SDK, ADC, RTDB, network or real store.
function metadata(){
 const records=new Map([['stores/isolated',{ownerId:'owner',status:'draft',version:1}]]);
 for(const [uid,role] of [['owner','user'],['admin','admin'],['reviewer','moderator'],['viewer','viewer'],['outsider','user']])records.set('users/'+uid,{role,status:'active'});
 const db={doc(p){return {path:p,id:p.split('/').at(-1),get:async()=>({exists:records.has(p),data:()=>structuredClone(records.get(p))}),collection:n=>({doc:id=>db.doc(p+'/'+n+'/'+id)})};},async runTransaction(fn){
  const writes=[];const result=await fn({get:r=>r.get(),set:(r,d,o)=>writes.push(()=>records.set(r.path,structuredClone(o?.merge?{...records.get(r.path),...d}:d))),update:(r,d)=>writes.push(()=>records.set(r.path,{...records.get(r.path),...structuredClone(d)}))});writes.forEach(w=>w());return result;
 }};return {db,records};
}
test('isolated private document I/O, authorization, validation and cleanup without production records',async()=>{
 const root=await fs.mkdtemp(path.join(os.tmpdir(),'vifarm-private-io-'));
 try{
  const {db,records}=metadata(),storage=new LocalPrivateStorage(root),service=createStoreRegistrationService({db,bucket:storage});
  const bytes=Buffer.from('%PDF-1.4\nIsolated fixture; not an identity document.\n%%EOF');
  const payload={requestId:'document_io',mimeType:'application/pdf',contentBase64:bytes.toString('base64')};
  assert.deepEqual(await service.uploadStoreDocument('owner','isolated',payload),{documentId:'document_io'});
  for(const uid of ['owner','admin','reviewer']){
   const result=await service.readStoreDocument(uid,'isolated','document_io');assert.equal(result.contentBase64,payload.contentBase64);
  }
  for(const uid of ['viewer','outsider'])await assert.rejects(service.readStoreDocument(uid,'isolated','document_io'),e=>e.code==='forbidden');
  await assert.rejects(service.uploadStoreDocument('outsider','isolated',{...payload,requestId:'unauthorized'}),e=>e.code==='forbidden');
  await assert.rejects(service.readStoreDocument('owner','isolated','missing'),e=>e.code==='not-found');
  for(const mimeType of ['text/plain','image/png','image/jpeg'])assert.throws(()=>documentBytes({...payload,mimeType}),e=>e.code==='validation');
  for(const bytes of [Buffer.alloc(0),Buffer.alloc(5*1024*1024+1)])assert.throws(()=>documentBytes({...payload,contentBase64:bytes.toString('base64')}),e=>e.code==='validation');
  assert.equal(records.get('stores/isolated').status,'draft');assert.equal(records.get('stores/isolated').version,1);
  const docs=[...records].filter(([p])=>p.startsWith('store_registration_private/isolated/documents/'));assert.equal(docs.length,1);
  const meta=docs[0][1];assert.equal(meta.contentHash,crypto.createHash('sha256').update(bytes).digest('hex'));
  const [objectMeta]=await storage.file(meta.objectPath).getMetadata();assert.equal(objectMeta.size,bytes.length);assert.equal(objectMeta.cacheControl,'private, no-store');
  assert.equal(objectMeta.metadata.firebaseStorageDownloadTokens,undefined);
 }finally{
  assert.equal(path.dirname(root),path.resolve(os.tmpdir()));assert.ok(path.basename(root).startsWith('vifarm-private-io-'));
  await fs.rm(root,{recursive:true,force:true});await assert.rejects(fs.stat(root),e=>e.code==='ENOENT');
 }
});
