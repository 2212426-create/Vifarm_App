import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:toptop_flutter/features/auth/providers/auth_provider.dart';
import 'package:toptop_flutter/features/profile/providers/profile_provider.dart';
import 'package:toptop_flutter/features/saved_techniques/repositories/saved_techniques_repository.dart';
import 'package:toptop_flutter/features/video_feed/models/video_model.dart';
import 'package:toptop_flutter/features/video_feed/providers/video_provider.dart';
import 'package:toptop_flutter/features/video_feed/widgets/video_action_bar.dart';
import 'marketplace_stabilization_test.dart' show TestBuyer;
import 'support/memory_firestore.dart';

void main() {
  testWidgets(
    'bookmark button accepts unsave intent while first save is pending',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      final gate = Completer<void>();
      final reading = Completer<void>();
      var blocked = false;
      final db = MemoryFirestore(
        {
          'videos/v': {
            'authorId': 'seller',
            'isPublic': true,
            'status': 'active',
            'moderationStatus': 'approved',
          },
        },
        beforeRead: (path) async {
          if (path == 'users/test-buyer/saved_techniques/v' && !blocked) {
            blocked = true;
            reading.complete();
            await gate.future;
          }
        },
      );
      final repo = SavedTechniquesRepository(
        firestore: db,
        currentUid: () => 'test-buyer',
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            currentUserProvider.overrideWithValue(TestBuyer()),
            currentUserProfileProvider.overrideWith((ref) async => null),
            userProfileStreamProvider.overrideWith(
              (ref, id) => Stream.value(null),
            ),
            relationshipStatusProvider.overrideWith(
              (ref, ids) => Stream.value(false),
            ),
            savedTechniquesRepositoryProvider.overrideWithValue(repo),
            isTechniqueSavedProvider.overrideWith(
              (ref, key) => Stream.value(false),
            ),
            videoLikesStateProvider.overrideWith(
              (ref, id) =>
                  Stream.value({'count': 0, 'users': <String, dynamic>{}}),
            ),
            videoCommentsCountProvider.overrideWith(
              (ref, id) => Stream.value(0),
            ),
          ],
          child: MaterialApp(
            home: Scaffold(
              body: Stack(
                children: [
                  VideoActionBar(
                    video: VideoModel(
                      videoId: 'v',
                      videoUri: '',
                      authorId: 'seller',
                      timestamp: 1,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(Icons.bookmark_border));
      await tester.pump();
      await reading.future;
      expect(find.byIcon(Icons.bookmark), findsOneWidget);
      await tester.tap(find.byIcon(Icons.bookmark));
      await tester.pump();
      expect(find.byIcon(Icons.bookmark_border), findsOneWidget);
      gate.complete();
      await tester.pumpAndSettle();
      expect(
        db.documents.containsKey('users/test-buyer/saved_techniques/v'),
        false,
      );
      expect(
        (await SharedPreferences.getInstance()).getBool(
          'saved_tech_test-buyer_v',
        ),
        false,
      );
      expect(tester.takeException(), isNull);
    },
  );
}
