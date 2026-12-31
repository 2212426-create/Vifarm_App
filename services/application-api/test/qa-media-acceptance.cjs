'use strict';
const assert = require('node:assert/strict'), fs = require('node:fs'), path = require('node:path');
const { validateQa } = require('./qa-environment.cjs');
async function main() {
  validateQa(process.env);
  const output = path.resolve(__dirname,'../../../.tooling/qa-environment');
  const state = JSON.parse(fs.readFileSync(path.join(output,'runtime.json')));
  const base = new URL(state.apiBase); assert.equal(base.hostname,'127.0.0.1'); assert.notEqual(base.port,'8081');
  const h = await(await fetch(base.origin+'/health')).json();
  assert.equal(h.qaOnly,true); assert.equal(h.projectId,'demo-vifarm-recovery'); assert.equal(h.runtimeId,state.runtimeId);
  assert.equal(h.sourceRevision,require('../src/runtime.cjs').revision()); assert.equal(h.outboxEnabled,false);
  const tokens={};
  for(const role of ['buyer','outsider']) {
    const r=await fetch('http://127.0.0.1:9097/identitytoolkit.googleapis.com/v1/accounts:signInWithPassword?key=demo-emulator-key',{method:'POST',headers:{'Content-Type':'application/json'},body:JSON.stringify({email:`qa-${role}@emulator.invalid`,password:'emulator-only-password',returnSecureToken:true})});
    assert.equal(r.status,200); tokens[role]=(await r.json()).idToken;
  }
  const results=[],pass=name=>{results.push({name,result:'PASS'});console.log('PASS',name);};
  const headers=role=>({Authorization:`Bearer ${tokens[role]}`,'Content-Type':'application/json'});
  const upload=body=>fetch(base.origin+'/qa/media/upload',{method:'POST',headers:headers('buyer'),body:JSON.stringify(body)});
  const png={mimeType:'image/png',contentBase64:'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+aGx8AAAAASUVORK5CYII='};
  assert.equal((await fetch(base.origin+'/qa/media/upload',{method:'POST',headers:{'Content-Type':'application/json'},body:JSON.stringify(png)})).status,401);
  assert.equal((await upload({...png,mimeType:'video/mp4'})).status,422);
  const first=await upload(png); assert.equal(first.status,200); const image=await first.json();
  const replay=await(await upload(png)).json(); assert.equal(replay.path,image.path);
  assert.deepEqual(Buffer.from(await(await fetch(base.origin+image.path)).arrayBuffer()),Buffer.from(png.contentBase64,'base64'));
  assert.equal((await fetch(base.origin+image.path,{method:'DELETE',headers:headers('outsider')})).status,403);
  pass('Actual PNG bytes round-trip through Storage Emulator, stable upload replay, auth and signature validation, outsider delete denied');
  const version=await(await fetch(`http://127.0.0.1:${process.env.VIFARM_QA_CDP_PORT}/json/version`)).json();
  const ws=new WebSocket(version.webSocketDebuggerUrl); await new Promise((r,j)=>{ws.onopen=r;ws.onerror=j;});
  let seq=0,context; const pending=new Map();
  ws.onmessage=({data})=>{const m=JSON.parse(data),p=pending.get(m.id);if(p){clearTimeout(p.timer);pending.delete(m.id);m.error?p.reject(Error(m.error.message)):p.resolve(m.result);return;}
    if(m.method==='Fetch.requestPaused') {
      const u=new URL(m.params.request.url);
      const task=u.href===base.origin+'/qa-native-media-probe' ? call('Fetch.fulfillRequest',{requestId:m.params.requestId,responseCode:200,responseHeaders:[{name:'Content-Type',value:'text/html'}],body:Buffer.from('<!doctype html><html><body><h1>QA native media probe</h1></body></html>').toString('base64')},m.sessionId)
        : call(u.origin===base.origin||['blob:','data:'].includes(u.protocol)?'Fetch.continueRequest':'Fetch.failRequest',{requestId:m.params.requestId,...(u.origin===base.origin||['blob:','data:'].includes(u.protocol)?{}:{errorReason:'BlockedByClient'})},m.sessionId);
      task.catch(e=>console.error('Media interception:',e.message));
    }
  };
  const call=(method,params={},sessionId)=>new Promise((resolve,reject)=>{const id=++seq,timer=setTimeout(()=>{pending.delete(id);reject(Error('CDP timeout '+method));},15000);pending.set(id,{resolve,reject,timer});ws.send(JSON.stringify({id,method,params,...(sessionId?{sessionId}:{})}));});
  try {
    context=(await call('Target.createBrowserContext')).browserContextId;
    await call('Browser.grantPermissions',{browserContextId:context,origin:base.origin,permissions:['localNetworkAccess','loopbackNetwork']});
    const {targetId}=await call('Target.createTarget',{browserContextId:context,url:'about:blank'});
    await call('Target.activateTarget',{targetId});
    const {sessionId}=await call('Target.attachToTarget',{targetId,flatten:true});
    await call('Page.bringToFront',{},sessionId);
    await call('Emulation.setFocusEmulationEnabled',{enabled:true},sessionId);
    await call('Page.enable',{},sessionId);
    await call('Fetch.enable',{patterns:[{urlPattern:'*'}]},sessionId);
    await call('Page.navigate',{url:base.origin+'/qa-native-media-probe'},sessionId);
    await new Promise(r=>setTimeout(r,500));
    const evaluate=async expression=>{const r=await call('Runtime.evaluate',{expression,awaitPromise:true,returnByValue:true},sessionId);if(r.exceptionDetails)throw Error(r.exceptionDetails.exception?.description??r.exceptionDetails.text);return r.result.value;};
    const generated=await evaluate(`(async()=>{const canvas=document.createElement('canvas');canvas.width=160;canvas.height=90;document.body.append(canvas);const ctx=canvas.getContext('2d');ctx.fillStyle='green';ctx.fillRect(0,0,160,90);const stream=canvas.captureStream(10);const recorder=new MediaRecorder(stream,{mimeType:'video/webm;codecs=vp8'});const chunks=[];const done=new Promise(r=>recorder.onstop=r);recorder.ondataavailable=e=>chunks.push(e.data);recorder.start();let n=0;const t=setInterval(()=>{ctx.fillStyle=n++%2?'green':'blue';ctx.fillRect(0,0,160,90)},80);await new Promise(r=>setTimeout(r,900));recorder.stop();await done;clearInterval(t);stream.getTracks().forEach(t=>t.stop());const blob=new Blob(chunks,{type:'video/webm'});return await new Promise(r=>{const f=new FileReader();f.onload=()=>r(f.result.split(',')[1]);f.readAsDataURL(blob);});})()`);
    fs.writeFileSync(path.join(output,'application-qa-generated.webm'),Buffer.from(generated,'base64'));
    const videoResponse=await upload({mimeType:'video/webm',contentBase64:generated});assert.equal(videoResponse.status,200);const video=await videoResponse.json();
    const range=await fetch(base.origin+video.path,{headers:{Range:'bytes=0-31'}});assert.equal(range.status,206);assert.equal((await range.arrayBuffer()).byteLength,32);
    pass('Actual QA WebM bytes stored; HTTP Range returns 206 and exact requested length');
    const blobPlayback = await evaluate(`(async()=>{const bytes=Uint8Array.from(atob(${JSON.stringify(generated)}),c=>c.charCodeAt(0));const u=URL.createObjectURL(new Blob([bytes],{type:'video/webm'}));const v=document.createElement('video');v.muted=true;v.src=u;document.body.append(v);try{await Promise.race([v.play(),new Promise((_,j)=>setTimeout(()=>j(Error('blob play timeout')),5000))]);await new Promise(r=>setTimeout(r,200));return {width:v.videoWidth,time:v.currentTime,bytes:bytes.length,origin:location.origin};}catch(e){return {error:e.message,ready:v.readyState,bytes:bytes.length,origin:location.origin};}finally{v.pause();v.remove();URL.revokeObjectURL(u);}})()`);
    const browserFetch = await evaluate(`fetch(${JSON.stringify(base.origin+video.path)},{signal:AbortSignal.timeout(4000)}).then(async r=>({status:r.status,type:r.headers.get('content-type'),length:r.headers.get('content-length'),bytes:(await r.arrayBuffer()).byteLength})).catch(e=>({error:e.message}))`);
    let playback;
    try { playback=await evaluate(`(async()=>{
      const src=${JSON.stringify(base.origin+video.path)};
      const v=document.createElement('video');v.muted=true;v.loop=true;v.preload='auto';document.body.append(v);
      const events=[];for(const name of ['loadedmetadata','loadeddata','playing','pause','error'])v.addEventListener(name,()=>events.push(name));
      const delay=ms=>new Promise(r=>setTimeout(r,ms));
      const start=async url=>{v.src=url;v.load();await Promise.race([v.play(),new Promise((_,j)=>setTimeout(()=>j(Error('play timeout '+JSON.stringify({ready:v.readyState,network:v.networkState,error:v.error?.message}))),5000))]);};
      try {
        await start(src);await delay(180);const firstTime=v.currentTime;
        v.pause();const pausedTime=v.currentTime;await delay(120);const pauseDrift=Math.abs(v.currentTime-pausedTime);
        v.muted=false;const unmuted=!v.muted;v.muted=true;
        await v.play();await delay(150);const resumedTime=v.currentTime;
        v.pause();v.removeAttribute('src');v.load();await delay(50);const released=v.paused&&!v.hasAttribute('src')&&v.readyState===0;
        await start(src);await delay(150);const nextTime=v.currentTime;
        let failed=false;try{await start(src+'-missing');}catch(e){failed=true;}
        await start(src);await delay(150);const retryTime=v.currentTime;
        return {width:v.videoWidth,height:v.videoHeight,firstTime,pauseDrift,resumedTime,unmuted,muted:v.muted,released,nextTime,failed,retryTime,events};
      } finally {v.pause();v.removeAttribute('src');v.load();v.remove();}
    })()`);
    assert.equal(playback.width,160);assert.ok(playback.firstTime>0);assert.ok(playback.pauseDrift<0.05);
    assert.ok(playback.resumedTime>playback.firstTime);assert.ok(playback.unmuted&&playback.muted);
    assert.ok(playback.released&&playback.nextTime>0&&playback.failed&&playback.retryTime>0);
    pass('Chrome native HTML5: advancing playback, pause/resume, mute toggle, source release/reopen, missing-media error and retry');
    } catch(error) { playback={...playback,error:error.message}; results.push({name:'Chrome native video playback',result:'BLOCKED',reason:error.message}); }
    for(const item of [image,video]) {assert.equal((await fetch(base.origin+item.path,{method:'DELETE',headers:headers('buyer')})).status,200);assert.equal((await fetch(base.origin+item.path)).status,404);}
    pass('Owner deletes only QA media and subsequent reads return 404');
    fs.writeFileSync(path.join(output,'media-acceptance.json'),JSON.stringify({executedAt:new Date().toISOString(),projectId:h.projectId,layer:'Storage Emulator + HTTP + Chrome native media element; not Flutter upload UI',fixture:'Original generated canvas VP8/WebM and one-pixel PNG; application QA only, not research dataset',results,playback,blobPlayback,browserFetch,outcome:results.some(r=>r.result==='BLOCKED')?'PARTIAL':'PASS'},null,2));
    if (results.some(r=>r.result==='BLOCKED')) process.exitCode = 2;
  } finally {if(context)await call('Target.disposeBrowserContext',{browserContextId:context});ws.close();}
}
main().then(()=>process.exit(process.exitCode || 0)).catch(e=>{console.error(e.message);process.exit(1);});
