import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import '../../helpers/evidence_capture.dart';
import 'package:toptop_flutter/features/video_feed/layouts/video_feed_screen.dart';
import 'package:toptop_flutter/features/video_feed/models/feed_item.dart';
import 'package:toptop_flutter/features/video_feed/providers/video_provider.dart';

void main() {
  testWidgets(
    'VideoFeedScreen empty state is vertically centered below top header without overlap',
    (tester) async {
      final evidenceKey = GlobalKey();
      await loadEvidenceFonts(tester);
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 3.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            isLocalDemoModeProvider.overrideWithValue(true),
            homeFeedProvider.overrideWithValue(
              const AsyncValue<List<FeedItem>>.data([]),
            ),
          ],
          child: MaterialApp(
            home: RepaintBoundary(
              key: evidenceKey,
              child: const Scaffold(body: VideoFeedScreen()),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final emptyTextFinder = find.text(
        'Chưa có video công khai đã được kiểm duyệt.',
      );
      final tabFinder = find.text('Dành cho bạn');
      final refreshFinder = find.text('Làm mới feed');
      final myVideosFinder = find.text('Video của tôi');

      expect(emptyTextFinder, findsOneWidget);
      expect(tabFinder, findsOneWidget);
      expect(refreshFinder, findsOneWidget);
      expect(myVideosFinder, findsOneWidget);

      final emptyRect = tester.getRect(emptyTextFinder);
      final headerRect = tester.getRect(tabFinder);
      final refreshRect = tester.getRect(refreshFinder);

      expect(headerRect.top, lessThan(60.0));
      expect(emptyRect.top, greaterThan(headerRect.bottom + 120.0));
      expect(refreshRect.top, greaterThan(emptyRect.bottom));
      expect(tester.takeException(), isNull);
      await captureEvidence(
        tester,
        evidenceKey,
        'flutter-feed-empty-widget.png',
      );
    },
  );
}
