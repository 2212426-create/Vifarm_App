'use strict';
const fs = require('node:fs');
const path = require('node:path');
const assert = require('node:assert/strict');

module.exports = async function run({ apiBase, approveProduct, snapshot, output }) {
  const health = await (await fetch(apiBase + '/health')).json();
  assert.equal(health.projectId, 'demo-vifarm-recovery');
  assert.equal(health.qaOnly, true);
  const outboxEnabled = health.outboxEnabled === true;
  const build = path.resolve(__dirname, '../../apps/mobile-flutter/build/qa-web');
  const adminBuild = path.resolve(__dirname, '../../apps/admin-web/dist-qa');
  assert.ok(fs.existsSync(path.join(build, 'main.dart.js')), 'Build QA entrypoint first');
  const version = await (await fetch(`http://127.0.0.1:${process.env.VIFARM_QA_CDP_PORT || 52549}/json/version`)).json();
  const socket = new WebSocket(version.webSocketDebuggerUrl);
  await new Promise((resolve, reject) => { socket.onopen = resolve; socket.onerror = reject; });
  const requestPatterns = ['http://127.0.0.1:8082/*', 'http://127.0.0.1:3000/*', 'http://127.0.0.1:8081/*', `${new URL(apiBase).origin}/*`, 'http://127.0.0.1:9097/*', '*://*.googleapis.com/*', '*://*.firebaseio.com/*', '*://res.cloudinary.com/*'].map(urlPattern => ({urlPattern}));
  let nextId = 0, checkoutDelivery, lastQuote;
  const pending = new Map(), sessions = new Map(), contexts = [], results = [], errors = [], diagnostics = [], requests = [], blockedRequests = new Set(), blockedUrls = new Set(), cancelledRequests = new Set(), expectedNetwork = [], networkUrls = new Map();
  const send = (method, params = {}, sessionId) => new Promise((resolve, reject) => {
    const id = ++nextId;
    const timer = setTimeout(() => { pending.delete(id); reject(new Error(`CDP timeout: ${method}`)); }, 120000);
    pending.set(id, { resolve: value => { clearTimeout(timer); resolve(value); }, reject: error => { clearTimeout(timer); reject(error); } });
    socket.send(JSON.stringify({ id, method, params, ...(sessionId ? { sessionId } : {}) }));
  });
  socket.onmessage = async ({ data }) => {
    const m = JSON.parse(data);
    if (m.id) {
      const p = pending.get(m.id); pending.delete(m.id);
      if (m.error) p?.reject(new Error(JSON.stringify(m.error))); else p?.resolve(m.result);
      return;
    }
    if (!sessions.has(m.sessionId)) return;
    if (m.method === 'Runtime.consoleAPICalled') {
      const text = (m.params.args || []).map(a => a.value ?? '').join(' ');
      if (/AUTH|SYSQA|permission|error/i.test(text)) diagnostics.push(text.replace(/Bearer\s+\S+/g, 'Bearer [redacted]').slice(0, 350));
    }
    if (m.method === 'Network.requestWillBeSent') {
      const u = new URL(m.params.request.url); networkUrls.set(`${m.sessionId}:${m.params.requestId}`, u.origin + u.pathname);
    }
    if (m.method === 'Network.loadingFailed') {
      const key = `${m.sessionId}:${m.params.requestId}`;
      if (m.params.errorText === 'net::ERR_ABORTED') cancelledRequests.add(key);
      else if (blockedRequests.has(key) || blockedUrls.has(`${m.sessionId}:${networkUrls.get(key)}`)) expectedNetwork.push({ operation: 'qa-policy-block', reason: m.params.errorText });
      else errors.push({ operation: 'browser-network', reason: m.params.errorText, url: networkUrls.get(key), cors: m.params.corsErrorStatus?.corsError });
    }
    if (m.method !== 'Fetch.requestPaused') return;
    const p = m.params, u = new URL(p.request.url);
    if (u.hostname === '127.0.0.1' && u.port !== '8082') requests.push({ host: u.host, method: p.request.method, path: u.pathname });
    try {
      if (['http://127.0.0.1:8082', 'http://127.0.0.1:3000'].includes(u.origin)) {
        const staticRoot = u.port === '3000' ? adminBuild : build;
        const file = path.resolve(staticRoot, '.' + decodeURIComponent(u.pathname === '/' ? '/index.html' : u.pathname));
        const exists = file.startsWith(staticRoot + path.sep) && fs.existsSync(file) && fs.statSync(file).isFile();
        const mime = { '.html': 'text/html', '.js': 'application/javascript', '.json': 'application/json', '.wasm': 'application/wasm', '.png': 'image/png', '.ttf': 'font/ttf', '.css': 'text/css', '.svg': 'image/svg+xml', '.ico': 'image/x-icon' };
        await send('Fetch.fulfillRequest', { requestId: p.requestId, responseCode: exists ? 200 : 404,
          responseHeaders: [{ name: 'Content-Type', value: mime[path.extname(file)] || 'application/octet-stream' }],
          body: exists ? fs.readFileSync(file).toString('base64') : '' }, m.sessionId);
      } else if (u.origin === 'http://127.0.0.1:8081' || u.origin === new URL(apiBase).origin || u.origin === 'http://127.0.0.1:9097') {
        // The browser keeps the canonical API URL; only this isolated QA
        // context redirects it to the verified demo-only API. No production
        // request or emulator token is forwarded to the real 8081 process.
        const headers = { ...p.request.headers }; delete headers.Host; delete headers['Content-Length'];
        const destination = u.port === '9097' ? u.origin : apiBase;
        const response = await fetch(destination + u.pathname + u.search, { method: p.request.method, headers,
          ...(p.request.postData ? { body: p.request.postData } : {}) });
        requests.push({ actor: sessions.get(m.sessionId), host: u.host, path: u.pathname, method: p.request.method, status: response.status });
        const responseBytes = Buffer.from(await response.arrayBuffer());
        if ((u.port === '8081' || u.origin === new URL(apiBase).origin) && response.status === 200 && p.request.method === 'POST') {
          if (u.pathname === '/v1/checkout/quote') lastQuote = JSON.parse(responseBytes.toString());
          if (u.pathname === '/v1/checkout') checkoutDelivery = {headers, body:p.request.postData, response:JSON.parse(responseBytes.toString())};
        }
        await send('Fetch.fulfillRequest', { requestId: p.requestId, responseCode: response.status,
          responseHeaders: [...response.headers].filter(([name]) => !['content-encoding', 'content-length', 'transfer-encoding'].includes(name)).map(([name, value]) => ({ name, value })),
          body: responseBytes.toString('base64') }, m.sessionId);
      } else if ((u.hostname.endsWith('googleapis.com') && !u.hostname.endsWith('fonts.googleapis.com')) ||
          u.hostname.endsWith('firebaseio.com') || u.hostname === 'res.cloudinary.com') {
        blockedRequests.add(`${m.sessionId}:${p.networkId}`);
        blockedUrls.add(`${m.sessionId}:${u.origin}${u.pathname}`);
        requests.push({ host: u.host, path: u.pathname, blocked: true });
        await send('Fetch.failRequest', { requestId: p.requestId, errorReason: 'BlockedByClient' }, m.sessionId);
      } else await send('Fetch.continueRequest', { requestId: p.requestId }, m.sessionId);
    } catch (e) {
      await new Promise(resolve => setTimeout(resolve, 100));
      const cancelled = cancelledRequests.has(`${m.sessionId}:${p.networkId}`);
      if (cancelled && /Invalid InterceptionId|Invalid interceptionId|No resource with given identifier/.test(e.message))
        expectedNetwork.push({ operation: 'cancelled-interception' });
      else errors.push({ operation: 'qa-intercept', name: e.name, message: e.message.slice(0, 200), host: u.host, path: u.pathname });
    }
  };
  const pause = ms => new Promise(resolve => setTimeout(resolve, ms));
  const evaluate = async (session, expression) => {
    const r = await send('Runtime.evaluate', { expression, awaitPromise: true, returnByValue: true }, session);
    if (r.exceptionDetails) throw new Error(r.exceptionDetails.exception?.description || r.exceptionDetails.text);
    return r.result.value;
  };
  const waitReady = async session => {
    for (let i = 0; i < 100; i++) {
      if (await evaluate(session, 'typeof window.vifarmQA === "function"')) return;
      await pause(200);
    }
    throw new Error('QA Flutter bridge did not initialize');
  };
  const call = async (session, name, args = {}, expectError = false) => {
    const firstRequest = requests.length;
    const json = await evaluate(session, `window.vifarmQA(${JSON.stringify(name)},${JSON.stringify(JSON.stringify(args))})`);
    const value = JSON.parse(json);
    if (expectError) {
      assert.ok(value.error, 'Expected authorization rejection');
      assert.ok(requests.slice(firstRequest).some(r => r.actor === sessions.get(session) && r.status === 403), 'Authorization rejection must be HTTP 403, not a transport failure');
    }
    else if (value.error) throw new Error(`${name}: ${value.message || value.error}`);
    results.push({ actor: sessions.get(session), command: name, result: expectError ? 'DENIED-AS-EXPECTED' : 'PASS' });
    console.log(`QA ${sessions.get(session)} ${name}: ${expectError ? 'DENIED-AS-EXPECTED' : 'PASS'}`);
    return value;
  };
  const screenshot = async (session, name) => {
    await pause(1000);
    const image = await send('Page.captureScreenshot', { format: 'png' }, session);
    fs.writeFileSync(path.join(output, name + '.png'), Buffer.from(image.data, 'base64'));
  };
  const create = async role => {
    const { browserContextId } = await send('Target.createBrowserContext'); contexts.push(browserContextId);
    // Chrome 159 gates emulator loopback access per browsing context. Grant
    // only this disposable QA context; do not alter the user's permissions.
    await send('Browser.grantPermissions', { browserContextId, origin: 'http://127.0.0.1:8082',
      permissions: ['localNetworkAccess', 'loopbackNetwork'] });
    const { targetId } = await send('Target.createTarget', { browserContextId, url: 'about:blank' });
    const { sessionId } = await send('Target.attachToTarget', { targetId, flatten: true });
    sessions.set(sessionId, role);
    await send('Runtime.enable', {}, sessionId); await send('Page.enable', {}, sessionId);
    await send('Emulation.setDeviceMetricsOverride', {width:1440,height:1080,deviceScaleFactor:1,mobile:false}, sessionId);
    await send('Network.enable', {}, sessionId);
    await send('Fetch.enable', { patterns: requestPatterns }, sessionId);
    await send('Emulation.setFocusEmulationEnabled', { enabled: true }, sessionId);
    await send('Page.navigate', { url: 'http://127.0.0.1:8082/#/home' }, sessionId);
    await waitReady(sessionId);
    let login;
    for (let attempt = 0; attempt < 3; attempt++) {
      login = JSON.parse(await evaluate(sessionId, `window.vifarmQA('login',${JSON.stringify(JSON.stringify({ role }))})`));
      if (!login.error) break;
      if (!String(login.message).includes('UI session did not restore')) break;
      await pause(5000);
    }
    if (login.error) { await screenshot(sessionId, 'login-error-' + role); throw new Error(`login: ${login.message}`); }
    results.push({ actor: role, command: 'login', result: 'PASS' });
    return sessionId;
  };
  const waitFor = async (operation, predicate) => {
    for (let i = 0; i < 100; i++) { if (await predicate()) return; await pause(200); }
    throw new Error(`UI wait timed out: ${operation}`);
  };
  const flutterNodes = session => evaluate(session, `(() => {
    const all = []; const walk = root => { for (const e of root.querySelectorAll('*')) { all.push(e); if(e.shadowRoot) walk(e.shadowRoot); } }; walk(document);
    return all.filter(e => e.tagName === 'FLT-SEMANTICS' || e.hasAttribute('role')).map(e => {
      const r=e.getBoundingClientRect(); return {role:e.getAttribute('role'), text:e.getAttribute('aria-label') || e.innerText || '', x:r.x,y:r.y,width:r.width,height:r.height};
    }).filter(e => e.text && e.width && e.height);
  })()`);
  const clickFlutter = async (session, text) => {
    for (let i=0; i<4; i++) {
      const nodes = await flutterNodes(session);
      const node = nodes.filter(n => n.text.includes(text) && n.y >= 0 && n.y < 1000)
        .sort((a,b) => a.width*a.height - b.width*b.height)[0];
      if (node) {
        const x=node.x+Math.min(node.width/2,200), y=node.y+node.height/2;
        await send('Input.dispatchMouseEvent', {type:'mousePressed',x,y,button:'left',clickCount:1}, session);
        await send('Input.dispatchMouseEvent', {type:'mouseReleased',x,y,button:'left',clickCount:1}, session);
        await pause(400); return;
      }
      await send('Input.dispatchMouseEvent', {type:'mouseWheel',x:1100,y:650,deltaX:0,deltaY:350}, session); await pause(300);
    }
    fs.writeFileSync(path.join(output,'checkout-semantics.json'), JSON.stringify(await flutterNodes(session),null,2));
    throw new Error('Flutter control unavailable: '+text);
  };
  const checkoutUiPreview = async session => {
    await evaluate(session, `(() => { const walk = root => { for(const e of root.querySelectorAll('*')) { if(e.tagName === 'FLT-SEMANTICS-PLACEHOLDER') e.click(); if(e.shadowRoot) walk(e.shadowRoot); } }; walk(document); })()`);
    await pause(600);
    await clickFlutter(session, 'Chọn phương thức giao hàng');
    await clickFlutter(session, 'QA delivery');
    const at = requests.length;
    await clickFlutter(session, 'Kiểm tra tổng tiền');
    await waitFor('UI server quote', async () => requests.slice(at).some(r => r.path === '/v1/checkout/quote' && r.status === 200));
    await send('Input.dispatchMouseEvent', {type:'mouseWheel',x:1100,y:650,deltaX:0,deltaY:300}, session); await pause(300);
    fs.writeFileSync(path.join(output,'checkout-semantics.json'), JSON.stringify(await flutterNodes(session),null,2));
    await screenshot(session,'buyer-server-quote');
    const text = (await flutterNodes(session)).map(n => n.text).join(' ');
    assert.ok(text.includes('122.500'), 'UI displays canonical server total');
    results.push({actor:'buyer-ui',command:'select-delivery-request-quote',result:'PASS'});
    await clickFlutter(session, 'Đặt hàng (');
    await waitFor('UI order confirmed', async () => !!checkoutDelivery);
    results.push({actor:'buyer-ui',command:'confirm-checkout',result:'PASS'});
    const replay = await fetch(apiBase + '/v1/checkout', {method:'POST',headers:checkoutDelivery.headers,body:checkoutDelivery.body});
    assert.equal(replay.status,200);
    assert.deepEqual(await replay.json(), checkoutDelivery.response);
    results.push({actor:'buyer-api',command:'replay-exact-checkout-request',result:'PASS'});
    await screenshot(session,'buyer-order-confirmed');
    return {...checkoutDelivery.response,total:lastQuote.grandTotal,shippingFee:lastQuote.shippingFee};
  };
  const adminUi = async role => {
    assert.ok(fs.existsSync(path.join(adminBuild, 'index.html')), 'Build Admin QA first');
    const { browserContextId } = await send('Target.createBrowserContext'); contexts.push(browserContextId);
    await send('Browser.grantPermissions', { browserContextId, origin: 'http://127.0.0.1:3000',
      permissions: ['localNetworkAccess', 'loopbackNetwork'] });
    const { targetId } = await send('Target.createTarget', { browserContextId, url: 'about:blank' });
    const { sessionId } = await send('Target.attachToTarget', { targetId, flatten: true });
    sessions.set(sessionId, `admin-ui-${role}`);
    await send('Runtime.enable', {}, sessionId); await send('Page.enable', {}, sessionId);
    await send('Emulation.setDeviceMetricsOverride', {width:1440,height:1080,deviceScaleFactor:1,mobile:false}, sessionId);
    await send('Network.enable', {}, sessionId);
    await send('Fetch.enable', { patterns: requestPatterns }, sessionId);
    await send('Page.navigate', { url: 'http://127.0.0.1:3000/' }, sessionId);
    await waitFor('Admin QA form', () => evaluate(sessionId, `!!document.querySelector('[data-testid="emulator-login"]')`));
    await evaluate(sessionId, `(() => {
      const form = document.querySelector('[data-testid="emulator-login"]');
      const set = Object.getOwnPropertyDescriptor(HTMLInputElement.prototype, 'value').set;
      for (const [selector, value] of [['input[type=email]', 'qa-${role}@emulator.invalid'], ['input[type=password]', 'emulator-only-password']]) {
        const input = form.querySelector(selector); set.call(input, value); input.dispatchEvent(new Event('input', {bubbles:true}));
      }
    })()`);
    await evaluate(sessionId, `document.querySelector('[data-testid="emulator-login"]').requestSubmit()`);
    if (role !== 'admin') {
      await waitFor('Admin rejects regular user', () => evaluate(sessionId, `!document.querySelector('aside') && !!document.querySelector('input[type=email]') && document.body.innerText.includes('quyền truy cập')`));
      assert.ok(requests.some(r => r.actor === `admin-ui-${role}` && r.path === '/v1/admin/session' && r.status === 403));
      await screenshot(sessionId, 'admin-regular-user-denied');
      results.push({actor:'admin-ui', command:'regular-user-login', result:'DENIED-AS-EXPECTED'});
      return;
    }
    await waitFor('Admin dashboard', () => evaluate(sessionId, `!!document.querySelector('aside')`));
    assert.match(await evaluate(sessionId, 'document.title'), /^ViFarm Admin\b/);
    await screenshot(sessionId, 'admin-dashboard');
    results.push({actor:'admin-ui', command:'login-dashboard', result:'PASS'});
    // Navigate by the real sidebar buttons. Read-only visits only.
    const labels = ['Người dùng', 'Kiểm duyệt Gian hàng', 'Kiểm duyệt Sản phẩm', 'Kiểm duyệt Video', 'Báo cáo'];
    for (const [i, label] of labels.entries()) {
      assert.equal(await evaluate(sessionId, `(() => { const b = [...document.querySelectorAll('aside button')].find(b => b.innerText.trim() === ${JSON.stringify(label)}); if (!b) return false; b.click(); return true; })()`), true);
      await pause(800);
      if (i === 3) assert.ok(await evaluate(sessionId, `document.querySelector('main').innerText.includes('Firebase Emulator (demo-vifarm-recovery)')`));
      assert.ok(await evaluate(sessionId, `document.querySelector('main').innerText.length > 10`));
      await screenshot(sessionId, 'admin-page-' + i);
      results.push({actor:'admin-ui', command:'read-' + label, result:'PASS-SMOKE'});
    }
  };
  let before, after, productId, failure, completed = false;
  try {
    const seller = await create('seller');
    await call(seller, 'route', { path: '/seller/shipping' });
    await screenshot(seller, 'seller-unconfigured');
    await call(seller, 'shipping', { methods: [{ id: 'seller_delivery', name: 'QA delivery', fee: 22500 }], provinces: ['QA Province'], pickupAddress: '', conditions: 'QA only', preparationTime: 'QA one day', revision: 1 });
    await call(seller, 'route', { path: '/home' });
    await call(seller, 'route', { path: '/seller/shipping' });
    await screenshot(seller, 'seller-configured');
    ({ productId } = await call(seller, 'product')); await approveProduct(productId);
    before = await snapshot(productId);
    const buyer = await create('buyer');
    await call(buyer, 'cart', { productId });
    await call(buyer, 'route', { path: '/checkout' }); await screenshot(buyer, 'buyer-checkout');
    const order = await checkoutUiPreview(buyer);
    assert.equal(order.total, 122500); assert.equal(order.shippingFee, 22500);
    const orderId = order.orderIds[0];
    for (const status of ['confirmed', 'preparing', 'shipping', 'delivered']) await call(seller, 'orderStatus', { orderId, status });
    await call(buyer, 'orderStatus', { orderId, status: 'completed' });
    await call(buyer, 'social');
    await call(buyer, 'group', { create: true });
    await call(seller, 'group');
    await call(buyer, 'chat', { peer: 'qa_seller' }); await call(seller, 'chat', { peer: 'qa_buyer' });
    const inbox = await call(buyer, 'inbox'); assert.ok(inbox.direct >= 1 && inbox.groups >= 1);
    await call(buyer, 'route', { path: '/inbox' }); await screenshot(buyer, 'buyer-inbox');
    await pause(1500);
    const notifications = await call(seller, 'notifications');
    if (outboxEnabled) assert.ok(notifications.count >= 5);
    else results.push({actor:'seller-ui',command:'notifications-delivery',result:'NOT_RUN_OUTBOX_OFF'});
    await call(seller, 'notifications', { markRead: true });
    assert.equal((await call(seller, 'notifications')).unread, 0);
    await call(seller, 'route', { path: '/notifications' }); await screenshot(seller, 'seller-notifications');
    await send('Page.reload', { ignoreCache: true }, buyer); await waitReady(buyer);
    for (let i = 0; i < 50; i++) { if (JSON.parse(await evaluate(buyer, `window.vifarmQA('session','{}')`)).signedIn) break; await pause(100); }
    const persisted = await call(buyer, 'persistence'); assert.deepEqual(persisted, { saved: true, liked: true, following: true });
    assert.equal((await call(seller, 'persistence')).saved, false);
    await call(seller, 'admin', {}, true);
    const outsider = await create('outsider');
    await call(outsider, 'orderStatus', { orderId, status: 'cancelled' }, true);
    const admin = await create('admin'); assert.equal((await call(admin, 'admin')).role, 'admin');
    await call(buyer, 'logout'); assert.equal((await call(seller, 'session')).signedIn, true);
    await adminUi('seller');
    await adminUi('admin');
    after = await snapshot(productId);
    assert.equal(after.stock, before.stock - 2); assert.equal(after.orders, before.orders + 1); assert.equal(after.receipts, before.receipts + 1);
    assert.equal(after.likes, 1); assert.equal(after.comments, 1);
    assert.equal(after.following, 1); assert.equal(after.followers, 1); assert.equal(after.saved, 1);
    if (outboxEnabled) {
      assert.deepEqual(after.notificationActions, ['0','1','2','3','order']);
      assert.equal(after.notificationUnread, 0);
      assert.equal(after.pendingSocial + after.pendingOrders + after.pendingChat, 0);
    } else {
      results.push({actor:'qa-runtime',command:'notification-delivery',result:'BLOCKED_OUTBOX_OFF'});
    }
    assert.deepEqual(errors, []);
    completed = true;
  } catch (error) {
    failure = {name:error.name,message:error.message.slice(0,800)}; throw error;
  } finally {
    if (productId && !after) after = await snapshot(productId).catch(() => ({ unavailable: true }));
    fs.writeFileSync(path.join(output, 'browser-results.json'), JSON.stringify({ project: 'demo-vifarm-recovery',
      status: completed ? 'PASS' : 'FAIL', failure,
      boundary: 'Chrome: checkout and Admin UI gestures; other business commands use real Flutter repositories and Firebase SDK; not full F01-F33 UI acceptance',
      productionRequestsBlocked: true, before, after, results, errors, expectedNetwork, diagnostics, requests }, null, 2));
    for (const browserContextId of contexts) await send('Target.disposeBrowserContext', { browserContextId });
    socket.close();
  }
};
