'use strict';
// Offline preparation only. Never deploys, authenticates or writes Firebase.
const fs = require('node:fs');
const path = require('node:path');
const { createHash } = require('node:crypto');
const sha = bytes => createHash('sha256').update(bytes).digest('hex');
const parse = bytes => JSON.parse(bytes.toString().replace(/^\uFEFF/,''));
function candidateFrom(live, source) {
  if (!live?.rules || !source?.rules) throw Error('Complete Rules JSON required');
  const next = structuredClone(live), patches = [];
  const branch = source.rules.chat_delivery_events;
  if (!branch?.$eventId || branch.$eventId['.read'] !== false) throw Error('Reviewed private event contract missing');
  const existing = live.rules.chat_delivery_events;
  if (existing && JSON.stringify(existing) !== JSON.stringify(branch)) {
    throw Error('Live event contract differs; manual merge and emulator retest required');
  }
  if (!existing) {
    next.rules.chat_delivery_events = structuredClone(branch);
    patches.push({op:'add',path:'/rules/chat_delivery_events',value:branch});
  }
  if (!next.rules.ChatList?.$uid) throw Error('Live ChatList contract missing; cannot add an index safely');
  const prior = next.rules.ChatList.$uid['.indexOn'];
  if (prior !== undefined && typeof prior !== 'string' && !Array.isArray(prior)) throw Error('Unexpected live index contract');
  const indexes = prior === undefined ? [] : Array.isArray(prior) ? prior : [prior];
  if (!indexes.includes('timestamp')) {
    next.rules.ChatList.$uid['.indexOn'] = [...indexes,'timestamp'];
    patches.push({op:prior===undefined?'add':'replace',path:'/rules/ChatList/$uid/.indexOn',value:[...indexes,'timestamp']});
  }
  return {candidate:next,patches};
}
function prepare(livePath, sourcePath, output) {
  const liveBytes = fs.readFileSync(livePath), sourceBytes = fs.readFileSync(sourcePath);
  const result = candidateFrom(parse(liveBytes),parse(sourceBytes));
  fs.mkdirSync(output,{recursive:true});
  const save = (name,data) => fs.writeFileSync(path.join(output,name),data,{flag:'wx'});
  // Byte-for-byte backup, not a sanitized policy or a source replacement.
  save('rtdb-live-backup.json',liveBytes);
  const candidateBytes = JSON.stringify(result.candidate,null,2)+'\n';
  save('rtdb-candidate.json',candidateBytes);
  save('rtdb-minimal.patch.json',JSON.stringify(result.patches,null,2)+'\n');
  save('rules.diff',result.patches.map(p=>`${p.op.toUpperCase()} ${p.path}\n+ ${JSON.stringify(p.value,null,2).split('\n').join('\n+ ')}`).join('\n\n')+'\n');
  const manifest = {projectId:'mytiktokclone-f9789',mode:'OFFLINE_REVIEW_ONLY',productionWrites:0,
    liveSha256:sha(liveBytes),sourceSha256:sha(sourceBytes),candidateSha256:sha(candidateBytes),patchPaths:result.patches.map(p=>p.path),
    guard:'Re-export live Rules immediately before approved publish; hash must still equal liveSha256. Otherwise re-merge/retest.',
    rollback:'Restore the exact rtdb-live-backup.json through the same approved deployment channel. No data reset or migration.'};
  save('rules-manifest.json',JSON.stringify(manifest,null,2)+'\n');
  return manifest;
}
module.exports = {candidateFrom,prepare};
if(require.main===module) {
  const [live,source,out]=process.argv.slice(2);
  if(!live||!source||!out)throw Error('Usage: node scripts/firebase/prepare_vifarm_rtdb_rules.cjs LIVE_JSON SOURCE_JSON NEW_OUTPUT_DIRECTORY');
  console.log(JSON.stringify(prepare(live,source,out)));
}
