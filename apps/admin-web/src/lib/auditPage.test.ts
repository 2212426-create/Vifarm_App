import { test } from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import vm from 'node:vm';
import { transformSync } from 'esbuild';

function fixture(records: Array<{id:string; [key:string]:any}>, failLegacy=false) {
  const docs = records.map(({id,...data}) => ({id,data:()=>data}));
  const firestore = {
    collection:()=>null, documentId:()=> '__name__', orderBy:(field:string)=>({field}), startAfter:(doc:any)=>({after:doc.id}), limit:(n:number)=>({limit:n}), query:(_:any,...parts:any[])=>parts,
    async getDocs(parts:any[]) {
      const field=parts[0].field;
      if(failLegacy && field==='timestamp') throw Error('permission denied');
      const sorted=docs.filter(d=>Object.hasOwn(d.data(),field)).sort((a,b)=>b.data()[field]-a.data()[field] || b.id.localeCompare(a.id));
      const after=parts.find(p=>p.after)?.after;
      return {docs:sorted.slice(after ? sorted.findIndex(d=>d.id===after)+1 : 0).slice(0,parts.find(p=>p.limit).limit)};
    },
  };
  const m={exports:{} as any};
  vm.runInNewContext(transformSync(fs.readFileSync(new URL('./auditPage.ts',import.meta.url),'utf8'),{loader:'ts',format:'cjs'}).code,{module:m,exports:m.exports,require:(n:string)=> n==='./firebase'?{db:{}}:firestore,Error,console});
  return m.exports;
}
test('audit merges current and legacy actor/time without duplicate documents across pages',async()=>{
  const records=Array.from({length:66},(_,i)=>({id:`r${String(i).padStart(3,'0')}`, ...(i%2?{timestamp:i,adminUid:'legacy'}:{createdAt:i,adminId:'current'})}));
  records.push({id:'both',createdAt:100,timestamp:100,adminUid:'both'} as any);
  const api=fixture(records);let cursor=api.firstAuditCursors(), ids:string[]=[];
  for(let i=0;i<5;i++){const p=await api.loadAuditPage(cursor,()=>true);ids.push(...p.rows.map((r:any)=>r.id));assert.ok(p.rows.every((r:any)=>!!r.adminId));cursor=p.next;if(!p.hasMore)break;}
  assert.equal(ids.length,67);assert.equal(new Set(ids).size,67);assert.equal(ids[0],'both');assert.equal(ids.at(-1),'r000');
});
test('legacy stream skips full modern-only pages before deciding it is empty',async()=>{
  const records=Array.from({length:70},(_,i)=>({id:`new${i}`,createdAt:1000+i,timestamp:1000+i}));
  records.push({id:'old',timestamp:1} as any);
  const api=fixture(records);let cursor=api.firstAuditCursors(), seen=false;
  for(let i=0;i<4;i++){const p=await api.loadAuditPage(cursor,()=>true);seen ||= p.rows.some((r:any)=>r.id==='old');cursor=p.next;if(!p.hasMore)break;}
  assert.ok(seen);
});
test('audit does not report an empty success when one source fails or session changes',async()=>{
  const api=fixture([],true);await assert.rejects(api.loadAuditPage(api.firstAuditCursors(),()=>true));
  const safe=fixture([]);await assert.rejects(safe.loadAuditPage(safe.firstAuditCursors(),()=>false));
});
