// ignore_for_file: prefer_initializing_formals

import 'dart:math' as math;
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_database/firebase_database.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';

import '../../../core/constants/app_constants.dart';
import '../models/video_model.dart';
import '../models/ad_model.dart';
import '../services/recsys_service.dart';
import 'video_feed_query.dart';

/// Repository xử lý logic liên quan đến Video (feed, like, view count, sở thích)
/// Port từ VideoFragment.java, VideoAdapter.java, RecommendationHelper.java
class VideoRepository {
  final FirebaseFirestore _firestore;
  final FirebaseDatabase _database;
  final RecSysService? _recsysService;
  final String? Function() _currentUid;
  final Set<String> _pendingLikeLocks = {};

  VideoRepository({
    required FirebaseFirestore firestore,
    required FirebaseDatabase database,
    RecSysService? recsysService,
    String? Function()? currentUid,
  }) : _firestore = firestore,
       _database = database,
       _recsysService = recsysService,
       _currentUid =
           currentUid ?? (() => FirebaseAuth.instance.currentUser?.uid);

  /// Lấy danh sách video được đề xuất
  Future<List<VideoModel>> getRecommendedVideos(String? currentUid) async {
    final watchedIdsFuture = currentUid != null
        ? _optional(
            'watched-videos',
            currentUid,
            () => getWatchedVideoIds(currentUid),
          )
        : Future.value(<String>[]);
    if (_recsysService != null) {
      final aiVideos = await _recsysService.getRecommendations(
        userId: currentUid,
        limit: AppConstants.videoFeedLimit,
        excludeVideoIds: await watchedIdsFuture,
      );
      if (aiVideos != null && aiVideos.isNotEmpty) {
        final verified = await _verifyRecommendations(aiVideos, currentUid);
        if (verified.isNotEmpty) return verified;
      }
    }
    final topInterestsFuture = currentUid != null
        ? _optional(
            'interests',
            currentUid,
            () => getTopInterests(currentUid, limit: 15),
          )
        : Future.value(<String>[]);
    final allVideos = await _publicVideos(currentUid);

    if (currentUid == null) {
      allVideos.shuffle();
      return allVideos.take(AppConstants.videoFeedLimit).toList();
    }

    final watchedIds = (await watchedIdsFuture).toSet();
    final topInterests = await topInterestsFuture;
    final unwatchedVideos = allVideos
        .where((v) => !watchedIds.contains(v.videoId))
        .toList();

    if (watchedIds.isEmpty || topInterests.isEmpty) {
      allVideos.shuffle();
      return allVideos.take(AppConstants.videoFeedLimit).toList();
    }

    if (unwatchedVideos.isEmpty) {
      allVideos.shuffle();
      return allVideos.take(AppConstants.videoFeedLimit).toList();
    }

    return _rankVideos(unwatchedVideos, topInterests);
  }

  /// Lấy danh sách video thuộc Lâm Đồng
  Future<List<VideoModel>> getLamDongVideos(String? currentUid) async {
    final allVideos = await _publicVideos(currentUid);
    final lamDongVideos = allVideos.where((video) {
      return _calculateLamDongScore(video) >= 30;
    }).toList();

    if (currentUid == null) {
      return _sortVideos(lamDongVideos);
    }

    final topInterests = await _optional(
      'interests',
      currentUid,
      () => getTopInterests(currentUid, limit: 10),
    );
    return _rankVideos(lamDongVideos, topInterests);
  }

