// Real Chromium render against Auth/Firestore Emulators and the HTTP QA adapter.
const { spawn } = require('node:child_process');
const fs = require('node:fs');
const path = require('node:path');
const assert = require('node:assert/strict');
const pause = ms => new Promise(r => setTimeout(r, ms));
module.exports = async function capture(root) {
  const profile = path.join(root, '.tooling', 'chrome-outline-qa');
  const chrome = spawn('C:/Program Files/Google/Chrome/Application/chrome.exe', ['--headless=new', '--disable-gpu', '--no-first-run', '--no-default-browser-check', '--remote-debugging-port=9228', `--user-data-dir=${profile}`, '--window-size=1440,1100', 'about:blank'], { windowsHide: true, stdio: 'ignore' });
  let ws;
  try {
    let target;
    for (let i = 0; i < 50; i++) {
      try { target = (await (await fetch('http://127.0.0.1:9228/json/list', { signal: AbortSignal.timeout(1000) })).json()).find(t => t.type === 'page'); if (target) break; } catch {}
      await pause(200);
    }
    assert.ok(target, 'QA Chrome did not start');
    ws = new WebSocket(target.webSocketDebuggerUrl); await new Promise((r, reject) => { const timer = setTimeout(() => reject(Error('Chrome socket timeout')), 5000); ws.onopen = () => { clearTimeout(timer); r(); }; ws.onerror = reject; });
    let sequence = 0; const waiting = new Map();
    ws.onmessage = e => { const m = JSON.parse(e.data); const p = waiting.get(m.id); if (p) { waiting.delete(m.id); m.error ? p.reject(Error(m.error.message)) : p.resolve(m.result); } };
    const send = (method, params = {}) => new Promise((resolve, reject) => {
      const id = ++sequence;
      const timer = setTimeout(() => { waiting.delete(id); reject(Error(`Chrome command timeout: ${method}`)); }, 5000);
      waiting.set(id, { resolve: value => { clearTimeout(timer); resolve(value); }, reject: error => { clearTimeout(timer); reject(error); } });
      ws.send(JSON.stringify({ id, method, params }));
    });
    const evaluate = async expression => (await send('Runtime.evaluate', { expression, returnByValue: true, awaitPromise: true })).result.value;
    await send('Page.enable'); await send('Page.navigate', { url: 'http://127.0.0.1:8087' });
    for (let i = 0; i < 50; i++) { if (await evaluate("!!document.querySelector('[data-testid=emulator-login]')")) break; await pause(200); }
    assert.equal(await evaluate("!!document.querySelector('[data-testid=emulator-login]')"), true);
    const save = async name => { const result = await send('Page.captureScreenshot', { format: 'png', captureBeyondViewport: false }); fs.writeFileSync(path.join(root, 'docs/report-evidence', name), Buffer.from(result.data, 'base64')); };
    await save('admin-emulator-login.png');
    await evaluate(`(() => {
      const set = Object.getOwnPropertyDescriptor(HTMLInputElement.prototype, 'value').set;
      for (const [label, value] of [['QA email', 'admin@emulator.invalid'], ['QA password', 'emulator-only-password']]) {
        const input = document.querySelector('[aria-label="' + label + '"]'); set.call(input, value); input.dispatchEvent(new Event('input', { bubbles: true }));
      }
    })()`);
    await pause(200); await evaluate("document.querySelector('[data-testid=emulator-login]').requestSubmit()");
    let text = '';
    for (let i = 0; i < 60; i++) { text = await evaluate('document.body.innerText'); if (text.includes('UTC') && !text.includes('QA password')) break; await pause(200); }
    assert.ok(text.includes('UTC'), 'Dashboard did not load real emulator analytics');
    await save('admin-emulator-dashboard.png');
    fs.writeFileSync(path.join(root, 'docs/report-evidence/admin-browser.json'), JSON.stringify({ executedAt: new Date().toISOString(), environment: 'Chrome headless, real Firebase Auth/Firestore Emulators, QA compat API adapter; NOT production acceptance', checks: ['Email/password sign-in with seeded Auth Emulator admin', 'Server /v1/admin/session role check', 'Dashboard /v1/admin/analytics rendered UTC metrics'], screenshotFiles: ['admin-emulator-login.png', 'admin-emulator-dashboard.png'] }, null, 2));
    await send('Browser.close').catch(() => {});
  } finally { ws?.close(); chrome.kill(); }
};
