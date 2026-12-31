import 'package:firebase_database/firebase_database.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:toptop_flutter/features/profile/repositories/profile_repository.dart';
import 'package:toptop_flutter/features/profile/models/profile_bio_preimage.dart';
import 'support/memory_firestore.dart';

class _NoDatabase extends Fake implements FirebaseDatabase {}

void main() {
  test(
    'concurrent biography edit fails preimage comparison without overwriting newer content',
    () async {
      final db = MemoryFirestore({
        'profiles/u': {'bio': 'newer content'},
      });
      final repo = ProfileRepository(
        firestore: db,
        database: _NoDatabase(),
        currentUid: () => 'u',
      );
      await expectLater(
        repo.updateBio(
          'u',
          'TEST',
          expected: const ProfileBioPreimage(hasField: true, value: 'old'),
        ),
        throwsStateError,
      );
      expect(db.documents['profiles/u']!['bio'], 'newer content');
      expect(db.commits, 0);
    },
  );
  test(
    'birthdate updates only private account, preserving public profile and unknown fields',
    () async {
      final db = MemoryFirestore({
        'users/u': {'birthdate': '', 'legacy': 123},
        'profiles/u': {'bio': 'original', 'birthdate': ''},
      });
      final repo = ProfileRepository(
        firestore: db,
        database: _NoDatabase(),
        currentUid: () => 'u',
      );
      await repo.updateBirthdate(uid: 'u', birthdate: '29/02/2000');
      expect(db.documents['users/u']!['birthdate'], '29/02/2000');
      expect(db.documents['users/u']!['legacy'], 123);
      expect(db.documents['profiles/u'], {'bio': 'original', 'birthdate': ''});
    },
  );
  test('wrong UID and invalid calendar date stop before commit', () async {
    final db = MemoryFirestore({
      'users/u': {'birthdate': ''},
      'profiles/u': {'bio': 'original'},
    });
    final repo = ProfileRepository(
      firestore: db,
      database: _NoDatabase(),
      currentUid: () => 'u',
    );
    await expectLater(repo.updateBio('other', 'draft'), throwsStateError);
    await expectLater(
      repo.updateBirthdate(uid: 'u', birthdate: '31/02/2000'),
      throwsStateError,
    );
    expect(db.commits, 0);
  });
  test(
    'session change during the private read cannot commit the old user draft',
    () async {
      var uid = 'u';
      final db = MemoryFirestore(
        {
          'users/u': {'birthdate': ''},
        },
        beforeRead: (_) async {
          uid = 'other';
        },
      );
      final repo = ProfileRepository(
        firestore: db,
        database: _NoDatabase(),
        currentUid: () => uid,
      );
      await expectLater(
        repo.updateBirthdate(uid: 'u', birthdate: '29/02/2000'),
        throwsStateError,
      );
      expect(db.documents['users/u']!['birthdate'], '');
      expect(db.commits, 0);
    },
  );
  test(
    'clearing biography does not touch account PII or other profile fields',
    () async {
      final db = MemoryFirestore({
        'users/u': {'birthdate': '29/02/2000'},
        'profiles/u': {'bio': 'old', 'fullname': 'keep'},
      });
      await ProfileRepository(
        firestore: db,
        database: _NoDatabase(),
        currentUid: () => 'u',
      ).updateBio('u', '');
      expect(db.documents['profiles/u'], {'bio': '', 'fullname': 'keep'});
      expect(db.documents['users/u']!['birthdate'], '29/02/2000');
    },
  );
}
