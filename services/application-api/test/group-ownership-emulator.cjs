'use strict';
// Focused permission review only: cached Firestore emulator, one demo namespace.
const fs = require('node:fs');
const path = require('node:path');
const assert = require('node:assert/strict');
const crypto = require('node:crypto');
const { initializeTestEnvironment, assertFails, assertSucceeds } = require('@firebase/rules-unit-testing');
const root = path.resolve(__dirname, '../../..');
const folder = path.join(root, '.tooling/chrome-acceptance/group-ownership-review');
const source = fs.readFileSync(path.join(folder, 'firestore.group-owner.candidate.rules'), 'utf8');
const meta = JSON.parse(fs.readFileSync(path.join(folder, 'review-metadata.json'), 'utf8'));
const hash = x => crypto.createHash('sha256').update(x).digest('hex');
const rows = [];

async function main() {
  assert.equal(process.env.FIRESTORE_EMULATOR_HOST, '127.0.0.1:8217');
  assert.equal(hash(source), meta.candidateSha256);
  const projectId = 'demo-vifarm-group-owner';
  assert.ok(projectId.startsWith('demo-'));
  const env = await initializeTestEnvironment({ projectId, firestore: { host: '127.0.0.1', port: 8217, rules: source } });
  const clients = new Map();
  const db = uid => {
    if (!clients.has(uid)) clients.set(uid, env.authenticatedContext(uid).firestore());
    return clients.get(uid);
  };
  const group = uid => db(uid).doc('chats/review');
  const members = ['creator', 'member', 'third', 'banned'];
  const original = { createdBy: 'creator', memberIds: members, isGroup: true, groupName: 'Isolated ownership review', closed: false, createdAt: 1, lastMessage: 'Preserved', lastMessageAt: 1 };
  const seed = async (extra = {}) => env.withSecurityRulesDisabled(async ctx => {
    await ctx.firestore().doc('chats/review').set({ ...original, ...extra });
    await ctx.firestore().doc('chats/review/messages/history').set({ senderId: 'creator', message: 'Preserved', type: 'text', timestamp: 1 });
  });
  const check = async (name, fn) => { await seed(); await fn(); rows.push({ name, status: 'PASS' }); };
  const transfer = (uid, target, revision = 1) => group(uid).update({ ownerId: target, ownershipRevision: revision });
  try {
    await env.withSecurityRulesDisabled(async ctx => {
      for (const uid of [...members, 'outsider', 'removed']) await ctx.firestore().doc('users/' + uid).set({ userId: uid, role: 'user', status: uid === 'banned' ? 'banned' : 'active', lifecycleState: 'active' });
    });
    await check('current owner transfers to active member; creator, members and history remain immutable', async () => {
      await assertSucceeds(transfer('creator', 'member'));
      const data = (await group('member').get()).data();
      assert.deepEqual(data, { ...original, ownerId: 'member', ownershipRevision: 1 });
      assert.equal((await group('member').collection('messages').doc('history').get()).data().message, 'Preserved');
    });
    await check('ordinary member cannot self-promote or transfer to another member', async () => {
      await assertFails(transfer('member', 'member'));
      await assertFails(transfer('member', 'third'));
    });
    await check('outsider and unauthenticated user cannot transfer; outsider cannot receive', async () => {
      await assertFails(transfer('outsider', 'member'));
      await assertFails(transfer('creator', 'outsider'));
      await assertFails(env.unauthenticatedContext().firestore().doc('chats/review').update({ ownerId: 'member', ownershipRevision: 1 }));
    });
    await check('closed group cannot transfer', async () => {
      await seed({ closed: true });
      await assertFails(transfer('creator', 'member'));
    });
    await check('left or removed member cannot receive or transfer', async () => {
      await assertFails(transfer('creator', 'removed'));
      await assertFails(transfer('removed', 'member'));
      await seed({ memberIds: ['creator', 'third'] });
      await assertFails(transfer('creator', 'member'));
    });
    await check('banned member cannot become owner', async () => assertFails(transfer('creator', 'banned')));
    await check('transfer cannot rewrite creator, membership, content, closure or preview', async () => {
      for (const change of [{ createdBy: 'member' }, { memberIds: ['creator', 'member'] }, { groupName: 'Changed' }, { closed: true }, { lastMessage: 'Changed' }]) {
        await assertFails(group('creator').update({ ownerId: 'member', ownershipRevision: 1, ...change }));
      }
    });
    await check('missing, skipped or non-integer revision and self-transfer are denied', async () => {
      await assertFails(group('creator').update({ ownerId: 'member' }));
      for (const revision of [0, 2, 1.5]) await assertFails(transfer('creator', 'member', revision));
      await assertFails(transfer('creator', 'creator'));
    });
    await check('old owner loses add/remove/close rights; new owner gets them', async () => {
      await assertSucceeds(transfer('creator', 'member'));
      for (const change of [{ memberIds: [...members, 'outsider'] }, { memberIds: ['creator', 'member'] }, { closed: true }]) {
        await assertFails(group('creator').update(change));
      }
      await assertSucceeds(group('member').update({ memberIds: [...members, 'outsider'] }));
      await assertSucceeds(group('member').update({ memberIds: members }));
      await assertSucceeds(group('member').update({ closed: true }));
    });
    await check('creator may leave after transfer; provenance stays and removed creator loses reads', async () => {
      await assertSucceeds(transfer('creator', 'member'));
      await assertSucceeds(group('creator').update({ memberIds: members.filter(uid => uid !== 'creator') }));
      await assertFails(group('creator').get());
      assert.equal((await group('member').get()).data().createdBy, 'creator');
    });
    await check('membership, not creator, governs normal reads and sending', async () => {
      await assertSucceeds(transfer('creator', 'member'));
      await assertSucceeds(group('creator').collection('messages').doc('retained-member').set({ senderId: 'creator', message: 'Demo only', type: 'text', timestamp: 2 }));
      await assertSucceeds(group('member').collection('messages').doc('history').get());
      await assertFails(group('outsider').collection('messages').doc('history').get());
    });
    await check('legacy creation still works; forged initial owner/revision and creator rewrite fail', async () => {
      await assertSucceeds(db('creator').doc('chats/legacy-new').set(original));
      await assertFails(db('creator').doc('chats/forged-owner').set({ ...original, ownerId: 'member' }));
      await assertFails(db('creator').doc('chats/forged-revision').set({ ...original, ownerId: 'creator', ownershipRevision: 8 }));
      await assertFails(group('creator').update({ createdBy: 'member' }));
    });
    await check('two concurrent transfers commit once, leave one owner and revision1', async () => {
      const move = target => db('creator').runTransaction(async tx => {
        const ref = group('creator'), data = (await tx.get(ref)).data();
        if ((data.ownerId ?? data.createdBy) !== 'creator' || (data.ownershipRevision ?? 0) !== 0) throw Error('Stale owner/revision');
        tx.update(ref, { ownerId: target, ownershipRevision: 1 });
      });
      const results = await Promise.allSettled([move('member'), move('third')]);
      assert.equal(results.filter(r => r.status === 'fulfilled').length, 1);
      const data = (await group('member').get()).data();
      assert.ok(['member', 'third'].includes(data.ownerId));
      assert.equal(data.ownershipRevision, 1);
      assert.equal(data.createdBy, 'creator');
      assert.deepEqual(data.memberIds, members);
    });
    await check('round-trip owner change cannot replay revision0 or remove canonical owner metadata', async () => {
      await assertSucceeds(transfer('creator', 'member'));
      await assertSucceeds(transfer('member', 'creator', 2));
      await assertFails(transfer('creator', 'third', 1));
      await assertFails(group('creator').set(original));
    });
    const result = { status: 'PASS_ISOLATED_RULES', projectId, candidateSha256: meta.candidateSha256, apiCompile: 'FIRESTORE_EMULATOR_ACCEPTED', results: rows, productionWrites: 0, productionPolicyWrites: 0 };
    fs.writeFileSync(path.join(folder, 'security-results.json'), JSON.stringify(result, null, 2));
    console.log(JSON.stringify(result));
  } finally { await env.cleanup(); }
}
async function rollbackOnly() {
  assert.equal(process.env.FIRESTORE_EMULATOR_HOST, '127.0.0.1:8217');
  const rollbackSource = fs.readFileSync(path.join(folder, 'firestore.group-owner.rollback-compatible.rules'), 'utf8');
  assert.equal(hash(rollbackSource), meta.rollbackCompatibleSha256);
  const projectId = 'demo-vifarm-group-owner';
  const env = await initializeTestEnvironment({ projectId, firestore: { host: '127.0.0.1', port: 8217, rules: rollbackSource } });
  const results = [];
  try {
    await env.withSecurityRulesDisabled(async ctx => {
      for (const uid of ['creator', 'member', 'third']) await ctx.firestore().doc('users/' + uid).set({ userId: uid, status: 'active', role: 'user' });
      await ctx.firestore().doc('chats/frozen').set({ createdBy: 'creator', ownerId: 'member', ownershipRevision: 1, memberIds: ['creator', 'member'], isGroup: true, groupName: 'Frozen transfers', closed: false });
      await ctx.firestore().doc('chats/frozen/messages/history').set({ senderId: 'creator', message: 'Preserved', type: 'text', timestamp: 1 });
      await ctx.firestore().doc('chats/legacy').set({ createdBy: 'creator', memberIds: ['creator', 'member'], isGroup: true, groupName: 'Legacy', closed: false });
    });
    const creator = env.authenticatedContext('creator').firestore();
    const member = env.authenticatedContext('member').firestore();
    await assertSucceeds(member.doc('chats/frozen').update({ groupName: 'Still managed by current owner' }));
    await assertFails(creator.doc('chats/frozen').update({ closed: true }));
    await assertFails(member.doc('chats/frozen').update({ ownerId: 'creator', ownershipRevision: 2 }));
    await assertFails(member.doc('chats/frozen').update({ createdBy: 'member' }));
    results.push({ name: 'compatible rollback freezes transfers without restoring creator admin rights', status: 'PASS' });
    await assertSucceeds(creator.doc('chats/frozen').update({ memberIds: ['member'] }));
    await assertFails(creator.doc('chats/frozen/messages/history').get());
    assert.equal((await member.doc('chats/frozen/messages/history').get()).data().message, 'Preserved');
    assert.equal((await member.doc('chats/frozen').get()).data().createdBy, 'creator');
    results.push({ name: 'history and original creator preserved; former creator may leave and loses access', status: 'PASS' });
    await assertSucceeds(creator.doc('chats/legacy').update({ closed: true }));
    results.push({ name: 'legacy group ownership continues without migration', status: 'PASS' });
    const result = { status: 'PASS_ISOLATED_COMPATIBLE_ROLLBACK', projectId, rollbackCompatibleSha256: meta.rollbackCompatibleSha256, results, productionWrites: 0, productionPolicyWrites: 0 };
    fs.writeFileSync(path.join(folder, 'rollback-security-results.json'), JSON.stringify(result, null, 2));
    console.log(JSON.stringify(result));
  } finally { await env.cleanup(); }
}
(process.argv.includes('--rollback-only') ? rollbackOnly() : main()).catch(error => { console.error(error.stack); process.exitCode = 1; });