  double _calculateLamDongScore(VideoModel video) {
    double score = 0;
    final String caption = video.description.toLowerCase();
    final List<String> hashtags = video.hashtags
        .map((h) => h.toLowerCase())
        .toList();

    final String combinedText =
        '$caption ${hashtags.join(' ')} ${video.location ?? ''}'.toLowerCase();

    const lamDongPlaces = [
      'lâm đồng', 'lamdong', 'đà lạt', 'dalat', 'bảo lộc', 'baoloc',
      'Xuân Hương', 'xuanhuong', 'Cam Ly', 'camly', 'Lâm Viên', 'lamvien',
      'Xuân Trường', 'xuantruong', 'lang biang', 'langbiang',
      'đức trọng', 'ductrong', 'liên nghĩa', 'liennghia', 'hiệp an', 'hiepan',
      'hiệp thạnh', 'hiepthanh', 'liên hiệp', 'lienhiep', 'phú hội', 'phuhoi',
      'tân hội', 'tanhoi', 'tân thành', 'tanthanh', 'bình thạnh', 'binhthanh',
      'n’thôn hạ', 'nthonha', 'ninh gia', 'ninhgia', 'ninh loan', 'ninhloan',
      'đà loan', 'daloan', 'tà hine', 'tahine', 'tà năng', 'tanang', 'đa quyn', 'daquyn',
      'đơn dương', 'don duong', 'đonduong', 'ka đô', 'kado', 'quảng lập', 'quanglap',
      'd\'ran', 'dran', 'thạnh mỹ', 'thanhmy', 'đạ ròn', 'daron', 'tu tra', 'tutra',
      'lạc lâm', 'laclam', 'ka đơn', 'kadon', 'pró', 'pro', 'lạc xuân', 'lacxuan',
      'lâm hà', 'lam ha', 'nam ban', 'namban', 'đinh văn', 'dinhvan', 'phi tô', 'phito',
      'nam hà', 'namha', 'gia lâm', 'gialam', 'đông thanh', 'dongthanh',
      'di linh', 'dilinh', 'gia hiệp', 'giahiep', 'hòa ninh', 'hoaninh', 'đinh trang thượng',
      'bảo thuận', 'baothuan', 'sơn điền', 'sondien',
      'đam rông', 'damrong', 'đạ huoai', 'dahuoai', 'đạ tẻh', 'dateh', 'cát tiên', 'cattien', 'bảo lâm', 'baolam',
      'hồ xuân hương', 'hoxuanhuong', 'prenn', 'mimosa', 'trại mát', 'traimat', 'cầu đất', 'caudat',
      'vạn thành', 'vanthanh', 'tà nung', 'tanung', 'phi nôm', 'phinom', 'ka đô', 'kado',
    ];

    bool hasPlaceMatch = false;
    for (final place in lamDongPlaces) {
      if (combinedText.contains(place)) {
        hasPlaceMatch = true;
        break;
      }
    }
    if (hasPlaceMatch) score += 50;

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

    if (caption.contains('đà lạt') ||
        caption.contains('đức trọng') ||
        caption.contains('liên nghĩa')) {
      score += 40;
    }

    if (hashtags.any((h) => h.contains('lamdong') || h.contains('lam-dong'))) {
      score += 30;
    }

    if (hashtags.any(
      (h) => h.contains('langbiang') || h.contains('lang-biang'),
    )) {
      score += 50;
    }

    if (combinedText.contains('duc trong') ||
        combinedText.contains('lien nghia') ||
        combinedText.contains('bao loc')) {
      score += 35;
    }

    if (combinedText.contains('welcome to da lat') ||
        combinedText.contains('da lat')) {
      score += 40;
    }

    if (combinedText.contains('quảng trường lâm viên') ||
        combinedText.contains('hồ xuân hương') ||
        combinedText.contains('lang biang')) {
      score += 50;
    }

    if (video.location?.toLowerCase().contains('da lat') == true ||
        video.location?.toLowerCase().contains('lâm đồng') == true) {
      score += 100;
    }

    return score;
  }

  Stream<List<String>> watchFollowingAuthorIds(String uid) {
    if (uid.isEmpty) return Stream.value([]);
    return _firestore
        .collection(AppConstants.profilesCollection)
        .doc(uid)
        .collection('following')
        .snapshots()
        .map(
          (snapshot) => snapshot.docs
              .map((doc) => doc.id)
              .where((id) => id != 'dump')
              .toList(),
        );
  }

  Future<List<VideoModel>> getFollowingVideos(String currentUid) async {
    if (currentUid.isEmpty) return [];

    final snapshot = await _read(
      'following',
      currentUid,
      () => _firestore
          .collection(AppConstants.profilesCollection)
          .doc(currentUid)
          .collection('following')
          .get(const GetOptions(source: Source.server)),
    );
    final ids = snapshot.docs
        .map((doc) => doc.id)
        .where((id) => id != 'dump')
        .toList();
    return getVideosForAuthors(currentUid, ids);
  }

