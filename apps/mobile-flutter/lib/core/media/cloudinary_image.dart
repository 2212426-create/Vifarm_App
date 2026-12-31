/// Public delivery only. Never modifies stored URLs, signed URLs or originals.
String cloudinaryImageDelivery(String source, {double? displayWidth}) {
  final raw = source.trim();
  final uri = Uri.tryParse(raw);
  if (uri == null ||
      uri.scheme != 'https' ||
      uri.host != 'res.cloudinary.com' ||
      uri.hasQuery ||
      uri.hasFragment) {
    return raw;
  }
  const marker = '/image/upload/';
  final at = uri.path.indexOf(marker);
  if (at < 0) return raw;
  final tail = uri.path.substring(at + marker.length);
  final first = tail.split('/').first;
  // Preserve existing/signed/custom transformations and avoid stacking.
  if (first.contains(',') ||
      first.startsWith('s--') ||
      RegExp(r'^(t_|q_|f_|w_|h_|c_)').hasMatch(first)) {
    return raw;
  }
  final requested = displayWidth != null && displayWidth.isFinite
      ? displayWidth * 2
      : 960;
  final size = requested <= 160
      ? 160
      : requested <= 480
      ? 480
      : 960;
  return uri
      .replace(
        path:
            '${uri.path.substring(0, at + marker.length)}c_limit,w_$size/q_auto/f_auto/$tail',
      )
      .toString();
}
