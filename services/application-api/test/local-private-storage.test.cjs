'use strict';
const {test}=require('node:test');const assert=require('node:assert/strict');const fs=require('node:fs/promises');const os=require('node:os');const path=require('node:path');
const {LocalPrivateStorage,createLocalPrivateStorageFromEnv,safeObjectPath}=require('../src/local-private-storage.cjs');
async function cleanup(root){assert.equal(path.dirname(path.resolve(root)),path.resolve(os.tmpdir()));assert.ok(path.basename(root).startsWith('vifarm-private-'));await fs.rm(root,{recursive:true,force:true});}
test('local private adapter stores bytes and sidecar outside workspace without public URL',async()=>{
 const root=await fs.mkdtemp(path.join(os.tmpdir(),'vifarm-private-'));const storage=new LocalPrivateStorage(root);const object=storage.file('store_verification/seller/store/doc_pdf_hash');const bytes=Buffer.from('%PDF-1.4\n[VIFARM TEST]');
 await object.save(bytes,{preconditionOpts:{ifGenerationMatch:0},metadata:{contentType:'application/pdf',cacheControl:'private, no-store',metadata:{vifarmDigest:'hash'}}});
 assert.deepEqual(await object.download(),[bytes]);const [m]=await object.getMetadata();assert.equal(m.metadata.vifarmDigest,'hash');assert.equal(m.contentType,'application/pdf');assert.equal(m.cacheControl,'private, no-store');
 const files=await fs.readdir(path.join(root,'store_verification/seller/store'));assert.equal(files.length,2);assert.ok(!files.some(x=>x.endsWith('.url')||x.endsWith('.base64')));await cleanup(root);
});
test('path traversal, overwrite and non-absolute/unapproved configuration are refused',async()=>{
 for(const value of ['../escape','/absolute','a//b','a\\b','a/./b','a/../b'])assert.throws(()=>safeObjectPath(value));
 const root=await fs.mkdtemp(path.join(os.tmpdir(),'vifarm-private-')),storage=new LocalPrivateStorage(root),object=storage.file('a/b');await object.save(Buffer.from('x'),{preconditionOpts:{ifGenerationMatch:0}});await assert.rejects(()=>object.save(Buffer.from('y'),{preconditionOpts:{ifGenerationMatch:0}}),e=>e.code===412);await cleanup(root);
 assert.equal(createLocalPrivateStorageFromEnv({VIFARM_PRIVATE_STORAGE_PROVIDER:'gcs',VIFARM_LOCAL_RUNTIME:'true'}),null);
 assert.throws(()=>createLocalPrivateStorageFromEnv({VIFARM_PRIVATE_STORAGE_PROVIDER:'local',VIFARM_LOCAL_RUNTIME:'false',VIFARM_LOCAL_PRIVATE_STORAGE_DIR:'C:\\temp'}));
 assert.throws(()=>new LocalPrivateStorage(process.cwd()));
});

test('workspace containment is independent of the process working directory',async()=>{
 const previous=process.cwd(),root=await fs.mkdtemp(path.join(os.tmpdir(),'vifarm-private-'));
 try{process.chdir(root);assert.throws(()=>new LocalPrivateStorage(path.resolve(__dirname,'../../../apps/admin-web/public')));}
 finally{process.chdir(previous);await cleanup(root);}
});

test('concurrent creates cannot replace data or mix document metadata',async()=>{
 const root=await fs.mkdtemp(path.join(os.tmpdir(),'vifarm-private-'));
 try{
  const object=new LocalPrivateStorage(root).file('store_verification/user/store/doc');
  const options=digest=>({preconditionOpts:{ifGenerationMatch:0},metadata:{contentType:'application/pdf',metadata:{vifarmDigest:digest}}});
  const results=await Promise.allSettled([object.save(Buffer.from('A'),options('A')),object.save(Buffer.from('B'),options('B'))]);
  assert.equal(results.filter(r=>r.status==='fulfilled').length,1);assert.equal(results.find(r=>r.status==='rejected').reason.code,412);
  const [bytes]=await object.download(),[meta]=await object.getMetadata();assert.equal(bytes.toString(),meta.metadata.vifarmDigest);
 }finally{await cleanup(root);}
});

test('metadata write failure removes only the newly owned data; retry remains possible',async()=>{
 const root=await fs.mkdtemp(path.join(os.tmpdir(),'vifarm-private-'));
 try{
  const storage=new LocalPrivateStorage(root),object=storage.file('doc'),blockingMetadata=path.join(root,'doc.meta.json');
  await fs.mkdir(blockingMetadata);
  await assert.rejects(object.save(Buffer.from('A'),{preconditionOpts:{ifGenerationMatch:0}}));
  await assert.rejects(fs.stat(path.join(root,'doc')),e=>e.code==='ENOENT');assert.ok((await fs.stat(blockingMetadata)).isDirectory());
  await fs.rmdir(blockingMetadata);await object.save(Buffer.from('B'),{preconditionOpts:{ifGenerationMatch:0}});assert.equal((await object.download())[0].toString(),'B');
 }finally{await cleanup(root);}
});

test('provider metadata cannot claim readiness for a missing private directory',async()=>{
 const root=await fs.mkdtemp(path.join(os.tmpdir(),'vifarm-private-'));
 try{await assert.rejects(new LocalPrivateStorage(path.join(root,'missing')).getMetadata());}
 finally{await cleanup(root);}
});
