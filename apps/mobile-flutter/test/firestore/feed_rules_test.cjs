// Run only against demo-vifarm-feed in the local Emulator, never production.
const fs = require('node:fs');
const path = require('node:path');
const { initializeTestEnvironment, assertSucceeds, assertFails } = require('@firebase/rules-unit-testing');
const { collection, doc, getDoc, getDocs, setDoc, updateDoc, query, where, orderBy, limit } = require('firebase/firestore');

async function main() {
  if (process.env.FIRESTORE_EMULATOR_HOST !== '127.0.0.1:8185') throw Error('Local emulator required');
  const env = await initializeTestEnvironment({ projectId: 'demo-vifarm-feed',
    firestore: { host: '127.0.0.1', port: 8185, rules: fs.readFileSync(path.join(__dirname, 'feed_contract.rules'), 'utf8') } });
  let passed = 0;
  const check = async (name, fn) => { await fn(); passed++; console.log(`PASS ${name}`); };
  try {
    await env.withSecurityRulesDisabled(async ctx => {
      const db = ctx.firestore();
      for (const [id, change] of Object.entries({ public: {}, private: { isPublic: false },
        hidden: { status: 'hidden' }, pending: { moderationStatus: 'pending' },
        rejected: { moderationStatus: 'rejected' }, legacy: { isPublic: null } })) {
        await setDoc(doc(db, 'videos', id), { authorId: 'author', isPublic: true,
          moderationStatus: 'approved', status: 'active', timestamp: 1, region: 'Lâm Đồng', ...change });
      }
      await setDoc(doc(db, 'profiles/viewer/following/author'), {});
    });
    const guest = env.unauthenticatedContext().firestore();
    const viewer = env.authenticatedContext('viewer').firestore();
    const author = env.authenticatedContext('author').firestore();
    const moderator = env.authenticatedContext('mod', { role: 'moderator' }).firestore();
    const publicQuery = (db, ordered = true) => {
      const constraints = [where('isPublic', '==', true), where('moderationStatus', '==', 'approved'), where('status', '==', 'active')];
      if (ordered) constraints.push(orderBy('timestamp', 'desc'));
      return query(collection(db, 'videos'), ...constraints, limit(50));
    };
    await check('guest public approved active get', () => assertSucceeds(getDoc(doc(guest, 'videos/public'))));
    await check('For You exact ordered query', () => assertSucceeds(getDocs(publicQuery(viewer))));
    await check('guest exact public query', () => assertSucceeds(getDocs(publicQuery(guest))));
    await check('constrained unordered index fallback', () => assertSucceeds(getDocs(publicQuery(guest, false))));
    await check('Lam Dong bounded candidate query', () => assertSucceeds(getDocs(publicQuery(viewer))));
    await check('Follow exact author/public query', () => assertSucceeds(getDocs(query(publicQuery(viewer), where('authorId', 'in', ['author'])))));
    await check('unconstrained old feed is denied', () => assertFails(getDocs(query(collection(viewer, 'videos'), orderBy('timestamp', 'desc'), limit(50)))));
    await check('missing isPublic predicate is denied', () => assertFails(getDocs(query(collection(guest, 'videos'), where('moderationStatus', '==', 'approved'), where('status', '==', 'active'), limit(50)))));
    for (const id of ['private', 'hidden', 'pending', 'rejected', 'legacy']) {
      await check(`outsider cannot get ${id}`, () => assertFails(getDoc(doc(viewer, `videos/${id}`))));
    }
    await check('owner get pending', () => assertSucceeds(getDoc(doc(author, 'videos/pending'))));
    await check('moderator get rejected', () => assertSucceeds(getDoc(doc(moderator, 'videos/rejected'))));
    await check('owner cannot self approve', () => assertFails(updateDoc(doc(author, 'videos/pending'), { moderationStatus: 'approved' })));
    await check('viewer cannot change moderation', () => assertFails(updateDoc(doc(viewer, 'videos/public'), { moderationStatus: 'rejected' })));
    await check('own following read', () => assertSucceeds(getDocs(collection(viewer, 'profiles/viewer/following'))));
    await check('other following read denied', () => assertFails(getDocs(collection(author, 'profiles/viewer/following'))));
    await check('guest following read denied', () => assertFails(getDocs(collection(guest, 'profiles/viewer/following'))));
    await check('excessive limit denied', () => assertFails(getDocs(query(publicQuery(viewer), limit(500)))));
    console.log(`EMULATOR CONTRACT RESULT: ${passed} PASS; not deployed Rules verification`);
  } finally { await env.cleanup(); }
}
main().catch(error => { console.error(error); process.exitCode = 1; });
