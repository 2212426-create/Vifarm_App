import 'dart:async';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:toptop_flutter/features/video_feed/models/ad_model.dart';
import 'package:toptop_flutter/features/video_feed/models/feed_item.dart';
import 'package:toptop_flutter/features/video_feed/models/video_model.dart';
import 'package:toptop_flutter/features/video_feed/providers/paged_video_feed.dart';
import 'package:toptop_flutter/features/video_feed/providers/video_provider.dart';
import 'package:toptop_flutter/features/video_feed/repositories/video_repository.dart';
import 'support/memory_firestore.dart';
import 'video_feed_permission_test.dart' show UnusedRtdb;

Map<String, dynamic> creative({
  int? start,
  int? end,
  String status = 'active',
}) => {
  'status': status,
  'videoUrl': 'https://media.example/ad.webm',
  'targetUrl': 'https://example.com/',
  'advertiserName': 'Fixture',
  'startDate': start ?? DateTime.now().millisecondsSinceEpoch - 1000,
  'endDate': end ?? DateTime.now().millisecondsSinceEpoch + 60000,
};

class StaticFeed extends PagedVideoFeed {
  StaticFeed(this.rows);
  final List<VideoModel> rows;
  @override
  Future<List<VideoModel>> build() async => rows;
}

Future<void> flush() async {
  await Future<void>.delayed(const Duration(milliseconds: 15));
}

