import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;
import 'package:image_picker/image_picker.dart';

/// Lỗi có cấu trúc trả về từ Local Demo Copyright Coordinator
class CoordinatorApiException implements Exception {
  final int statusCode;
  final String code;
  final String message;

  const CoordinatorApiException({
    required this.statusCode,
    required this.code,
    required this.message,
  });

  @override
  String toString() => 'CoordinatorApiException($statusCode, $code): $message';
}

/// Thông tin tài khoản xác thực bởi server Coordinator
class CoordinatorUser {
  final String userId;
  final String username;
  final String displayName;
  final String role;
  final String status;

  const CoordinatorUser({
    required this.userId,
    required this.username,
    required this.displayName,
    required this.role,
    required this.status,
  });

  factory CoordinatorUser.fromJson(Map<String, dynamic> json) {
    return CoordinatorUser(
      userId: (json['userId'] ?? json['username'] ?? '').toString(),
      username: (json['username'] ?? json['userId'] ?? '').toString(),
      displayName: (json['displayName'] ?? json['username'] ?? '').toString(),
      role: (json['role'] ?? 'creator').toString(),
      status: (json['status'] ?? 'active').toString(),
    );
  }

  Map<String, dynamic> toJson() => {
    'userId': userId,
    'username': username,
    'displayName': displayName,
    'role': role,
    'status': status,
  };
}

class CoordinatorLoginResult {
  final String token;
  final int expiresAt;
  final CoordinatorUser user;

  const CoordinatorLoginResult({
    required this.token,
    required this.expiresAt,
    required this.user,
  });

  factory CoordinatorLoginResult.fromJson(Map<String, dynamic> json) {
    final rawExp = json['expiresAt'];
    int parsedExp = 0;
    if (rawExp is num) {
      parsedExp = rawExp.toInt();
    } else if (rawExp is String && rawExp.isNotEmpty) {
      parsedExp =
          int.tryParse(rawExp) ??
          DateTime.tryParse(rawExp)?.millisecondsSinceEpoch ??
          0;
    }
    return CoordinatorLoginResult(
      token: (json['token'] ?? '').toString(),
      expiresAt: parsedExp,
      user: CoordinatorUser.fromJson(
        (json['user'] as Map<String, dynamic>? ?? const {}),
      ),
    );
  }
}

class CoordinatorMediaUploadResult {
  final String storageObject;
  final String objectGeneration;
  final String serverSha256;
  final int sizeBytes;

  const CoordinatorMediaUploadResult({
    required this.storageObject,
    required this.objectGeneration,
    required this.serverSha256,
    required this.sizeBytes,
  });

  factory CoordinatorMediaUploadResult.fromJson(Map<String, dynamic> json) {
    return CoordinatorMediaUploadResult(
      storageObject: (json['storageObject'] ?? '').toString(),
      objectGeneration: (json['objectGeneration'] ?? '').toString(),
      serverSha256: (json['serverSha256'] ?? '').toString(),
      sizeBytes: (json['sizeBytes'] as num?)?.toInt() ?? 0,
    );
  }
}

class CoordinatorUploadCompleteResult {
  final String videoId;
  final int assetVersion;
  final int analysisGeneration;
  final String jobId;
  final bool createdNewJob;
  final String jobStatus;
  final String mediaState;
  final String moderationStatus;
  final bool isPublic;
  final bool copyrightProtectionRequested;
  final String copyrightProtectionStatus;

  const CoordinatorUploadCompleteResult({
    required this.videoId,
    required this.assetVersion,
    required this.analysisGeneration,
    required this.jobId,
    required this.createdNewJob,
    required this.jobStatus,
    required this.mediaState,
    required this.moderationStatus,
    required this.isPublic,
    required this.copyrightProtectionRequested,
    required this.copyrightProtectionStatus,
  });

