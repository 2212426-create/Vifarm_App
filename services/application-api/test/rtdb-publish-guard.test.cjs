'use strict';
const {test}=require('node:test'),assert=require('node:assert/strict'),fs=require('node:fs'),path=require('node:path');
const {guard}=require('../../../scripts/firebase/publish_vifarm_rtdb_rules.cjs');
const base=path.resolve(__dirname,'../../../.tooling/production-owner/2026-12-23T01-23-15-929Z/review');
const backup=fs.readFileSync(path.join(base,'rtdb-live-backup.json')),candidate=fs.readFileSync(path.join(base,'rtdb-candidate.json'));
test('approved live baseline allows exactly approved candidate and rollback',()=>{
  assert.deepEqual(guard(backup,candidate,JSON.parse(backup)),JSON.parse(candidate));
  assert.deepEqual(guard(backup,candidate,JSON.parse(candidate),true),JSON.parse(backup));
});
test('publish refuses changed local artifact or live drift; rollback refuses another deployment',()=>{
  assert.throws(()=>guard(backup,Buffer.concat([candidate,Buffer.from(' ')]),JSON.parse(backup)));
  const drift=JSON.parse(backup);drift.rules.unreviewed={'.read':false};
  assert.throws(()=>guard(backup,candidate,drift),/Live Rules drift/);
  assert.throws(()=>guard(backup,candidate,drift,true),/Live Rules drift/);
});
