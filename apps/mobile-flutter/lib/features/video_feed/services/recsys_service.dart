import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_database/firebase_database.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../core/constants/app_constants.dart';
import '../models/video_model.dart';

/// Dịch vụ kết nối tới ViFarm Backend / Recommendation API
class RecSysService {
  final http.Client _client;
  final FirebaseDatabase? _database;
  final Future<String?> Function() _idTokenProvider;
  final Duration healthTimeout,
      rtdbTimeout,
      resolutionDeadline,
      recommendTimeout;
  final String? configuredApiUrl;
  final Future<String?> Function()? prefsUrlReader;
  String? _cachedApiUrl;
  DateTime? _lastCacheTime;
  String? _lastUrlSource;

  RecSysService({
    this.healthTimeout = const Duration(milliseconds: 500),
    this.rtdbTimeout = const Duration(milliseconds: 500),
    this.resolutionDeadline = const Duration(seconds: 2),
    this.recommendTimeout = const Duration(seconds: 2),
    this.configuredApiUrl,
    this.prefsUrlReader,
    http.Client? client,
    this._database,
    Future<String?> Function()? idTokenProvider,
  }) : _client = client ?? http.Client(),
       _idTokenProvider = idTokenProvider ?? _firebaseIdToken;

  /// Firebase ID token của người dùng hiện tại; server lấy user_id từ token này.
  static Future<String?> _firebaseIdToken() async {
    try {
      return await FirebaseAuth.instance.currentUser?.getIdToken();
    } catch (e) {
      debugPrint('[RecSysService] Không lấy được Firebase ID token ($e)');
      return null;
    }
  }

  Future<Map<String, String>> _jsonHeaders() async {
    final token = await _idTokenProvider();
    return {
      'Content-Type': 'application/json',
      if (token != null && token.isNotEmpty) 'Authorization': 'Bearer $token',
    };
  }

  /// Nguồn cấu hình URL máy chủ gần nhất đã được phân giải
  String? get lastUrlSource => _lastUrlSource;

  Future<bool> _isHealthOk(String rawUrl) async {
    final clean = _cleanUrl(rawUrl);
    if (clean.isEmpty || !clean.startsWith('http')) return false;

    try {
      final res = await _client
          .get(Uri.parse('$clean/health'))
          .timeout(healthTimeout);
      if (res.statusCode != 200) return false;
      final health = jsonDecode(res.body);
      return health is Map &&
          health['status'] == 'ok' &&
          (health['service'] == null ||
              health['service'] == 'vifarm-recsys-api');
    } catch (_) {
      return false;
    }
  }

  /// Lấy địa chỉ API hoàn toàn tự động, có kiểm tra sức khỏe server qua /health.
  /// Trả về null khi không máy chủ nào phản hồi, để nơi gọi dùng Firestore ngay.
  Future<String?> getActiveApiUrl() {
    // 1. Dùng cache bộ nhớ 30 giây cho cả kết quả online lẫn offline: khi server tắt,
    // chuỗi dò bên dưới tốn tới ~15 giây nên không được chạy lại ở mỗi lần vuốt video.
    if (_lastCacheTime != null &&
        DateTime.now().difference(_lastCacheTime!) < _urlCacheTtl) {
      return Future.value(_cachedApiUrl);
    }
    // Gộp các lần gọi đồng thời (feed + log tương tác) vào cùng một lượt dò.
    return _pendingUrlLookup ??= _resolveApiUrl().whenComplete(() {
      _pendingUrlLookup = null;
    });
  }

  static const Duration _urlCacheTtl = Duration(seconds: 30);
  Future<String?>? _pendingUrlLookup;

  Future<String?> _resolveApiUrl() async {
    final deadline = DateTime.now().add(resolutionDeadline);
    final tried = <String>{};
    Future<String?> probe(String? raw, String source) async {
      if (raw == null || DateTime.now().isAfter(deadline)) return null;
      final clean = _cleanUrl(raw.trim());
      if (clean.isEmpty || !tried.add(clean)) return null;
      if (await _isHealthOk(clean)) {
        _lastUrlSource = source;
        return clean;
      }
      return null;
    }

    Future<String?> resolve() async {
      var found = await probe(
        configuredApiUrl ?? AppConstants.recSysApiUrl,
        'Configured URL',
      );
      if (found != null) return found;
      // An operator-selected endpoint must be tried before a stale shared
      // tunnel consumes the bounded discovery deadline.
      try {
        String? saved;
        if (prefsUrlReader != null) {
          saved = await prefsUrlReader!().timeout(rtdbTimeout);
        } else {
          final prefs = await SharedPreferences.getInstance().timeout(
            rtdbTimeout,
          );
          await prefs.reload().timeout(rtdbTimeout);
          saved = prefs.getString(AppConstants.recSysStorageKey);
        }
        found = await probe(saved, 'SharedPreferences');
        if (found != null) return found;
      } catch (_) {}
      if (_database != null) {
        try {
          final snap = await _database
              .ref('server_config/recsys_url')
              .get()
              .timeout(rtdbTimeout);
          found = await probe(snap.value?.toString(), 'Firebase RTDB SDK');
          if (found != null) return found;
        } catch (_) {}
      }
      try {
        final response = await _client
            .get(
              Uri.parse('${AppConstants.rtdbUrl}server_config/recsys_url.json'),
            )
            .timeout(rtdbTimeout);
        if (response.statusCode == 200) {
          found = await probe(
            jsonDecode(response.body)?.toString(),
            'Firebase RTDB REST',
          );
          if (found != null) return found;
        }
      } catch (_) {}
      return null;
    }

    _cachedApiUrl = await resolve().timeout(
      resolutionDeadline,
      onTimeout: () => null,
    );
    _lastCacheTime = DateTime.now();
    if (_cachedApiUrl == null) _lastUrlSource = 'Offline';
    return _cachedApiUrl;
  }

