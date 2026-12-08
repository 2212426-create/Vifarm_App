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
