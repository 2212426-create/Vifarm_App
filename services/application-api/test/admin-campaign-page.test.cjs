const {test}=require('node:test');
const assert=require('node:assert/strict');
const {createOutlineService}=require('../src/outline.cjs');
function fixture(){
  const records=Array.from({length:103},(_,i)=>({id:`c${String(i).padStart(3,'0')}`,name:'Test',updatedAt:Math.floor(i/3)}));
  const db={doc:()=>({get:async()=>({data:()=>({role:'viewer',status:'active'})})}),collection:()=>{
    let after=null,size=0;
    const q={orderBy:()=>q,startAfter:(at,id)=>{after={at,id};return q;},limit:n=>{size=n;return q;},get:async()=>({docs:records.filter(r=>!after||r.updatedAt<after.at||r.updatedAt===after.at&&r.id<after.id).sort((a,b)=>b.updatedAt-a.updatedAt||b.id.localeCompare(a.id)).slice(0,size).map(r=>({id:r.id,data:()=>r}))})};return q;
  }};
  return {records,service:createOutlineService({db,FieldValue:{},analyze:async()=>({})})};
}
test('admin campaign cursor covers more than50 including tied timestamps and deleted boundary',async()=>{
  const h=fixture(),first=await h.service.adminCampaigns('viewer');
  assert.equal(first.campaigns.length,50);assert.ok(first.nextCursor);
  const boundary=first.campaigns.at(-1).id;h.records.splice(h.records.findIndex(r=>r.id===boundary),1);
  const second=await h.service.adminCampaigns('viewer',{cursor:first.nextCursor});
  const third=await h.service.adminCampaigns('viewer',{cursor:second.nextCursor});
  const ids=[...first.campaigns,...second.campaigns,...third.campaigns].map(r=>r.id);
  assert.equal(ids.length,103);assert.equal(new Set(ids).size,103);assert.equal(third.nextCursor,null);
});
test('admin campaign cursor rejects malformed or oversized values',async()=>{
  const h=fixture();for(const cursor of ['not-json','x'.repeat(513),Buffer.from(JSON.stringify({at:1,id:'../bad'})).toString('base64url')])await assert.rejects(h.service.adminCampaigns('viewer',{cursor}));
});
