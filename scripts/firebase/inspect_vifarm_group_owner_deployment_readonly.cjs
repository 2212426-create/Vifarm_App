'use strict';
// Deployment reconciliation only. GETs, plus nonpersistent compiler tests. No publisher retry.
const fs=require('node:fs'),path=require('node:path'),crypto=require('node:crypto');
const {hashes,localGuard}=require('./publish_vifarm_group_owner_rules.cjs');
const project='mytiktokclone-f9789',release=`projects/${project}/releases/cloud.firestore`;
const folder=path.resolve(__dirname,'../../.tooling/chrome-acceptance/group-ownership-review');
const sha=v=>crypto.createHash('sha256').update(v).digest('hex');
const stable=v=>Array.isArray(v)?v.map(stable):v&&typeof v==='object'?Object.fromEntries(Object.keys(v).sort().map(k=>[k,stable(v[k])])):v;
const ownership=rows=>rows.map(row=>({name:row.name,fields:row.fields||{}})).sort((a,b)=>a.name.localeCompare(b.name));
const fingerprint=rows=>sha(JSON.stringify(stable(ownership(rows))));
let phase='local-guards',readOnlyTestRequests=0;
async function main(){
 if(process.argv.length!==3||process.argv[2]!==project)throw Error('Fixed-project read-only mode required');
 const source=localGuard();const load=require('node:module').createRequire(path.resolve(__dirname,'../../services/application-api/package.json'));
 phase='credentials';let timer,token;try{token=await Promise.race([load('firebase-admin/app').applicationDefault().getAccessToken(),new Promise((_,reject)=>{timer=setTimeout(()=>reject(Object.assign(Error('ADC timeout'),{code:'credential-timeout'})),45000);timer.unref();})]);}finally{clearTimeout(timer);}
 async function get(url,body){const u=new URL(url);if(!['firebaserules.googleapis.com','firestore.googleapis.com'].includes(u.hostname)||(!u.pathname.includes(`/projects/${project}/`)&&!u.pathname.endsWith(`/projects/${project}:test`)))throw Error('Read endpoint guard');if(body)readOnlyTestRequests++;const r=await fetch(u,{method:body?'POST':'GET',headers:{Authorization:`Bearer ${token.access_token}`,'Content-Type':'application/json'},...(body?{body:JSON.stringify(body)}:{}),redirect:'error',signal:AbortSignal.timeout(20000)});const d=await r.json();if(!r.ok)throw Object.assign(Error(String(d.error?.message||'Read failed').slice(0,600)),{code:`http-${r.status}`});return d;}
 const rules=r=>`https://firebaserules.googleapis.com/v1/${r}`;
 phase='active-release';const before=await get(rules(release)),active=await get(rules(before.rulesetName));if(active.source?.files?.length!==1)throw Error('Active file count mismatch');const activeSha256=sha(active.source.files[0].content);if(!Object.values(hashes).includes(activeSha256))throw Object.assign(Error('Unreviewed active policy; stop'),{code:'policy-drift'});
 phase='ownership-double-read';async function metadata(){const rows=[];let next;do{const u=new URL(`https://firestore.googleapis.com/v1/projects/${project}/databases/(default)/documents/chats`);u.searchParams.set('pageSize','100');if(next)u.searchParams.set('pageToken',next);for(const f of['createdBy','ownerId','ownershipRevision','memberIds','closed'])u.searchParams.append('mask.fieldPaths',f);const page=await get(u);rows.push(...(page.documents||[]));next=page.nextPageToken;if(rows.length>=2000&&next)throw Error('Incomplete metadata coverage');}while(next);return rows;}
 const first=await metadata(),second=await metadata();
 const inspect=rows=>({count:rows.length,existingOwnerFields:rows.filter(r=>r.fields?.ownerId!==undefined||r.fields?.ownershipRevision!==undefined).length,rawFingerprint:sha(JSON.stringify(rows)),canonicalOwnershipFingerprint:fingerprint(rows)});
 const review=JSON.parse(fs.readFileSync(path.join(folder,'host-preflight-reviewed.json'),'utf8'));
 const a=inspect(first),b=inspect(second);const issues=[];
 for(const r of second){const f=r.fields||{},creator=f.createdBy?.stringValue,members=f.memberIds?.arrayValue?.values?.map(x=>x.stringValue);if(!creator||!members||members.some(x=>!x)||new Set(members).size!==members.length||!members.includes(creator))issues.push({id:r.name.split('/').at(-1),code:'legacy-creator-membership-needs-review'});}
 fs.writeFileSync(path.join(folder,'ownership-diagnostic-masked-rows.json'),JSON.stringify({first,second},null,2));
 phase='nonpersistent-compiler';const compile={};for(const[key,content]of Object.entries({candidate:source.source,rollback:source.rollback})){compile[key]=await get(rules(`projects/${project}:test`),{source:{files:[{name:active.source.files[0].name,content}]},testSuite:{testCases:[]}});}
 const errors=Object.values(compile).flatMap(c=>(c.issues||[]).filter(x=>x.severity==='ERROR'));const warningKeys=c=>(c.issues||[]).filter(x=>x.severity==='WARNING').map(x=>JSON.stringify([x.description,x.sourcePosition?.line,x.sourcePosition?.column])).sort();
 const previous=JSON.parse(fs.readFileSync(path.join(folder,'api-preflight.json'),'utf8'));const inherited=warningKeys(previous.compile||{});const newWarnings=Object.values(compile).flatMap(c=>warningKeys(c).filter(x=>!inherited.includes(x)));
 phase='verify-release-unchanged';const after=await get(rules(release));if(after.rulesetName!==before.rulesetName||after.updateTime!==before.updateTime)throw Object.assign(Error('Release changed during observation'),{code:'policy-drift'});
 const result={status:'READ_ONLY_DEPLOYMENT_OBSERVED',projectId:project,activeRelease:after,activeSha256,candidateActive:activeSha256===hashes.candidate,shippingBaseActive:activeSha256===hashes.base,candidateSha256:hashes.candidate,rollbackCompatibleSha256:hashes.rollback,releaseUnchanged:true,compilerPassed:errors.length===0,newWarnings,compile,ownership:{previousCount:review.groupMetadata.count,previousRawFingerprint:review.groupMetadata.fingerprint,first:a,second:b,sameOwnershipAcrossReads:a.canonicalOwnershipFingerprint===b.canonicalOwnershipFingerprint,rawOrderOrDocumentMetadataVaries:a.rawFingerprint!==b.rawFingerprint,issues,historicalSemanticComparison:'Prior artifact contains only a raw hash; historical semantic equality cannot be inferred from it.'},policyWriteAttempts:0,databaseWrites:0,readOnlyTestRequests,checkedAt:new Date().toISOString()};
 fs.writeFileSync(path.join(folder,'deployment-observation.json'),JSON.stringify(result,null,2));console.log(JSON.stringify(result));
}
if(require.main===module)main().catch(e=>{const r={status:'STOPPED',phase,code:e.code||e.cause?.code||e.name,message:String(e.message).replace(/Bearer\s+\S+|eyJ[A-Za-z0-9_.-]{30,}/g,'[redacted]').slice(0,900),policyWriteAttempts:0,databaseWrites:0,readOnlyTestRequests};fs.writeFileSync(path.join(folder,'deployment-observation-error.json'),JSON.stringify(r,null,2));console.error(JSON.stringify(r));process.exitCode=1;});
module.exports={fingerprint};
