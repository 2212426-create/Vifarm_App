/// Private performance, pagination, cache, and network constants for `video_feed/`.
/// Kept private to this feature so shared `app_constants.dart` stays untouched.
class VideoFeedConstants {
  VideoFeedConstants._();

  // WP6 Controller Pool bounds
  static const int maxPoolControllers = 4;
  static const int preloadAheadGoodNetwork = 2;
  static const int preloadAheadConstrained = 1;
  static const int preloadAheadDataSaver = 0;
  static const int keepBehindCount = 1;
  static const int disposeOutsideRadius = 2;

  /// Slow initialization threshold above which adaptive throttling drops
  /// preload-ahead from 2 to 1 to conserve bandwidth and MediaCodec slots.
  static const Duration slowInitThreshold = Duration(milliseconds: 2000);
  static const int slowInitCooldownPages = 5;

  // WP6 Watch & Progress tracking
  static const Duration watchProgressPollInterval = Duration(seconds: 1);
  static const int watchLogThresholdSeconds = 3;
  static const double completeWatchProgressRatio = 0.9;

  // WP7 Cloudinary media optimization defaults
  static const String cloudinaryHost = 'res.cloudinary.com';
  static const String defaultPlaybackTransform =
      'f_mp4,vc_h264,q_auto:good,br_1500k,h_720,c_limit';
  static const String dataSaverPlaybackTransform =
      'f_mp4,vc_h264,q_auto:eco,br_800k,h_480,c_limit';
  static const String defaultThumbnailTransform =
      'so_0,f_jpg,q_auto:good,w_480,c_limit';

  // WP9 Feed Pagination & Caching
  static const int initialFeedPageSize = 12;
  static const int nextFeedPageSize = 10;
  static const int lamDongScanBatchSize = 20;
  static const int lamDongMaxScanBatches = 4;
  static const int followingChunkSize = 30;
  static const int followingPageSize = 20;
  static const int watchedIdsLimit = 200;
  static const int loadMoreThreshold = 4;
  static const Duration metadataCacheTtl = Duration(minutes: 5);
  static const Duration userContextCacheTtl = Duration(minutes: 3);

  // WP9 RecSys strict bounds (tuned against WP5 12.7s offline baseline)
  static const Duration recsysHealthTimeout = Duration(milliseconds: 900);
  static const Duration recsysRtdbTimeout = Duration(milliseconds: 900);
  static const Duration recsysResolutionDeadline = Duration(milliseconds: 1600);
  static const Duration recsysRecommendTimeout = Duration(milliseconds: 2200);
  static const Duration recsysInteractionTimeout = Duration(milliseconds: 2000);
  static const Duration recsysOfflineCacheTtl = Duration(seconds: 30);

  // SharedPreferences key for optional user Data Saver mode
  static const String dataSaverPrefKey = 'vf_feed_data_saver_mode';
}
