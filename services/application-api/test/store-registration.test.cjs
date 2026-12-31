const { test } = require('node:test');
const assert = require('node:assert/strict');
const { createStoreRegistrationService, documentBytes, registrationProfile } = require('../src/store-registration.cjs');

// Explicit transaction/object-store doubles. Rules/SDK acceptance is separate.
function harness() {
  const records = new Map(), objects = new Map(); let queue = Promise.resolve(), saves = 0;
  for (const [uid, role] of [['seller','user'],['other','user'],['admin','admin'],['mod','moderator'],['viewer','viewer']]) records.set(`users/${uid}`, {role,status:'active',username:uid});
  records.set('stores/farm', {ownerId:'seller',status:'draft',version:1,operatingStatus:'active'});
  const copy = v => v === undefined ? undefined : structuredClone(v);
  const db = {
    doc(path) { return {path,id:path.split('/').at(-1),get:async()=>({exists:records.has(path),id:path.split('/').at(-1),data:()=>copy(records.get(path))}),
      collection(name) { const prefix=path+'/'+name+'/'; return {doc:id=>db.doc(prefix+id),orderBy(){return this;},limit(){return this;},
        get:async()=>({docs:[...records].filter(([k])=>k.startsWith(prefix)&&!k.slice(prefix.length).includes('/')).map(([k,v])=>({id:k.slice(prefix.length),data:()=>copy(v)}))})}; }}; },
    runTransaction(fn) { const result=queue.then(async()=>{const writes=[]; const value=await fn({
      get:async ref=>{assert.equal(writes.length,0,'All transaction reads precede writes'); return ref.get();},
      set:(ref,data,opts)=>writes.push(()=>records.set(ref.path,copy(opts?.merge?{...records.get(ref.path),...data}:data))),
      update:(ref,data)=>writes.push(()=>{assert.ok(records.has(ref.path));records.set(ref.path,{...records.get(ref.path),...copy(data)});}),
    }); writes.forEach(w=>w()); return value;}); queue=result.catch(()=>{});return result; },
  };
  const bucket={getMetadata:async()=>[{iamConfiguration:{publicAccessPrevention:'enforced',uniformBucketLevelAccess:{enabled:true}}}],file(path){return {
    save:async(bytes,opts)=>{if(objects.has(path))throw Object.assign(Error('exists'),{code:412});saves++;assert.equal(opts.preconditionOpts.ifGenerationMatch,0);assert.equal(opts.metadata.metadata.firebaseStorageDownloadTokens,undefined);objects.set(path,{bytes:Buffer.from(bytes),metadata:opts.metadata});},
    getMetadata:async()=>[{size:objects.get(path).bytes.length,metadata:objects.get(path).metadata.metadata}],
    download:async()=>[objects.get(path).bytes],
  };}};
  return {records,objects,db,bucket,service:createStoreRegistrationService({db,bucket,now:()=>1000}),saves:()=>saves};
}
const profile={storeType:'individual',storeName:'QA Farm',contactName:'QA Owner',phone:'0900000000',address:'QA Address',region:'QA Province',targetCategories:['fruit'],fulfillmentMethods:['pickup']};
const input={requestId:'submit1',expectedVersion:1,profile,documentIds:[],taxCode:'',representative:''};
const document={requestId:'doc1',mimeType:'application/pdf',contentBase64:Buffer.from('%PDF-1.4\nQA fixture only').toString('base64')};
const code = expected => e => e.code === expected;