  Future<List<VideoModel>> getVideosForAuthors(
    String currentUid,
    List<String> ids,
  ) async {
    if (ids.isEmpty) return [];
    final authors = ids
        .where((id) => id.isNotEmpty && id != 'dump')
        .toSet()
        .toList();
    final videos = <VideoModel>[];
    for (var i = 0; i < authors.length; i += 30) {
      videos.addAll(
        await _publicVideos(
          currentUid,
          authorIds: authors.sublist(i, math.min(i + 30, authors.length)),
        ),
      );
    }
    final unique = {for (final v in videos) v.videoId: v}.values.toList();
    unique.sort((a, b) => b.timestamp.compareTo(a.timestamp));
    return unique.take(AppConstants.videoFeedLimit).toList();
  }

  void _diagnostic(String operation, String? uid, String result) {
    debugPrint(
      '[VF21] project=${_firestore.app.options.projectId} '
      'database=${_firestore.databaseId} signedIn=${uid != null} '
      'operation=$operation $result',
    );
  }

  Future<T> _read<T>(
    String operation,
    String? uid,
    Future<T> Function() read,
  ) async {
    try {
      final result = await read();
      _diagnostic(operation, uid, 'result=read-complete');
      return result;
    } on FirebaseException catch (error) {
      _diagnostic(operation, uid, 'code=${error.code}');
      rethrow;
    }
  }

  Future<List<String>> _optional(
    String operation,
    String uid,
    Future<List<String>> Function() read,
  ) async {
    try {
      return await _read(operation, uid, read);
    } on FirebaseException {
      return [];
    }
  }

  bool _publicData(Map<String, dynamic> data) =>
      data['isPublic'] == true &&
      data['moderationStatus'] == 'approved' &&
      data['status'] == 'active' &&
      data['isDeleted'] != true;

  Future<List<VideoModel>> _publicVideos(
    String? uid, {
    List<String>? authorIds,
  }) async {
    QuerySnapshot<Map<String, dynamic>> snapshot;
    try {
      snapshot = await _read(
        'videos public=true approved active limit=50 '
        'authors=${authorIds?.length ?? 0} order=timestamp-desc',
        uid,
        () => publicVideoFeedQuery(
          _firestore,
          authorIds: authorIds,
        ).get(const GetOptions(source: Source.server)),
      );
    } on FirebaseException catch (error) {
      if (error.code != 'failed-precondition') rethrow;
      snapshot = await _read(
        'videos public=true approved active limit=50 '
        'authors=${authorIds?.length ?? 0} order=document-id index-fallback',
        uid,
        () => publicVideoFeedQuery(
          _firestore,
          authorIds: authorIds,
          ordered: false,
        ).get(const GetOptions(source: Source.server)),
      );
    }
    final videos = <VideoModel>[];
    for (final doc in snapshot.docs) {
      if (!_publicData(doc.data())) continue;
      try {
        final video = VideoModel.fromMap(doc.data(), doc.id);
        if (video.videoUri.isNotEmpty && video.authorId.isNotEmpty) {
          videos.add(video);
        }
      } on TypeError {
        _diagnostic('video-deserialize', uid, 'result=invalid-record');
      }
    }
    videos.sort((a, b) => b.timestamp.compareTo(a.timestamp));
    _diagnostic('public-page', uid, 'count=${videos.length}');
    return videos;
  }

  Future<List<VideoModel>> _verifyRecommendations(
    List<VideoModel> hints,
    String? uid,
  ) async {
    final verified = <VideoModel>[];
    final ids = hints
        .map((v) => v.videoId)
        .toSet()
        .take(AppConstants.videoFeedLimit);
    for (final id in ids) {
      if (id.isEmpty || id.contains('/')) continue;
      try {
        final doc = await _read(
          'recommendation-video-get',
          uid,
          () => _firestore
              .collection(AppConstants.videosCollection)
              .doc(id)
              .get(const GetOptions(source: Source.server)),
        );
        if (!doc.exists || !_publicData(doc.data()!)) continue;
        final video = VideoModel.fromMap(doc.data()!, doc.id);
        if (video.videoUri.isNotEmpty && video.authorId.isNotEmpty) {
          verified.add(video);
        }
      } on FirebaseException catch (error) {
        if (error.code != 'permission-denied' && error.code != 'not-found') {
          rethrow;
        }
      } on TypeError {
        _diagnostic('recommendation-deserialize', uid, 'result=invalid-record');
      }
    }
    return verified;
  }

