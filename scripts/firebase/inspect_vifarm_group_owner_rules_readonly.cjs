'use strict';
// Release/source reads and non-persistent Rules :test only. No apply mode.
const fs = require('node:fs');
const path = require('node:path');
const crypto = require('node:crypto');
const load = require('node:module').createRequire(path.resolve(__dirname, '../../services/application-api/package.json'));
const { applicationDefault } = load('firebase-admin/app');
const project = 'mytiktokclone-f9789';
const release = `projects/${project}/releases/cloud.firestore`;
const base = `projects/${project}/rulesets/17e6e843-2e85-4c42-8fa4-e562c3ea1597`;
const folder = path.resolve(__dirname, '../../.tooling/chrome-acceptance/group-ownership-review');
const sha = value => crypto.createHash('sha256').update(value).digest('hex');
let phase = 'local-guards', readOnlyTestRequests = 0;
async function main() {
  if (process.argv.length !== 3 || process.argv[2] !== project) throw Error('Only the fixed project read-only mode is supported');
  const meta = JSON.parse(fs.readFileSync(path.join(folder, 'review-metadata.json'), 'utf8'));
  const results = JSON.parse(fs.readFileSync(path.join(folder, 'security-results.json'), 'utf8'));
  const candidate = fs.readFileSync(path.join(folder, 'firestore.group-owner.candidate.rules'), 'utf8');
  const rollbackSource = fs.readFileSync(path.join(folder, 'firestore.group-owner.rollback-compatible.rules'), 'utf8');
  const rollbackResults = JSON.parse(fs.readFileSync(path.join(folder, 'rollback-security-results.json'), 'utf8'));
  if (sha(candidate) !== meta.candidateSha256 || results.candidateSha256 !== meta.candidateSha256 || results.results.length !== 14 || !results.results.every(x => x.status === 'PASS')) throw Error('Candidate or focused security evidence mismatch');
  if (sha(rollbackSource) !== meta.rollbackCompatibleSha256 || rollbackResults.rollbackCompatibleSha256 !== meta.rollbackCompatibleSha256 || rollbackResults.results.length !== 3 || !rollbackResults.results.every(x => x.status === 'PASS')) throw Error('Compatible rollback evidence mismatch');
  phase = 'credentials';
  let timer;
  let token;
  try {
    token = await Promise.race([
      applicationDefault().getAccessToken(),
      new Promise((_, reject) => { timer = setTimeout(() => reject(Object.assign(Error('credential timeout'), { code: 'credential-timeout' })), 45000); timer.unref(); }),
    ]);
  } finally { clearTimeout(timer); }
  async function request(method, resource, body) {
    if (!(method === 'GET' && [release, base].includes(resource)) && !(method === 'POST' && resource === `projects/${project}:test`)) throw Error('Read-only endpoint guard');
    if (method === 'POST') readOnlyTestRequests++;
    const response = await fetch(`https://firebaserules.googleapis.com/v1/${resource}`, { method, headers: { Authorization: `Bearer ${token.access_token}`, 'Content-Type': 'application/json' }, ...(body ? { body: JSON.stringify(body) } : {}), redirect: 'error', signal: AbortSignal.timeout(20000) });
    const data = await response.json();
    if (!response.ok) throw Object.assign(Error(data.error?.message || 'Rules request failed'), { code: `rules-http-${response.status}`, apiStatus: data.error?.status });
    return data;
  }
  phase = 'active-release';
  const before = await request('GET', release);
  if (before.rulesetName !== base) throw Object.assign(Error('Active release drift'), { code: 'active-release-drift' });
  const ruleset = await request('GET', base);
  if (ruleset.source?.files?.length !== 1 || sha(ruleset.source.files[0].content) !== meta.baseSha256) throw Error('Active base hash mismatch');
  const original = ruleset.source.files[0].content;
  const start = original.indexOf('    match /chats/{chatId} {');
  const end = original.indexOf('    // Account lifecycle:', start);
  const candidateEnd = candidate.indexOf('    // Account lifecycle:', start);
  if (start < 0 || end < start || original.slice(0, start) !== candidate.slice(0, start) || original.slice(end) !== candidate.slice(candidateEnd)) throw Error('Change outside group block');
  fs.writeFileSync(path.join(folder, 'active-base.backup.rules'), original);
  fs.writeFileSync(path.join(folder, 'active-base.release.json'), JSON.stringify(before, null, 2));
  phase = 'existing-owner-metadata-read-only';
  const metadataRows = [];
  let pageToken;
  do {
    const url = new URL(`https://firestore.googleapis.com/v1/projects/${project}/databases/(default)/documents/chats`);
    url.searchParams.set('pageSize', '100');
    if (pageToken) url.searchParams.set('pageToken', pageToken);
    for (const field of ['createdBy', 'ownerId', 'ownershipRevision', 'memberIds', 'closed']) url.searchParams.append('mask.fieldPaths', field);
    const response = await fetch(url, { headers: { Authorization: `Bearer ${token.access_token}` }, redirect: 'error', signal: AbortSignal.timeout(20000) });
    if (!response.ok) throw Object.assign(Error('Group metadata read failed'), { code: `metadata-http-${response.status}` });
    const page = await response.json();
    metadataRows.push(...(page.documents || []));
    pageToken = page.nextPageToken;
    if (metadataRows.length >= 2000 && pageToken) throw Error('Metadata coverage incomplete: stop for scoped review');
  } while (pageToken);
  const existingOwnerFields = metadataRows.filter(row => row.fields?.ownerId !== undefined || row.fields?.ownershipRevision !== undefined).length;
  const groupMetadata = { count: metadataRows.length, existingOwnerFields, complete: true, fingerprint: sha(JSON.stringify(metadataRows)) };
  fs.writeFileSync(path.join(folder, 'group-metadata-preflight.json'), JSON.stringify(groupMetadata, null, 2));
  if (existingOwnerFields) throw Object.assign(Error('Existing owner metadata needs explicit compatibility review; no data is invalidated or migrated'), { code: 'existing-owner-metadata-needs-review' });
  phase = 'non-persistent-api-compile';
  const compile = await request('POST', `projects/${project}:test`, { source: { files: [{ name: ruleset.source.files[0].name, content: candidate }] }, testSuite: { testCases: [] } });
  const compilePassed = !(compile.issues || []).some(x => x.severity === 'ERROR') && !(compile.testResults || []).some(x => x.state === 'FAILURE');
  const rollbackCompile = await request('POST', `projects/${project}:test`, { source: { files: [{ name: ruleset.source.files[0].name, content: rollbackSource }] }, testSuite: { testCases: [] } });
  const rollbackCompilePassed = !(rollbackCompile.issues || []).some(x => x.severity === 'ERROR') && !(rollbackCompile.testResults || []).some(x => x.state === 'FAILURE');
  const after = await request('GET', release);
  if (after.rulesetName !== base || after.updateTime !== before.updateTime) throw Error('Release changed during preflight');
  const result = { status: compilePassed && rollbackCompilePassed ? 'READ_ONLY_PREFLIGHT_PASS' : 'COMPILER_FAILED', projectId: project, activeRuleset: base, baseSha256: meta.baseSha256, candidateSha256: meta.candidateSha256, rollbackCompatibleSha256: meta.rollbackCompatibleSha256, groupMetadata, compilePassed, compile, rollbackCompilePassed, rollbackCompile, releaseUnchanged: true, readOnlyTestRequests, policyWriteAttempts: 0, databaseWrites: 0 };
  fs.writeFileSync(path.join(folder, 'api-preflight.json'), JSON.stringify(result, null, 2));
  console.log(JSON.stringify(result));
  if (!compilePassed || !rollbackCompilePassed) process.exitCode = 1;
}
main().catch(error => {
  const message = String(error.message).replace(/Bearer\s+\S+|eyJ[A-Za-z0-9_.-]{30,}/g, '[redacted]').slice(0, 1500);
  const result = { status: 'STOPPED', phase, code: error.code || error.cause?.code || error.name, message, apiStatus: error.apiStatus, readOnlyTestRequests, policyWriteAttempts: 0, databaseWrites: 0 };
  fs.writeFileSync(path.join(folder, 'api-preflight.json'), JSON.stringify(result, null, 2));
  console.log(JSON.stringify(result)); process.exitCode = 1;
});
