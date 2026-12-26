'use strict';
// Local emulator only; fresh namespaces avoid resets and duplicate Auth fixtures.
const fs = require('node:fs');
const path = require('node:path');
const assert = require('node:assert/strict');
const { randomUUID, createHash } = require('node:crypto');
const { initializeTestEnvironment, assertFails, assertSucceeds } = require('@firebase/rules-unit-testing');
const firebase = require('firebase/compat/app').default;
require('firebase/compat/database');
const root = path.resolve(__dirname, '../../..');
const host = '127.0.0.1', port = 9037;
assert.equal(process.env.FIREBASE_DATABASE_EMULATOR_HOST, `${host}:${port}`);
const rows = [];
const policies = [];
const pass = name => { rows.push({ name, result: 'PASS' }); console.log('PASS', name); };
const at = firebase.database.ServerValue.TIMESTAMP;
const room = 'buyer_seller';
function update(sender, receiver, key) {
  const message = {senderId: sender, receiverId: receiver, message: 'Isolated contract test', type: 'text', timestamp: at};
  const data = { [`Chats/${room}/${key}`]: message,
    [`chat_delivery_events/${key}`]: {roomId: room, messageId: key, actorUid: sender, status: 'pending', createdAt: at} };
  for (const [uid, peer] of [[sender, receiver], [receiver, sender]]) {
    const preview = {id: peer, roomId: room, messageId: key, lastMessage: message.message, lastMessageType: 'text', timestamp: at, isRead: uid === sender};
    // Exact Flutter contract: field updates preserve pin state.
    for (const [field, value] of Object.entries(preview)) data[`ChatList/${uid}/${peer}/${field}`] = value;
  }
  return data;
}
async function run(label, filename) {
  const projectId = `demo-vf-rtdb-${randomUUID().replaceAll('-','')}`;
  const rules=fs.readFileSync(filename,'utf8');
  policies.push({label,sha256:createHash('sha256').update(rules).digest('hex')});
  const env = await initializeTestEnvironment({projectId, database: {host, port, rules}});
  try {
    const db = uid => env.authenticatedContext(uid, {auth_time: Math.floor(Date.now()/1000)}).database();
    const buyer = db('buyer'), seller = db('seller'), outsider = db('outsider');
    assert.equal(new URL(buyer.ref().toString()).hostname, host);
    // context.database() sets ns=projectId; do not override with default-rtdb.
    await env.withSecurityRulesDisabled(async ctx => {
      const privileged = ctx.database(), issuedAtMs = Date.now();
      const lease = {allowed:true, issuedAtMs, expiresAtMs:issuedAtMs+55000, sequence:1, securityEpoch:'test-epoch', tokensValidAfterSec:0};
      await privileged.ref().update({
        security_controls:{chatMembershipReady:true,chatSecurityEpoch:'test-epoch'},
        'account_access/buyer':lease, 'account_access/seller':lease, 'account_access/outsider':lease,
        [`ChatMembers/${room}`]:{first:'buyer',second:'seller',verified:true,schemaVersion:2,active:true,securityEpoch:'test-epoch',expiresAtMs:issuedAtMs+55000},
      });
    });
    await assertFails(buyer.ref(`ChatMembers/${room}`).set({first:'buyer',second:'seller'}));
    pass(`${label}: client cannot overwrite trusted membership (Rules loaded sentinel)`);
    await assertFails(outsider.ref(`Chats/${room}`).get());
    await assertFails(env.unauthenticatedContext().database().ref(`Chats/${room}`).get());
    pass(`${label}: outsider and guest cannot read conversation`);
    if (label === 'baseline') {
      await assertFails(buyer.ref().update(update('buyer','seller','baseline-message')));
      await env.withSecurityRulesDisabled(async ctx => assert.equal((await ctx.database().ref(`Chats/${room}`).get()).exists(), false));
      pass('baseline: exact atomic Flutter send denied with zero partial message writes');
      return;
    }
    await assertSucceeds(buyer.ref().update(update('buyer','seller','buyer-message')));
    assert.equal((await seller.ref(`Chats/${room}/buyer-message/message`).get()).val(), 'Isolated contract test');
    pass('candidate: Buyer sends exact atomic message/preview/event; Seller reads');
    await assertSucceeds(seller.ref().update(update('seller','buyer','seller-message')));
    assert.equal((await buyer.ref(`Chats/${room}/seller-message/senderId`).get()).val(), 'seller');
    pass('candidate: Seller replies; Buyer reads');
    await assertSucceeds(seller.ref(`Chats/${room}/buyer-message/seenBy/seller`).set(at));
    await assertSucceeds(buyer.ref(`Chats/${room}/seller-message/seenBy/buyer`).set(at));
    await assertSucceeds(buyer.ref('ChatList/buyer/seller/isRead').set(true));
    pass('candidate: participant read acknowledgements accepted');
    await assertFails(buyer.ref('chat_delivery_events/buyer-message').get());
    await assertFails(outsider.ref('chat_delivery_events/buyer-message').get());
    await assertFails(buyer.ref('chat_delivery_events/buyer-message/status').set('delivered'));
    await assertFails(buyer.ref('chat_delivery_events/forged').set({roomId:room,messageId:'buyer-message',actorUid:'outsider',status:'pending',createdAt:at}));
    pass('candidate: clients cannot read events, forge sender, or mark delivery complete');
    await assertFails(buyer.ref('chat_delivery_events/orphan').set({roomId:room,messageId:'missing',actorUid:'buyer',status:'pending',createdAt:at}));
    const badTime = update('buyer','seller','bad-time');
    badTime['chat_delivery_events/bad-time'].createdAt = 1;
    await assertFails(buyer.ref().update(badTime));
    pass('candidate: orphan events and non-server event timestamps denied');
    await env.withSecurityRulesDisabled(async ctx => {
      const pending = await ctx.database().ref('chat_delivery_events').orderByChild('status').equalTo('pending').get();
      assert.equal(Object.keys(pending.val()).length,2);
    });
    pass('candidate: trusted worker status-indexed event query sees exactly two pending events');
    await assertFails(outsider.ref().update(update('outsider','seller','outsider-message')));
    await assertFails(buyer.ref('Chats/other_room/injected').set({senderId:'buyer',receiverId:'seller',message:'forged',type:'text',timestamp:at}));
    pass('candidate: outsider send and other-conversation write denied');
    await assertFails(buyer.ref(`Chats/${room}/buyer-message/message`).set('edited'));
    pass('candidate: message content is immutable');
    assert.ok((await buyer.ref('ChatList/buyer').orderByChild('timestamp').limitToLast(10).get()).exists());
    pass('candidate: timestamp-indexed own inbox query succeeds');
    await env.withSecurityRulesDisabled(async ctx => ctx.database().ref(`ChatMembers/${room}/schemaVersion`).set(1));
    await assertFails(buyer.ref(`Chats/${room}`).get());
    await assertFails(buyer.ref().update(update('buyer','seller','legacy-message')));
    pass('candidate: legacy membership cannot authorize historical reads or new sends');
    await env.withSecurityRulesDisabled(async ctx => ctx.database().ref(`ChatMembers/${room}`).update({schemaVersion:2,expiresAtMs:Date.now()-1}));
    await assertFails(seller.ref(`Chats/${room}`).get());
    pass('candidate: expired room lease denies participant read');
    await env.withSecurityRulesDisabled(async ctx => ctx.database().ref(`ChatMembers/${room}/expiresAtMs`).set(Date.now()+55000));
    await env.withSecurityRulesDisabled(async ctx => ctx.database().ref('account_access/buyer/allowed').set(false));
    await assertFails(buyer.ref(`Chats/${room}`).get());
    await assertFails(seller.ref(`Chats/${room}`).get());
    pass('candidate: revoking either participant lease denies both room reads');
  } finally { await env.cleanup(); }
}
(async()=>{
  let completed=false;
  try {
    const [baseline,candidate]=process.argv.slice(2);
    if(Boolean(baseline)!==Boolean(candidate))throw Error('Provide both exported baseline and merged candidate paths');
    await run('baseline', path.resolve(root,baseline||'docs/application-recovery/production-inventory/20261222-160817-586Z/published-rtdb-rules.json'));
    await run('candidate', path.resolve(root,candidate||'.tooling/chrome-acceptance/rtdb-rules-minimal-candidate.json'));
    completed=true;
  } finally {
    fs.writeFileSync(path.join(root,'.tooling/chrome-acceptance/rtdb-candidate-results.json'),JSON.stringify({outcome:completed?'PASS':'FAIL',layer:'Real RTDB Emulator; isolated unique namespaces; no production writes',port,policies,rows},null,2));
  }
})().then(()=>process.exit(0)).catch(e=>{console.error(e);process.exit(1)});
