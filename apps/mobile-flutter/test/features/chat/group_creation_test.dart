import 'package:toptop_flutter/features/chat/layouts/group_chat_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:toptop_flutter/features/auth/models/profile_model.dart';
import 'package:toptop_flutter/features/auth/providers/auth_provider.dart';
import 'package:toptop_flutter/features/chat/providers/chat_provider.dart';
import 'package:toptop_flutter/features/chat/widgets/create_group_bottom_sheet.dart';

class GroupOwner extends Fake implements User {
  @override
  String get uid => 'owner';
}

void main() {
  testWidgets(
    'creation without another member disables both submission controls',
    (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            currentUserProvider.overrideWith((ref) => GroupOwner()),
            selectableFriendsProvider.overrideWith(
              (ref) async => [ProfileModel(userId: 'bob', username: 'Bob')],
            ),
          ],
          child: const MaterialApp(
            home: Scaffold(body: CreateGroupBottomSheet()),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'Farm QA');
      await tester.pump();
      expect(
        tester
            .widget<TextButton>(find.widgetWithText(TextButton, 'Tạo'))
            .onPressed,
        isNull,
      );
      expect(
        tester
            .widget<ElevatedButton>(
              find.widgetWithText(ElevatedButton, 'Tạo nhóm'),
            )
            .onPressed,
        isNull,
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('overlong name is rejected even with a selected member', (
    tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          currentUserProvider.overrideWith((ref) => GroupOwner()),
          selectableFriendsProvider.overrideWith(
            (ref) async => [ProfileModel(userId: 'bob', username: 'Bob')],
          ),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: CreateGroupBottomSheet(
              initialFriend: ProfileModel(userId: 'bob', username: 'Bob'),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'x' * 81);
    await tester.pump();
    expect(
      tester
          .widget<TextButton>(find.widgetWithText(TextButton, 'Tạo'))
          .onPressed,
      isNull,
    );
    expect(
      tester
          .widget<ElevatedButton>(
            find.widgetWithText(ElevatedButton, 'Tạo nhóm'),
          )
          .onPressed,
      isNull,
    );
    expect(tester.takeException(), isNull);
  });
  testWidgets('revoked membership never mounts message history or composer', (
    tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authStateProvider.overrideWith((ref) => Stream.value(GroupOwner())),
          currentUserProvider.overrideWith((ref) => GroupOwner()),
          groupDetailsProvider.overrideWith(
            (ref, id) => Stream.value({
              'createdBy': 'other',
              'memberIds': ['other'],
              'closed': false,
            }),
          ),
        ],
        child: const MaterialApp(home: GroupChatScreen(groupId: 'revoked')),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(TextField), findsNothing);
    expect(find.byType(StreamBuilder), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
