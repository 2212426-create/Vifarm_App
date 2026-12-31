'use strict';
const fs=require('node:fs'),path=require('node:path'),crypto=require('node:crypto');
const hash=text=>crypto.createHash('sha256').update(text).digest('hex');
// Exact semantic state derived from the supplied 2026-12-25T10:33:36Z two-read
// host observation. A later diagnostic cannot silently rebase permissions.
const approvedOwnershipFingerprint='b1a448a0e00bc24814f80c57b4745dd4b7c41a0cc7f17b8ed3fb0c4117c332b9';
const own=(v,k)=>Object.prototype.hasOwnProperty.call(v,k);
const stable=v=>Array.isArray(v)?v.map(stable):v&&typeof v==='object'?Object.fromEntries(Object.keys(v).sort().map(k=>[k,stable(v[k])])):v;
const json=v=>JSON.stringify(stable(v));
function integer(v){if(typeof v==='number'&&!Number.isSafeInteger(v))throw Error('Unsafe integer metadata');if(!/^-?\d+$/.test(String(v)))throw Error('Invalid integer metadata');const n=BigInt(v);if(n<-(1n<<63n)||n>=(1n<<63n))throw Error('Int64 out of range');return n.toString();}
function double(v){if(typeof v==='number')return Object.is(v,-0)?'-0':String(v);if(['NaN','Infinity','-Infinity'].includes(v))return v;throw Error('Invalid double metadata');}
function value(v){
 if(!v||typeof v!=='object'||Array.isArray(v)||Object.keys(v).length!==1)throw Error('Malformed Firestore Value');
 const k=Object.keys(v)[0],x=v[k];
 switch(k){
 case 'nullValue':if(![null,'NULL_VALUE',0].includes(x))throw Error('Invalid null');return['null'];
 case 'stringValue':case 'referenceValue':case 'bytesValue':case 'timestampValue':if(typeof x!=='string')throw Error('Invalid '+k);return[k,x];
 case 'integerValue':return[k,integer(x)];
 case 'doubleValue':return[k,double(x)];
 case 'booleanValue':if(typeof x!=='boolean')throw Error('Invalid boolean');return[k,x];
 case 'arrayValue':if(!x||Object.keys(x).some(k=>k!=='values')||(x.values!==undefined&&!Array.isArray(x.values)))throw Error('Invalid array');return[k,(x.values||[]).map(value)];
 case 'mapValue':if(!x||Object.keys(x).some(k=>k!=='fields'))throw Error('Invalid map');return[k,fields(x.fields||{})];
 case 'geoPointValue':return[k,{latitude:double(x.latitude??0),longitude:double(x.longitude??0)}];
 default:throw Error('Unsupported Firestore Value '+k);
 }
}
function fields(f){return Object.fromEntries(Object.keys(f).sort().map(k=>[k,value(f[k])]));}
function sorted(rows){const names=new Set();for(const row of rows){if(typeof row.name!=='string'||names.has(row.name))throw Error('Missing or duplicate document name');names.add(row.name);}return [...rows].sort((a,b)=>a.name<b.name?-1:a.name>b.name?1:0);}
function snapshots(rows){const docs=sorted(rows);return{rawFingerprint:hash(JSON.stringify(rows)),fullFingerprint:hash(json(docs.map(r=>({...r,fields:fields(r.fields||{})})))),ownershipFingerprint:hash(json(docs.map(r=>({name:r.name,fields:fields(r.fields||{})}))))};}
function diff(before,after){
 const a=new Map(sorted(before).map(r=>[r.name,r])),b=new Map(sorted(after).map(r=>[r.name,r]));
 const added=[...b.keys()].filter(k=>!a.has(k)),removed=[...a.keys()].filter(k=>!b.has(k)),ownershipChanges=[],metadataChanges=[],representationChanges=[];
 for(const[name,x]of a){const y=b.get(name);if(!y)continue;const xf=x.fields||{},yf=y.fields||{};
  const changed=[...new Set([...Object.keys(xf),...Object.keys(yf)])].sort().filter(k=>own(xf,k)!==own(yf,k)||(own(xf,k)&&json(value(xf[k]))!==json(value(yf[k]))));
  if(changed.length)ownershipChanges.push({id:name.split('/').at(-1),fields:changed});
  const meta=[...new Set([...Object.keys(x),...Object.keys(y)])].filter(k=>k!=='fields'&&k!=='name').sort().filter(k=>own(x,k)!==own(y,k)||json(x[k])!==json(y[k]));
  if(meta.length)metadataChanges.push({id:name.split('/').at(-1),fields:meta});
  if(!changed.length&&!meta.length&&JSON.stringify(x)!==JSON.stringify(y))representationChanges.push(name.split('/').at(-1));
 }
 const ownershipDrift=!!(added.length||removed.length||ownershipChanges.length);
 return{classification:ownershipDrift?'OWNERSHIP_DRIFT':metadataChanges.length?'DOCUMENT_METADATA_ONLY':representationChanges.length||before.map(x=>x.name).join('|')!==after.map(x=>x.name).join('|')?'REPRESENTATION_ONLY':'UNCHANGED',ownershipDrift,added:added.map(x=>x.split('/').at(-1)),removed:removed.map(x=>x.split('/').at(-1)),ownershipChanges,metadataChanges,representationChanges};
}
function verifiedBaseline(folder,hashes){
 const read=n=>JSON.parse(fs.readFileSync(path.join(folder,n),'utf8'));
 const observation=read('deployment-observation.json'),rows=read('ownership-diagnostic-masked-rows.json'),review=read('host-preflight-reviewed.json');
 const expected='projects/mytiktokclone-f9789/rulesets/17e6e843-2e85-4c42-8fa4-e562c3ea1597';
 if(observation.projectId!=='mytiktokclone-f9789'||observation.activeRelease?.rulesetName!==expected||observation.activeSha256!==hashes.base||observation.candidateSha256!==hashes.candidate||observation.rollbackCompatibleSha256!==hashes.rollback||!observation.releaseUnchanged||!observation.compilerPassed||observation.newWarnings?.length!==0||observation.policyWriteAttempts!==0||observation.databaseWrites!==0||observation.readOnlyTestRequests!==2)throw Error('Host baseline evidence guard');
 for(const c of Object.values(observation.compile||{}))if((c.issues||[]).some(x=>x.severity==='ERROR')||(c.testResults||[]).some(x=>x.state==='FAILURE'))throw Error('Host compiler evidence guard');
 if(Object.keys(observation.compile||{}).length!==2)throw Error('Incomplete compiler evidence');
 for(const key of['first','second'])if(hash(JSON.stringify(rows[key]))!==observation.ownership[key].rawFingerprint||rows[key].length!==review.groupMetadata.count)throw Error('Masked snapshot/evidence mismatch');
 if(observation.ownership.previousRawFingerprint!==review.groupMetadata.fingerprint||diff(rows.first,rows.second).ownershipDrift)throw Error('Unreviewed ownership drift');
 for(const r of rows.second){const f=r.fields||{},creator=f.createdBy?.stringValue,members=f.memberIds?.arrayValue?.values?.map(x=>x.stringValue);if(!r.name.startsWith('projects/mytiktokclone-f9789/databases/(default)/documents/chats/')||own(f,'ownerId')||own(f,'ownershipRevision')||!creator||!members||!members.length||members.length>50||members.some(x=>!x)||new Set(members).size!==members.length||!members.includes(creator)||(own(f,'closed')&&typeof f.closed.booleanValue!=='boolean'))throw Error('Legacy ownership compatibility guard');}
 if(snapshots(rows.second).ownershipFingerprint!==approvedOwnershipFingerprint)throw Error('Ownership baseline changed; explicit review required');
 return{projectId:observation.projectId,activeRelease:observation.activeRelease,hashes,sourceObservedAt:observation.checkedAt,scope:'Complete masked ownership snapshot, not message content',historicalLimit:'Old raw hash alone cannot establish historical semantic equality; this baseline is the verified current two-read state.',fingerprints:snapshots(rows.second),twoReadDiff:diff(rows.first,rows.second),rows:rows.second};
}
module.exports={stable,value,snapshots,diff,verifiedBaseline};
