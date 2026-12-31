import 'package:flutter_test/flutter_test.dart';
import 'package:toptop_flutter/features/products/models/product_model.dart';
import 'package:toptop_flutter/features/products/repositories/product_repository.dart';
import 'support/memory_firestore.dart';
import 'marketplace_transactions_test.dart' as fixtures;

ProductModel product({double minimum = 1, double step = 1}) => ProductModel(
  id: '',
  sellerId: 'seller',
  name: 'Fixture',
  description: '',
  category: 'Test',
  region: 'Test',
  stock: 10,
  listedPrice: 1000,
  createdAt: 1,
  minOrderQuantity: minimum,
  quantityStep: step,
);
MemoryFirestore database({Future<void> Function(String)? beforeRead}) =>
    MemoryFirestore({
      'stores/s': {
        'ownerId': 'seller',
        'storeName': 'Fixture',
        'status': 'approved',
        'operatingStatus': 'active',
      },
      'products/p': {'sellerId': 'seller', 'status': 'active'},
    }, beforeRead: beforeRead);
void main() {
  test(
    'stable create intent reconciles a lost ACK without duplicating a product',
    () async {
      final db = database();
      final repo = ProductRepository(firestore: db, currentUid: () => 'seller');
      final first = await repo.saveProduct(
        product(),
        creationId: 'create-intent',
      );
      final before = Map<String, dynamic>.from(
        db.documents['products/$first']!,
      );
      final retried = await repo.saveProduct(
        product(),
        creationId: 'create-intent',
      );
      expect(retried, first);
      expect(db.documents['products/$first'], before);
      expect(
        db.documents.keys.where((k) => k == 'products/create-intent').length,
        1,
      );
    },
  );
  test(
    'retry of create cannot reset moderation or overwrite later stock',
    () async {
      for (final change in [
        {'moderationStatus': 'approved'},
        {'stock': 7},
      ]) {
        final db = database();
        final repo = ProductRepository(
          firestore: db,
          currentUid: () => 'seller',
        );
        await repo.saveProduct(product(), creationId: 'create-intent');
        db.documents['products/create-intent']!.addAll(change);
        final before = Map<String, dynamic>.from(
          db.documents['products/create-intent']!,
        );
        await expectLater(
          repo.saveProduct(product(), creationId: 'create-intent'),
          throwsStateError,
        );
        expect(db.documents['products/create-intent'], before);
      }
    },
  );
  test('stale visibility control cannot reverse a concurrent change', () async {
    final db = database();
    db.documents['products/p']!['status'] = 'hidden';
    await expectLater(
      ProductRepository(
        firestore: db,
        currentUid: () => 'seller',
      ).toggleProductStatus('p', 'hidden', expectedStatus: 'active'),
      throwsStateError,
    );
    expect(db.commits, 0);
    expect(db.documents['products/p']!['status'], 'hidden');
  });
  for (final changed in [
    'price',
    'description',
    'moderation',
    'restock',
    'variant',
  ]) {
    test('stale seller form cannot overwrite newer $changed', () async {
      final db = fixtures.database();
      db.documents['products/p1']!['variants'] = [
        {'variantId': 'v', 'name': 'Bag', 'price': 100000, 'stock': 10},
      ];
      final original = ProductModel.fromMap(db.documents['products/p1']!, 'p1');
      switch (changed) {
        case 'price':
          db.documents['products/p1']!['listedPrice'] = 120000;
        case 'description':
          db.documents['products/p1']!['description'] = 'New text';
        case 'moderation':
          db.documents['products/p1']!['moderationStatus'] = 'rejected';
        case 'restock':
          db.documents['products/p1']!['stock'] = 11;
        case 'variant':
          db.documents['products/p1']!['variants'] = [
            {'variantId': 'v', 'name': 'Bag', 'price': 120000, 'stock': 10},
          ];
      }
      final live = Map<String, dynamic>.from(db.documents['products/p1']!);
      await expectLater(
        ProductRepository(
          firestore: db,
          currentUid: () => 'seller1',
        ).saveProduct(original, expectedProduct: original),
        throwsStateError,
      );
      expect(db.documents['products/p1'], live);
      expect(db.commits, 0);
    });
  }
  test('fresh seller form edits text without changing current stock', () async {
    final db = fixtures.database();
    final original = ProductModel.fromMap(db.documents['products/p1']!, 'p1');
    final edited = ProductModel.fromMap({
      ...original.toMap(),
      'description': 'Edited',
    }, 'p1');
    await ProductRepository(
      firestore: db,
      currentUid: () => 'seller1',
    ).saveProduct(edited, expectedProduct: original);
    expect(db.documents['products/p1']!['stock'], 10);
    expect(db.documents['products/p1']!['description'], 'Edited');
    expect(db.documents['products/p1']!['moderationStatus'], 'pending');
  });
  test('nonfinite quantity policy is rejected before writes', () async {
    for (final value in [double.nan, double.infinity]) {
      for (final minimum in [true, false]) {
        final db = database();
        final repo = ProductRepository(
          firestore: db,
          currentUid: () => 'seller',
        );
        await expectLater(
          repo.saveProduct(
            product(minimum: minimum ? value : 1, step: minimum ? 1 : value),
          ),
          throwsStateError,
        );
        expect(db.commits, 0);
      }
    }
  });
  test(
    'account change during transaction aborts seller product save',
    () async {
      String? uid = 'seller';
      final db = database(
        beforeRead: (_) async {
          uid = 'other';
        },
      );
      await expectLater(
        ProductRepository(
          firestore: db,
          currentUid: () => uid,
        ).saveProduct(product()),
        throwsStateError,
      );
      expect(db.commits, 0);
      expect(db.documents.containsKey('products/generated'), false);
    },
  );
  test(
    'product visibility uses repository identity and rejects session changes',
    () async {
      final stable = database();
      await ProductRepository(
        firestore: stable,
        currentUid: () => 'seller',
      ).toggleProductStatus('p', 'hidden');
      expect(stable.documents['products/p']!['status'], 'hidden');
      String? uid = 'seller';
      final changing = database(
        beforeRead: (_) async {
          uid = 'other';
        },
      );
      await expectLater(
        ProductRepository(
          firestore: changing,
          currentUid: () => uid,
        ).toggleProductStatus('p', 'hidden'),
        throwsStateError,
      );
      expect(changing.commits, 0);
    },
  );
  test('approved owner product save remains pending for moderation', () async {
    final db = database();
    await ProductRepository(
      firestore: db,
      currentUid: () => 'seller',
    ).saveProduct(product(minimum: 0.3, step: 0.2));
    expect(db.documents['products/generated']!['moderationStatus'], 'pending');
    expect(db.documents['products/generated']!['storeId'], 's');
    expect(db.documents['products/generated']!['minOrderQuantity'], 0.3);
  });
  test('store suspension and outsider cannot save or toggle product', () async {
    final db = database();
    db.documents['stores/s']!['operatingStatus'] = 'suspended';
    await expectLater(
      ProductRepository(
        firestore: db,
        currentUid: () => 'seller',
      ).saveProduct(product()),
      throwsStateError,
    );
    await expectLater(
      ProductRepository(
        firestore: db,
        currentUid: () => 'other',
      ).saveProduct(product()),
      throwsStateError,
    );
    await expectLater(
      ProductRepository(
        firestore: db,
        currentUid: () => 'other',
      ).toggleProductStatus('p', 'hidden'),
      throwsStateError,
    );
    expect(db.commits, 0);
  });
}
