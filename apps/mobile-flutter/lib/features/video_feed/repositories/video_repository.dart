// ignore_for_file: prefer_initializing_formals

import 'dart:math' as math;
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_database/firebase_database.dart' hide Query;
import 'package:flutter/foundation.dart';

import '../../../core/constants/app_constants.dart';
import '../../auth/models/profile_model.dart';
import '../constants/video_feed_constants.dart';
import '../models/ad_model.dart';
import '../models/video_model.dart';
import '../services/feed_metadata_cache.dart';
import '../services/recsys_service.dart';
import '../utils/video_media_url.dart';

/// Kết quả một trang feed có phân trang theo con trỏ Firestore.
class FeedPage {
  final List<VideoModel> videos;
  final DocumentSnapshot<Map<String, dynamic>>? lastDocument;
  final bool hasMore;
  final bool fromRecSys;

  const FeedPage({
    required this.videos,
    this.lastDocument,
    required this.hasMore,
    this.fromRecSys = false,
  });
}

/// Repository xử lý logic liên quan đến Video (feed phân trang, cache, like, view count, sở thích)
/// Port từ VideoFragment.java, VideoAdapter.java, RecommendationHelper.java
class VideoRepository {
  final FirebaseFirestore _firestore;
  final FirebaseDatabase _database;
  final RecSysService? _recsysService;
  final FeedMetadataCache _metadataCache;

  VideoRepository({
    required FirebaseFirestore firestore,
    required FirebaseDatabase database,
    RecSysService? recsysService,
    FeedMetadataCache? metadataCache,
  })  : _firestore = firestore,
        _database = database,
        _recsysService = recsysService,
        _metadataCache = metadataCache ?? FeedMetadataCache();

  FeedMetadataCache get metadataCache => _metadataCache;

  /// Đọc thông tin tác giả có chống lặp truy vấn và cache TTL trong bộ nhớ.
  Future<ProfileModel?> getAuthorProfile(String authorId) {
    return _metadataCache.getOrFetchProfile(authorId, (uid) async {
      final doc = await _firestore
          .collection(AppConstants.profilesCollection)
          .doc(uid)
          .get();
      if (!doc.exists || doc.data() == null) return null;
      return ProfileModel.fromMap(doc.data()!);
    });
  }

  /// Kiểm tra lại trạng thái công khai của một video; tự động thu hồi khỏi cache nếu bị khóa.
  Future<VideoModel?> refreshPublicVideo(String videoId) async {
    if (videoId.isEmpty) return null;
    try {
      final doc = await _firestore
          .collection(AppConstants.videosCollection)
          .doc(videoId)
          .get();
      if (!doc.exists || doc.data() == null) {
        _metadataCache.evictVideo(videoId);
        return null;
      }
      final parsed = VideoModel.fromMap(doc.data()!, doc.id);
      if (!VideoMediaUrl.isPubliclyPlayable(parsed)) {
        _metadataCache.evictVideo(videoId);
        return null;
      }
      _metadataCache.cacheVideoIfPublic(parsed);
      return parsed;
    } catch (_) {
      return _metadataCache.getPublicVideo(videoId);
    }
  }

