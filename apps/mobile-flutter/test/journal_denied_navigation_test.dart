import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:toptop_flutter/features/auth/providers/auth_provider.dart';
import 'package:toptop_flutter/features/farm_journal/layouts/journal_detail_screen.dart';
import 'package:toptop_flutter/features/farm_journal/repositories/journal_repository.dart';

void main() {
  testWidgets('denied journal deep link provides safe text, retry and exit', (
    tester,
  ) async {
    var attempts = 0;
    final router = GoRouter(
      initialLocation: '/journal/private-test',
      routes: [
        GoRoute(
          path: '/journal/:id',
          builder: (_, state) =>
              JournalDetailScreen(journalId: state.pathParameters['id']!),
        ),
        GoRoute(
          path: '/my-farm',
          builder: (_, _) => const Scaffold(body: Text('Profile destination')),
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          currentUserProvider.overrideWithValue(null),
          journalDetailStreamProvider('private-test').overrideWith((ref) {
            attempts++;
            return Stream.error(
              FirebaseException(
                plugin: 'cloud_firestore',
                code: 'permission-denied',
                message: 'Internal diagnostic',
              ),
            );
          }),
          journalEntriesStreamProvider(
            'private-test',
          ).overrideWith((ref) => Stream.value([])),
        ],
        child: MaterialApp.router(routerConfig: router),
      ),
    );
    await tester.pumpAndSettle();
    expect(
      find.textContaining('Bạn không có quyền xem nhật ký'),
      findsOneWidget,
    );
    expect(find.textContaining('Internal diagnostic'), findsNothing);
    await tester.tap(find.text('Thử lại'));
    await tester.pumpAndSettle();
    expect(attempts, 2);
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    expect(find.text('Profile destination'), findsOneWidget);
  });
}
