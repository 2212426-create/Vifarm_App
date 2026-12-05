import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_database/firebase_database.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../core/constants/app_constants.dart';
import '../constants/video_feed_constants.dart';
import '../models/video_model.dart';
import '../utils/video_media_url.dart';

/// Dịch vụ kết nối tới ViFarm Backend / Recommendation API với timeout chặt chẽ.
class RecSysService {
  final http.Client _client;
  final FirebaseDatabase? _database;
  final Future<String?> Function() _idTokenProvider;
  final Duration _healthTimeout;
  final Duration _rtdbTimeout;
  final Duration _resolutionDeadline;
  final Duration _recommendTimeout;
  final Duration _interactionTimeout;
  final Duration _urlCacheTtl;
  final String _configuredApiUrl;
  final Future<String?> Function()? _prefsUrlReader;

  String? _cachedApiUrl;
  DateTime? _lastCacheTime;
  String? _lastUrlSource;
  Future<String?>? _pendingUrlLookup;

  RecSysService({
    http.Client? client,
    FirebaseDatabase? database,
    Future<String?> Function()? idTokenProvider,
    Duration healthTimeout = VideoFeedConstants.recsysHealthTimeout,
    Duration rtdbTimeout = VideoFeedConstants.recsysRtdbTimeout,
    Duration resolutionDeadline = VideoFeedConstants.recsysResolutionDeadline,
    Duration recommendTimeout = VideoFeedConstants.recsysRecommendTimeout,
    Duration interactionTimeout = VideoFeedConstants.recsysInteractionTimeout,
    Duration urlCacheTtl = VideoFeedConstants.recsysOfflineCacheTtl,
    String? configuredApiUrl,
    Future<String?> Function()? prefsUrlReader,
  })  : _client = client ?? http.Client(),
        _database = database,
        _idTokenProvider = idTokenProvider ?? _firebaseIdToken,
        _healthTimeout = healthTimeout,
        _rtdbTimeout = rtdbTimeout,
        _resolutionDeadline = resolutionDeadline,
        _recommendTimeout = recommendTimeout,
        _interactionTimeout = interactionTimeout,
        _urlCacheTtl = urlCacheTtl,
        _configuredApiUrl = configuredApiUrl ?? AppConstants.recSysApiUrl,
        _prefsUrlReader = prefsUrlReader;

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

  /// Cho phép làm mới bộ nhớ đệm URL (ví dụ khi người dùng kéo làm mới thủ công).
  void invalidateUrlCache() {
    _cachedApiUrl = null;
    _lastCacheTime = null;
  }

  Future<bool> _isHealthOk(String rawUrl, {Duration? timeout}) async {
    final clean = _cleanUrl(rawUrl);
    if (clean.isEmpty || !clean.startsWith('http')) return false;

    try {
      final res = await _client
          .get(Uri.parse('$clean/health'))
          .timeout(timeout ?? _healthTimeout);
      return res.statusCode == 200;
    } catch (_) {
      return false;
    }
  }

  /// Lấy địa chỉ API hoàn toàn tự động, có kiểm tra sức khỏe server qua /health
  /// và bị giới hạn bởi [_resolutionDeadline] để không bao giờ treo Feed khi offline.
  Future<String?> getActiveApiUrl() {
    if (_lastCacheTime != null &&
        DateTime.now().difference(_lastCacheTime!) < _urlCacheTtl) {
      return Future.value(_cachedApiUrl);
    }

    return _pendingUrlLookup ??= _resolveApiUrlWithDeadline().whenComplete(() {
      _pendingUrlLookup = null;
    });
  }

  Future<String?> _resolveApiUrlWithDeadline() async {
    try {
      return await _resolveApiUrl().timeout(_resolutionDeadline);
    } catch (_) {
      return _markOffline('Offline (hết thời gian dò máy chủ)');
    }
  }

  String? _markOffline(String source) {
    _cachedApiUrl = null;
    _lastCacheTime = DateTime.now();
    _lastUrlSource = source;
    return null;
  }

  String? _markOnline(String url, String source) {
    _cachedApiUrl = url;
    _lastCacheTime = DateTime.now();
    _lastUrlSource = source;
    return _cachedApiUrl;
  }