  /// Lấy một trang video đề xuất theo con trỏ Firestore (WP9 incremental batching).
  Future<FeedPage> fetchRecommendedVideosPage({
    String? currentUid,
    DocumentSnapshot<Map<String, dynamic>>? startAfter,
    int pageSize = VideoFeedConstants.initialFeedPageSize,
    Set<String> excludeIds = const {},
  }) async {
    final watchedIdsFuture = currentUid != null
        ? getWatchedVideoIds(currentUid)
        : Future.value(<String>[]);

    // 0. ƯU TIÊN 1 (chỉ ở trang đầu): lấy danh sách video từ RecSys với timeout chặt.
    if (startAfter == null && _recsysService != null) {
      final watchedList = await watchedIdsFuture;
      final combinedExclude = <String>{...watchedList, ...excludeIds}.toList();
      final aiVideos = await _recsysService.getRecommendations(
        userId: currentUid,
        limit: pageSize,
        excludeVideoIds: combinedExclude,
      );
      if (aiVideos != null && aiVideos.isNotEmpty) {
        final safeAi = _metadataCache
            .filterAndCachePublicVideos(aiVideos)
            .where((v) => !excludeIds.contains(v.videoId))
            .toList();
        if (safeAi.isNotEmpty) {
          return FeedPage(
            videos: safeAi,
            lastDocument: null,
            hasMore: true,
            fromRecSys: true,
          );
        }
      }
    }

    // 1. DỰ PHÒNG / PHÂN TRANG TIẾP THEO: Truy vấn Firestore theo từng trang nhỏ (không limit(500))
    final topInterestsFuture = currentUid != null
        ? getTopInterests(currentUid, limit: 15)
        : Future.value(<String>[]);

    var cursor = startAfter;
    final collected = <VideoModel>[];
    final seenIds = <String>{...excludeIds};
    var hasMore = false;
    var attempts = 0;

    final watchedIds = (await watchedIdsFuture).toSet();
    final topInterests = await topInterestsFuture;

    // Đọc tối đa 2 batch nhỏ nếu batch đầu bị lọc hết do đã xem hoặc không công khai
    while (collected.length < pageSize && attempts < 2) {
      attempts++;
      Query<Map<String, dynamic>> query = _firestore
          .collection(AppConstants.videosCollection)
          .where('moderationStatus', isEqualTo: 'approved')
          .where('isPublic', isEqualTo: true)
          .orderBy('timestamp', descending: true);
      if (cursor != null) {
        query = query.startAfterDocument(cursor);
      }
      final snapshot = await query.limit(pageSize).get();
      if (snapshot.docs.isEmpty) {
        hasMore = false;
        break;
      }

      cursor = snapshot.docs.last;
      hasMore = snapshot.docs.length == pageSize;

      final publicBatch = _metadataCache.filterAndCachePublicVideos(
        snapshot.docs.map((doc) => VideoModel.fromMap(doc.data(), doc.id)),
      );

      final freshUnwatched = publicBatch
          .where(
            (v) =>
                !seenIds.contains(v.videoId) &&
                (currentUid == null || !watchedIds.contains(v.videoId)),
          )
          .toList();

      if (freshUnwatched.isNotEmpty) {
        for (final v in freshUnwatched) {
          if (seenIds.add(v.videoId)) {
            collected.add(v);
          }
        }
      } else if (collected.isEmpty && publicBatch.isNotEmpty && !hasMore) {
        // Nếu người dùng đã xem hết mọi video cũ ở trang cuối, vẫn giữ video công khai để không rỗng
        for (final v in publicBatch) {
          if (seenIds.add(v.videoId)) {
            collected.add(v);
          }
        }
      }

      if (!hasMore) break;
    }

    if (collected.isEmpty) {
      return FeedPage(
        videos: const [],
        lastDocument: cursor,
        hasMore: hasMore,
      );
    }

    if (currentUid == null || watchedIds.isEmpty || topInterests.isEmpty) {
      final result = List<VideoModel>.from(collected);
      if (startAfter == null) {
        result.shuffle();
      }
      return FeedPage(
        videos: result,
        lastDocument: cursor,
        hasMore: hasMore,
      );
    }

    return FeedPage(
      videos: _rankVideos(collected, topInterests, limit: pageSize),
      lastDocument: cursor,
      hasMore: hasMore,
    );
  }

  /// Lấy danh sách video được đề xuất (giữ tương thích với mọi caller hiện có).
  Future<List<VideoModel>> getRecommendedVideos(String? currentUid) async {
    final page = await fetchRecommendedVideosPage(
      currentUid: currentUid,
      pageSize: VideoFeedConstants.initialFeedPageSize,
    );
    return page.videos;
  }

