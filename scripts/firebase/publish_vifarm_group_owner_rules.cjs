'use strict';
// Fixed approved Firestore policy only; no Firestore/RTDB/Storage data writes.
// No automatic retries, automatic rollback, feature enablement or live transfer.
const fs = require('node:fs');
const path = require('node:path');
const crypto = require('node:crypto');
const metadata = require('./group_owner_metadata.cjs');
const load = require('node:module').createRequire(path.resolve(__dirname, '../../services/application-api/package.json'));
const project = 'mytiktokclone-f9789';
const base = `projects/${project}/rulesets/17e6e843-2e85-4c42-8fa4-e562c3ea1597`;
const release = `projects/${project}/releases/cloud.firestore`;
const hashes = Object.freeze({base:'69199addccffcbc2d4bf0d609bd6713f1330efb79004567ed6591857712538c1', candidate:'6c9fe948f82b8b44c5d50f1a4218593e817ce027f6d532242dcfc86d8c1af042', rollback:'173637db923379ba429504aee4a5dbe2b372b6c655aa3a34dbbbf8980234d2e8'});
const folder = path.resolve(__dirname, '../../.tooling/chrome-acceptance/group-ownership-review');
const sha = value => crypto.createHash('sha256').update(value).digest('hex');
const json = name => JSON.parse(fs.readFileSync(path.join(folder, name), 'utf8'));
const save = (name, value) => fs.writeFileSync(path.join(folder, name), JSON.stringify(value, null, 2));
const fail = (code, message = code) => { throw Object.assign(Error(message), {code}); };
const clean = value => String(value ?? '').replace(/Bearer\s+\S+|eyJ[A-Za-z0-9_.-]{30,}/g,'[redacted]').slice(0, 1800);
const releaseUpdate = rulesetName => ({release:{name:release,rulesetName},updateMask:'rulesetName'});
function groupOnly(original, source) {
  const marker='    match /chats/{chatId} {', tail='    // Account lifecycle:';
  const a=original.indexOf(marker), b=original.indexOf(tail,a), c=source.indexOf(marker), d=source.indexOf(tail,c);
  return a>=0&&b>a&&c>=0&&d>c&&original.slice(0,a)===source.slice(0,c)&&original.slice(b)===source.slice(d);
}
function localGuard() {
  const source=fs.readFileSync(path.join(folder,'firestore.group-owner.candidate.rules'),'utf8');
  const rollback=fs.readFileSync(path.join(folder,'firestore.group-owner.rollback-compatible.rules'),'utf8');
  const original=fs.readFileSync(path.join(folder,'active-base.backup.rules'),'utf8');
  const meta=json('review-metadata.json'), security=json('security-results.json'), rollbackSecurity=json('rollback-security-results.json');
  if(sha(source)!==hashes.candidate||sha(rollback)!==hashes.rollback||sha(original)!==hashes.base)fail('local-hash-guard');
  if(meta.baseRuleset!==base||meta.baseSha256!==hashes.base||meta.candidateSha256!==hashes.candidate||meta.rollbackCompatibleSha256!==hashes.rollback)fail('metadata-guard');
  if(security.candidateSha256!==hashes.candidate||security.results?.length!==14||!security.results.every(x=>x.status==='PASS')||rollbackSecurity.rollbackCompatibleSha256!==hashes.rollback||rollbackSecurity.results?.length!==3||!rollbackSecurity.results.every(x=>x.status==='PASS'))fail('security-evidence-guard');
  if(!groupOnly(original,source)||!groupOnly(original,rollback))fail('group-only-diff-guard');
  return {source,rollback,original};
}
let phase='local-guards', policyWriteAttempts=0, readOnlyTestRequests=0,credentialElapsedMs;
async function run() {
  const args=process.argv.slice(2), mode=args[1];
  if(args[0]!==project||args.length!==2||!['--check-only','--local-check','--apply-approved','--rollback-approved'].includes(mode))fail('arguments-guard');
  const sources=localGuard();
  if(mode==='--local-check'){console.log(JSON.stringify({status:'LOCAL_GUARDS_PASS',projectId:project,hashes,groupOnly:true,policyWriteAttempts:0,databaseWrites:0}));return;}
  phase='canonical-ownership-baseline';
  const ownershipBaseline=metadata.verifiedBaseline(folder,hashes);
  const lock=path.join(folder,'publication.lock');let fd;
  try { fd=fs.openSync(lock,'wx'); } catch {fail('publication-lock-exists','Another publication may be running; inspect before retry');}
  try {
    phase='credentials';const started=Date.now();let timer,credential;
    try{credential=await Promise.race([load('firebase-admin/app').applicationDefault().getAccessToken(),new Promise((_,reject)=>{timer=setTimeout(()=>reject(Object.assign(Error('ADC exceeded45 seconds'),{code:'credential-timeout'})),45000);timer.unref();})]);}finally{clearTimeout(timer);credentialElapsedMs=Date.now()-started;}
    async function request(method,resource,body){
      const list=resource.startsWith(`projects/${project}/rulesets?`), ruleset=new RegExp(`^projects/${project}/rulesets/[A-Za-z0-9-]+$`).test(resource);
      const test=method==='POST'&&resource===`projects/${project}:test`;
      if(!((method==='GET'&&(resource===release||ruleset||list))||test||(method==='POST'&&resource===`projects/${project}/rulesets`)||(method==='PATCH'&&resource===release)))fail('endpoint-guard');
      if(test)readOnlyTestRequests++;else if(method!=='GET')policyWriteAttempts++;
      const r=await fetch(`https://firebaserules.googleapis.com/v1/${resource}`,{method,headers:{Authorization:`Bearer ${credential.access_token}`,'Content-Type':'application/json'},...(body?{body:JSON.stringify(body)}:{}),redirect:'error',signal:AbortSignal.timeout(20000)});
      const data=await r.json();if(!r.ok)throw Object.assign(Error(clean(data.error?.message||'Rules API failed')),{code:`rules-http-${r.status}`,apiStatus:data.error?.status,details:data.error?.details?.map(x=>({type:clean(x['@type']),reason:clean(x.reason),fieldViolations:x.fieldViolations?.map(v=>({field:clean(v.field),description:clean(v.description)}))}))});return data;
    }
    const verifySource=async(name,hash,fileName)=>{const data=await request('GET',name);if(data.name!==name||data.source?.files?.length!==1||sha(data.source.files[0].content)!==hash||(fileName&&data.source.files[0].name!==fileName))fail('remote-source-guard');return data;};
    phase='active-release';const before=await request('GET',release),active=await request('GET',before.rulesetName);
    if(active.source?.files?.length!==1)fail('active-file-count');const activeHash=sha(active.source.files[0].content);
    const rolling=mode==='--rollback-approved', targetHash=rolling?hashes.rollback:hashes.candidate;
    if(activeHash===targetHash){console.log(JSON.stringify({status:rolling?'ROLLBACK_ALREADY_ACTIVE_VERIFIED':'ALREADY_DEPLOYED_VERIFIED',activeRuleset:before.rulesetName,candidateSha256:targetHash,policyWriteAttempts:0,databaseWrites:0}));return;}
    if(rolling?activeHash!==hashes.candidate:(before.rulesetName!==base||activeHash!==hashes.base))fail('active-release-drift');
    const name=active.source.files[0].name;
    phase='save-baseline';const stamp=new Date().toISOString().replace(/[:.]/g,'-');
    save(`publication-before-${stamp}.json`,{projectId:project,release:before,ruleset:active,activeHash,hashes,rollbackPlan:'Only while exact approved candidate release/updateTime is unchanged; publish compatible rollback preserving ownerId; no data mutation.'});
    let ownershipReadNumber=0;
    async function ownership(){
      let pageToken;const rows=[];do{const u=new URL(`https://firestore.googleapis.com/v1/projects/${project}/databases/(default)/documents/chats`);u.searchParams.set('pageSize','100');if(pageToken)u.searchParams.set('pageToken',pageToken);for(const field of['createdBy','ownerId','ownershipRevision','memberIds','closed'])u.searchParams.append('mask.fieldPaths',field);
        const r=await fetch(u,{headers:{Authorization:`Bearer ${credential.access_token}`},redirect:'error',signal:AbortSignal.timeout(20000)});if(!r.ok)fail(`metadata-http-${r.status}`);const p=await r.json();rows.push(...(p.documents||[]));pageToken=p.nextPageToken;if(rows.length>=2000&&pageToken)fail('metadata-coverage-incomplete');}while(pageToken);
      // A rollback keeps current owner data; apply requires reviewed legacy metadata.
      const fingerprints=metadata.snapshots(rows),changes=metadata.diff(ownershipBaseline.rows,rows);
      const current={count:rows.length,existingOwnerFields:rows.filter(r=>r.fields?.ownerId!==undefined||r.fields?.ownershipRevision!==undefined).length,...fingerprints,complete:true,changes};
      const checkedAt=new Date().toISOString(),observation={checkedAt,rows,...current};
      save(`publication-ownership-${checkedAt.replace(/[:.]/g,'-')}-${++ownershipReadNumber}.json`,observation);
      save('publication-ownership-current.json',observation);
      // Key/document order and transport timestamps are retained for audit, not
      // mistaken for a permission change. Every masked ownership field and
      // document addition/removal remains part of the semantic stop condition.
      if(!rolling&&(current.existingOwnerFields!==0||changes.ownershipDrift))fail('ownership-metadata-drift',JSON.stringify(changes));return current;
    }
    phase='ownership-preflight';const groupMetadata=await ownership();
    phase='api-compile';const compiles={};for(const [key,content]of Object.entries({base:sources.original,candidate:sources.source,rollback:sources.rollback})){
      const c=await request('POST',`projects/${project}:test`,{source:{files:[{name,content}]},testSuite:{testCases:[]}});compiles[key]=c;
      if((c.issues||[]).some(x=>x.severity==='ERROR')||(c.testResults||[]).some(x=>x.state==='FAILURE'))fail(`${key}-compiler-error`);
    }
    const warnings=c=>(c.issues||[]).filter(x=>x.severity==='WARNING').map(x=>JSON.stringify([x.description,x.sourcePosition?.fileName,x.sourcePosition?.line,x.sourcePosition?.column])).sort();
    for(const key of['candidate','rollback'])if(JSON.stringify(warnings(compiles[key]))!==JSON.stringify(warnings(compiles.base)))fail('new-compiler-warning');
    save('publication-api-compile.json',{hashes,compiles,groupMetadata,checkedAt:new Date().toISOString()});
    phase='find-existing-approved-ruleset';let found,pageToken,count=0;
    do{const query=new URLSearchParams({pageSize:'100'});if(pageToken)query.set('pageToken',pageToken);const page=await request('GET',`projects/${project}/rulesets?${query}`);for(const rs of page.rulesets||[]){if(++count>1000)fail('ruleset-list-coverage-incomplete');const r=rs.source?.files?rs:await request('GET',rs.name);if(r.source?.files?.length===1&&r.source.files[0].name===name&&sha(r.source.files[0].content)===targetHash)found??=r;}pageToken=page.nextPageToken;}while(pageToken);
    const ensureUnchanged=async()=>{const now=await request('GET',release);if(now.rulesetName!==before.rulesetName||now.updateTime!==before.updateTime)fail('concurrent-policy-drift');};
    await ensureUnchanged();
    const report={projectId:project,mode,before,hashes,groupMetadata,existingRuleset:found?.name??null,compilePassed:true,newWarnings:0,readOnlyTestRequests,policyWriteAttempts,databaseWrites:0};save('publication-preflight.json',report);
    if(mode==='--check-only'){console.log(JSON.stringify({status:'PREFLIGHT_PASS',...report}));return;}
    const intentPath=path.join(folder,rolling?'rollback-intent.json':'publication-intent.json');
    if(!found){
      if(fs.existsSync(intentPath)&&JSON.parse(fs.readFileSync(intentPath,'utf8')).status==='CREATION_ATTEMPTED')fail('prior-create-ack-unknown','Inspect prior request before another create');
      phase='create-approved-immutable-ruleset';await ensureUnchanged();fs.writeFileSync(intentPath,JSON.stringify({status:'CREATION_ATTEMPTED',targetHash,at:new Date().toISOString()}));
      found=await request('POST',`projects/${project}/rulesets`,{source:{files:[{name,content:rolling?sources.rollback:sources.source}]}});
      if(!new RegExp(`^projects/${project}/rulesets/[A-Za-z0-9-]+$`).test(found.name))fail('created-name-guard');
      fs.writeFileSync(intentPath,JSON.stringify({status:'CREATED_NOT_RELEASED',targetHash,rulesetName:found.name}));
    }
    await verifySource(found.name,targetHash,name);
    phase='prepublish-final-check';await ownership();await ensureUnchanged();
    fs.writeFileSync(intentPath,JSON.stringify({status:'PATCH_ATTEMPTED',targetHash,rulesetName:found.name,before}));
    phase='publish-approved-release';await request('PATCH',release,releaseUpdate(found.name));
    phase='verify-active-policy';const after=await request('GET',release);if(after.rulesetName!==found.name)fail('postpublish-release-conflict');await verifySource(found.name,targetHash,name);
    const checked=await request('GET',release);if(checked.rulesetName!==after.rulesetName||checked.updateTime!==after.updateTime)fail('postverify-policy-drift');
    const result={status:rolling?'ROLLED_BACK_VERIFIED':'DEPLOYED_VERIFIED',projectId:project,beforeRuleset:before.rulesetName,activeRuleset:after.rulesetName,activeSha256:targetHash,rollbackCompatibleSha256:hashes.rollback,reusedExistingRuleset:report.existingRuleset!==null,policyWriteAttempts,readOnlyTestRequests,databaseWrites:0,after,verifiedAt:new Date().toISOString()};save(rolling?'rollback-receipt.json':'deployment-receipt.json',result);console.log(JSON.stringify(result));
  }finally{if(fd!==undefined){fs.closeSync(fd);fs.unlinkSync(lock);}}
}
if(require.main===module)run().catch(e=>{const r={status:'STOPPED',phase,code:e.code||e.cause?.code||e.name,message:clean(e.message),apiStatus:e.apiStatus,details:e.details,credentialElapsedMs,policyWriteAttempts,readOnlyTestRequests,databaseWrites:0};save('publication-last-error.json',r);console.error(JSON.stringify(r));process.exitCode=1;});
module.exports={hashes,groupOnly,localGuard,releaseUpdate};
