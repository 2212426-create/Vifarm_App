import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../core/constants/app_constants.dart';
import '../../../core/providers/firebase_providers.dart';
import '../../auth/models/profile_model.dart';
import '../../auth/providers/auth_provider.dart';
import '../../auth/providers/local_demo_auth_provider.dart';
import '../../video_upload/services/copyright_coordinator_service.dart';
import '../constants/video_feed_constants.dart';
import '../models/ad_model.dart';
import '../models/feed_item.dart';
import '../models/video_model.dart';
import '../repositories/video_repository.dart';
import '../services/feed_metadata_cache.dart';
import '../services/recsys_service.dart';
import '../services/video_controller_pool.dart';
import '../utils/video_media_url.dart';

/// Provider cho RecSysService kết nối tới Google Colab (với timeout chặt)
final recsysServiceProvider = Provider<RecSysService>((ref) {
  return RecSysService(
    database: ref.watch(realtimeDbProvider),
  );
});

/// Trạng thái Data Saver cho feed video (giảm preload và chọn chất lượng nhẹ hơn)
class FeedDataSaverNotifier extends StateNotifier<bool> {
  FeedDataSaverNotifier() : super(false) {
    _load();
  }

  Future<void> _load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final saved = prefs.getBool(VideoFeedConstants.dataSaverPrefKey);
      if (saved != null && mounted) {
        state = saved;
      }
    } catch (_) {}
  }

  Future<void> setEnabled(bool enabled) async {
    state = enabled;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(VideoFeedConstants.dataSaverPrefKey, enabled);
    } catch (_) {}
  }

  Future<void> toggle() => setEnabled(!state);
}

final feedDataSaverProvider =
    StateNotifierProvider<FeedDataSaverNotifier, bool>((ref) {
  return FeedDataSaverNotifier();
});

/// Controller Pool giới hạn chặt số lượng VideoPlayerController đang sống (WP6)
final videoControllerPoolProvider =
    ChangeNotifierProvider<VideoControllerPool>((ref) {
  final pool = VideoControllerPool();

  // Sync mute & data saver changes without recreating the pool
  ref.listen<bool>(videoMuteProvider, (_, isMuted) {
    pool.setMuted(isMuted);
  }, fireImmediately: true);

  ref.listen<bool>(feedDataSaverProvider, (_, dataSaver) {
    pool.setDataSaver(dataSaver);
  }, fireImmediately: true);

  return pool;
});

/// Cache metadata công khai dùng chung + cơ chế thu hồi tức thì khi video bị khóa bản quyền
final feedMetadataCacheProvider = Provider<FeedMetadataCache>((ref) {
  final pool = ref.watch(videoControllerPoolProvider);
  final cache = FeedMetadataCache(
    onVideoRevoked: pool.evictVideo,
  );
  ref.onDispose(cache.clearAll);
  return cache;
});

/// Provider cho VideoRepository (dùng chung metadata cache để khử lặp query)
final videoRepositoryProvider = Provider<VideoRepository>((ref) {
  return VideoRepository(
    firestore: ref.watch(firestoreProvider),
    database: ref.watch(realtimeDbProvider),
    recsysService: ref.watch(recsysServiceProvider),
    metadataCache: ref.watch(feedMetadataCacheProvider),
  );
});

VideoModel _mapCoordinatorPublicVideo(
  CoordinatorPublicVideo item,
  CopyrightCoordinatorService coordinator,
) {
  final resolved = coordinator.resolveUrl(item.playbackUrl);
  return VideoModel(
    videoId: item.videoId,
    videoUri: resolved,
    playbackUrl: resolved,
    authorId: item.authorId,
    username: item.authorName,
    description: item.description.isNotEmpty ? item.description : item.title,
    moderationStatus: 'approved',
    totalLikes: item.likesCount,
    totalComments: item.commentsCount,
    watchCount: item.viewsCount,
    timestamp: item.createdAt,
    hashtags: item.hashtags,
    isCopyrightProtected: item.copyrightProtectionStatus == 'protected',
    topic: item.topic,
    isPublic: true,
  );
}

/// AsyncNotifier hỗ trợ phân trang con trỏ cho tab "Dành cho bạn" (WP9).
class RecommendedFeedNotifier extends AsyncNotifier<List<VideoModel>> {
  DocumentSnapshot<Map<String, dynamic>>? _lastDoc;
  bool _hasMore = true;
  bool _isLoadingMore = false;

  bool get hasMore => _hasMore;
  bool get isLoadingMore => _isLoadingMore;

