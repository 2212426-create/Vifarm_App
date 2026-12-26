import 'dart:async';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:toptop_flutter/features/saved_techniques/repositories/saved_techniques_repository.dart';
import 'package:toptop_flutter/features/video_feed/models/video_model.dart';
import 'support/memory_firestore.dart';

void main() {
  const path = 'users/buyer/saved_techniques/video';
  const source = <String, dynamic>{
    'authorId': 'seller',
    'status': 'active',
    'moderationStatus': 'approved',
    'isPublic': true,
  };
  final video = VideoModel(
    videoId: 'video',
    videoUri: '',
    authorId: 'seller',
    timestamp: 1,
    description: 'Source content must not be copied into the bookmark',
    crop: 'fruit',
    growthStage: 'harvest',
  );

  setUp(() => SharedPreferences.setMockInitialValues({}));

  test(
    'removing while initial save is pending leaves Firebase and cache unsaved',
    () async {
      final gate = Completer<void>();
      final reading = Completer<void>();
      var blocked = false;
      final db = MemoryFirestore(
        {
          'videos/video': {...source},
        },
        beforeRead: (readPath) async {
          if (readPath == path && !blocked) {
            blocked = true;
            reading.complete();
            await gate.future;
          }
        },
      );
      final repo = SavedTechniquesRepository(
        firestore: db,
        currentUid: () => 'buyer',
      );
      final saving = repo.toggleSaveTechnique(userId: 'buyer', video: video);
      await reading.future;
      final removing = repo.removeSavedTechnique('buyer', 'video');
      await Future<void>.delayed(Duration.zero);
      gate.complete();
      await saving;
      await removing;
      expect(db.documents.containsKey(path), false);
      expect(
        (await SharedPreferences.getInstance()).getBool(
          'saved_tech_buyer_video',
        ),
        false,
      );
    },
  );

  test(
    'concurrent save taps share one transaction and a later tap can unsave',
    () async {
      final db = MemoryFirestore({
        'videos/video': {...source},
      });
      final repository = SavedTechniquesRepository(
        firestore: db,
        currentUid: () => 'buyer',
      );
      final results = await Future.wait([
        repository.toggleSaveTechnique(userId: 'buyer', video: video),
        repository.toggleSaveTechnique(userId: 'buyer', video: video),
      ]);
      expect(results, [true, true]);
      expect(db.commits, 1);
      expect(
        await repository.toggleSaveTechnique(userId: 'buyer', video: video),
        false,
      );
      expect(db.commits, 2);
    },
  );
  test(
    'explicit rapid intents finish at the final Firebase and cache state',
    () async {
      for (final desired in [
        [true, false, true, false],
        [true, false, true],
      ]) {
        final db = MemoryFirestore({
          'videos/video': {...source},
        });
        final repo = SavedTechniquesRepository(
          firestore: db,
          currentUid: () => 'buyer',
        );
        await Future.wait([
          for (final saved in desired)
            repo.setSavedTechnique(
              userId: 'buyer',
              videoId: 'video',
              saved: saved,
            ),
        ]);
        expect(db.documents.containsKey(path), desired.last);
        expect(
          (await SharedPreferences.getInstance()).getBool(
            'saved_tech_buyer_video',
          ),
          desired.last,
        );
      }
    },
  );

  test(
    'save writes only reference contract; unsave and account isolation',
    () async {
      final db = MemoryFirestore({
        'videos/video': {...source},
      });
      final repository = SavedTechniquesRepository(
        firestore: db,
        currentUid: () => 'buyer',
      );
      expect(
        await repository.toggleSaveTechnique(userId: 'buyer', video: video),
        isTrue,
      );
      expect(db.documents[path]!.keys, unorderedEquals(['videoId', 'savedAt']));
      expect(db.documents[path]!['videoId'], 'video');
      expect(db.documents[path]!['savedAt'], isA<int>());
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getBool('saved_tech_buyer_video'), isTrue);
      expect(prefs.getBool('saved_tech_other_video'), isNull);
      expect(
        await repository.toggleSaveTechnique(userId: 'buyer', video: video),
        isFalse,
      );
      expect(db.documents.containsKey(path), isFalse);
      expect(prefs.getBool('saved_tech_buyer_video'), isFalse);
    },
  );

  test('rejected write never marks local bookmark as saved', () async {
    final db = MemoryFirestore({
      'videos/video': {...source},
    })..rejectCommit = true;
    final repository = SavedTechniquesRepository(
      firestore: db,
      currentUid: () => 'buyer',
    );
    await expectLater(
      repository.toggleSaveTechnique(userId: 'buyer', video: video),
      throwsStateError,
    );
    expect(db.documents.containsKey(path), isFalse);
    expect(
      (await SharedPreferences.getInstance()).getBool('saved_tech_buyer_video'),
      isNull,
    );
  });
  test(
    'failed bookmark transaction releases its in-flight key for a later retry',
    () async {
      final db = MemoryFirestore({
        'videos/video': {...source},
      })..rejectCommit = true;
      final repository = SavedTechniquesRepository(
        firestore: db,
        currentUid: () => 'buyer',
      );
      await expectLater(
        repository.toggleSaveTechnique(userId: 'buyer', video: video),
        throwsStateError,
      );
      db.rejectCommit = false;
      expect(
        await repository.toggleSaveTechnique(userId: 'buyer', video: video),
        true,
      );
      expect(db.commits, 1);
    },
  );
  test(
    'withdrawn sources cannot be saved but an existing bookmark can always be removed',
    () async {
      for (final change in [
        <String, dynamic>{'isPublic': false},
        {'status': 'hidden'},
        {'status': 'deleted'},
        {'moderationStatus': 'pending'},
        null,
      ]) {
        final db = MemoryFirestore({
          if (change != null) 'videos/video': {...source, ...change},
        });
        final repository = SavedTechniquesRepository(
          firestore: db,
          currentUid: () => 'buyer',
        );
        await expectLater(
          repository.toggleSaveTechnique(userId: 'buyer', video: video),
          throwsStateError,
        );
        expect(db.commits, 0);
        db.documents[path] = {'videoId': 'video', 'savedAt': 1};
        expect(
          await repository.toggleSaveTechnique(userId: 'buyer', video: video),
          false,
        );
        expect(db.documents.containsKey(path), false);
      }
    },
  );
  test(
    'account switch while bookmark transaction reads leaves data and local cache unchanged',
    () async {
      String? uid = 'buyer';
      final db = MemoryFirestore(
        {
          'videos/video': {...source},
        },
        beforeRead: (readPath) async {
          if (readPath == path) uid = 'other';
        },
      );
      final repository = SavedTechniquesRepository(
        firestore: db,
        currentUid: () => uid,
      );
      await expectLater(
        repository.toggleSaveTechnique(userId: 'buyer', video: video),
        throwsStateError,
      );
      expect(db.commits, 0);
      expect(
        (await SharedPreferences.getInstance()).getBool(
          'saved_tech_buyer_video',
        ),
        isNull,
      );
      await expectLater(
        repository.removeSavedTechnique('buyer', 'video'),
        throwsStateError,
      );
    },
  );
}
