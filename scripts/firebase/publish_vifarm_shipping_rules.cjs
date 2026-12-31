'use strict';
// Fixed, explicitly approved shipping policy only. Never writes Firestore data,
// RTDB, IAM, indexes, billing, Outbox or media. No automatic HTTP write retries.
const fs = require('node:fs');
const path = require('node:path');
const crypto = require('node:crypto');
const load = require('node:module').createRequire(path.resolve(__dirname, '../../services/application-api/package.json'));
const { applicationDefault } = load('firebase-admin/app');
const project = 'mytiktokclone-f9789';
const baseRuleset = `projects/${project}/rulesets/64d1c281-bc86-4f9e-88ec-34e078cbc57a`;
const expectedHash = '69199addccffcbc2d4bf0d609bd6713f1330efb79004567ed6591857712538c1';
const expectedBaseHash = '632d18ea4bcf10797c6128cdb73056ad454b7e61af96b03b5548392d65f034b4';
const folder = path.resolve(__dirname, '../../.tooling/chrome-acceptance/shipping-policy-review');
const candidatePath = path.join(folder, 'firestore.shipping-only.candidate.rules');
const receiptPath = path.join(folder, 'deployment-receipt.json');
const releasePath = `projects/${project}/releases/cloud.firestore`;
const hash = value => crypto.createHash('sha256').update(value).digest('hex');
let phase = 'local-preflight', policyWriteAttempts = 0, readOnlyTestRequests = 0, credentialElapsedMs;
const save = value => fs.writeFileSync(receiptPath, JSON.stringify(value, null, 2));
const releaseUpdate = rulesetName => ({ release: { name: releasePath, rulesetName }, updateMask: 'rulesetName' });
async function main() {
  if (process.argv[2] !== project) throw Object.assign(Error('Expected project argument required'), { code: 'project-guard' });
  const apply = process.argv.includes('--apply-approved'), rollback = process.argv.includes('--rollback-approved');
  if (apply && rollback) throw Object.assign(Error('Choose one mode'), { code: 'mode-guard' });
  const source = fs.readFileSync(candidatePath, 'utf8');
  const meta = JSON.parse(fs.readFileSync(path.join(folder, 'review-metadata.json'), 'utf8'));
  const checks = JSON.parse(fs.readFileSync(path.join(folder, 'permission-results.json'), 'utf8'));
  if (hash(source) !== expectedHash || meta.candidateSha256 !== expectedHash || meta.baseRuleset !== baseRuleset || checks.results?.length !== 23 || !checks.results.every(r => r.status === 'PASS')) {
    throw Object.assign(Error('Approved artifact/checks changed'), { code: 'candidate-guard' });
  }
  const backup = fs.readFileSync(path.resolve(folder, '../four-core-deployed-firestore-policy.txt'), 'utf8');
  if (hash(backup) !== expectedBaseHash) throw Object.assign(Error('Baseline snapshot changed'), { code: 'backup-guard' });
  const storeMarker = '    match /stores/{storeId} {', productsMarker = '    match /products/{productId} {';
  const sourceText = source.replace(/\r\n/g, '\n'), baseText = backup.replace(/\r\n/g, '\n');
  if (!sourceText.includes(storeMarker) || !baseText.includes(storeMarker) || !sourceText.includes(productsMarker) || !baseText.includes(productsMarker) || sourceText.slice(0, sourceText.indexOf(storeMarker)) !== baseText.slice(0, baseText.indexOf(storeMarker)) || sourceText.slice(sourceText.indexOf(productsMarker)) !== baseText.slice(baseText.indexOf(productsMarker))) {
    throw Object.assign(Error('Change outside approved store block'), { code: 'scope-guard' });
  }
  phase = 'credentials';
  const credential = applicationDefault();
  const credentialStarted = Date.now();
  let credentialTimer;
  let token;
  try {
    token = await Promise.race([credential.getAccessToken(), new Promise((_, reject) => {
      credentialTimer = setTimeout(() => reject(Object.assign(Error('ADC acquisition exceeded 45 seconds'), { code: 'credential-timeout' })), 45000);
      credentialTimer.unref();
    })]);
  } finally {
    clearTimeout(credentialTimer);
    credentialElapsedMs = Date.now() - credentialStarted;
  }
  async function request(method, resource, body) {
    const sourceTest = method === 'POST' && resource === `projects/${project}:test`;
    if (!resource.startsWith(`projects/${project}/`) && !sourceTest) throw Object.assign(Error('Resource outside project'), { code: 'resource-guard' });
    if (sourceTest) readOnlyTestRequests++;
    else if (method !== 'GET') policyWriteAttempts++;
    const r = await fetch(`https://firebaserules.googleapis.com/v1/${resource}`, {
      method, headers: { Authorization: `Bearer ${token.access_token}`, 'Content-Type': 'application/json' },
      ...(body ? { body: JSON.stringify(body) } : {}), redirect: 'error', signal: AbortSignal.timeout(20000),
    });
    const data = await r.json().catch(() => ({}));
    if (!r.ok) {
      const clean = value => typeof value === 'string' ? value.replace(/Bearer\s+\S+|eyJ[A-Za-z0-9_.-]{30,}/g, '[redacted]').slice(0, 2000) : undefined;
      const apiDetails = Array.isArray(data.error?.details) ? data.error.details.slice(0, 20).map(d => ({ type: clean(d['@type']), reason: clean(d.reason), domain: clean(d.domain), fieldViolations: d.fieldViolations?.slice(0, 20).map(v => ({ field: clean(v.field), description: clean(v.description) })) })) : undefined;
      throw Object.assign(Error('Rules API request failed'), { code: `rules-http-${r.status}`, apiStatus: data.error?.status, apiMessage: clean(data.error?.message), apiDetails });
    }
    return data;
  }
  phase = 'active-release-preflight';
  const active = await request('GET', releasePath);
  const prior = fs.existsSync(receiptPath) ? JSON.parse(fs.readFileSync(receiptPath, 'utf8')) : null;
  if (rollback) {
    if (active.rulesetName === baseRuleset) { console.log(JSON.stringify({ status: 'BASE_ALREADY_ACTIVE', policyWriteAttempts: 0 })); return; }
    if (!prior?.newRuleset || active.rulesetName !== prior.newRuleset || prior.candidateSha256 !== expectedHash) throw Object.assign(Error('Another deployment is active'), { code: 'rollback-drift' });
    const current = await request('GET', active.rulesetName);
    if (current.source?.files?.length !== 1 || hash(current.source.files[0].content) !== expectedHash) throw Object.assign(Error('Rollback target not approved candidate'), { code: 'rollback-source-guard' });
    phase = 'rollback-publication';
    await request('PATCH', releasePath, releaseUpdate(baseRuleset));
    const after = await request('GET', releasePath);
    if (after.rulesetName !== baseRuleset) throw Object.assign(Error('Rollback verification conflict'), { code: 'rollback-conflict' });
    save({ ...prior, status: 'ROLLED_BACK', rollbackAt: new Date().toISOString(), activeRuleset: after.rulesetName });
    console.log(JSON.stringify({ status: 'ROLLED_BACK', activeRuleset: after.rulesetName, databaseWrites: 0 })); return;
  }
  if (active.rulesetName !== baseRuleset) {
    if (prior?.newRuleset === active.rulesetName && prior.candidateSha256 === expectedHash) {
      const existing = await request('GET', active.rulesetName);
      if (existing.source?.files?.length === 1 && hash(existing.source.files[0].content) === expectedHash) {
        save({ ...prior, status: 'DEPLOYED_VERIFIED', verifiedAt: new Date().toISOString(), activeRuleset: active.rulesetName });
        console.log(JSON.stringify({ status: 'ALREADY_DEPLOYED_VERIFIED', activeRuleset: active.rulesetName, candidateSha256: expectedHash, databaseWrites: 0 })); return;
      }
    }
    throw Object.assign(Error('Active baseline changed'), { code: 'active-baseline-changed' });
  }
  const base = await request('GET', baseRuleset);
  if (base.source?.files?.length !== 1 || hash(base.source.files[0].content) !== expectedBaseHash) throw Object.assign(Error('Active baseline content changed'), { code: 'base-content-guard' });
  // Resume the already-created immutable candidate. A failed release PATCH is
  // not a reason to create another orphan Ruleset.
  let created;
  if (prior?.newRuleset) {
    if (prior.projectId !== project || prior.baseRuleset !== baseRuleset || prior.candidateSha256 !== expectedHash || !prior.newRuleset.startsWith(`projects/${project}/rulesets/`)) throw Object.assign(Error('Prior candidate receipt changed'), { code: 'prior-candidate-guard' });
    phase = 'inspect-existing-candidate';
    created = await request('GET', prior.newRuleset);
    if (created.name !== prior.newRuleset || created.source?.files?.length !== 1 || hash(created.source.files[0].content) !== expectedHash || created.source.files[0].name !== base.source.files[0].name) throw Object.assign(Error('Existing candidate differs'), { code: 'existing-candidate-content-guard' });
  }
  phase = 'candidate-api-compile-test';
  const compile = await request('POST', `projects/${project}:test`, { source: { files: [{ name: base.source.files[0].name, content: source }] }, testSuite: { testCases: [] } });
  fs.writeFileSync(path.join(folder, 'candidate-api-compile.json'), JSON.stringify({ candidateSha256: expectedHash, checkedAt: new Date().toISOString(), response: compile, policyWriteAttempts, readOnlyTestRequests, databaseWrites: 0 }, null, 2));
  if ((compile.issues ?? []).some(issue => issue.severity === 'ERROR') || (compile.testResults ?? []).some(result => result.state === 'FAILURE')) throw Object.assign(Error('Candidate compiler rejected source'), { code: 'candidate-api-compile-failed' });
  const record = { projectId: project, baseRuleset, candidateSha256: expectedHash, before: active, checkedAt: new Date().toISOString(), checks: 23, credentialElapsedMs, existingCandidateRuleset: created?.name ?? null, apiCompilePassed: true, readOnlyTestRequests, databaseWrites: 0 };
  fs.writeFileSync(path.join(folder, 'live-before-deployment.json'), JSON.stringify({ release: active, ruleset: base }, null, 2));
  fs.writeFileSync(path.join(folder, 'deployment-preflight.json'), JSON.stringify({ ...record, mode: 'READ_ONLY', scopeVerified: true }, null, 2));
  fs.writeFileSync(path.join(folder, 'publication-request.json'), JSON.stringify({ method: 'PATCH', url: `https://firebaserules.googleapis.com/v1/${releasePath}`, body: releaseUpdate(created?.name ?? '<created-approved-ruleset>') }, null, 2));
  if (!apply) { console.log(JSON.stringify({ status: 'PREFLIGHT_PASS', ...record })); return; }
  if (!created) {
    phase = 'create-approved-ruleset';
    created = await request('POST', `projects/${project}/rulesets`, { source: { files: [{ name: base.source.files[0].name, content: source }] } });
    if (typeof created.name !== 'string' || !created.name.startsWith(`projects/${project}/rulesets/`)) throw Object.assign(Error('Unexpected Ruleset identity'), { code: 'created-ruleset-guard' });
    save({ ...record, status: 'RULESET_CREATED_NOT_RELEASED', newRuleset: created.name });
  }
  const beforePublish = await request('GET', releasePath);
  if (beforePublish.rulesetName !== baseRuleset) throw Object.assign(Error('Concurrent deployment detected'), { code: 'prepublish-drift' });
  phase = 'publish-approved-ruleset';
  save({ ...record, status: 'PUBLICATION_ATTEMPTED', newRuleset: created.name });
  await request('PATCH', releasePath, releaseUpdate(created.name));
  phase = 'verify-active-source';
  const after = await request('GET', releasePath), verified = await request('GET', created.name);
  if (after.rulesetName !== created.name || verified.source?.files?.length !== 1 || hash(verified.source.files[0].content) !== expectedHash) throw Object.assign(Error('Deployment verification conflict'), { code: 'deployment-verification-conflict' });
  save({ ...record, status: 'DEPLOYED_VERIFIED', newRuleset: created.name, activeRuleset: after.rulesetName, verifiedAt: new Date().toISOString() });
  console.log(JSON.stringify({ status: 'DEPLOYED_VERIFIED', beforeRuleset: baseRuleset, activeRuleset: after.rulesetName, candidateSha256: expectedHash, databaseWrites: 0 }));
}
main().catch(error => {
  const result = { status: 'STOPPED', phase, code: String(error.code ?? error.cause?.code ?? error.name ?? 'unavailable'), credentialElapsedMs, apiStatus: error.apiStatus, apiMessage: error.apiMessage, apiDetails: error.apiDetails, policyWriteAttempts, readOnlyTestRequests, databaseWrites: 0 };
  fs.writeFileSync(path.join(folder, 'deployment-last-error.json'), JSON.stringify(result, null, 2));
  console.error(JSON.stringify(result)); process.exitCode = 1;
});
