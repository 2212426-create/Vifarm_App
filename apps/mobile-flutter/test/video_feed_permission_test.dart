import 'package:toptop_flutter/features/video_feed/models/video_model.dart';
import 'package:toptop_flutter/features/video_feed/providers/paged_video_feed.dart';
import 'package:toptop_flutter/features/auth/providers/auth_provider.dart';
// Test boundaries only; these doubles do not certify production Rules.
// ignore_for_file: subtype_of_sealed_class
import 'dart:async';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_database/firebase_database.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:toptop_flutter/features/video_feed/providers/video_provider.dart';
import 'package:toptop_flutter/features/video_feed/repositories/video_feed_query.dart';
import 'package:toptop_flutter/features/video_feed/repositories/video_repository.dart';
import 'package:toptop_flutter/features/video_feed/services/recsys_service.dart';
import 'package:toptop_flutter/features/video_feed/layouts/video_feed_screen.dart';
import 'package:toptop_flutter/features/video_feed/services/volume_sync_service.dart';

class FeedApp implements FirebaseApp {
  @override
  FirebaseOptions get options => const FirebaseOptions(
    apiKey: 'test',
    appId: 'test',
    messagingSenderId: 'test',
    projectId: 'demo-vifarm-feed',
  );
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class FeedDb implements FirebaseFirestore {
  final records = <String, Map<String, dynamic>>{};
  final reads = <FeedQuery>[];
  bool missingIndex = false;
  bool denied = false;
  bool denyFollowing = false;
  @override
  FirebaseApp get app => FeedApp();
  @override
  String get databaseId => '(default)';
  @override
  CollectionReference<Map<String, dynamic>> collection(String path) =>
      FeedQuery(this, path);
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class FeedQuery implements CollectionReference<Map<String, dynamic>> {
  final FeedDb db;
  @override
  final String path;
  final Map<String, dynamic> filters;
  final bool ordered;
  final int? maximum;
  FeedQuery(
    this.db,
    this.path, [
    this.filters = const {},
    this.ordered = false,
    this.maximum,
  ]);
  @override
  DocumentReference<Map<String, dynamic>> doc([String? path]) =>
      FeedRef(db, '${this.path}/$path');
  @override
  Future<QuerySnapshot<Map<String, dynamic>>> get([GetOptions? options]) async {
    expect(options?.source, Source.server);
    db.reads.add(this);
    if ((db.denied && path == 'videos') ||
        (db.denyFollowing && path.endsWith('/following'))) {
      throw FirebaseException(
        plugin: 'cloud_firestore',
        code: 'permission-denied',
      );
    }
    if (db.missingIndex && ordered) {
      throw FirebaseException(
        plugin: 'cloud_firestore',
        code: 'failed-precondition',
      );
    }
    final docs = db.records.entries
        .where(
          (e) =>
              e.key.startsWith('$path/') &&
              e.key.split('/').length == path.split('/').length + 1,
        )
        .where(
          (e) => filters.entries.every(
            (f) => f.value is List
                ? (f.value as List).contains(e.value[f.key])
                : e.value[f.key] == f.value,
          ),
        )
        .map((e) => FeedDoc(db, e.key, e.value))
        .take(maximum ?? 500)
        .toList();
    return FeedSnapshot(docs);
  }

  @override
  dynamic noSuchMethod(Invocation i) {
    if (i.memberName == #where) {
      return FeedQuery(
        db,
        path,
        {
          ...filters,
          i.positionalArguments.first as String:
              i.namedArguments[#whereIn] ?? i.namedArguments[#isEqualTo],
        },
        ordered,
        maximum,
      );
    }
    if (i.memberName == #orderBy) {
      return FeedQuery(db, path, filters, true, maximum);
    }
    if (i.memberName == #limit) {
      return FeedQuery(
        db,
        path,
        filters,
        ordered,
        i.positionalArguments.single as int,
      );
    }
    return super.noSuchMethod(i);
  }
}

class FeedRef implements DocumentReference<Map<String, dynamic>> {
  final FeedDb db;
  @override
  final String path;
  FeedRef(this.db, this.path);
  @override
  CollectionReference<Map<String, dynamic>> collection(String path) =>
      FeedQuery(db, '${this.path}/$path');
  @override
  Future<DocumentSnapshot<Map<String, dynamic>>> get([
    GetOptions? options,
  ]) async {
    expect(options?.source, Source.server);
    return FeedDoc(db, path, db.records[path]);
  }

  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class FeedDoc implements QueryDocumentSnapshot<Map<String, dynamic>> {
  final FeedDb db;
  final String path;
  final Map<String, dynamic>? value;
  FeedDoc(this.db, this.path, this.value);
  @override
  String get id => path.split('/').last;
  @override
  bool get exists => value != null;
  @override
  Map<String, dynamic> data() => value!;
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class FeedSnapshot implements QuerySnapshot<Map<String, dynamic>> {
  @override
  final List<QueryDocumentSnapshot<Map<String, dynamic>>> docs;
  FeedSnapshot(this.docs);
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class UnusedRtdb implements FirebaseDatabase {
  @override
  dynamic noSuchMethod(Invocation i) =>
      throw StateError('No RTDB in unit tests');
}

class OptionalDeniedRepo extends VideoRepository {
  OptionalDeniedRepo(FeedDb db, {RecSysService? recsys})
    : super(firestore: db, database: UnusedRtdb(), recsysService: recsys);
  @override
  Future<List<String>> getWatchedVideoIds(String uid) async =>
      throw FirebaseException(
        plugin: 'cloud_firestore',
        code: 'permission-denied',
      );
  @override
  Future<List<String>> getTopInterests(String uid, {int limit = 3}) async =>
      throw FirebaseException(
        plugin: 'cloud_firestore',
        code: 'permission-denied',
      );
}

class Hints implements RecSysService {
  final List<VideoModel> videos;
  Hints(this.videos);
  @override
  Future<List<VideoModel>?> getRecommendations({
    String? userId,
    int limit = 20,
    String model = 'conalign',
    bool filterRejected = true,
    List<String>? excludeVideoIds,
  }) async => videos;
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

Map<String, dynamic> video({String region = 'Lâm Đồng'}) => {
  'isPublic': true,
  'moderationStatus': 'approved',
  'status': 'active',
  'authorId': 'author',
  'videoUri': 'https://example.test/real-record.mp4',
  'timestamp': 1,
  'region': region,
};

class FeedUser implements User {
  @override
  final String uid;
  FeedUser(this.uid);
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class SessionRepo implements VideoRepository {
  @override
  Future<FeedPage> fetchRecommendedVideosPage({
    String? currentUid,
    DocumentSnapshot<Map<String, dynamic>>? startAfter,
    int pageSize = 12,
    Set<String> excludeIds = const {},
  }) async {
    calls.add(currentUid);
    return const FeedPage(videos: [], hasMore: false);
  }

  final calls = <String?>[];
  @override
  Future<List<VideoModel>> getRecommendedVideos(String? uid) async {
    calls.add(uid);
    return [];
  }

  @override
  Future<List<VideoModel>> getFollowingVideos(String uid) async {
    calls.add(uid);
    return [];
  }

  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class NoVolume implements VolumeSyncService {
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class _FeedOverride extends PagedVideoFeed {
  final Future<List<VideoModel>> Function() load;
  _FeedOverride(this.load);
  @override
  Future<List<VideoModel>> build() => load();
}

void main() {
  testWidgets(
    'Error is readable, retry targets one tab, other tabs remain usable',
    (tester) async {
      var attempts = 0;
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            currentUserProvider.overrideWithValue(FeedUser('viewer')),
            volumeSyncServiceProvider.overrideWithValue(NoVolume()),
            adsStreamProvider.overrideWith((ref) => Stream.value([])),
            videoFeedProvider.overrideWith(
              () => _FeedOverride(() async {
                attempts++;
                throw FirebaseException(
                  plugin: 'cloud_firestore',
                  code: 'permission-denied',
                );
              }),
            ),
            lamDongVideoFeedProvider.overrideWith(
              () => _FeedOverride(() async => []),
            ),
            followingVideoFeedProvider.overrideWith((ref) async => []),
          ],
          child: const MaterialApp(home: VideoFeedScreen()),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        find.text('Không thể tải video. Vui lòng thử lại.'),
        findsOneWidget,
      );
      expect(find.textContaining('permission-denied'), findsNothing);
      await tester.tap(find.text('Thử lại'));
      await tester.pumpAndSettle();
      expect(attempts, 2);
      await tester.tap(find.text('Lâm Đồng'));
      await tester.pumpAndSettle();
      expect(find.text('Chưa có video nào về Lâm Đồng.'), findsOneWidget);
      await tester.tap(find.text('Follow'));
      await tester.pumpAndSettle();
      expect(find.text('Chưa có video từ người bạn theo dõi.'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
  test('Follow uses canonical author IDs and all public constraints', () async {
    final db = FeedDb()
      ..records.addAll({
        'profiles/viewer/following/author': {},
        'videos/good': video(),
        'videos/other': {...video(), 'authorId': 'unfollowed'},
      });
    final result = await OptionalDeniedRepo(db).getFollowingVideos('viewer');
    expect(result.map((v) => v.videoId), ['good']);
    expect(db.reads.last.filters['authorId'], ['author']);
    expect(db.reads.last.filters['isPublic'], true);
  });
  test(
    'All public query forms prove privacy/moderation/status and stay bounded',
    () {
      final db = FeedDb();
      for (final ordered in [true, false]) {
        for (final authors in <List<String>?>[
          null,
          ['author'],
        ]) {
          final q =
              publicVideoFeedQuery(db, ordered: ordered, authorIds: authors)
                  as FeedQuery;
          expect(q.filters, containsPair('isPublic', true));
          expect(q.filters, containsPair('moderationStatus', 'approved'));
          expect(q.filters, containsPair('status', 'active'));
          expect(q.maximum, 50);
          expect(q.ordered, ordered);
        }
      }
      expect(
        () => publicVideoFeedQuery(db, authorIds: []),
        throwsArgumentError,
      );
    },
  );
  test(
    'Denied personalization never blocks a legal public feed or Lam Dong',
    () async {
      final db = FeedDb()..records['videos/public'] = video();
      final repo = OptionalDeniedRepo(db);
      expect(
        (await repo.getRecommendedVideos('viewer')).single.videoId,
        'public',
      );
      expect((await repo.getLamDongVideos('viewer')).single.videoId, 'public');
    },
  );
  test('Only missing index triggers constrained bounded fallback', () async {
    final db = FeedDb()
      ..missingIndex = true
      ..records['videos/public'] = video();
    expect(
      await OptionalDeniedRepo(db).getRecommendedVideos(null),
      hasLength(1),
    );
    expect(db.reads, hasLength(2));
    expect(db.reads.last.ordered, false);
    expect(db.reads.last.filters, db.reads.first.filters);
  });
  test(
    'Permission error remains an error; never retried as unrestricted query',
    () async {
      final db = FeedDb()..denied = true;
      await expectLater(
        OptionalDeniedRepo(db).getRecommendedVideos(null),
        throwsA(
          isA<FirebaseException>().having(
            (e) => e.code,
            'code',
            'permission-denied',
          ),
        ),
      );
      expect(db.reads, hasLength(1));
    },
  );
  test(
    'Missing legacy access fields, hidden and private videos do not enter feed',
    () async {
      final db = FeedDb()
        ..records.addAll({
          'videos/good': video(),
          'videos/private': {...video(), 'isPublic': false},
          'videos/pending': {...video(), 'moderationStatus': 'pending'},
          'videos/hidden': {...video(), 'status': 'hidden'},
          'videos/legacy': {'authorId': 'author', 'videoUri': 'url'},
        });
      expect(
        (await OptionalDeniedRepo(
          db,
        ).getRecommendedVideos(null)).map((v) => v.videoId),
        ['good'],
      );
    },
  );
  test(
    'Following permission error is not disguised as following nobody',
    () async {
      final db = FeedDb()..denyFollowing = true;
      await expectLater(
        OptionalDeniedRepo(db).getFollowingVideos('viewer'),
        throwsA(isA<FirebaseException>()),
      );
    },
  );
  test('Empty follows return empty without querying videos', () async {
    final db = FeedDb();
    expect(await OptionalDeniedRepo(db).getFollowingVideos('viewer'), isEmpty);
    expect(db.reads.map((r) => r.path), ['profiles/viewer/following']);
  });
  test(
    'Recommendation hints must pass canonical public document validation',
    () async {
      final db = FeedDb()
        ..records.addAll({
          'videos/good': video(),
          'videos/private': {...video(), 'isPublic': false},
        });
      final hints = Hints([
        for (final id in ['private', 'deleted', 'good'])
          VideoModel(
            videoId: id,
            videoUri: 'https://untrusted.test/payload',
            authorId: 'wrong',
            timestamp: 0,
          ),
      ]);
      final result = await OptionalDeniedRepo(
        db,
        recsys: hints,
      ).getRecommendedVideos(null);
      expect(result.map((v) => v.videoId), ['good']);
      expect(result.single.videoUri, 'https://example.test/real-record.mp4');
    },
  );
  test('Lam Dong empty is data, not a permission error', () async {
    final db = FeedDb()..records['videos/other'] = video(region: 'Hà Nội');
    expect(await OptionalDeniedRepo(db).getLamDongVideos(null), isEmpty);
  });
  test(
    'Auth restoration gates reads; sign in/out/account/token changes reload',
    () async {
      final session = StreamController<User?>();
      final repo = SessionRepo();
      final container = ProviderContainer(
        overrides: [
          feedSessionProvider.overrideWith((ref) => session.stream),
          videoRepositoryProvider.overrideWithValue(repo),
        ],
      );
      final sub = container.listen(videoFeedProvider, (_, _) {});
      await Future<void>.delayed(Duration.zero);
      expect(repo.calls, isEmpty);
      for (final uid in <String?>['A', 'B', null, 'A', 'A']) {
        session.add(uid == null ? null : FeedUser(uid));
        await Future<void>.delayed(Duration.zero);
        await container.read(videoFeedProvider.future);
      }
      expect(repo.calls, ['A', 'B', null, 'A', 'A']);
      sub.close();
      container.dispose();
      await session.close();
    },
  );
}
