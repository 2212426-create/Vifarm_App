import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:toptop_flutter/features/auth/providers/auth_provider.dart';
import 'package:toptop_flutter/features/auth/models/profile_model.dart';
import 'package:toptop_flutter/features/auth/models/user_model.dart';
import 'package:toptop_flutter/features/farm_journal/layouts/create_journal_entry_screen.dart';
import 'package:toptop_flutter/features/farm_journal/layouts/create_journal_screen.dart';
import 'package:toptop_flutter/features/farm_journal/layouts/edit_journal_entry_screen.dart';
import 'package:toptop_flutter/features/farm_journal/layouts/edit_journal_screen.dart';
import 'package:toptop_flutter/features/farm_journal/models/journal_model.dart';
import 'package:toptop_flutter/features/farm_journal/repositories/journal_repository.dart';
import 'package:toptop_flutter/features/profile/layouts/edit_field_screen.dart';
import 'package:toptop_flutter/features/profile/providers/profile_provider.dart';
import 'package:toptop_flutter/features/profile/models/profile_bio_preimage.dart';
import 'package:toptop_flutter/features/profile/repositories/profile_repository.dart';
import 'marketplace_stabilization_test.dart' show TestBuyer;

class FormBuyer extends TestBuyer {
  @override
  String? get email => null;
}

class FormJournalRepository implements JournalRepository {
  int saves = 0;
  bool reject = false;
  Future<void> save() async {
    if (reject) throw StateError('isolated rejected write');
    saves++;
  }

  @override
  Future<void> updateJournal(
    JournalModel journal,
    String uid, {
    JournalModel? expected,
  }) => save();
  @override
  Future<void> updateJournalEntry(
    JournalEntryModel entry, {
    JournalEntryModel? expected,
  }) => save();
  @override
  String newEntryId(String journalId) => 'new-entry';
  @override
  String newJournalId() => 'j';
  @override
  Future<String> createJournal(JournalModel journal) async {
    await save();
    return journal.id;
  }

