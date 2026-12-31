'use strict';
const local = require('../local-runtime.json');
function revision() {
  const fs=require('node:fs'),path=require('node:path'),hash=require('node:crypto').createHash('sha256');
  for(const file of ['server.cjs','domain.cjs','../package-lock.json','service.cjs','shipping.cjs','outbox-policy.cjs','outline.cjs','store-registration.cjs','runtime.cjs','legacy-contracts.cjs','local-private-storage.cjs','../local-runtime.json'])hash.update(fs.readFileSync(path.join(__dirname,file)));
  return hash.digest('hex');
}
function originsFor(env) {
  const dev = env.VIFARM_LOCAL_RUNTIME === 'true';
  if (dev && (env.NODE_ENV === 'production' || !['127.0.0.1','localhost'].includes(env.HOST ?? '127.0.0.1'))) throw Error('Local runtime must bind loopback outside production');
  const origins = env.ALLOWED_ORIGINS === undefined ? (dev ? local.origins : []) : env.ALLOWED_ORIGINS.split(',').map(v=>v.trim()).filter(Boolean);
  for (const origin of origins) {
    const u = new URL(origin);
    if (u.origin !== origin || u.username || u.password || !['http:','https:'].includes(u.protocol) || origin.includes('*') || origin === 'null') throw Error('Invalid exact CORS origin');
    if (u.protocol === 'http:' && !['127.0.0.1','localhost'].includes(u.hostname)) {
      // Local host testing may use an exact private-LAN origin. Public HTTP
      // origins remain rejected, and production still cannot enable this mode.
      const privateIpv4 = /^(10\.|192\.168\.|172\.(1[6-9]|2\d|3[0-1])\.)/.test(u.hostname);
      if (!dev || !privateIpv4) throw Error('Plain HTTP CORS is limited to loopback or private local-runtime origins');
    }
  }
  return [...new Set(origins)];
}
module.exports = {local,originsFor,revision};
if(require.main===module && process.argv[2]==='--revision')console.log(revision());
