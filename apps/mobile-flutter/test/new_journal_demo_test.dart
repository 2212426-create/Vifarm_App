import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:toptop_flutter/features/auth/providers/auth_provider.dart';
import 'package:toptop_flutter/features/farm_journal/layouts/create_journal_screen.dart';
import 'package:toptop_flutter/features/farm_journal/layouts/create_journal_entry_screen.dart';
import 'package:toptop_flutter/features/farm_journal/repositories/journal_repository.dart';
import 'new_product_demo_test.dart' show CreationUser;
import 'support/memory_firestore.dart';

void main() {
  testWidgets(
    'blank season and entry forms save text without media on a phone viewport',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final db = MemoryFirestore({});
      final repository = JournalRepository(
        firestore: db,
        currentUid: () => 'seller',
      );
      late final GoRouter router;
      router = GoRouter(
        initialLocation: '/create',
        routes: [
          GoRoute(
            path: '/create',
            builder: (_, _) => const CreateJournalScreen(),
          ),
          GoRoute(
            path: '/journal/:id',
            builder: (_, state) => Scaffold(
              body: ElevatedButton(
                onPressed: () =>
                    router.go('/entry/${state.pathParameters['id']}'),
                child: const Text('Add entry'),
              ),
            ),
          ),
          GoRoute(
            path: '/entry/:id',
            builder: (_, state) => CreateJournalEntryScreen(
              journalId: state.pathParameters['id']!,
            ),
          ),
        ],
      );
      addTearDown(router.dispose);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            currentUserProvider.overrideWithValue(CreationUser()),
            currentUserProfileProvider.overrideWith((ref) async => null),
            journalRepositoryProvider.overrideWithValue(repository),
          ],
          child: MaterialApp.router(routerConfig: router),
        ),
      );
      await tester.pumpAndSettle();
      Future<void> fill(String label, String value) async {
        final field = find.byWidgetPredicate(
          (w) => w is TextField && w.decoration?.labelText == label,
        );
        expect(field, findsOneWidget, reason: tester.widgetList<Text>(find.byType(Text)).map((w) => w.data).join(' | '));
        await tester.ensureVisible(field);
        await tester.enterText(field, value);
        await tester.pump();
      }

      await fill('Tên nhật ký / Mùa vụ *', 'Mùa rau mới');
      await fill('Loại cây trồng *', 'Rau');
      await fill('Tỉnh / Khu vực *', 'Lâm Đồng');
      await fill('Vườn / Lô / Thửa đất *', 'Lô A');
      final create = find.widgetWithText(ElevatedButton, 'Tạo Nhật Ký Mùa Vụ');
      await tester.ensureVisible(create);
      await tester.tap(create);
      await tester.pumpAndSettle();
      expect(
        db.documents.keys.where((p) => p.startsWith('journals/')).length,
        1,
      );
      expect(db.documents['journals/generated']?['name'], 'Mùa rau mới');
      expect(find.text('Add entry'), findsOneWidget);
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Add entry'));
      await tester.pumpAndSettle();
      expect(find.byType(CreateJournalEntryScreen), findsOneWidget);
      await fill('Tiêu đề công việc *', 'Tưới nước');
      await fill(
        'Ghi chú công việc / Tình trạng cây *',
        'Đất đủ ẩm, cây phát triển tốt.',
      );
      final save = find.widgetWithText(ElevatedButton, 'Lưu Mục Nhật Ký');
      await tester.ensureVisible(save);
      await tester.tap(save);
      await tester.pumpAndSettle();
      final entry = db.documents['journals/generated/entries/generated'];
      expect(entry?['title'], 'Tưới nước');
      expect(entry?['notes'], 'Đất đủ ẩm, cây phát triển tốt.');
      expect(entry?['attachedVideoUrl'], isNull);
      expect(entry?['attachedImageUrls'], isEmpty);
      expect(find.text('Add entry'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