  @override
  Future<List<VideoModel>> build() async {
    _lastDoc = null;
    _hasMore = true;
    _isLoadingMore = false;

    if (ref.watch(isLocalDemoModeProvider)) {
      final coordinator = ref.watch(copyrightCoordinatorProvider);
      final items = await coordinator.getPublicFeed();
      _hasMore = false;
      return items
          .map((item) => _mapCoordinatorPublicVideo(item, coordinator))
          .where(VideoMediaUrl.isPubliclyPlayable)
          .toList();
    }

    final user = ref.watch(currentUserProvider);
    final repo = ref.watch(videoRepositoryProvider);
    final page = await repo.fetchRecommendedVideosPage(
      currentUid: user?.uid,
      pageSize: VideoFeedConstants.initialFeedPageSize,
    );
    _lastDoc = page.lastDocument;
    _hasMore = page.hasMore;
    return page.videos;
  }

  Future<void> loadMore() async {
    if (!_hasMore || _isLoadingMore) return;
    if (ref.read(isLocalDemoModeProvider)) return;
    final current = state.valueOrNull;
    if (current == null) return;

    _isLoadingMore = true;
    try {
      final user = ref.read(currentUserProvider);
      final repo = ref.read(videoRepositoryProvider);
      final existingIds = current.map((v) => v.videoId).toSet();

      final page = await repo.fetchRecommendedVideosPage(
        currentUid: user?.uid,
        startAfter: _lastDoc,
        pageSize: VideoFeedConstants.nextFeedPageSize,
        excludeIds: existingIds,
      );

      _lastDoc = page.lastDocument ?? _lastDoc;
      _hasMore = page.hasMore;

      if (page.videos.isNotEmpty) {
        final merged = <VideoModel>[
          ...current,
          ...page.videos.where((v) => !existingIds.contains(v.videoId)),
        ];
        state = AsyncValue.data(merged);
      } else if (!page.hasMore) {
        _hasMore = false;
      }
    } finally {
      _isLoadingMore = false;
    }
  }

  void evictVideo(String videoId) {
    final current = state.valueOrNull;
    if (current == null) return;
    if (current.any((v) => v.videoId == videoId)) {
      state = AsyncValue.data(
        current.where((v) => v.videoId != videoId).toList(),
      );
    }
  }
}

/// AsyncNotifier hỗ trợ phân trang con trỏ cho tab "Lâm Đồng" (WP9).
class LamDongFeedNotifier extends AsyncNotifier<List<VideoModel>> {
  DocumentSnapshot<Map<String, dynamic>>? _lastDoc;
  bool _hasMore = true;
  bool _isLoadingMore = false;

  bool get hasMore => _hasMore;
  bool get isLoadingMore => _isLoadingMore;

  @override
  Future<List<VideoModel>> build() async {
    _lastDoc = null;
    _hasMore = true;
    _isLoadingMore = false;

    if (ref.watch(isLocalDemoModeProvider)) {
      _hasMore = false;
      return const [];
    }

    final user = ref.watch(currentUserProvider);
    final repo = ref.watch(videoRepositoryProvider);
    final page = await repo.fetchLamDongVideosPage(
      currentUid: user?.uid,
      pageSize: VideoFeedConstants.initialFeedPageSize,
    );
    _lastDoc = page.lastDocument;
    _hasMore = page.hasMore;
    return page.videos;
  }

  Future<void> loadMore() async {
    if (!_hasMore || _isLoadingMore) return;
    if (ref.read(isLocalDemoModeProvider)) return;
    final current = state.valueOrNull;
    if (current == null) return;

    _isLoadingMore = true;
    try {
      final user = ref.read(currentUserProvider);
      final repo = ref.read(videoRepositoryProvider);
      final existingIds = current.map((v) => v.videoId).toSet();

      final page = await repo.fetchLamDongVideosPage(
        currentUid: user?.uid,
        startAfter: _lastDoc,
        pageSize: VideoFeedConstants.nextFeedPageSize,
        excludeIds: existingIds,
      );

      _lastDoc = page.lastDocument ?? _lastDoc;
      _hasMore = page.hasMore;

      if (page.videos.isNotEmpty) {
        final merged = <VideoModel>[
          ...current,
          ...page.videos.where((v) => !existingIds.contains(v.videoId)),
        ];
        state = AsyncValue.data(merged);
      }
    } finally {
      _isLoadingMore = false;
    }
  }

  void evictVideo(String videoId) {
    final current = state.valueOrNull;
    if (current == null) return;
    if (current.any((v) => v.videoId == videoId)) {
      state = AsyncValue.data(
        current.where((v) => v.videoId != videoId).toList(),
      );
    }
  }
}

