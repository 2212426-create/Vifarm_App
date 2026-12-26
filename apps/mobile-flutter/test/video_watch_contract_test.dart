import 'dart:async';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:toptop_flutter/features/video_feed/repositories/video_repository.dart';
import 'package:toptop_flutter/features/video_feed/services/recsys_service.dart';
import 'follow_system_hotfix_test.dart' show NoRtdb;
import 'support/memory_firestore.dart';

void main() {
  test(
    'campaign view and click carry the atomic event proof required by existing Rules',
    () async {
      final db = MemoryFirestore({
        'videos/v': {
          'authorId': 'seller',
          'isPublic': true,
          'status': 'active',
          'moderationStatus': 'approved',
        },
        'campaign_analytics/v': {
          'videoId': 'v',
          'campaign': 'dalat',
          'views': 2,
          'clicks': 1,
        },
      });
      final repo = VideoRepository(
        firestore: db,
        database: NoRtdb(),
        currentUid: () => 'buyer',
      );
      await repo.recordCampaignView('v');
      var counter = db.documents['campaign_analytics/v']!;
      expect(counter['views'], 3);
      expect(counter['clicks'], 1);
      final viewId = counter['lastEventId'];
      expect(viewId, isA<String>());
      final view = db.documents['campaign_analytics/v/events/$viewId']!;
      expect(view['userId'], 'buyer');
      expect(view['action'], 'view');
      expect(view['videoId'], 'v');
      expect(view['createdAt'], isNotNull);
      await repo.recordCampaignClick('v');
      counter = db.documents['campaign_analytics/v']!;
      expect(counter['views'], 3);
      expect(counter['clicks'], 2);
      expect(
        db.documents['campaign_analytics/v/events/${counter['lastEventId']}']!['action'],
        'click',
      );
    },
  );
  test(
    'old-session watch writes stop after a transaction read or before direct dispatch',
    () async {
      String? actor = 'buyer';
      final db = MemoryFirestore(
        {
          'videos/v': {'watchCount': 2},
        },
        beforeRead: (_) async {
          actor = 'other';
        },
      );
      final repo = VideoRepository(
        firestore: db,
        database: NoRtdb(),
        currentUid: () => actor,
      );
      await repo.incrementWatchCount(videoId: 'v', authorId: 'seller');
      await repo.markVideoAsWatched('buyer', 'v');
      await repo.recordInterest(tags: ['farm'], currentUid: 'buyer');
      expect(db.documents.keys, ['videos/v']);
      expect(db.documents['videos/v']!['watchCount'], 2);
    },
  );
  test(
    'interaction cannot pair an old user ID with a new token after async resolution',
    () async {
      var current = true, posts = 0;
      final token = Completer<String?>();
      final requested = Completer<void>();
      final client = MockClient((request) async {
        if (request.url.path == '/health') {
          return http.Response('{"status":"ok"}', 200);
        }
        if (request.method == 'POST') posts++;
        return http.Response('{}', 200);
      });
      final service = RecSysService(
        client: client,
        configuredApiUrl: 'http://127.0.0.1:8098',
        idTokenProvider: () {
          requested.complete();
          return token.future;
        },
      );
      service.logInteraction(
        userId: 'buyer',
        videoId: 'v',
        playTimeMs: 4000,
        isLike: false,
        isSessionCurrent: () => current,
      );
      await requested.future.timeout(const Duration(seconds: 3));
      current = false;
      token.complete('new-account-token');
      await Future<void>.delayed(Duration.zero);
      expect(posts, 0);
      client.close();
    },
  );
}
