'use strict';
// Actual local Firestore Rules with synthetic principals/documents, no media IO.
const fs = require('node:fs');
const path = require('node:path');
const assert = require('node:assert/strict');
const { randomUUID } = require('node:crypto');
const { initializeTestEnvironment, assertSucceeds, assertFails } = require('@firebase/rules-unit-testing');
const root = path.resolve(__dirname, '../../..');
const groups = [];
const pass = name => { groups.push({ name, result: 'PASS' }); console.log('PASS', name); };

async function main() {
  assert.equal(process.env.FIRESTORE_EMULATOR_HOST, '127.0.0.1:8217');
  assert.ok(!process.env.GOOGLE_APPLICATION_CREDENTIALS);
  const projectId = 'demo-vf-journal-' + randomUUID().slice(0, 8);
  const env = await initializeTestEnvironment({ projectId, firestore: {
    host: '127.0.0.1', port: 8217,
    rules: fs.readFileSync(path.join(root, 'firebase/firestore.rules'), 'utf8'),
  } });
  let outcome = 'FAIL';
  try {
    await env.withSecurityRulesDisabled(async context => {
      for (const uid of ['owner', 'other']) await context.firestore().doc('users/' + uid).set({ userId: uid, role: 'user', status: 'active' });
    });
    const owner = env.authenticatedContext('owner').firestore();
    const other = env.authenticatedContext('other').firestore();
    const guest = env.unauthenticatedContext().firestore();
    const journal = { id: 'journal', ownerId: 'owner', name: 'Synthetic text-only journal', privacy: 'private', createdAt: 1 };
    const ref = owner.doc('journals/journal');
    await assertSucceeds(ref.set(journal));
    await assertSucceeds(ref.get());
    await assertFails(other.doc(ref.path).get());
    await assertFails(guest.doc(ref.path).get());
    await assertFails(other.doc('journals/spoof').set({ ...journal, id: 'spoof' }));
    pass('Private journal owner read/create allowed; guest, outsider and spoofed owner denied');

    for (const privacy of ['public', 'private']) {
      await assertSucceeds(ref.collection('entries').doc(privacy).set({ id: privacy, journalId: 'journal', privacy, title: 'Synthetic text only' }));
    }
    await assertFails(guest.doc('journals/journal/entries/public').get());
    await assertFails(other.doc('journals/journal/entries/foreign').set({ id: 'foreign', journalId: 'journal', privacy: 'public' }));
    await assertFails(other.doc('journals/journal/entries/private').update({ title: 'forbidden' }));
    await assertFails(other.doc('journals/journal/entries/public').delete());
    pass('Public entry inside private parent stays private; outsider entry creation/update/delete denied');

    await assertSucceeds(ref.update({ privacy: 'public' }));
    await assertSucceeds(guest.doc(ref.path).get());
    await assertSucceeds(guest.doc('journals/journal/entries/public').get());
    await assertFails(guest.doc('journals/journal/entries/private').get());
    await assertSucceeds(guest.collection('journals/journal/entries').where('privacy', '==', 'public').get());
    await assertFails(guest.collection('journals/journal/entries').get());
    await assertSucceeds(ref.update({ privacy: 'private' }));
    await assertFails(guest.doc(ref.path).get());
    await assertFails(guest.doc('journals/journal/entries/public').get());
    pass('Parent and entry privacy both required; filtered public query works and privacy revocation denies later reads');

    await assertFails(ref.update({ ownerId: 'other' }));
    await assertFails(ref.update({ createdAt: 2 }));
    await assertFails(ref.collection('entries').doc('private').update({ journalId: 'other' }));
    await assertFails(other.doc(ref.path).delete());
    await assertSucceeds(ref.update({ name: 'Edited text-only fixture' }));
    for (const id of ['public', 'private']) await assertSucceeds(ref.collection('entries').doc(id).delete());
    await assertSucceeds(ref.delete());
    pass('Immutable owner/creation time and entry-parent identity enforced; valid owner text edit/delete succeeds');
    outcome = 'PASS';
  } finally {
    fs.writeFileSync(path.join(root, '.tooling/chrome-acceptance/journal-privacy-integration.json'), JSON.stringify({ outcome, projectId, layer: 'Real local Firestore Rules; synthetic Auth principals', productionWrites: 0, groups }, null, 2));
    await env.cleanup();
  }
}
main().then(() => process.exit(0)).catch(error => { console.error(error); process.exit(1); });
