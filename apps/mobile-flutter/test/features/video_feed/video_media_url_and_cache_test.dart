import 'package:flutter_test/flutter_test.dart';
import 'package:toptop_flutter/features/auth/models/profile_model.dart';
import 'package:toptop_flutter/features/video_feed/models/video_model.dart';
import 'package:toptop_flutter/features/video_feed/services/feed_metadata_cache.dart';
import 'package:toptop_flutter/features/video_feed/utils/video_media_url.dart';

void main() {
  group('VideoMediaUrl WP7 tests', () {
    test('prefers explicit playbackUrl & thumbnailUrl for public approved videos', () {
      final video = VideoModel(
        videoId: 'v1',
        videoUri: 'https://res.cloudinary.com/dbxinpidm/video/upload/v123/raw.mp4',
        playbackUrl:
            'https://res.cloudinary.com/dbxinpidm/video/upload/f_mp4,vc_h264,q_auto:good,br_1500k,h_720,c_limit/v123/raw.mp4',
        thumbnailUrl:
            'https://res.cloudinary.com/dbxinpidm/video/upload/so_0,f_jpg,q_auto:good,w_480,c_limit/v123/raw.jpg',
        authorId: 'a1',
        moderationStatus: 'approved',
        isPublic: true,
        timestamp: 1700000000000,
      );

      expect(VideoMediaUrl.resolvePlaybackUrl(video), video.playbackUrl);
      expect(VideoMediaUrl.resolveThumbnailUrl(video), video.thumbnailUrl);
      expect(
        VideoMediaUrl.resolvePlaybackUrl(video, dataSaver: true),
        contains('br_800k,h_480'),
      );
    });

    test('derives safe Cloudinary URLs for legacy Cloudinary videos and preserves non-Cloudinary URLs', () {
      final legacyCloudinary = VideoModel(
        videoId: 'v_cloud',
        videoUri: 'https://res.cloudinary.com/dbxinpidm/video/upload/v999/folder/clip.mov',
        authorId: 'a1',
        moderationStatus: 'approved',
        isPublic: true,
        timestamp: 1700000000000,
      );

      expect(
        VideoMediaUrl.resolvePlaybackUrl(legacyCloudinary),
        'https://res.cloudinary.com/dbxinpidm/video/upload/f_mp4,vc_h264,q_auto:good,br_1500k,h_720,c_limit/v999/folder/clip.mp4',
      );
      expect(
        VideoMediaUrl.resolveThumbnailUrl(legacyCloudinary),
        'https://res.cloudinary.com/dbxinpidm/video/upload/so_0,f_jpg,q_auto:good,w_480,c_limit/v999/folder/clip.jpg',
      );

      final nonCloudinary = VideoModel(
        videoId: 'v_mixkit',
        videoUri: 'https://assets.mixkit.co/videos/preview/mixkit-tree-123.mp4',
        authorId: 'a2',
        moderationStatus: 'approved',
        isPublic: true,
        timestamp: 1700000000000,
      );

      expect(
        VideoMediaUrl.resolvePlaybackUrl(nonCloudinary),
        'https://assets.mixkit.co/videos/preview/mixkit-tree-123.mp4',
      );
      expect(VideoMediaUrl.resolveThumbnailUrl(nonCloudinary), '');
    });

    test('never returns playback or thumbnail URL for pending_review or copyright_restricted videos', () {
      for (final status in ['pending_review', 'pending', 'rejected', 'copyright_restricted']) {
        final blocked = VideoModel(
          videoId: 'v_$status',
          videoUri: 'https://res.cloudinary.com/dbxinpidm/video/upload/v1/secret.mp4',
          playbackUrl: 'https://res.cloudinary.com/dbxinpidm/video/upload/f_mp4/v1/secret.mp4',
          thumbnailUrl: 'https://res.cloudinary.com/dbxinpidm/video/upload/so_0/v1/secret.jpg',
          authorId: 'a1',
          moderationStatus: status,
          isPublic: status == 'approved',
          timestamp: 1700000000000,
        );

        expect(VideoMediaUrl.isPubliclyPlayable(blocked), isFalse);
        expect(VideoMediaUrl.resolvePlaybackUrl(blocked), '');
        expect(VideoMediaUrl.resolveThumbnailUrl(blocked), '');
      }

      final privateApproved = VideoModel(
        videoId: 'v_private',
        videoUri: 'https://res.cloudinary.com/dbxinpidm/video/upload/v1/private.mp4',
        authorId: 'a1',
        moderationStatus: 'approved',
        isPublic: false,
        timestamp: 1700000000000,
      );
      expect(VideoMediaUrl.isPubliclyPlayable(privateApproved), isFalse);
      expect(VideoMediaUrl.resolvePlaybackUrl(privateApproved), '');
    });
  });

  group('FeedMetadataCache WP9 tests', () {
    test('never caches pending_review or copyright_restricted videos and triggers eviction callback', () {
      final evictedIds = <String>[];
      final cache = FeedMetadataCache(onVideoRevoked: evictedIds.add);

      final approved = VideoModel(
        videoId: 'v_1',
        videoUri: 'https://example.com/1.mp4',
        authorId: 'u1',
        moderationStatus: 'approved',
        isPublic: true,
        timestamp: 1,
      );
      expect(cache.cacheVideoIfPublic(approved), isTrue);
      expect(cache.getPublicVideo('v_1'), isNotNull);

      final restricted = approved.copyWith(
        moderationStatus: 'copyright_restricted',
        isPublic: false,
      );
      expect(cache.cacheVideoIfPublic(restricted), isFalse);
      expect(cache.getPublicVideo('v_1'), isNull);
      expect(cache.isRevoked('v_1'), isTrue);
      expect(evictedIds, ['v_1']);

      final pending = VideoModel(
        videoId: 'v_pending',
        videoUri: 'https://example.com/p.mp4',
        authorId: 'u2',
        moderationStatus: 'pending_review',
        isPublic: false,
        timestamp: 2,
      );
      expect(cache.cacheVideoIfPublic(pending), isFalse);
      expect(cache.getPublicVideo('v_pending'), isNull);
    });

    test('deduplicates concurrent author profile fetches and serves TTL cache', () async {
      final cache = FeedMetadataCache();
      var fetchCalls = 0;

      Future<ProfileModel?> slowFetch(String uid) async {
        fetchCalls++;
        await Future<void>.delayed(const Duration(milliseconds: 20));
        return ProfileModel(
          userId: uid,
          username: 'farmer_$uid',
          fullname: 'Farmer $uid',
        );
      }

      // Two concurrent calls (e.g. VideoOverlay + VideoActionBar) -> 1 fetch
      final results = await Future.wait([
        cache.getOrFetchProfile('u_abc', slowFetch),
        cache.getOrFetchProfile('u_abc', slowFetch),
      ]);
      expect(fetchCalls, 1);
      expect(results[0]?.username, 'farmer_u_abc');
      expect(results[1]?.username, 'farmer_u_abc');

      // Subsequent cached call -> still 1 fetch
      final cached = await cache.getOrFetchProfile('u_abc', slowFetch);
      expect(fetchCalls, 1);
      expect(cached?.username, 'farmer_u_abc');
    });
  });
}
