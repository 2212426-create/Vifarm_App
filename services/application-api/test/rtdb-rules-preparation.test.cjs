'use strict';
const {test}=require('node:test');
const assert=require('node:assert/strict');
const {candidateFrom}=require('../../../scripts/firebase/prepare_vifarm_rtdb_rules.cjs');
const source={rules:{chat_delivery_events:{'.indexOn':['status'],$eventId:{'.read':false,'.write':'reviewed contract'}}}};
test('Minimal preparation preserves unrelated live policy and existing indexes',()=>{
  const live={rules:{'.read':false,'.write':false,Custom:{'.write':'custom'},ChatList:{$uid:{'.read':'private','.indexOn':['other']}}}};
  const before=JSON.stringify(live),r=candidateFrom(live,source);
  assert.equal(JSON.stringify(live),before);
  assert.deepEqual(r.candidate.rules.Custom,live.rules.Custom);
  assert.equal(r.candidate.rules['.write'],false);
  assert.deepEqual(r.candidate.rules.ChatList.$uid['.indexOn'],['other','timestamp']);
  assert.equal(r.patches.length,2);
});
test('Unreviewed event differences stop preparation; complete candidate is idempotent',()=>{
  const live={rules:{chat_delivery_events:{'.read':true},ChatList:{$uid:{}}}};
  assert.throws(()=>candidateFrom(live,source),/manual merge/);
  const first=candidateFrom({rules:{ChatList:{$uid:{}}}},source);
  assert.deepEqual(candidateFrom(first.candidate,source).patches,[]);
});
