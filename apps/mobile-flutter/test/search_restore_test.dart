import 'package:toptop_flutter/features/profile/repositories/profile_repository.dart';
import 'follow_system_hotfix_test.dart' show NoRtdb;
// ignore_for_file: subtype_of_sealed_class
import 'dart:async';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:toptop_flutter/features/auth/models/profile_model.dart';
import 'package:toptop_flutter/features/auth/providers/auth_provider.dart';
import 'package:toptop_flutter/features/profile/providers/profile_provider.dart';
import 'package:toptop_flutter/features/search/layouts/search_screen.dart';
import 'package:toptop_flutter/features/search/providers/search_provider.dart';
import 'package:toptop_flutter/features/search/repositories/search_repository.dart';
import 'package:toptop_flutter/features/video_feed/models/video_model.dart';
import 'package:toptop_flutter/features/products/models/product_model.dart';
import 'package:toptop_flutter/features/store/models/store_model.dart';
import 'support/memory_firestore.dart';

class SearchDb extends MemoryFirestore {
  SearchDb(super.documents);
}

class WidgetSearchRepo extends SearchRepository {
  WidgetSearchRepo(FirebaseFirestore firestore) : super(firestore: firestore);
  @override
  Future<List<String>> loadTrendingTags() async => [];
  @override
  Future<List<VideoModel>> loadTrendingVideos() async => [];
}

class RetryProductsRepo extends WidgetSearchRepo {
  RetryProductsRepo(super.firestore);
  bool fail = true;
  int calls = 0;
  @override
  Future<List<ProductModel>> searchProducts(String query) async {
    calls++;
    if (fail)
      throw FirebaseException(plugin: 'cloud_firestore', code: 'unavailable');
    return [];
  }

  @override
  Future<List<StoreModel>> searchStores(String key) async => [];

  @override
  Future<List<VideoModel>> searchVideos(
    String key, {
    bool techniquesOnly = false,
  }) async => [];
}

