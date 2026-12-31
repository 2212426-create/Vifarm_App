import 'package:flutter_test/flutter_test.dart';
import 'package:toptop_flutter/features/near_me/services/nearby_distance.dart';
import 'package:toptop_flutter/features/chat/models/notification_model.dart';
import 'package:toptop_flutter/features/video_feed/models/video_model.dart';
import 'package:toptop_flutter/features/video_feed/utils/video_media_url.dart';

void main() {
  test(
    'nearby radius uses real coordinates and excludes missing or invalid values',
    () {
      expect(distanceKm(10.8, 106.6, null, 106.6), isNull);
      expect(distanceKm(10.8, 106.6, 95, 106.6), isNull);
      expect(distanceKm(10.8, 106.6, double.nan, 106.6), isNull);
      expect(distanceKm(10.8, 106.6, 10.8, 106.6), 0);
      final near = distanceKm(10.8, 106.6, 10.81, 106.61)!;
      final far = distanceKm(10.8, 106.6, 11.8, 107.6)!;
      expect(near, lessThan(10));
      expect(far, greaterThan(50));
    },
  );
  test(
    'notification read state is server-owned and legacy unread remains visible',
    () {
      final legacy = NotificationModel.fromMap({'action': '2', 'timestamp': 1});
      final read = NotificationModel.fromMap({
        'action': '2',
        'timestamp': 1,
        'isRead': true,
      });
      expect(legacy.isRead, false);
      expect(read.isRead, true);
      expect(read.copyWith().isRead, true);
    },
  );
  test('optimized media cannot bypass active public approved status', () {
    final v = VideoModel(
      videoId: 'v',
      authorId: 'u',
      videoUri: 'https://example.invalid/video.mp4',
      timestamp: 1,
      moderationStatus: 'approved',
    );
    expect(VideoMediaUrl.resolvePlaybackUrl(v), isNotEmpty);
    expect(
      VideoMediaUrl.resolvePlaybackUrl(v.copyWith(isPublic: false)),
      isEmpty,
    );
    expect(
      VideoMediaUrl.resolvePlaybackUrl(
        v.copyWith(moderationStatus: 'pending_review'),
      ),
      isEmpty,
    );
    final deleted = VideoModel.fromMap({...v.toMap(), 'status': 'deleted'});
    expect(VideoMediaUrl.resolvePlaybackUrl(deleted), isEmpty);
  });
}
