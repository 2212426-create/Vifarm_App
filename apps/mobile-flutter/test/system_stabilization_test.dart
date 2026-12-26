// Repository callback and provider regression tests, not production E2E.
// ignore_for_file: subtype_of_sealed_class
import 'dart:async';
import 'dart:typed_data';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:image_picker/image_picker.dart';
import 'package:toptop_flutter/core/services/cloudinary_media_service.dart';
import 'package:toptop_flutter/features/auth/repositories/auth_repository.dart';
import 'package:toptop_flutter/features/auth/providers/auth_provider.dart';
import 'package:toptop_flutter/features/comments/models/comment_model.dart';
import 'package:toptop_flutter/features/comments/repositories/comment_repository.dart';
import 'package:toptop_flutter/features/comments/providers/comment_provider.dart';
import 'package:toptop_flutter/features/comments/widgets/comment_bottom_sheet.dart';
import 'package:toptop_flutter/features/farm_journal/repositories/journal_repository.dart';
import 'package:toptop_flutter/features/near_me/repositories/weather_repository.dart';
import 'package:toptop_flutter/features/profile/repositories/profile_repository.dart';
import 'package:toptop_flutter/features/video_feed/models/video_model.dart';
import 'package:toptop_flutter/features/video_feed/models/video_access.dart';
import 'package:toptop_flutter/features/video_feed/providers/video_provider.dart';
import 'package:toptop_flutter/features/video_feed/repositories/video_repository.dart';
import 'package:toptop_flutter/features/video_upload/providers/upload_provider.dart';
import 'package:toptop_flutter/features/video_upload/repositories/upload_repository.dart';
import 'support/memory_firestore.dart';
import 'package:toptop_flutter/features/profile/providers/profile_provider.dart';
import 'transaction_integrity_test.dart' show NoNetworkDatabase;
import 'video_feed_permission_test.dart' show FeedUser;

class BatchDb extends MemoryFirestore {
  final writes = <String, Map<String, dynamic>>{};
  BatchDb(super.documents);
  @override
  WriteBatch batch() => _Batch(this);
}

class _Batch implements WriteBatch {
  final BatchDb db;
  final data = <String, Map<String, dynamic>>{};
  final deleted = <String>[];
  _Batch(this.db);
  @override
  void set<T>(DocumentReference<T> ref, T value, [SetOptions? options]) {
    data[ref.path] = Map<String, dynamic>.from(value as Map);
  }

  @override
  void update<T>(DocumentReference<T> ref, T value) {
    data[ref.path] = {
      ...?db.documents[ref.path],
      ...Map<String, dynamic>.from(value as Map),
    };
  }

  @override
  void delete(DocumentReference ref) {
    deleted.add(ref.path);
  }