test('atomic draft saves public/private together, retries safely and rejects stale editors',async()=>{
  const h=harness();
  const before=structuredClone(h.records.get('stores/farm'));
  const request={expectedVersion:1,profile:{...profile,storeName:'First draft'},expectedProfile:before,
    expectedPrivate:{documentIds:[],taxCode:'',representative:''},documentIds:[],taxCode:'first',representative:''};
  await h.service.saveStorePrivateDraft('seller','farm',request);
  assert.equal(h.records.get('stores/farm').storeName,'First draft');
  assert.equal(h.records.get('store_registration_private/farm').taxCode,'first');
  assert.equal(h.records.get('stores/farm').taxCode,undefined);
  const saved=structuredClone([...h.records]);
  await h.service.saveStorePrivateDraft('seller','farm',request);
  assert.deepEqual([...h.records],saved);
  await assert.rejects(()=>h.service.saveStorePrivateDraft('seller','farm',{...request,profile:{...profile,storeName:'Stale edit'},taxCode:'stale'}),code('draft-conflict'));
  assert.deepEqual([...h.records],saved);
  await assert.rejects(()=>h.service.saveStorePrivateDraft('seller','farm',{expectedVersion:1,documentIds:[],taxCode:'old client'}),code('draft-preimage'));
});
test('concurrent draft editors cannot combine one public edit with another private edit',async()=>{
  const h=harness(),before=structuredClone(h.records.get('stores/farm'));
  const base={expectedVersion:1,expectedProfile:before,expectedPrivate:{documentIds:[],taxCode:'',representative:''},documentIds:[],representative:''};
  const results=await Promise.allSettled(['one','two'].map(name=>h.service.saveStorePrivateDraft('seller','farm',{...base,profile:{...profile,storeName:name},taxCode:name})));
  assert.equal(results.filter(x=>x.status==='fulfilled').length,1);
  assert.equal(h.records.get('stores/farm').storeName,h.records.get('store_registration_private/farm').taxCode);
});
test('invalid private reference never partially updates an atomic public draft',async()=>{
  const h=harness(),before=structuredClone(h.records.get('stores/farm'));
  await assert.rejects(()=>h.service.saveStorePrivateDraft('seller','farm',{expectedVersion:1,profile,expectedProfile:before,
    expectedPrivate:{documentIds:[],taxCode:'',representative:''},documentIds:['missing'],taxCode:'',representative:''}),code('document'));
  assert.deepEqual(h.records.get('stores/farm'),before);
  assert.equal(h.records.has('store_registration_private/farm'),false);
});
test('submission cannot overwrite another editor between atomic save and submit',async()=>{
  const h=harness(),before=structuredClone(h.records.get('stores/farm'));
  await h.service.saveStorePrivateDraft('seller','farm',{expectedVersion:1,profile,expectedProfile:before,
    expectedPrivate:{documentIds:[],taxCode:'',representative:''},documentIds:[],taxCode:'',representative:''});
  h.records.get('stores/farm').storeName='Newer editor';
  await assert.rejects(()=>h.service.submitStoreRegistration('seller','farm',input),code('draft-conflict'));
  assert.equal(h.records.get('stores/farm').status,'draft');
  assert.equal(h.records.get('stores/farm').storeName,'Newer editor');
});

test('private readiness: PNG JPEG PDF bytes round-trip only to owner and reviewers',async()=>{
  const h=harness();
  // Signature-level adapter fixtures; this test does not certify image/PDF rendering.
  const samples=[['png','image/png',Buffer.from('89504e470d0a1a0a00000000','hex')],
    ['jpeg','image/jpeg',Buffer.from('ffd8ffe00000ffd9','hex')],
    ['pdf','application/pdf',Buffer.from('%PDF-1.4\n[VIFARM TEST] no personal data')]];
  for(const [requestId,mimeType,bytes] of samples){
    const payload={requestId,mimeType,contentBase64:bytes.toString('base64')};
    await h.service.uploadStoreDocument('seller','farm',payload);
    for(const uid of ['seller','admin','mod'])assert.deepEqual(await h.service.readStoreDocument(uid,'farm',requestId),{documentId:requestId,mimeType,contentBase64:payload.contentBase64});
    for(const uid of ['viewer','other'])await assert.rejects(()=>h.service.readStoreDocument(uid,'farm',requestId),code('forbidden'));
    for(const wrongType of ['image/png','image/jpeg','application/pdf'].filter(v=>v!==mimeType))
      await assert.rejects(()=>h.service.uploadStoreDocument('seller','farm',{...payload,requestId:`wrong_${requestId}`,mimeType:wrongType}),code('validation'));
  }
  assert.equal(h.objects.size,3);
  for(const object of h.objects.values())assert.equal(object.metadata.cacheControl,'private, no-store');
});

