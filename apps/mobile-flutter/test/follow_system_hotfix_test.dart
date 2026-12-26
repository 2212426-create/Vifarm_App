import 'dart:async';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_database/firebase_database.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:toptop_flutter/features/auth/models/profile_model.dart';
import 'package:toptop_flutter/features/profile/providers/profile_provider.dart';
import 'package:toptop_flutter/features/profile/repositories/profile_repository.dart';
import 'package:toptop_flutter/features/video_feed/repositories/video_repository.dart';
import 'marketplace_stabilization_test.dart' show TestBuyer;
import 'support/memory_firestore.dart';
import 'video_feed_permission_test.dart' show FeedDb;

class NoRtdb implements FirebaseDatabase {
  @override
  dynamic noSuchMethod(Invocation i) =>
      throw StateError('No network in unit boundary');
}

class ObservedConnections implements ProfileRepository {
  final requests = <String>[];
  @override
  Stream<List<ProfileModel>> watchConnections(
    String uid,
    String relation,
    int limit,
  ) {
    requests.add('$uid/$relation/$limit');
    return Stream.value([ProfileModel(userId: uid, username: 'route owner')]);
  }

  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

void main() {
  test(
    'More than 300 followed authors stay in bounded secure query chunks',
    () async {
      final db = FeedDb();
      final ids = List.generate(301, (i) => 'author-$i');
      final repo = VideoRepository(
        firestore: db,
        database: NoRtdb(),
        currentUid: () => 'viewer',
      );
      expect(
        await repo.getVideosForAuthors('viewer', [
          ...ids,
          ids.first,
          'dump',
          '',
        ]),
        isEmpty,
      );
      expect(db.reads, hasLength(11));
      final queried = <String>{};
      for (final request in db.reads) {
        expect(request.maximum, 50);
        expect(request.filters['isPublic'], true);
        expect(request.filters['moderationStatus'], 'approved');
        expect(request.filters['status'], 'active');
        final chunk = List<String>.from(request.filters['authorId'] as List);
        expect(chunk.length, lessThanOrEqualTo(30));
        queried.addAll(chunk);
      }
      expect(queried, ids.toSet());
    },
  );
  test(
    'Auth restoration gates relation queries; sign-out errors instead of stale list',
    () async {
      final sessions = StreamController<User?>();
      final repo = ObservedConnections();
      final c = ProviderContainer(
        overrides: [
          followSessionProvider.overrideWith((ref) => sessions.stream),
          profileRepositoryProvider.overrideWithValue(repo),
        ],
      );
      const key = (uid: 'viewed-profile', relation: 'following', limit: 50);
      final sub = c.listen(connectionListProvider(key), (_, _) {});
      await Future<void>.delayed(Duration.zero);
      expect(repo.requests, isEmpty);
      sessions.add(TestBuyer());
      await Future<void>.delayed(Duration.zero);
      expect(
        (await c.read(connectionListProvider(key).future)).single.userId,
        'viewed-profile',
      );
      expect(repo.requests, ['viewed-profile/following/50']);
      sessions.add(null);
      await Future<void>.delayed(Duration.zero);
      await expectLater(
        c.read(connectionListProvider(key).future),
        throwsA(isA<FirebaseAuthException>()),
      );
      sessions.add(TestBuyer());
      await Future<void>.delayed(Duration.zero);
      expect(
        (await c.read(connectionListProvider(key).future)).single.userId,
        'viewed-profile',
      );
      expect(repo.requests, hasLength(2));
      sub.close();
      c.dispose();
      await sessions.close();
    },
  );
  test(
    'One malformed/missing profile does not erase valid connections',
    () async {
      final db = MemoryFirestore({
        'profiles/a/following/good': {'userID': 'good'},
        'profiles/a/following/bad': {'userID': 'bad'},
        'profiles/a/following/missing': {},
        'profiles/good': {'username': 'valid'},
        'profiles/bad': {'username': 123},
      });
      final repo = ProfileRepository(
        firestore: db,
        database: NoRtdb(),
        currentUid: () => 'a',
      );
      final rows = await repo.getFollowing('a');
      expect(rows, hasLength(3));
      expect(rows.first.username, 'valid');
      expect((rows[1] as UnavailableFollowProfile).reason, 'invalid-data');
      expect((rows[2] as UnavailableFollowProfile).reason, 'missing');
    },
  );
  test(
    'Counter refresh reads authoritative relations, ignores sentinel, never mutates profiles',
    () async {
      final db = MemoryFirestore({
        'profiles/a': {'followers': 999},
        'profiles/a/followers/b': {'userID': 'b'},
        'profiles/a/followers/dump': {},
        'profiles/a/following/c': {'userID': 'c'},
      });
      final repo = ProfileRepository(
        firestore: db,
        database: NoRtdb(),
        currentUid: () => 'a',
      );
      expect(await repo.syncFollowCounts('a'), (followers: 1, following: 1));
      expect(db.documents['profiles/a']!['followers'], 999);
      expect(db.commits, 0);
    },
  );
  test(
    'Self, sentinel and actor spoof cannot start a Follow mutation',
    () async {
      final db = MemoryFirestore({});
      final repo = ProfileRepository(
        firestore: db,
        database: NoRtdb(),
        currentUid: () => 'a',
      );
      expect(
        await repo.followUser(
          currentUid: 'a',
          targetUid: 'a',
          currentUsername: 'A',
        ),
        false,
      );
      expect(
        await repo.followUser(
          currentUid: 'a',
          targetUid: 'dump',
          currentUsername: 'A',
        ),
        false,
      );
      await expectLater(
        repo.followUser(
          currentUid: 'other',
          targetUid: 'b',
          currentUsername: 'X',
        ),
        throwsStateError,
      );
      expect(db.commits, 0);
    },
  );
}