  factory CoordinatorUploadCompleteResult.fromJson(Map<String, dynamic> json) {
    return CoordinatorUploadCompleteResult(
      videoId: (json['videoId'] ?? '').toString(),
      assetVersion: (json['assetVersion'] as num?)?.toInt() ?? 1,
      analysisGeneration: (json['analysisGeneration'] as num?)?.toInt() ?? 1,
      jobId: (json['jobId'] ?? '').toString(),
      createdNewJob: json['createdNewJob'] == true,
      jobStatus: (json['jobStatus'] ?? 'queued').toString(),
      mediaState: (json['mediaState'] ?? 'pending_analysis').toString(),
      moderationStatus: (json['moderationStatus'] ?? 'pending_review')
          .toString(),
      isPublic: json['isPublic'] == true,
      copyrightProtectionRequested:
          json['copyrightProtectionRequested'] == true,
      copyrightProtectionStatus: (json['copyrightProtectionStatus'] ?? 'none')
          .toString(),
    );
  }
}

/// Trạng thái xử lý & kiểm duyệt bản quyền của một video do Creator đăng
class CoordinatorVideoStatus {
  final String videoId;
  final String authorId;
  final String title;
  final String description;
  final String topic;
  final List<String> hashtags;
  final bool isPublic;
  final String mediaState;
  final String moderationStatus;
  final bool copyrightProtectionRequested;
  final String copyrightProtectionStatus;
  final String? jobId;
  final String? jobStatus;
  final String? analysisStatus;
  final String? conclusion;
  final int candidateCount;
  final List<String> limitations;
  final String? reviewNote;
  final String? safeErrorCode;
  final String? safeErrorMessage;
  final String? publicPlaybackUrl;
  final int? createdAt;
  final int? updatedAt;
  final int assetVersion;
  final String appealStatus;
  final String? activeAppealId;
  final String? autoDecisionReason;
  final int? restrictedAtMs;
  final String? decisionSource;
  final String? rejectedReason;
  final int? reviewedAt;
  final String? copyrightExemptionNote;
  final String? thumbnailUrl;
  final String? playbackUrl;
  final String? sourceVideoUri;
  final String? ownerVideoUri;

  const CoordinatorVideoStatus({
    required this.videoId,
    required this.authorId,
    required this.title,
    required this.description,
    required this.topic,
    required this.hashtags,
    required this.isPublic,
    required this.mediaState,
    required this.moderationStatus,
    required this.copyrightProtectionRequested,
    required this.copyrightProtectionStatus,
    this.jobId,
    this.jobStatus,
    this.analysisStatus,
    this.conclusion,
    this.candidateCount = 0,
    this.limitations = const [],
    this.reviewNote,
    this.safeErrorCode,
    this.safeErrorMessage,
    this.publicPlaybackUrl,
    this.createdAt,
    this.updatedAt,
    this.assetVersion = 1,
    this.appealStatus = 'none',
    this.activeAppealId,
    this.autoDecisionReason,
    this.restrictedAtMs,
    this.decisionSource,
    this.rejectedReason,
    this.reviewedAt,
    this.copyrightExemptionNote,
    this.thumbnailUrl,
    this.playbackUrl,
    this.sourceVideoUri,
    this.ownerVideoUri,
  });

