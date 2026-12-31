'use strict';
// Focused offline publication contract tests. All HTTP and filesystem writes mocked.
const {test}=require('node:test'),assert=require('node:assert/strict'),vm=require('node:vm'),fs=require('node:fs'),path=require('node:path'),crypto=require('node:crypto');
const script=path.resolve(__dirname,'../firebase/publish_vifarm_group_owner_rules.cjs');
const folder=path.resolve(__dirname,'../../.tooling/chrome-acceptance/group-ownership-review');
const base='projects/mytiktokclone-f9789/rulesets/17e6e843-2e85-4c42-8fa4-e562c3ea1597',candidate='projects/mytiktokclone-f9789/rulesets/approved-existing',rollback='projects/mytiktokclone-f9789/rulesets/rollback-existing';
const source=name=>fs.readFileSync(path.join(folder,name),'utf8');
async function harness({reuse=true,drift=false,rollbackMode=false,unknownCreate=false,compilerError=false,badHash=false,metadataChange=null}={}){
 const memory=new Map(),calls=[],logs=[],baselineRows=[{name:'projects/mytiktokclone-f9789/databases/(default)/documents/chats/fixture',updateTime:'before',fields:{createdBy:{stringValue:'seller'},memberIds:{arrayValue:{values:[{stringValue:'seller'},{stringValue:'buyer'}]}},closed:{booleanValue:false}}}],rows=structuredClone(baselineRows);
 if(metadataChange==='ownerId')rows[0].fields.ownerId={stringValue:'buyer'};
 if(metadataChange==='ownershipRevision')rows[0].fields.ownershipRevision={integerValue:'1'};
 if(metadataChange==='memberIds')rows[0].fields.memberIds.arrayValue.values.pop();
 if(metadataChange==='closed')rows[0].fields.closed.booleanValue=true;
 if(metadataChange==='added')rows.push({...structuredClone(rows[0]),name:rows[0].name+'2'});
 if(metadataChange==='removed')rows.pop();
 if(metadataChange==='createdBy')rows[0].fields.createdBy={stringValue:'buyer'};
 if(metadataChange==='timestamp')rows[0].updateTime='after';
 memory.set(path.join(folder,'host-preflight-reviewed.json'),JSON.stringify({groupMetadata:{count:0,fingerprint:crypto.createHash('sha256').update(JSON.stringify(rows)).digest('hex')}}));
 if(badHash)memory.set(path.join(folder,'firestore.group-owner.candidate.rules'),source('firestore.group-owner.candidate.rules')+'\n');
 let active={name:'projects/mytiktokclone-f9789/releases/cloud.firestore',rulesetName:rollbackMode?candidate:base,updateTime:'before'};
 const rs=(name,content)=>({name,source:{files:[{name:'firestore.rules',content}]}}),sets=new Map([[base,rs(base,source('active-base.backup.rules'))]]);
 if(reuse||rollbackMode)sets.set(candidate,rs(candidate,source('firestore.group-owner.candidate.rules')));
 if(rollbackMode)sets.set(rollback,rs(rollback,source('firestore.group-owner.rollback-compatible.rules')));
 const fakeFs={...fs,readFileSync:(p,e)=>memory.has(p)?memory.get(p):fs.readFileSync(p,e),writeFileSync:(p,v)=>memory.set(p,String(v)),existsSync:p=>memory.has(p)||fs.existsSync(p),openSync:()=>1,closeSync:()=>{},unlinkSync:p=>memory.delete(p)};
 const fetch=async(url,opts={})=>{const u=new URL(url),method=opts.method||'GET',body=opts.body?JSON.parse(opts.body):null;calls.push({url:u.pathname,method,body});let data;
 if(u.hostname==='firestore.googleapis.com')data={documents:rows};
 else if(method==='POST'&&u.pathname.endsWith(':test'))data=compilerError?{issues:[{severity:'ERROR'}]}:{issues:[]};
 else if(method==='GET'&&u.pathname.endsWith('/releases/cloud.firestore'))data={...active};
 else if(method==='GET'&&u.pathname.endsWith('/rulesets')){data={rulesets:[...sets.keys()].map(name=>({name}))};if(drift)active={...active,updateTime:'concurrent',...(drift==='ruleset'?{rulesetName:base+'-concurrent'}:{})};}
 else if(method==='GET')data=sets.get(u.pathname.replace('/v1/',''));
 else if(method==='POST'&&u.pathname.endsWith('/rulesets')){if(unknownCreate)throw Error('ACK missing');data=rs(candidate,body.source.files[0].content);sets.set(candidate,data);}
 else if(method==='PATCH'){assert.deepEqual(body,{release:{name:active.name,rulesetName:rollbackMode?rollback:candidate},updateMask:'rulesetName'});active={...active,rulesetName:body.release.rulesetName,updateTime:'after'};data={...active};}
 if(!data)throw Error('Unexpected mock request '+method+' '+url);return{ok:true,status:200,json:async()=>data};};
 const m={exports:{}},fakeRequire=name=>name==='node:fs'?fakeFs:name==='./group_owner_metadata.cjs'?{...require(name),verifiedBaseline:()=>({rows:baselineRows})}:name==='node:module'?{createRequire:()=>()=>({applicationDefault:()=>({getAccessToken:async()=>({access_token:'fixture-not-a-credential'})})})}:require(name);
 const code=fs.readFileSync(script,'utf8').replace('if(require.main===module)run().catch','globalThis.completion=run().catch');
 const context=vm.createContext({require:fakeRequire,module:m,__dirname:path.resolve(__dirname,'../firebase'),process:{argv:['node',script,'mytiktokclone-f9789',rollbackMode?'--rollback-approved':'--apply-approved'],exitCode:0},fetch,URL,URLSearchParams,AbortSignal,setTimeout,clearTimeout,console:{log:s=>logs.push(JSON.parse(s)),error:s=>logs.push(JSON.parse(s))}});
 vm.runInContext(code,context);await context.completion;return{calls,logs,memory,active};
}
test('reuse exact candidate and PATCH only supported release fields',async()=>{const r=await harness();assert.equal(r.logs.at(-1).status,'DEPLOYED_VERIFIED');assert.equal(r.calls.filter(c=>c.method==='POST'&&c.url.endsWith('/rulesets')).length,0);assert.equal(r.calls.filter(c=>c.method==='PATCH').length,1);});
test('new candidate is created once and verified before publication',async()=>{const r=await harness({reuse:false});assert.equal(r.logs.at(-1).status,'DEPLOYED_VERIFIED');assert.equal(r.calls.filter(c=>c.method==='POST'&&c.url.endsWith('/rulesets')).length,1);});
test('release timestamp drift stops before all policy writes',async()=>{const r=await harness({drift:true});assert.equal(r.logs.at(-1).code,'concurrent-policy-drift');assert.equal(r.logs.at(-1).policyWriteAttempts,0);});
test('compiler rejection stops before all policy writes',async()=>{const r=await harness({compilerError:true});assert.match(r.logs.at(-1).code,/compiler-error/);assert.equal(r.logs.at(-1).policyWriteAttempts,0);});
test('changed candidate stops before credentials or network',async()=>{const r=await harness({badHash:true});assert.equal(r.logs.at(-1).code,'local-hash-guard');assert.equal(r.calls.length,0);});
test('lost creation ACK does not retry or PATCH',async()=>{const r=await harness({reuse:false,unknownCreate:true});assert.equal(r.logs.at(-1).status,'STOPPED');assert.equal(r.calls.filter(c=>c.method==='POST'&&c.url.endsWith('/rulesets')).length,1);assert.equal(r.calls.filter(c=>c.method==='PATCH').length,0);assert.equal(JSON.parse(r.memory.get(path.join(folder,'publication-intent.json'))).status,'CREATION_ATTEMPTED');});
test('compatible rollback keeps owner-aware policy; never restores creator-only base',async()=>{const r=await harness({rollbackMode:true});assert.equal(r.logs.at(-1).status,'ROLLED_BACK_VERIFIED');assert.equal(r.active.rulesetName,rollback);assert.equal(r.calls.filter(c=>c.method==='PATCH').length,1);});
for(const metadataChange of['ownerId','ownershipRevision','createdBy','memberIds','closed','added','removed'])test(`publisher stops before policy writes on ${metadataChange} drift`,async()=>{const r=await harness({metadataChange});assert.equal(r.logs.at(-1).code,'ownership-metadata-drift');assert.equal(r.logs.at(-1).policyWriteAttempts,0);});
test('active Ruleset replacement stops before all policy writes',async()=>{const r=await harness({drift:'ruleset'});assert.equal(r.logs.at(-1).code,'concurrent-policy-drift');assert.equal(r.logs.at(-1).policyWriteAttempts,0);});
test('timestamp-only observation is classified without suppressing policy drift checks',async()=>{const r=await harness({metadataChange:'timestamp'});assert.equal(r.logs.at(-1).status,'DEPLOYED_VERIFIED');const preflight=JSON.parse(r.memory.get(path.join(folder,'publication-preflight.json')));assert.equal(preflight.groupMetadata.changes.classification,'DOCUMENT_METADATA_ONLY');});
