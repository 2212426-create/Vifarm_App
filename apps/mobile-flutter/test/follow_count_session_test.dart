import 'dart:async';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:toptop_flutter/features/profile/providers/profile_provider.dart';
import 'package:toptop_flutter/features/profile/repositories/profile_repository.dart';
import 'follow_system_hotfix_test.dart' show NoRtdb;
import 'support/memory_firestore.dart';

class CountUser implements User {
  CountUser(this.uid);
  @override
  final String uid;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class CountRepository implements ProfileRepository {
  final feeds = <StreamController<int>>[];
  var cancellations = 0;
  @override
  Stream<int> watchFollowCount(String uid, String relation) {
    final feed = StreamController<int>(onCancel: () => cancellations++);
    feeds.add(feed);
    return feed.stream;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  for (final changed in [false, true]) {
    test('late Firestore denial: session changed=$changed', () async {
      String? actor = 'buyer';
      final response = Completer<void>();
      final entered = Completer<void>();
      final database = MemoryFirestore(
        {},
        beforeQuery: () {
          entered.complete();
          return response.future;
        },
      );
      final repository = ProfileRepository(
        firestore: database,
        database: NoRtdb(),
        currentUid: () => actor,
      );
      final errors = <Object>[];
      final done = Completer<void>();
      repository
          .watchFollowCount('seller', 'followers')
          .listen(
            (_) {},
            onError: (Object e) => errors.add(e),
            onDone: done.complete,
          );
      await entered.future;
      if (changed) actor = null;
      response.completeError(
        FirebaseException(plugin: 'cloud_firestore', code: 'permission-denied'),
      );
      await done.future;
      expect(errors, changed ? isEmpty : hasLength(1));
    });
  }
  test(
    'count queries wait for session and cancel on logout/account switch',
    () async {
      final sessions = StreamController<User?>();
      final repository = CountRepository();
      final container = ProviderContainer(
        overrides: [
          followSessionProvider.overrideWith((ref) => sessions.stream),
          profileRepositoryProvider.overrideWithValue(repository),
        ],
      );
      const key = (uid: 'viewed-profile', relation: 'followers');
      final subscription = container.listen(
        followCountProvider(key),
        (_, _) {},
      );
      Future<void> tick() => Future<void>.delayed(Duration.zero);
      await tick();
      expect(repository.feeds, isEmpty);
      sessions.add(CountUser('buyer'));
      await tick();
      repository.feeds.single.add(5);
      expect(await container.read(followCountProvider(key).future), 5);
      sessions.add(null);
      await tick();
      expect(repository.cancellations, 1);
      await expectLater(
        container.read(followCountProvider(key).future),
        throwsA(isA<FirebaseAuthException>()),
      );
      expect(container.read(followCountProvider(key)).hasError, isTrue);
      expect(
        container
            .read(followCountProvider(key))
            .when(
              data: (value) => '$value',
              loading: () => 'loading',
              error: (_, _) => 'unavailable',
            ),
        'unavailable',
      );
      sessions.add(CountUser('seller'));
      await tick();
      expect(repository.feeds, hasLength(2));
      repository.feeds.last.add(2);
      expect(await container.read(followCountProvider(key).future), 2);
      subscription.close();
      container.dispose();
      for (final feed in repository.feeds) {
        await feed.close();
      }
      await sessions.close();
    },
  );
}