  factory CoordinatorVideoStatus.fromJson(Map<String, dynamic> json) {
    final safeErr = json['safeError'] as Map<String, dynamic>?;
    return CoordinatorVideoStatus(
      videoId: (json['videoId'] ?? '').toString(),
      authorId: (json['authorId'] ?? '').toString(),
      title: (json['title'] ?? '').toString(),
      description: (json['description'] ?? '').toString(),
      topic: (json['topic'] ?? '').toString(),
      hashtags: (json['hashtags'] as List<dynamic>? ?? const [])
          .map((e) => e.toString())
          .toList(),
      isPublic: json['isPublic'] == true,
      mediaState: (json['mediaState'] ?? 'pending_analysis').toString(),
      moderationStatus: (json['moderationStatus'] ?? 'pending_review')
          .toString(),
      copyrightProtectionRequested:
          json['copyrightProtectionRequested'] == true,
      copyrightProtectionStatus: (json['copyrightProtectionStatus'] ?? 'none')
          .toString(),
      jobId: json['jobId']?.toString(),
      jobStatus: json['jobStatus']?.toString(),
      analysisStatus: json['analysisStatus']?.toString(),
      conclusion: json['conclusion']?.toString(),
      candidateCount: (json['candidateCount'] as num?)?.toInt() ?? 0,
      limitations: (json['limitations'] as List<dynamic>? ?? const [])
          .map((e) => e.toString())
          .toList(),
      reviewNote: json['reviewNote']?.toString(),
      safeErrorCode: safeErr?['code']?.toString(),
      safeErrorMessage: (safeErr?['safeMessage'] ?? safeErr?['message'])
          ?.toString(),
      publicPlaybackUrl: (json['publicPlaybackUrl'] ?? json['previewUrl'])
          ?.toString(),
      createdAt: _parseTimestampMillis(json['createdAt']),
      updatedAt: _parseTimestampMillis(json['updatedAt']),
      assetVersion: (json['assetVersion'] as num?)?.toInt() ?? 1,
      appealStatus: (json['appealStatus'] ?? 'none').toString(),
      activeAppealId: json['activeAppealId']?.toString(),
      autoDecisionReason: json['autoDecisionReason']?.toString(),
      restrictedAtMs: _parseTimestampMillis(json['restrictedAtMs']),
      decisionSource: json['decisionSource']?.toString(),
      rejectedReason: json['rejectedReason']?.toString(),
      reviewedAt: _parseTimestampMillis(json['reviewedAt']),
      copyrightExemptionNote: json['copyrightExemptionNote']?.toString(),
      thumbnailUrl: (json['thumbnailUrl'] ?? json['thumbnailUri'])?.toString(),
      playbackUrl: json['playbackUrl']?.toString(),
      sourceVideoUri: json['sourceVideoUri']?.toString(),
      ownerVideoUri: (json['ownerVideoUri'] ?? json['videoUri'])?.toString(),
    );
  }

  static int? _parseTimestampMillis(dynamic val) {
    if (val is num) return val.toInt();
    if (val is String && val.isNotEmpty) {
      final parsed = DateTime.tryParse(val);
      if (parsed != null) return parsed.millisecondsSinceEpoch;
    }
    return null;
  }

  bool get hasSimilarityMatch =>
      conclusion == 'similarity_candidates_found' ||
      conclusion == 'exact_match_candidate' ||
      conclusion == 'similarity_candidate';

  bool get isWorkerError =>
      jobStatus == 'failed' ||
      jobStatus == 'dead_letter' ||
      mediaState == 'invalid' ||
      mediaState == 'analysis_failed' ||
      analysisStatus == 'error' ||
      analysisStatus == 'failed';

  bool get isWaitingHumanReview =>
      analysisStatus == 'completed' &&
      moderationStatus == 'pending_review' &&
      !isPublic;

  bool get isCopyrightRestricted => moderationStatus == 'copyright_restricted';

  bool get isAppealPending => appealStatus == 'pending';

  bool get isRestrictedOrRejected =>
      moderationStatus == 'copyright_restricted' ||
      moderationStatus == 'rejected';

  bool get isTerminal =>
      moderationStatus == 'approved' ||
      moderationStatus == 'rejected' ||
      moderationStatus == 'copyright_restricted' ||
      isWaitingHumanReview ||
      isWorkerError;

  String? get effectiveRestrictionReason {
    final auto = autoDecisionReason?.trim() ?? '';
    if (auto.isNotEmpty) return auto;
    final rej = rejectedReason?.trim() ?? '';
    if (rej.isNotEmpty) return rej;
    final note = reviewNote?.trim() ?? '';
    if (note.isNotEmpty) return note;
    return null;
  }

  int? get effectiveDecisionTimestampMs => moderationStatus == 'pending_review'
      ? updatedAt
      : restrictedAtMs ?? reviewedAt ?? updatedAt;

