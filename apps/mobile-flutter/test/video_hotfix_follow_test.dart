import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:video_player/video_player.dart';
import 'package:toptop_flutter/core/theme/app_colors.dart';
import 'package:toptop_flutter/core/theme/app_theme.dart';
import 'package:toptop_flutter/features/auth/providers/auth_provider.dart';
import 'package:toptop_flutter/features/profile/providers/profile_provider.dart';
import 'package:toptop_flutter/features/video_feed/widgets/feed_author_avatar.dart';
import 'package:toptop_flutter/features/video_feed/widgets/video_playback_overlay.dart';
import 'follow_button_regression_test.dart' show FollowUser, ControlledFollow;

VideoPlayerValue value({
  bool playing = false,
  bool buffering = false,
  bool initialized = true,
}) => VideoPlayerValue(
  duration: const Duration(seconds: 30),
  isInitialized: initialized,
  isPlaying: playing,
  isBuffering: buffering,
  size: const Size(360, 640),
);
FollowRingPainter painter(WidgetTester tester) =>
    tester
            .widget<CustomPaint>(find.byKey(const ValueKey('feed-follow-ring')))
            .painter!
        as FollowRingPainter;

Future<void> showAvatar(
  WidgetTester tester,
  ControlledFollow repo,
  Stream<bool> status, {
  bool reduced = false,
  GoRouter? router,
}) async {
  final avatar = MediaQuery(
    data: MediaQueryData(disableAnimations: reduced),
    child: const Scaffold(
      body: Column(
        children: [
          FeedAuthorAvatar(authorId: 'seller'),
          Icon(Icons.favorite, key: ValueKey('like-position')),
        ],
      ),
    ),
  );
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        currentUserProvider.overrideWithValue(FollowUser()),
        currentUserProfileProvider.overrideWith((ref) async => null),
        userProfileStreamProvider.overrideWith((ref, id) => Stream.value(null)),
        profileRepositoryProvider.overrideWithValue(repo),
        relationshipStatusProvider.overrideWith((ref, ids) => status),
      ],
      child: router == null
          ? MaterialApp(theme: AppTheme.darkTheme, home: avatar)
          : MaterialApp.router(theme: AppTheme.darkTheme, routerConfig: router),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets(
    'follow failure from old account does not change new account UI',
    (tester) async {
      final repo = ControlledFollow();
      final session = StateProvider((ref) => true);
      final container = ProviderContainer(
        overrides: [
          currentUserProvider.overrideWith(
            (ref) => ref.watch(session) ? FollowUser() : null,
          ),
          currentUserProfileProvider.overrideWith((ref) async => null),
          userProfileStreamProvider.overrideWith(
            (ref, id) => Stream.value(null),
          ),
          profileRepositoryProvider.overrideWithValue(repo),
          relationshipStatusProvider.overrideWith(
            (ref, ids) => Stream.value(false),
          ),
        ],
      );
      addTearDown(container.dispose);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(
            home: Scaffold(body: FeedAuthorAvatar(authorId: 'seller')),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('feed-follow-plus')));
      await tester.pump();
      container.read(session.notifier).state = false;
      await tester.pumpAndSettle();
      expect(painter(tester).progress, 0);
      repo.pending.completeError(StateError('old account denied'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('Chưa theo dõi được. Vui lòng thử lại.'), findsNothing);
    },
  );
  for (final state in [
    'initializing',
    'autoplay',
    'user-pause',
    'buffering',
    'stale-pause',
  ]) {
    testWidgets('Video overlay distinguishes $state using controller value', (
      tester,
    ) async {
      final controller = ValueNotifier(
        value(
          initialized: state != 'initializing',
          playing: state == 'autoplay' || state == 'stale-pause',
          buffering: state == 'buffering',
        ),
      );
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ValueListenableBuilder<VideoPlayerValue>(
              valueListenable: controller,
              builder: (context, actual, child) => VideoPlaybackOverlay(
                value: actual,
                pausedByUser:
                    state == 'user-pause' ||
                    state == 'stale-pause' ||
                    state == 'buffering',
              ),
            ),
          ),
        ),
      );
      expect(
        find.byIcon(Icons.play_arrow),
        state == 'user-pause' ? findsOneWidget : findsNothing,
      );
      if (state == 'buffering') {
        expect(find.byType(CircularProgressIndicator), findsOneWidget);
      }
      controller.value = value(playing: true);
      await tester.pump();
      expect(find.byIcon(Icons.play_arrow), findsNothing);
    });
  }
  testWidgets(
    'Existing follow is a complete green ring without entrance animation or tick badge',
    (tester) async {
      await showAvatar(tester, ControlledFollow(), Stream.value(true));
      expect(painter(tester).progress, 1);
      expect(painter(tester).color, AppColors.primary);
      expect(find.byIcon(Icons.check), findsNothing);
      expect(find.byIcon(Icons.check_circle), findsNothing);
    },
  );
  testWidgets(
    'Follow shrinks plus, animates ring and preserves Like position',
    (tester) async {
      final repo = ControlledFollow();
      final status = StreamController<bool>.broadcast();
      addTearDown(() => status.close());
      await showAvatar(tester, repo, status.stream);
      status.add(false);
      await tester.pumpAndSettle();
      final before = tester.getTopLeft(
        find.byKey(const ValueKey('like-position')),
      );
      await tester.tap(find.byKey(const ValueKey('feed-follow-plus')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 125));
      expect(painter(tester).progress, greaterThan(0));
      expect(painter(tester).progress, lessThan(1));
      expect(repo.writes, 1);
      expect(
        tester.getTopLeft(find.byKey(const ValueKey('like-position'))),
        before,
      );
      repo.pending.complete(true);
      status.add(true);
      await tester.pumpAndSettle();
      expect(painter(tester).progress, 1);
      expect(find.byIcon(Icons.check), findsNothing);
      status.add(false);
      await tester.pumpAndSettle();
      expect(painter(tester).progress, 0);
      expect(
        tester.getTopLeft(find.byKey(const ValueKey('like-position'))),
        before,
      );
      await tester.pumpWidget(const SizedBox());
      await tester.pump();
    },
  );
  testWidgets('Failed Follow rolls the ring back and blocks repeated writes', (
    tester,
  ) async {
    final repo = ControlledFollow();
    await showAvatar(tester, repo, Stream.value(false));
    await tester.tap(find.byKey(const ValueKey('feed-follow-plus')));
    await tester.pump();
    await tester.tap(
      find.byKey(const ValueKey('feed-follow-plus')),
      warnIfMissed: false,
    );
    expect(repo.writes, 1);
    repo.pending.completeError(StateError('denied'));
    await tester.pumpAndSettle();
    expect(painter(tester).progress, 0);
    expect(find.textContaining('Chưa theo dõi được'), findsOneWidget);
  });
  testWidgets('Reduced motion completes the green ring immediately', (
    tester,
  ) async {
    final repo = ControlledFollow();
    await showAvatar(tester, repo, Stream.value(false), reduced: true);
    await tester.tap(find.byKey(const ValueKey('feed-follow-plus')));
    await tester.pump();
    expect(painter(tester).progress, 1);
    repo.pending.complete(true);
    await tester.pumpAndSettle();
  });
  testWidgets('Avatar and ring navigate to UID profile; never unfollow', (
    tester,
  ) async {
    final repo = ControlledFollow();
    final router = GoRouter(
      initialLocation: '/home',
      routes: [
        GoRoute(
          path: '/home',
          builder: (context, state) =>
              const Scaffold(body: FeedAuthorAvatar(authorId: 'seller')),
        ),
        GoRoute(
          path: '/user/:id',
          builder: (context, state) => Scaffold(
            appBar: AppBar(),
            body: Text('Author ${state.pathParameters['id']}'),
          ),
        ),
      ],
    );
    addTearDown(router.dispose);
    await showAvatar(tester, repo, Stream.value(true), router: router);
    await tester.tapAt(
      tester.getTopLeft(find.byType(FeedAuthorAvatar)) + const Offset(29, 25),
    );
    await tester.pumpAndSettle();
    expect(find.text('Author seller'), findsOneWidget);
    expect(repo.writes, 0);
    router.pop();
    await tester.pumpAndSettle();
    expect(painter(tester).progress, 1);
  });
}
