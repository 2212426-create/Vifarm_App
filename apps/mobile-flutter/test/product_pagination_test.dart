import 'dart:async';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:toptop_flutter/core/providers/firebase_providers.dart';
import 'package:toptop_flutter/features/auth/providers/auth_provider.dart';
import 'package:toptop_flutter/features/products/repositories/product_pager.dart';
import 'support/memory_firestore.dart';

Map<String, Map<String, dynamic>> fixture() => {
  for (var i = 0; i < 235; i++)
    'products/p${i.toString().padLeft(3, '0')}': {
      'name': 'Nông sản $i',
      'sellerId': 'seller',
      'status': 'active',
      'moderationStatus': 'approved',
      'createdAt': 1,
    },
};
Future<void> settled() =>
    Future<void>.delayed(const Duration(milliseconds: 30));

class PageUser extends Fake implements User {
  @override
  final String uid;
  PageUser(this.uid);
}

void main() {
  testWidgets(
    'loaded search results disclose that later pages are not searched yet',
    (tester) async {
      final pager = ProductPager(
        query: MemoryFirestore(fixture()).collection('products'),
        matches: (_) => true,
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ProductPageControls(
              page: const ProductPageState(hasMore: true),
              pager: pager,
            ),
          ),
        ),
      );
      expect(
        find.text('Kết quả chỉ gồm các trang đã tải. Tải thêm để tìm tiếp.'),
        findsOneWidget,
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ProductPageControls(
              page: const ProductPageState(hasMore: false),
              pager: pager,
            ),
          ),
        ),
      );
      expect(
        find.text('Kết quả chỉ gồm các trang đã tải. Tải thêm để tìm tiếp.'),
        findsNothing,
      );
      pager.dispose();
      await tester.pumpAndSettle();
    },
  );

  test(
    'provider resets loaded pages on account change and rejects foreign owner',
    () async {
      final identity = StateProvider<User?>((ref) => PageUser('seller'));
      final db = MemoryFirestore(fixture());
      final container = ProviderContainer(
        overrides: [
          currentUserProvider.overrideWith((ref) => ref.watch(identity)),
          firestoreProvider.overrideWithValue(db),
        ],
      );
      addTearDown(container.dispose);
      const filter = (
        seller: null,
        owner: false,
        status: null,
        category: null,
        region: null,
        saleType: null,
        query: null,
      );
      final provider = productPagerProvider(filter);
      container.listen(provider, (_, _) {});
      await settled();
      final old = container.read(provider.notifier);
      await old.loadNext();
      expect(container.read(provider).items.length, 60);
      container.read(identity.notifier).state = PageUser('other');
      await settled();
      expect(identical(old, container.read(provider.notifier)), false);
      expect(container.read(provider).items.length, 30);
      const ownerFilter = (
        seller: 'seller',
        owner: true,
        status: null,
        category: null,
        region: null,
        saleType: null,
        query: null,
      );
      final queriesBeforeDenial = db.queryReads;
      final denied = container.read(productPagerProvider(ownerFilter));
      expect(denied.error, isA<StateError>());
      expect(denied.items, isEmpty);
      expect(denied.hasMore, isFalse);
      expect(db.queryReads, queriesBeforeDenial);
    },
  );

  test(
    'new filter has its own cursor and never retains former search results',
    () async {
      final db = MemoryFirestore(fixture());
      final container = ProviderContainer(
        overrides: [
          currentUserProvider.overrideWithValue(null),
          firestoreProvider.overrideWithValue(db),
        ],
      );
      addTearDown(container.dispose);
      const a = (
        seller: null,
        owner: false,
        status: null,
        category: null,
        region: null,
        saleType: null,
        query: 'Nông sản 0',
      );
      const b = (
        seller: null,
        owner: false,
        status: null,
        category: null,
        region: null,
        saleType: null,
        query: 'Nông sản 234',
      );
      final first = container.listen(productPagerProvider(a), (_, _) {});
      await settled();
      expect(container.read(productPagerProvider(a)).items.single.id, 'p000');
      first.close();
      container.listen(productPagerProvider(b), (_, _) {});
      await settled();
      expect(container.read(productPagerProvider(b)).items, isEmpty);
      final pager = container.read(productPagerProvider(b).notifier);
      while (pager.state.hasMore) {
        await pager.loadNext();
      }
      expect(pager.state.items.single.id, 'p234');
    },
  );

  test(
    '235 products, stable ID cursors, deleted boundary and concurrent load',
    () async {
      final db = MemoryFirestore(fixture());
      final pager = ProductPager(
        query: db.collection('products'),
        matches: (_) => true,
      );
      addTearDown(pager.dispose);
      await settled();
      expect(pager.state.items.length, 30);
      db.documents.remove('products/p029');
      await Future.wait([pager.loadNext(), pager.loadNext()]);
      expect(pager.state.items.length, 60);
      while (pager.state.hasMore) {
        await pager.loadNext();
      }
      expect(
        pager.state.items.length,
        235,
      ); // finite double retains the old first page
      expect(pager.state.items.map((p) => p.id).toSet().length, 235);
      expect(pager.state.items.last.id, 'p234');
    },
  );

  test(
    'empty residual page is not exhaustion; refresh resets cursor and rows',
    () async {
      final db = MemoryFirestore(fixture());
      final pager = ProductPager(
        query: db.collection('products'),
        matches: (p) => p.id == 'p234',
      );
      addTearDown(pager.dispose);
      await settled();
      expect(pager.state.items, isEmpty);
      expect(pager.state.hasMore, true);
      while (pager.state.hasMore) {
        await pager.loadNext();
      }
      expect(pager.state.items.single.id, 'p234');
      await pager.refresh();
      expect(pager.state.items, isEmpty);
      expect(pager.state.hasMore, true);
    },
  );

  test(
    'failed next page retries without skipping; disposed request cannot publish',
    () async {
      final db = MemoryFirestore(fixture());
      final pager = ProductPager(
        query: db.collection('products'),
        matches: (_) => true,
      );
      await settled();
      db.beforeQuery = () async => throw StateError('offline');
      await pager.loadNext();
      expect(pager.state.error, isNotNull);
      expect(pager.state.items.length, 30);
      db.beforeQuery = null;
      await pager.loadNext();
      expect(pager.state.items.length, 60);
      final gate = Completer<void>();
      db.beforeQuery = () => gate.future;
      final pending = pager.loadNext();
      await settled();
      pager.dispose();
      gate.complete();
      await pending;
    },
  );

  test(
    'live page ranges reflect hide/delete/insert without shifting later pages',
    () async {
      final changes = StreamController<void>.broadcast();
      final db = MemoryFirestore(fixture(), queryChanges: changes.stream);
      final pager = ProductPager(
        query: db.collection('products').where('status', isEqualTo: 'active'),
        matches: (_) => true,
      );
      await settled();
      await pager.loadNext();
      await settled();
      db.documents['products/p010']!['status'] = 'hidden';
      db.documents.remove('products/p029');
      db.documents['products/p015a'] = {'name': 'New', 'status': 'active'};
      changes.add(null);
      await settled();
      expect(
        pager.state.items.any((p) => p.id == 'p010' || p.id == 'p029'),
        false,
      );
      expect(pager.state.items.any((p) => p.id == 'p015a'), true);
      expect(pager.state.items.any((p) => p.id == 'p030'), true);
      expect(
        pager.state.items.map((p) => p.id).toSet().length,
        pager.state.items.length,
      );
      pager.dispose();
      await settled();
      expect(changes.hasListener, false);
      await changes.close();
    },
  );
}