  /// Nhãn trạng thái đơn giản dành cho Creator (WP4):
  /// `Đã đăng`, `Đang xử lý`, `Chờ kiểm duyệt`, `Tạm khóa bản quyền`, `Đang khiếu nại`, `Lỗi xử lý`.
  String get creatorStatusLabel {
    if (moderationStatus == 'approved' && isPublic) {
      return 'Đã đăng';
    }
    if (isAppealPending) {
      return 'Đang khiếu nại';
    }
    if (moderationStatus == 'rejected') {
      return 'Bị từ chối công khai';
    }
    if (moderationStatus == 'copyright_restricted') {
      return 'Tạm khóa bản quyền';
    }
    if (isWorkerError) {
      return 'Lỗi xử lý';
    }
    if (isWaitingHumanReview) {
      return 'Chờ kiểm duyệt';
    }
    return 'Đang xử lý';
  }

  /// Giải thích đơn giản cho Creator, KHÔNG chứa chi tiết kỹ thuật (SHA-256, pHash, DINOv2, điểm số).
  String get creatorExplanation {
    if (moderationStatus == 'approved' && isPublic) {
      if (copyrightProtectionStatus == 'protected') {
        return 'Video đã được đăng công khai và bật bảo vệ bản quyền.';
      }
      return 'Video đã được đăng và đang hiển thị công khai.';
    }
    if (isAppealPending) {
      return 'Đơn khiếu nại và bằng chứng quyền sử dụng của bạn đã được gửi và đang chờ kiểm duyệt viên xem xét.';
    }
    if (isRestrictedOrRejected) {
      final reason = effectiveRestrictionReason;
      if (reason != null && reason.isNotEmpty) {
        return reason;
      }
      return 'Video tạm thời bị hạn chế hiển thị công khai. Bạn có thể gửi khiếu nại kèm bằng chứng quyền sử dụng hoặc thay thế bằng video khác.';
    }
    if (isWorkerError) {
      return 'Đã xảy ra sự cố khi xử lý video. Bạn có thể thử thay thế video để hệ thống xử lý lại.';
    }
    if (isWaitingHumanReview) {
      return 'Video đã tải lên thành công và đang chờ kiểm duyệt trước khi hiển thị công khai.';
    }
    return 'Video đã tải lên và đang được xử lý tự động.';
  }

  bool get hasUnconfirmedPublicState =>
      moderationStatus == 'approved' && isPublic &&
      (analysisStatus != 'completed' ||
          !const ['validated', 'ready', 'published'].contains(mediaState) ||
          safeErrorCode != null);

  String get displayStatusLabel {
    if (hasUnconfirmedPublicState) {
      return 'Đã duyệt · Chưa xác nhận sẵn sàng phát';
    }
    if (moderationStatus == 'approved' && isPublic) {
      return 'Được duyệt & đã công khai';
    }
    if (isAppealPending) {
      return 'Đang khiếu nại';
    }
    if (moderationStatus == 'copyright_restricted') {
      return 'Tạm khóa bản quyền';
    }
    if (moderationStatus == 'rejected') {
      return 'Bị từ chối công khai';
    }
    if (isWorkerError) {
      return 'Lỗi phân tích kỹ thuật';
    }
    if (isWaitingHumanReview && hasSimilarityMatch) {
      return 'Phát hiện nội dung tương đồng · Chờ kiểm duyệt';
    }
    if (isWaitingHumanReview) {
      return 'Hoàn tất đối chiếu · Chờ kiểm duyệt';
    }
    if (jobStatus == 'processing' || mediaState == 'analyzing') {
      return 'Đang xử lý video';
    }
    if (jobStatus == 'retry_wait') {
      return 'Đang thử lại xử lý';
    }
    if (jobStatus == 'queued' || mediaState == 'pending_analysis') {
      return 'Đang chờ xử lý';
    }
    return 'Đang xử lý';
  }

