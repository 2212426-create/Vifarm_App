import '../../profile/providers/profile_provider.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:firebase_auth/firebase_auth.dart';
import '../../../core/providers/firebase_providers.dart';
import '../../../core/constants/app_constants.dart';
import '../../auth/models/profile_model.dart';
import '../../auth/providers/auth_provider.dart';
import '../models/video_model.dart';
import '../models/ad_model.dart';
import '../models/feed_item.dart';
import '../repositories/video_repository.dart';
import '../services/recsys_service.dart';
import 'paged_video_feed.dart';
export '../../auth/providers/local_demo_auth_provider.dart'
    show isLocalDemoModeProvider;
import '../services/video_warm_cache.dart';
import '../services/video_controller_pool.dart';
import '../services/feed_metadata_cache.dart';

final videoControllerPoolProvider = Provider<VideoControllerPool>((ref) {
  final pool = VideoControllerPool();
  ref.onDispose(pool.dispose);
  return pool;
});
final feedMetadataCacheProvider = Provider<FeedMetadataCache>((ref) {
  final cache = FeedMetadataCache(
    onVideoRevoked: (id) {
      ref.read(videoControllerPoolProvider).evictVideo(id);
      ref.read(videoFeedProvider.notifier).evictVideo(id);
      ref.read(lamDongVideoFeedProvider.notifier).evictVideo(id);
    },
  );
  ref.onDispose(cache.clearAll);
  return cache;
});

/// Provider cho RecSysService kết nối tới Google Colab
final recsysServiceProvider = Provider<RecSysService>((ref) {
  return RecSysService(database: ref.watch(realtimeDbProvider));
});

/// Provider cho VideoRepository
final videoRepositoryProvider = Provider<VideoRepository>((ref) {
  ref.watch(currentUserProvider)?.uid;
  ref.onDispose(VideoWarmCache.clear);
  return VideoRepository(
    firestore: ref.watch(firestoreProvider),
    database: ref.watch(realtimeDbProvider),
    recsysService: ref.watch(recsysServiceProvider),
  );
});

/// FutureProvider cung cấp danh sách video đề xuất
// idTokenChanges includes initial restoration, sign-in/out/account changes and
// token refresh. Await initial restoration before issuing user-scoped reads.
final feedSessionProvider = StreamProvider<User?>((ref) async* {
  yield await ref.watch(authStateProvider.future);
});

final videoFeedProvider =
    AsyncNotifierProvider<PagedVideoFeed, List<VideoModel>>(PagedVideoFeed.new);
final lamDongVideoFeedProvider =
    AsyncNotifierProvider<PagedVideoFeed, List<VideoModel>>(
      () => PagedVideoFeed(local: true),
    );

/// FutureProvider cung cấp danh sách video từ những người đang follow
final followingAuthorIdsProvider = StreamProvider<List<String>>((ref) async* {
  final repository = ref.watch(videoRepositoryProvider);
  final user = await ref.watch(followSessionProvider.future);
  if (user == null) {
    yield [];
    return;
  }
  yield* repository.watchFollowingAuthorIds(user.uid);
});

final followingVideoFeedProvider = FutureProvider<List<VideoModel>>((
  ref,
) async {
  final repository = ref.watch(videoRepositoryProvider);
  final userFuture = ref.watch(followSessionProvider.future);
  final authorsFuture = ref.watch(followingAuthorIdsProvider.future);
  final user = await userFuture;
  if (user == null) return [];
  final authors = await authorsFuture;
  return repository.getVideosForAuthors(user.uid, authors);
});

/// Enum cho các tab ở trang chủ
enum HomeTab { following, forYou, lamDong }

/// StateProvider quản lý tab đang chọn ở trang chủ
final homeTabProvider = StateProvider<HomeTab>((ref) => HomeTab.forYou);

/// Provider tải thông tin tác giả video
final videoAuthorProfileProvider = FutureProvider.family<ProfileModel?, String>(
  (ref, authorId) async {
    return ref.watch(authRepositoryProvider).getProfile(authorId);
  },
);

/// StateProvider lưu trữ trạng thái tắt âm toàn cục
// Chrome requires a user gesture before audible autoplay on a cold session.
final videoMuteProvider = StateProvider<bool>((ref) => kIsWeb);

/// StreamProvider theo dõi lượng like và trạng thái like của người dùng đối với một video cụ thể
final videoLikesStateProvider =
    StreamProvider.family<Map<String, dynamic>, String>((ref, videoId) {
      return ref.watch(videoRepositoryProvider).watchLikesState(videoId);
    });

/// StreamProvider theo dõi danh sách video đã thích của một người dùng
final userLikedVideosStreamProvider =
    StreamProvider.family<List<VideoModel>, String>((ref, userId) {
      return ref.watch(videoRepositoryProvider).watchLikedVideos(userId);
    });

/// StreamProvider theo dõi số lượng bình luận thực tế của video (tối ưu hóa chỉ đọc trường totalComments)
final videoCommentsCountProvider = StreamProvider.family<int, String>((
  ref,
  videoId,
) {
  return ref
      .watch(firestoreProvider)
      .collection(AppConstants.videosCollection)
      .doc(videoId)
      .snapshots()
      .map(
        (snapshot) => (snapshot.data()?['totalComments'] as num?)?.toInt() ?? 0,
      );
});

/// StreamProvider theo dõi danh sách quảng cáo
final adsStreamProvider = StreamProvider<List<AdModel>>((ref) {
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
    skipLoadingOnReload: false,
    skipLoadingOnRefresh: false,
    data: (videos) {
      // Lấy danh sách quảng cáo nếu tải thành công, ngược lại sử dụng danh sách trống
      // A failed optional ad source must not throw through the whole feed or
      // keep serving a previous, potentially expired ad list.
      final ads = adsAsync.asData?.value ?? <AdModel>[];

      final feedItems = <FeedItem>[];
      int videoCounter = 0;
      int adIndex = 0;

      for (final video in [...videos]) {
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
