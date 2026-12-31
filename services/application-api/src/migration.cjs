'use strict';
// Offline planner by default. Input is a deliberately scoped, privately stored
// JSON export {collections:{name:{documentId:data}}}; never a public evidence file.
const fs = require('node:fs');
const { digest, id } = require('./domain.cjs');
const allowed = new Set(['products', 'stores', 'profiles', 'videos']);
function prefixes(values) {
  const result = new Set();
  for (const text of values.filter(x => typeof x === 'string')) {
    const normalized = text.normalize('NFD').replace(/[\u0300-\u036f]/g, '').replace(/đ/g, 'd').replace(/Đ/g, 'D').toLowerCase();
    for (const word of normalized.split(/[^a-z0-9_]+/).filter(Boolean)) for (let n = 1; n <= Math.min(word.length, 40); n++) result.add(word.slice(0, n));
  }
  return [...result].slice(0, 1000);
}
function plan(input) {
  const patches = [], blocked = [], chatAttestations = [];
  const collections = input.collections ?? {};
  for (const [name, docs] of Object.entries(collections)) {
    if (!allowed.has(name)) continue;
    for (const [docId, data] of Object.entries(docs)) {
      id(docId); const changes = {}, references = [];
      const fields = { products: ['name', 'category', 'region'], stores: ['storeName', 'region'], profiles: ['username', 'fullname'], videos: ['description', 'username', 'crop', 'technicalTopic'] }[name];
      if (!Array.isArray(data.searchPrefixes)) changes.searchPrefixes = prefixes(fields.map(f => data[f]).concat(Array.isArray(data.hashtags) ? data.hashtags : []));
      if (name === 'products') {
        const storesComplete = input.coverage?.storesComplete === true;
        const storeExists = typeof data.storeId === 'string' && Object.hasOwn(collections.stores ?? {}, data.storeId);
        const danglingStore = !!data.storeId && !storeExists && storesComplete;
        if (data.storeId && !storeExists && !storesComplete) blocked.push({ path: `${name}/${docId}`, reason: 'store-not-in-scoped-export-completeness-unproven' });
        if ((!data.storeId || danglingStore) && typeof data.sellerId === 'string') {
          const stores = Object.entries(collections.stores ?? {}).filter(([, s]) => s.ownerId === data.sellerId);
          if (stores.length === 1) {
            changes.storeId = stores[0][0];
            references.push({path:`stores/${stores[0][0]}`, expectedHash:digest(stores[0][1]), ownerId:data.sellerId});
          }
          else blocked.push({ path: `${name}/${docId}`, reason: 'missing-or-ambiguous-store' });
        }
        for (const field of ['stock', 'listedPrice', 'quantityStep', 'minOrderQuantity']) if (!Number.isFinite(data[field])) blocked.push({ path: `${name}/${docId}`, field, reason: 'seller-reconciliation-required' });
      }
      if (Object.keys(changes).length) patches.push({ path: `${name}/${docId}`, expectedHash: digest(data), changes, ...(references.length?{references}:{}) });
    }
  }
  for (const [roomId, messages] of Object.entries(input.rtdb?.Chats ?? {})) {
    const participants = new Set();
    let invalid = false;
    for (const message of Object.values(messages)) {
      if (!message || typeof message.senderId !== 'string' || typeof message.receiverId !== 'string' || message.senderId === message.receiverId) { invalid = true; break; }
      participants.add(message.senderId); participants.add(message.receiverId);
    }
    if (invalid || participants.size !== 2) { blocked.push({ path: `Chats/${roomId}`, reason: 'ambiguous-transcript-membership' }); continue; }
    const [first, second] = [...participants].sort();
    const member = input.rtdb?.ChatMembers?.[roomId];
    const previews = input.rtdb?.ChatList;
    if (member?.first !== first || member?.second !== second ||
        previews?.[first]?.[second]?.roomId !== roomId || previews?.[second]?.[first]?.roomId !== roomId) {
      blocked.push({ path: `Chats/${roomId}`, reason: 'membership-and-both-previews-must-agree-with-transcript' }); continue;
    }
    // Evidence, not an automatic ACL grant. An operator must verify export scope
    // and Auth/Firestore identities before provisioning a short-lived v2 room.
    chatAttestations.push({ roomId, first, second, transcriptHash: digest(messages), memberHash: digest(member), requiresHumanReview: true });
  }
  return { contractVersion: 1, mode: 'dry-run', patches, blocked, chatAttestations,
    prohibited: ['No order inventory markers without receipts', 'No fabricated price, fee, address, coordinates, stock, messages, notifications', 'No automatic user roles or chat membership'] };
}
async function applyReviewed(planFile, projectId, expectedDigest) {
  // No CLI apply path: production use must be a separately approved operation.
  const manifest = JSON.parse(fs.readFileSync(planFile, 'utf8'));
  if (digest(manifest) !== expectedDigest || manifest.contractVersion !== 1) throw Error('Reviewed manifest digest mismatch');
  if (!projectId || projectId.startsWith('demo-') === false) throw Error('Production apply is disabled in this package pending acceptance');
  if (!process.env.FIRESTORE_EMULATOR_HOST) throw Error('Emulator required');
  const { initializeApp } = require('firebase-admin/app');
  const { getFirestore } = require('firebase-admin/firestore');
  const db = getFirestore(initializeApp({ projectId }, `migration-${Date.now()}`));
  for (const patch of manifest.patches) {
    const [collection, docId, extra] = patch.path.split('/');
    if (!allowed.has(collection) || extra) throw Error('Invalid migration path'); id(docId);
    if (Object.keys(patch.changes).some(f => !['searchPrefixes', 'storeId'].includes(f))) throw Error('Unapproved field');
    await db.runTransaction(async tx => {
      const ref = db.doc(patch.path), current = await tx.get(ref);
      const d = current.data();
      if (!d) throw Error('Document no longer exists');
      for (const reference of patch.references ?? []) {
        if (!/^stores\/[A-Za-z0-9_-]{1,128}$/.test(reference.path)) throw Error('Invalid reference precondition');
        const target = (await tx.get(db.doc(reference.path))).data();
        if (!target || digest(target) !== reference.expectedHash || target.ownerId !== reference.ownerId) throw Error('Referenced store changed; regenerate dry-run');
      }
      if (Object.entries(patch.changes).every(([k, v]) => digest(d[k]) === digest(v))) return;
      if (digest(d) !== patch.expectedHash) throw Error('Concurrent data change; regenerate dry-run');
      tx.update(ref, patch.changes);
    });
  }
}
if (require.main === module) {
  const [inputFile, outputFile] = process.argv.slice(2);
  if (!inputFile || !outputFile) throw Error('Usage: node migration.cjs scoped-private-export.json reviewed-plan.json (dry-run only)');
  const result = plan(JSON.parse(fs.readFileSync(inputFile, 'utf8')));
  fs.writeFileSync(outputFile, JSON.stringify(result, null, 2) + '\n', { flag: 'wx' });
  console.log(JSON.stringify({ patches: result.patches.length, blocked: result.blocked.length, digest: digest(result) }));
}
module.exports = { plan, prefixes, applyReviewed };