  /// Kiểm tra trạng thái máy chủ qua endpoint /health
  Future<Map<String, dynamic>> checkHealth([String? targetUrl]) async {
    final url = targetUrl != null
        ? _cleanUrl(targetUrl.trim())
        : await getActiveApiUrl();
    if (url == null || url.isEmpty) {
      return {'online': false, 'error': 'Chưa phát hiện máy chủ backend'};
    }

    final stopwatch = Stopwatch()..start();
    try {
      final response = await _client
          .get(Uri.parse('$url/health'))
          .timeout(const Duration(seconds: 4));
      stopwatch.stop();

      if (response.statusCode == 200) {
        final data = jsonDecode(response.body) as Map<String, dynamic>;
        return {
          'online':
              data['status'] == 'ok' &&
              (data['service'] == null ||
                  data['service'] == 'vifarm-recsys-api'),
          'latency_ms': stopwatch.elapsedMilliseconds,
          'data': data,
        };
      } else {
        return {
          'online': false,
          'error': 'Máy chủ phản hồi HTTP ${response.statusCode}',
        };
      }
    } catch (e) {
      stopwatch.stop();
      return {'online': false, 'error': 'Không thể kết nối ($e)'};
    }
  }

  /// Lấy danh sách video gợi ý
  Future<List<VideoModel>?> getRecommendations({
    String? userId,
    int limit = 20,
    String model = 'conalign',
    bool filterRejected = true,
    List<String>? excludeVideoIds,
  }) async {
    final url = await getActiveApiUrl();
    if (url == null || url.isEmpty) return null;

    try {
      final response = await _client
          .post(
            Uri.parse('$url/api/v1/recommend'),
            headers: await _jsonHeaders(),
            body: jsonEncode({
              'user_id': userId ?? 'guest',
              'k': limit,
              'model': model,
              'filter_rejected': filterRejected,
              'exclude_video_ids': excludeVideoIds ?? [],
            }),
          )
          .timeout(recommendTimeout);

      if (response.statusCode == 200) {
        final data = jsonDecode(response.body) as Map<String, dynamic>;
        final recs = data['recommendations'] as List?;
        if (recs != null && recs.isNotEmpty) {
          final list = <VideoModel>[];
          for (final item in recs) {
            if (item is Map<String, dynamic>) {
              final vId = (item['videoId'] ?? item['video_id'])?.toString();
              final video = VideoModel.fromMap(item, vId);
              if (video.isPubliclyApproved) list.add(video);
            }
          }
          debugPrint(
            '[RecSysService] ✨ Nhận thành công ${list.length} video gợi ý từ server',
          );
          return list;
        }
      }
    } catch (e) {
      debugPrint(
        '[RecSysService] Backend không phản hồi ($e) -> Fallback Firestore',
      );
    }
    return null;
  }

  void logInteraction({
    required String? userId,
    required String videoId,
    required int playTimeMs,
    required bool isLike,
    bool Function()? isSessionCurrent,
  }) {
    _sendInteractionAsync(
      userId: userId,
      videoId: videoId,
      playTimeMs: playTimeMs,
      isLike: isLike,
      isSessionCurrent: isSessionCurrent,
    );
  }

  Future<void> _sendInteractionAsync({
    required String? userId,
    required String videoId,
    required int playTimeMs,
    required bool isLike,
    bool Function()? isSessionCurrent,
  }) async {
    // Server chỉ nhận tương tác kèm Firebase ID token; khách không gửi để tránh gộp mọi
    // khách thành một user "guest" trong dữ liệu huấn luyện.
    if (userId == null || isSessionCurrent?.call() == false) return;
    final url = await getActiveApiUrl();
    if (url == null || url.isEmpty || isSessionCurrent?.call() == false) return;

    try {
      final headers = await _jsonHeaders();
      if (isSessionCurrent?.call() == false) return;
      await _client
          .post(
            Uri.parse('$url/api/v1/interaction'),
            headers: headers,
            body: jsonEncode({
              'user_id': userId,
              'video_id': videoId,
              'play_time_ms': playTimeMs,
              'is_like': isLike,
            }),
          )
          .timeout(const Duration(seconds: 3));
    } catch (_) {}
  }

  String _cleanUrl(String raw) {
    var url = raw.trim();
    while (url.endsWith('/')) {
      url = url.substring(0, url.length - 1);
    }
    return url;
  }
}
