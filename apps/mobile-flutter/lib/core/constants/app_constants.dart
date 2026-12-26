/// Hằng số toàn cục cho ứng dụng ViFarm
class AppConstants {
  AppConstants._();

  // App Info
  static const String appName = 'ViFarm';
  static const String appVersion = '1.0.0';

  // Link chia sẻ video (apps/share-page, GitHub Pages). Trang mở app qua vifarm://open/video/<id>.
  static const String shareBaseUrl =
      'https://hubertphung.github.io/vifarm-share-page/?id=';
  // Tin nhắn cũ còn chứa link toptop-share-page; link này chuyển hướng sang trang mới.
  static const List<String> shareUrlPrefixes = [
    shareBaseUrl,
    'https://hubertphung.github.io/toptop-share-page/?id=',
  ];

  // Firebase Realtime Database URL
  static const String rtdbUrl =
      'https://mytiktokclone-f9789-default-rtdb.firebaseio.com/';

  // Cloudinary
  static const String cloudinaryCloudName = String.fromEnvironment(
    'CLOUDINARY_CLOUD_NAME',
  );
  static const String cloudinaryUploadPreset = String.fromEnvironment(
    'CLOUDINARY_UPLOAD_PRESET',
  );
  static const String cloudinaryImageUploadPreset = String.fromEnvironment(
    'CLOUDINARY_IMAGE_UPLOAD_PRESET',
    defaultValue: cloudinaryUploadPreset,
  );
  static const String cloudinaryVideoUploadPreset = String.fromEnvironment(
    'CLOUDINARY_VIDEO_UPLOAD_PRESET',
    defaultValue: cloudinaryUploadPreset,
  );

  // Firestore Collections
  static const String usersCollection = 'users';
  static const String profilesCollection = 'profiles';
  static const String videosCollection = 'videos';
  static const String commentsCollection = 'comments';
  static const String reportsCollection = 'reports';
  static const String userInterestsCollection = 'user_interests';
  static const String analysisRequestsCollection = 'analysis_requests';
  static const String copyrightAppealsCollection = 'copyright_appeals';
  static const String moderationAuditLogsCollection = 'moderation_audit_logs';
  static const String analysisResultsCollection = 'analysis_results';

  // Feature Flags & Configs
  static const bool useFirebaseStorage = false;
  static const bool enableClientPreCompression = false;
  static const bool localDemoMode = false;
  static const String defaultLocalCopyrightApiUrl = 'http://localhost:8000';
  static const String copyrightApiUrlStorageKey = 'copyright_api_url';
  static const String localDemoTokenStorageKey = 'local_demo_token';
  static const String localDemoUserStorageKey = 'local_demo_user';

  // Realtime Database Paths
  static const String chatPath = 'chats';
  static const String notificationsPath = 'Notifications';
  static const String statusPath = 'status';

  // Notification Action Types
  static const String actionFollow = '0';
  static const String actionComment = '1';
  static const String actionLike = '2';
  static const String actionChat = '3';
  // Trusted API order events use a named action instead of the legacy numeric
  // social actions. Keep this centralized so rendering and tests share the
  // same contract.
  static const String actionOrder = 'order';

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
}