  Future<String?> _resolveApiUrl() async {
    final probedUrls = <String>{};

    Future<bool> probeOnce(String candidate, {Duration? timeout}) async {
      final cleaned = _cleanUrl(candidate);
      if (!probedUrls.add(cleaned)) return false;
      return _isHealthOk(cleaned, timeout: timeout);
    }

    // 1. Ưu tiên URL cấu hình tường minh qua --dart-define nếu có
    if (_configuredApiUrl.trim().isNotEmpty) {
      final cleaned = _cleanUrl(_configuredApiUrl);
      if (await probeOnce(cleaned)) {
        return _markOnline(cleaned, 'AppConstants / Dart Define');
      }
    }

    // 2. Đọc từ Firebase Realtime Database qua SDK (có timeout chặt)
    try {
      final db = _database;
      if (db != null) {
        final snapshot = await db
            .ref('server_config/recsys_url')
            .get()
            .timeout(_rtdbTimeout);
        if (snapshot.exists && snapshot.value != null) {
          final urlStr = snapshot.value.toString().trim();
          if (urlStr.isNotEmpty && urlStr.startsWith('http')) {
            final cleaned = _cleanUrl(urlStr);
            if (await probeOnce(cleaned)) {
              debugPrint(
                '[RecSysService] 🚀 Phát hiện Colab Server qua RTDB SDK: $cleaned',
              );
              return _markOnline(cleaned, 'Firebase RTDB SDK');
            }
          }
        }
      }
    } catch (e) {
      debugPrint('[RecSysService] Đọc qua Firebase SDK không khả dụng ($e)');
    }

    // 3. Đọc từ Firebase Realtime Database REST API (bỏ qua nếu trùng URL đã probe)
    try {
      final res = await _client
          .get(Uri.parse('${AppConstants.rtdbUrl}server_config/recsys_url.json'))
          .timeout(_rtdbTimeout);
      if (res.statusCode == 200 && res.body.isNotEmpty && res.body != 'null') {
        final parsed = jsonDecode(res.body)?.toString().trim();
        if (parsed != null && parsed.isNotEmpty && parsed.startsWith('http')) {
          final cleaned = _cleanUrl(parsed);
          if (await probeOnce(cleaned)) {
            debugPrint(
              '[RecSysService] 🌐 Phát hiện Colab Server qua RTDB REST: $cleaned',
            );
            return _markOnline(cleaned, 'Firebase RTDB REST');
          }
        }
      }
    } catch (_) {}

    // 4. Đọc từ SharedPreferences (nếu từng lưu thủ công)
    try {
      String? savedUrl;
      if (_prefsUrlReader != null) {
        savedUrl = await _prefsUrlReader();
      } else {
        final prefs = await SharedPreferences.getInstance();
        savedUrl = prefs.getString(AppConstants.recSysStorageKey);
      }
      if (savedUrl != null && savedUrl.trim().isNotEmpty) {
        final cleaned = _cleanUrl(savedUrl);
        if (await probeOnce(cleaned)) {
          return _markOnline(cleaned, 'SharedPreferences');
        }
      }
    } catch (_) {}

    // 5. Thử các địa chỉ Local Development song song với timeout ngắn
    final localCandidates = (!kIsWeb && defaultTargetPlatform == TargetPlatform.android)
        ? const ['http://10.0.2.2:8000', 'http://127.0.0.1:8000']
        : const ['http://localhost:8000', 'http://127.0.0.1:8000'];

    final localTimeout = _healthTimeout < const Duration(milliseconds: 800)
        ? _healthTimeout
        : const Duration(milliseconds: 800);

    final results = await Future.wait(
      localCandidates.map((candidate) async {
        final ok = await probeOnce(candidate, timeout: localTimeout);
        return ok ? candidate : null;
      }),
    );

    for (final hit in results) {
      if (hit != null) {
        debugPrint('[RecSysService] 💻 Kết nối thành công Localhost Server: $hit');
        return _markOnline(hit, 'Localhost / Dev Server');
      }
    }

    return _markOffline('Offline (không máy chủ nào phản hồi /health)');
  }

  /// Kiểm tra trạng thái máy chủ qua endpoint /health
  Future<Map<String, dynamic>> checkHealth([String? targetUrl]) async {
    final url =
        targetUrl != null ? _cleanUrl(targetUrl.trim()) : await getActiveApiUrl();
    if (url == null || url.isEmpty) {
      return {'online': false, 'error': 'Chưa phát hiện máy chủ backend'};
    }

    final stopwatch = Stopwatch()..start();
    try {
      final response = await _client
          .get(Uri.parse('$url/health'))
          .timeout(_healthTimeout);
      stopwatch.stop();

      if (response.statusCode == 200) {
        final data = jsonDecode(response.body) as Map<String, dynamic>;
        return {
          'online': true,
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
      return {
        'online': false,
        'error': 'Không thể kết nối ($e)',
      };
    }
  }

  /// Lấy danh sách video gợi ý. Luôn giới hạn thời gian để rơi về Firestore ngay khi offline.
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
          .timeout(_recommendTimeout);

      if (response.statusCode == 200) {
        final data = jsonDecode(response.body) as Map<String, dynamic>;
        final recs = data['recommendations'] as List?;
        if (recs != null && recs.isNotEmpty) {
          final list = <VideoModel>[];
          for (final item in recs) {
            if (item is Map<String, dynamic>) {
              final vId = (item['videoId'] ?? item['video_id'])?.toString();
              final parsed = VideoModel.fromMap(item, vId);
              if (VideoMediaUrl.isPubliclyPlayable(parsed)) {
                list.add(parsed);
              }
            }
          }
          if (list.isNotEmpty) {
            debugPrint(
              '[RecSysService] ✨ Nhận thành công ${list.length} video gợi ý từ server',
            );
            return list;
          }
        }
      }
    } catch (e) {
      debugPrint('[RecSysService] Backend không phản hồi ($e) -> Fallback Firestore');
    }
    return null;
  }

  void logInteraction({
    required String? userId,
    required String videoId,
    required int playTimeMs,
    required bool isLike,
  }) {
    _sendInteractionAsync(
      userId: userId,
      videoId: videoId,
      playTimeMs: playTimeMs,
      isLike: isLike,
    );
  }

  Future<void> _sendInteractionAsync({
    required String? userId,
    required String videoId,
    required int playTimeMs,
    required bool isLike,
  }) async {
    if (userId == null) return;
    final url = await getActiveApiUrl();
    if (url == null || url.isEmpty) return;

    try {
      await _client
          .post(
            Uri.parse('$url/api/v1/interaction'),
            headers: await _jsonHeaders(),
            body: jsonEncode({
              'user_id': userId,
              'video_id': videoId,
              'play_time_ms': playTimeMs,
              'is_like': isLike,
            }),
          )
          .timeout(_interactionTimeout);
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
