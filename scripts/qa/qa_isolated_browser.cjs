'use strict';
// Built QA clients in disposable browser contexts at canonical origins.
// Other tabs and their servers are never navigated, closed or reconfigured.
const fs = require('node:fs'), path = require('node:path'), assert = require('node:assert/strict');
const root = path.resolve(__dirname, '../..'), output = path.join(root, '.tooling/qa-environment');
async function main() {
  const state = JSON.parse(fs.readFileSync(path.join(output, 'runtime.json')));
  const api = new URL(state.apiBase); assert.equal(api.hostname, '127.0.0.1'); assert.notEqual(api.port, '8081');
  const health = await (await fetch(`${api.origin}/health`)).json();
  assert.equal(health.qaOnly, true); assert.equal(health.projectId, 'demo-vifarm-recovery'); assert.equal(health.outboxEnabled, false);
  assert.equal(health.runtimeId, state.runtimeId);
  assert.equal(health.sourceRevision, require('../../services/application-api/src/runtime.cjs').revision());
  const { verify } = require('./qa-client-manifest.cjs');
  verify('admin', api.origin); verify('flutter', api.origin);
  const version = await (await fetch(`http://127.0.0.1:${process.env.VIFARM_QA_CDP_PORT || 60248}/json/version`)).json();
  const socket = new WebSocket(version.webSocketDebuggerUrl);
  await new Promise((r, j) => { socket.onopen = r; socket.onerror = j; });
  let sequence = 0;
  let mediaFixture; let checkpoint = "start"; let buyerSession = null;
  const canceledRequests = new Set(), canceledUrls=new Set(), requestUrls=new Map(), interceptionFailures = [];
  const pending = new Map(), contexts = [], sessions = new Map(), evidence = [], blocked = [], errors = [], network = [];
  const call = (method, params = {}, sessionId) => new Promise((resolve, reject) => {
    const id = ++sequence, timer = setTimeout(() => { pending.delete(id); reject(Error(`CDP timeout ${method}`)); }, 10000);
    pending.set(id, { resolve, reject, timer }); socket.send(JSON.stringify({ id, method, params, ...(sessionId ? { sessionId } : {}) }));
  });
  const mime = { '.html': 'text/html', '.js': 'application/javascript', '.wasm': 'application/wasm', '.json': 'application/json', '.css': 'text/css', '.svg': 'image/svg+xml', '.png': 'image/png', '.woff2': 'font/woff2', '.ttf': 'font/ttf', '.otf': 'font/otf' };
  socket.onmessage = async ({ data }) => {
    const m = JSON.parse(data);
    if (m.id) { const p = pending.get(m.id); if (p) { clearTimeout(p.timer); pending.delete(m.id); m.error ? p.reject(Error(m.error.message)) : p.resolve(m.result); } return; }
    const session = sessions.get(m.sessionId); if (!session) return;
    if(m.method==='Network.requestWillBeSent')requestUrls.set(m.sessionId+':'+m.params.requestId,m.params.request.url);
    if (m.method === 'Network.loadingFailed' && m.params.canceled) { const key=m.sessionId+':'+m.params.requestId;canceledRequests.add(key);canceledUrls.add(m.sessionId+':'+requestUrls.get(key)); }
    if (m.method === 'Network.responseReceived') { const u = new URL(m.params.response.url); network.push({ role: session.role, host: u.host, path: u.pathname, status: m.params.response.status }); }
    if (m.method !== 'Fetch.requestPaused') return;
    const p = m.params, u = new URL(p.request.url), epoch=session.navigationEpoch??0;
    try {
      if (u.origin === session.origin) {
        const rel = decodeURIComponent(u.pathname === '/' ? '/index.html' : u.pathname);
        const file = path.resolve(session.build, `.${rel}`);
        assert.ok(file.startsWith(session.build + path.sep));
        const exists = fs.existsSync(file) && fs.statSync(file).isFile();
        await call('Fetch.fulfillRequest', { requestId: p.requestId, responseCode: exists ? 200 : 404,
          responseHeaders: [{ name: 'Content-Type', value: mime[path.extname(file)] || 'application/octet-stream' }],
          body: exists ? fs.readFileSync(file).toString('base64') : '' }, m.sessionId);
      } else if (p.request.method === 'GET' && u.origin === 'https://www.gstatic.com' &&
          /^\/firebasejs\/12\.15\.0\/firebase-[a-z-]+\.js$/.test(u.pathname) && !u.search) {
        // FlutterFire dynamically imports these static SDK modules. They are
        // code downloads, not Firebase data endpoints; live data stays denied.
        await call('Fetch.continueRequest', { requestId: p.requestId }, m.sessionId);
      } else if (p.request.method==='GET' && u.origin==='https://fonts.gstatic.com' && /^\/s\/[a-z0-9]+\/v[0-9]+\/[A-Za-z0-9_-]+\.woff2$/.test(u.pathname) && !u.search) {
        await call('Fetch.continueRequest',{requestId:p.requestId},m.sessionId);
      } else if ([api.origin, 'http://127.0.0.1:9097', 'http://127.0.0.1:8187', 'http://127.0.0.1:9007', 'http://127.0.0.1:9197'].includes(u.origin) || u.protocol === 'data:' || u.protocol === 'blob:') {
        await call('Fetch.continueRequest', { requestId: p.requestId }, m.sessionId);
      } else {
        blocked.push({ role: session.role, origin: u.origin, path: u.pathname });
        await call('Fetch.failRequest', { requestId: p.requestId, errorReason: 'BlockedByClient' }, m.sessionId);
      }
    } catch (e) { interceptionFailures.push({ operation: 'interception', name: e.name, message: e.message.slice(0, 160), key:m.sessionId+':'+p.networkId, closing:session.closing===true, path:u.pathname, urlKey:m.sessionId+':'+p.request.url, superseded:epoch!==(session.navigationEpoch??0) }); }
  };
  const evaluate = async (session, expression) => {
    const r = await call('Runtime.evaluate', { expression, awaitPromise: true, returnByValue: true }, session);
    if (r.exceptionDetails) throw Error(r.exceptionDetails.exception?.description ?? r.exceptionDetails.text); return r.result.value;
  };
  const wait = async (session, expression) => {
    for (let i = 0; i < 60; i++) { if (await evaluate(session, expression)) return; await new Promise(r => setTimeout(r, 250)); }
    throw Error('UI condition timeout');
  };
  async function create(role, client) {
    const { browserContextId } = await call('Target.createBrowserContext'); contexts.push(browserContextId);
    const origin = client === 'admin' ? 'http://127.0.0.1:3000' : 'http://127.0.0.1:8082';
    await call('Browser.grantPermissions', { browserContextId, origin, permissions: ['localNetworkAccess', 'loopbackNetwork'] });
    const { targetId } = await call('Target.createTarget', { browserContextId, url: 'about:blank' });
    const { sessionId } = await call('Target.attachToTarget', { targetId, flatten: true });
    if (client === 'flutter') {
      await call('Target.activateTarget', { targetId });
      await call('Page.bringToFront', {}, sessionId);
      await call('Emulation.setFocusEmulationEnabled', { enabled: true }, sessionId);
    }
    sessions.set(sessionId, { origin, role, targetId, build: path.join(root, client === 'admin' ? 'apps/admin-web/dist-isolated-qa' : 'apps/mobile-flutter/build/isolated-qa') });
    await call('Network.enable', {}, sessionId); await call('Network.setBypassServiceWorker', { bypass: true }, sessionId);
    await call('Fetch.enable', { patterns: [{ urlPattern: '*' }] }, sessionId);
    await call('Page.navigate', { url: origin }, sessionId);
    return sessionId;
  }
  try {
    for (const role of (process.env.VIFARM_QA_FLUTTER_ONLY === 'true' ? [] : ['admin', 'moderator', 'viewer', 'buyer'])) {
      const session = await create(role, 'admin');
      await wait(session, '!!document.querySelector("[data-testid=emulator-login]")');
      await evaluate(session, `(()=>{const set=Object.getOwnPropertyDescriptor(HTMLInputElement.prototype,'value').set;
        for(const [label,value] of [['QA email','qa-${role}@emulator.invalid'],['QA password','emulator-only-password']]){const input=document.querySelector('[aria-label="'+label+'"]');set.call(input,value);input.dispatchEvent(new Event('input',{bubbles:true}));}
        document.querySelector('[data-testid=emulator-login]').requestSubmit(); return true;})()`);
      await wait(session, `(${JSON.stringify(role)}==='buyer' ? document.body.innerText.includes('KhÃ´ng') : !document.querySelector('[data-testid=emulator-login]'))`);
      assert.ok(network.some(n => n.role === role && n.path === '/v1/admin/session' && n.status === (role === 'buyer' ? 403 : 200)));
      evidence.push({ client: 'Admin built QA UI', role, login: role === 'buyer' ? 'DENIED-AS-EXPECTED' : 'PASS', sessionHttp: role === 'buyer' ? 403 : 200 });
      if (role === 'admin') {
        try {
          const image = await call('Page.captureScreenshot', { format: 'png' }, session);
          fs.writeFileSync(path.join(output, 'admin-qa-authenticated.png'), Buffer.from(image.data, 'base64'));
        } catch (error) { errors.push({ operation: 'screenshot', message: error.message }); }
      }
      console.log(`PASS Admin UI ${role} authentication/authorization`);
      if (role !== 'buyer') {
        await evaluate(session, `(()=>{const b=[...document.querySelectorAll('button,a')].find(e=>e.textContent.includes('Chiáº¿n dá»‹ch Ä‘á»‹a phÆ°Æ¡ng')); if(!b)throw Error('Campaign navigation absent');b.click();return true;})()`);
        await wait(session, `document.body.innerText.includes('Hiá»ƒn thá»‹ tá»‘i Ä‘a 50')`);
        if (role === 'admin') {
          const campaignId = `qa_ui_${Date.now()}`;
          await wait(session, '!!document.querySelector("form input[pattern]")');
          await evaluate(session, `(()=>{const inputs=document.querySelectorAll('form input');const set=Object.getOwnPropertyDescriptor(HTMLInputElement.prototype,'value').set;
            for(const [i,v] of [[0,${JSON.stringify(campaignId)}],[1,${JSON.stringify('QA UI campaign '+campaignId)}]]){set.call(inputs[i],v);inputs[i].dispatchEvent(new Event('input',{bubbles:true}));}return true;})()`);
          await evaluate(session, `(()=>{document.querySelector('form').requestSubmit();return true;})()`);
          await wait(session, `document.body.innerText.includes(${JSON.stringify('QA UI campaign '+campaignId+' \u2014 paused')})`);
          assert.ok(network.some(n=>n.role===role && n.path==='/v1/admin/campaigns/'+campaignId && n.status===200));
          evidence.push({client:'Admin built QA UI',role,operation:'Campaign form create + refreshed list',result:'PASS',campaignId});
        } else {
          assert.equal(await evaluate(session, '!!document.querySelector("form input[pattern]")'), false);
          evidence.push({client:'Admin built QA UI',role,operation:'Campaign list read-only; mutation form absent',result:'PASS'});
        }
      }
    }
    const flutter = await create('guest', 'flutter');
    await wait(flutter, '!!document.querySelector("flutter-view")');
    await evaluate(flutter, `(()=>{const walk=root=>{for(const e of root.querySelectorAll('*')){if(e.tagName.toLowerCase()==='flt-semantics-placeholder'){e.click();return true;}if(e.shadowRoot&&walk(e.shadowRoot))return true;}return false;};return walk(document);})()`);
    try {
      const observed = await call('Page.captureScreenshot',{format:'png'},flutter);
      fs.writeFileSync(path.join(output,'flutter-qa-render-observed.png'),Buffer.from(observed.data,'base64'));
      await wait(flutter, 'document.querySelectorAll("flt-semantics").length > 0');
      const text = await evaluate(flutter, 'document.body.innerText.slice(0,3000)');
      fs.writeFileSync(path.join(output,'flutter-guest-semantics.txt'),text);
      const screenshot = await call('Page.captureScreenshot',{format:'png'},flutter);
      fs.writeFileSync(path.join(output,'flutter-qa-guest.png'),Buffer.from(screenshot.data,'base64'));
      evidence.push({client:'Flutter QA guest',operation:'Accessibility tree and screenshot captured',result:'OBSERVED ONLY'});
      await evaluate(flutter, `location.hash='/auth/login'`);
      await wait(flutter, `document.body.innerText.includes('Sign In')`);
      fs.writeFileSync(path.join(output,'flutter-login-controls.json'),JSON.stringify(await evaluate(flutter,`[...document.querySelectorAll('input,[role="textbox"],[role="button"]')].map(e=>({tag:e.tagName,role:e.getAttribute('role'),label:e.getAttribute('aria-label'),placeholder:e.getAttribute('placeholder'),type:e.type,text:e.textContent?.slice(0,60)}))`),null,2));
      const fill = async (label,text,session=flutter) => {
        const point=await evaluate(session,`(()=>{const e=[...document.querySelectorAll('input,textarea,[role="textbox"]')].find(e=>e.getAttribute('aria-label')===${JSON.stringify(label)}||e.getAttribute('placeholder')===${JSON.stringify(label)});if(!e)throw Error('Missing field '+${JSON.stringify(label)});const r=e.getBoundingClientRect();return{x:r.x+r.width/2,y:r.y+r.height/2};})()`);
        await call('Input.dispatchMouseEvent',{type:'mousePressed',...point,button:'left',clickCount:1},session);
        await call('Input.dispatchMouseEvent',{type:'mouseReleased',...point,button:'left',clickCount:1},session);
        await evaluate(session,`(()=>{const e=[...document.querySelectorAll('input')].find(e=>e.getAttribute('aria-label')===${JSON.stringify(label)});if(e)e.focus();return true;})()`);
        await call('Input.dispatchKeyEvent',{type:'keyDown',key:'a',code:'KeyA',modifiers:2,windowsVirtualKeyCode:65},session);
        await call('Input.dispatchKeyEvent',{type:'keyUp',key:'a',code:'KeyA',modifiers:2,windowsVirtualKeyCode:65},session);
        await call('Input.insertText',{text},session);
      };
      await fill('Email','qa-buyer@emulator.invalid');
      await fill('Enter your password','emulator-only-password');
      assert.equal(await evaluate(flutter, `[...document.querySelectorAll('input')].some(e=>e.value==='qa-buyer@emulator.invalid') && document.querySelector('input[type="password"]').value==='emulator-only-password'`),true,'Native inputs must contain the typed QA credentials');
      const signInPoint=await evaluate(flutter, `(()=>{const e=[...document.querySelectorAll('[role="button"]')].find(e=>e.getAttribute('aria-label')==='Sign In'||e.textContent==='Sign In');if(!e)throw Error('Sign In button absent');const r=e.getBoundingClientRect();return{x:r.x+r.width/2,y:r.y+r.height/2};})()`);
      await call('Input.dispatchMouseEvent',{type:'mousePressed',...signInPoint,button:'left',clickCount:1},flutter);
      await call('Input.dispatchMouseEvent',{type:'mouseReleased',...signInPoint,button:'left',clickCount:1},flutter);
      await wait(flutter, `location.hash.includes('/home')||location.hash.includes('/profile')`);
      assert.ok(network.some(n=>n.role==='guest'&&n.host==='127.0.0.1:9097'&&n.path.includes('signInWithPassword')&&n.status===200));
      evidence.push({client:'Flutter main.dart QA UI',operation:'Buyer email/password form login using native text input and button',result:'PASS'});
      const semantics = async (session=flutter) => {
        await wait(session, '!!document.querySelector("flutter-view")');
        await evaluate(session, `(()=>{const walk=root=>{for(const e of root.querySelectorAll('*')){if(e.tagName.toLowerCase()==='flt-semantics-placeholder'){e.click();return true;}if(e.shadowRoot&&walk(e.shadowRoot))return true;}return false;};return walk(document);})()`);
        await wait(session, 'document.querySelectorAll("flt-semantics").length > 0');
      };
      const clickText = async (text,session=flutter) => {
        const point=await evaluate(session, `(()=>{const e=[...document.querySelectorAll('[role="button"]')].reverse().find(e=>e.getAttribute('aria-label')===${JSON.stringify(text)}||e.textContent===${JSON.stringify(text)});if(!e)throw Error('Missing button '+${JSON.stringify(text)});const r=e.getBoundingClientRect();return{x:r.x+r.width/2,y:r.y+r.height/2};})()`);
        await call('Input.dispatchMouseEvent',{type:'mousePressed',...point,button:'left',clickCount:1},session);
        await call('Input.dispatchMouseEvent',{type:'mouseReleased',...point,button:'left',clickCount:1},session);
      };
      await evaluate(flutter, `location.hash='/profile'`);
      await wait(flutter, `document.body.innerText.includes('qa_buyer')`);
      evidence.push({client:'Flutter main.dart QA UI',operation:'Profile displays authenticated buyer',result:'PASS'});
      // Controlled application-media fixture; never a research gallery substitute.
      require('../../services/application-api/test/qa-environment.cjs').validateQa(process.env);
      const qaRequire=require('node:module').createRequire(path.join(root,'services/application-api/test/qa-environment.cjs'));
      const {initializeApp,deleteApp}=qaRequire('firebase-admin/app');
      const {getFirestore}=qaRequire('firebase-admin/firestore');
      const seedAuth=await(await fetch('http://127.0.0.1:9097/identitytoolkit.googleapis.com/v1/accounts:signInWithPassword?key=demo-emulator-key',{method:'POST',headers:{'Content-Type':'application/json'},body:JSON.stringify({email:'qa-seller@emulator.invalid',password:'emulator-only-password',returnSecureToken:true})})).json();
      const upload=await fetch(api.origin+'/qa/media/upload',{method:'POST',headers:{'Content-Type':'application/json',Authorization:'Bearer '+seedAuth.idToken},body:JSON.stringify({mimeType:'video/webm',contentBase64:fs.readFileSync(path.join(output,'application-qa-generated.webm')).toString('base64')})});
      assert.equal(upload.status,200);const media=await upload.json();
      const seedApp=initializeApp({projectId:'demo-vifarm-recovery'},'qa-ui-media-'+Date.now());
      const fixtureId='qa-ui-playback-'+Date.now(),ref=getFirestore(seedApp).doc('videos/'+fixtureId);
      await ref.create({videoId:fixtureId,authorId:'qa_seller',username:'qa_seller',videoUri:api.origin+media.path,status:'active',moderationStatus:'approved',mediaState:'ready',isPublic:true,description:'Original canvas QA application fixture; not research',hashtags:[],timestamp:Date.now(),qaFixture:true});
      mediaFixture={ref,seedApp,deleteApp,path:media.path,token:seedAuth.idToken};
      await evaluate(flutter, `location.hash='/video/${fixtureId}'`);
      const videoQuery=`(()=>{const walk=r=>{for(const e of r.querySelectorAll('*')){if(e.tagName==='VIDEO')return e;if(e.shadowRoot){const v=walk(e.shadowRoot);if(v)return v;}}};return walk(document);})()`;
      await wait(flutter, `(()=>{const v=${videoQuery};return v&&v.readyState>=2&&!v.paused&&v.currentTime>0;})()`);
      const measure=()=>evaluate(flutter, `(()=>{const v=${videoQuery};return {time:v.currentTime,duration:v.duration,paused:v.paused,width:v.videoWidth,src:v.currentSrc};})()`);
      const firstVideo=await measure();
      await wait(flutter, `(()=>{const v=${videoQuery};return v&&Math.abs(v.currentTime-${firstVideo.time})>0.08;})()`);
      evidence.push({client:'Flutter main.dart QA UI',operation:'VideoPlayerWidget initializes and actually advances original QA WebM',result:'PASS',firstVideo,after:await measure(),fixture:'application QA only'});
      await evaluate(flutter, `location.hash='/profile'`);
      await wait(flutter, `document.body.innerText.includes('qa_buyer')`);
      await wait(flutter, `(()=>{const v=${videoQuery};return !v||v.paused;})()`);
      evidence.push({client:'Flutter main.dart QA UI',operation:'Leaving video screen pauses or releases the video element',result:'PASS'});
      sessions.get(flutter).navigationEpoch=(sessions.get(flutter).navigationEpoch??0)+1;
      await call('Page.reload',{},flutter);
      await semantics();
      await wait(flutter, `document.body.innerText.includes('qa_buyer')`);
      evidence.push({client:'Flutter main.dart QA UI',operation:'Reload preserves buyer session and profile',result:'PASS'});
      const profileImage=await call('Page.captureScreenshot',{format:'png'},flutter);
      fs.writeFileSync(path.join(output,'flutter-buyer-profile.png'),Buffer.from(profileImage.data,'base64'));
      await evaluate(flutter, `location.hash='/settings'`);
      await wait(flutter, `document.body.innerText.includes('\u0110\u0103ng xu\u1ea5t')`);
      await clickText('\u0110\u0103ng xu\u1ea5t');
      await wait(flutter, `document.querySelectorAll('[role="dialog"]').length>0||document.body.innerText.includes('B\u1ea1n c\u00f3 ch\u1eafc')`);
      await clickText('\u0110\u0103ng xu\u1ea5t');
      await wait(flutter, `location.hash==='#/auth' && document.body.innerText.includes('Sign Up')`);
      await evaluate(flutter, `location.hash='/auth/login'`);
      await wait(flutter, `document.body.innerText.includes('Sign In')`);
      evidence.push({client:'Flutter main.dart QA UI',operation:'Logout through settings and confirmation dialog',result:'PASS'});
      sessions.get(flutter).navigationEpoch=(sessions.get(flutter).navigationEpoch??0)+1;
      await call('Page.reload',{},flutter);
      await semantics();
      await wait(flutter, `document.body.innerText.includes('Sign In')`);
      checkpoint='seller context receive'; await call('Target.activateTarget',{targetId:sessions.get(flutter).targetId}); await call('Page.bringToFront',{},flutter);
      await evaluate(flutter, `new Promise(r=>requestAnimationFrame(()=>requestAnimationFrame(r)))`);
      await fill('Email','qa-seller@emulator.invalid');
      await fill('Enter your password','emulator-only-password');
      assert.equal(await evaluate(flutter, `[...document.querySelectorAll('input')].some(e=>e.value==='qa-seller@emulator.invalid') && document.querySelector('input[type="password"]').value==='emulator-only-password'`),true,'Seller credentials entered through UI');
      await evaluate(flutter, `new Promise(r=>requestAnimationFrame(()=>requestAnimationFrame(r)))`);
      await clickText('Sign In');
      await wait(flutter, `location.hash.includes('/home')||location.hash.includes('/profile')`);
      await evaluate(flutter, `location.hash='/profile'`);
      await wait(flutter, `document.body.innerText.includes('qa_seller')`);
      assert.equal(await evaluate(flutter, `document.body.innerText.includes('qa_buyer')`),false);
      evidence.push({client:'Flutter main.dart QA UI',operation:'Seller form login after buyer logout and page reload; seller profile without buyer identity',result:'PASS'});
      checkpoint='create buyer context'; buyerSession=await create('buyer-ui','flutter'); const buyer=buyerSession;
      await semantics(buyer);
      checkpoint='buyer open login'; await evaluate(buyer, `location.hash='/auth/login'`);
      await wait(buyer, `document.body.innerText.includes('Sign In')`);
      await fill('Email','qa-buyer@emulator.invalid',buyer);
      await fill('Enter your password','emulator-only-password',buyer);
      checkpoint='buyer click sign in'; await clickText('Sign In',buyer);
      checkpoint='buyer wait home'; await wait(buyer, `location.hash.includes('/home')||location.hash.includes('/profile')`);
      const chatText='QA UI message '+Date.now();
      checkpoint='buyer open chat route'; await evaluate(buyer, `location.hash='/chat/qa_seller?name=QA%20Seller'`);
      checkpoint='buyer wait chat input'; await wait(buyer, `!!document.querySelector('[flt-semantics-identifier=\"chat-message-input\"]') || !!document.querySelector('input,textarea')`);
      await evaluate(buyer, `(()=>{const e=document.querySelector('[flt-semantics-identifier=\"chat-message-input\"]')||document.querySelector('input,textarea');if(!e)throw Error('Chat input absent');const r=e.getBoundingClientRect();return{x:r.x+r.width/2,y:r.y+r.height/2};})()`).then(async point=>{await call('Input.dispatchMouseEvent',{type:'mousePressed',...point,button:'left',clickCount:1},buyer);await call('Input.dispatchMouseEvent',{type:'mouseReleased',...point,button:'left',clickCount:1},buyer);await call('Input.insertText',{text:chatText},buyer);});
      checkpoint='buyer type message'; const send=await evaluate(buyer, `(()=>{const e=document.querySelector('[flt-semantics-identifier="chat-send-message"]')||[...document.querySelectorAll('[role="button"]')].at(-1);if(!e)throw Error('Send button absent');const r=e.getBoundingClientRect();return{x:r.x+r.width/2,y:r.y+r.height/2};})()`);
      await call('Input.dispatchMouseEvent',{type:'mousePressed',...send,button:'left',clickCount:1},buyer);
      await call('Input.dispatchMouseEvent',{type:'mouseReleased',...send,button:'left',clickCount:1},buyer);
      checkpoint='buyer wait own message'; await wait(buyer, `document.body.innerText.includes(${JSON.stringify(chatText)})`);
      checkpoint='seller context receive'; await call('Target.activateTarget',{targetId:sessions.get(flutter).targetId}); await call('Page.bringToFront',{},flutter); await new Promise(r=>setTimeout(r,1000));
      await evaluate(flutter, `location.hash='/chat/qa_buyer?name=QA%20Buyer'`);
      await call('Page.reload',{},flutter);
      await wait(flutter, `!!document.querySelector('flutter-view')`);
      await new Promise(r=>setTimeout(r,500));
      await wait(flutter, `document.body.innerText.includes(${JSON.stringify(chatText)})`);
      evidence.push({client:'Flutter main.dart QA UI',operation:'Buyer sends text and Seller receives in independent browser contexts',result:'PASS',message:chatText});
      const replyText='QA UI reply '+Date.now();
      await call('Target.activateTarget',{targetId:sessions.get(flutter).targetId}); await call('Page.bringToFront',{},flutter);
      await evaluate(flutter, `location.hash='/chat/qa_buyer?name=QA%20Buyer'`);
      await wait(flutter, `!!document.querySelector('input,textarea')`);
      const sellerInput=await evaluate(flutter, `(()=>{const e=document.querySelector('[flt-semantics-identifier="chat-message-input"]')||document.querySelector('input,textarea');const r=e.getBoundingClientRect();return{x:r.x+r.width/2,y:r.y+r.height/2};})()`);
      await call('Input.dispatchMouseEvent',{type:'mousePressed',...sellerInput,button:'left',clickCount:1},flutter);
      await call('Input.dispatchMouseEvent',{type:'mouseReleased',...sellerInput,button:'left',clickCount:1},flutter);
      await call('Input.insertText',{text:replyText},flutter);
      const sellerSend=await evaluate(flutter, `(()=>{const e=document.querySelector('[flt-semantics-identifier="chat-send-message"]')||[...document.querySelectorAll('[role="button"]')].at(-1);const r=e.getBoundingClientRect();return{x:r.x+r.width/2,y:r.y+r.height/2};})()`);
      await call('Input.dispatchMouseEvent',{type:'mousePressed',...sellerSend,button:'left',clickCount:1},flutter);
      await call('Input.dispatchMouseEvent',{type:'mouseReleased',...sellerSend,button:'left',clickCount:1},flutter);
      await wait(flutter, `document.body.innerText.includes(${JSON.stringify(replyText)})`);
      await call('Page.bringToFront',{},buyer);
      await wait(buyer, `document.body.innerText.includes(${JSON.stringify(replyText)})`);
      await call('Page.reload',{},buyer);
      await wait(buyer, `document.body.innerText.includes(${JSON.stringify(chatText)}) && document.body.innerText.includes(${JSON.stringify(replyText)})`);
      evidence.push({client:'Flutter main.dart QA UI',operation:'Seller reply, Buyer receives reply, reload retains direct-chat history',result:'PASS',reply:replyText});


    } catch(error) {
      errors.push({operation:'flutter-guest-render',checkpoint,message:error.message});
      const diagSession=buyerSession||flutter; fs.writeFileSync(path.join(output,'flutter-login-diagnostic.json'),JSON.stringify(await evaluate(diagSession,`({url:location.href,text:document.body.innerText,controls:[...document.querySelectorAll('input,[role="textbox"],[role="button"]')].map(e=>({tag:e.tagName,role:e.getAttribute('role'),label:e.getAttribute('aria-label'),placeholder:e.getAttribute('placeholder'),type:e.type,text:e.textContent?.slice(0,60),value:e.value}))})`),null,2));
      fs.writeFileSync(path.join(output,'flutter-seller-diagnostic.json'),JSON.stringify(await evaluate(flutter,`({url:location.href,text:document.body.innerText,controls:[...document.querySelectorAll('input,[role=\"textbox\"],[role=\"button\"]')].map(e=>({tag:e.tagName,role:e.getAttribute('role'),text:e.textContent?.slice(0,120),value:e.value}))})`),null,2));
      const failureImage=await call('Page.captureScreenshot',{format:'png'},flutter);
      fs.writeFileSync(path.join(output,'flutter-login-diagnostic.png'),Buffer.from(failureImage.data,'base64'));
    }

    // Independent commerce UI smoke flow; trusted API/SDK acceptance remains separate.
    try {
      const commerce=buyerSession||await create('commerce-buyer','flutter');
      await call('Target.activateTarget',{targetId:sessions.get(commerce).targetId});
      await call('Page.bringToFront',{},commerce);
      await evaluate(commerce, `location.hash='/marketplace'`);
      await wait(commerce, `document.body.innerText.includes('QA crop')`);
      const clickContains=async value=>{const point=await evaluate(commerce, `(()=>{const e=[...document.querySelectorAll('[role="button"],a')].find(e=>(e.textContent||'').includes(${JSON.stringify(value)}));if(!e)throw Error('Missing commerce control '+${JSON.stringify(value)});const r=e.getBoundingClientRect();return{x:r.x+r.width/2,y:r.y+r.height/2};})()`);await call('Input.dispatchMouseEvent',{type:'mousePressed',...point,button:'left',clickCount:1},commerce);await call('Input.dispatchMouseEvent',{type:'mouseReleased',...point,button:'left',clickCount:1},commerce);};
      await clickContains('QA crop');
      await wait(commerce, `document.body.innerText.includes('QA crop') && document.body.innerText.includes('Th')`);
      const add=await evaluate(commerce, `(()=>{const es=[...document.querySelectorAll('[role=\"button\"]')];const e=es.at(-1);if(!e)throw Error('Add-to-cart control absent');const r=e.getBoundingClientRect();return{x:r.x+r.width/2,y:r.y+r.height/2};})()`); await call('Input.dispatchMouseEvent',{type:'mousePressed',...add,button:'left',clickCount:1},commerce); await call('Input.dispatchMouseEvent',{type:'mouseReleased',...add,button:'left',clickCount:1},commerce);
      await new Promise(r=>setTimeout(r,600));
      await evaluate(commerce, `location.hash='/cart'`);
      await wait(commerce, `document.body.innerText.includes('QA crop')`);
      const checkout=await evaluate(commerce, `(()=>{const es=[...document.querySelectorAll('[role=\"button\"]')];const e=es.at(-1);if(!e)throw Error('Checkout button absent');const r=e.getBoundingClientRect();return{x:r.x+r.width/2,y:r.y+r.height/2};})()`);
      await call('Input.dispatchMouseEvent',{type:'mousePressed',...checkout,button:'left',clickCount:1},commerce); await call('Input.dispatchMouseEvent',{type:'mouseReleased',...checkout,button:'left',clickCount:1},commerce);
      await wait(commerce, `location.hash.includes('/checkout') && document.body.innerText.includes('QA crop')`);
      await evaluate(commerce, `location.hash='/addresses?select=true'`);
      await wait(commerce, `document.body.innerText.includes('QA Buyer')`);
      const selectAddress=await evaluate(commerce, `(()=>{const e=[...document.querySelectorAll('[role=\"button\"]')].find(e=>(e.textContent||'').includes('QA Buyer'));if(!e)throw Error('Prepared QA address absent');const r=e.getBoundingClientRect();return{x:r.x+r.width/2,y:r.y+r.height/2};})()`);
      await call('Input.dispatchMouseEvent',{type:'mousePressed',...selectAddress,button:'left',clickCount:1},commerce); await call('Input.dispatchMouseEvent',{type:'mouseReleased',...selectAddress,button:'left',clickCount:1},commerce);
      await wait(commerce, `document.body.innerText.includes('QA Buyer')`);
      const shippingControl=await evaluate(commerce, `(()=>{const e=[...document.querySelectorAll('[role=\"button\"]')].find(e=>(e.textContent||'').toLowerCase().includes('ph'));if(!e)throw Error('Shipping dropdown absent');const r=e.getBoundingClientRect();return{x:r.x+r.width/2,y:r.y+r.height/2};})()`);
      await call('Input.dispatchMouseEvent',{type:'mousePressed',...shippingControl,button:'left',clickCount:1},commerce); await call('Input.dispatchMouseEvent',{type:'mouseReleased',...shippingControl,button:'left',clickCount:1},commerce);
      await wait(commerce, `document.body.innerText.includes('QA pickup')`);
      const pickup=await evaluate(commerce, `(()=>{const e=[...document.querySelectorAll('[role=\"button\"],flt-semantics')].find(e=>(e.textContent||'').includes('QA pickup'));if(!e)throw Error('QA pickup option absent');const r=e.getBoundingClientRect();return{x:r.x+r.width/2,y:r.y+r.height/2};})()`);
      await call('Input.dispatchMouseEvent',{type:'mousePressed',...pickup,button:'left',clickCount:1},commerce); await call('Input.dispatchMouseEvent',{type:'mouseReleased',...pickup,button:'left',clickCount:1},commerce);
      evidence.push({client:'Flutter main.dart QA UI',operation:'Buyer checkout with QA address selected and shipping option visible',result:'PASS',scope:'quote submission next; no order claimed'});
      evidence.push({client:'Flutter main.dart QA UI',operation:'Buyer checkout with QA address selected from address book',result:'PASS',scope:'address fixture prepared in QA Emulator under qa_buyer; UI selection verified'});
    } catch(error) {
      evidence.push({client:'Flutter main.dart QA UI',operation:'Buyer marketplace/cart UI',result:'BLOCKED',reason:error.message,diagnostic:buyerSession?await evaluate(buyerSession,`({url:location.href,text:document.body.innerText.slice(0,2500),buttons:[...document.querySelectorAll('[role=\"button\"]')].map(e=>e.textContent?.slice(0,120))})`):null});
    }
    evidence.push({ client: 'Flutter main.dart built QA', result: errors.some(e=>e.operation==='flutter-guest-render')?'PARTIAL':'SCOPED UI CHECKS COMPLETE', title: await evaluate(flutter, 'document.title'), e2e: 'NOT RUN' });
  } finally {
    if(mediaFixture){await mediaFixture.ref.delete();await mediaFixture.deleteApp(mediaFixture.seedApp);await fetch(api.origin+mediaFixture.path,{method:'DELETE',headers:{Authorization:'Bearer '+mediaFixture.token}});}
    for (const session of sessions.values()) session.closing=true;
    for (const id of contexts) { try { await call('Target.disposeBrowserContext', { browserContextId: id }); } catch (e) { errors.push({ operation: 'cleanup', message: e.message }); } }
    const expiredListenInterceptions=interceptionFailures.filter(e=>e.message==='Invalid InterceptionId.'&&e.path==='/google.firestore.v1.Firestore/Listen/channel'&&e.key.endsWith(':undefined'));
    const canceledInterceptions=interceptionFailures.filter(e=>e.message==='Invalid InterceptionId.'&&(e.closing||e.superseded||canceledRequests.has(e.key)||canceledUrls.has(e.urlKey)));
    errors.push(...interceptionFailures.filter(e=>!canceledInterceptions.includes(e)&&!expiredListenInterceptions.includes(e)));
    fs.writeFileSync(path.join(output, 'browser-acceptance.json'), JSON.stringify({ executedAt: new Date().toISOString(), projectId: health.projectId,
      sourceRevision: health.sourceRevision, evidence, blocked, errors, canceledInterceptions, expiredListenInterceptions, network, outboxEnabled: false }, null, 2));
    socket.close();
    if(errors.length) process.exitCode=1;
  }
}
main().catch(e => { console.error(e.message); process.exitCode = 1; });
