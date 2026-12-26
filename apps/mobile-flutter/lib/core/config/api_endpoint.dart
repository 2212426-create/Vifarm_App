/// Local HTTP is an explicit debug transport choice, independent of Firebase.
Uri? validatedApiEndpoint(
  String raw, {
  required bool debugBuild,
  required bool allowLocalHttp,
}) {
  final uri = Uri.tryParse(raw);
  if (uri == null ||
      !uri.hasAuthority ||
      uri.userInfo.isNotEmpty ||
      uri.hasQuery ||
      uri.hasFragment)
    return null;
  if (uri.scheme == 'https') return uri;
  if (debugBuild &&
      allowLocalHttp &&
      uri.scheme == 'http' &&
      const ['localhost', '127.0.0.1', '10.0.2.2'].contains(uri.host))
    return uri;
  return null;
}