  /// Lấy một trang video thuộc Lâm Đồng theo con trỏ (tránh quét limit(400) mỗi lần).
  Future<FeedPage> fetchLamDongVideosPage({
    String? currentUid,
    DocumentSnapshot<Map<String, dynamic>>? startAfter,
    int pageSize = VideoFeedConstants.initialFeedPageSize,
    Set<String> excludeIds = const {},
  }) async {
    final topInterestsFuture = currentUid != null
        ? getTopInterests(currentUid, limit: 10)
        : Future.value(<String>[]);

    var cursor = startAfter;
    final lamDongMatches = <VideoModel>[];
    final seenIds = <String>{...excludeIds};
    var hasMore = false;
    var batches = 0;

    while (lamDongMatches.length < pageSize &&
        batches < VideoFeedConstants.lamDongMaxScanBatches) {
      batches++;
      Query<Map<String, dynamic>> query = _firestore
          .collection(AppConstants.videosCollection)
          .where('moderationStatus', isEqualTo: 'approved')
          .where('isPublic', isEqualTo: true)
          .orderBy('timestamp', descending: true);
      if (cursor != null) {
        query = query.startAfterDocument(cursor);
      }

      final snapshot = await query
          .limit(VideoFeedConstants.lamDongScanBatchSize)
          .get();
      if (snapshot.docs.isEmpty) {
        hasMore = false;
        break;
      }

      cursor = snapshot.docs.last;
      hasMore = snapshot.docs.length == VideoFeedConstants.lamDongScanBatchSize;

      final publicVideos = _metadataCache.filterAndCachePublicVideos(
        snapshot.docs.map((doc) => VideoModel.fromMap(doc.data(), doc.id)),
      );

      for (final video in publicVideos) {
        if (seenIds.contains(video.videoId)) continue;
        if (_calculateLamDongScore(video) >= 30 && seenIds.add(video.videoId)) {
          lamDongMatches.add(video);
        }
      }

      if (!hasMore) break;
    }

    if (currentUid == null) {
      return FeedPage(
        videos: _sortVideos(lamDongMatches),
        lastDocument: cursor,
        hasMore: hasMore,
      );
    }

    final topInterests = await topInterestsFuture;
    return FeedPage(
      videos: _rankVideos(lamDongMatches, topInterests, limit: pageSize),
      lastDocument: cursor,
      hasMore: hasMore,
    );
  }

  /// Lấy danh sách video thuộc Lâm Đồng bằng heuristic từ khóa trên caption, hashtag và
  /// trường location (không chạy OCR/ASR/nhận dạng ảnh; xem _calculateLamDongScore).
  Future<List<VideoModel>> getLamDongVideos(String? currentUid) async {
    final page = await fetchLamDongVideosPage(
      currentUid: currentUid,
      pageSize: VideoFeedConstants.initialFeedPageSize,
    );
    return page.videos;
  }

