import 'package:visibility_detector/visibility_detector.dart';
import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:toptop_flutter/features/auth/models/profile_model.dart';
import 'package:toptop_flutter/features/video_feed/layouts/video_feed_screen.dart';
import 'package:toptop_flutter/features/video_feed/models/feed_item.dart';
import 'package:toptop_flutter/features/video_feed/models/video_model.dart';
import 'package:toptop_flutter/features/video_feed/providers/video_provider.dart';
import 'package:toptop_flutter/features/video_feed/services/recsys_service.dart';
import 'package:toptop_flutter/features/video_feed/services/video_controller_pool.dart';
import 'package:video_player/video_player.dart';

class _HangingClient extends http.BaseClient {
  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) {
    // Never completes: simulates dead tunnel / unreachable server
    return Completer<http.StreamedResponse>().future;
  }
}

class _ProbeCountingClient extends http.BaseClient {
  final void Function(String url) onHealthCheck;

  _ProbeCountingClient({required this.onHealthCheck});

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    if (request.url.host.endsWith('firebaseio.com')) {
      return http.StreamedResponse(
        Stream.value(utf8.encode('"https://dead-tunnel.trycloudflare.com"')),
        200,
      );
    }
    if (request.url.path == '/health') {
      onHealthCheck(request.url.toString());
      return http.StreamedResponse(Stream.value(utf8.encode('down')), 503);
    }
    return http.StreamedResponse(Stream.value(utf8.encode('null')), 404);
  }
}

class _OnlineRecSysClient extends http.BaseClient {
  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    if (request.url.path == '/health') {
      return http.StreamedResponse(
        Stream.value(utf8.encode('{"status":"ok"}')),
        200,
      );
    }
    if (request.url.path == '/api/v1/recommend') {
      final body = jsonEncode({
        'recommendations': [
          {
            'videoId': 'rec_approved',
            'videoUri':
                'https://res.cloudinary.com/dbxinpidm/video/upload/v1/rec.mp4',
            'authorId': 'u1',
            'username': 'farmer1',
            'status': 'active',
            'moderationStatus': 'approved',
            'isPublic': true,
            'timestamp': 1700000000000,
          },
          {
            'videoId': 'rec_restricted',
            'videoUri':
                'https://res.cloudinary.com/dbxinpidm/video/upload/v1/bad.mp4',
            'authorId': 'u2',
            'username': 'farmer2',
            'moderationStatus': 'copyright_restricted',
            'isPublic': false,
            'timestamp': 1700000000000,
          },
        ],
      });
      return http.StreamedResponse(Stream.value(utf8.encode(body)), 200);
    }
    return http.StreamedResponse(Stream.value(utf8.encode('null')), 200);
  }
}

class _StubController implements FeedVideoController {
  @override
  final String dataSource;
  bool _initialized = false;
  bool _playing = false;
  bool _disposed = false;
  double _volume = 1.0;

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
  void addListener(VoidCallback listener) {}

  @override
  Future<void> dispose() async {
    _disposed = true;
    _playing = false;
  }

  @override
  Future<void> initialize() async {
    if (!_disposed) _initialized = true;
  }

  @override
  Future<void> pause() async {
    _playing = false;
  }

  @override
  Future<void> play() async {
    if (!_disposed) _playing = true;
  }

  @override
  void removeListener(VoidCallback listener) {}

  @override
  Future<void> setLooping(bool looping) async {}

  @override
  Future<void> setVolume(double volume) async {
    _volume = volume;
  }
}