  @override
  Future<void> commit() async {
    if (db.rejectCommit) throw StateError('Denied batch');
    db.writes.addAll(data);
    db.documents.addAll(data);
    for (final path in deleted) {
      db.documents.remove(path);
    }
  }

  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class UserAuth implements FirebaseAuth {
  int signsOut = 0;
  @override
  User? get currentUser => FeedUser('u');
  @override
  Future<UserCredential> signInWithEmailAndPassword({
    required String email,
    required String password,
  }) async => _Credential();
  @override
  Future<void> signOut() async {
    signsOut++;
  }

  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class DraftUser extends FeedUser {
  DraftUser() : super('u');
  @override
  String? get email => 'u@test.invalid';
}

class PendingComment implements CommentRepository {
  final pending = <Completer<void>>[];
  final ids = <String>[];
  @override
  Future<void> postComment({
    required CommentModel comment,
    required String authorVideoId,
    required String currentUsername,
    String? repliedCommentAuthorId,
  }) {
    ids.add(comment.commentId);
    final next = Completer<void>();
    pending.add(next);
    return next.future;
  }

  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class _Credential implements UserCredential {
  @override
  User? get user => FeedUser('u');
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class LiveFollowing implements VideoRepository {
  final ids = StreamController<List<String>>();
  final requests = <List<String>>[];
  @override
  Stream<List<String>> watchFollowingAuthorIds(String uid) => ids.stream;
  @override
  Future<List<VideoModel>> getVideosForAuthors(
    String uid,
    List<String> authors,
  ) async {
    requests.add(List.of(authors));
    return [
      for (final id in authors)
        VideoModel(
          videoId: id,
          videoUri: 'https://test.invalid/v',
          authorId: id,
          timestamp: 1,
        ),
    ];
  }

  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class Uploads implements UploadRepository {
  Map<Symbol, dynamic>? saved;
  @override
  dynamic noSuchMethod(Invocation i) {
    if (i.memberName == #uploadVideoToCloudinary) {
      return Future.value('https://res.cloudinary.com/test/video/upload/v.mp4');
    }
    if (i.memberName == #saveVideoToFirestore) {
      saved = i.namedArguments;
      return Future<void>.value();
    }
    throw StateError('Unexpected call: ${i.memberName}');
  }
}

class AvatarUrl extends CloudinaryMediaService {
  @override
  Future<String> uploadImage({
    required XFile file,
    String? folder,
    void Function(double)? onProgress,
    int maxSizeBytes = 10485760,
  }) async => 'https://res.cloudinary.com/test/image/upload/avatar.jpg';
}

MemoryFirestore socialDb() => MemoryFirestore({
  'videos/v': {
    'authorId': 'author',
    'totalComments': 0,
    'totalLikes': 0,
    'isPublic': true,
    'moderationStatus': 'approved',
    'status': 'active',
  },
  'profiles/author': {'likes': 0},
});
CommentModel comment({String parent = '', String content = 'Bình luận'}) =>
    CommentModel(
      commentId: 'c',
      videoId: 'v',
      authorId: 'u',
      content: content,
      parentId: parent,
    );
CommentRepository comments(MemoryFirestore db) => CommentRepository(
  firestore: db,
  database: NoNetworkDatabase(),
  currentUid: () => 'u',
);

void main() {
  test(
    'Hidden source cannot leak through saved techniques or shared video cards',
    () {
      for (final status in ['hidden', 'inactive']) {
        expect(
          videoAccess({
            'isPublic': true,
            'moderationStatus': 'approved',
            'status': status,
            'authorId': 'author',
          }, 'viewer'),
          VideoAccess.moderated,
        );
      }
    },
  );
  testWidgets(
    'Comment failure preserves draft; repeated tap is locked; retry reuses ID',
    (tester) async {
      final repo = PendingComment();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            currentUserProvider.overrideWithValue(DraftUser()),
            currentUserProfileProvider.overrideWith((ref) async => null),
            commentsStreamProvider.overrideWith((ref, id) => Stream.value([])),
            commentRepositoryProvider.overrideWithValue(repo),
          ],
          child: const MaterialApp(
            home: Scaffold(
              body: CommentBottomSheet(videoId: 'v', authorVideoId: 'author'),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byType(TextField),
        'Giữ nội dung khi mất mạng',
      );
      await tester.pump();
      await tester.tap(find.byIcon(Icons.send));
      await tester.pump();
      expect(repo.ids, hasLength(1));
      expect(
        tester
            .widget<IconButton>(find.widgetWithIcon(IconButton, Icons.send))
            .onPressed,
        isNull,
      );
      repo.pending.first.completeError(StateError('Denied'));
      await tester.pumpAndSettle();
      expect(find.text('Giữ nội dung khi mất mạng'), findsOneWidget);
      await tester.tap(find.byIcon(Icons.send));
      await tester.pump();
      expect(repo.ids, hasLength(2));
      expect(repo.ids.last, repo.ids.first);
      repo.pending.last.complete();
      await tester.pumpAndSettle();
      expect(
        tester.widget<TextField>(find.byType(TextField)).controller!.text,
        isEmpty,
      );
    },
  );
  for (final reject in [false, true]) {
    test(
      'Journal unlink uses the uploaded relatedJournalId and commits atomically ($reject)',
      () async {
        final db = BatchDb({
          'journals/j': {'ownerId': 'u'},
          'videos/v': {'authorId': 'u', 'relatedJournalId': 'j'},
        })..rejectCommit = reject;
        final result = JournalRepository(
          firestore: db,
          currentUid: () => 'u',
        ).deleteJournal('j', 'u');
        if (reject) {
          await expectLater(result, throwsStateError);
          expect(db.documents.containsKey('journals/j'), true);
          expect(db.documents['videos/v']!['relatedJournalId'], 'j');
        } else {
          await result;
          expect(db.documents.containsKey('journals/j'), false);
          expect(db.commits, 1);
          expect(db.documents['videos/v']!['authorId'], 'u');
          expect(
            db.documents['videos/v']!['relatedJournalId'],
            FieldValue.delete(),
          );
        }
      },
    );
  }
  test(
    'Follow feed refreshes automatically after Follow and Unfollow',
    () async {
      final repo = LiveFollowing();
      final container = ProviderContainer(
        overrides: [
          followSessionProvider.overrideWith(
            (ref) => Stream.value(FeedUser('u')),
          ),
          videoRepositoryProvider.overrideWithValue(repo),
        ],
      );
      final sub = container.listen(followingVideoFeedProvider, (_, _) {});
      await Future<void>.delayed(Duration.zero);
      expect(repo.requests, isEmpty);
      for (final ids in <List<String>>[
        ['a'],
        ['a', 'b'],
        [],
      ]) {
        repo.ids.add(ids);
        await Future<void>.delayed(Duration.zero);
        expect(
          (await container.read(
            followingVideoFeedProvider.future,
          )).map((v) => v.authorId),
          ids,
        );
      }
      expect(repo.requests, [
        ['a'],
        ['a', 'b'],
        [],
      ]);
      sub.close();
      container.dispose();
      await repo.ids.close();
    },
  );
  test('Follow relationship permission errors stay errors', () async {
    final repo = LiveFollowing();
    final container = ProviderContainer(
      overrides: [
        followSessionProvider.overrideWith(
          (ref) => Stream.value(FeedUser('u')),
        ),
        videoRepositoryProvider.overrideWithValue(repo),
      ],
    );
    final sub = container.listen(followingVideoFeedProvider, (_, _) {});
    await Future<void>.delayed(Duration.zero);
    repo.ids.addError(
      FirebaseException(plugin: 'cloud_firestore', code: 'permission-denied'),
    );
    await expectLater(
      container.read(followingVideoFeedProvider.future),
      throwsA(isA<FirebaseException>()),
    );
    expect(repo.requests, isEmpty);
    sub.close();
    container.dispose();
    await repo.ids.close();
  });
  test('Rejected comment commit creates neither comment nor counter', () async {
    final db = socialDb()..rejectCommit = true;
    await expectLater(
      comments(db).postComment(
        comment: comment(),
        authorVideoId: 'author',
        currentUsername: 'U',
      ),
      throwsStateError,
    );
    expect(db.documents.containsKey('comments/c'), false);
    expect(db.documents['videos/v']!['totalComments'], 0);
  });
  test('pending-analysis media cannot be liked or receive a new comment', () async {
    final db = socialDb();
    db.documents['videos/v']!['mediaState'] = 'pending_analysis';
    await expectLater(comments(db).postComment(comment: comment(), authorVideoId: 'author', currentUsername: 'U'), throwsStateError);
    await expectLater(VideoRepository(firestore: db, database: NoNetworkDatabase(), currentUid: () => 'u').toggleLike(videoId: 'v', authorId: 'author', currentUid: 'u', isLiked: true, currentUsername: 'U'), throwsStateError);
    expect(db.commits, 0);
    expect(db.documents.containsKey('comments/c'), false);
    expect(db.documents.containsKey('likes/v'), false);
    expect(db.documents['videos/v']!['totalComments'], 0);
    expect(db.documents['profiles/author']!['likes'], 0);
  });
  test(
    'Comment retries are idempotent despite secondary notification failure',
    () async {
      final db = socialDb();
      final repo = comments(db);
      for (var i = 0; i < 2; i++) {
        await repo.postComment(
          comment: comment(),
          authorVideoId: 'author',
          currentUsername: 'U',
        );
      }
      expect(db.documents['videos/v']!['totalComments'], 1);
      await expectLater(
        repo.postComment(
          comment: comment(content: 'Different'),
          authorVideoId: 'author',
          currentUsername: 'U',
        ),
        throwsStateError,
      );
    },
  );
  test('A reply cannot target another video', () async {
    final db = socialDb();
    db.documents['comments/parent'] = {'videoId': 'other', 'authorId': 'other'};
    await expectLater(
      comments(db).postComment(
        comment: comment(parent: 'parent'),
        authorVideoId: 'author',
        currentUsername: 'U',
      ),
      throwsStateError,
    );
    expect(db.documents.containsKey('comments/c'), false);
  });
  test(
    'Delete comment restores count once and rejects another author',
    () async {
      final db = socialDb();
      final repo = comments(db);
      await repo.postComment(
        comment: comment(),
        authorVideoId: 'author',
        currentUsername: 'U',
      );
      for (var i = 0; i < 2; i++) {
        await repo.deleteComment(commentId: 'c', videoId: 'v');
      }
      expect(db.documents['videos/v']!['totalComments'], 0);
      db.documents['comments/other'] = {'authorId': 'other', 'videoId': 'v'};
      await expectLater(
        repo.deleteComment(commentId: 'other', videoId: 'v'),
        throwsStateError,
      );
      expect(db.documents.containsKey('comments/other'), true);
    },
  );
  test('Video Like is atomic, idempotent and never decrements twice', () async {
    final db = socialDb();
    final repo = VideoRepository(
      firestore: db,
      database: NoNetworkDatabase(),
      currentUid: () => 'u',
    );
    for (final state in [true, true, false, false]) {
      await repo.toggleLike(
        videoId: 'v',
        authorId: 'author',
        currentUid: 'u',
        isLiked: state,
        currentUsername: 'U',
      );
    }
    expect(db.documents['videos/v']!['totalLikes'], 0);
    expect(db.documents['profiles/author']!['likes'], 0);
  });
  test(
    'Rejected Like commit leaves relationship and both counters intact',
    () async {
      final db = socialDb()..rejectCommit = true;
      await expectLater(
        VideoRepository(
          firestore: db,
          database: NoNetworkDatabase(),
          currentUid: () => 'u',
        ).toggleLike(
          videoId: 'v',
          authorId: 'author',
          currentUid: 'u',
          isLiked: true,
          currentUsername: 'U',
        ),
        throwsStateError,
      );
      expect(db.documents.containsKey('likes/v'), false);
      expect(db.documents['profiles/author']!['likes'], 0);
    },
  );
  test('Email login rejects banned account and signs out', () async {
    final auth = UserAuth();
    final db = MemoryFirestore({
      'users/u': {'status': 'banned'},
    });
    await expectLater(
      AuthRepository(
        auth: auth,
        firestore: db,
      ).signInWithEmail(email: 'u@test.invalid', password: 'test-only'),
      throwsA(isA<FirebaseAuthException>()),
    );
    expect(auth.signsOut, 1);
  });
  test(
    'Unsafe account deletion never removes profile before failing',
    () async {
      final db = MemoryFirestore({
        'users/u': {'username': 'U'},
        'profiles/u': {'username': 'U'},
      });
      await expectLater(
        AuthRepository(auth: UserAuth(), firestore: db).deleteAccount(),
        throwsStateError,
      );
      expect(db.documents.keys, containsAll(['users/u', 'profiles/u']));
      expect(db.commits, 0);
    },
  );
  test(
    'Upload no longer adds mock AI tags or synthetic fingerprints and stays pending',
    () async {
      final repo = Uploads();
      final notifier = UploadNotifier(repo);
      expect(
        await notifier.uploadAndSaveVideo(
          file: XFile.fromData(Uint8List.fromList([1, 2, 3])),
          description: 'Thực tế',
          authorId: 'u',
          username: 'U',
          hashtags: ['nongnghiep'],
        ),
        true,
      );
      expect(repo.saved![#hashtags], ['nongnghiep']);
      expect(repo.saved![#keyframesPhash], isEmpty);
      expect(repo.saved![#moderationStatus], 'pending_review');
      notifier.dispose();
    },
  );
  for (final reject in [false, true]) {
    test(
      'Pending upload metadata ${reject ? 'rolls back' : 'does not expose public mirrors'}',
      () async {
        final db = BatchDb({})..rejectCommit = reject;
        final repo = UploadRepository(firestore: db, currentUid: () => 'u');
        final result = repo.saveVideoToFirestore(
          videoId: 'v',
          videoUrl: 'https://res.cloudinary.com/test/video/upload/v.mp4',
          description: 'Test',
          authorId: 'u',
          username: 'U',
          hashtags: ['tag'],
        );
        if (reject) {
          await expectLater(result, throwsStateError);
          expect(db.documents, isEmpty);
        } else {
          await result;
          expect(
            db.documents.keys,
            containsAll(['videos/v', 'analysis_requests/v_v1']),
          );
          expect(
            db.documents.keys.any(
              (key) =>
                  key.contains('public_videos') ||
                  key.contains('video_summaries'),
            ),
            false,
          );
          expect(
            db.documents['videos/v']!['moderationStatus'],
            'pending_review',
          );
          expect(
            db.documents['analysis_requests/v_v1']!['status'],
            'requested',
          );
        }
      },
    );
  }
  test(
    'Avatar updates canonical users.avatarUrl without forbidden alias',
    () async {
      final db = BatchDb({
        'users/u': {'email': 'private@test.invalid'},
        'profiles/u': {'bio': 'Keep'},
      });
      await ProfileRepository(
        firestore: db,
        database: NoNetworkDatabase(),
        cloudinaryService: AvatarUrl(),
        currentUid: () => 'u',
      ).updateAvatar('u', XFile.fromData(Uint8List.fromList([1])));
      expect(db.documents['users/u']!.containsKey('avatar'), false);
      expect(db.documents['users/u']!['email'], 'private@test.invalid');
      expect(db.documents['profiles/u']!['bio'], 'Keep');
      expect(db.documents['users/u']!['avatarUrl'], contains('https://'));
    },
  );
  test(
    'Malformed weather HTTP 200 is not fabricated as zero-degree clear weather',
    () async {
      final repo = WeatherRepository(
        client: MockClient((r) async => http.Response('{}', 200)),
      );
      await expectLater(
        repo.getWeather(latitude: 11, longitude: 108, locationName: 'Lâm Đồng'),
        throwsA(
          isA<WeatherException>().having((e) => e.code, 'code', 'INVALID_DATA'),
        ),
      );
    },
  );
  test('Throttled manual weather refresh labels the cached response', () async {
    var calls = 0;
    final repo = WeatherRepository(
      client: MockClient((r) async {
        calls++;
        return http.Response(
          '{"current":{"time":"2026-12-05T10:00","temperature_2m":22,"weather_code":2}}',
          200,
        );
      }),
    );
    await repo.getWeather(latitude: 11, longitude: 108, locationName: 'A');
    final cached = await repo.getWeather(
      latitude: 11,
      longitude: 108,
      locationName: 'B',
      forceRefresh: true,
    );
    expect(cached.isFromCache, true);
    expect(cached.locationName, 'B');
    expect(calls, 1);
  });
}
