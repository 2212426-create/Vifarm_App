import 'dart:async';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:toptop_flutter/features/auth/providers/auth_provider.dart';
import 'package:toptop_flutter/features/chat/providers/chat_provider.dart';
import 'package:toptop_flutter/features/chat/repositories/chat_repository.dart';
import 'package:toptop_flutter/shared/widgets/universal_share_bottom_sheet.dart';
import 'chat_delivery_retry_test.dart' show AckLostFirestore, DeliveryDb;

class ShareIdentity extends Fake implements User {
  @override
  final String uid;
  ShareIdentity(this.uid);
}

class ShareDeliveries extends Fake implements ChatRepository {
  final calls = <String>[];
  bool failB = false;
  Completer<void>? first;
  @override
  Future<void> sendVideoShare({
    required String senderId,
    required String receiverId,
    required String videoId,
    String? caption,
    bool isGroup = false,
    Map<String, dynamic>? videoMeta,
  }) async {
    calls.add(receiverId);
    if (calls.length == 1 && first != null) await first!.future;
    if (receiverId == 'B' && failB) {
      failB = false;
      throw StateError('isolated B rejection');
    }
  }
}

Future<ProviderContainer> mountShare(
  WidgetTester tester,
  ChatRepository repo,
  StateProvider<User?> identity, {
  ShareContentType contentType = ShareContentType.video,
}) async {
  tester.view.physicalSize = const Size(1000, 1200);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  final prior = WidgetController.hitTestWarningShouldBeFatal;
  WidgetController.hitTestWarningShouldBeFatal = true;
  addTearDown(() => WidgetController.hitTestWarningShouldBeFatal = prior);
  final container = ProviderContainer(
    overrides: [
      currentUserProvider.overrideWith((ref) => ref.watch(identity)),
      chatRepositoryProvider.overrideWithValue(repo),
      chatConversationsProvider.overrideWithValue(
        const AsyncData([
          {'chatId': 'A', 'title': 'Group A', 'isGroup': true, 'closed': false},
          {'chatId': 'B', 'title': 'Group B', 'isGroup': true, 'closed': false},
        ]),
      ),
    ],
  );
  final router = GoRouter(
    routes: [
      GoRoute(
        path: '/',
        builder: (context, _) => Scaffold(
          body: ElevatedButton(
            onPressed: () => UniversalShareBottomSheet.show(
              context,
              ShareContentModel(
                type: contentType,
                id: 'existing',
                title: 'Fixture',
                shareUrl: 'https://example.invalid/existing',
              ),
            ),
            child: const Text('Open'),
          ),
        ),
      ),
    ],
  );
  addTearDown(container.dispose);
  addTearDown(router.dispose);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp.router(routerConfig: router),
    ),
  );
  await tester.tap(find.text('Open'));
  await tester.pumpAndSettle();
  await tester.tap(find.text('Group A'));
  await tester.tap(find.text('Group B'));
  await tester.pump();
  await tester.ensureVisible(find.text('Gửi (2)'));
  return container;
}

void main() {
  for (final contentType in [
    ShareContentType.video,
    ShareContentType.product,
  ]) {
    testWidgets(
      'reopened ${contentType.name} share reuses lost-ACK group message without duplicate or stale preview',
      (tester) async {
        final db = AckLostFirestore({
          'videos/existing': {
            'isPublic': true,
            'status': 'active',
            'moderationStatus': 'approved',
            'authorId': 'bob',
          },
          for (final id in ['A', 'B'])
            'chats/$id': {
              'createdBy': 'alice',
              'memberIds': ['alice', 'bob'],
              'closed': false,
            },
        });
        var ids = 0;
        final repo = ChatRepository(
          firestore: db,
          database: DeliveryDb(),
          currentUid: () => 'alice',
          messageId: () => 'delivery${++ids}',
        );
        await mountShare(
          tester,
          repo,
          StateProvider<User?>((ref) => ShareIdentity('alice')),
          contentType: contentType,
        );
        await tester.tap(find.text('Gửi (2)'));
        await tester.pumpAndSettle();
        expect(db.documents.containsKey('chats/A/messages/delivery1'), true);
        db.documents['chats/A']!['lastMessage'] = 'Later preview';
        Navigator.of(
          tester.element(find.byType(UniversalShareBottomSheet)),
        ).pop();
        await tester.pumpAndSettle();
        await tester.tap(find.text('Open'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Group A'));
        await tester.tap(find.text('Group B'));
        await tester.pump();
        await tester.ensureVisible(find.text('Gửi (2)'));
        await tester.tap(find.text('Gửi (2)'));
        await tester.pumpAndSettle();
        expect(
          db.documents.keys.where((path) => path.contains('/messages/')),
          hasLength(2),
        );
        expect(ids, 2);
        expect(db.documents['chats/A']!['lastMessage'], 'Later preview');
        expect(tester.takeException(), isNull);
      },
    );
  }
  testWidgets(
    'partial share retry sends only recipients that have not acknowledged',
    (tester) async {
      final repo = ShareDeliveries()..failB = true;
      await mountShare(
        tester,
        repo,
        StateProvider<User?>((ref) => ShareIdentity('alice')),
      );
      await tester.tap(find.text('Gửi (2)'));
      await tester.pumpAndSettle();
      expect(repo.calls, ['A', 'B']);
      expect(find.text('Gửi (1)'), findsOneWidget);
      await tester.tap(find.text('Gửi (1)'));
      await tester.pumpAndSettle();
      expect(repo.calls, ['A', 'B', 'B']);
    },
  );
  testWidgets(
    'recipient selection cannot mutate the current share batch while awaiting ACK',
    (tester) async {
      final repo = ShareDeliveries()..first = Completer<void>();
      await mountShare(
        tester,
        repo,
        StateProvider<User?>((ref) => ShareIdentity('alice')),
      );
      await tester.tap(find.text('Gửi (2)'));
      await tester.pump();
      await tester.ensureVisible(find.text('Group B'));
      await tester.tap(find.text('Group B'));
      await tester.pump();
      repo.first!.complete();
      await tester.pumpAndSettle();
      expect(repo.calls, ['A', 'B']);
    },
  );
  testWidgets(
    'account switch stops remaining recipients after the current remote ACK',
    (tester) async {
      final repo = ShareDeliveries()..first = Completer<void>();
      final identity = StateProvider<User?>((ref) => ShareIdentity('alice'));
      final container = await mountShare(tester, repo, identity);
      await tester.tap(find.text('Gửi (2)'));
      await tester.pump();
      container.read(identity.notifier).state = ShareIdentity('bob');
      await tester.pump();
      repo.first!.complete();
      await tester.pumpAndSettle();
      expect(repo.calls, ['A']);
    },
  );
}
