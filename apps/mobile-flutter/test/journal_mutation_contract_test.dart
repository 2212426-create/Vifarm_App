import 'package:flutter_test/flutter_test.dart';
import 'package:toptop_flutter/features/farm_journal/models/journal_model.dart';
import 'package:toptop_flutter/features/farm_journal/repositories/journal_repository.dart';
import 'package:toptop_flutter/features/video_upload/repositories/video_journal_commit.dart';
import 'support/memory_firestore.dart';

// Repository transaction checks only; this double does not certify Firebase Rules.
void main() {
  final today = DateTime.now();
  final start = DateTime(
    today.year,
    today.month,
    today.day,
  ).millisecondsSinceEpoch;
  JournalModel journal({String name = 'Mùa vụ'}) => JournalModel(
    id: 'season',
    ownerId: 'owner',
    name: name,
    farmLocation: 'Lô A',
    crop: 'Cà phê',
    region: 'Lâm Đồng',
    startDate: start,
    createdAt: 1,
    privacy: 'private',
  );
  JournalEntryModel entry({
    String notes = 'Công việc đã thực hiện',
    String? video,
    String privacy = 'public',
  }) => JournalEntryModel(
    id: 'record',
    journalId: 'season',
    recordDate: start,
    postDate: 99,
    growthStage: 'Chăm sóc',
    title: 'Tưới nước',
    notes: notes,
    attachedVideoUrl: video,
    privacy: privacy,
  );

  test(
    'stable journal and entry IDs reconcile an existing create without duplicates',
    () async {
      late final MemoryFirestore db;
      db = MemoryFirestore(
        {},
        beforeRead: (path) async {
          if (path == 'journals/season' && !db.documents.containsKey(path)) {
            throw StateError(
              'Creation must not directly read a missing parent',
            );
          }
        },
      );
      final repo = JournalRepository(firestore: db, currentUid: () => 'owner');
      await repo.createJournal(journal());
      await repo.createJournal(journal());
      await repo.addJournalEntry(entry());
      await repo.addJournalEntry(entry());
      expect(db.documents.length, 2);
      expect(db.documents['journals/season']!['mutationRevision'], 1);
    },
  );
  test(
    'entry stores a canonical video ID and checks owner and public status',
    () async {
      final db = MemoryFirestore({
        'journals/season': journal().toMap(),
        'videos/clip': {
          'authorId': 'owner',
          'isPublic': true,
          'status': 'active',
          'moderationStatus': 'approved',
        },
      });
      await JournalRepository(
        firestore: db,
        currentUid: () => 'owner',
      ).addJournalEntry(entry(video: 'http://localhost:63686/#/video/clip'));
      expect(
        db.documents['journals/season/entries/record']!['attachedVideoUrl'],
        'clip',
      );
      for (final video in [
        {
          'authorId': 'other',
          'isPublic': true,
          'status': 'active',
          'moderationStatus': 'approved',
        },
        {
          'authorId': 'owner',
          'isPublic': false,
          'status': 'active',
          'moderationStatus': 'pending',
        },
      ]) {
        final denied = MemoryFirestore({
          'journals/season': journal().toMap(),
          'videos/clip': video,
        });
        await expectLater(
          JournalRepository(
            firestore: denied,
            currentUid: () => 'owner',
          ).addJournalEntry(entry(video: 'clip')),
          throwsStateError,
        );
        expect(denied.commits, 0);
        expect(
          denied.documents.containsKey('journals/season/entries/record'),
          false,
        );
      }
    },
  );
  test(
    'stale parent edit preserves the newer version and immutable fields',
    () async {
      final before = journal();
      final db = MemoryFirestore({
        'journals/season': {
          ...journal(name: 'Tên mới hơn').toMap(),
          'legacyField': 'keep',
        },
      });
      final repo = JournalRepository(firestore: db, currentUid: () => 'owner');
      await expectLater(
        repo.updateJournal(
          journal(name: 'Bản sửa cũ'),
          'owner',
          expected: before,
        ),
        throwsStateError,
      );
      expect(db.commits, 0);
      expect(db.documents['journals/season']!['name'], 'Tên mới hơn');
      expect(db.documents['journals/season']!['legacyField'], 'keep');
    },
  );
  test(
    'entry update retains original postDate and advances the parent fence',
    () async {
      final original = entry();
      final db = MemoryFirestore({
        'journals/season': journal().toMap(),
        'journals/season/entries/record': original.toMap(),
      });
      final repo = JournalRepository(firestore: db, currentUid: () => 'owner');
      await repo.updateJournalEntry(
        entry(notes: 'Ghi chú bổ sung'),
        expected: original,
      );
      expect(db.documents['journals/season/entries/record']!['postDate'], 99);
      expect(db.documents['journals/season']!['mutationRevision'], 1);
    },
  );
  test(
    'changed UID and rejected commit never leave a child without its parent update',
    () async {
      var actor = 'owner';
      final db = MemoryFirestore(
        {'journals/season': journal().toMap()},
        beforeRead: (_) async {
          actor = 'other';
        },
      );
      await expectLater(
        JournalRepository(
          firestore: db,
          currentUid: () => actor,
        ).addJournalEntry(entry()),
        throwsStateError,
      );
      expect(db.documents.length, 1);
      final rejected = MemoryFirestore({'journals/season': journal().toMap()})
        ..rejectCommit = true;
      await expectLater(
        JournalRepository(
          firestore: rejected,
          currentUid: () => 'owner',
        ).addJournalEntry(entry()),
        throwsStateError,
      );
      expect(rejected.documents.length, 1);
      expect(
        rejected.documents['journals/season']!.containsKey('mutationRevision'),
        false,
      );
    },
  );
  test(
    'parent edit retry reconciles desired fields without another revision',
    () async {
      final original = journal();
      final desired = journal(name: 'Nội dung đã lưu');
      final db = MemoryFirestore({'journals/season': original.toMap()});
      final repo = JournalRepository(firestore: db, currentUid: () => 'owner');
      await repo.updateJournal(desired, 'owner', expected: original);
      final saved = Map<String, dynamic>.from(db.documents['journals/season']!);
      await repo.updateJournal(desired, 'owner', expected: original);
      expect(db.documents['journals/season'], saved);
      expect(saved['mutationRevision'], 1);
      await expectLater(
        repo.updateJournal(
          journal(name: 'Bản sửa khác'),
          'owner',
          expected: original,
        ),
        throwsStateError,
      );
      expect(db.documents['journals/season'], saved);
    },
  );
  test(
    'entry edit retry preserves postDate, attachments and parent revision',
    () async {
      final original = entry();
      final desired = entry(notes: 'Ghi chú đã lưu');
      final db = MemoryFirestore({
        'journals/season': journal().toMap(),
        'journals/season/entries/record': original.toMap(),
      });
      final repo = JournalRepository(firestore: db, currentUid: () => 'owner');
      await repo.updateJournalEntry(desired, expected: original);
      final saved = Map<String, dynamic>.from(
        db.documents['journals/season/entries/record']!,
      );
      await repo.updateJournalEntry(desired, expected: original);
      expect(db.documents['journals/season/entries/record'], saved);
      expect(saved['postDate'], original.postDate);
      expect(db.documents['journals/season']!['mutationRevision'], 1);
      await expectLater(
        repo.updateJournalEntry(
          entry(notes: 'Bản sửa khác'),
          expected: original,
        ),
        throwsStateError,
      );
      expect(db.documents['journals/season/entries/record'], saved);
    },
  );
  test(
    'delete stops if a writer advances the parent after the preflight read',
    () async {
      final db = MemoryFirestore({
        'journals/season': journal().toMap(),
        'journals/season/entries/record': entry().toMap(),
      });
      db.beforeQuery = () async {
        db.documents['journals/season'] = {
          ...journal().toMap(),
          'mutationRevision': 1,
        };
      };
      await expectLater(
        JournalRepository(
          firestore: db,
          currentUid: () => 'owner',
        ).deleteJournal('season', 'owner'),
        throwsStateError,
      );
      expect(db.documents.length, 2);
      expect(db.commits, 0);
    },
  );
  test(
    'delete rejects a confirmation opened before a newer parent edit',
    () async {
      final db = MemoryFirestore({
        'journals/season': journal(name: 'Tên mới').toMap(),
      });
      await expectLater(
        JournalRepository(
          firestore: db,
          currentUid: () => 'owner',
        ).deleteJournal('season', 'owner', expected: journal()),
        throwsStateError,
      );
      expect(db.documents.length, 1);
      expect(db.commits, 0);
    },
  );
  test(
    'new video, analysis request and journal fence commit together',
    () async {
      final db = MemoryFirestore(
        {'journals/season': journal().toMap()},
        beforeRead: (path) async {
          if (path == 'videos/clip') {
            throw StateError('Creation must not directly read a missing video');
          }
        },
      );
      await commitVideoWithJournal(
        firestore: db,
        videoId: 'clip',
        authorId: 'owner',
        currentUid: () => 'owner',
        create: true,
        data: {
          'authorId': 'owner',
          'assetVersion': 1,
          'relatedJournalId': 'season',
        },
        analysisRequest: {
          'requestId': 'clip_v1',
          'videoId': 'clip',
          'authorId': 'owner',
          'assetVersion': 1,
          'status': 'requested',
        },
      );
      expect(db.documents['journals/season']!['mutationRevision'], 1);
      expect(db.documents.containsKey('videos/clip'), true);
      expect(db.documents.containsKey('analysis_requests/clip_v1'), true);
    },
  );
  test(
    'foreign journal link cannot create a video or analysis request',
    () async {
      final db = MemoryFirestore({
        'journals/season': {...journal().toMap(), 'ownerId': 'other'},
      });
      await expectLater(
        commitVideoWithJournal(
          firestore: db,
          videoId: 'clip',
          authorId: 'owner',
          currentUid: () => 'owner',
          create: true,
          data: {
            'authorId': 'owner',
            'assetVersion': 1,
            'relatedJournalId': 'season',
          },
        ),
        throwsStateError,
      );
      expect(db.documents.length, 1);
      expect(db.commits, 0);
    },
  );
}
