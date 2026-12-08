import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

String safeReturnLocation(String? value) {
  final uri = Uri.tryParse(value ?? '');
  if (uri == null ||
      uri.hasScheme ||
      uri.hasAuthority ||
      !uri.path.startsWith('/') ||
      uri.path.startsWith('//') ||
      uri.path.startsWith('/auth') ||
      uri.path == '/session')
    return '/home';
  return uri.toString();
}

/// Replace the route tree once; never push a second copy of an existing shell.
void requestAuthentication(BuildContext context) {
  final router = GoRouter.of(context);
  final uri = router.routeInformationProvider.value.uri;
  if (uri.path.startsWith('/auth') || uri.path == '/session') return;
  router.go(
    Uri(path: '/auth', queryParameters: {'from': uri.toString()}).toString(),
  );
}

String authDestination(BuildContext context, String path) {
  final from = GoRouterState.of(context).uri.queryParameters['from'];
  return Uri(
    path: path,
    queryParameters: from == null ? null : {'from': safeReturnLocation(from)},
  ).toString();
}

void cancelAuthentication(BuildContext context) {
  final from = safeReturnLocation(
    GoRouterState.of(context).uri.queryParameters['from'],
  );
  context.go(isPublicLocation(from) ? from : '/home');
}

bool isPublicLocation(String location) {
  final path = Uri.parse(location).path;
  if ([
    '/',
    '/home',
    '/near-me',
    '/marketplace',
    '/search',
    '/profile',
    '/my-farm',
  ].contains(path))
    return true;
  if (RegExp(r'^/hashtag/[^/]+$').hasMatch(path)) return true;
  if (RegExp(r'^/store/[^/]+$').hasMatch(path) && path != '/store/register')
    return true;
  if (RegExp(r'^/marketplace/products/[^/]+$').hasMatch(path) &&
      path != '/marketplace/products/create')
    return true;
  if (RegExp(r'^/journal/[^/]+$').hasMatch(path) && path != '/journal/create')
    return true;
  if (RegExp(r'^/video/[^/]+$').hasMatch(path) && path != '/video/description')
    return true;
  return RegExp(r'^/user/[^/]+$').hasMatch(path);
}