  @override
  Future<void> addJournalEntry(JournalEntryModel entry) => save();
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class FormProfileRepository implements ProfileRepository {
  int saves = 0;
  @override
  Future<ProfileBioPreimage> readBioPreimage(String uid) async =>
      const ProfileBioPreimage(hasField: true, value: 'Previous bio');
  @override
  Future<void> updateBio(
    String uid,
    String bio, {
    ProfileBioPreimage? expected,
  }) async {
    saves++;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  testWidgets(
    'birthdate editor reads private account data instead of public profile',
    (tester) async {
      final repo = FormProfileRepository();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            currentUserProvider.overrideWithValue(TestBuyer()),
            currentUserProfileProvider.overrideWith(
              (ref) async => ProfileModel(
                userId: 'test-buyer',
                username: 'buyer',
                birthdate: '01/01/1990',
              ),
            ),
            userStatusProvider('test-buyer').overrideWith(
              (ref) => Stream.value(
                UserModel(
                  userId: 'test-buyer',
                  username: 'buyer',
                  birthdate: '03/04/2000',
                ),
              ),
            ),
            profileRepositoryProvider.overrideWithValue(repo),
          ],
          child: const MaterialApp(home: EditFieldScreen(field: 'birthdate')),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<TextFormField>(find.byType(TextFormField))
            .controller!
            .text,
        '03/04/2000',
      );
      expect(repo.saves, 0);
    },
  );
  Future<(GoRouter, FormJournalRepository, FormProfileRepository)> mount(
    WidgetTester tester,
    String kind, {
    bool stacked = false,
    bool reject = false,
  }) async {
    final journalRepo = FormJournalRepository()..reject = reject;
    final profileRepo = FormProfileRepository();
    final now = DateUtils.dateOnly(DateTime.now()).millisecondsSinceEpoch;
    final journal = JournalModel(
      id: 'j',
      ownerId: 'test-buyer',
      name: '[VIFARM TEST] journal',
      farmLocation: 'Test area',
      crop: 'Test crop',
      startDate: now,
      region: 'Test region',
      createdAt: now,
      privacy: 'private',
    );
    final entry = JournalEntryModel(
      id: 'e',
      journalId: 'j',
      recordDate: now,
      postDate: now,
      growthStage: 'Test stage',
      title: '[VIFARM TEST] entry',
      notes: 'Sample only',
      privacy: 'private',
    );
    final formPath = kind == 'bio'
        ? '/profile/edit/bio'
        : kind == 'create'
        ? '/journal/create'
        : '/journal/j/$kind';
    final target = kind == 'bio' ? '/profile/edit' : '/journal/j';
    Widget form() => switch (kind) {
      'create' => const CreateJournalScreen(),
      'edit' => const EditJournalScreen(journalId: 'j'),
      'entry/e/edit' => const EditJournalEntryScreen(
        journalId: 'j',
        entryId: 'e',
      ),
      'entry/create' => const CreateJournalEntryScreen(journalId: 'j'),
      _ => const EditFieldScreen(field: 'bio'),
    };
    final router = GoRouter(
      initialLocation: stacked ? target : formPath,
      routes: [
        GoRoute(
          path: target,
          builder: (context, state) => Scaffold(
            body: Column(
              children: [
                const Text('Saved destination'),
                TextButton(
                  onPressed: () => context.push(formPath),
                  child: const Text('Open form'),
                ),
              ],
            ),
          ),
        ),
        GoRoute(path: formPath, builder: (context, state) => form()),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          currentUserProvider.overrideWithValue(FormBuyer()),
          currentUserProfileProvider.overrideWith(
            (ref) async => ProfileModel(
              userId: 'test-buyer',
              username: 'test_buyer',
              bio: 'Previous bio',
            ),
          ),
          journalRepositoryProvider.overrideWithValue(journalRepo),
          profileRepositoryProvider.overrideWithValue(profileRepo),
          journalDetailStreamProvider.overrideWith(
            (ref, id) => Stream.value(journal),
          ),
          journalEntriesStreamProvider.overrideWith(
            (ref, id) => Stream.value([entry]),
          ),
        ],
        child: MaterialApp.router(routerConfig: router),
      ),
    );
    await tester.pumpAndSettle();
    if (stacked) {
      await tester.tap(find.text('Open form'));
      await tester.pumpAndSettle();
    }
    if (kind == 'create') {
      for (final field in {
        'Tên nhật ký / Mùa vụ *': 'Mùa vụ local',
        'Loại cây trồng *': 'Cà phê',
        'Tỉnh / Khu vực *': 'Lâm Đồng',
        'Vườn / Lô / Thửa đất *': 'Lô A',
      }.entries) {
        await tester.enterText(
          find.widgetWithText(TextFormField, field.key),
          field.value,
        );
      }
    } else if (kind == 'bio') {
      await tester.enterText(
        find.byType(TextFormField).first,
        '[VIFARM TEST] bio edit',
      );
    } else if (kind == 'entry/create') {
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Tiêu đề công việc *'),
        '[VIFARM TEST] new entry',
      );
      await tester.enterText(
        find.widgetWithText(
          TextFormField,
          'Ghi chú công việc / Tình trạng cây *',
        ),
        'Sample only',
      );
    }
    return (router, journalRepo, profileRepo);
  }

  for (final kind in [
    'create',
    'edit',
    'entry/e/edit',
    'entry/create',
    'bio',
  ]) {
    testWidgets(
      'direct URL $kind commits once and reaches its existing parent page',
      (tester) async {
        final (router, journal, profile) = await mount(tester, kind);
        final label = kind == 'create'
            ? 'Tạo Nhật Ký Mùa Vụ'
            : kind == 'bio'
            ? 'Lưu'
            : kind == 'entry/create'
            ? 'Lưu Mục Nhật Ký'
            : 'Lưu Thay Đổi';
        // Entry-create uses the screen's own visible submit label.
        final submit = kind == 'entry/create'
            ? find.byType(ElevatedButton).last
            : find.text(label);
        await tester.ensureVisible(submit);
        await tester.pumpAndSettle();
        await tester.tap(submit);
        if (kind != 'bio') await tester.tap(submit);
        await tester.pumpAndSettle();
        expect(journal.saves + profile.saves, 1);
        expect(
          router.routeInformationProvider.value.uri.path,
          kind == 'bio' ? '/profile/edit' : '/journal/j',
        );
        expect(find.text('Saved destination'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets(
    'stacked entry edit pops once and rejected writes stay editable',
    (tester) async {
      final (router, journal, _) = await mount(
        tester,
        'entry/e/edit',
        stacked: true,
        reject: true,
      );
      final submit = find.text('Lưu Thay Đổi');
      await tester.ensureVisible(submit);
      await tester.pumpAndSettle();
      await tester.tap(submit);
      await tester.pumpAndSettle();
      expect(journal.saves, 0);
      expect(router.canPop(), true);
      expect(find.textContaining('isolated rejected write'), findsOneWidget);
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
      journal.reject = false;
      await tester.tap(submit);
      await tester.pumpAndSettle();
      expect(journal.saves, 1);
      expect(router.canPop(), false);
      expect(find.text('Saved destination'), findsOneWidget);
    },
  );
}
