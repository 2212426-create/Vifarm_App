import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:toptop_flutter/core/router/buyer_shell_routes.dart';
import 'package:toptop_flutter/core/router/detail_navigation.dart';
import 'package:toptop_flutter/features/auth/providers/auth_provider.dart';

void main() {
  testWidgets('shared Back respects a detail form PopScope', (tester) async {
    var blockedPops = 0;
    final router = GoRouter(
      initialLocation: '/home',
      routes: [
        GoRoute(
          path: '/home',
          builder: (context, state) => Scaffold(
            body: TextButton(
              onPressed: () => context.push('/edit'),
              child: const Text('Open form'),
            ),
          ),
        ),
        GoRoute(
          path: '/edit',
          builder: (context, state) => PopScope(
            canPop: false,
            onPopInvokedWithResult: (didPop, result) {
              if (!didPop) blockedPops++;
            },
            child: Scaffold(
              appBar: DetailAppBar(title: const Text('Unsaved form')),
            ),
          ),
        ),
      ],
    );
    await tester.pumpWidget(MaterialApp.router(routerConfig: router));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Open form'));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    expect(find.text('Unsaved form'), findsOneWidget);
    expect(blockedPops, 1);
    await tester.pumpWidget(const SizedBox());
    router.dispose();
  });
  for (final width in [390.0, 768.0, 1366.0]) {
    for (final brightness in Brightness.values) {
      testWidgets(
        'Inbox deep link has one shell, preserved tabs and detail Back ($width/$brightness)',
        (tester) async {
          tester.view.physicalSize = Size(width, 900);
          tester.view.devicePixelRatio = 1;
          addTearDown(tester.view.resetPhysicalSize);
          addTearDown(tester.view.resetDevicePixelRatio);
          final oldUrlPolicy = GoRouter.optionURLReflectsImperativeAPIs;
          GoRouter.optionURLReflectsImperativeAPIs = true;
          addTearDown(
            () => GoRouter.optionURLReflectsImperativeAPIs = oldUrlPolicy,
          );
          var homeBuilds = 0;
          final router = GoRouter(
            initialLocation: '/inbox',
            routes: [
              buyerShellRoutes(
                home: (_) {
                  homeBuilds++;
                  return const Scaffold(body: Text('Feed destination'));
                },
                inbox: (context) => Scaffold(
                  appBar: AppBar(title: const Text('Inbox destination')),
                  body: TextButton(
                    onPressed: () => context.push('/chat/test-peer'),
                    child: const Text('Open test Chat'),
                  ),
                ),
                search: (_) => const Scaffold(body: Text('Search destination')),
                nearMe: (_) =>
                    const Scaffold(body: Text('Weather destination')),
                marketplace: (_) =>
                    const Scaffold(body: TextField(key: Key('market-filter'))),
                profile: (_) =>
                    const Scaffold(body: Text('Profile destination')),
              ),
              GoRoute(
                path: '/chat/:peer',
                builder: (context, state) => Scaffold(
                  appBar: DetailAppBar(title: const Text('Chat destination')),
                  body: const Text('Chat content'),
                ),
              ),
            ],
          );
          await tester.pumpWidget(
            ProviderScope(
              overrides: [currentUserProvider.overrideWithValue(null)],
              child: MaterialApp.router(
                theme: ThemeData(brightness: brightness),
                routerConfig: router,
              ),
            ),
          );
          await tester.pumpAndSettle();
          expect(find.text('Inbox destination'), findsOneWidget);
          expect(find.text('Trang chủ'), findsOneWidget);
          expect(find.text('Chợ'), findsOneWidget);
          expect(
            homeBuilds,
            0,
            reason: 'Direct Inbox must not initialize the media feed',
          );

          await tester.tap(find.text('Open test Chat'));
          await tester.pumpAndSettle();
          expect(
            router.routeInformationProvider.value.uri.path,
            '/chat/test-peer',
          );
          expect(
            find.text('Trang chủ'),
            findsNothing,
            reason: 'Detail page hides the main shell',
          );
          await tester.tap(find.byType(BackButton));
          await tester.pumpAndSettle();
          expect(find.text('Inbox destination'), findsOneWidget);

          await tester.tap(find.text('Chợ'));
          await tester.pumpAndSettle();
          await tester.enterText(
            find.byKey(const Key('market-filter')),
            'retained filter',
          );
          await tester.tap(find.text('Cá nhân'));
          await tester.pumpAndSettle();
          await tester.tap(find.text('Chợ'));
          await tester.pumpAndSettle();
          expect(
            tester
                    .widget<TextField>(find.byKey(const Key('market-filter')))
                    .controller
                    ?.text ??
                tester
                    .widget<EditableText>(find.byType(EditableText))
                    .controller
                    .text,
            'retained filter',
          );
          await tester.tap(find.text('Trang chủ'));
          await tester.pumpAndSettle();
          expect(
            find.text('Feed destination'),
            findsOneWidget,
            reason: 'Home must not strand the user back in Inbox',
          );
          final beforeReselect = homeBuilds;
          await tester.tap(find.text('Trang chủ'));
          await tester.pumpAndSettle();
          expect(homeBuilds, beforeReselect);

          router.go('/chat/test-peer');
          await tester.pumpAndSettle();
          await tester.tap(find.byType(BackButton));
          await tester.pumpAndSettle();
          expect(
            find.text('Inbox destination'),
            findsOneWidget,
            reason: 'Direct Chat link exits safely without a previous page',
          );
          expect(tester.takeException(), isNull);
          await tester.pumpWidget(const SizedBox());
          router.dispose();
        },
      );
    }
  }
}