  String get displayExplanation {
    if (hasUnconfirmedPublicState) {
      return 'Metadata kiểm duyệt và xử lý chưa nhất quán. Video chưa được xác nhận đủ điều kiện phát công khai.';
    }
    if (moderationStatus == 'approved' && isPublic) {
      if (copyrightProtectionStatus == 'protected') {
        return 'Video đã được kiểm duyệt viên phê duyệt công khai và kích hoạt bảo vệ bản quyền.';
      }
      return 'Video đã được kiểm duyệt viên phê duyệt và đang hiển thị trên bảng tin công khai.';
    }
    if (isAppealPending) {
      return creatorExplanation;
    }
    if (moderationStatus == 'copyright_restricted' ||
        moderationStatus == 'rejected') {
      final reason = (effectiveRestrictionReason ?? '').trim();
      return reason.isNotEmpty
          ? 'Video bị hạn chế công khai. Lý do: $reason'
          : 'Video bị hạn chế công khai sau bước kiểm tra bản quyền.';
    }
    if (isWorkerError) {
      return safeErrorMessage?.isNotEmpty == true
          ? 'Không thể hoàn tất xử lý: $safeErrorMessage'
          : 'Hệ thống gặp lỗi khi xử lý video. Video vẫn được giữ ở trạng thái riêng tư.';
    }
    if (isWaitingHumanReview && hasSimilarityMatch) {
      return 'Video của bạn đang được kiểm duyệt viên xem xét trước khi công khai.';
    }
    if (isWaitingHumanReview) {
      return 'Không phát hiện trùng lặp trong phạm vi dữ liệu đối chiếu. Video đang chờ kiểm duyệt viên phê duyệt trước khi lên bảng tin công khai.';
    }
    if (jobStatus == 'processing' || mediaState == 'analyzing') {
      return 'Video đang được xử lý tự động trước khi hiển thị.';
    }
    return 'Video đã tải lên thành công và đang chờ xử lý trước khi công khai.';
  }
}

class CoordinatorPublicVideo {
  final String videoId;
  final String authorId;
  final String authorName;
  final String title;
  final String description;
  final String topic;
  final List<String> hashtags;
  final String playbackUrl;
  final String copyrightProtectionStatus;
  final int createdAt;
  final int likesCount;
  final int commentsCount;
  final int viewsCount;
  final int sharesCount;

  const CoordinatorPublicVideo({
    required this.videoId,
    required this.authorId,
    required this.authorName,
    required this.title,
    required this.description,
    required this.topic,
    required this.hashtags,
    required this.playbackUrl,
    required this.copyrightProtectionStatus,
    required this.createdAt,
    required this.likesCount,
    required this.commentsCount,
    required this.viewsCount,
    required this.sharesCount,
  });

  factory CoordinatorPublicVideo.fromJson(Map<String, dynamic> json) {
    final createdRaw = json['createdAt'] ?? json['published_at'];
    int createdTs = 0;
    if (createdRaw is num) {
      createdTs = createdRaw.toInt();
    } else if (createdRaw is String && createdRaw.isNotEmpty) {
      createdTs = DateTime.tryParse(createdRaw)?.millisecondsSinceEpoch ?? 0;
    }
    return CoordinatorPublicVideo(
      videoId: (json['videoId'] ?? json['video_id'] ?? '').toString(),
      authorId: (json['authorId'] ?? json['author_id'] ?? '').toString(),
      authorName:
          (json['authorName'] ??
                  json['author_display_name'] ??
                  json['authorId'] ??
                  json['author_id'] ??
                  'Nhà vườn')
              .toString(),
      title: (json['title'] ?? '').toString(),
      description: (json['description'] ?? '').toString(),
      topic: (json['topic'] ?? 'Kỹ thuật canh tác').toString(),
      hashtags: (json['hashtags'] as List<dynamic>? ?? const [])
          .map((e) => e.toString())
          .toList(),
      playbackUrl: (json['playbackUrl'] ?? json['previewUrl'] ?? '').toString(),
      copyrightProtectionStatus:
          (json['copyrightProtectionStatus'] ??
                  json['copyright_protection_status'] ??
                  ((json['copyrightProtected'] == true) ? 'protected' : 'none'))
              .toString(),
      createdAt: createdTs,
      likesCount: (json['likesCount'] as num?)?.toInt() ?? 0,
      commentsCount: (json['commentsCount'] as num?)?.toInt() ?? 0,
      viewsCount: (json['viewsCount'] as num?)?.toInt() ?? 0,
      sharesCount: (json['sharesCount'] as num?)?.toInt() ?? 0,
    );
  }
}