class DeniedQuery implements CollectionReference<Map<String, dynamic>> {
  @override
  dynamic noSuchMethod(Invocation i) {
    if (i.memberName == #get)
      return Future<QuerySnapshot<Map<String, dynamic>>>.error(
        FirebaseException(plugin: 'cloud_firestore', code: 'permission-denied'),
      );
    if ([#where, #orderBy, #limit, #startAfterDocument].contains(i.memberName))
      return this;
    return super.noSuchMethod(i);
  }
}

class DeniedDb extends MemoryFirestore {
  DeniedDb() : super({});
  @override
  CollectionReference<Map<String, dynamic>> collection(String path) =>
      DeniedQuery();
}

// Legacy deployments may lack prefix/range indexes; use real repository fallback.
class LegacyProductSearchDb extends MemoryFirestore {
  LegacyProductSearchDb(super.documents);
  @override
  CollectionReference<Map<String, dynamic>> collection(String path) =>
      path == 'products'
      ? LegacyProductSearchQuery(super.collection(path))
      : super.collection(path);
}

class LegacyProductSearchQuery
    implements CollectionReference<Map<String, dynamic>> {
  final CollectionReference<Map<String, dynamic>> source;
  LegacyProductSearchQuery(this.source);
  @override
  dynamic noSuchMethod(Invocation invocation) {
    if (invocation.memberName == #orderBy ||
        invocation.memberName == #where &&
            invocation.namedArguments[#arrayContains] != null) {
      throw FirebaseException(
        plugin: 'cloud_firestore',
        code: 'failed-precondition',
      );
    }
    if (invocation.memberName == #where) return this;
    if (invocation.memberName == #limit) {
      return source.limit(invocation.positionalArguments.first as int);
    }
    return super.noSuchMethod(invocation);
  }
}

void main() {
  testWidgets(
    'all-results product error exposes retry instead of claiming no matches',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      final repo = RetryProductsRepo(SearchDb({}));
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            searchRepositoryProvider.overrideWithValue(repo),
            currentUserProvider.overrideWithValue(null),
          ],
          child: const MaterialApp(home: SearchScreen()),
        ),
      );
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'a');
      await tester.pump(const Duration(milliseconds: 450));
      await tester.pumpAndSettle();
      final retry = find.text('Không tải được kết quả nông sản. Thử lại');
      expect(retry, findsOneWidget);
      expect(find.text('Không tìm thấy kết quả phù hợp.'), findsNothing);
      repo.fail = false;
      await tester.tap(retry);
      await tester.pumpAndSettle();
      expect(repo.calls, 2);
      expect(find.text('Không tìm thấy kết quả phù hợp.'), findsOneWidget);
    },
  );
  test(
    'search history is UID-scoped and preserves unattributed legacy storage',
    () async {
      SharedPreferences.setMockInitialValues({
        'search_history': ['legacy-private'],
        'search_history.v2.alice': ['old-alice'],
        'search_history.v2.bob': ['old-bob'],
      });
      final alice = SearchHistoryNotifier(userId: 'alice');
      final bob = SearchHistoryNotifier(userId: 'bob');
      addTearDown(alice.dispose);
      addTearDown(bob.dispose);
      await alice.addQuery('new-alice', null);
      await bob.addQuery('new-bob', null);
      expect(alice.state, ['new-alice', 'old-alice']);
      expect(bob.state, ['new-bob', 'old-bob']);
      await alice.clearHistory();
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getStringList('search_history.v2.bob'), [
        'new-bob',
        'old-bob',
      ]);
      expect(prefs.getStringList('search_history'), ['legacy-private']);
    },
  );
  test(
    'disposed search history cannot publish a late preference load',
    () async {
      SharedPreferences.setMockInitialValues({
        'search_history.v2.alice': ['private'],
      });
      final notifier = SearchHistoryNotifier(userId: 'alice');
      notifier.dispose();
      await Future<void>.delayed(Duration.zero);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getStringList('search_history.v2.alice'), ['private']);
    },
  );

  test(
    'malformed legacy search text cannot abort other valid product results',
    () async {
      final db = LegacyProductSearchDb({
        'products/bad_name': {
          'status': 'active',
          'moderationStatus': 'approved',
          'name': 42,
        },
        'products/bad_alias': {
          'status': 'active',
          'moderationStatus': 'approved',
          'name': 'Other',
          'username': 42,
          'fullname': [],
        },
        'products/good': {
          'status': 'active',
          'moderationStatus': 'approved',
          'name': 'Farm produce',
        },
      });
      final products = await SearchRepository(
        firestore: db,
      ).searchProducts('farm');
      expect(products.map((product) => product.id), ['good']);
      expect(db.commits, 0);
    },
  );
  test(
    'Follow list sentinel cannot consume a row and hide the next page',
    () async {
      final db = MemoryFirestore({
        'profiles/viewer/following/dump': {},
        for (var i = 0; i < 51; i++)
          'profiles/viewer/following/u$i': {'userID': 'u$i'},
        for (var i = 0; i < 51; i++) 'profiles/u$i': {'username': 'User $i'},
      });
      final repo = ProfileRepository(
        firestore: db,
        database: NoRtdb(),
        currentUid: () => 'viewer',
      );
      final first = await repo
          .watchConnections('viewer', 'following', 50)
          .first;
      expect(first, hasLength(50));
      final more = await repo
          .watchConnections('viewer', 'following', 100)
          .first;
      expect(more, hasLength(51));
      expect(more.any((p) => p.userId == 'dump'), false);
    },
  );

  test(
    'Legacy users match one character, middle username, display name and Vietnamese accents without index fields',
    () async {
      final repo = SearchRepository(
        firestore: SearchDb({
          'profiles/real-doc-id': {
            'userId': 'wrong-legacy-field',
            'username': '123_middleName',
            'fullname': 'Đà Nẵng',
          },
        }),
      );
      for (final key in [
        'a',
        'd',
        'đ',
        '123',
        'middle',
        'NAM',
        'nang',
        'Đà Nẵng',
        'da nang',
        'à Nẵ',
      ]) {
        final rows = await repo.searchUsers(key);
        expect(rows.single.userId, 'real-doc-id', reason: key);
      }
    },
  );
  test(
    'Continuation exposes matches beyond first 200 instead of false empty',
    () async {
      final db = SearchDb({
        for (var i = 0; i < 205; i++)
          'profiles/${i.toString().padLeft(3, '0')}': {
            'username': i == 204 ? 'needle' : 'zzz',
          },
      });
      final repo = SearchRepository(firestore: db);
      final first = await repo.searchUsersPage('needle');
      expect(first.items, isEmpty);
      expect(first.hasMore, true);
      expect(first.cursor!.id, '199');
      final next = await repo.searchUsersPage('needle', after: first.cursor);
      expect(next.items.single.userId, '204');
      expect(next.hasMore, false);
    },
  );
  test(
    '20 match pages do not drop unread remainder from a fetched 50-document batch',
    () async {
      final repo = SearchRepository(
        firestore: SearchDb({
          for (var i = 0; i < 50; i++)
            'profiles/${i.toString().padLeft(3, '0')}': {'username': 'match$i'},
        }),
      );
      final first = await repo.searchUsersPage('m');
      final second = await repo.searchUsersPage('m', after: first.cursor);
      final third = await repo.searchUsersPage('m', after: second.cursor);
      expect(first.items.length, 20);
      expect(second.items.length, 20);
      expect(third.items.length, 10);
      expect({
        ...first.items.map((p) => p.userId),
        ...second.items.map((p) => p.userId),
        ...third.items.map((p) => p.userId),
      }, hasLength(50));
      expect(third.hasMore, false);
    },
  );
  test(
    'Video substring/hashtag/title search keeps all authorization predicates',
    () async {
      final public = {
        'description': 'prefix middleWord suffix',
        'title': 'Harvest title',
        'hashtags': ['#SoilCare'],
        'authorId': 'a',
        'username': 'author',
        'isPublic': true,
        'status': 'active',
        'moderationStatus': 'approved',
      };
      final repo = SearchRepository(
        firestore: SearchDb({
          'videos/good': public,
          'videos/private': {...public, 'isPublic': false},
          'videos/hidden': {...public, 'status': 'hidden'},
          'videos/pending': {...public, 'moderationStatus': 'pending'},
        }),
      );
      for (final key in ['a', 'middle', 'soil', 'title', '#Soil']) {
        final rows = await repo.searchVideos(key);
        expect(rows.map((v) => v.videoId), ['good'], reason: key);
      }
    },
  );
  test(
    'Firestore denial remains an error rather than an empty successful search',
    () async {
      final repo = SearchRepository(firestore: DeniedDb());
      await expectLater(
        repo.searchUsers('a'),
        throwsA(isA<FirebaseException>()),
      );
      final controller = SearchResultsController<ProfileModel>(
        (cursor) => repo.searchUsersPage('a', after: cursor),
      );
      await Future<void>.delayed(Duration.zero);
      expect(controller.state.hasError, true);
      expect(controller.state.hasMore, true);
      controller.dispose();
    },
  );
  test(
    'Late response from disposed search cannot update another query',
    () async {
      final pending = Completer<SearchPage<ProfileModel>>();
      final old = SearchResultsController<ProfileModel>((_) => pending.future);
      old.dispose();
      pending.complete(
        SearchPage([ProfileModel(userId: 'old', username: 'old')]),
      );
      await Future<void>.delayed(Duration.zero);
    },
  );
  testWidgets(
    'One-character live typing preserves focus, composing region and saves history only on submit',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      final container = ProviderContainer(
        overrides: [
          searchRepositoryProvider.overrideWithValue(
            WidgetSearchRepo(SearchDb({})),
          ),
          currentUserProvider.overrideWithValue(null),
        ],
      );
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(home: SearchScreen()),
        ),
      );
      await tester.pumpAndSettle();
      await tester.showKeyboard(find.byType(TextField));
      tester.testTextInput.updateEditingValue(
        const TextEditingValue(
          text: 'a',
          selection: TextSelection.collapsed(offset: 1),
          composing: TextRange(start: 0, end: 1),
        ),
      );
      await tester.pump(const Duration(milliseconds: 450));
      await tester.pump();
      final field = tester.widget<TextField>(find.byType(TextField));
      expect(container.read(searchQueryProvider), 'a');
      expect(field.focusNode!.hasFocus, true);
      expect(
        field.controller!.value.composing,
        const TextRange(start: 0, end: 1),
      );
      expect(tester.testTextInput.isVisible, true);
      expect(container.read(searchHistoryProvider), isEmpty);
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pumpAndSettle();
      expect(container.read(searchHistoryProvider), ['a']);
      await tester.pumpWidget(const SizedBox());
      container.dispose();
    },
  );
  testWidgets(
    'Opening legacy user result uses document UID and Back preserves search text',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      final profile = ProfileModel(
        userId: 'canonical',
        username: '123',
        fullname: 'Result Person',
      );
      final router = GoRouter(
        initialLocation: '/search',
        routes: [
          GoRoute(
            path: '/search',
            builder: (context, state) => const SearchScreen(),
          ),
          GoRoute(
            path: '/user/:id',
            builder: (context, state) =>
                Scaffold(body: Text('Profile ${state.pathParameters['id']}')),
          ),
        ],
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            searchRepositoryProvider.overrideWithValue(
              WidgetSearchRepo(
                SearchDb({
                  'profiles/canonical': {
                    'username': '123',
                    'fullname': 'Result Person',
                  },
                }),
              ),
            ),
            currentUserProvider.overrideWithValue(null),
            userProfileStreamProvider.overrideWith(
              (ref, uid) => Stream.value(profile),
            ),
          ],
          child: MaterialApp.router(routerConfig: router),
        ),
      );
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), '123');
      await tester.pump(const Duration(milliseconds: 450));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Result Person').first);
      await tester.pumpAndSettle();
      expect(find.text('Profile canonical'), findsOneWidget);
      router.pop();
      await tester.pumpAndSettle();
      expect(
        tester.widget<TextField>(find.byType(TextField)).controller!.text,
        '123',
      );
      await tester.pumpWidget(const SizedBox());
      router.dispose();
    },
  );
}