test('private readiness: retry and selected-document replacement retain immutable originals',async()=>{
  const h=harness(), original=h.bucket.file.bind(h.bucket);let failOnce=true;
  h.bucket.file=path=>{const object=original(path);return {...object,save:async(...args)=>{if(failOnce){failOnce=false;throw Error('isolated transient outage');}return object.save(...args);}};};
  await assert.rejects(()=>h.service.uploadStoreDocument('seller','farm',document),/transient outage/);
  assert.equal(h.objects.size,0);
  await h.service.uploadStoreDocument('seller','farm',document);
  await h.service.uploadStoreDocument('seller','farm',document);
  const replacement={...document,requestId:'replacement',contentBase64:Buffer.from('%PDF-1.4\nreplacement sample').toString('base64')};
  await h.service.uploadStoreDocument('seller','farm',replacement);
  await h.service.saveStorePrivateDraft('seller','farm',{expectedVersion:1,documentIds:['replacement'],taxCode:'',representative:''});
  assert.deepEqual((await h.service.storeRegistration('seller','farm')).documentIds,['replacement']);
  assert.equal(h.objects.size,2);assert.equal(h.saves(),2);
  assert.equal((await h.service.readStoreDocument('seller','farm','doc1')).contentBase64,document.contentBase64);
});

test('private readiness: loss of public-access prevention blocks upload and download',async()=>{
  const h=harness();await h.service.uploadStoreDocument('seller','farm',document);
  h.bucket.getMetadata=async()=>[{iamConfiguration:{publicAccessPrevention:'inherited',uniformBucketLevelAccess:{enabled:true}}}];
  await assert.rejects(()=>h.service.readStoreDocument('seller','farm','doc1'),code('private-storage-unavailable'));
  await assert.rejects(()=>h.service.uploadStoreDocument('seller','farm',{...document,requestId:'unsafe'}),code('private-storage-unavailable'));
  assert.equal(h.objects.size,1);
});

test('omitted optional draft fields normalize consistently between submission and staff review',async()=>{
  const h=harness();
  Object.assign(h.records.get('stores/farm'), {description:'old draft',avatarUrl:'https://example.invalid/old.png',latitude:11,longitude:108});
  await h.service.submitStoreRegistration('seller','farm',input);
  const reviewed=await h.service.reviewStoreRegistration('admin','farm',{requestId:'review1',expectedVersion:2,action:'approved',reason:''});
  assert.equal(reviewed.status,'approved');
});

test('registration validates required profile, coordinates, bytes and size without accepting URLs',()=>{
  assert.equal(registrationProfile(profile).storeName,'QA Farm');
  for(const p of [{...profile,phone:'bad'},{...profile,latitude:91,longitude:1},{...profile,targetCategories:[]}]) assert.throws(()=>registrationProfile(p),code('validation'));
  assert.ok(documentBytes(document).length);
  for(const d of [{...document,mimeType:'text/html'},{...document,contentBase64:'https://example.test/private.pdf'},{...document,contentBase64:Buffer.alloc(5*1024*1024+1).toString('base64')}]) assert.throws(()=>documentBytes(d),code('validation'));
});