/// Client HTTP kết nối tới ViFarm Copyright Coordinator (Local Demo Mode)
class CopyrightCoordinatorService {
  final String baseUrl;
  final http.Client _client;

  CopyrightCoordinatorService({required String baseUrl, http.Client? client})
    : baseUrl = baseUrl.replaceAll(RegExp(r'/+$'), ''),
      _client = client ?? http.Client();

  Uri _uri(String path) {
    final normalizedPath = path.startsWith('/') ? path : '/$path';
    return Uri.parse('$baseUrl$normalizedPath');
  }

  String resolveUrl(String pathOrUrl) {
    if (pathOrUrl.startsWith('http://') || pathOrUrl.startsWith('https://')) {
      return pathOrUrl;
    }
    return _uri(pathOrUrl).toString();
  }

  Map<String, dynamic> _decodeJson(http.Response response) {
    final raw = utf8.decode(response.bodyBytes);
    final decoded = jsonDecode(raw);
    if (decoded is Map<String, dynamic>) {
      return decoded;
    }
    throw CoordinatorApiException(
      statusCode: response.statusCode,
      code: 'INVALID_RESPONSE',
      message: 'Phản hồi từ server không hợp lệ.',
    );
  }

  void _throwIfError(http.Response response) {
    if (response.statusCode >= 200 && response.statusCode < 300) {
      return;
    }
    try {
      final data = _decodeJson(response);
      final err = data['error'] as Map<String, dynamic>?;
      throw CoordinatorApiException(
        statusCode: response.statusCode,
        code: (err?['code'] ?? 'HTTP_${response.statusCode}').toString(),
        message: (err?['message'] ?? 'Lỗi server HTTP ${response.statusCode}')
            .toString(),
      );
    } on CoordinatorApiException {
      rethrow;
    } catch (_) {
      throw CoordinatorApiException(
        statusCode: response.statusCode,
        code: 'HTTP_${response.statusCode}',
        message: 'Lỗi kết nối server (HTTP ${response.statusCode}).',
      );
    }
  }

  Future<Map<String, dynamic>> healthCheck({
    Duration timeout = const Duration(seconds: 5),
  }) async {
    final response = await _client.get(_uri('/health')).timeout(timeout);
    _throwIfError(response);
    return _decodeJson(response);
  }

  Future<CoordinatorLoginResult> login({
    required String username,
    required String password,
    Duration timeout = const Duration(seconds: 10),
  }) async {
    final response = await _client
        .post(
          _uri('/api/v1/auth/login'),
          headers: const {'Content-Type': 'application/json'},
          body: jsonEncode({'username': username.trim(), 'password': password}),
        )
        .timeout(timeout);
    _throwIfError(response);
    return CoordinatorLoginResult.fromJson(_decodeJson(response));
  }

  Future<CoordinatorUser> me({
    required String token,
    Duration timeout = const Duration(seconds: 8),
  }) async {
    final response = await _client
        .get(
          _uri('/api/v1/auth/me'),
          headers: {'Authorization': 'Bearer $token'},
        )
        .timeout(timeout);
    _throwIfError(response);
    final body = _decodeJson(response);
    return CoordinatorUser.fromJson(
      body['user'] as Map<String, dynamic>? ?? const {},
    );
  }

  Future<CoordinatorMediaUploadResult> uploadMediaStream({
    required String token,
    required XFile file,
    void Function(int bytesSent, int totalBytes)? onBytesProgress,
    Duration timeout = const Duration(minutes: 2),
  }) async {
    final totalBytes = await file.length();
    if (totalBytes <= 0) {
      throw const CoordinatorApiException(
        statusCode: 400,
        code: 'EMPTY_MEDIA',
        message: 'Tệp video rỗng, không thể tải lên.',
      );
    }

    final request = http.StreamedRequest('POST', _uri('/api/v1/media/upload'));
    request.headers['Authorization'] = 'Bearer $token';
    request.headers['Content-Type'] = 'video/mp4';
    request.contentLength = totalBytes;

    var sent = 0;
    var lastPercent = -1;
    final responseFuture = _client.send(request).timeout(timeout);

    try {
      await for (final chunk in file.openRead()) {
        request.sink.add(chunk);
        sent += chunk.length;
        final clamped = sent.clamp(0, totalBytes);
        final percent = ((clamped / totalBytes) * 100).round();
        if (percent != lastPercent || clamped == totalBytes) {
          lastPercent = percent;
          onBytesProgress?.call(clamped, totalBytes);
        }
      }
      await request.sink.close();
    } catch (e) {
      await request.sink.close();
      rethrow;
    }

    final streamedResponse = await responseFuture;
    final response = await http.Response.fromStream(streamedResponse);
    _throwIfError(response);
    return CoordinatorMediaUploadResult.fromJson(_decodeJson(response));
  }

