import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:toptop_flutter/features/chat/models/chat_message_model.dart';
import 'package:toptop_flutter/features/chat/widgets/chat_bubble.dart';

void main() {
  for (final text in [
    '[APPEAL:r_1]',
    'Thông báo: nhấn vào đây [APPEAL:r_1]',
    '[APPEAL:]',
    '[APPEAL:r] trailing',
  ]) {
    testWidgets('legacy appeal text is safe: $text', (tester) async {
      final router = GoRouter(
        initialLocation: '/chat',
        routes: [
          GoRoute(
            path: '/chat',
            builder: (_, __) => Scaffold(
              body: ChatBubble(
                message: ChatMessageModel(
                  senderId: 'sender',
                  receiverId: 'owner',
                  message: text,
                  timestamp: 1,
                ),
                isMe: false,
                otherUserAvatar: '',
                currentUid: 'owner',
              ),
            ),
          ),
          GoRoute(
            path: '/my-copyright-videos',
            builder: (_, __) =>
                const Scaffold(body: Text('Owner copyright flow')),
          ),
        ],
      );
      addTearDown(router.dispose);
      await tester.pumpWidget(MaterialApp.router(routerConfig: router));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      final link = find.text('Quản lý video và khiếu nại');
      if (text.endsWith('[APPEAL:r_1]')) {
        expect(link, findsOneWidget);
        await tester.tap(link);
        await tester.pumpAndSettle();
        expect(find.text('Owner copyright flow'), findsOneWidget);
      } else {
        expect(link, findsNothing);
        expect(find.text(text), findsOneWidget);
      }
    });
  }
}
