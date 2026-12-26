import {test} from 'node:test';
import assert from 'node:assert/strict';
import {applyReportAction} from './reportActions.ts';

function fixture(video: Record<string, unknown> | null) {
  const report={status:'pending',targetType:'video',targetId:'clip',reason:'Reason'};
  const writes: unknown[]=[];
  const tx:any={get:async(ref:any)=>({exists:()=>ref.id==='report'||video!==null,data:()=>ref.id==='report'?report:video}),
    update:(...args:any[])=>writes.push(args),set:(...args:any[])=>writes.push(args)};
  const run=(expected?:Record<string,unknown>|null)=>applyReportAction(tx,{id:'report'} as any,'resolved','staff',id=>({id}) as any,{ref:{id:'audit'} as any,uid:'admin',at:1},expected);
  return {writes,run};
}
test('a report cannot reject a replaced or unconfirmed video',async()=>{
  const f=fixture({authorId:'seller',assetVersion:2});
  await assert.rejects(f.run(),/Confirm/);
  await assert.rejects(f.run({authorId:'seller',assetVersion:1}),/changed/);
  assert.equal(f.writes.length,0);
});
test('confirmed video version is included in audit and rejection is atomic',async()=>{
  const video={authorId:'seller',assetVersion:2};const f=fixture(video);
  await f.run(video);
  assert.equal(f.writes.length,3);
  const audit=(f.writes[2] as any[])[1];
  assert.equal(audit.details.assetVersion,2);
  assert.equal(audit.adminUid,'admin');
});
test('a missing video may close a report but cannot reject a later replacement',async()=>{
  const f=fixture(null);await f.run(null);assert.equal(f.writes.length,2);
  const changed=fixture({authorId:'seller',assetVersion:1});await assert.rejects(changed.run(null),/changed/);
  assert.equal(changed.writes.length,0);
});
test('staff cannot self-moderate a reported video',async()=>{
  const video={authorId:'admin',assetVersion:1};const f=fixture(video);
  await assert.rejects(f.run(video),/own video/);assert.equal(f.writes.length,0);
});
test('unrelated like counters do not invalidate an otherwise identical confirmation',async()=>{
  const f=fixture({authorId:'seller',assetVersion:2,totalLikes:9});
  await f.run({authorId:'seller',assetVersion:2,totalLikes:8});
  assert.equal(f.writes.length,3);
});