/// Provider cung cấp danh sách video đề xuất (giữ tên & `.future` / `invalidate` tương thích)
final videoFeedProvider =
    AsyncNotifierProvider<RecommendedFeedNotifier, List<VideoModel>>(
  RecommendedFeedNotifier.new,
);

/// Provider cung cấp danh sách video Lâm Đồng
final lamDongVideoFeedProvider =
    AsyncNotifierProvider<LamDongFeedNotifier, List<VideoModel>>(
  LamDongFeedNotifier.new,
);

/// FutureProvider cung cấp danh sách video từ những người đang follow
final followingVideoFeedProvider = FutureProvider<List<VideoModel>>((ref) async {
  if (ref.watch(isLocalDemoModeProvider)) {
    return const [];
  }
  final user = ref.watch(currentUserProvider);
  if (user == null) return [];
  return ref.watch(videoRepositoryProvider).getFollowingVideos(user.uid);
});

/// Enum cho các tab ở trang chủ
enum HomeTab { following, forYou, lamDong }

/// StateProvider quản lý tab đang chọn ở trang chủ
final homeTabProvider = StateProvider<HomeTab>((ref) => HomeTab.forYou);

/// Provider tải thông tin tác giả video (có khử lặp và cache TTL)
final videoAuthorProfileProvider =
    FutureProvider.family<ProfileModel?, String>((ref, authorId) async {
  if (ref.watch(isLocalDemoModeProvider)) {
    return ProfileModel(
      userId: authorId,
      username: authorId,
      fullname: authorId == 'creator_a'
          ? 'Creator A (Demo)'
          : (authorId == 'creator_b' ? 'Creator B (Demo)' : authorId),
      bio: 'Tài khoản demo Local Mode',
    );
  }
  return ref.watch(videoRepositoryProvider).getAuthorProfile(authorId);
});

/// StateProvider lưu trữ trạng thái tắt âm toàn cục
final videoMuteProvider = StateProvider<bool>((ref) => false);

/// StreamProvider theo dõi lượng like và trạng thái like của người dùng đối với một video cụ thể
final videoLikesStateProvider =
    StreamProvider.family<Map<String, dynamic>, String>((ref, videoId) {
  if (ref.watch(isLocalDemoModeProvider)) {
    return Stream.value({'isLiked': false, 'totalLikes': 0});
  }
  return ref.watch(videoRepositoryProvider).watchLikesState(videoId);
});

/// StreamProvider theo dõi số lượng bình luận thực tế của video (tối ưu hóa chỉ đọc trường totalComments)
final videoCommentsCountProvider =
    StreamProvider.family<int, String>((ref, videoId) {
  if (ref.watch(isLocalDemoModeProvider)) {
    return Stream.value(0);
  }
  return ref.watch(firestoreProvider)
      .collection(AppConstants.videosCollection)
      .doc(videoId)
      .snapshots()
      .map((snapshot) => (snapshot.data()?['totalComments'] as num?)?.toInt() ?? 0);
});

/// StreamProvider theo dõi danh sách quảng cáo
final adsStreamProvider = StreamProvider<List<AdModel>>((ref) {
  if (ref.watch(isLocalDemoModeProvider)) {
    return Stream.value(const <AdModel>[]);
  }
  return ref.watch(videoRepositoryProvider).watchAds();
});

/// Provider kết hợp video thường và quảng cáo tự động
final homeFeedProvider = Provider<AsyncValue<List<FeedItem>>>((ref) {
  final selectedTab = ref.watch(homeTabProvider);

  AsyncValue<List<VideoModel>> videosAsync;

  switch (selectedTab) {
    case HomeTab.lamDong:
      videosAsync = ref.watch(lamDongVideoFeedProvider);
      break;
    case HomeTab.following:
      videosAsync = ref.watch(followingVideoFeedProvider);
      break;
    case HomeTab.forYou:
      videosAsync = ref.watch(videoFeedProvider);
      break;
  }

  final adsAsync = ref.watch(adsStreamProvider);

  return videosAsync.when(
    data: (videos) {
      final ads = adsAsync.value ?? <AdModel>[];

      final feedItems = <FeedItem>[];
      int videoCounter = 0;
      int adIndex = 0;

      for (final video in videos) {
        if (!VideoMediaUrl.isPubliclyPlayable(video)) continue;
        feedItems.add(VideoItem(video));
        videoCounter++;

        if (videoCounter % 5 == 0 && ads.isNotEmpty) {
          final selectedAd = ads[adIndex % ads.length];
          feedItems.add(AdItem(selectedAd));
          adIndex++;
        }
      }
      return AsyncValue.data(feedItems);
    },
    loading: () => const AsyncValue.loading(),
    error: (err, stack) => AsyncValue.error(err, stack),
  );
});
