import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:toptop_flutter/features/auth/providers/auth_provider.dart';
import 'package:toptop_flutter/features/profile/layouts/edit_field_screen.dart';
import 'package:toptop_flutter/features/profile/providers/profile_provider.dart';
import 'package:toptop_flutter/features/profile/repositories/profile_repository.dart';
import 'follow_system_hotfix_test.dart' show NoRtdb;
import 'marketplace_stabilization_test.dart' show TestBuyer;
import 'support/memory_firestore.dart';

void main() {
  Future<ProviderContainer> mount(
    WidgetTester tester,
    MemoryFirestore firestore,
  ) async {
    final container = ProviderContainer(
      overrides: [
        currentUserProvider.overrideWithValue(TestBuyer()),
        profileRepositoryProvider.overrideWithValue(
          ProfileRepository(
            firestore: firestore,
            database: NoRtdb(),
            currentUid: () => 'test-buyer',
          ),
        ),
      ],
    );
    final router = GoRouter(
      initialLocation: '/profile/edit/bio',
      routes: [
        GoRoute(
          path: '/profile/edit/bio',
          builder: (context, state) => const EditFieldScreen(field: 'bio'),
        ),
        GoRoute(
          path: '/profile/edit',
          builder: (context, state) => const Scaffold(body: Text('Profile')),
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
    await tester.pump();
    return container;
  }

  testWidgets(
    'direct bio waits for stored value without making it dirty or replacing a draft',
    (tester) async {
      final pending = Completer<void>();
      final firestore = MemoryFirestore(
        {
          'profiles/test-buyer': {'bio': '[VIFARM TEST] existing bio'},
        },
        beforeRead: (_) => pending.future,
      );
      final container = await mount(tester, firestore);
      expect(
        tester.widget<TextFormField>(find.byType(TextFormField)).enabled,
        false,
      );
      pending.complete();
      await tester.pumpAndSettle();
      final field = tester.widget<TextFormField>(find.byType(TextFormField));
      expect(field.controller!.text, '[VIFARM TEST] existing bio');
      expect(
        tester
            .widget<TextButton>(find.widgetWithText(TextButton, 'Lưu'))
            .onPressed,
        isNull,
      );
      await tester.enterText(
        find.byType(TextFormField),
        '[VIFARM TEST] in-progress draft',
      );
      container.invalidate(currentUserProfileProvider);
      await tester.pumpAndSettle();
      expect(field.controller!.text, '[VIFARM TEST] in-progress draft');
    },
  );

  testWidgets(
    'profile load failure is visible and retry loads the original field',
    (tester) async {
      int calls = 0;
      final firestore = MemoryFirestore(
        {
          'profiles/test-buyer': {'bio': '[VIFARM TEST] recovered bio'},
        },
        beforeRead: (_) async {
          if (calls++ == 0) throw StateError('isolated load failure');
        },
      );
      await mount(tester, firestore);
      await tester.pumpAndSettle();
      expect(
        find.text('Không tải được hồ sơ. Vui lòng thử lại.'),
        findsOneWidget,
      );
      expect(
        tester.widget<TextFormField>(find.byType(TextFormField)).enabled,
        false,
      );
      await tester.tap(find.text('Thử lại'));
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<TextFormField>(find.byType(TextFormField))
            .controller!
            .text,
        '[VIFARM TEST] recovered bio',
      );
      expect(calls, 2);
    },
  );
}
