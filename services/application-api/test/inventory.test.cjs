const {test}=require('node:test');
const assert=require('node:assert/strict');
const fs=require('node:fs');
const {PROJECT,validateEnvironment,schema,issues,safeError,readUrl,redactPolicy,policyObject}=require('../src/inventory.cjs');
test('inventory locks project and rejects conflicting/emulator configuration before reads',()=>{
  assert.doesNotThrow(()=>validateEnvironment(PROJECT,{}));
  assert.throws(()=>validateEnvironment('wrong-project',{}));
  for(const key of ['FIRESTORE_EMULATOR_HOST','FIREBASE_AUTH_EMULATOR_HOST','FIREBASE_DATABASE_EMULATOR_HOST','FIREBASE_STORAGE_EMULATOR_HOST','FIREBASE_EMULATOR_HUB','FIREBASE_DATABASE_URL','FIREBASE_CONFIG'])assert.throws(()=>validateEnvironment(PROJECT,{[key]:'test'}));
  assert.throws(()=>validateEnvironment(PROJECT,{GOOGLE_CLOUD_PROJECT:'different'}));
});
test('schema exports only types and schema allowlist; no dynamic UID, email, content or credential values',()=>{
  const secret='SENSITIVE_VALUE_1234';
  const result=schema({email:secret,message:secret,memberIds:[secret],seenBy:{'alice@private.example':secret},[secret]:{nested:secret},items:[{productId:secret,stock:5}]});
  const text=JSON.stringify(result);
  assert.ok(!text.includes(secret));assert.ok(!text.includes('alice@'));
  assert.equal(result['items[].stock'].number,1);
  assert.equal(result['seenBy.[dynamic-field-redacted]'].string,1);
});
test('legacy flags are observational; no inferred approval or inventory changes',()=>{
  assert.ok(issues('orders',{}).includes('legacy_contractVersion'));
  assert.ok(issues('videos',{isPublic:true,status:'active',moderationStatus:'approved',mediaState:'pending_analysis'}).includes('public_gate_conflict'));
  assert.ok(!issues('products',{saleType:'quote_required',stock:1,quantityStep:1,minOrderQuantity:1}).includes('invalid_listedPrice'));
});
test('HTTP allowlist rejects redirects/foreign project/token query and non-production hosts',()=>{
  assert.equal(readUrl(`https://firebaserules.googleapis.com/v1/projects/${PROJECT}/releases`).protocol,'https:');
  assert.equal(readUrl(`https://${PROJECT}-default-rtdb.asia-southeast1.firebasedatabase.app/Chats.json`).protocol,'https:');
  for(const u of ['http://localhost:9007','https://evil.example','https://firestore.googleapis.com/v1/projects/other/databases',`https://${PROJECT}-default-rtdb.firebaseio.com/?auth=secret`])assert.throws(()=>readUrl(u));
  assert.throws(()=>readUrl(`https://firestore.googleapis.com/v1/projects/${PROJECT}-different/databases`));
});
test('error and policy redaction excludes raw messages and credential-shaped literals',()=>{
  const e=Object.assign(Error('Bearer SECRET_TOKEN private@example.com'),{status:403});
  assert.deepEqual(safeError(e),{status:403,category:'permission-or-auth'});
  const source='allow read: if email == "private@example.com" || uid == "abcdefghijklmnopqrstuvw12345";';
  assert.ok(!redactPolicy(source).includes('private@example'));
  assert.ok(!redactPolicy(source).includes('abcdefghijklmnop'));
  const rules=policyObject({rules:{'.read':'auth.uid == "abcdefghijklmnopqrstuvw12345"','abcdefghijklmnopqrstuvw12345':{'.write':false}}});
  assert.ok(!JSON.stringify(rules).includes('abcdefghijklmnop'));
});
test('inventory implementation contains no remote mutation SDK calls or token persistence',()=>{
  const source=fs.readFileSync(require.resolve('../src/inventory.cjs'),'utf8');
  assert.ok(!/\.(?:set|update|delete|create|createUser|deleteUser|updateUser|batch|runTransaction)\(/.test(source.replace('cache.set(','').replace('.update(s)','')));
  assert.ok(source.includes("method:readBody?'POST':'GET'"));assert.ok(source.includes("redirect:'error'"));
  assert.ok(source.includes('runAggregationQuery|listCollectionIds'));
});
test('project metadata denial is observational and does not force business-read abort',()=>{
  const source=fs.readFileSync(require.resolve('../src/inventory.cjs'),'utf8');
  assert.ok(source.includes('identityFallback'));
  assert.ok(!source.includes("throw Error('Project verification failed, no data reads attempted')"));
  assert.ok(source.includes("approved constant + Windows ADC quota project"));
});
test('inventory diagnostics distinguish local denial, network and HTTP permission without leaking raw errors',()=>{
  const local=Object.assign(Error('secret ADC path'),{code:'EPERM',inventoryPhase:'credential-refresh'});
  assert.deepEqual(safeError(local),{status:null,category:'local-access-denied',code:'EPERM',phase:'credential-refresh'});
  const network=Object.assign(Error('https://private.example?token=secret'),{cause:{code:'ENOTFOUND'},inventoryPhase:'service-request'});
  assert.equal(safeError(network).category,'network-or-tls');
  assert.equal(safeError(network).code,'ENOTFOUND');
  assert.ok(!JSON.stringify(safeError(network)).includes('secret'));
  assert.equal(safeError({status:403}).category,'permission-or-auth');
  assert.ok(!JSON.stringify(safeError({code:'arbitrary-private-value'})).includes('arbitrary'));
});
