const {test}=require('node:test');
const assert=require('node:assert/strict');
const {originsFor,local}=require('../src/runtime.cjs');
const {createApp}=require('../src/server.cjs');
test('local origin defaults are explicit, opt-in and never wildcard/production defaults',()=>{
  assert.deepEqual(originsFor({}),[]);
  assert.deepEqual(originsFor({VIFARM_LOCAL_RUNTIME:'true'}),local.origins);
  assert.throws(()=>originsFor({VIFARM_LOCAL_RUNTIME:'true',NODE_ENV:'production'}));
  assert.throws(()=>originsFor({VIFARM_LOCAL_RUNTIME:'true',HOST:'0.0.0.0'}));
  for(const value of ['*','https://*.example.com','null','https://example.com/path','http://public.example.com','https://user:pass@example.com'])assert.throws(()=>originsFor({ALLOWED_ORIGINS:value}));
  assert.deepEqual(originsFor({VIFARM_LOCAL_RUNTIME:'true',ALLOWED_ORIGINS:'http://192.168.1.83:8082,http://192.168.1.83:3000'}),['http://192.168.1.83:8082','http://192.168.1.83:3000']);
  assert.throws(()=>originsFor({VIFARM_LOCAL_RUNTIME:'true',ALLOWED_ORIGINS:'http://8.8.8.8:3000'}));
  assert.deepEqual(originsFor({ALLOWED_ORIGINS:' https://admin.example.com ,https://admin.example.com '}),['https://admin.example.com']);
});
test('real HTTP preflight allows stable Flutter/Admin ports; outsiders and unauthed requests remain denied',async()=>{
  const app=createApp({auth:{verifyIdToken:async()=>{throw Error();}},service:{},origins:originsFor({VIFARM_LOCAL_RUNTIME:'true'}),log:()=>{}});
  const server=app.listen(0,'127.0.0.1');await new Promise(r=>server.once('listening',r));
  const url=`http://127.0.0.1:${server.address().port}/v1/chat/session`;
  try {
    for(const origin of local.origins){const r=await fetch(url,{method:'OPTIONS',headers:{Origin:origin,'Access-Control-Request-Method':'POST','Access-Control-Request-Headers':'authorization,content-type'}});assert.equal(r.status,204);assert.equal(r.headers.get('access-control-allow-origin'),origin);}
    assert.equal((await fetch(url,{method:'OPTIONS',headers:{Origin:'http://127.0.0.1:9999'}})).status,403);
    assert.equal((await fetch(url,{method:'POST',headers:{Origin:local.origins[0],'Content-Type':'application/json'},body:'{}'})).status,401);
  } finally {await new Promise(r=>server.close(r));}
});
test('development dynamic localhost origin is exact and never opens public HTTP origins', async()=>{
  const app=createApp({auth:{verifyIdToken:async()=>{throw Error();}},service:{},origins:originsFor({VIFARM_LOCAL_RUNTIME:'true'}),allowDynamicLocalhost:true,log:()=>{}});
  const server=app.listen(0,'127.0.0.1');await new Promise(r=>server.once('listening',r));
  const url=`http://127.0.0.1:${server.address().port}/v1/chat/session`;
  try {
    const dynamic='http://localhost:55814';
    const ok=await fetch(url,{method:'OPTIONS',headers:{Origin:dynamic,'Access-Control-Request-Method':'POST'}});
    assert.equal(ok.status,204);assert.equal(ok.headers.get('access-control-allow-origin'),dynamic);
    const bad=await fetch(url,{method:'OPTIONS',headers:{Origin:'http://evil.example:55814','Access-Control-Request-Method':'POST'}});
    assert.equal(bad.status,403);
  } finally {await new Promise(r=>server.close(r));}
});
