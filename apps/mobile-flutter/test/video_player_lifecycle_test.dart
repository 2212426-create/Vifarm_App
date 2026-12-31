import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:video_player/video_player.dart';
import 'package:visibility_detector/visibility_detector.dart';
import 'package:toptop_flutter/features/auth/providers/auth_provider.dart';
import 'package:toptop_flutter/features/video_feed/models/video_model.dart';
import 'package:toptop_flutter/features/video_feed/providers/video_provider.dart';
import 'package:toptop_flutter/features/video_feed/repositories/video_repository.dart';
import 'package:toptop_flutter/features/video_feed/services/video_controller_pool.dart';
import 'package:toptop_flutter/features/video_feed/widgets/video_player_widget.dart';
import 'marketplace_stabilization_test.dart' show TestBuyer;

class RawPlayback extends ValueNotifier<VideoPlayerValue>
    implements VideoPlayerController {
  RawPlayback()
    : super(
        VideoPlayerValue(
          duration: const Duration(seconds: 10),
          size: const Size(90, 160),
          isInitialized: true,
        ),
      );
  @override
  int get playerId => -1;
  @override
  Future<void> dispose() async {
    super.dispose();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class Playback extends Fake implements FeedVideoController {
  Playback(this.dataSource);
  @override
  final String dataSource;
  final raw = RawPlayback();
  bool delayPauseState = false;
  @override
  VideoPlayerController get rawController => raw;
  @override
  bool get isInitialized => raw.value.isInitialized;
  @override
  bool get isPlaying => raw.value.isPlaying;
  @override
  double get volume => raw.value.volume;
  @override
  Future<void> initialize() async {}
  @override
  Future<void> setLooping(bool looping) async {}
  @override
  Future<void> setVolume(double volume) async {
    raw.value = raw.value.copyWith(volume: volume);
  }

  @override
  Future<void> play() async {
    raw.value = raw.value.copyWith(isPlaying: true);
  }

  @override
  Future<void> pause() async {
    if (!delayPauseState) raw.value = raw.value.copyWith(isPlaying: false);
  }

  @override
  Future<void> dispose() => raw.dispose();
  @override
  void addListener(VoidCallback callback) => raw.addListener(callback);
  @override
  void removeListener(VoidCallback callback) => raw.removeListener(callback);
}

class WatchRepository extends Fake implements VideoRepository {
  String? actor = 'test-buyer';
  final watched = <String>[];
  final interactions = <String>[];
  final interests = <int>[];
  @override
  String? get currentUserId => actor;
  @override
  Future<void> incrementWatchCount({
    required String videoId,
    required String authorId,
  }) async {}
  @override
  Future<void> markVideoAsWatched(String uid, String id) async {
    watched.add('$uid/$id');
  }

  @override
  Future<void> recordInterest({
    String? description,
    List<String>? tags,
    required String currentUid,
    int weight = 1,
  }) async {
    interests.add(weight);
  }

  @override
  void logRecSysInteraction({
    required String? userId,
    required String videoId,
    required int playTimeMs,
    required bool isLike,
  }) {
    interactions.add('$userId/$videoId');
  }
}

void main() {
  testWidgets(
    'late playing state after leaving feed does not count background time',
    (tester) async {
      VisibilityDetectorController.instance.updateInterval = Duration.zero;
      addTearDown(
        () => VisibilityDetectorController.instance.updateInterval =
            const Duration(milliseconds: 500),
      );
      final repo = WatchRepository();
      late Playback playback;
      final pool = VideoControllerPool(
        controllerFactory: (url) => playback = Playback(url),
        preloadDebounce: Duration.zero,
      );
      addTearDown(pool.dispose);
      final active = StateProvider<bool>((ref) => true);
      final video = VideoModel(
        videoId: 'v',
        videoUri: 'https://example.invalid/v.mp4',
        authorId: 'seller',
        timestamp: 1,
        moderationStatus: 'approved',
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            currentUserProvider.overrideWithValue(TestBuyer()),
            isLocalDemoModeProvider.overrideWithValue(false),
            videoRepositoryProvider.overrideWithValue(repo),
            videoControllerPoolProvider.overrideWithValue(pool),
          ],
          child: MaterialApp(
            home: Consumer(
              builder: (context, ref, _) => TickerMode(
                enabled: ref.watch(active),
                child: VideoPlayerWidget(video: video, autoPlay: true),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump();
      playback.delayPauseState = true;
      ProviderScope.containerOf(
        tester.element(find.byType(VideoPlayerWidget)),
      ).read(active.notifier).state = false;
      await tester.pump();
      await tester.pump();
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 3100)),
      );
      playback.raw.value = playback.raw.value.copyWith(
        position: const Duration(milliseconds: 9500),
      );
      await tester.pump();
      expect(repo.watched, isEmpty);
      expect(repo.interactions, isEmpty);
      expect(repo.interests, isEmpty);
      playback.delayPauseState = false;
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
      expect(tester.takeException(), isNull);
    },
  );
  for (final changeSession in [false, true]) {
    testWidgets(
      'dispose flushes qualified watch without ref access; UID changed=$changeSession',
      (tester) async {
        VisibilityDetectorController.instance.updateInterval = Duration.zero;
        addTearDown(
          () => VisibilityDetectorController.instance.updateInterval =
              const Duration(milliseconds: 500),
        );
        final repo = WatchRepository();
        final pool = VideoControllerPool(
          controllerFactory: (url) => Playback(url),
          preloadDebounce: Duration.zero,
        );
        addTearDown(pool.dispose);
        final video = VideoModel(
          videoId: 'v',
          videoUri: 'https://example.invalid/v.mp4',
          authorId: 'seller',
          timestamp: 1,
          moderationStatus: 'approved',
        );
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              currentUserProvider.overrideWithValue(TestBuyer()),
              isLocalDemoModeProvider.overrideWithValue(false),
              videoRepositoryProvider.overrideWithValue(repo),
              videoControllerPoolProvider.overrideWithValue(pool),
            ],
            child: MaterialApp(
              home: VideoPlayerWidget(video: video, autoPlay: true),
            ),
          ),
        );
        await tester.pump();
        await tester.pump();
        expect(pool.debugPlayingVideoIds(), ['v']);
        // Real elapsed playback without controller ticks: the final sample must
        // be flushed when unmounting rather than lost with the widget.
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 3100)),
        );
        if (changeSession) repo.actor = 'another-account';
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
        expect(tester.takeException(), isNull);
        expect(repo.watched, changeSession ? isEmpty : ['test-buyer/v']);
        expect(repo.interactions, changeSession ? isEmpty : ['test-buyer/v']);
        await tester.pump(const Duration(seconds: 1));
        expect(tester.takeException(), isNull);
        expect(repo.interactions.length, changeSession ? 0 : 1);
      },
    );
  }
}
