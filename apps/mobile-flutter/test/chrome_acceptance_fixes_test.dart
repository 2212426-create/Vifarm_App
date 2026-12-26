import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';
import 'package:toptop_flutter/features/auth/providers/auth_provider.dart';
import 'package:toptop_flutter/features/auth/layouts/auth_choice_screen.dart';
import 'package:toptop_flutter/features/delivery/layouts/addresses_screen.dart';
import 'package:toptop_flutter/features/delivery/repositories/delivery_repository.dart';
import 'package:toptop_flutter/features/profile/repositories/profile_repository.dart';
import 'package:toptop_flutter/features/store/widgets/verification_document_preview.dart';

import 'auth_session_navigation_test.dart'
    show AuthClient, BootstrapRepository, Identity, DelayedRepository;
import 'social_delivery_integration_test.dart' show NoDatabase;
import 'support/memory_firestore.dart';

void main() {
  testWidgets('Auth choice remains scrollable in a short Chrome viewport', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(600, 484);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authNotifierProvider.overrideWith(
            (ref) => AuthNotifier(DelayedRepository()),
          ),
        ],
        child: const MaterialApp(home: AuthChoiceScreen()),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await tester.ensureVisible(find.text('Sử dụng Email & Mật khẩu'));
    expect(find.text('Sử dụng Email & Mật khẩu').hitTestable(), findsOneWidget);
  });
  test(
    'Concurrent signup bootstrap shares one initialization transaction',
    () async {
      final db = MemoryFirestore({});
      final user = Identity('a');
      final repo = BootstrapRepository(AuthClient(user), db);
      final first = repo.bootstrap(user, initialize: true);
      final second = repo.bootstrap(user, initialize: true);
      expect(identical(first, second), isTrue);
      final sessions = await Future.wait([first, second]);
      expect(sessions.map((s) => s.uid), ['a', 'a']);
      expect(db.commits, 1);
      expect(db.documents['users/a']!['role'], 'user');
      // Completion removes the shared future; later reads see current records.
      db.documents['profiles/a']!['bio'] = 'updated';
      expect(
        (await repo.bootstrap(user, initialize: true)).profile.bio,
        'updated',
      );
    },
  );

  test(
    'Unavailable username registry gives readable failure without writes',
    () async {
      final db = MemoryFirestore({
        'users/a': {'username': 'a'},
        'profiles/a': {'username': 'a'},
      });
      final repo = ProfileRepository(
        firestore: db,
        database: NoDatabase(),
        currentUid: () => 'a',
      );
      await expectLater(
        repo.updateUsername(uid: 'a', newUsername: 'vifarm_test'),
        throwsA(
          isA<StateError>().having(
            (e) => e.message,
            'message',
            'Tên tài khoản đang chờ đối soát dữ liệu.',
          ),
        ),
      );
      expect(db.commits, 0);
      db.documents['system_contracts/username_registry'] = {'ready': true};
      expect(
        await repo.updateUsername(uid: 'a', newUsername: 'vifarm_test'),
        isTrue,
      );
      expect(db.documents['username_keys/vifarm_test']!['uid'], 'a');
    },
  );

  testWidgets('Selected PDF renders a document icon without an image decoder', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: VerificationDocumentPreview(
          file: XFile.fromData(
            Uint8List.fromList('%PDF-1.4'.codeUnits),
            name: 'test.PDF',
          ),
          fileName: 'test.PDF',
        ),
      ),
    );
    expect(find.byIcon(Icons.picture_as_pdf_outlined), findsOneWidget);
    expect(find.byType(Image), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Address save from direct URL navigates once after persistence', (
    tester,
  ) async {
    final db = MemoryFirestore({
      'users/buyer': {'role': 'user'},
    });
    final router = GoRouter(
      initialLocation: '/addresses/new',
      routes: [
        GoRoute(
          path: '/addresses/new',
          builder: (_, _) => const AddressFormScreen(),
        ),
        GoRoute(
          path: '/addresses',
          builder: (_, _) => const Scaffold(body: Text('Saved addresses')),
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          currentUserProvider.overrideWithValue(Identity('buyer')),
          deliveryRepositoryProvider.overrideWithValue(
            DeliveryRepository(firestore: db, currentUid: () => 'buyer'),
          ),
        ],
        child: MaterialApp.router(routerConfig: router),
      ),
    );
    await tester.pumpAndSettle();
    final fields = find.byType(TextFormField);
    for (final entry in [
      'Test Buyer',
      '0900000000',
      'Lâm Đồng',
      'Test ward',
      'Test only',
    ].asMap().entries) {
      await tester.enterText(fields.at(entry.key), entry.value);
    }
    await tester.ensureVisible(find.text('Lưu địa chỉ'));
    await tester.tap(find.text('Lưu địa chỉ'));
    await tester.pumpAndSettle();
    expect(find.text('Saved addresses'), findsOneWidget);
    expect(
      db.documents.keys.where((p) => p.startsWith('users/buyer/addresses/')),
      hasLength(1),
    );
    expect(db.commits, 1);
    expect(tester.takeException(), isNull);
  });
}
