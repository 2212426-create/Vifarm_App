import 'dart:async';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:visibility_detector/visibility_detector.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_database/firebase_database.dart' hide Query;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:toptop_flutter/features/auth/providers/auth_provider.dart';
import 'package:toptop_flutter/features/video_feed/models/feed_item.dart';
import 'package:toptop_flutter/features/video_feed/models/video_model.dart';
import 'package:toptop_flutter/features/video_feed/providers/video_provider.dart';
import 'package:toptop_flutter/features/video_feed/repositories/video_repository.dart';
import 'package:toptop_flutter/features/video_feed/services/video_controller_pool.dart';
import 'package:toptop_flutter/features/video_feed/widgets/video_player_widget.dart';
import 'package:video_player/video_player.dart';

class _FakeFirestore extends Fake implements FirebaseFirestore {}

class _FakeDatabase extends Fake implements FirebaseDatabase {}

class _PaginatedFakeVideoRepository extends VideoRepository {
  final List<List<VideoModel>> recommendedPages;
  final List<List<VideoModel>> lamDongPages;
  int recommendedCallCount = 0;
  int lamDongCallCount = 0;
  final List<int> requestedPageSizes = [];

  _PaginatedFakeVideoRepository({
    required this.recommendedPages,
    required this.lamDongPages,
  }) : super(firestore: _FakeFirestore(), database: _FakeDatabase());

  @override
  Future<FeedPage> fetchRecommendedVideosPage({
    String? currentUid,
    DocumentSnapshot<Map<String, dynamic>>? startAfter,
    int pageSize = 12,
    Set<String> excludeIds = const {},
  }) async {
    requestedPageSizes.add(pageSize);
    final idx = recommendedCallCount++;
    if (idx >= recommendedPages.length) {
      return const FeedPage(videos: [], hasMore: false);
    }
    final batch = recommendedPages[idx]
        .where((v) => !excludeIds.contains(v.videoId))
        .toList();
    return FeedPage(
      videos: batch,
      lastDocument: null,
      hasMore: idx + 1 < recommendedPages.length,
    );
  }

  @override
  Future<FeedPage> fetchLamDongVideosPage({
    String? currentUid,
    DocumentSnapshot<Map<String, dynamic>>? startAfter,
    int pageSize = 12,
    Set<String> excludeIds = const {},
  }) async {
    final idx = lamDongCallCount++;
    if (idx >= lamDongPages.length) {
      return const FeedPage(videos: [], hasMore: false);
    }
    final batch = lamDongPages[idx]
        .where((v) => !excludeIds.contains(v.videoId))
        .toList();
    return FeedPage(
      videos: batch,
      lastDocument: null,
      hasMore: idx + 1 < lamDongPages.length,
    );
  }
}

class _StubController implements FeedVideoController {
  @override
  final String dataSource;
  bool _initialized = false;
  bool _playing = false;
  double _volume = 1.0;
  final List<VoidCallback> _listeners = [];

  _StubController(this.dataSource);

  @override
  double get aspectRatio => 9 / 16;

  @override
  Duration get duration => const Duration(seconds: 10);

  @override
  bool get isBuffering => false;

  @override
  bool get isInitialized => _initialized;

  @override
  bool get isPlaying => _playing;

  @override
  Duration get position => Duration.zero;

  @override
  VideoPlayerController? get rawController => null;

  @override
  double get volume => _volume;

  @override
  void addListener(VoidCallback listener) => _listeners.add(listener);

  @override
  Future<void> dispose() async {
    _playing = false;
    _listeners.clear();
  }

  @override
  Future<void> initialize() async {
    _initialized = true;
  }

  @override
  Future<void> pause() async {
    _playing = false;
    for (final l in List<VoidCallback>.from(_listeners)) {
      l();
    }
  }

  @override
  Future<void> play() async {
    _playing = true;
    for (final l in List<VoidCallback>.from(_listeners)) {
      l();
    }
  }

  @override
  void removeListener(VoidCallback listener) => _listeners.remove(listener);

  @override
  Future<void> setLooping(bool looping) async {}

