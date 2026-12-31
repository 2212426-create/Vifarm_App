import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:url_launcher_platform_interface/url_launcher_platform_interface.dart';
import 'package:video_player/video_player.dart';
import 'package:video_player_platform_interface/video_player_platform_interface.dart';
import 'package:visibility_detector/visibility_detector.dart';
import 'package:toptop_flutter/features/auth/providers/auth_provider.dart';
import 'package:toptop_flutter/features/video_feed/models/ad_model.dart';
import 'package:toptop_flutter/features/video_feed/providers/video_provider.dart';
import 'package:toptop_flutter/features/video_feed/repositories/video_repository.dart';
import 'package:toptop_flutter/features/video_feed/widgets/ad_player_widget.dart';
import 'ads_delivery_test.dart' show creative;
import 'video_feed_permission_test.dart' show FeedUser;

class MediaPlatform extends VideoPlayerPlatform {
  final sources = <String>[];
  final disposed = <int>[];
  @override
  Future<void> init() async {}
  @override
  Future<int> create(DataSource source) async {
    sources.add(source.uri!);
    return sources.length;
  }

  @override
  Stream<VideoEvent> videoEventsFor(int id) => Stream.value(
    VideoEvent(
      eventType: VideoEventType.initialized,
      duration: const Duration(seconds: 30),
      size: const Size(240, 360),
    ),
  );
  @override
  Future<void> dispose(int id) async {
    disposed.add(id);
  }

  @override
  Future<void> setLooping(int id, bool value) async {}
  @override
  Future<void> setVolume(int id, double value) async {}
  @override
  Future<void> setPlaybackSpeed(int id, double value) async {}
  @override
  Future<void> setMixWithOthers(bool value) async {}
  @override
  Future<void> setPreventsDisplaySleepDuringVideoPlayback(
    int id,
    bool value,
  ) async {}
  @override
  Future<void> play(int id) async {}
  @override
  Future<void> pause(int id) async {}
  @override
  Future<void> seekTo(int id, Duration position) async {}
  @override
  Future<Duration> getPosition(int id) async => Duration.zero;
  @override
  Widget buildView(int id) => const ColoredBox(color: Colors.black);
}

class LaunchPlatform extends UrlLauncherPlatform {
  @override
  Null get linkDelegate => null;
  int opens = 0;
  Completer<bool>? pending;
  @override
  Future<bool> launchUrl(String url, LaunchOptions options) {
    opens++;
    return pending?.future ?? Future.value(true);
  }
}

class Metrics implements VideoRepository {
  int impressions = 0, views = 0, clicks = 0;
  final durations = <int>[];
  @override
  Future<void> logAdImpression({
    required String adId,
    required String userId,
  }) async {
    impressions++;
  }

  @override
  Future<void> logAdView({
    required String adId,
    required String userId,
    required int durationMs,
  }) async {
    durations.add(durationMs);
    views++;
  }

  @override
  Future<void> logAdClick({
    required String adId,
    required String userId,
  }) async {
    clicks++;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

final adState = StateProvider<AdModel>(
  (ref) => AdModel.fromMap({...creative(), 'ctaText': 'Open farm'}, 'a'),
);
Future<void> mount(
  WidgetTester tester,
  Metrics metrics, {
  bool guest = false,
}) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        currentUserProvider.overrideWithValue(guest ? null : FeedUser('buyer')),
        videoRepositoryProvider.overrideWithValue(metrics),
        videoMuteProvider.overrideWith((ref) => true),
      ],
      child: MaterialApp(
        home: Scaffold(
          body: Consumer(
            builder: (context, ref, child) =>
                AdPlayerWidget(ad: ref.watch(adState)),
          ),
        ),
      ),
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 100));
  await tester.pump();
  expect(find.byType(VideoPlayer), findsOneWidget);
}

Future<void> cleanup(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pump();
}

void main() {
  late MediaPlatform media;
  late LaunchPlatform links;
  setUp(() {
    media = MediaPlatform();
    links = LaunchPlatform();
    VideoPlayerPlatform.instance = media;
    UrlLauncherPlatform.instance = links;
    VisibilityDetectorController.instance.updateInterval = Duration.zero;
  });
  testWidgets(
    'continuous two-second view excludes background time; one impression/view per widget',
    (tester) async {
      final metrics = Metrics();
      await mount(tester, metrics);
      expect(metrics.impressions, 1);
      await tester.pump(const Duration(milliseconds: 1200));
      expect(metrics.views, 0);
      final observer =
          tester.state(find.byType(AdPlayerWidget)) as WidgetsBindingObserver;
      observer.didChangeAppLifecycleState(AppLifecycleState.paused);
      await tester.pump(const Duration(seconds: 3));
      expect(metrics.views, 0);
      observer.didChangeAppLifecycleState(AppLifecycleState.resumed);
      await tester.pump();
      await tester.pump();
      expect(
        tester
            .widget<VideoPlayer>(find.byType(VideoPlayer))
            .controller
            .value
            .isPlaying,
        isTrue,
      );
      await tester.pump(const Duration(milliseconds: 1200));
      expect(metrics.views, 0);
      await tester.pump(const Duration(milliseconds: 1000));
      await tester.pump();
      expect(metrics.views, 1);
      expect(metrics.durations, [2000]);
      await tester.pump(const Duration(seconds: 3));
      expect(metrics.views, 1);
      expect(metrics.impressions, 1);
      await cleanup(tester);
    },
  );
  testWidgets(
    'user pause cancels partial watch; guests never attempt authenticated metrics',
    (tester) async {
      final metrics = Metrics();
      await mount(tester, metrics);
      await tester.pump(const Duration(milliseconds: 1200));
      await tester.tap(find.byType(VideoPlayer));
      await tester.pump(const Duration(seconds: 3));
      expect(metrics.views, 0);
      await cleanup(tester);
      final guest = Metrics();
      await mount(tester, guest, guest: true);
      await tester.pump(const Duration(seconds: 3));
      expect(guest.impressions + guest.views + guest.clicks, 0);
      await cleanup(tester);
    },
  );
  testWidgets(
    'rapid CTA taps while opening are coalesced; analytics click stays one per exposure',
    (tester) async {
      final metrics = Metrics();
      await mount(tester, metrics);
      links.pending = Completer<bool>();
      await tester.tap(find.text('Open farm'));
      await tester.pump();
      await tester.tap(find.text('Open farm'));
      await tester.pump();
      expect(links.opens, 1);
      expect(metrics.clicks, 1);
      links.pending!.complete(true);
      await tester.pump();
      await tester.pump();
      await cleanup(tester);
    },
  );
  testWidgets(
    'creative replacement switches controller; long labels fit a narrow phone',
    (tester) async {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final metrics = Metrics();
      await mount(tester, metrics);
      expect(media.sources, hasLength(1));
      final previousController = tester
          .widget<VideoPlayer>(find.byType(VideoPlayer))
          .controller;
      final c = ProviderScope.containerOf(
        tester.element(find.byType(AdPlayerWidget)),
      );
      c.read(adState.notifier).state = AdModel.fromMap({
        ...creative(),
        'videoUrl': 'https://media.example/replaced.webm',
        'ctaText': 'Long action ' * 30,
        'advertiserName': 'Long sponsor ' * 30,
      }, 'a');
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump();
      expect(media.sources.last, 'https://media.example/replaced.webm');
      expect(
        tester.widget<VideoPlayer>(find.byType(VideoPlayer)).controller,
        isNot(same(previousController)),
      );
      expect(tester.takeException(), isNull);
      await cleanup(tester);
    },
  );
}