void main() {
  test('legacy nonempty aliases match Admin display and trim URL input', () {
    final ad=AdModel.fromMap({...creative(),'videoUrl':'','videoUri':' https://media.example/legacy.webm ',
      'advertiserName':'','sponsorName':'Legacy farm','thumbnail':'','thumbnailUri':'https://media.example/cover.png'},'legacy');
    expect(ad.videoUri,'https://media.example/legacy.webm');
    expect(ad.sponsorName,'Legacy farm');
    expect(ad.thumbnail,'https://media.example/cover.png');
    expect(ad.isEligibleAt(DateTime.now().millisecondsSinceEpoch),isTrue);
  });
  test(
    'eligibility uses status, exclusive expiry, HTTPS media and CTA, not budget or priority',
    () {
      for (final entry in [
        (
          'active',
          100,
          200,
          'https://media.example/a',
          'https://example.com',
          true,
        ),
        (
          'paused',
          100,
          200,
          'https://media.example/a',
          'https://example.com',
          false,
        ),
        (
          'pending',
          100,
          200,
          'https://media.example/a',
          'https://example.com',
          false,
        ),
        (
          'expired',
          100,
          200,
          'https://media.example/a',
          'https://example.com',
          false,
        ),
        (
          'active',
          151,
          200,
          'https://media.example/a',
          'https://example.com',
          false,
        ),
        (
          'active',
          100,
          150,
          'https://media.example/a',
          'https://example.com',
          false,
        ),
        ('active', 100, 200, '', 'https://example.com', false),
        (
          'active',
          100,
          200,
          'http://media.example/a',
          'https://example.com',
          false,
        ),
        (
          'active',
          100,
          200,
          'https://media.example/a',
          'javascript:alert(1)',
          false,
        ),
      ]) {
        final map = {
          ...creative(start: entry.$2, end: entry.$3, status: entry.$1),
          'videoUrl': entry.$4,
          'targetUrl': entry.$5,
          'budget': 0,
          'priority': 999,
        };
        expect(
          AdModel.fromMap(map, 'a').isEligibleAt(150),
          entry.$6,
          reason: entry.toString(),
        );
      }
    },
  );
  test(
    'a malformed creative is isolated; pause/new ad/media changes update without refresh',
    () async {
      final changes = StreamController<void>.broadcast();
      final db = MemoryFirestore({
        'ads/a': creative(),
        'ads/bad': {...creative(), 'videoUrl': 42},
      }, queryChanges: changes.stream);
      final repo = VideoRepository(
        firestore: db,
        database: UnusedRtdb(),
        currentUid: () => null,
      );
      final received = <List<AdModel>>[];
      final errors = <Object>[];
      final sub = repo.watchAds().listen(received.add, onError: errors.add);
      try {
        await flush();
        expect(received.last.map((a) => a.adId), ['a']);
        expect(errors, isEmpty);
        db.documents['ads/a']!['status'] = 'paused';
        changes.add(null);
        await flush();
        expect(received.last, isEmpty);
        db.documents['ads/new'] = creative();
        changes.add(null);
        await flush();
        expect(received.last.single.adId, 'new');
        db.documents['ads/new']!['videoUrl'] =
            'https://media.example/replaced.webm';
        changes.add(null);
        await flush();
        expect(
          received.last.single.videoUri,
          'https://media.example/replaced.webm',
        );
      } finally {
        await sub.cancel();
        await changes.close();
      }
    },
  );
  test(
    'server-unconfirmed cached ads are removed until a fresh snapshot arrives',
    () async {
      final changes = StreamController<void>.broadcast();
      final db = MemoryFirestore({
        'ads/a': creative(),
      }, queryChanges: changes.stream);
      final repo = VideoRepository(firestore: db, database: UnusedRtdb());
      final received = <List<AdModel>>[];
      final sub = repo.watchAds().listen(received.add);
      try {
        await flush();
        expect(received.last, hasLength(1));
        db.fromCache = true;
        changes.add(null);
        await flush();
        expect(received.last, isEmpty);
        db.fromCache = false;
        changes.add(null);
        await flush();
        expect(received.last, hasLength(1));
      } finally {
        await sub.cancel();
        await changes.close();
      }
    },
  );
  test(
    'start and end boundaries update a quiet snapshot without an Admin write',
    () async {
      final at = DateTime.now().millisecondsSinceEpoch;
      final db = MemoryFirestore({
        'ads/a': creative(start: at + 150, end: at + 450),
      });
      final repo = VideoRepository(firestore: db, database: UnusedRtdb());
      final events = <List<AdModel>>[];
      final sub = repo.watchAds().listen(events.add);
      try {
        await Future<void>.delayed(const Duration(milliseconds: 600));
        expect(events.first, isEmpty);
        expect(events.any((e) => e.isNotEmpty), isTrue);
        expect(events.last, isEmpty);
      } finally {
        await sub.cancel();
      }
    },
  );
  test(
    'all three home tabs insert after each five videos, round robin, preserving ordinary order',
    () async {
      final rows = List.generate(
        12,
        (i) => VideoModel(
          videoId: 'v$i',
          videoUri: 'https://media.example/$i',
          authorId: 'author',
          timestamp: i,
        ),
      );
      final ads = [
        AdModel.fromMap(creative(), 'a'),
        AdModel.fromMap(creative(), 'b'),
      ];
      final source = StreamController<List<AdModel>>();
      final c = ProviderContainer(
        overrides: [
          videoFeedProvider.overrideWith(() => StaticFeed(rows)),
          lamDongVideoFeedProvider.overrideWith(() => StaticFeed(rows)),
          followingVideoFeedProvider.overrideWith((ref) async => rows),
          adsStreamProvider.overrideWith((ref) => source.stream),
        ],
      );
      final listener = c.listen(homeFeedProvider, (_, _) {});
      try {
        source.add(ads);
        await flush();
        for (final tab in HomeTab.values) {
          c.read(homeTabProvider.notifier).state = tab;
          await flush();
          final feed = c.read(homeFeedProvider).requireValue;
          expect(
            feed.whereType<VideoItem>().map((i) => i.id),
            rows.map((i) => i.videoId),
          );
          expect(feed[5].id, 'a');
          expect(feed[11].id, 'b');
          expect(feed.length, 14);
        }
        source.addError(StateError('isolated ad permission failure'));
        await flush();
        expect(
          c.read(homeFeedProvider).requireValue.whereType<AdItem>(),
          isEmpty,
        );
        expect(c.read(homeFeedProvider).requireValue.length, 12);
      } finally {
        listener.close();
        c.dispose();
        await source.close();
      }
    },
  );
}
