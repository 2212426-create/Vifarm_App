import '../constants/app_constants.dart';

typedef SharedContentLink = ({String kind, String id, String route});

/// Decode existing share messages without trusting their preview metadata.
/// Destination screens still load current data and enforce visibility.
SharedContentLink? sharedContentLink(String text) {
  for (final prefix in AppConstants.shareUrlPrefixes) {
    final start = text.indexOf(prefix);
    if (start < 0) continue;
    final token = text
        .substring(start + prefix.length)
        .split(RegExp(r'''[\s)\]<>"']'''))
        .first;
    if (!RegExp(r'^[A-Za-z0-9_-]{1,160}$').hasMatch(token)) continue;
    for (final entry in const {
      'product': '/marketplace/products/',
      'store': '/store/',
      'profile': '/user/',
      'journal': '/journal/',
    }.entries) {
      if (!token.startsWith('${entry.key}_')) continue;
      final id = token.substring(entry.key.length + 1);
      if (id.isEmpty || id.length > 128) return null;
      return (
        kind: entry.key,
        id: id,
        route: '${entry.value}${Uri.encodeComponent(id)}',
      );
    }
    if (token.length <= 128) {
      return (
        kind: 'video',
        id: token,
        route: '/video/${Uri.encodeComponent(token)}',
      );
    }
  }
  return null;
}