  List<VideoModel> _sortVideos(List<VideoModel> list) {
    final sorted = List<VideoModel>.from(list);
    sorted.sort((a, b) {
      final aIsCampaign =
          a.location == 'Da Lat' ||
          a.hashtags.any(
            (tag) => const [
              'dalat',
              'dalatdulich',
              'khamphadalat',
            ].contains(tag.toLowerCase().replaceAll('#', '')),
          );
      final bIsCampaign =
          b.location == 'Da Lat' ||
          b.hashtags.any(
            (tag) => const [
              'dalat',
              'dalatdulich',
              'khamphadalat',
            ].contains(tag.toLowerCase().replaceAll('#', '')),
          );

      if (aIsCampaign && !bIsCampaign) return -1;
      if (!aIsCampaign && bIsCampaign) return 1;
      return b.timestamp.compareTo(a.timestamp);
    });
    return sorted;
  }

  List<VideoModel> _rankVideos(
    List<VideoModel> videos,
    List<String> topInterests,
  ) {
    final interests = topInterests.toSet();
    final scores = {
      for (final v in videos) v: _calculateVideoScore(v, interests),
    };
    final ranked = List<VideoModel>.from(videos)
      ..sort((a, b) => scores[b]!.compareTo(scores[a]!));
    return ranked.take(AppConstants.videoFeedLimit).toList();
  }

  double _calculateVideoScore(VideoModel video, Set<String> topInterests) {
    double score = 0;
    for (final tag in video.hashtags) {
      if (topInterests.contains(tag.toLowerCase().replaceAll('#', ''))) {
        score += 10.0;
      }
    }

    final ageHours = DateTime.now()
        .difference(DateTime.fromMillisecondsSinceEpoch(video.timestamp))
        .inHours;
    score += math.max(0, 5.0 - (ageHours / 24.0));

    score += (video.watchCount / 1000.0).clamp(0.0, 5.0);
    score += (video.totalLikes / 100.0).clamp(0.0, 5.0);

    final isCampaign =
        video.location == 'Da Lat' ||
        video.hashtags.any(
          (tag) => const [
            'dalat',
            'dalatdulich',
            'khamphadalat',
          ].contains(tag.toLowerCase().replaceAll('#', '')),
        );
    if (isCampaign) score += 3.0;

    return score;
  }

