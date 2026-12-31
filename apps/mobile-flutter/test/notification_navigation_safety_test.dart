import 'dart:async';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:toptop_flutter/features/chat/layouts/notifications_screen.dart';
import 'package:toptop_flutter/features/chat/models/notification_model.dart';
import 'package:toptop_flutter/features/chat/providers/chat_provider.dart';
import 'package:toptop_flutter/features/chat/widgets/notification_tile.dart';
import 'package:toptop_flutter/features/auth/providers/auth_provider.dart';
import 'package:toptop_flutter/features/chat/repositories/chat_repository.dart';

class NoticeUser extends Fake implements User {
  @override
  final String uid;
  NoticeUser(this.uid);
}

class NoticeReads extends Fake implements ChatRepository {
  final pending = Completer<void>();
  final owners = <String>[];
  @override
  Future<void> markNotificationRead(String uid, String id) async {
    owners.add(uid);
    await pending.future;
  }
}

void main() {
  late bool previousUrlPolicy;
  setUp(() {
    previousUrlPolicy = GoRouter.optionURLReflectsImperativeAPIs;
    // Match app_router.dart: pushed notification targets are reflected in URL.
    GoRouter.optionURLReflectsImperativeAPIs = true;
  });
  tearDown(() => GoRouter.optionURLReflectsImperativeAPIs = previousUrlPolicy);
  testWidgets(
    'quote notification preserves its exact target without acknowledging again',
    (tester) async {
      final router = GoRouter(
        initialLocation: '/notifications',
        routes: [
          GoRoute(
            path: '/notifications',
            builder: (_, _) => Scaffold(
              body: NotificationTile(
                notification: NotificationModel(
                  notificationId: 'quote-event',
                  fromUsername: 'seller',
                  action: 'quote_quoted',
                  timestamp: 1,
                  quoteId: 'quote_1',
                  isRead: true,
                ),
              ),
            ),
          ),
          GoRoute(
            path: '/quote-requests',
            builder: (_, state) => Scaffold(
              body: Text('Target ${state.uri.queryParameters['quoteId']}'),
            ),
          ),
        ],
      );
      addTearDown(router.dispose);
      await tester.pumpWidget(MaterialApp.router(routerConfig: router));
      await tester.pumpAndSettle();
      await tester.tap(find.byType(InkWell).first);
      await tester.pumpAndSettle();
      expect(
        router.routeInformationProvider.value.uri.queryParameters['quoteId'],
        'quote_1',
      );
      expect(find.text('Target quote_1'), findsOneWidget);
    },
  );
  testWidgets(
    'already-read notification cannot push the destination twice before a frame',
    (tester) async {
      final router = GoRouter(
        initialLocation: '/notifications',
        routes: [
          GoRoute(
            path: '/notifications',
            builder: (_, _) => Scaffold(
              body: NotificationTile(
                notification: NotificationModel(
                  fromUsername: 'seller',
                  action: '3',
                  timestamp: 1,
                  fromUid: 'seller',
                  isRead: true,
                ),
              ),
            ),
          ),
          GoRoute(
            path: '/chat/seller',
            builder: (_, _) => const Scaffold(body: Text('Destination')),
          ),
        ],
      );
      addTearDown(router.dispose);
      await tester.pumpWidget(MaterialApp.router(routerConfig: router));
      await tester.pumpAndSettle();
      await tester.tap(find.byType(InkWell).first);
      await tester.tap(find.byType(InkWell).first);
      await tester.pumpAndSettle();
      router.pop();
      await tester.pumpAndSettle();
      expect(router.routeInformationProvider.value.uri.path, '/notifications');
    },
  );
  testWidgets(
    'notification acknowledgement cannot move to another account before or during its await',
    (tester) async {
      final identity = StateProvider<User?>((ref) => NoticeUser('buyer'));
      final reads = NoticeReads();
      final container = ProviderContainer(
        overrides: [
          currentUserProvider.overrideWith((ref) => ref.watch(identity)),
          chatRepositoryProvider.overrideWithValue(reads),
          notificationsProvider.overrideWith(
            (ref) => Stream.value([
              NotificationModel(
                notificationId: 'event',
                fromUsername: 'seller',
                action: '3',
                timestamp: 1,
                fromUid: 'seller',
              ),
            ]),
          ),
        ],
      );
      final router = GoRouter(
        initialLocation: '/notifications',
        routes: [
          GoRoute(
            path: '/notifications',
            builder: (_, _) => const NotificationsScreen(),
          ),
          GoRoute(
            path: '/chat/seller',
            builder: (_, _) =>
                const Scaffold(body: Text('Wrong account destination')),
          ),
        ],
      );
      addTearDown(container.dispose);
      addTearDown(router.dispose);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp.router(routerConfig: router),
        ),
      );
      await tester.pumpAndSettle();
      final old = tester.widget<NotificationTile>(
        find.byType(NotificationTile),
      );
      container.read(identity.notifier).state = NoticeUser('other');
      await expectLater(old.onRead!(), throwsStateError);
      expect(old.canOpen!(), isFalse);
      expect(reads.owners, isEmpty);
      container.read(identity.notifier).state = NoticeUser('buyer');
      await tester.pumpAndSettle();
      await tester.tap(find.byType(InkWell).first);
      await tester.pump();
      expect(reads.owners, ['buyer']);
      container.read(identity.notifier).state = NoticeUser('other');
      await tester.pump();
      reads.pending.complete();
      await tester.pumpAndSettle();
      expect(router.routeInformationProvider.value.uri.path, '/notifications');
      expect(reads.owners, ['buyer']);
      expect(tester.takeException(), isNull);
    },
  );
  for (final failFirst in [false, true]) {
    testWidgets(
      'notification pending read is single-flight; retry=$failFirst',
      (tester) async {
        var reads = 0;
        final pending = Completer<void>();
        final router = GoRouter(
          initialLocation: '/notifications',
          routes: [
            GoRoute(
              path: '/notifications',
              builder: (_, _) => Scaffold(
                body: NotificationTile(
                  notification: NotificationModel(
                    fromUsername: 'seller',
                    action: '3',
                    timestamp: 1,
                    fromUid: 'seller',
                  ),
                  onRead: () async {
                    reads++;
                    if (failFirst && reads == 1) {
                      throw StateError('isolated failure');
                    }
                    await pending.future;
                  },
                ),
              ),
            ),
            GoRoute(
              path: '/chat/seller',
              builder: (_, _) => const Scaffold(body: Text('Destination')),
            ),
          ],
        );
        addTearDown(router.dispose);
        await tester.pumpWidget(MaterialApp.router(routerConfig: router));
        await tester.pumpAndSettle();
        if (failFirst) {
          await tester.tap(find.byType(InkWell).first);
          await tester.pump();
        }
        await tester.tap(find.byType(InkWell).first);
        await tester.tap(find.byType(InkWell).first);
        await tester.pump();
        expect(reads, failFirst ? 2 : 1);
        pending.complete();
        await tester.pumpAndSettle();
        expect(find.text('Destination'), findsOneWidget);
        router.pop();
        await tester.pumpAndSettle();
        expect(
          router.routeInformationProvider.value.uri.path,
          '/notifications',
        );
      },
    );
  }
  test(
    'legacy numeric action and malformed optional fields do not crash a notification list',
    () {
      final n = NotificationModel.fromMap({
        'action': 3,
        'timestamp': '1000',
        'fromUid': 'seller',
        'roomId': 'buyer_seller',
        'videoId': {'bad': true},
      }, id: 'event');
      expect(n.action, '3');
      expect(n.timestamp, 1000);
      expect(n.videoId, isNull);
      expect(n.toMap()['fromUid'], 'seller');
      expect(n.copyWith().toMap()['roomId'], 'buyer_seller');
    },
  );

  for (final action in ['0', '3']) {
    testWidgets(
      'notification $action opens the actual actor after acknowledging read',
      (tester) async {
        int reads = 0;
        final dest = action == '0' ? '/user/seller' : '/chat/seller';
        final router = GoRouter(
          initialLocation: '/notifications',
          routes: [
            GoRoute(
              path: '/notifications',
              builder: (context, state) => Scaffold(
                body: NotificationTile(
                  notification: NotificationModel.fromMap({
                    'fromUid': 'seller',
                    'fromUsername': 'Seller',
                    'action': action,
                    'timestamp': 1000,
                    'roomId': 'buyer_seller',
                  }),
                  onRead: () async {
                    reads++;
                  },
                ),
              ),
            ),
            GoRoute(
              path: dest,
              builder: (context, state) =>
                  const Scaffold(body: Text('Exact destination')),
            ),
          ],
        );
        addTearDown(router.dispose);
        await tester.pumpWidget(MaterialApp.router(routerConfig: router));
        await tester.pumpAndSettle();
        await tester.tap(find.byType(InkWell).first);
        await tester.pumpAndSettle();
        expect(reads, 1);
        expect(find.text('Exact destination'), findsOneWidget);
        expect(router.canPop(), isTrue);
      },
    );
  }
  testWidgets('failed read acknowledgement does not navigate', (tester) async {
    final router = GoRouter(
      initialLocation: '/notifications',
      routes: [
        GoRoute(
          path: '/notifications',
          builder: (context, state) => Scaffold(
            body: NotificationTile(
              notification: NotificationModel.fromMap({
                'fromUid': 'seller',
                'fromUsername': 'Seller',
                'action': '3',
                'timestamp': 1000,
              }),
              onRead: () async {
                throw StateError('isolated unavailable');
              },
            ),
          ),
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(MaterialApp.router(routerConfig: router));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(InkWell).first);
    await tester.pumpAndSettle();
    expect(router.routeInformationProvider.value.uri.path, '/notifications');
    expect(
      find.text('Chưa thể đánh dấu đã đọc. Vui lòng thử lại.'),
      findsOneWidget,
    );
  });
  testWidgets(
    'legacy actor-less follow shows an error instead of inventing a UID',
    (tester) async {
      var reads = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: NotificationTile(
              notification: NotificationModel(
                fromUsername: 'Old name',
                action: '0',
                timestamp: 1000,
              ),
              onRead: () async {
                reads++;
              },
            ),
          ),
        ),
      );
      await tester.tap(find.byType(InkWell).first);
      await tester.pumpAndSettle();
      expect(
        find.text(
          'Thông báo này chưa có liên kết hợp lệ. Trạng thái đọc được giữ nguyên.',
        ),
        findsOneWidget,
      );
      expect(reads, 0);
    },
  );
  for (final dark in [false, true]) {
    testWidgets(
      'notification actor is readable in ${dark ? 'dark' : 'light'} theme',
      (tester) async {
        final theme = dark ? ThemeData.dark() : ThemeData.light();
        await tester.pumpWidget(
          MaterialApp(
            theme: theme,
            home: Scaffold(
              body: NotificationTile(
                notification: NotificationModel(
                  fromUsername: 'Seller',
                  action: '0',
                  timestamp: 1000,
                ),
              ),
            ),
          ),
        );
        expect(
          tester.widget<Text>(find.text('@Seller')).style!.color,
          theme.colorScheme.onSurface,
        );
      },
    );
  }
  testWidgets('notification page opened directly has a safe back destination', (
    tester,
  ) async {
    final router = GoRouter(
      initialLocation: '/notifications',
      routes: [
        GoRoute(
          path: '/notifications',
          builder: (context, state) => const NotificationsScreen(),
        ),
        GoRoute(
          path: '/inbox',
          builder: (context, state) => const Scaffold(body: Text('Inbox')),
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          notificationsProvider.overrideWith((ref) => Stream.value([])),
        ],
        child: MaterialApp.router(routerConfig: router),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.arrow_back));
    await tester.pumpAndSettle();
    expect(router.routeInformationProvider.value.uri.path, '/inbox');
    expect(tester.takeException(), isNull);
  });
}
