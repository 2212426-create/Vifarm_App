'use strict';
// Inspect the newly built official Flutter artifact in an isolated Chrome
// context. Serve build files through CDP interception at the canonical origin;
// leave the user's existing dev server/session untouched. No signed-in account.
const fs = require('node:fs');
const path = require('node:path');
const root = path.resolve(__dirname, '../..');
const build = path.join(root, 'apps/mobile-flutter/build/web');
const output = path.join(root, '.tooling/e2e-current');
const port = Number(process.argv[2] || 52549);
const mime = { '.html': 'text/html', '.js': 'application/javascript', '.json': 'application/json', '.wasm': 'application/wasm', '.png': 'image/png', '.woff2': 'font/woff2', '.ttf': 'font/ttf' };

async function main() {
  const version = await (await fetch(`http://127.0.0.1:${port}/json/version`)).json();
  const socket = new WebSocket(version.webSocketDebuggerUrl);
  await new Promise((resolve, reject) => { socket.onopen = resolve; socket.onerror = reject; });
  let nextId = 0, session, context;
  const pending = new Map(), network = [], errors = [], blocked = [];
  const send = (method, params = {}, sessionId) => new Promise((resolve, reject) => {
    const id = ++nextId;
    pending.set(id, { resolve, reject });
    socket.send(JSON.stringify({ id, method, params, ...(sessionId ? { sessionId } : {}) }));
  });
  socket.onmessage = async ({ data }) => {
    const message = JSON.parse(data);
    if (message.id) {
      const task = pending.get(message.id); pending.delete(message.id);
      if (message.error) task?.reject(new Error(JSON.stringify(message.error)));
      else task?.resolve(message.result);
      return;
    }
    if (message.sessionId !== session) return;
    const p = message.params;
    if (message.method === 'Fetch.requestPaused') {
      const url = new URL(p.request.url);
      const isWrite = ['PUT', 'PATCH', 'DELETE'].includes(p.request.method) ||
        /documents:(commit|batchWrite)|Firestore\/Write\/|accounts:(signUp|signIn)/i.test(url.pathname) ||
        (url.origin === 'http://127.0.0.1:8081' && p.request.method === 'POST');
      try {
        if (isWrite) {
          blocked.push({ method: p.request.method, host: url.host, path: '[write-endpoint]' });
          await send('Fetch.failRequest', { requestId: p.requestId, errorReason: 'BlockedByClient' }, session);
        } else if (url.origin === 'http://127.0.0.1:8082') {
          const file = path.resolve(build, '.' + decodeURIComponent(url.pathname === '/' ? '/index.html' : url.pathname));
          if (!file.startsWith(build + path.sep) || !fs.existsSync(file) || !fs.statSync(file).isFile()) {
            await send('Fetch.fulfillRequest', { requestId: p.requestId, responseCode: 404, body: '' }, session);
          } else {
            await send('Fetch.fulfillRequest', { requestId: p.requestId, responseCode: 200,
              responseHeaders: [{ name: 'Content-Type', value: mime[path.extname(file)] || 'application/octet-stream' }],
              body: fs.readFileSync(file).toString('base64') }, session);
          }
        } else await send('Fetch.continueRequest', { requestId: p.requestId }, session);
      } catch (e) { errors.push({ operation: 'intercept', message: e.message }); }
    }
    if (message.method === 'Network.responseReceived') {
      const u = new URL(p.response.url);
      network.push({ host: u.host, path: u.host === 'res.cloudinary.com' ? u.pathname : '[redacted]', status: p.response.status });
    }
    if (message.method === 'Runtime.exceptionThrown') errors.push({ operation: 'runtime', message: p.exceptionDetails.text });
  };
  try {
    ({ browserContextId: context } = await send('Target.createBrowserContext'));
    const { targetId } = await send('Target.createTarget', { url: 'about:blank', browserContextId: context });
    ({ sessionId: session } = await send('Target.attachToTarget', { targetId, flatten: true }));
    await send('Network.enable', {}, session);
    await send('Runtime.enable', {}, session);
    await send('Page.enable', {}, session);
    await send('Fetch.enable', { patterns: [{ urlPattern: '*' }] }, session);
    await send('Emulation.setFocusEmulationEnabled', { enabled: true }, session);
    await send('Page.setWebLifecycleState', { state: 'active' }, session);
    await send('Page.bringToFront', {}, session);
    await send('Page.navigate', { url: 'http://127.0.0.1:8082/#/home' }, session);
    for (let i = 0; i < 25; i++) {
      await new Promise(resolve => setTimeout(resolve, 1000));
      if (i % 5 === 4) process.stdout.write(`Chrome artifact smoke: ${i + 1}s, responses=${network.length}\n`);
    }
    const stateExpression = `JSON.stringify({origin:location.origin,title:document.title,width:innerWidth,height:innerHeight,visibility:document.visibilityState,videos:(function walk(node){return [...node.querySelectorAll('video')].concat([...node.querySelectorAll('*')].filter(x=>x.shadowRoot).flatMap(x=>walk(x.shadowRoot)))})(document).map(v=>({source:new URL(v.currentSrc||v.src,location.href).pathname,readyState:v.readyState,paused:v.paused,muted:v.muted,time:v.currentTime,error:v.error?{code:v.error.code}:null}))})`;
    const state = await send('Runtime.evaluate', { expression: stateExpression, returnByValue: true }, session);
    fs.mkdirSync(output, { recursive: true });
    const screenshot = await send('Page.captureScreenshot', { format: 'png' }, session);
    fs.writeFileSync(path.join(output, 'after-public-smoke.png'), Buffer.from(screenshot.data, 'base64'));
    const initial = JSON.parse(state.result.value);
    // Flutter's shell caps content at 600 logical pixels. CDP input coordinates
    // are CSS pixels; screenshots may be scaled by the host's display factor.
    const x = initial.width / 2 + Math.min(initial.width, 600) / 2 - 41;
    const y = initial.height - 146;
    for (const type of ['mousePressed', 'mouseReleased']) {
      await send('Input.dispatchMouseEvent', { type, x, y, button: 'left', clickCount: 1 }, session);
    }
    await new Promise(resolve => setTimeout(resolve, 1000));
    const sound = await send('Runtime.evaluate', { expression: stateExpression, returnByValue: true }, session);
    await send('Input.dispatchMouseEvent', { type: 'mouseWheel', x: initial.width / 2, y: initial.height / 2, deltaX: 0, deltaY: 800 }, session);
    await new Promise(resolve => setTimeout(resolve, 1800));
    const swipe = await send('Runtime.evaluate', { expression: stateExpression, returnByValue: true }, session);
    const report = { artifact: 'apps/mobile-flutter/build/web', canonicalOrigin: 'http://127.0.0.1:8082', cdpArtifactInterception: true,
      isolatedGuestContext: true, writesBlocked: true, state: initial,
      interactions: { sound: JSON.parse(sound.result.value), swipe: JSON.parse(swipe.result.value) }, network, errors, blocked };
    fs.writeFileSync(path.join(output, 'after-public-smoke.json'), JSON.stringify(report, null, 2));
    console.log(JSON.stringify({ state: report.state, responses: network.length, errors, blocked }, null, 2));
    if (report.state.visibility !== 'visible' || !report.state.videos.some(v => !v.paused && v.time > 0 && !v.error)) {
      throw new Error('Public playback smoke did not observe a playing video; see the report and screenshot.');
    }
    if (!report.interactions.sound.videos.some(v => !v.paused && !v.muted && !v.error)) {
      throw new Error('Sound gesture did not restore audible playback.');
    }
    const originalSource = report.state.videos.find(v => !v.paused)?.source;
    if (!report.interactions.swipe.videos.some(v => !v.paused && v.source !== originalSource && !v.error)) {
      throw new Error('Swipe did not advance to a different playing video.');
    }
  } finally {
    if (context) await send('Target.disposeBrowserContext', { browserContextId: context });
    socket.close();
  }
}
main().catch(error => { console.error(error.message); process.exitCode = 1; });