  /// Chấm điểm video về Lâm Đồng bằng luật cộng điểm theo từ khóa (heuristic).
  /// Chỉ dùng văn bản có sẵn: description, hashtags, location. Không có OCR, ASR hay
  /// nhận dạng địa danh từ hình ảnh; các trường đó chưa tồn tại trong VideoModel.
  double _calculateLamDongScore(VideoModel video) {
    double score = 0;

    // Gom văn bản có sẵn của video (caption, hashtag, location).
    final String caption = video.description.toLowerCase();
    final List<String> hashtags =
        video.hashtags.map((h) => h.toLowerCase()).toList();

    final String combinedText =
        '$caption ${hashtags.join(' ')} ${video.location ?? ''}'.toLowerCase();

    // Tra từ điển địa danh trong văn bản (so khớp chuỗi con, không phải NER).
    const lamDongPlaces = [
      // Tỉnh & Thành phố
      'lâm đồng', 'lamdong', 'đà lạt', 'dalat', 'bảo lộc', 'baoloc',
      // Phường tại Đà Lạt
      'xuan huong', 'xuanhuong', 'cam ly', 'camly', 'lam vien', 'lamvien',
      'xuan truong', 'xuantruong', 'lang biang', 'langbiang',
      // Huyện & Xã (Đức Trọng)
      'đức trọng', 'ductrong', 'liên nghĩa', 'liennghia', 'hiệp an', 'hiepan',
      'hiệp thạnh', 'hiepthanh', 'liên hiệp', 'lienhiep', 'phú hội', 'phuhoi',
      'tân hội', 'tanhoi', 'tân thành', 'tanthanh', 'bình thạnh', 'binhthanh',
      'n’thôn hạ', 'nthonha', 'ninh gia', 'ninhgia', 'ninh loan', 'ninhloan',
      'đà loan', 'daloan', 'tà hine', 'tahine', 'tà năng', 'tanang', 'đa quyn', 'daquyn',
      // Đơn Dương
      'đơn dương', 'don duong', 'đonduong', 'ka đô', 'kado', 'quảng lập', 'quanglap',
      'd\'ran', 'dran', 'thạnh mỹ', 'thanhmy', 'đạ ròn', 'daron', 'tu tra', 'tutra',
      'lạc lâm', 'laclam', 'ka đơn', 'kadon', 'pró', 'pro', 'lạc xuân', 'lacxuan',
      // Lâm Hà
      'lâm hà', 'lam ha', 'nam ban', 'namban', 'đinh văn', 'dinhvan', 'phi tô', 'phito',
      'nam hà', 'namha', 'gia lâm', 'gialam', 'đông thanh', 'dongthanh',
      // Di Linh
      'di linh', 'dilinh', 'gia hiệp', 'giahiep', 'hòa ninh', 'hoaninh', 'đinh trang thượng',
      'bảo thuận', 'baothuan', 'sơn điền', 'sondien',
      // Đam Rông & các huyện khác
      'đam rông', 'damrong', 'đạ huoai', 'dahuoai', 'đạ tẻh', 'dateh', 'cát tiên', 'cattien', 'bảo lâm', 'baolam',
      // Địa danh nổi tiếng
      'hồ xuân hương', 'hoxuanhuong', 'prenn', 'mimosa', 'trại mát', 'traimat', 'cầu đất', 'caudat',
      'vạn thành', 'vanthanh', 'tà nung', 'tanung', 'phi nôm', 'phinom',
    ];

    bool hasPlaceMatch = false;
    for (final place in lamDongPlaces) {
      if (combinedText.contains(place)) {
        hasPlaceMatch = true;
        break;
      }
    }
    if (hasPlaceMatch) score += 50;

    // Các hashtag huyện lỵ đặc trưng (+40 điểm)
    final districtTags = [
      'ductrong', 'lienneghia', 'dalat', 'lamdong', 'dilinh', 'baoloc',
      'donduong', 'lacduong', 'damrong', 'cattien', 'baolam',
    ];
    if (hashtags.any((h) {
      final cleanH = h.replaceAll('#', '').toLowerCase();
      return districtTags.contains(cleanH);
    })) {
      score += 40;
    }

    // 1. Caption có "Đà Lạt" hoặc "Đức Trọng" (+40)
    if (caption.contains('đà lạt') ||
        caption.contains('đức trọng') ||
        caption.contains('liên nghĩa')) {
      score += 40;
    }

    // 2. Hashtag #lamdong (+30)
    if (hashtags.any((h) => h.contains('lamdong') || h.contains('lam-dong'))) {
      score += 30;
    }

    // 2b. Hashtag #langbiang (+50)
    if (hashtags.any((h) => h.contains('langbiang') || h.contains('lang-biang'))) {
      score += 50;
    }

    // 3. Nhắc đến địa danh không dấu trong text (+35)
    if (combinedText.contains('duc trong') ||
        combinedText.contains('lien nghia') ||
        combinedText.contains('bao loc')) {
      score += 35;
    }

    // 4. Văn bản nhắc "da lat" không dấu (+40)
    if (combinedText.contains('welcome to da lat') ||
        combinedText.contains('da lat')) {
      score += 40;
    }

    // 5. Văn bản nhắc địa danh nổi tiếng (+50)
    if (combinedText.contains('quảng trường lâm viên') ||
        combinedText.contains('hồ xuân hương') ||
        combinedText.contains('lang biang')) {
      score += 50;
    }

    // 6. Trường location do người đăng nhập chứa Đà Lạt/Lâm Đồng (+100; không phải GPS)
    if (video.location?.toLowerCase().contains('da lat') == true ||
        video.location?.toLowerCase().contains('lâm đồng') == true) {
      score += 100;
    }

    return score;
  }