  Future<CoordinatorMediaUploadResult> uploadMediaBytes({
    required String token,
    required Uint8List bytes,
    Duration timeout = const Duration(minutes: 2),
  }) async {
    final response = await _client
        .post(
          _uri('/api/v1/media/upload'),
          headers: {
            'Authorization': 'Bearer $token',
            'Content-Type': 'video/mp4',
          },
          body: bytes,
        )
        .timeout(timeout);
    _throwIfError(response);
    return CoordinatorMediaUploadResult.fromJson(_decodeJson(response));
  }

  Future<CoordinatorUploadCompleteResult> completeUpload({
    required String token,
    required String videoId,
    required String storageObject,
    required String objectGeneration,
    required String title,
    required String description,
    required List<String> hashtags,
    required String topic,
    required bool isCopyrightProtected,
    String? expectedSha256,
    int? durationSeconds,
    Duration timeout = const Duration(seconds: 15),
  }) async {
    final payload = <String, dynamic>{
      'videoId': videoId,
      'storageObject': storageObject,
      'objectGeneration': objectGeneration,
      'title': title,
      'description': description,
      'hashtags': hashtags,
      'topic': topic,
      'isCopyrightProtected': isCopyrightProtected,
    };
    if (expectedSha256 != null && expectedSha256.isNotEmpty) {
      payload['expectedSha256'] = expectedSha256;
    }
    if (durationSeconds != null && durationSeconds > 0) {
      payload['durationSeconds'] = durationSeconds;
    }

    final response = await _client
        .post(
          _uri('/api/v1/videos/upload-complete'),
          headers: {
            'Authorization': 'Bearer $token',
            'Content-Type': 'application/json',
          },
          body: jsonEncode(payload),
        )
        .timeout(timeout);
    _throwIfError(response);
    return CoordinatorUploadCompleteResult.fromJson(_decodeJson(response));
  }

  Future<CoordinatorVideoStatus> getVideoStatus({
    required String token,
    required String videoId,
    Duration timeout = const Duration(seconds: 10),
  }) async {
    final response = await _client
        .get(
          _uri('/api/v1/videos/$videoId/status'),
          headers: {'Authorization': 'Bearer $token'},
        )
        .timeout(timeout);
    _throwIfError(response);
    return CoordinatorVideoStatus.fromJson(_decodeJson(response));
  }

  Future<List<CoordinatorVideoStatus>> getMyVideos({
    required String token,
    Duration timeout = const Duration(seconds: 10),
  }) async {
    final response = await _client
        .get(
          _uri('/api/v1/videos/mine'),
          headers: {'Authorization': 'Bearer $token'},
        )
        .timeout(timeout);
    _throwIfError(response);
    final body = _decodeJson(response);
    final items = body['videos'] as List<dynamic>? ?? const [];
    return items
        .whereType<Map<String, dynamic>>()
        .map(CoordinatorVideoStatus.fromJson)
        .toList();
  }

  Future<List<CoordinatorPublicVideo>> getPublicFeed({
    Duration timeout = const Duration(seconds: 10),
  }) async {
    final response = await _client
        .get(_uri('/api/v1/feed/public'))
        .timeout(timeout);
    _throwIfError(response);
    final body = _decodeJson(response);
    final items = body['videos'] as List<dynamic>? ?? const [];
    return items
        .whereType<Map<String, dynamic>>()
        .map(CoordinatorPublicVideo.fromJson)
        .toList();
  }
}