  /// Bật/Tắt thích video (Like/Unlike) theo đúng cơ chế nguyên bản tại likes/{videoId}
  Future<void> toggleLike({
    required String videoId,
    required String authorId,
    required String currentUid,
    required bool isLiked,
    required String currentUsername,
  }) async {
    final lockKey = '$currentUid|$videoId';
    if (!_pendingLikeLocks.add(lockKey)) {
      debugPrint('[LIKE_TAP] PROCESSING_LOCKED for $lockKey (ignoring duplicate spam tap)');
      return;
    }

    try {
      final likeRef = _firestore.collection('likes').doc(videoId);
      final videoRef = _firestore
          .collection(AppConstants.videosCollection)
          .doc(videoId);

      final activeUid = _currentUid();
      if (activeUid != null && activeUid != currentUid) {
        debugPrint('[LIKE_TAP] TRANSACTION_FAILED Error: activeUid ($activeUid) != currentUid ($currentUid)');
        throw StateError('Không có quyền thao tác Like.');
      }

      debugPrint('[LIKE_TAP] TRANSACTION_START videoId=$videoId, currentUid=$currentUid, isLiked=$isLiked');

      final profileRef = _firestore
          .collection(AppConstants.profilesCollection)
          .doc(authorId);
      final userLikedVideoRef = _firestore
          .collection(AppConstants.profilesCollection)
          .doc(currentUid)
          .collection('liked_videos')
          .doc(videoId);

      // Giao dịch Like chính: Đảm bảo quan hệ likes/{videoId}, user liked_videos index và counter totalLikes được cập nhật nguyên tử
      final primaryBatch = _firestore.batch();
      if (isLiked) {
        debugPrint('[LIKE-02] Writing likes/$videoId: set($currentUid=true)');
        primaryBatch.set(likeRef, <String, dynamic>{
          currentUid: true,
        }, SetOptions(merge: true));

        debugPrint('[LIKE-03] Incrementing totalLikes for videos/$videoId');
        primaryBatch.update(videoRef, {
          'totalLikes': FieldValue.increment(1),
        });

        debugPrint('[LIKE-04] Writing liked_videos index for profiles/$currentUid/liked_videos/$videoId');
        primaryBatch.set(userLikedVideoRef, <String, dynamic>{
          'timestamp': DateTime.now().millisecondsSinceEpoch,
          'authorId': authorId,
        }, SetOptions(merge: true));
      } else {
        debugPrint('[LIKE-02] Deleting $currentUid from likes/$videoId');
        primaryBatch.update(likeRef, {
          currentUid: FieldValue.delete(),
        });

        debugPrint('[LIKE-03] Decrementing totalLikes for videos/$videoId');
        primaryBatch.update(videoRef, {
          'totalLikes': FieldValue.increment(-1),
        });

        debugPrint('[LIKE-04] Deleting liked_videos index for profiles/$currentUid/liked_videos/$videoId');
        primaryBatch.delete(userLikedVideoRef);
      }

      try {
        await primaryBatch.commit();
        debugPrint('[LIKE_TAP] TRANSACTION_COMMITTED videoId=$videoId, isLiked=$isLiked');
        debugPrint('[LIKE-SYNC] PRIMARY_COMMITTED for videoId=$videoId, isLiked=$isLiked');
      } on FirebaseException catch (e) {
        debugPrint('[LIKE_TAP] TRANSACTION_FAILED code=${e.code}, message=${e.message}');
        debugPrint('[LIKE-SYNC] PRIMARY_FAILED code=${e.code}, message=${e.message}');
        rethrow;
      } catch (e) {
        debugPrint('[LIKE_TAP] TRANSACTION_FAILED error=$e');
        debugPrint('[LIKE-SYNC] PRIMARY_FAILED error=$e');
        rethrow;
      }

      bool indexOk = true;
      bool authorCounterOk = true;
      bool notificationOk = true;

      // Các thao tác phụ (Cập nhật author likes, liked_videos index, RecSys, RTDB notification)
      if (isLiked) {
        try {
          debugPrint('[LIKE-05] Incrementing author profile likes for profiles/$authorId');
          await profileRef.update({
            'likes': FieldValue.increment(1),
          });
        } catch (e) {
          authorCounterOk = false;
          debugPrint('[LIKE-SYNC] AUTHOR_COUNTER_SYNC_FAILED: $e');
        }

        try {
          debugPrint('[LIKE-04] Writing liked_videos index for profiles/$currentUid/liked_videos/$videoId');
          await userLikedVideoRef.set(<String, dynamic>{
            'timestamp': DateTime.now().millisecondsSinceEpoch,
            'authorId': authorId,
          }, SetOptions(merge: true));
        } catch (e) {
          indexOk = false;
          debugPrint('[LIKE-SYNC] INDEX_SYNC_FAILED: $e');
        }

        try {
          debugPrint('[LIKE-06] Recording user interest for videoId=$videoId (weight 5)');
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
        } catch (_) {}

        try {
          debugPrint('[LIKE-08] Pushing RTDB notification to authorId=$authorId');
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
        } catch (e) {
          notificationOk = false;
          debugPrint('[LIKE-SYNC] NOTIFICATION_FAILED: $e');
        }
      } else {
        try {
          debugPrint('[LIKE-05] Decrementing author profile likes for profiles/$authorId');
          await profileRef.update({
            'likes': FieldValue.increment(-1),
          });
        } catch (e) {
          authorCounterOk = false;
          debugPrint('[LIKE-SYNC] AUTHOR_COUNTER_SYNC_FAILED: $e');
        }

        try {
          debugPrint('[LIKE-04] Deleting liked_videos index for profiles/$currentUid/liked_videos/$videoId');
          await userLikedVideoRef.delete();
        } catch (e) {
          indexOk = false;
          debugPrint('[LIKE-SYNC] INDEX_SYNC_FAILED: $e');
        }
      }

      if (indexOk && authorCounterOk && notificationOk) {
        debugPrint('[LIKE-SYNC] FULLY_SYNCED for videoId=$videoId');
      } else {
        debugPrint(
          '[LIKE-SYNC] PRIMARY_COMMITTED_PARTIAL_SYNC indexOk=$indexOk authorCounterOk=$authorCounterOk notificationOk=$notificationOk',
        );
      }
    } finally {
      _pendingLikeLocks.remove(lockKey);
      debugPrint('[LIKE_TAP] PROCESSING_LOCK_RELEASED for $lockKey');
    }
  }

