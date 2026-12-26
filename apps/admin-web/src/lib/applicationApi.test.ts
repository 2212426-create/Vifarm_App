import { test } from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import vm from 'node:vm';
import { transformSync } from 'esbuild';

function harness(fetcher:any, timers:any = {setTimeout, clearTimeout}) {
  const refresh:boolean[]=[];
  const auth:any={currentUser:{uid:'first',getIdToken:async(force:boolean)=>{refresh.push(force);return 'fixture-not-a-real-token';}}};
  const m={exports:{} as {applicationApi:(path:string)=>Promise<unknown>}};
  const code=transformSync(fs.readFileSync(new URL('./applicationApi.ts',import.meta.url),'utf8'),{loader:'ts',format:'cjs',define:{'import.meta.env':JSON.stringify({DEV:true,VITE_ALLOW_LOCAL_API:'true',VITE_VIFARM_API_URL:'http://127.0.0.1:8081'})}}).code;
  vm.runInNewContext(code,{module:m,exports:m.exports,require:()=>({auth}),URL,AbortSignal,...timers,crypto:{randomUUID:()=> 'fixture-request'},fetch:fetcher,Error});
  return {auth,refresh,call:()=>m.exports.applicationApi('/v1/fixture')};
}
test('account switch while response body loads cannot return old account data',async()=>{
  let resolve!:(value:any)=>void;
  let started!:()=>void;const parsing=new Promise<void>(r=>started=r);
  const body=new Promise(r=>resolve=r);
  const h=harness(async()=>({status:200,ok:true,json:()=>{started();return body;}}));
  const result=h.call();await parsing;h.auth.currentUser={uid:'second'};resolve({private:'synthetic'});
  await assert.rejects(result,/thay đổi/);
});
test('401 renews once then uses successful response',async()=>{
  let calls=0;const h=harness(async()=>++calls===1?{status:401,ok:false}:{status:200,ok:true,json:async()=>({ok:true})});
  assert.equal((await h.call() as any).ok,true);assert.deepEqual(h.refresh,[false,true]);assert.equal(calls,2);
});
test('repeated 401 stops after one refresh',async()=>{
  let calls=0;const h=harness(async()=>{calls++;return {status:401,ok:false};});
  await assert.rejects(h.call());assert.equal(calls,2);
});
test('network timeout propagates without unbounded retry',async()=>{
  let calls=0;const h=harness(async()=>{calls++;throw Error('TimeoutError');});
  await assert.rejects(h.call(),/TimeoutError/);assert.equal(calls,1);
});
test('stalled token refresh is bounded and sends no HTTP request',async()=>{
  let calls=0;const h=harness(async()=>{calls++;}, {setTimeout:(fn:any)=>setTimeout(fn,1),clearTimeout});
  h.auth.currentUser.getIdToken=()=>new Promise(()=>{});
  await assert.rejects(h.call(),/xác thực đúng hạn/);assert.equal(calls,0);
});