  @override
  Future<void> setVolume(double volume) async {
    _volume = volume;
  }
}

VideoModel _v(String id, {String status = 'approved', bool isPublic = true}) {
  return VideoModel(
    videoId: id,
    videoUri: 'https://example.com/$id.mp4',
    authorId: 'auth_$id',
    moderationStatus: status,
    isPublic: isPublic,
    timestamp: 1700000000000,
  );
}

void main() {
  setUp(() {
    VisibilityDetectorController.instance.updateInterval = Duration.zero;
  });

  group('Feed pagination and revocation tests (WP9 + WP6)', () {
    test(
      'obsolete build waiting for Auth restoration never fetches a stale repository page',
      () async {
        final sessions = StreamController<User?>();
        final version = StateProvider<int>((ref) => 0);
        final old = _PaginatedFakeVideoRepository(
          recommendedPages: [
            [_v('old')],
          ],
          lamDongPages: [],
        );
        final current = _PaginatedFakeVideoRepository(
          recommendedPages: [
            [_v('current')],
          ],
          lamDongPages: [],
        );
        final container = ProviderContainer(
          overrides: [
            currentUserProvider.overrideWithValue(null),
            feedSessionProvider.overrideWith((ref) => sessions.stream),
            videoRepositoryProvider.overrideWith(
              (ref) => ref.watch(version) == 0 ? old : current,
            ),
          ],
        );
        final subscription = container.listen(videoFeedProvider, (_, _) {});
        await Future<void>.delayed(Duration.zero);
        container.read(version.notifier).state = 1;
        await Future<void>.delayed(Duration.zero);
        sessions.add(null);
        final videos = await container.read(videoFeedProvider.future);
        expect(videos.map((video) => video.videoId), ['current']);
        expect(old.recommendedCallCount, 0);
        expect(current.recommendedCallCount, 1);
        subscription.close();
        container.dispose();
        await sessions.close();
      },
    );
    test(
      'RecommendedFeedNotifier loads incremental pages and deduplicates items',
      () async {
        final repo = _PaginatedFakeVideoRepository(
          recommendedPages: [
            [_v('v1'), _v('v2'), _v('v3')],
            [_v('v3'), _v('v4'), _v('v5')], // v3 duplicated in next page
          ],
          lamDongPages: const [],
        );

        final container = ProviderContainer(
          overrides: [
            isLocalDemoModeProvider.overrideWithValue(false),
            currentUserProvider.overrideWithValue(null),
            feedSessionProvider.overrideWith((ref) => Stream.value(null)),
            videoRepositoryProvider.overrideWithValue(repo),
          ],
        );
        addTearDown(container.dispose);

        final page1 = await container.read(videoFeedProvider.future);
        expect(page1.map((v) => v.videoId).toList(), ['v1', 'v2', 'v3']);
        expect(repo.requestedPageSizes, [12]);
        expect(container.read(videoFeedProvider.notifier).hasMore, isTrue);

        await container.read(videoFeedProvider.notifier).loadMore();
        final merged = container.read(videoFeedProvider).value!;
        expect(merged.map((v) => v.videoId).toList(), [
          'v1',
          'v2',
          'v3',
          'v4',
          'v5',
        ]);
        expect(container.read(videoFeedProvider.notifier).hasMore, isFalse);

        // Revocation eviction removes restricted video from live state
        container.read(videoFeedProvider.notifier).evictVideo('v2');
        expect(
          container
              .read(videoFeedProvider)
              .value!
              .map((v) => v.videoId)
              .toList(),
          ['v1', 'v3', 'v4', 'v5'],
        );
      },
    );

    test(
      'LamDongFeedNotifier paginates incrementally without scanning 400 docs at once',
      () async {
        final repo = _PaginatedFakeVideoRepository(
          recommendedPages: const [],
          lamDongPages: [
            [_v('ld1'), _v('ld2')],
            [_v('ld3')],
          ],
        );

        final container = ProviderContainer(
          overrides: [
            isLocalDemoModeProvider.overrideWithValue(false),
            currentUserProvider.overrideWithValue(null),
            feedSessionProvider.overrideWith((ref) => Stream.value(null)),
            videoRepositoryProvider.overrideWithValue(repo),
          ],
        );
        addTearDown(container.dispose);

        final initial = await container.read(lamDongVideoFeedProvider.future);
        expect(initial.map((v) => v.videoId).toList(), ['ld1', 'ld2']);

        await container.read(lamDongVideoFeedProvider.notifier).loadMore();
        final afterMore = container.read(lamDongVideoFeedProvider).value!;
        expect(afterMore.map((v) => v.videoId).toList(), ['ld1', 'ld2', 'ld3']);
      },
    );

    testWidgets(
      'VideoPlayerWidget pauses when TickerMode disables feed tab and resumes when re-enabled',
      (tester) async {
        final pool = VideoControllerPool(
          preloadDebounce: Duration.zero,
          controllerFactory: (url) => _StubController(url),
        );
        final video = _v('v_tab');

        Widget buildTree({required bool tickerEnabled}) {
          return ProviderScope(
            overrides: [
              isLocalDemoModeProvider.overrideWithValue(true),
              videoControllerPoolProvider.overrideWith((ref) => pool),
            ],
            child: MaterialApp(
              home: TickerMode(
                enabled: tickerEnabled,
                child: Builder(
                  builder: (context) {
                    final active = TickerMode.valuesOf(context).enabled;
                    WidgetsBinding.instance.addPostFrameCallback((_) {
                      pool.setFeedVisible(active);
                    });
                    return VideoPlayerWidget(video: video);
                  },
                ),
              ),
            ),
          );
        }

        pool.updateFeedPosition(items: [VideoItem(video)], currentIndex: 0);
        await tester.pumpWidget(buildTree(tickerEnabled: true));
        await tester.pump();
        expect(pool.debugPlayingVideoIds(), ['v_tab']);

        // Simulate switching BottomNavigationBar tab (IndexedStack sets TickerMode=false)
        await tester.pumpWidget(buildTree(tickerEnabled: false));
        await tester.pump();
        expect(pool.debugPlayingVideoIds(), isEmpty);
        expect(pool.debugUnmutedVideoIds(), isEmpty);

        // Return to Home tab
        await tester.pumpWidget(buildTree(tickerEnabled: true));
        await tester.pump();
        expect(pool.debugPlayingVideoIds(), ['v_tab']);
      },
    );

    test(
      'pool notifyListeners does not rebuild feedMetadataCacheProvider or videoFeedProvider',
      () async {
        final repo = _PaginatedFakeVideoRepository(
          recommendedPages: [
            [_v('v1'), _v('v2')],
          ],
          lamDongPages: const [],
        );
        final pool = VideoControllerPool(
          preloadDebounce: Duration.zero,
          controllerFactory: (url) => _StubController(url),
        );

        final container = ProviderContainer(
          overrides: [
            isLocalDemoModeProvider.overrideWithValue(false),
            currentUserProvider.overrideWithValue(null),
            feedSessionProvider.overrideWith((ref) => Stream.value(null)),
            videoControllerPoolProvider.overrideWith((ref) => pool),
            videoRepositoryProvider.overrideWithValue(repo),
          ],
        );
        addTearDown(container.dispose);

        final cache1 = container.read(feedMetadataCacheProvider);
        await container.read(videoFeedProvider.future);
        expect(repo.recommendedCallCount, 1);

        // Trigger multiple pool notifications across swipes
        pool.updateFeedPosition(
          items: [VideoItem(_v('v1')), VideoItem(_v('v2'))],
          currentIndex: 0,
        );
        await Future<void>.delayed(Duration.zero);
        pool.updateFeedPosition(
          items: [VideoItem(_v('v1')), VideoItem(_v('v2'))],
          currentIndex: 1,
        );
        await Future<void>.delayed(Duration.zero);

        final cache2 = container.read(feedMetadataCacheProvider);
        expect(identical(cache1, cache2), isTrue);
        expect(repo.recommendedCallCount, 1);
        expect(container.read(videoFeedProvider).isLoading, isFalse);
      },
    );
  });
}
