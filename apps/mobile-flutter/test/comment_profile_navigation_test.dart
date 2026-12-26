import 'package:toptop_flutter/features/comments/repositories/comment_repository.dart';
import 'support/memory_firestore.dart';
import 'follow_system_hotfix_test.dart' show NoRtdb;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:toptop_flutter/features/auth/models/profile_model.dart';
import 'package:toptop_flutter/features/auth/providers/auth_provider.dart';
import 'package:toptop_flutter/features/comments/models/comment_model.dart';
import 'package:toptop_flutter/features/comments/providers/comment_provider.dart';
import 'package:toptop_flutter/features/comments/widgets/comment_tile.dart';
import 'package:toptop_flutter/features/profile/providers/profile_provider.dart';

void main() {
  Map<String, dynamic> editableComment() => {
    'authorId': 'owner',
    'videoId': 'v',
    'content': 'Original',
    'totalLikes': 2,
    'totalReplies': 1,
    'parentId': 'parent',
    'replyIds': ['r'],
  };
  test(
    'author comment edit changes content only and acknowledged retry is idempotent',
    () async {
      final original = editableComment();
      final db = MemoryFirestore({
        'comments/c': Map<String, dynamic>.from(original),
      });
      final repo = CommentRepository(
        firestore: db,
        database: NoRtdb(),
        currentUid: () => 'owner',
      );
      await repo.editComment(
        commentId: 'c',
        videoId: 'v',
        expectedContent: 'Original',
        content: ' Updated ',
      );
      expect(db.documents['comments/c'], {...original, 'content': 'Updated'});
      await repo.editComment(
        commentId: 'c',
        videoId: 'v',
        expectedContent: 'Original',
        content: 'Updated',
      );
      expect(db.documents['comments/c'], {...original, 'content': 'Updated'});
    },
  );
  test(
    'comment edit refuses wrong author, stale content, deleted record and invalid content',
    () async {
      for (final scenario in [
        'actor',
        'stale',
        'deleted',
        'empty',
        'long',
        'video',
      ]) {
        final data = editableComment();
        if (scenario == 'stale') data['content'] = 'Newer edit';
        if (scenario == 'deleted') data['isDeleted'] = true;
        final db = MemoryFirestore({'comments/c': data});
        final repo = CommentRepository(
          firestore: db,
          database: NoRtdb(),
          currentUid: () => scenario == 'actor' ? 'other' : 'owner',
        );
        await expectLater(
          repo.editComment(
            commentId: 'c',
            videoId: scenario == 'video' ? 'other' : 'v',
            expectedContent: 'Original',
            content: scenario == 'empty'
                ? '   '
                : scenario == 'long'
                ? 'x' * 4001
                : 'Updated',
          ),
          throwsStateError,
        );
        expect(db.commits, 0);
      }
    },
  );

  for (final reply in [false, true]) {
    testWidgets(
      'Comment ${reply ? 'reply' : 'parent'} name/avatar push exact UID and preserve sheet draft on Back',
      (tester) async {
        final draft = TextEditingController();
        addTearDown(draft.dispose);
        final router = GoRouter(
          initialLocation: '/video/original',
          routes: [
            GoRoute(
              path: '/video/:id',
              builder: (context, state) => Scaffold(
                body: Column(
                  children: [
                    TextField(controller: draft),
                    CommentTile(
                      comment: CommentModel(
                        commentId: 'comment-id',
                        videoId: 'original',
                        authorId: 'author-uid',
                        content: 'Kỹ thuật',
                        parentId: reply ? 'parent' : '',
                      ),
                      onReplyTap: () {},
                      onExpandTap: () {},
                      onCollapseTap: () {},
                    ),
                  ],
                ),
              ),
            ),
            GoRoute(
              path: '/user/:userId',
              builder: (context, state) => Scaffold(
                appBar: AppBar(),
                body: Text('Profile ${state.pathParameters['userId']}'),
              ),
            ),
          ],
        );
        addTearDown(router.dispose);
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              currentUserProvider.overrideWithValue(null),
              userProfileStreamProvider.overrideWith(
                (ref, uid) => Stream.value(
                  ProfileModel(userId: uid, username: 'Tác giả'),
                ),
              ),
              commentLikesStateProvider.overrideWith(
                (ref, id) =>
                    Stream.value({'users': <String, dynamic>{}, 'count': 0}),
              ),
            ],
            child: MaterialApp.router(routerConfig: router),
          ),
        );
        await tester.pumpAndSettle();
        await tester.enterText(find.byType(TextField), 'Bình luận chưa gửi');
        await tester.tap(find.text('Tác giả'));
        await tester.pumpAndSettle();
        expect(find.text('Profile author-uid'), findsOneWidget);
        router.pop();
        await tester.pumpAndSettle();
        expect(find.text('Bình luận chưa gửi'), findsOneWidget);
        // The avatar and username use the same UID-based navigation callback.
        await tester.tap(find.byIcon(Icons.person).first);
        await tester.pumpAndSettle();
        expect(find.text('Profile author-uid'), findsOneWidget);
        router.pop();
        await tester.pumpAndSettle();
        expect(find.text('Bình luận chưa gửi'), findsOneWidget);
      },
    );
  }
}
