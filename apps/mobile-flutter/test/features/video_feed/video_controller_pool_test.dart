import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:toptop_flutter/features/video_feed/models/ad_model.dart';
import 'package:toptop_flutter/features/video_feed/models/feed_item.dart';
import 'package:toptop_flutter/features/video_feed/models/video_model.dart';
import 'package:toptop_flutter/features/video_feed/services/video_controller_pool.dart';
import 'package:video_player/video_player.dart';

class FakeFeedVideoController implements FeedVideoController {
  @override
  final String dataSource;

  final Completer<void> _initCompleter;
  final bool autoCompleteInit;
  final bool failOnInit;
  final List<VoidCallback> _listeners = [];

  bool _isInitialized = false;
  bool _isPlaying = false;
  final bool _isBuffering = false;
  bool _isDisposed = false;
  bool _isLooping = false;
  double _volume = 1.0;

  FakeFeedVideoController(
    this.dataSource, {
    Completer<void>? initCompleter,
    this.autoCompleteInit = true,
    this.failOnInit = false,
  }) : _initCompleter = initCompleter ?? Completer<void>();

  @override
  bool get isInitialized => _isInitialized;

  @override
  bool get isPlaying => _isPlaying;

  @override
  bool get isBuffering => _isBuffering;

  bool get isDisposed => _isDisposed;
  bool get isLooping => _isLooping;

  @override
  double get volume => _volume;

  @override
  double get aspectRatio => 9 / 16;

  @override
  Duration get duration => const Duration(seconds: 15);

  @override
  Duration get position => Duration.zero;

  @override
  VideoPlayerController? get rawController => null;

  void completeInit() {
    if (!_initCompleter.isCompleted) {
      if (failOnInit) {
        _initCompleter.completeError(Exception('Fake init error'));
      } else {
        _initCompleter.complete();
      }
    }
  }

  @override
  Future<void> initialize() async {
    if (autoCompleteInit) {
      if (failOnInit) {
        throw Exception('Fake init error');
      }
      _isInitialized = true;
      return;
    }
    await _initCompleter.future;
    if (!_isDisposed) {
      _isInitialized = true;
    }
  }

  @override
  Future<void> play() async {
    if (_isDisposed) return;
    _isPlaying = true;
    _notify();
  }

  @override
  Future<void> pause() async {
    if (_isDisposed) return;
    _isPlaying = false;
    _notify();
  }

  @override
  Future<void> setLooping(bool looping) async {
    _isLooping = looping;
  }

  @override
  Future<void> setVolume(double volume) async {
    _volume = volume;
  }

  @override
  Future<void> dispose() async {
    _isDisposed = true;
    _isPlaying = false;
    _listeners.clear();
  }

  @override
  void addListener(VoidCallback listener) => _listeners.add(listener);

  @override
  void removeListener(VoidCallback listener) => _listeners.remove(listener);

  void _notify() {
    for (final l in List<VoidCallback>.from(_listeners)) {
      l();
    }
  }
}

VideoModel _makeVideo(
  int idx, {
  String moderationStatus = 'approved',
  bool isPublic = true,
  String? playbackUrl,
  String? videoUri,
}) {
  return VideoModel(
    videoId: 'v_$idx',
    videoUri: videoUri ?? 'https://example.com/v_$idx.mp4',
    playbackUrl: playbackUrl,
    authorId: 'author_$idx',
    moderationStatus: moderationStatus,
    isPublic: isPublic,
    timestamp: 1700000000000 - idx * 1000,
  );
}

class DelayedMuteController extends FakeFeedVideoController {
  final muteApplied = Completer<void>();
  int playCalls = 0;
  DelayedMuteController(super.dataSource);

  @override
  Future<void> setVolume(double volume) async {
    if (volume == 0) await muteApplied.future;
    await super.setVolume(volume);
  }

  @override
  Future<void> play() async {
    playCalls++;
    await super.play();
  }
}

