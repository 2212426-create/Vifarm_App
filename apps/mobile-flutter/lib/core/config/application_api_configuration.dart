import 'package:flutter/foundation.dart';
import 'api_endpoint.dart';

/// Compile-time transport configuration. Native builds never guess a host.
class ApplicationApiConfiguration {
  const ApplicationApiConfiguration({
    this.url = const String.fromEnvironment('VIFARM_API_URL'),
    this.allowLocal = const bool.fromEnvironment('ALLOW_LOCAL_API'),
    this.debug = kDebugMode,
    this.web = kIsWeb,
  });

  final String url;
  final bool allowLocal;
  final bool debug;
  final bool web;

  String get effectiveUrl => url.trim().isNotEmpty
      ? url.trim()
      : debug && web
      ? 'http://127.0.0.1:8081'
      : '';

  Uri? get endpoint => validatedApiEndpoint(
    effectiveUrl,
    debugBuild: debug,
    allowLocalHttp: allowLocal || (url.trim().isEmpty && debug && web),
  );

  String get failureMessage => debug && !web
      ? 'Chưa cấu hình địa chỉ dịch vụ ViFarm an toàn. Trong Android Studio, chọn ViFarm Android USB, Stop rồi Run lại; Hot Reload không nạp Dart define.'
      : 'Chưa cấu hình địa chỉ dịch vụ ViFarm an toàn.';

  /// Only an already validated origin is logged; never log tokens or raw URLs.
  String get diagnostic =>
      '[ViFarm API] platform=${web ? "web" : "native"} '
      'source=${url.trim().isEmpty ? "unset" : "dart-define"} '
      'endpoint=${endpoint?.origin ?? "NOT_CONFIGURED"} '
      'debug=$debug localHttp=${endpoint?.scheme == "http"}';
}
