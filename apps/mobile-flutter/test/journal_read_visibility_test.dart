import 'dart:async';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:toptop_flutter/features/farm_journal/repositories/journal_repository.dart';
import 'support/memory_firestore.dart';
import 'package:toptop_flutter/features/auth/providers/auth_provider.dart';
import 'package:toptop_flutter/features/farm_journal/models/journal_model.dart';

class JournalListeners extends Fake implements JournalRepository {
  int active = 0;
  int entryActive = 0;
  final entryStarted = Completer<void>();
  Stream<T> tracked<T>(T value, {bool entry = false}) {
    late StreamController<T> controller;
    controller = StreamController<T>(
      onListen: () {
        active++;
        if (entry) {
          entryActive++;
          if (!entryStarted.isCompleted) entryStarted.complete();
        }
        controller.add(value);
      },
      onCancel: () {
        active--;
        if (entry) entryActive--;
      },
    );
    return controller.stream;
  }

  @override
  Stream<List<JournalModel>> watchUserJournals(String uid) => tracked([]);
  @override
  Stream<List<JournalModel>> watchPublicJournals() => tracked([]);
  @override
  Stream<JournalModel?> watchJournalDetail(String id) => tracked(null);
  @override
  Stream<List<JournalEntryModel>> watchJournalEntries(String id) =>
      tracked([], entry: true);
}

Map<String, Map<String, dynamic>> journalFixture({String privacy = 'public'}) =>
    {
      'journals/j': {
        'id': 'j',
        'ownerId': 'owner',
        'name': 'Fixture',
        'privacy': privacy,
        'createdAt': 1,
      },
      for (final value in ['public', 'private'])
        'journals/j/entries/$value': {
          'id': value,
          'journalId': 'j',
          'privacy': value,
          'title': 'Text fixture',
          'recordDate': 1,
          'postDate': 1,
        },
    };

void main() {
  test(
    'nonowner public lists and entries reject unconfirmed cached data',
    () async {
      final db = MemoryFirestore(journalFixture())..fromCache = true;
      final repo = JournalRepository(firestore: db, currentUid: () => 'reader');
      final unavailable = throwsA(
        isA<FirebaseException>().having((e) => e.code, 'code', 'unavailable'),
      );
      await expectLater(repo.watchPublicJournals().first, unavailable);
      await expectLater(repo.watchUserJournals('owner').first, unavailable);
      await expectLater(repo.watchJournalEntries('j').first, unavailable);
      expect(db.commits, 0);
    },
  );

  test(
    'own cached journals remain readable; other profiles query only public journals',
    () async {
      final db = MemoryFirestore(journalFixture(privacy: 'private'))
        ..fromCache = true;
      final repo = JournalRepository(firestore: db, currentUid: () => 'owner');
      expect((await repo.watchUserJournals('owner').first).single.id, 'j');
      db.fromCache = false;
      expect(
        await JournalRepository(
          firestore: db,
          currentUid: () => 'reader',
        ).watchUserJournals('owner').first,
        isEmpty,
      );
      expect(db.commits, 0);
    },
  );

  test('late list results cannot cross account boundaries', () async {
    for (final publicList in [true, false]) {
      String? uid = 'owner';
      final db = MemoryFirestore(journalFixture());
      db.beforeQuery = () async {
        uid = 'reader';
      };
      final repo = JournalRepository(firestore: db, currentUid: () => uid);
      await expectLater(
        (publicList
                ? repo.watchPublicJournals()
                : repo.watchUserJournals('owner'))
            .first,
        throwsStateError,
      );
      expect(db.commits, 0);
    }
  });
  test('revoked journal authorization cancels its entry listener', () async {
    final parent = StreamController<JournalModel?>();
    final repository = JournalListeners();
    final container = ProviderContainer(
      overrides: [
        journalRepositoryProvider.overrideWithValue(repository),
        currentUserProvider.overrideWithValue(null),
        journalDetailStreamProvider('j').overrideWith((ref) => parent.stream),
      ],
    );
    final revoked = Completer<void>();
    final subscription = container.listen(journalEntriesStreamProvider('j'), (
      _,
      next,
    ) {
      if (next.hasError && !revoked.isCompleted) revoked.complete();
    });
    addTearDown(() async {
      subscription.close();
      container.dispose();
      await parent.close();
    });
    await container.pump();
    expect(repository.entryActive, 0);
    parent.add(JournalModel.fromMap(journalFixture()['journals/j']!, 'j'));
    await repository.entryStarted.future.timeout(const Duration(seconds: 2));
    await container.pump();
    expect(repository.entryActive, 1);
    parent.addError(
      FirebaseException(plugin: 'cloud_firestore', code: 'permission-denied'),
    );
    await revoked.future.timeout(const Duration(seconds: 2));
    await container.pump();
    expect(repository.entryActive, 0);
    expect(container.read(journalEntriesStreamProvider('j')).hasError, isTrue);
  });

  test(
    'journal providers release listeners and never attach entries without an authorized parent',
    () async {
      final repository = JournalListeners();
      final container = ProviderContainer(
        overrides: [
          journalRepositoryProvider.overrideWithValue(repository),
          currentUserProvider.overrideWithValue(null),
        ],
      );
      addTearDown(container.dispose);
      final subscriptions = [
        container.listen(userJournalsStreamProvider('owner'), (_, _) {}),
        container.listen(publicJournalsStreamProvider, (_, _) {}),
        container.listen(journalDetailStreamProvider('j'), (_, _) {}),
        container.listen(journalEntriesStreamProvider('j'), (_, _) {}),
      ];
      await container.pump();
      expect(repository.active, 3);
      for (final subscription in subscriptions) {
        subscription.close();
      }
      await container.pump();
      expect(repository.active, 0);
    },
  );
  for (final uid in ['owner', 'reader', null]) {
    test(
      'journal entry read query follows visibility for ${uid ?? "guest"}',
      () async {
        final db = MemoryFirestore(journalFixture());
        final entries = await JournalRepository(
          firestore: db,
          currentUid: () => uid,
        ).watchJournalEntries('j').first;
        expect(
          entries.map((entry) => entry.id),
          unorderedEquals(uid == 'owner' ? ['public', 'private'] : ['public']),
        );
        expect(db.commits, 0);
      },
    );
  }
  test(
    'public child never makes a private parent readable to another user',
    () async {
      final db = MemoryFirestore(journalFixture(privacy: 'private'));
      await expectLater(
        JournalRepository(
          firestore: db,
          currentUid: () => 'reader',
        ).watchJournalEntries('j').first,
        throwsA(
          isA<FirebaseException>().having(
            (error) => error.code,
            'code',
            'permission-denied',
          ),
        ),
      );
      expect(db.commits, 0);
    },
  );
  test(
    'account switch during journal authorization cannot publish the previous account entries',
    () async {
      String? uid = 'owner';
      final db = MemoryFirestore(
        journalFixture(),
        beforeRead: (path) async {
          if (path == 'journals/j') uid = 'reader';
        },
      );
      await expectLater(
        JournalRepository(
          firestore: db,
          currentUid: () => uid,
        ).watchJournalEntries('j').first,
        throwsStateError,
      );
      expect(db.commits, 0);
    },
  );
}