void main() {
  test('cold autoplay waits until mute is applied before calling play', () async {
    late DelayedMuteController controller;
    final pool = VideoControllerPool(
      controllerFactory: (url) => controller = DelayedMuteController(url),
    );
    addTearDown(pool.dispose);
    pool.setMuted(true);
    pool.updateFeedPosition(items: [VideoItem(_makeVideo(0))], currentIndex: 0);
    await Future<void>.delayed(Duration.zero);
    expect(controller.playCalls, 0);
    controller.muteApplied.complete();
    await Future<void>.delayed(Duration.zero);
    expect(controller.volume, 0);
    expect(controller.isPlaying, true);
  });

  test('retry replaces a failed pooled controller and disposes it once', () async {
    final created = <FakeFeedVideoController>[];
    final pool = VideoControllerPool(controllerFactory: (url) {
      final c = FakeFeedVideoController(url, failOnInit: created.isEmpty);
      created.add(c);
      return c;
    });
    addTearDown(pool.dispose);
    pool.updateFeedPosition(items: [VideoItem(_makeVideo(0))], currentIndex: 0);
    await Future<void>.delayed(Duration.zero);
    expect(pool.hasVideoError('v_0'), true);
    pool.retryVideo('v_0');
    await Future<void>.delayed(Duration.zero);
    expect(created, hasLength(2));
    expect(created.first.isDisposed, true);
    expect(pool.isVideoInitialized('v_0'), true);
    expect(pool.hasVideoError('v_0'), false);
    expect(created.last.isPlaying, true);
  });

  group('VideoControllerPool WP6 tests', () {
    test('enforces strict pool bounds, preload window, and zero duplicates across 35 swipes', () async {
      final created = <String, List<FakeFeedVideoController>>{};
      final pool = VideoControllerPool(
        preloadDebounce: Duration.zero,
        controllerFactory: (url) {
          final c = FakeFeedVideoController(url);
          created.putIfAbsent(url, () => []).add(c);
          return c;
        },
      );
      addTearDown(pool.dispose);

      final items = List<FeedItem>.generate(35, (i) => VideoItem(_makeVideo(i)));

      for (var i = 0; i < items.length; i++) {
        pool.updateFeedPosition(items: items, currentIndex: i);
        await Future<void>.delayed(Duration.zero);

        expect(pool.activeControllerCount, lessThanOrEqualTo(4));
        expect(pool.activeVideoId, 'v_$i');

        // Audio exclusivity: ONLY current index can play & be unmuted
        expect(pool.debugPlayingVideoIds(), ['v_$i']);
        expect(pool.debugUnmutedVideoIds(), ['v_$i']);

        // Index - 1 kept warm for swipe-back
        if (i > 0) {
          expect(pool.containsVideo('v_${i - 1}'), isTrue);
        }
        // Index - 3 (|i - current| > 2) must be disposed
        if (i >= 3) {
          expect(pool.containsVideo('v_${i - 3}'), isFalse);
          final oldList = created['https://example.com/v_${i - 3}.mp4']!;
          expect(oldList.every((c) => c.isDisposed), isTrue);
        }
      }

      // Swipe back should reuse warm index - 1 without creating a duplicate
      final beforeCount = pool.totalCreatedControllers;
      pool.updateFeedPosition(items: items, currentIndex: 33);
      await Future<void>.delayed(Duration.zero);
      expect(pool.activeVideoId, 'v_33');
      expect(pool.debugPlayingVideoIds(), ['v_33']);
      // v_33 was already in keep-behind window, so no new controller created for v_33
      expect(created['https://example.com/v_33.mp4']!.length, 1);
      expect(pool.totalCreatedControllers, beforeCount);
    });

    test('cancels in-flight preload / init immediately when fast-swiping past items', () async {
      final completers = <String, Completer<void>>{};
      final controllers = <String, FakeFeedVideoController>{};

      final pool = VideoControllerPool(
        preloadDebounce: Duration.zero,
        controllerFactory: (url) {
          final comp = Completer<void>();
          completers[url] = comp;
          final c = FakeFeedVideoController(
            url,
            initCompleter: comp,
            autoCompleteInit: false,
          );
          controllers[url] = c;
          return c;
        },
      );
      addTearDown(pool.dispose);

      final items = List<FeedItem>.generate(10, (i) => VideoItem(_makeVideo(i)));

      // Swipe rapidly 0 -> 1 -> 5 before any initialize() completes
      pool.updateFeedPosition(items: items, currentIndex: 0);
      pool.updateFeedPosition(items: items, currentIndex: 1);
      pool.updateFeedPosition(items: items, currentIndex: 5);

      // v_0 and v_1 must already be marked disposed/cancelled
      expect(controllers['https://example.com/v_0.mp4']!.isDisposed, isTrue);
      expect(controllers['https://example.com/v_1.mp4']!.isDisposed, isTrue);

      // Complete stale init of v_0 after swipe -> must NOT play or enter pool
      completers['https://example.com/v_0.mp4']!.complete();
      await Future<void>.delayed(Duration.zero);
      expect(pool.containsVideo('v_0'), isFalse);
      expect(controllers['https://example.com/v_0.mp4']!.isPlaying, isFalse);

      // Complete current v_5 init -> plays cleanly
      completers['https://example.com/v_5.mp4']!.complete();
      await Future<void>.delayed(Duration.zero);
      expect(pool.debugPlayingVideoIds(), ['v_5']);
    });

    test('enforces zero duplicate controllers when acquiring standalone video and pauses background feed', () async {
      final createdByUrl = <String, int>{};
      final pool = VideoControllerPool(
        preloadDebounce: Duration.zero,
        controllerFactory: (url) {
          createdByUrl[url] = (createdByUrl[url] ?? 0) + 1;
          return FakeFeedVideoController(url);
        },
      );
      addTearDown(pool.dispose);

      final v0 = _makeVideo(0);
      final v1 = _makeVideo(1);
      final items = [VideoItem(v0), VideoItem(v1)];

      pool.updateFeedPosition(items: items, currentIndex: 0);
      await Future<void>.delayed(Duration.zero);
      expect(pool.debugPlayingVideoIds(), ['v_0']);

      // Acquire same video v_0 from SingleVideoScreen -> reuses existing controller
      pool.acquireExternalVideo(v0, autoPlay: true);
      await Future<void>.delayed(Duration.zero);
      expect(createdByUrl['https://example.com/v_0.mp4'], 1);

      // Acquire different standalone video v_99 -> pauses v_0, plays only v_99
      pool.acquireExternalVideo(_makeVideo(99), autoPlay: true);
      await Future<void>.delayed(Duration.zero);
      expect(pool.debugPlayingVideoIds(), ['v_99']);
      expect(pool.debugUnmutedVideoIds(), ['v_99']);

      // Release v_99 -> resumes v_0 cleanly
      pool.releaseExternalVideo('v_99');
      await Future<void>.delayed(Duration.zero);
      expect(pool.debugPlayingVideoIds(), ['v_0']);
    });

    test('pauses and mutes all videos on tab switch, app background, and AdItem', () async {
      final pool = VideoControllerPool(
        preloadDebounce: Duration.zero,
        controllerFactory: (url) => FakeFeedVideoController(url),
      );
      addTearDown(pool.dispose);

      final items = <FeedItem>[
        VideoItem(_makeVideo(0)),
        AdItem(
          AdModel(
            adId: 'ad_1',
            videoUri: 'https://assets.mixkit.co/ad.mp4',
            sponsorName: 'ViFarm',
            description: 'Ad',
            targetUrl: 'https://vifarm.vn',
            thumbnail: '',
            status: 'active',
            startDate: 0,
            endDate: 9999999999999,
          ),
        ),
        VideoItem(_makeVideo(1)),
      ];

      pool.updateFeedPosition(items: items, currentIndex: 0);
      await Future<void>.delayed(Duration.zero);
      expect(pool.debugPlayingVideoIds(), ['v_0']);

      // Swipe onto AdItem -> all video pool controllers paused & muted
      pool.updateFeedPosition(items: items, currentIndex: 1);
      await Future<void>.delayed(Duration.zero);
      expect(pool.debugPlayingVideoIds(), isEmpty);
      expect(pool.debugUnmutedVideoIds(), isEmpty);

      // Back to video 0, then switch BottomNav tab away
      pool.updateFeedPosition(items: items, currentIndex: 0);
      await Future<void>.delayed(Duration.zero);
      expect(pool.debugPlayingVideoIds(), ['v_0']);

      pool.setFeedVisible(false);
      expect(pool.debugPlayingVideoIds(), isEmpty);
      expect(pool.debugUnmutedVideoIds(), isEmpty);

      // Return to Home tab -> resumes, then lock/background app -> pauses
      pool.setFeedVisible(true);
      await Future<void>.delayed(Duration.zero);
      expect(pool.debugPlayingVideoIds(), ['v_0']);

      pool.setAppResumed(false);
      expect(pool.debugPlayingVideoIds(), isEmpty);
      expect(pool.debugUnmutedVideoIds(), isEmpty);
    });

    test('Data Saver disables preload-ahead and revokes copyright_restricted videos immediately', () async {
      final createdUrls = <String>[];
      final pool = VideoControllerPool(
        preloadDebounce: Duration.zero,
        controllerFactory: (url) {
          createdUrls.add(url);
          return FakeFeedVideoController(url);
        },
      );
      addTearDown(pool.dispose);

      pool.setDataSaver(true);
      expect(pool.effectivePreloadAhead, 0);

      final items = List<FeedItem>.generate(5, (i) => VideoItem(_makeVideo(i)));
      pool.updateFeedPosition(items: items, currentIndex: 0);
      await Future<void>.delayed(Duration.zero);

      // Data Saver: only active v_0 is initialized (zero preload-ahead)
      expect(pool.activeControllerCount, 1);
      expect(pool.containsVideo('v_1'), isFalse);

      // Revoke visibility -> immediately stopped and evicted
      final restrictedItems = <FeedItem>[
        VideoItem(_makeVideo(0, moderationStatus: 'copyright_restricted', isPublic: false)),
        ...items.sublist(1),
      ];
      pool.updateFeedPosition(items: restrictedItems, currentIndex: 0);
      expect(pool.containsVideo('v_0'), isFalse);
      expect(pool.debugPlayingVideoIds(), isEmpty);
    });

    test('falls back from optimized playbackUrl to raw videoUri on init failure', () async {
      final attemptedUrls = <String>[];
      final pool = VideoControllerPool(
        preloadDebounce: Duration.zero,
        controllerFactory: (url) {
          attemptedUrls.add(url);
          final shouldFail = url.contains('br_1500k');
          return FakeFeedVideoController(url, failOnInit: shouldFail);
        },
      );
      addTearDown(pool.dispose);

      final v = _makeVideo(
        0,
        playbackUrl:
            'https://res.cloudinary.com/dbxinpidm/video/upload/f_mp4,vc_h264,q_auto:good,br_1500k,h_720,c_limit/v1/demo.mp4',
        videoUri: 'https://res.cloudinary.com/dbxinpidm/video/upload/v1/demo.mp4',
      );
      pool.updateFeedPosition(items: [VideoItem(v)], currentIndex: 0);
      await Future<void>.delayed(Duration.zero);
      await Future<void>.delayed(Duration.zero);

      expect(attemptedUrls.length, 2);
      expect(attemptedUrls.first, contains('br_1500k'));
      expect(attemptedUrls.last, 'https://res.cloudinary.com/dbxinpidm/video/upload/v1/demo.mp4');
      expect(pool.isVideoInitialized('v_0'), isTrue);
      expect(pool.debugPlayingVideoIds(), ['v_0']);
    });
  });
}