  /// Lấy danh sách video từ những người đang theo dõi, xếp mới nhất lên đầu
  /// Không lọc bỏ video đã xem theo yêu cầu
  Future<List<VideoModel>> getFollowingVideos(String currentUid) async {
    if (currentUid.isEmpty) return [];

    try {
      // 1. Lấy danh sách UID đang follow
      final followingSnap = await _firestore
          .collection(AppConstants.profilesCollection)
          .doc(currentUid)
          .collection('following')
          .get();

      final followingIds = followingSnap.docs
          .map((doc) => doc.id)
          .where((id) => id != 'dump')
          .toList();

      if (followingIds.isEmpty) {
        debugPrint('DEBUG: No following IDs found for user $currentUid');
        return [];
      }

      // 2. Lấy video từ những người này (Firestore whereIn giới hạn 30 items)
      final snapshot = await _firestore
          .collection(AppConstants.videosCollection)
          .where('moderationStatus', isEqualTo: 'approved')
          .where(
            'authorId',
            whereIn: followingIds
                .take(VideoFeedConstants.followingChunkSize)
                .toList(),
          )
          .limit(VideoFeedConstants.followingPageSize)
          .get();

      final videos = _metadataCache.filterAndCachePublicVideos(
        snapshot.docs.map((doc) => VideoModel.fromMap(doc.data(), doc.id)),
      );

      videos.sort((a, b) => b.timestamp.compareTo(a.timestamp));
      return videos;
    } catch (e) {
      debugPrint('DEBUG: Error in getFollowingVideos: $e');
      return [];
    }
  }

  List<VideoModel> _sortVideos(List<VideoModel> list) {
    final sorted = List<VideoModel>.from(list);
    sorted.sort((a, b) {
      final aIsCampaign = a.location == 'Da Lat' ||
          a.hashtags.any((tag) => const ['dalat', 'dalatdulich', 'khamphadalat']
              .contains(tag.toLowerCase().replaceAll('#', '')));
      final bIsCampaign = b.location == 'Da Lat' ||
          b.hashtags.any((tag) => const ['dalat', 'dalatdulich', 'khamphadalat']
              .contains(tag.toLowerCase().replaceAll('#', '')));

      if (aIsCampaign && !bIsCampaign) return -1;
      if (!aIsCampaign && bIsCampaign) return 1;
      return b.timestamp.compareTo(a.timestamp);
    });
    return sorted;
  }

  List<VideoModel> _rankVideos(
    List<VideoModel> videos,
    List<String> topInterests, {
    int limit = AppConstants.videoFeedLimit,
  }) {
    final interests = topInterests.toSet();
    final scores = {for (final v in videos) v: _calculateVideoScore(v, interests)};
    final ranked = List<VideoModel>.from(videos)
      ..sort((a, b) => scores[b]!.compareTo(scores[a]!));
    return ranked.take(limit).toList();
  }