  /// Tăng lượt xem cho video (Watch Count)
  Future<void> incrementWatchCount({
    required String videoId,
    required String authorId,
  }) async {
    await _firestore
        .collection(AppConstants.videosCollection)
        .doc(videoId)
        .set({'watchCount': FieldValue.increment(1)}, SetOptions(merge: true));

    await _firestore
        .collection('video_summaries')
        .doc(videoId)
        .set({'watchCount': FieldValue.increment(1)}, SetOptions(merge: true));

    await _firestore
        .collection(AppConstants.profilesCollection)
        .doc(authorId)
        .collection('public_videos')
        .doc(videoId)
        .set({'watchCount': FieldValue.increment(1)}, SetOptions(merge: true));
  }

  /// Ghi nhận sở thích xem video thông qua phân tách hashtag hoặc tags trực tiếp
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

  /// Lấy danh sách tags người dùng quan tâm nhất
  Future<List<String>> getTopInterests(String currentUid, {int limit = 3}) async {
    if (currentUid.isEmpty) return [];

    final snapshot = await _firestore
        .collection(AppConstants.userInterestsCollection)
        .doc(currentUid)
        .collection('tags')
        .orderBy('count', descending: true)
        .limit(limit)
        .get();

    return snapshot.docs.map((doc) => doc.id).toList();
  }

  /// Đánh dấu video đã xem
  Future<void> markVideoAsWatched(String userId, String videoId) async {
    if (userId.isEmpty || videoId.isEmpty) return;

    await _firestore
        .collection(AppConstants.profilesCollection)
        .doc(userId)
        .collection('watched_videos')
        .doc(videoId)
        .set({
      'timestamp': DateTime.now().millisecondsSinceEpoch,
    });
  }

  /// Lấy danh sách ID video đã xem
  Future<List<String>> getWatchedVideoIds(String userId) async {
    if (userId.isEmpty) return [];

    final snapshot = await _firestore
        .collection(AppConstants.profilesCollection)
        .doc(userId)
        .collection('watched_videos')
        .limit(500)
        .get();

    return snapshot.docs.map((doc) => doc.id).toList();
  }

  /// Stream danh sách video đã thích của người dùng (tự động hợp nhất dữ liệu gốc và chỉ mục)
  Stream<List<VideoModel>> watchLikedVideos(String userId) async* {
    if (userId.isEmpty) {
      yield [];
      return;
    }

    debugPrint('[LIKED-LIST-01] Bắt đầu truy vấn liked_videos cho userId=$userId');

    Set<String> indexVideoIds = {};
    bool indexSuccess = false;

    try {
      final snapshots = _firestore
          .collection(AppConstants.profilesCollection)
          .doc(userId)
          .collection('liked_videos')
          .snapshots();

      await for (final snapshot in snapshots) {
        debugPrint('[LIKED-LIST-02] Kết quả truy vấn liked_videos: count=${snapshot.docs.length}');
        indexSuccess = true;
        final docs = snapshot.docs.toList();
        docs.sort((a, b) {
          final aTime = (a.data()['timestamp'] as num?)?.toInt() ?? 0;
          final bTime = (b.data()['timestamp'] as num?)?.toInt() ?? 0;
          return bTime.compareTo(aTime);
        });
        indexVideoIds = docs.map((d) => d.id).toSet();

        final mergedVideoIds = await _fetchAndMergeLegacyLikes(userId, indexVideoIds);
        final resultVideos = await _loadApprovedVideos(mergedVideoIds, userId);
        yield resultVideos;
      }
    } catch (e) {
      debugPrint('[LIKED-LIST-02] Lỗi FirebaseException khi đọc liked_videos: $e');
    }

    if (!indexSuccess) {
      debugPrint('[LIKED-LIST-03] Bắt đầu truy vấn Legacy likes theo UID=$userId');
      final legacyIds = await _fetchLegacyLikes(userId);
      final resultVideos = await _loadApprovedVideos(legacyIds, userId);
      yield resultVideos;
    }
  }

