import 'dart:async';

import '../../auth/models/profile_model.dart';
import '../constants/video_feed_constants.dart';
import '../models/video_model.dart';
import '../utils/video_media_url.dart';

class _CachedEntry<T> {
  final T value;
  final DateTime expiresAt;

  const _CachedEntry(this.value, this.expiresAt);

  bool get isExpired => DateTime.now().isAfter(expiresAt);
}

/// In-memory deduplicated cache for public video metadata and author profiles.
///
/// Guarantees:
/// 1. Deduplicates concurrent in-flight profile/metadata fetches for the same key.
/// 2. NEVER retains `pending_review`, `pending`, `rejected`, `copyright_restricted`,
///    or `isPublic == false` videos in the public cache.
/// 3. Immediately evicts videos and notifies listeners when public visibility is revoked.
class FeedMetadataCache {
  final Duration ttl;
  final void Function(String videoId)? onVideoRevoked;

  final Map<String, _CachedEntry<VideoModel>> _videos = {};
  final Map<String, _CachedEntry<ProfileModel?>> _profiles = {};
  final Map<String, Future<ProfileModel?>> _inFlightProfiles = {};
  final Map<String, _CachedEntry<List<String>>> _watchedIdsByUser = {};
  final Map<String, _CachedEntry<List<String>>> _topInterestsByUser = {};
  final Set<String> _revokedVideoIds = {};

  FeedMetadataCache({
    this.ttl = VideoFeedConstants.metadataCacheTtl,
    this.onVideoRevoked,
  });

  bool isRevoked(String videoId) => _revokedVideoIds.contains(videoId);

  VideoModel? getPublicVideo(String videoId) {
    if (_revokedVideoIds.contains(videoId)) return null;
    final entry = _videos[videoId];
    if (entry == null) return null;
    if (entry.isExpired) {
      _videos.remove(videoId);
      return null;
    }
    if (!VideoMediaUrl.isPubliclyPlayable(entry.value)) {
      evictVideo(videoId);
      return null;
    }
    return entry.value;
  }

  /// Stores a video in public cache ONLY if it is `approved` and `isPublic == true`.
  /// Otherwise immediately evicts and revokes it.
  bool cacheVideoIfPublic(VideoModel video) {
    if (!VideoMediaUrl.isPubliclyPlayable(video)) {
      evictVideo(video.videoId);
      return false;
    }
    _revokedVideoIds.remove(video.videoId);
    _videos[video.videoId] = _CachedEntry<VideoModel>(
      video,
      DateTime.now().add(ttl),
    );
    return true;
  }

  /// Filters and caches a list of videos, evicting any revoked items.
  List<VideoModel> filterAndCachePublicVideos(Iterable<VideoModel> videos) {
    final result = <VideoModel>[];
    for (final video in videos) {
      if (cacheVideoIfPublic(video)) {
        result.add(video);
      }
    }
    return result;
  }

  /// Immediately removes a video from public cache and notifies the controller pool.
  void evictVideo(String videoId) {
    if (videoId.isEmpty) return;
    _videos.remove(videoId);
    _revokedVideoIds.add(videoId);
    onVideoRevoked?.call(videoId);
  }

  /// Deduplicated author profile lookup with TTL caching.
  Future<ProfileModel?> getOrFetchProfile(
    String authorId,
    Future<ProfileModel?> Function(String authorId) fetcher,
  ) {
    if (authorId.isEmpty) return Future.value(null);

    final cached = _profiles[authorId];
    if (cached != null && !cached.isExpired) {
      return Future.value(cached.value);
    }
    if (cached != null && cached.isExpired) {
      _profiles.remove(authorId);
    }

    final existing = _inFlightProfiles[authorId];
    if (existing != null) {
      return existing;
    }

    final future = fetcher(authorId).then((profile) {
      _profiles[authorId] = _CachedEntry<ProfileModel?>(
        profile,
        DateTime.now().add(ttl),
      );
      return profile;
    }).whenComplete(() {
      _inFlightProfiles.remove(authorId);
    });

    _inFlightProfiles[authorId] = future;
    return future;
  }

  ProfileModel? getCachedProfile(String authorId) {
    final entry = _profiles[authorId];
    if (entry == null) return null;
    if (entry.isExpired) {
      _profiles.remove(authorId);
      return null;
    }
    return entry.value;
  }

  List<String>? getCachedWatchedIds(String userId) {
    final entry = _watchedIdsByUser[userId];
    if (entry == null) return null;
    if (entry.isExpired) {
      _watchedIdsByUser.remove(userId);
      return null;
    }
    return entry.value;
  }

  void cacheWatchedIds(String userId, List<String> ids) {
    _watchedIdsByUser[userId] = _CachedEntry<List<String>>(
      List<String>.unmodifiable(ids),
      DateTime.now().add(VideoFeedConstants.userContextCacheTtl),
    );
  }

  void appendWatchedId(String userId, String videoId) {
    final existing = getCachedWatchedIds(userId);
    if (existing == null) return;
    if (existing.contains(videoId)) return;
    cacheWatchedIds(userId, [...existing, videoId]);
  }

  List<String>? getCachedTopInterests(String userId) {
    final entry = _topInterestsByUser[userId];
    if (entry == null) return null;
    if (entry.isExpired) {
      _topInterestsByUser.remove(userId);
      return null;
    }
    return entry.value;
  }

  void cacheTopInterests(String userId, List<String> tags) {
    _topInterestsByUser[userId] = _CachedEntry<List<String>>(
      List<String>.unmodifiable(tags),
      DateTime.now().add(VideoFeedConstants.userContextCacheTtl),
    );
  }

  void clearAll() {
    _videos.clear();
    _profiles.clear();
    _inFlightProfiles.clear();
    _watchedIdsByUser.clear();
    _topInterestsByUser.clear();
    _revokedVideoIds.clear();
  }
}