  double _calculateVideoScore(VideoModel video, Set<String> topInterests) {
    double score = 0;

    // 1. Tag Match (Hợp sở thích)
    for (final tag in video.hashtags) {
      if (topInterests.contains(tag.toLowerCase().replaceAll('#', ''))) {
        score += 10.0;
      }
    }

    // 2. Recency (Độ mới) - Giảm dần theo thời gian (Max 5 điểm)
    final ageHours = DateTime.now()
        .difference(DateTime.fromMillisecondsSinceEpoch(video.timestamp))
        .inHours;
    score += math.max(0, 5.0 - (ageHours / 24.0));

    // 3. Popularity (Độ hot)
    score += (video.watchCount / 1000.0).clamp(0.0, 5.0);
    score += (video.totalLikes / 100.0).clamp(0.0, 5.0);

    // 4. Campaign priority (Đà Lạt)
    final isCampaign = video.location == 'Da Lat' ||
        video.hashtags.any((tag) => const ['dalat', 'dalatdulich', 'khamphadalat']
            .contains(tag.toLowerCase().replaceAll('#', '')));
    if (isCampaign) score += 3.0;

    return score;
  }

  /// Bật/Tắt thích video (Like/Unlike)
  /// Port từ VideoAdapter.VideoViewHolder.toggleLikeLocal()
  Future<void> toggleLike({
    required String videoId,
    required String authorId,
    required String currentUid,
    required bool isLiked,
    required String currentUsername,
  }) async {
    final likeRef = _firestore.collection('likes').doc(videoId);
    final videoRef =
        _firestore.collection(AppConstants.videosCollection).doc(videoId);
    final profileRef =
        _firestore.collection(AppConstants.profilesCollection).doc(authorId);

    if (isLiked) {
      await likeRef.set({
        currentUid: true,
      }, SetOptions(merge: true));

      await videoRef.update({
        'totalLikes': FieldValue.increment(1),
      });
      await profileRef.update({
        'likes': FieldValue.increment(1),
      });

      final videoDoc = await videoRef.get();
      if (videoDoc.exists) {
        final hashtags = (videoDoc.data()?['hashtags'] as List<dynamic>?)
            ?.map((e) => e.toString())
            .toList();
        await recordInterest(
          tags: hashtags,
          currentUid: currentUid,
          weight: 5,
        );
      }

      final notifRef = _database
          .ref(AppConstants.notificationsPath)
          .child(authorId)
          .push();
      await notifRef.set({
        'fromUsername': currentUsername.isNotEmpty ? currentUsername : 'Ai đó',
        'action': AppConstants.actionLike,
        'timestamp': DateTime.now().millisecondsSinceEpoch,
        'videoId': videoId,
      });
    } else {
      await likeRef.update({
        currentUid: FieldValue.delete(),
      });

      await videoRef.update({
        'totalLikes': FieldValue.increment(-1),
      });
      await profileRef.update({
        'likes': FieldValue.increment(-1),
      });
    }
  }

  /// Tăng lượt xem cho video song song trên 3 collection.
  Future<void> incrementWatchCount({
    required String videoId,
    required String authorId,
  }) async {
    await Future.wait([
      _firestore
          .collection(AppConstants.videosCollection)
          .doc(videoId)
          .update({'watchCount': FieldValue.increment(1)})
          .catchError((_) {}),
      _firestore
          .collection('video_summaries')
          .doc(videoId)
          .update({'watchCount': FieldValue.increment(1)})
          .catchError((_) {}),
      _firestore
          .collection(AppConstants.profilesCollection)
          .doc(authorId)
          .collection('public_videos')
          .doc(videoId)
          .update({'watchCount': FieldValue.increment(1)})
          .catchError((_) {}),
    ]);
  }

