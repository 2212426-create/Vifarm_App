'use strict';
// Real Auth, Firestore, Storage Admin SDK and Firebase Rules. Demo-only.
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { initializeTestEnvironment, assertFails } = require('@firebase/rules-unit-testing');
const { initializeApp, deleteApp } = require('firebase-admin/app');
const { getFirestore } = require('firebase-admin/firestore');
const { getAuth } = require('firebase-admin/auth');
const { getStorage } = require('firebase-admin/storage');
const { getDatabase } = require('firebase-admin/database');
const { createService } = require('../src/service.cjs');
const { createStoreRegistrationService } = require('../src/store-registration.cjs');
const { createApp } = require('../src/server.cjs');
const root = path.resolve(__dirname, '../../..');
async function main() {
  const projectId='demo-vifarm-recovery';
  const storeId = `reg-farm-${Date.now()}`;
  for (const [key,value] of Object.entries({GCLOUD_PROJECT:projectId,FIRESTORE_EMULATOR_HOST:'127.0.0.1:8187',FIREBASE_AUTH_EMULATOR_HOST:'127.0.0.1:9097',FIREBASE_DATABASE_EMULATOR_HOST:'127.0.0.1:9007',FIREBASE_STORAGE_EMULATOR_HOST:'127.0.0.1:9197'})) assert.equal(process.env[key],value);
  const env=await initializeTestEnvironment({projectId,
    firestore:{host:'127.0.0.1',port:8187,rules:fs.readFileSync(path.join(root,'firebase/firestore.rules'),'utf8')},
    storage:{host:'127.0.0.1',port:9197,rules:fs.readFileSync(path.join(root,'firebase/storage.rules'),'utf8')},
  });
  const app=initializeApp({projectId,storageBucket:`${projectId}.appspot.com`,databaseURL:`http://127.0.0.1:9007/?ns=${projectId}-default-rtdb`},'registration-sdk');
  const db=getFirestore(app),auth=getAuth(app),bucket=getStorage(app).bucket();
  const results=[],logs=[],pass=name=>{results.push({name,result:'PASS'});console.log('PASS',name);};
  let server,complete=false;
  try {
    const tokens={};
    for(const [uid,role] of [['reg_owner','user'],['reg_admin','admin'],['reg_mod','moderator'],['reg_other','user'],['reg_viewer','viewer']]) {
      try { await auth.createUser({uid,email:`${uid}@emulator.invalid`,password:'emulator-only-password'}); }
      catch (error) { if (error.code !== 'auth/uid-already-exists') throw error; }
      await db.doc(`users/${uid}`).set({status:'active',role});
      const response=await fetch('http://127.0.0.1:9097/identitytoolkit.googleapis.com/v1/accounts:signInWithPassword?key=demo-emulator-key',{method:'POST',headers:{'Content-Type':'application/json'},body:JSON.stringify({email:`${uid}@emulator.invalid`,password:'emulator-only-password',returnSecureToken:true})});
      assert.equal(response.status,200);tokens[uid]=(await response.json()).idToken;
    }
    const dependencies={db,auth,rtdb:getDatabase(app)};
    // Storage Emulator has no GCS IAM/PAP implementation. Only this test injects
    // its local privacy boundary; production uses assertPrivateBucket unchanged.
    // SDK bytes and Firebase Storage Rules below are real. IAM/PAP is NOT certified.
    const registration=createStoreRegistrationService({...dependencies,bucket,verifyBucketPrivacy:async()=>{
      assert.equal(process.env.GCLOUD_PROJECT,projectId);
      assert.equal(process.env.FIREBASE_STORAGE_EMULATOR_HOST,'127.0.0.1:9197');return true;
    }});
    server=createApp({auth,service:{...createService(dependencies),...registration},log:e=>logs.push(e)}).listen(0,'127.0.0.1');
    await new Promise(r=>server.once('listening',r));
    const base=`http://127.0.0.1:${server.address().port}`;
    const request=async(uid,method,url,body)=>{
      const response=await fetch(base+url,{method,headers:{...(uid?{Authorization:`Bearer ${tokens[uid]}`}:{}) ,'Content-Type':'application/json'},...(body?{body:JSON.stringify(body)}:{})});
      return {status:response.status,body:await response.json()};
    };
    const profile={storeType:'business',businessSubtype:'coop',storeName:'QA registration',contactName:'QA seller',phone:'0900000000',address:'QA Address',region:'QA Province',targetCategories:['fruit'],fulfillmentMethods:['agreed_delivery']};
    await env.authenticatedContext('reg_owner').firestore().doc(`stores/${storeId}`).set({...profile,storeId:`${storeId}`,ownerId:'reg_owner',status:'draft',version:1,operatingStatus:'active'});
    const prefix=`/v1/stores/${storeId}`;
    const file={requestId:'file1',mimeType:'image/png',contentBase64:'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+aGx8AAAAASUVORK5CYII='};
    assert.equal((await request(null,'POST',prefix+'/documents',file)).status,401);
    assert.equal((await request('reg_other','POST',prefix+'/documents',file)).status,403);
    assert.equal((await request('reg_owner','POST',prefix+'/documents',file)).status,200);
    assert.equal((await request('reg_owner','POST',prefix+'/documents',file)).status,200);
    const privateDoc=(await db.doc(`store_registration_private/${storeId}/documents/file1`).get()).data();
    const [metadata]=await bucket.file(privateDoc.objectPath).getMetadata();
    assert.equal(metadata.metadata.firebaseStorageDownloadTokens,undefined);
    pass('Authenticated private upload uses real Admin Storage SDK, immutable object ID and idempotent retry');
    assert.equal((await request('reg_other','GET',prefix+'/documents/file1')).status,403);
    assert.equal((await request('reg_viewer','GET',prefix+'/registration')).status,403);
    assert.equal((await request('reg_admin','GET',prefix+'/documents/file1')).body.contentBase64,file.contentBase64);
    await assertFails(env.authenticatedContext('reg_owner').firestore().doc(`store_registration_private/${storeId}/documents/file1`).get());
    await assertFails(env.authenticatedContext('reg_admin').storage(`gs://${projectId}.appspot.com`).ref(privateDoc.objectPath).getDownloadURL());
    const direct=await fetch(`http://127.0.0.1:9197/v0/b/${projectId}.appspot.com/o/${encodeURIComponent(privateDoc.objectPath)}?alt=media`);
    assert.ok([401,403].includes(direct.status));
    pass('Owner/staff use API bytes; outsider/viewer, direct Firestore and public Storage URLs are denied');
    const draft={expectedVersion:1,documentIds:['file1'],taxCode:'QA-PRIVATE-TAX',representative:'QA-PRIVATE-PERSON'};
    assert.equal((await request('reg_owner','POST',prefix+'/registration/draft',draft)).status,200);
    assert.equal((await request('reg_owner','GET',prefix+'/registration')).body.taxCode,draft.taxCode);
    const submit={...draft,requestId:'submit1',profile};
    const first=await request('reg_owner','POST',prefix+'/registration',submit);
    assert.equal(first.status,200);assert.equal(first.body.version,2);
    assert.deepEqual(await request('reg_owner','POST',prefix+'/registration',submit),first);
    const publicData=(await env.unauthenticatedContext().firestore().doc(`stores/${storeId}`).get()).data();
    assert.ok(!JSON.stringify(publicData).includes('QA-PRIVATE'));
    await assertFails(env.authenticatedContext('reg_owner').firestore().doc(`stores/${storeId}`).update({status:'approved'}));
    pass('Private draft reload and versioned submit persist; no sensitive metadata in publicly readable store');
    const review={requestId:'review1',expectedVersion:2,action:'approved',reason:''};
    assert.equal((await request('reg_viewer','POST',`/v1/admin/stores/${storeId}/review`,review)).status,403);
    const reviewed=await request('reg_admin','POST',`/v1/admin/stores/${storeId}/review`,review);
    assert.equal(reviewed.status,200);
    assert.deepEqual(await request('reg_admin','POST',`/v1/admin/stores/${storeId}/review`,review),reviewed);
    assert.equal((await db.collection(`store_registration_private/${storeId}/audit`).get()).size,1);
    assert.equal((await request('reg_mod','POST',`/v1/admin/stores/${storeId}/review`,{...review,requestId:'stale'})).status,409);
    assert.equal((await request('reg_owner','POST',prefix+'/documents',{...file,requestId:'late'})).status,409);
    pass('Staff review records one audit; replay returns original result and stale/late mutations are denied');
    assert.ok(!JSON.stringify(logs).includes(file.contentBase64));assert.ok(!JSON.stringify(logs).includes('QA-PRIVATE'));
    pass('HTTP request logs contain neither verification bytes nor private tax/representative payloads');
    complete=true;
  } finally {
    if(server)await new Promise(r=>server.close(r));
    fs.writeFileSync(path.join(root,'.tooling/report-audit/registration-emulator-results.json'),JSON.stringify({outcome:complete?'PASS':'FAIL',projectId,executedAt:new Date().toISOString(),boundary:'Real Auth/Firestore/Storage Admin SDK and Rules; GCS IAM/PAP not emulated or certified',tests:results,logs},null,2));
    await deleteApp(app);await env.cleanup();
  }
}
main().then(()=>process.exit(0)).catch(e=>{console.error(e.stack);process.exit(1);});
