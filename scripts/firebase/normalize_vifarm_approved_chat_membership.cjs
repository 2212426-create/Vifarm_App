'use strict';
// Explicitly approved incident only. Default is read-only. No message, Inbox,
// lease, account_access, presence, Rules or other membership writes.
const fs = require('node:fs');
const path = require('node:path');
const load = require('node:module').createRequire(path.resolve(__dirname, '../../services/application-api/package.json'));
const { initializeApp, applicationDefault, deleteApp } = load('firebase-admin/app');
const { getFirestore } = load('firebase-admin/firestore');
const { getAuth } = load('firebase-admin/auth');
const { digest, active } = load('./src/domain.cjs');
const project = 'mytiktokclone-f9789';
const first = 'n0tpxji7SQb6Bq6Lla3LyGAnO9N2', second = 'occwZFk0lCSeTt2EjHOOrG8E4vG2';
const room = `${first}_${second}`, memberPath = `ChatMembers/${room}`;
const epoch = 'f4a97e7df482dd2c7418104f89571d34';
const before = { first, second };
const after = { first, second, verified: true, schemaVersion: 2, active: false, securityEpoch: epoch, expiresAtMs: 0 };
const expectedTranscript = '96d80fae2510fdb81ae0fe4ecb3765b54b30cea96fc28a6d4ada948ce8ac70c7';
const previews = [
  [`ChatList/${first}/${second}`, '99fae2b022379c248d651ea979eeecf08826620f696010f19091e7a8d3f6ccc1'],
  [`ChatList/${second}/${first}`, '092abf5f3710d39bd014f58e8f19232753dc7c1b793ae1cebe17469d10fe7405'],
];
const folder = path.resolve(__dirname, '../../.tooling/chrome-acceptance/chat-approved-normalization');
const receiptPath = path.join(folder, 'receipt.json');
let phase = 'arguments', databaseWriteAttempts = 0;
const check = (ok, code) => { if (!ok) throw Object.assign(Error(code), { code }); };
const save = record => {
  const temporary = `${receiptPath}.${process.pid}.tmp`;
  fs.writeFileSync(temporary, JSON.stringify(record, null, 2), { flag: 'wx', mode: 0o600 });
  fs.renameSync(temporary, receiptPath);
};
async function main() {
  check(process.argv[2] === project, 'project-guard');
  const apply = process.argv.includes('--apply-approved'), rollback = process.argv.includes('--rollback-approved');
  check(!(apply && rollback), 'mode-guard');
  for (const name of ['FIRESTORE_EMULATOR_HOST', 'FIREBASE_DATABASE_EMULATOR_HOST', 'FIREBASE_AUTH_EMULATOR_HOST']) check(!process.env[name], 'emulator-guard');
  fs.mkdirSync(folder, { recursive: true });
  phase = 'credentials';
  const credential = applicationDefault();
  const token = await credential.getAccessToken();
  const app = initializeApp({ projectId: project, credential }, 'approved-single-chat-normalization');
  try {
    const db = getFirestore(app), auth = getAuth(app);
    async function request(relative, options = {}) {
      const allowedReads = [memberPath, 'security_controls', `Chats/${room}`, ...previews.map(p => p[0])];
      check(allowedReads.includes(relative), 'path-guard');
      const method = options.method ?? 'GET';
      check(method === 'GET' || (method === 'PUT' && relative === memberPath && (apply || rollback) && options.etag), 'write-scope-guard');
      const url = new URL(`https://${project}-default-rtdb.firebaseio.com/${relative}.json`);
      if (relative === `Chats/${room}`) { url.searchParams.set('orderBy', JSON.stringify('$key')); url.searchParams.set('limitToFirst', '201'); }
      const headers = { Authorization: `Bearer ${token.access_token}` };
      // RTDB REST rejects ETag requests on filtered queries (orderBy/limit).
      // Only the exact membership needs an ETag for conditional PUT/rollback.
      if (relative === memberPath) headers['X-Firebase-ETag'] = 'true';
      if (method === 'PUT') { headers['If-Match'] = options.etag; headers['Content-Type'] = 'application/json'; databaseWriteAttempts++; }
      const r = await fetch(url, { method, headers, ...(method === 'PUT' ? { body: JSON.stringify(options.value) } : {}), redirect: 'error', signal: AbortSignal.timeout(12000) });
      const value = await r.json().catch(() => null);
      if (!r.ok) {
        const message = typeof value?.error === 'string' ? value.error.replace(/Bearer\s+\S+|eyJ[A-Za-z0-9_.-]{30,}/g, '[redacted]').slice(0, 240) : undefined;
        throw Object.assign(Error('Scoped RTDB request failed'), { code: r.status === 412 ? 'concurrent-membership-change-412' : `rtdb-http-${r.status}`, httpStatus: r.status, readScope: relative === `Chats/${room}` ? 'transcript' : relative === memberPath ? 'membership' : 'controls-or-inbox', apiMessage: message });
      }
      return { value, etag: r.headers.get('etag') };
    }
    const prior = fs.existsSync(receiptPath) ? JSON.parse(fs.readFileSync(receiptPath, 'utf8')) : null;
    if (prior) check(prior.projectId === project && prior.path === memberPath && prior.beforeHash === digest(before) && prior.afterHash === digest(after), 'receipt-drift');
    if (!rollback) check(prior?.status !== 'ROLLED_BACK_VERIFIED', 'reapply-after-rollback-requires-review');
    phase = 'accounts-controls';
    for (const uid of [first, second]) {
      const [doc, user] = await Promise.all([db.doc(`users/${uid}`).get(), auth.getUser(uid)]);
      check(doc.exists && active(doc.data()) && !user.disabled, 'inactive-account');
    }
    const controls = (await request('security_controls')).value;
    check(controls?.chatMembershipReady === true && controls.chatSecurityEpoch === epoch, 'security-controls-drift');
    phase = 'membership-preimage';
    const current = await request(memberPath);
    check(current.etag && current.value?.first === first && current.value?.second === second && [first, second].sort().join('_') === room, 'membership-pair-etag-guard');
    const canonical = current.value.verified === true && current.value.schemaVersion === 2 && current.value.securityEpoch === epoch && typeof current.value.active === 'boolean' && Number.isSafeInteger(current.value.expiresAtMs) && current.value.expiresAtMs >= 0;
    if (rollback) {
      check(prior?.projectId === project && prior.path === memberPath && prior.beforeHash === digest(before) && prior.afterHash === digest(after), 'rollback-receipt-guard');
      if (digest(current.value) === digest(before)) { console.log(JSON.stringify({ status: 'ALREADY_ROLLED_BACK', databaseWriteAttempts: 0 })); return; }
      check(digest(current.value) === digest(after) && current.etag === prior.appliedEtag, 'rollback-membership-or-session-drift');
      phase = 'conditional-rollback';
      const result = await request(memberPath, { method: 'PUT', etag: current.etag, value: before });
      check(digest(result.value) === digest(before), 'rollback-response-mismatch');
      const verified = await request(memberPath);
      check(digest(verified.value) === digest(before), 'rollback-after-read-drift');
      save({ ...prior, status: 'ROLLED_BACK_VERIFIED', rollbackAt: new Date().toISOString() });
      console.log(JSON.stringify({ status: 'ROLLED_BACK_VERIFIED', path: memberPath, databaseWriteAttempts })); return;
    }
    // An ordinary session may already have renewed this canonical room. Never
    // reset it to the inactive proposal or replay a completed migration.
    if (canonical) {
      check(prior?.projectId === project && prior.path === memberPath && prior.beforeHash === digest(before) && prior.afterHash === digest(after) && ['WRITE_ATTEMPTED', 'APPLIED_VERIFIED', 'APPLIED_POSTCHECK_DRIFT'].includes(prior.status), 'unexpected-canonical-membership-review-required');
      console.log(JSON.stringify({ status: 'ALREADY_CANONICAL_NO_WRITE', path: memberPath, active: current.value.active, databaseWriteAttempts: 0 })); return;
    }
    check(digest(current.value) === digest(before), 'membership-preimage-drift');
    async function proof() {
      const controlsNow = (await request('security_controls')).value;
      check(controlsNow?.chatMembershipReady === true && controlsNow.chatSecurityEpoch === epoch, 'security-controls-drift');
      const transcript = (await request(`Chats/${room}`)).value ?? {};
      const rows = Object.entries(transcript).sort(([a], [b]) => a.localeCompare(b));
      check(rows.length === 3 && rows.every(([, m]) => m && m.senderId !== m.receiverId && [first, second].includes(m.senderId) && [first, second].includes(m.receiverId)) && digest(rows) === expectedTranscript, 'transcript-proof-drift');
      for (const [location, hash] of previews) check(digest((await request(location)).value) === hash, 'inbox-proof-drift');
    }
    phase = 'transcript-inbox-proof';
    await proof();
    const fresh = await request(memberPath);
    check(fresh.etag === current.etag && digest(fresh.value) === digest(before), 'membership-prewrite-drift');
    const record = { projectId: project, path: memberPath, before, after, beforeHash: digest(before), afterHash: digest(after), beforeEtag: fresh.etag, checkedAt: new Date().toISOString(), transcriptHash: expectedTranscript, inbox: previews, status: 'PREFLIGHT_PASS' };
    if (!apply) { fs.writeFileSync(path.join(folder, 'preflight.json'), JSON.stringify(record, null, 2)); console.log(JSON.stringify({ status: 'PREFLIGHT_PASS', path: memberPath, databaseWriteAttempts: 0 })); return; }
    // Durable preimage exists before the sole conditional write. On lost ACK,
    // re-read first; never automatically resend PUT.
    save({ ...record, status: 'WRITE_ATTEMPTED' });
    phase = 'conditional-membership-put';
    const result = await request(memberPath, { method: 'PUT', etag: fresh.etag, value: after });
    check(digest(result.value) === digest(after), 'apply-response-mismatch');
    save({ ...record, status: 'APPLIED_POSTCHECK_DRIFT', appliedEtag: result.etag, appliedAt: new Date().toISOString() });
    phase = 'after-write-verification';
    const verified = await request(memberPath);
    check(digest(verified.value) === digest(after) && verified.etag, 'membership-postwrite-drift');
    await proof();
    save({ ...record, status: 'APPLIED_VERIFIED', appliedEtag: verified.etag, appliedAt: new Date().toISOString(), messageWrites: 0, inboxWrites: 0, leaseWrites: 0 });
    console.log(JSON.stringify({ status: 'APPLIED_VERIFIED', path: memberPath, active: false, expiresAtMs: 0, databaseWriteAttempts, messageWrites: 0, inboxWrites: 0, leaseWrites: 0 }));
  } finally { await deleteApp(app); }
}
main().catch(error => {
  fs.mkdirSync(folder, { recursive: true });
  const result = { status: 'STOPPED', phase, code: String(error.code ?? error.cause?.code ?? error.name ?? 'unavailable'), httpStatus: error.httpStatus, readScope: error.readScope, apiMessage: error.apiMessage, databaseWriteAttempts };
  fs.writeFileSync(path.join(folder, 'last-error.json'), JSON.stringify(result, null, 2));
  console.error(JSON.stringify(result)); process.exitCode = 1;
});