  Future<Set<String>> _fetchAndMergeLegacyLikes(String userId, Set<String> indexVideoIds) async {
    final merged = Set<String>.from(indexVideoIds);
    try {
      debugPrint('[LIKED-LIST-03] Bắt đầu truy vấn Legacy likes bổ sung theo UID=$userId');
      final legacyQuery = await _firestore
          .collection('likes')
          .where(userId, isEqualTo: true)
          .limit(50)
          .get();
      final legacyIds = legacyQuery.docs.map((d) => d.id).toSet();
      debugPrint('[LIKED-LIST-04] Số quan hệ Like legacy tìm được: ${legacyIds.length}');
      merged.addAll(legacyIds);
    } catch (e) {
      debugPrint('[LIKED-LIST-04] Lỗi truy vấn legacy likes: $e');
    }
    return merged;
  }

  Future<List<String>> _fetchLegacyLikes(String userId) async {
    try {
      final legacyQuery = await _firestore
          .collection('likes')
          .where(userId, isEqualTo: true)
          .limit(50)
          .get();
      final legacyIds = legacyQuery.docs.map((d) => d.id).toList();
      debugPrint('[LIKED-LIST-04] Số quan hệ Like legacy tìm được: ${legacyIds.length}');
      return legacyIds;
    } catch (e) {
      debugPrint('[LIKED-LIST-04] Lỗi khi đọc legacy likes: $e');
      return [];
    }
  }

  Future<List<VideoModel>> _loadApprovedVideos(Iterable<String> videoIds, String userId) async {
    final result = <VideoModel>[];
    int accessibleCount = 0;
    for (final videoId in videoIds) {
      if (videoId.isEmpty) continue;
      try {
        final likeDoc = await _firestore.collection('likes').doc(videoId).get();
        if (likeDoc.exists) {
          final isCurrentlyLiked = (likeDoc.data()?[userId] == true);
          if (!isCurrentlyLiked) {
            continue;
          }
        }

        final videoDoc = await _firestore
            .collection(AppConstants.videosCollection)
            .doc(videoId)
            .get();
        if (videoDoc.exists && videoDoc.data() != null) {
          accessibleCount++;
          final data = videoDoc.data()!;
          final isApproved = data['moderationStatus'] == 'approved';
          final status = (data['status'] as String?) ?? 'active';
          final isActive = status != 'hidden' && status != 'deleted';
          final isPublic = (data['isPublic'] as bool?) ?? true;

          if (isApproved && isActive && isPublic) {
            result.add(VideoModel.fromMap(data, videoDoc.id));
          }
        }
      } catch (e) {
        debugPrint('[LIKED-LIST-05] Lỗi đọc video $videoId: $e');
      }
    }
    debugPrint('[LIKED-LIST-05] Số video còn đủ quyền truy cập: $accessibleCount');
    debugPrint('[LIKED-LIST-06] Số video thực sự hiển thị: ${result.length}');
    return result;
  }

  /// Stream số lượng like và trạng thái like của người dùng hiện tại
  Stream<Map<String, dynamic>> watchLikesState(String videoId) {
    debugPrint('[LIKE-01] Stream watchLikesState for videoId=$videoId');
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

  /// Xóa video khỏi Firestore và các collection liên quan
  Future<void> deleteVideo({
    required String videoId,
    required String authorId,
  }) async {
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

  /// Theo dõi danh sách video quảng cáo từ Firestore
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

  /// Ghi nhận hành vi tương tác video ngắn lên máy chủ Colab RecSys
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