test('owner submission and staff review use idempotent transactions, versions and server identity',async()=>{
  const h=harness(), s=h.service;
  await assert.rejects(()=>s.submitStoreRegistration('other','farm',input),code('forbidden'));
  const result=await s.submitStoreRegistration('seller','farm',{...input,profile:{...profile,ownerId:'other',role:'admin',taxCode:'DO-NOT-COPY'}});
  assert.equal(result.version,2);assert.equal(h.records.get('stores/farm').ownerId,'seller');
  assert.equal(h.records.get('stores/farm').taxCode,undefined);assert.equal(h.records.get('stores/farm').role,undefined);
  assert.deepEqual(await s.submitStoreRegistration('seller','farm',input),result);
  const review={requestId:'review1',expectedVersion:2,action:'approved',reason:''};
  await assert.rejects(()=>s.reviewStoreRegistration('seller','farm',review),code('forbidden'));
  await assert.rejects(()=>s.reviewStoreRegistration('viewer','farm',review),code('forbidden'));
  const reviewed=await s.reviewStoreRegistration('mod','farm',review);
  assert.deepEqual(await s.reviewStoreRegistration('mod','farm',review),reviewed);
  assert.equal(h.records.get('stores/farm').reviewedBy,'mod');
  assert.equal(h.records.get('notification_outbox/store_farm_review1').type, 'store');
  assert.equal(h.records.get('notification_outbox/store_farm_review1').targetUid, 'seller');
  assert.equal([...h.records.keys()].filter(k=>k.startsWith('audit_logs/')).length,1);
});

test('private object upload/read and business draft never expose document paths in public store',async()=>{
  const h=harness(),s=h.service;
  await assert.rejects(()=>s.uploadStoreDocument('other','farm',document),code('forbidden'));
  assert.deepEqual(await s.uploadStoreDocument('seller','farm',document),{documentId:'doc1'});
  await s.uploadStoreDocument('seller','farm',document);assert.equal(h.saves(),1);
  await assert.rejects(()=>s.uploadStoreDocument('seller','farm',{...document,contentBase64:Buffer.from('%PDF-different').toString('base64')}),code('idempotency-conflict'));
  await s.saveStorePrivateDraft('seller','farm',{expectedVersion:1,documentIds:['doc1'],taxCode:'PRIVATE',representative:'PRIVATE'});
  const details=await s.storeRegistration('admin','farm');assert.equal(details.taxCode,'PRIVATE');assert.equal(details.documents[0].objectPath,undefined);
  await assert.rejects(()=>s.storeRegistration('other','farm'),code('forbidden'));
  await assert.rejects(()=>s.readStoreDocument('viewer','farm','doc1'),code('forbidden'));
  assert.equal((await s.readStoreDocument('mod','farm','doc1')).contentBase64,document.contentBase64);
  const business={...input,profile:{...profile,storeType:'business',businessSubtype:'coop'},taxCode:'PRIVATE',representative:'PRIVATE'};
  await assert.rejects(()=>s.submitStoreRegistration('seller','farm',business),code('validation'));
  await s.submitStoreRegistration('seller','farm',{...business,documentIds:['doc1']});
  for(const key of ['taxCode','representative','documentIds','verificationDocs']) assert.equal(h.records.get('stores/farm')[key],undefined);
});

test('stale versions, changed pending profiles, concurrent reviews and legacy records fail closed',async()=>{
  const h=harness(),s=h.service;
  await s.submitStoreRegistration('seller','farm',input);
  const review={requestId:'review1',expectedVersion:2,action:'needs_changes',reason:'QA correction'};
  h.records.get('stores/farm').storeName='Changed after submission';
  await assert.rejects(()=>s.reviewStoreRegistration('admin','farm',review),code('store-version'));
  h.records.get('stores/farm').storeName=profile.storeName;
  const results=await Promise.allSettled([s.reviewStoreRegistration('admin','farm',review),s.reviewStoreRegistration('mod','farm',{...review,requestId:'other-review'})]);
  assert.equal(results.filter(r=>r.status==='fulfilled').length,1);
  await assert.rejects(()=>s.submitStoreRegistration('seller','farm',{...input,requestId:'resubmit',expectedVersion:1}),code('store-version'));
  await s.submitStoreRegistration('seller','farm',{...input,requestId:'resubmit',expectedVersion:2});
  assert.equal(h.records.get('stores/farm').version,3);
  const legacy=harness();legacy.records.get('stores/farm').verificationDocs=['https://legacy.test/document'];
  await assert.rejects(()=>legacy.service.submitStoreRegistration('seller','farm',input),code('legacy-registration'));
});

