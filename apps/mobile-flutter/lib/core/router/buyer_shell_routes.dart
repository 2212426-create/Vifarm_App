import 'package:flutter/widgets.dart';
import 'package:go_router/go_router.dart';
import '../../shared/widgets/bottom_nav_shell.dart';

/// Inbox and discovery belong to the Home workspace. They reuse its navigator
/// and the existing four-tab shell, without adding another navigation bar.
StatefulShellRoute buyerShellRoutes({
  required WidgetBuilder home,
  required WidgetBuilder inbox,
  required WidgetBuilder search,
  required WidgetBuilder nearMe,
  required WidgetBuilder marketplace,
  required WidgetBuilder profile,
}) => StatefulShellRoute.indexedStack(
  builder: (context, state, shell) => BottomNavShell(navigationShell: shell),
  branches: [
    StatefulShellBranch(
      routes: [
        GoRoute(path: '/home', builder: (context, state) => home(context)),
        GoRoute(path: '/inbox', builder: (context, state) => inbox(context)),
        GoRoute(path: '/search', builder: (context, state) => search(context)),
      ],
    ),
    StatefulShellBranch(
      routes: [
        GoRoute(path: '/near-me', builder: (context, state) => nearMe(context)),
      ],
    ),
    StatefulShellBranch(
      routes: [
        GoRoute(
          path: '/marketplace',
          builder: (context, state) => marketplace(context),
        ),
      ],
    ),
    StatefulShellBranch(
      routes: [
        GoRoute(
          path: '/my-farm',
          builder: (context, state) => profile(context),
        ),
      ],
    ),
  ],
);
