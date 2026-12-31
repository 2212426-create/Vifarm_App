import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:toptop_flutter/core/providers/firebase_providers.dart';
import 'package:toptop_flutter/core/services/application_api.dart';
import 'package:toptop_flutter/features/auth/models/profile_model.dart';
import 'package:toptop_flutter/features/chat/layouts/chat_screen.dart';
import 'package:toptop_flutter/features/chat/providers/chat_provider.dart';
import 'package:toptop_flutter/features/chat/repositories/chat_repository.dart';
import 'store_api_errors_test.dart' show ApiUser;

class ScreenChatRepository extends Fake implements ChatRepository {
  final sent = <String>[];
  @override
  String getRoomId(String first, String second) =>
      ([first, second]..sort()).join('_');
  @override
  Future<void> setTyping({
    required String roomId,
    required String userId,
    required bool isTyping,
  }) async {}
  @override
  Future<void> markMessagesAsSeen({
    required String roomId,
    required String viewerId,
    required String otherUserId,
  }) async {}
  @override
  Future<void> sendMessage({
    required String senderId,
    required String receiverId,
    required String message,
    String type = 'text',
    Map<String, dynamic>? metadata,
  }) async {
    sent.add('$senderId/$receiverId/$message');
  }
}

void main() {
  testWidgets(
    'Chat error hides internal exception, retries history and keeps send on the authenticated conversation',
    (tester) async {
      final repo = ScreenChatRepository();
      var subscriptions = 0;
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authStateProvider.overrideWith(
              (ref) => Stream.value(ApiUser('buyer')),
            ),
            chatRepositoryProvider.overrideWithValue(repo),
            chatMessagesProvider.overrideWith((ref, room) {
              if (room.isEmpty) return Stream.value([]);
              subscriptions++;
              return subscriptions == 1
                  ? Stream.error(
                      ApplicationApiException(
                        statusCode: 409,
                        code: 'legacy-membership',
                        path: '/v1/chat/session',
                      ),
                    )
                  : Stream.value([]);
            }),
            typingStatusProvider.overrideWith(
              (ref, key) => Stream.value(false),
            ),
            userOnlineStatusProvider.overrideWith(
              (ref, uid) => Stream.value(false),
            ),
            chatConnectionProvider.overrideWith((ref) => Stream.value(true)),
            chatProfileProvider.overrideWith(
              (ref, uid) =>
                  Stream.value(ProfileModel(userId: uid, username: 'Peer')),
            ),
          ],
          child: const MaterialApp(home: ChatScreen(receiverId: 'peer')),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('Bad state'), findsNothing);
      expect(find.textContaining('Hội thoại cũ cần xác minh'), findsOneWidget);
      expect(find.text('Xem cách cấu hình'), findsNothing);
      await tester.tap(find.text('Thử lại'));
      await tester.pumpAndSettle();
      expect(subscriptions, 2);
      expect(find.textContaining('Hãy gửi tin nhắn'), findsOneWidget);
      await tester.enterText(find.byType(TextField), 'message');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(repo.sent, ['buyer/peer/message']);
      await tester.pumpWidget(const SizedBox.shrink());
      expect(tester.takeException(), isNull);
    },
  );
  for (final failedSource in ['direct', 'group']) {
    test(
      '$failedSource failure is visible while the other source has no data',
      () async {
        final failure = StateError('permission-denied');
        final pending = StreamController<List<Map<String, dynamic>>>();
        final container = ProviderContainer(
          overrides: [
            directChatsProvider.overrideWith(
              (ref) => failedSource == 'direct'
                  ? Stream.error(failure)
                  : pending.stream,
            ),
            groupChatsProvider.overrideWith(
              (ref) => failedSource == 'group'
                  ? Stream.error(failure)
                  : pending.stream,
            ),
          ],
        );
        final subscription = container.listen(
          chatConversationsProvider,
          (_, _) {},
        );
        await Future<void>.delayed(Duration.zero);
        expect(container.read(chatConversationsProvider).error, same(failure));
        subscription.close();
        container.dispose();
        await pending.close();
      },
    );
  }
}