test('storage absence/failure and forged document references do not create successful submission',async()=>{
  const h=harness();
  await assert.rejects(()=>createStoreRegistrationService({db:h.db}).uploadStoreDocument('seller','farm',document),code('private-storage-unavailable'));
  const broken=createStoreRegistrationService({db:h.db,bucket:{...h.bucket,file:()=>({save:async()=>{throw Error('offline');}})}});
  await assert.rejects(()=>broken.uploadStoreDocument('seller','farm',document),/offline/);
  assert.equal([...h.records.keys()].filter(k=>k.includes('/documents/')).length,0);
  await assert.rejects(()=>h.service.submitStoreRegistration('seller','farm',{...input,documentIds:['forged']}),code('document'));
  assert.equal(h.records.get('stores/farm').status,'draft');
  const unsafe=createStoreRegistrationService({db:h.db,bucket:{...h.bucket,getMetadata:async()=>[{}]}});
  await assert.rejects(()=>unsafe.uploadStoreDocument('seller','farm',document),code('private-storage-unavailable'));
});

test('private ACL, recovery after metadata loss and role revocation during read remain safe',async()=>{
  const h=harness();
  h.bucket.getMetadata=async()=>[{iamConfiguration:{publicAccessPrevention:'enforced',uniformBucketLevelAccess:{enabled:false}}}];
  const file=h.bucket.file.bind(h.bucket);
  h.bucket.file=path=>{const object=file(path),save=object.save;return {...object,save:async(bytes,opts)=>{assert.equal(opts.predefinedAcl,'private');return save(bytes,opts);}};};
  const s=createStoreRegistrationService({db:h.db,bucket:h.bucket});
  await s.uploadStoreDocument('seller','farm',document);
  // Fault injection in an in-memory double, never a production cleanup.
  h.records.delete('store_registration_private/farm/documents/doc1');
  await s.uploadStoreDocument('seller','farm',document);
  assert.equal(h.saves(),1);assert.equal(h.objects.size,1);
  const previous=h.bucket.file.bind(h.bucket);
  h.bucket.file=path=>{const object=previous(path);return {...object,download:async()=>{h.records.get('users/mod').role='viewer';return object.download();}};};
  await assert.rejects(()=>s.readStoreDocument('mod','farm','doc1'),code('forbidden'));
});


test('operating status changes use trusted staff API semantics and audit log', async () => {
  const h = harness();
  h.records.get('stores/farm').status = 'approved';
  const result = await h.service.setOperatingStatus('admin', 'farm', {
    requestId: 'operating1', expectedVersion: 1, expectedOperatingStatus: 'active', expectedUpdatedAt: 0, operatingStatus: 'suspended',
  });
  assert.deepEqual(result, {storeId: 'farm', operatingStatus: 'suspended', version: 1});
  assert.equal(h.records.get('stores/farm').operatingStatus, 'suspended');
  await assert.rejects(() => h.service.setOperatingStatus('seller', 'farm', {
    requestId: 'operating2', expectedVersion: 1, expectedOperatingStatus: 'active', expectedUpdatedAt: 0, operatingStatus: 'active',
  }), code('forbidden'));
  await assert.rejects(() => h.service.setOperatingStatus('admin', 'farm', {
    requestId: 'operating3', expectedVersion: 0, expectedOperatingStatus: 'active', expectedUpdatedAt: 0, operatingStatus: 'active',
  }), code('store-version'));
});


