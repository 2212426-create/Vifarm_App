const fs = require('fs');
const path = require('path');
const vfToolsNodeModules = path.resolve(__dirname, '../../.dart_tool/vf21-tools/node_modules');
const testingPath = path.join(vfToolsNodeModules, '@firebase/rules-unit-testing');
const firestorePath = path.join(vfToolsNodeModules, 'firebase/firestore');

const { initializeTestEnvironment, assertSucceeds, assertFails } = require(testingPath);
const { doc, setDoc, getDoc, updateDoc, deleteDoc } = require(firestorePath);

async function runTests() {
  console.log('====================================================');
  console.log('  VIFARM FIREBASE RULES INDEPENDENT VERIFICATION    ');
  console.log('====================================================');

  const rulesPath = path.resolve(__dirname, 'firestore.production-candidate.rules');
  const rulesContent = fs.readFileSync(rulesPath, 'utf8');

  const host = process.env.FIRESTORE_EMULATOR_HOST || '127.0.0.1:8185';
  const [hostname, portStr] = host.split(':');
  const port = parseInt(portStr, 10) || 8185;

  console.log(`Loading candidate rules (${rulesContent.split('\n').length} lines)`);
  console.log(`Connecting to emulator at ${hostname}:${port}...`);

  const env = await initializeTestEnvironment({
    projectId: 'vifarm-rules-test',
    firestore: {
      host: hostname,
      port: port,
      rules: rulesContent,
    },
  });

  try {
    // Setup initial database state with Security Rules disabled (simulating DB state)
    await env.withSecurityRulesDisabled(async (ctx) => {
      const db = ctx.firestore();
      // Setup test users
      await setDoc(doc(db, 'users/buyer123'), { userId: 'buyer123', role: 'user', status: 'active' });
      await setDoc(doc(db, 'users/seller456'), { userId: 'seller456', role: 'user', status: 'active' });
      await setDoc(doc(db, 'users/user789'), { userId: 'user789', role: 'user', status: 'active' });

      // Setup profiles
      await setDoc(doc(db, 'profiles/buyer123'), { userId: 'buyer123', username: 'buyer', likes: 0 });
      await setDoc(doc(db, 'profiles/seller456'), { userId: 'seller456', username: 'seller', likes: 5 });

      // Setup store & product
      await setDoc(doc(db, 'stores/store456'), { ownerId: 'seller456', storeId: 'store456', status: 'approved' });
      await setDoc(doc(db, 'products/prod100'), { sellerId: 'seller456', listedPrice: 50000, stock: 20, status: 'active' });

      // Setup video
      await setDoc(doc(db, 'videos/video999'), { authorId: 'seller456', moderationStatus: 'approved', isPublic: true, status: 'active', totalLikes: 10 });
    });

    const buyerCtx = env.authenticatedContext('buyer123').firestore();
    const user2Ctx = env.authenticatedContext('user789').firestore();
    const guestCtx = env.unauthenticatedContext().firestore();

    console.log('\n--- TEST GROUP 1: LIKE FUNCTIONALITY ---');

    // 1.1 Read likes doc
    await assertSucceeds(getDoc(doc(guestCtx, 'likes/video999')));
    console.log('  [PASS] 1.1 Public/Guest read of likes document');

    // 1.2 Create likes doc by user1
    await assertSucceeds(setDoc(doc(buyerCtx, 'likes/video999'), { buyer123: true }));
    console.log('  [PASS] 1.2 User creates likes doc with own UID key');

    // 1.3 Add UID2 to existing likes doc
    await assertSucceeds(setDoc(doc(user2Ctx, 'likes/video999'), { user789: true }, { merge: true }));
    console.log('  [PASS] 1.3 User 2 adds own UID to existing likes doc');

    // 1.4 Increment author profile likes counter
    await assertSucceeds(updateDoc(doc(buyerCtx, 'profiles/seller456'), { likes: 6 }));
    console.log('  [PASS] 1.4 Signed-in user updates author profile likes counter');

    // 1.5 Create liked_videos entry under profile
    await assertSucceeds(setDoc(doc(buyerCtx, 'profiles/buyer123/liked_videos/video999'), { timestamp: 1700000000, authorId: 'seller456' }));
    console.log('  [PASS] 1.5 User creates entry in own profiles/liked_videos subcollection');

    // 1.6 Delete liked_videos entry (Unlike)
    await assertSucceeds(deleteDoc(doc(buyerCtx, 'profiles/buyer123/liked_videos/video999')));
    console.log('  [PASS] 1.6 User deletes entry in own profiles/liked_videos subcollection (Unlike)');

    // 1.7 Re-create liked_videos entry (Like again)
    await assertSucceeds(setDoc(doc(buyerCtx, 'profiles/buyer123/liked_videos/video999'), { timestamp: 1700000005, authorId: 'seller456' }));
    console.log('  [PASS] 1.7 User re-likes video (Like -> Unlike -> Like again verified)');

    // 1.8 Security check: User cannot update another user's profile username
    await assertFails(updateDoc(doc(buyerCtx, 'profiles/seller456'), { username: 'hacked_name' }));
    console.log('  [PASS] 1.8 Security check: User blocked from updating another user PII in profile');

    console.log('\n--- TEST GROUP 2: ORDER CHECKOUT FUNCTIONALITY ---');

    // 2.1 Read non-existent order document before creation (pre-check in transaction)
    await assertSucceeds(getDoc(doc(buyerCtx, 'orders/req123_seller456')));
    console.log('  [PASS] 2.1 Buyer reads non-existent order ID to check duplicate transaction');

    // 2.2 Read product before purchase
    await assertSucceeds(getDoc(doc(buyerCtx, 'products/prod100')));
    console.log('  [PASS] 2.2 Buyer reads product details');

    // 2.3 Create new order document
    await assertSucceeds(setDoc(doc(buyerCtx, 'orders/req123_seller456'), {
      buyerId: 'buyer123',
      sellerId: 'seller456',
      grandTotal: 80000,
      status: 'pending_seller_confirmation',
      createdAt: 1700000000,
    }));
    console.log('  [PASS] 2.3 Buyer creates order document with own buyerId');

    // 2.4 Buyer decrements product stock during checkout
    await assertSucceeds(updateDoc(doc(buyerCtx, 'products/prod100'), { stock: 18 }));
    console.log('  [PASS] 2.4 Buyer decrements product stock (stock=18)');

    // 2.5 Security check: Buyer cannot forge product price or change sellerId
    await assertFails(updateDoc(doc(buyerCtx, 'products/prod100'), { stock: 18, listedPrice: 1 }));
    console.log('  [PASS] 2.5 Security check: Buyer blocked from altering product listedPrice');

    // 2.6 Buyer writes checkout receipt under carts
    await assertSucceeds(setDoc(doc(buyerCtx, 'carts/buyer123/checkouts/req123'), {
      buyerId: 'buyer123',
      orderIds: ['req123_seller456'],
      createdAt: 1700000000,
    }));
    console.log('  [PASS] 2.6 Buyer writes checkout receipt under carts/buyer123/checkouts');

    // 2.7 Read order document by buyer (owner)
    await assertSucceeds(getDoc(doc(buyerCtx, 'orders/req123_seller456')));
    console.log('  [PASS] 2.7 Buyer reads own created order document');

    // 2.8 Security check: Unrelated user cannot read buyer's order
    await assertFails(getDoc(doc(user2Ctx, 'orders/req123_seller456')));
    console.log('  [PASS] 2.8 Security check: Unrelated user blocked from reading private order document');

    console.log('\n====================================================');
    console.log('  ALL FIRESTORE SECURITY RULES VERIFICATIONS PASSED! ');
    console.log('====================================================');

  } catch (err) {
    console.error('\n[FAIL] Test suite failed with error:', err);
    process.exit(1);
  } finally {
    await env.cleanup();
  }
}

runTests();
