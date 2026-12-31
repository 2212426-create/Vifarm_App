import '../../../core/router/shared_content_link.dart';

/// Accept an existing video ID, a canonical share link or a /video/:id link.
/// Arbitrary media URLs are not video document identifiers.
String? journalVideoId(String? value) {
  final text = value?.trim() ?? '';
  if (text.isEmpty) return null;
  if (RegExp(r'^[A-Za-z0-9_-]{1,128}$').hasMatch(text)) return text;
  final shared = sharedContentLink(text);
  if (shared != null) return shared.kind == 'video' ? shared.id : null;
  final uri = Uri.tryParse(text);
  if (uri == null ||
      (uri.hasScheme && !['http', 'https'].contains(uri.scheme))) {
    return null;
  }
  final route = Uri.tryParse(
    uri.fragment.startsWith('/') ? uri.fragment : uri.path,
  );
  if (route == null ||
      route.pathSegments.length != 2 ||
      route.pathSegments.first != 'video')
    return null;
  final id = route.pathSegments[1];
  return RegExp(r'^[A-Za-z0-9_-]{1,128}$').hasMatch(id) ? id : null;
}
