// REAL FlutterFire SDK + REAL repositories on Android, local official Emulator.
// These fictional identities/media are test fixtures, never production evidence.
// SAFETY: do not invoke this target from the main Android application project.
// Use run_follow_android_emulator.cjs and its isolated com.example.vifarm_follow_qa
// host with --no-uninstall; the main app ID must never be a test installation.
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_database/firebase_database.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:toptop_flutter/core/providers/firebase_providers.dart';
import 'package:toptop_flutter/features/auth/providers/auth_provider.dart'
    show currentUserProvider;
import 'package:toptop_flutter/features/profile/providers/profile_provider.dart';
import 'package:toptop_flutter/features/profile/repositories/profile_repository.dart';
import 'package:toptop_flutter/features/video_feed/repositories/video_repository.dart';
import 'package:toptop_flutter/features/video_feed/widgets/feed_author_avatar.dart';
import 'package:toptop_flutter/shared/widgets/follow_button.dart';

Future<({FirebaseAuth auth, FirebaseFirestore db, FirebaseDatabase rtdb})>
client(String name, String email) async {
  const project = 'demo-vifarm-follow';
  final app = await Firebase.initializeApp(
    name: name,
    options: const FirebaseOptions(
      apiKey: 'demo-key',
      appId: '1:1234567890:android:0000000000000000',
      messagingSenderId: '1234567890',
      projectId: project,
    ),
  );
  final auth = FirebaseAuth.instanceFor(app: app);
  await auth.useAuthEmulator('127.0.0.1', 9198, automaticHostMapping: false);
  await auth.signInWithEmailAndPassword(
    email: email,
    password: 'Emulator-Only-42!',
  );
  final db = FirebaseFirestore.instanceFor(app: app);
  db.useFirestoreEmulator('127.0.0.1', 8186, automaticHostMapping: false);
  db.settings = const Settings(
    persistenceEnabled: false,
    host: '127.0.0.1:8186',
    sslEnabled: false,
  );
  final rtdb = FirebaseDatabase.instanceFor(
    app: app,
    databaseURL: 'https://demo-vifarm-follow-default-rtdb.firebaseio.com',
  );
  return (auth: auth, db: db, rtdb: rtdb);
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets(
    'Real Android SDK: Follow graph, counts, feed, UI, retry and fresh session',
    (tester) async {
      final a = await client('follow-emulator-a', 'follow-a@emulator.invalid');
      final b = await client('follow-emulator-b', 'follow-b@emulator.invalid');
      final uid = a.auth.currentUser!.uid, target = b.auth.currentUser!.uid;
      final repo = ProfileRepository(
        firestore: a.db,
        database: a.rtdb,
        currentUid: () => a.auth.currentUser?.uid,
      );
      final repoB = ProfileRepository(
        firestore: b.db,
        database: b.rtdb,
        currentUid: () => b.auth.currentUser?.uid,
      );
      final feed = VideoRepository(
        firestore: a.db,
        database: a.rtdb,
        currentUid: () => a.auth.currentUser?.uid,
      );
      Future<void> checkpoint(String label) async {
        debugPrint('[FOLLOW SDK EMULATOR] $label');
      }

      expect(await repo.syncFollowCounts(uid), (followers: 0, following: 0));
      expect(await feed.getFollowingVideos(uid), isEmpty);
      await checkpoint('empty relation/count/feed are authorized server data');
      expect(
        await repo.followUser(
          currentUid: uid,
          targetUid: target,
          currentUsername: 'A',
        ),
        true,
      );
      final edge = await a.db
          .collection('profiles')
          .doc(uid)
          .collection('following')
          .doc(target)
          .get(const GetOptions(source: Source.server));
      expect(edge.metadata.isFromCache, false);
      expect(edge.data(), {'userID': target});
      final mirror = await b.db
          .collection('profiles')
          .doc(target)
          .collection('followers')
          .doc(uid)
          .get(const GetOptions(source: Source.server));
      expect(mirror.metadata.isFromCache, false);
      expect(mirror.data(), {'userID': uid});
      expect((await repo.getFollowing(uid)).single.userId, target);
      expect((await repoB.getFollowers(target)).single.userId, uid);
      expect((await repo.syncFollowCounts(uid)).following, 1);
      expect((await repoB.syncFollowCounts(target)).followers, 1);
      expect((await feed.getFollowingVideos(uid)).map((v) => v.videoId), [
        'emulator-public',
      ]);
      await checkpoint(
        'both mirrors + hydration + counts + authorized feed confirmed by server',
      );
      await Future.wait([
        repo.followUser(
          currentUid: uid,
          targetUid: target,
          currentUsername: 'A',
        ),
        ProfileRepository(
          firestore: a.db,
          database: a.rtdb,
          currentUid: () => uid,
        ).followUser(currentUid: uid, targetUid: target, currentUsername: 'A'),
      ]);
      expect((await repo.syncFollowCounts(uid)).following, 1);
      expect((await repoB.syncFollowCounts(target)).followers, 1);
      final fresh = await client(
        'follow-emulator-fresh',
        'follow-a@emulator.invalid',
      );
      expect(
        (await ProfileRepository(
          firestore: fresh.db,
          database: fresh.rtdb,
          currentUid: () => uid,
        ).syncFollowCounts(uid)).following,
        1,
      );
      await checkpoint(
        'concurrent retry stays single; new SDK session still reads relation',
      );
      final forged = a.db.batch();
      forged.set(
        a.db
            .collection('profiles')
            .doc(target)
            .collection('following')
            .doc(uid),
        {'userID': uid},
      );
      forged.set(
        a.db
            .collection('profiles')
            .doc(uid)
            .collection('followers')
            .doc(target),
        {'userID': target},
      );
      await expectLater(
        forged.commit(),
        throwsA(
          isA<FirebaseException>().having(
            (e) => e.code,
            'code',
            'permission-denied',
          ),
        ),
      );
      await expectLater(
        a.db.collection('users').doc(uid).update({'following': -1}),
        throwsA(
          isA<FirebaseException>().having(
            (e) => e.code,
            'code',
            'permission-denied',
          ),
        ),
      );
      await expectLater(
        a.db
            .collection('videos')
            .doc('emulator-private')
            .get(const GetOptions(source: Source.server)),
        throwsA(
          isA<FirebaseException>().having(
            (e) => e.code,
            'code',
            'permission-denied',
          ),
        ),
      );
      await checkpoint(
        'real SDK denied impersonation, arbitrary counter and private video',
      );
      await repo.unfollowUser(currentUid: uid, targetUid: target);
      await repo.unfollowUser(currentUid: uid, targetUid: target);
      expect((await repo.syncFollowCounts(uid)).following, 0);
      expect((await repoB.syncFollowCounts(target)).followers, 0);
      expect(await feed.getFollowingVideos(uid), isEmpty);
      await checkpoint(
        'repeated unfollow removes both mirrors, derived counts zero, feed empty',
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            firebaseAuthProvider.overrideWithValue(a.auth),
            firestoreProvider.overrideWithValue(a.db),
            realtimeDbProvider.overrideWithValue(a.rtdb),
            currentUserProvider.overrideWithValue(a.auth.currentUser),
            profileRepositoryProvider.overrideWithValue(repo),
          ],
          child: MaterialApp(
            home: Scaffold(
              body: Column(
                children: [
                  FeedAuthorAvatar(authorId: target),
                  FollowButton(targetUid: target, targetUsername: 'Emulator b'),
                ],
              ),
            ),
          ),
        ),
      );
      final container = ProviderScope.containerOf(
        tester.element(find.byType(FeedAuthorAvatar)),
      );
      await container.read(
        relationshipStatusProvider((currentUid: uid, targetUid: target)).future,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('feed-follow-plus')));
      for (var i = 0; i < 30; i++) {
        await tester.pump(const Duration(milliseconds: 100));
        if ((await repo.syncFollowCounts(uid)).following == 1) break;
      }
      await tester.pumpAndSettle();
      expect((await repo.syncFollowCounts(uid)).following, 1);
      await tester.pumpAndSettle();
      final painter =
          tester
                  .widget<CustomPaint>(
                    find.byKey(const ValueKey('feed-follow-ring')),
                  )
                  .painter!
              as FollowRingPainter;
      expect(painter.progress, 1);
      expect(find.text('Đang theo dõi'), findsOneWidget);
      await tester.tap(find.byType(FilledButton));
      for (var i = 0; i < 30; i++) {
        await tester.pump(const Duration(milliseconds: 100));
        if ((await repo.syncFollowCounts(uid)).following == 0) break;
      }
      await tester.pumpAndSettle();
      expect((await repo.syncFollowCounts(uid)).following, 0);
      await tester.pumpAndSettle();
      expect(
        (tester
                    .widget<CustomPaint>(
                      find.byKey(const ValueKey('feed-follow-ring')),
                    )
                    .painter!
                as FollowRingPainter)
            .progress,
        0,
      );
      await checkpoint(
        'actual plus/ring and shared Profile/Search button synchronize with real server writes',
      );
      await tester.pumpWidget(const SizedBox());
    },
  );
}
