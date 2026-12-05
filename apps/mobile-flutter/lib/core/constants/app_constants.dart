import 'package:flutter/foundation.dart';

/// Hằng số toàn cục cho ứng dụng ViFarm
class AppConstants {
  AppConstants._();

  // App Info
  static const String appName = 'ViFarm';
  static const String appVersion = '1.0.0';

  // Link chia sẻ video (apps/share-page, GitHub Pages). Trang mở app qua vifarm://open/video/<id>.
  static const String shareBaseUrl = 'https://hubertphung.github.io/vifarm-share-page/?id=';
  // Tin nhắn cũ còn chứa link toptop-share-page; link này chuyển hướng sang trang mới.
  static const List<String> shareUrlPrefixes = [
    shareBaseUrl,
    'https://hubertphung.github.io/toptop-share-page/?id=',
  ];

  // Firebase Realtime Database URL
  static const String rtdbUrl =
      'https://mytiktokclone-f9789-default-rtdb.firebaseio.com/';

  // Cloudinary (unsigned upload preset; NEVER embed Cloudinary API secret in Flutter)
  static const String cloudinaryCloudName = 'dbxinpidm';
  static const String cloudinaryUploadPreset = 'toptopclone';

  /// WP8: Đánh giá nén video phía client trước khi tải lên.
  /// MẶC ĐỊNH TẮT (false): Nén/mã hóa lại trên thiết bị làm thay đổi byte gốc,
  /// phá vỡ đối chiếu SHA-256 chính xác với `protected_sources` và ảnh hưởng
  /// benchmark WP7, đồng thời gây nóng máy/tốn pin trên thiết bị cấu hình thấp.
  /// Việc tối ưu băng thông phát lại được thực hiện qua `playbackUrl` (Cloudinary CDN)
  /// mà vẫn giữ nguyên bản gốc `sourceVideoUri`.
  static const bool enableClientPreCompression = bool.fromEnvironment(
    'ENABLE_CLIENT_PRE_COMPRESSION',
    defaultValue: false,
  );

  // Gemini API Key
  static const String geminiApiKey = String.fromEnvironment(
    'GEMINI_API_KEY',
    defaultValue: '', // Cung cap qua --dart-define-from-file=env.json
  );

  // Firestore Collections
  static const String usersCollection = 'users';
  static const String profilesCollection = 'profiles';
  static const String videosCollection = 'videos';
  static const String videoSummariesCollection = 'video_summaries';
  static const String analysisRequestsCollection = 'analysis_requests';
  static const String analysisJobsCollection = 'analysis_jobs';
  static const String analysisResultsCollection = 'analysis_results';
  static const String protectedSourcesCollection = 'protected_sources';
  static const String copyrightAppealsCollection = 'copyright_appeals';
  static const String moderationAuditLogsCollection = 'moderation_audit_logs';
  static const String commentsCollection = 'comments';
  static const String reportsCollection = 'reports';
  static const String userInterestsCollection = 'user_interests';

  // Production Media Storage toggle (Firebase Storage requires Blaze bucket;
  // Spark project mytiktokclone-f9789 uses Cloudinary media host while Firestore enforces pending isolation).
  static const bool useFirebaseStorage = bool.fromEnvironment(
    'USE_FIREBASE_STORAGE',
    defaultValue: false,
  );

  // Realtime Database Paths
  static const String chatPath = 'chats';
  static const String notificationsPath = 'Notifications';
  static const String statusPath = 'status';

  // Notification Action Types
  static const String actionFollow = '0';
  static const String actionComment = '1';
  static const String actionLike = '2';
  static const String actionChat = '3';

  // Limits
  static const int maxAvatarBytes = 3 * 1024 * 1024; // 3MB
  static const int videoFeedLimit = 50;

  // Splash
  static const int splashDurationMs = 1200;

  // Google Colab RecSys API (Cloudflare Tunnel URL)
  static const String recSysApiUrl = String.fromEnvironment(
    'RECSYS_API_URL',
    defaultValue: '',
  );
  static const String recSysStorageKey = 'recsys_colab_api_url';

  // Local Demo Mode & Copyright Coordinator (VF-AI-004)
  static const bool localDemoMode = bool.fromEnvironment(
    'LOCAL_DEMO_MODE',
    defaultValue: false,
  );
  static const String copyrightApiUrl = String.fromEnvironment(
    'COPYRIGHT_API_URL',
    defaultValue: '',
  );
  static const String copyrightApiUrlStorageKey = 'vf_copyright_api_url';
  static const String localDemoTokenStorageKey = 'vf_local_demo_token';
  static const String localDemoUserStorageKey = 'vf_local_demo_user';
  static const String localDemoTrackedVideosKey = 'vf_local_demo_tracked_videos';
  static const String uploadDraftStorageKey = 'vf_upload_draft_v1';
  static const String pendingUploadRecoveryKey = 'vf_pending_upload_recovery_v1';

  /// Địa chỉ Coordinator mặc định an toàn theo nền tảng (Android Emulator dùng 10.0.2.2)
  static String get defaultLocalCopyrightApiUrl {
    if (copyrightApiUrl.trim().isNotEmpty) {
      return copyrightApiUrl.trim();
    }
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
      return 'http://10.0.2.2:8010';
    }
    return 'http://127.0.0.1:8010';
  }
}