  /// Ghi nhận sở thích xem video thông qua phân tách hashtag hoặc tags trực tiếp
  /// weight: trọng số ảnh hưởng (Like: 5, Comment: 3, Search: 2, Watch: 1)
  Future<void> recordInterest({
    String? description,
    List<String>? tags,
    required String currentUid,
    int weight = 1,
  }) async {
    if (currentUid.isEmpty) return;

    final Set<String> hashtags = {};
    if (description != null && description.isNotEmpty) {
      final regex = RegExp(r'#([A-Za-z0-9_\u00C0-\u1EF9-]+)');
      final matches = regex.allMatches(description);
      hashtags.addAll(matches.map((m) => m.group(1)!.toLowerCase()));
    }
    if (tags != null) {
      hashtags.addAll(tags.map((t) => t.toLowerCase().replaceAll('#', '')));
    }

    if (hashtags.isEmpty) return;

    final batch = _firestore.batch();
    for (final tag in hashtags) {
      final tagRef = _firestore
          .collection(AppConstants.userInterestsCollection)
          .doc(currentUid)
          .collection('tags')
          .doc(tag);

      batch.set(
        tagRef,
        {
          'count': FieldValue.increment(weight),
          'lastUpdated': DateTime.now().millisecondsSinceEpoch,
        },
        SetOptions(merge: true),
      );
    }

    await batch.commit();
  }

  /// Lấy danh sách tags người dùng quan tâm nhất (có cache TTL)
  Future<List<String>> getTopInterests(String currentUid, {int limit = 3}) async {
    if (currentUid.isEmpty) return [];

    final cached = _metadataCache.getCachedTopInterests(currentUid);
    if (cached != null) {
      return cached.take(limit).toList();
    }

    final snapshot = await _firestore
        .collection(AppConstants.userInterestsCollection)
        .doc(currentUid)
        .collection('tags')
        .orderBy('count', descending: true)
        .limit(math.max(limit, 15))
        .get();

    final tags = snapshot.docs.map((doc) => doc.id).toList();
    _metadataCache.cacheTopInterests(currentUid, tags);
    return tags.take(limit).toList();
  }

  /// Đánh dấu video đã xem (cập nhật cả cache trong bộ nhớ)
  Future<void> markVideoAsWatched(String userId, String videoId) async {
    if (userId.isEmpty || videoId.isEmpty) return;
    _metadataCache.appendWatchedId(userId, videoId);

    await _firestore
        .collection(AppConstants.profilesCollection)
        .doc(userId)
        .collection('watched_videos')
        .doc(videoId)
        .set({
      'timestamp': DateTime.now().millisecondsSinceEpoch,
    });
  }

  /// Lấy danh sách ID video đã xem (có giới hạn & cache TTL)
  Future<List<String>> getWatchedVideoIds(String userId) async {
    if (userId.isEmpty) return [];

    final cached = _metadataCache.getCachedWatchedIds(userId);
    if (cached != null) return cached;

    final snapshot = await _firestore
        .collection(AppConstants.profilesCollection)
        .doc(userId)
        .collection('watched_videos')
        .limit(VideoFeedConstants.watchedIdsLimit)
        .get();

    final ids = snapshot.docs.map((doc) => doc.id).toList();
    _metadataCache.cacheWatchedIds(userId, ids);
    return ids;
  }

  /// Stream số lượng like và trạng thái like của người dùng hiện tại
  Stream<Map<String, dynamic>> watchLikesState(String videoId) {
    return _firestore.collection('likes').doc(videoId).snapshots().map((doc) {
      if (!doc.exists) return {'count': 0, 'users': <String, bool>{}};
      final data = doc.data() ?? {};
      int count = 0;
      data.forEach((key, value) {
        if (value == true) count++;
      });
      return {
        'count': count,
        'users': Map<String, bool>.from(data),
      };
    });
  }