test('operating status rejects non-staff, unapproved stores and stale requests without audit success', async () => {
  const h = harness();
  for (const role of ['seller', 'viewer', 'other']) {
    await assert.rejects(() => h.service.setOperatingStatus(role, 'farm', {requestId:`negative_${role}`, expectedVersion:1, expectedOperatingStatus:'active', expectedUpdatedAt:0, operatingStatus:'suspended'}), code('forbidden'));
  }
  const before = [...h.records.keys()].filter(k => k.startsWith('audit_logs/store_operating_')).length;
  await assert.rejects(() => h.service.setOperatingStatus('admin', 'farm', {requestId:'negative_stale', expectedVersion:0, expectedOperatingStatus:'active', expectedUpdatedAt:0, operatingStatus:'suspended'}), code('store-version'));
  assert.equal([...h.records.keys()].filter(k => k.startsWith('audit_logs/store_operating_')).length, before);
  h.records.get('stores/farm').status = 'draft';
  await assert.rejects(() => h.service.setOperatingStatus('admin', 'farm', {requestId:'negative_draft', expectedVersion:1, expectedOperatingStatus:'active', expectedUpdatedAt:0, operatingStatus:'suspended'}), code('store-state'));
});

test('operating status is idempotent, binds its receipt to actor/payload and detects ABA changes', async () => {
  const h=harness();h.records.get('stores/farm').status='approved';
  const first={requestId:'first',expectedVersion:1,expectedOperatingStatus:'active',expectedUpdatedAt:0,operatingStatus:'suspended'};
  const original=await h.service.setOperatingStatus('admin','farm',first);
  assert.deepEqual(await h.service.setOperatingStatus('admin','farm',first),original);
  assert.equal([...h.records.keys()].filter(k=>k.startsWith('audit_logs/')).length,1);
  await assert.rejects(h.service.setOperatingStatus('mod','farm',first),code('idempotency-conflict'));
  await h.service.setOperatingStatus('mod','farm',{requestId:'reopen',expectedVersion:1,expectedOperatingStatus:'suspended',expectedUpdatedAt:1000,operatingStatus:'active'});
  assert.equal(h.records.get('stores/farm').updatedAt,1001);
  await assert.rejects(h.service.setOperatingStatus('admin','farm',{...first,requestId:'stale'}),code('store-version'));
  assert.equal(h.records.get('stores/farm').operatingStatus,'active');
});

test('operating status concurrent intents produce one transition and one audit; no-op produces none', async () => {
  const h=harness();h.records.get('stores/farm').status='approved';
  const input={expectedVersion:1,expectedOperatingStatus:'active',expectedUpdatedAt:0,operatingStatus:'suspended'};
  const results=await Promise.allSettled(['one','two'].map(requestId=>h.service.setOperatingStatus('admin','farm',{...input,requestId})));
  assert.equal(results.filter(r=>r.status==='fulfilled').length,1);
  assert.equal([...h.records.keys()].filter(k=>k.startsWith('audit_logs/')).length,1);
  await h.service.setOperatingStatus('admin','farm',{requestId:'noop',expectedVersion:1,expectedOperatingStatus:'suspended',expectedUpdatedAt:1000,operatingStatus:'suspended'});
  assert.equal([...h.records.keys()].filter(k=>k.startsWith('audit_logs/')).length,1);
});

test('operating status rechecks staff inside the transaction and requires a complete preimage', async () => {
  const h=harness();h.records.get('stores/farm').status='approved';
  const run=h.db.runTransaction.bind(h.db);
  h.db.runTransaction=fn=>run(tx=>{h.records.get('users/admin').role='viewer';return fn(tx);});
  await assert.rejects(h.service.setOperatingStatus('admin','farm',{requestId:'revoked',expectedVersion:1,expectedOperatingStatus:'active',expectedUpdatedAt:0,operatingStatus:'suspended'}),code('forbidden'));
  await assert.rejects(h.service.setOperatingStatus('mod','farm',{requestId:'incomplete',expectedVersion:1,operatingStatus:'suspended'}),code('validation'));
  assert.equal(h.records.get('stores/farm').operatingStatus,'active');
});
