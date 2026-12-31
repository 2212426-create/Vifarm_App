const {test}=require('node:test');const assert=require('node:assert/strict');
const {createOutlineService}=require('../src/outline.cjs');
const valid={name:'Fixture campaign',status:'paused',startsAt:1000,endsAt:2000,weight:1,regions:['Test'],hashtags:[]};
function fixture(){
 const rows=new Map([['users/admin',{role:'admin',status:'active'}],['users/mod',{role:'moderator',status:'active'}],['campaigns/c',{...valid,revision:1}]]);
 let queue=Promise.resolve(),failAudit=false;
 const db={doc(path){return {path,id:path.split('/').at(-1),get:async()=>({exists:rows.has(path),data:()=>structuredClone(rows.get(path))}),set:async data=>rows.set(path,structuredClone(data))};},collection:name=>({doc:()=>db.doc(name+'/fixture')}),runTransaction(fn){const result=queue.then(async()=>{const pending=[];const value=await fn({get:async ref=>{assert.equal(pending.length,0);return ref.get();},set:(ref,data,options)=>{if(failAudit&&ref.path.startsWith('audit_logs/'))throw Error('audit denied');pending.push([ref.path,{...(options?.merge?rows.get(ref.path):{}),...structuredClone(data)}]);}});pending.forEach(([path,data])=>rows.set(path,data));return value;});queue=result.catch(()=>{});return result;}};
 const service=createOutlineService({db,now:()=>1500,analyze:()=>{}});
 return {rows,service,failAudit(){failAudit=true;}};
}
test('stale campaign edits cannot overwrite newer configuration',async()=>{
 const f=fixture();await assert.rejects(()=>f.service.saveCampaign('admin','c',{...valid,name:'Stale',expectedRevision:0}),e=>e.code==='campaign-changed');assert.equal(f.rows.get('campaigns/c').name,valid.name);
});
test('campaign and audit roll back together',async()=>{
 const f=fixture();f.failAudit();await assert.rejects(()=>f.service.saveCampaign('admin','c',{...valid,name:'Changed',expectedRevision:1}));assert.equal(f.rows.get('campaigns/c').revision,1);
});
test('only one concurrent update wins for a reviewed campaign revision',async()=>{
 const f=fixture();const outcomes=await Promise.allSettled(['First','Second'].map(name=>f.service.saveCampaign('admin','c',{...valid,name,expectedRevision:1})));
 assert.equal(outcomes.filter(x=>x.status==='fulfilled').length,1);assert.equal(f.rows.get('campaigns/c').revision,2);assert.equal(f.rows.get('audit_logs/fixture').adminUid,'admin');
});
test('campaign rejects whitespace names, invalid date range and non-admin',async()=>{
 const f=fixture();for(const patch of [{name:'   '},{startsAt:1e20,endsAt:2e20},{regions:['']}])await assert.rejects(()=>f.service.saveCampaign('admin','new',{...valid,...patch}),e=>e.code==='validation');
 await assert.rejects(()=>f.service.saveCampaign('mod','new',valid),e=>e.code==='forbidden');
});