void main() {
  setUp(() {
    VisibilityDetectorController.instance.updateInterval = Duration.zero;
  });

  group('RecSysService bounded timeout tests', () {
    test(
      'falls back cleanly to null within bounded deadline when offline/hanging',
      () async {
        final service = RecSysService(
          client: _HangingClient(),
          idTokenProvider: () async => null,
          healthTimeout: const Duration(milliseconds: 50),
          rtdbTimeout: const Duration(milliseconds: 50),
          resolutionDeadline: const Duration(milliseconds: 100),
          recommendTimeout: const Duration(milliseconds: 100),
          configuredApiUrl: '',
          prefsUrlReader: () async => null,
        );

        final sw = Stopwatch()..start();
        final recs = await service.getRecommendations(userId: 'u1', limit: 10);
        sw.stop();

        expect(recs, isNull);
        expect(sw.elapsedMilliseconds, lessThan(1000));
      },
    );

    test(
      'deduplicates identical dead URLs across RTDB REST and SharedPreferences probes',
      () async {
        var deadUrlHealthCalls = 0;
        final client = _ProbeCountingClient(
          onHealthCheck: (url) {
            if (url.contains('dead-tunnel.trycloudflare.com')) {
              deadUrlHealthCalls++;
            }
          },
        );

        final service = RecSysService(
          client: client,
          idTokenProvider: () async => null,
          healthTimeout: const Duration(milliseconds: 50),
          rtdbTimeout: const Duration(milliseconds: 50),
          resolutionDeadline: const Duration(milliseconds: 400),
          configuredApiUrl: '',
          prefsUrlReader: () async => 'https://dead-tunnel.trycloudflare.com',
        );

        final resolved = await service.getActiveApiUrl();
        expect(resolved, isNull);
        expect(deadUrlHealthCalls, 1);
      },
    );

    test(
      'returns approved public recommendations when online and filters restricted items',
      () async {
        final service = RecSysService(
          client: _OnlineRecSysClient(),
          idTokenProvider: () async => null,
          configuredApiUrl: 'http://127.0.0.1:8000',
        );

        final recs = await service.getRecommendations(userId: 'u1', limit: 10);
        expect(recs, isNotNull);
        expect(recs!.map((v) => v.videoId).toList(), ['rec_approved']);
      },
    );
  });

  group('VideoFeedScreen pool integration widget tests', () {
    testWidgets(
      'plays only active item, enforces bounds on swipe, and pauses on lifecycle inactive',
      (tester) async {
        final pool = VideoControllerPool(
          preloadDebounce: Duration.zero,
          controllerFactory: (url) => _StubController(url),
        );

        final items = List<FeedItem>.generate(
          6,
          (i) => VideoItem(
            VideoModel(
              videoId: 'vid_$i',
              videoUri: 'https://example.com/vid_$i.mp4',
              authorId: 'auth_$i',
              username: 'nongdan_$i',
              description: 'Video $i #dalat',
              moderationStatus: 'approved',
              isPublic: true,
              timestamp: 1700000000000 - i * 1000,
            ),
          ),
        );

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              isLocalDemoModeProvider.overrideWithValue(true),
              videoControllerPoolProvider.overrideWith((ref) => pool),
              homeFeedProvider.overrideWithValue(AsyncValue.data(items)),
              videoAuthorProfileProvider.overrideWith(
                (ref, uid) => Future.value(
                  ProfileModel(
                    userId: uid,
                    username: 'user_$uid',
                    fullname: 'User',
                  ),
                ),
              ),
            ],
            child: const MaterialApp(home: VideoFeedScreen()),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));

        expect(pool.activeVideoId, 'vid_0');
        expect(pool.debugPlayingVideoIds(), ['vid_0']);
        expect(pool.activeControllerCount, lessThanOrEqualTo(4));

        // Swipe down to page 1 (use bounded pumps because VideoOverlay marquee repeats infinitely)
        await tester.drag(find.byType(PageView), const Offset(0, -600));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));

        expect(pool.activeVideoId, 'vid_1');
        expect(pool.debugPlayingVideoIds(), ['vid_1']);
        expect(pool.debugUnmutedVideoIds(), ['vid_1']);

        // Simulate app background / lock -> pauses all playback
        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
        await tester.pump();
        expect(pool.debugPlayingVideoIds(), isEmpty);
        expect(pool.debugUnmutedVideoIds(), isEmpty);

        // Resume app -> resumes active video
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.resumed,
        );
        await tester.pump();
        expect(pool.debugPlayingVideoIds(), ['vid_1']);
      },
    );
  });
}
