// ignore_for_file: subtype_of_sealed_class
import 'dart:async';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:toptop_flutter/features/saved_techniques/repositories/saved_techniques_repository.dart';
import 'support/memory_firestore.dart';

class LibraryStreams extends Fake implements FirebaseFirestore {
  final data = MemoryFirestore({
    'users/reader/saved_techniques/v': {'videoId': 'v', 'savedAt': 1},
  });
  final saved = StreamController<QuerySnapshot<Map<String, dynamic>>>();
  final video = StreamController<DocumentSnapshot<Map<String, dynamic>>>();
  @override
  CollectionReference<Map<String, dynamic>> collection(String path) =>
      _Collection(this, path);
  Future<void> emitSaved() async =>
      saved.add(await data.collection('users/reader/saved_techniques').get());
  Future<void> emitVideo(Map<String, dynamic> value) async {
    data.documents['videos/v'] = value;
    video.add(await data.collection('videos').doc('v').get());
  }

  Future<void> close() async {
    await saved.close();
    await video.close();
  }
}

class _Collection extends Fake
    implements CollectionReference<Map<String, dynamic>> {
  final LibraryStreams db;
  @override
  final String path;
  _Collection(this.db, this.path);
  @override
  DocumentReference<Map<String, dynamic>> doc([String? id]) =>
      _Reference(db, '$path/$id');
  @override
  Query<Map<String, dynamic>> orderBy(
    Object field, {
    bool descending = false,
  }) => this;
  @override
  Stream<QuerySnapshot<Map<String, dynamic>>> snapshots({
    bool includeMetadataChanges = false,
    ListenSource source = ListenSource.defaultSource,
  }) => db.saved.stream;
}

class _Reference extends Fake
    implements DocumentReference<Map<String, dynamic>> {
  final LibraryStreams db;
  @override
  final String path;
  _Reference(this.db, this.path);
  @override
  CollectionReference<Map<String, dynamic>> collection(String name) =>
      _Collection(db, '$path/$name');
  @override
  Stream<DocumentSnapshot<Map<String, dynamic>>> snapshots({
    bool includeMetadataChanges = false,
    ListenSource source = ListenSource.defaultSource,
  }) => db.video.stream;
}

const publicVideo = <String, dynamic>{
  'authorId': 'seller',
  'status': 'active',
  'moderationStatus': 'approved',
  'isPublic': true,
  'videoUri': '',
  'timestamp': 1,
};

Future<void> flush() => Future<void>.delayed(Duration.zero);

void main() {
  test('late source data cannot cross a changed library UID', () async {
    var uid = 'reader';
    final db = LibraryStreams();
    final values = <List<SavedTechniqueEntry>>[], errors = <Object>[];
    final sub = SavedTechniquesRepository(
      firestore: db,
      currentUid: () => uid,
    ).watchSavedEntries('reader').listen(values.add, onError: errors.add);
    await db.emitSaved();
    await flush();
    await db.emitVideo(publicVideo);
    await flush();
    final count = values.length;
    uid = 'other';
    await db.emitVideo({
      ...publicVideo,
      'authorId': 'reader',
      'isPublic': false,
      'description': 'Private old owner',
    });
    await flush();
    expect(values.length, count);
    expect(errors, isNotEmpty);
    await sub.cancel();
    expect(db.video.hasListener, false);
    await db.close();
  });
  test(
    'source privacy revocation and permission denial remove previously visible metadata',
    () async {
      final db = LibraryStreams();
      final events = <List<SavedTechniqueEntry>>[];
      final subscription = SavedTechniquesRepository(
        firestore: db,
        currentUid: () => 'reader',
      ).watchSavedEntries('reader').listen(events.add);
      await db.emitSaved();
      await flush();
      await db.emitVideo({...publicVideo, 'description': 'Public fixture'});
      await flush();
      expect(events.last.single.video?.description, 'Public fixture');
      await db.emitVideo({
        ...publicVideo,
        'isPublic': false,
        'description': 'Private fixture',
      });
      await flush();
      expect(events.last.single.video, isNull);
      expect(events.last.single.message, isNot(contains('Private fixture')));
      db.video.addError(
        FirebaseException(plugin: 'cloud_firestore', code: 'permission-denied'),
      );
      await flush();
      expect(events.last.single.video, isNull);
      expect(events.last.single.message, contains('quyền'));
      await subscription.cancel();
      await db.close();
    },
  );
  test(
    'malformed saved source becomes unavailable, then recovers without losing its reference',
    () async {
      final db = LibraryStreams();
      final events = <List<SavedTechniqueEntry>>[];
      final uncaught = <Object>[];
      List<SavedTechniqueEntry>? unavailable;
      await runZonedGuarded(
        () async {
          final subscription = SavedTechniquesRepository(
            firestore: db,
            currentUid: () => 'reader',
          ).watchSavedEntries('reader').listen(events.add);
          await db.emitSaved();
          await flush();
          await db.emitVideo({...publicVideo, 'timestamp': {}});
          await flush();
          unavailable = events.last;
          await db.emitVideo(publicVideo);
          await flush();
          await subscription.cancel();
        },
        (error, stack) {
          uncaught.add(error);
        },
      );
      await db.close();
      expect(uncaught, isEmpty);
      expect(unavailable!.single.id, 'v');
      expect(unavailable!.single.video, isNull);
      expect(unavailable!.single.message, isNot(contains('Đang tải')));
      expect(events.last.single.video?.videoId, 'v');
    },
  );

  test(
    'removal and consumer disposal release source and saved listeners',
    () async {
      final db = LibraryStreams();
      final events = <List<SavedTechniqueEntry>>[];
      final subscription = SavedTechniquesRepository(
        firestore: db,
        currentUid: () => 'reader',
      ).watchSavedEntries('reader').listen(events.add);
      await db.emitSaved();
      await flush();
      expect(db.video.hasListener, isTrue);
      db.data.documents.remove('users/reader/saved_techniques/v');
      await db.emitSaved();
      await flush();
      expect(events.last, isEmpty);
      expect(db.video.hasListener, isFalse);
      await subscription.cancel();
      expect(db.saved.hasListener, isFalse);
      await db.close();
    },
  );
}