  /// Xóa video khỏi Firestore và các collection liên quan (likes, comments, summaries, public_videos)
  /// Port từ DeleteVideoSettingActivity.java
  Future<void> deleteVideo({
    required String videoId,
    required String authorId,
  }) async {
    _metadataCache.evictVideo(videoId);
    final batch = _firestore.batch();

    final hashtagsQuery = await _firestore
        .collection('hashtags')
        .where('videoId', isEqualTo: videoId)
        .get();
    for (final doc in hashtagsQuery.docs) {
      batch.delete(doc.reference);
    }

    batch.delete(_firestore.collection(AppConstants.videosCollection).doc(videoId));
    batch.delete(_firestore.collection('video_summaries').doc(videoId));
    batch.delete(_firestore
        .collection(AppConstants.profilesCollection)
        .doc(authorId)
        .collection('public_videos')
        .doc(videoId));

    batch.delete(_firestore.collection('likes').doc(videoId));
    final commentsQuery = await _firestore
        .collection('comments')
        .where('videoId', isEqualTo: videoId)
        .get();
    for (final doc in commentsQuery.docs) {
      batch.delete(doc.reference);
    }

    await batch.commit();
  }

  /// Theo dõi danh sách video quảng cáo từ Firestore (chỉ lấy quảng cáo đang hoạt động)
  Stream<List<AdModel>> watchAds() {
    return _firestore.collection('ads').snapshots().map((snapshot) {
      final now = DateTime.now().millisecondsSinceEpoch;
      return snapshot.docs
          .map((doc) => AdModel.fromMap(doc.data(), doc.id))
          .where((ad) {
            return ad.status == 'active' &&
                ad.startDate <= now &&
                ad.endDate >= now;
          })
          .toList();
    });
  }

  /// Ghi nhận lượt xem cho chiến dịch quảng bá Đà Lạt
  Future<void> recordCampaignView(String videoId) async {
    final docRef = _firestore.collection('campaign_analytics').doc(videoId);
    await docRef.set({
      'videoId': videoId,
      'campaign': 'dalat',
      'views': FieldValue.increment(1),
    }, SetOptions(merge: true));
  }

  /// Ghi nhận lượt click vào badge/hashtag chiến dịch Đà Lạt
  Future<void> recordCampaignClick(String videoId) async {
    final docRef = _firestore.collection('campaign_analytics').doc(videoId);
    await docRef.set({
      'videoId': videoId,
      'campaign': 'dalat',
      'clicks': FieldValue.increment(1),
    }, SetOptions(merge: true));
  }

  /// Ghi nhận lượt hiển thị quảng cáo (Impression)
  Future<void> logAdImpression({required String adId, required String userId}) async {
    await _firestore.collection('ad_impressions').add({
      'adId': adId,
      'userId': userId,
      'timestamp': DateTime.now().millisecondsSinceEpoch,
    });
  }

  /// Ghi nhận lượt xem quảng cáo trên 2 giây (View)
  Future<void> logAdView({required String adId, required String userId, required int durationMs}) async {
    await _firestore.collection('ad_views').add({
      'adId': adId,
      'userId': userId,
      'durationMs': durationMs,
      'timestamp': DateTime.now().millisecondsSinceEpoch,
    });
  }

  /// Ghi nhận lượt nhấp chuột quảng cáo (Click)
  Future<void> logAdClick({required String adId, required String userId}) async {
    await _firestore.collection('ad_clicks').add({
      'adId': adId,
      'userId': userId,
      'timestamp': DateTime.now().millisecondsSinceEpoch,
    });
  }

  /// Ghi nhận hành vi tương tác video ngắn (xem >= 3s hoặc like tim) lên máy chủ Colab RecSys
  void logRecSysInteraction({
    required String? userId,
    required String videoId,
    required int playTimeMs,
    required bool isLike,
  }) {
    _recsysService?.logInteraction(
      userId: userId,
      videoId: videoId,
      playTimeMs: playTimeMs,
      isLike: isLike,
    );
  }
}
