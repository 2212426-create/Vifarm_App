'use strict';
const fs = require('node:fs'), path = require('node:path'), crypto = require('node:crypto');
const assert = require('node:assert/strict');
const root = path.resolve(__dirname, '../..');
function files(dir) { return fs.readdirSync(dir, { withFileTypes: true }).flatMap(e => e.isDirectory() ? files(path.join(dir, e.name)) : [path.join(dir, e.name)]).sort(); }
function sourceHash(client) {
  const base = path.join(root, client === 'flutter' ? 'apps/mobile-flutter' : 'apps/admin-web');
  const paths = [...files(path.join(base, client === 'flutter' ? 'lib' : 'src')),
    ...[...(client === 'flutter' ? ['pubspec.yaml', 'pubspec.lock', 'web/index.html'] : ['package.json', 'package-lock.json', 'vite.config.ts', 'index.html'])].map(f => path.join(base, f))];
  const hash = crypto.createHash('sha256');
  for (const file of paths) if (fs.existsSync(file)) hash.update(path.relative(root, file)).update(fs.readFileSync(file));
  return hash.digest('hex');
}
function artifact(client) { return path.join(root, client === 'flutter' ? 'apps/mobile-flutter/build/isolated-qa/main.dart.js' : 'apps/admin-web/dist-isolated-qa/index.html'); }
function stamp(client, apiBase) {
  assert.ok(['flutter', 'admin'].includes(client));
  const out = path.join(root, '.tooling/qa-environment', `${client}-build.json`);
  fs.writeFileSync(out, JSON.stringify({ projectId: 'demo-vifarm-recovery', qaOnly: true, apiBase,
    backendRevision: require('../../services/application-api/src/runtime.cjs').revision(),
    sourceHash: sourceHash(client), artifactHash: crypto.createHash('sha256').update(fs.readFileSync(artifact(client))).digest('hex'),
    entrypoint: client === 'flutter' ? 'lib/main.dart' : 'index.html', builtAt: new Date().toISOString() }, null, 2));
}
function verify(client, apiBase) {
  const m = JSON.parse(fs.readFileSync(path.join(root, '.tooling/qa-environment', `${client}-build.json`)));
  assert.equal(m.qaOnly, true); assert.equal(m.projectId, 'demo-vifarm-recovery'); assert.equal(m.apiBase, apiBase, `Rebuild ${client}: QA API endpoint changed`);
  assert.equal(m.backendRevision, require('../../services/application-api/src/runtime.cjs').revision(), `Rebuild ${client}: backend revision changed`);
  assert.equal(m.sourceHash, sourceHash(client), `Rebuild ${client}: source changed`);
  assert.equal(m.artifactHash, crypto.createHash('sha256').update(fs.readFileSync(artifact(client))).digest('hex'), `Rebuild ${client}: artifact changed`);
}
module.exports = { stamp, verify };
if (require.main === module) stamp(process.argv[2], process.argv[3]);
