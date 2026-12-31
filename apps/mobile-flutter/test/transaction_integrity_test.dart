import 'package:firebase_database/firebase_database.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:toptop_flutter/features/cart/models/cart_model.dart';
import 'package:toptop_flutter/features/orders/models/order_policy.dart';
import 'package:toptop_flutter/features/orders/repositories/order_repository.dart';
import 'package:toptop_flutter/features/products/models/product_model.dart';
import 'package:toptop_flutter/features/products/repositories/product_repository.dart';
import 'package:toptop_flutter/features/quote_requests/models/quote_model.dart';
import 'package:toptop_flutter/features/quote_requests/repositories/quote_repository.dart';
import 'marketplace_transactions_test.dart' as fixtures;
import 'support/memory_firestore.dart';

// Unit boundary only: never connects to RTDB or certifies deployed Rules.
class NoNetworkDatabase implements FirebaseDatabase {
  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw StateError('No network in unit tests');
}

QuoteRequestModel seedQuote(MemoryFirestore db) {
  db.documents['products/p1']!['saleType'] = 'quote_required';
  final quote = QuoteRequestModel(
    id: 'q',
    buyerId: 'buyer',
    sellerId: 'seller1',
    productId: 'p1',
    productName: 'Dâu sấy',
    quantity: 1,
    status: 'quoted',
    currentVersion: 2,
    createdAt: 1,
    updatedAt: 1,
    versions: [
      QuoteVersionModel(
        version: 2,
        itemPrice: 90000,
        shippingFee: 30000,
        grandTotal: 120000,
        validUntil: DateTime.now().millisecondsSinceEpoch + 3600000,
        createdAt: 1,
        notes: 'Giao hàng theo thỏa thuận',
      ),
    ],
  );
  db.documents['quote_requests/q'] = quote.toMap();
  return quote;
}

Future<String> accept(OrderRepository repo, QuoteRequestModel quote) =>
    repo.createOrderFromQuote(
      quote: quote,
      version: quote.latestVersion!,
      deliveryAddress: 'Đà Lạt',
      contactPhone: '0900000000',
    );

void main() {
  test(
    'Quote creation and seller offers accept only the absent owner-UID alias, preserving stock and product data',
    () async {
      for (final defect in ['none', 'foreign', 'ambiguous', 'unrelated']) {
        final db = fixtures.database();
        seedQuote(db);
        db.documents['products/p1']!['storeId'] = defect == 'unrelated'
            ? 'missing-other'
            : 'seller1';
        if (defect == 'foreign')
          db.documents['stores/seller1'] = {
            ...db.documents['stores/store1']!,
            'ownerId': 'outsider',
          };
        if (defect == 'ambiguous')
          db.documents['stores/duplicate'] = {
            ...db.documents['stores/store1']!,
          };
        final product = ProductModel.fromMap(
          db.documents['products/p1']!,
          'p1',
        );
        final beforeStock = db.documents['products/p1']!['stock'];
        String actor = 'buyer';
        final repo = QuoteRepository(
          firestore: db,
          database: NoNetworkDatabase(),
          currentUid: () => actor,
          orderRepository: OrderRepository(
            firestore: db,
            currentUid: () => actor,
            localTransactionTesting: true,
          ),
        );
        final create = repo.createQuoteRequest(
          buyerId: 'buyer',
          buyerName: 'Test',
          product: product,
          quantity: 1,
        );
        if (defect == 'none') {
          final id = await create;
          expect(db.documents['quote_requests/$id']!['sellerId'], 'seller1');
        } else {
          await expectLater(create, throwsStateError);
        }
        actor = 'seller1';
        final offer = repo.submitQuoteOffer(
          quoteId: 'q',
          expectedVersion: 2,
          itemPrice: 90000,
          shippingFee: 0,
          validHours: 1,
          notes: '',
        );
        if (defect == 'none') {
          await offer;
          expect(db.documents['quote_requests/q']!['currentVersion'], 3);
        } else {
          await expectLater(offer, throwsStateError);
          expect(db.documents['quote_requests/q']!['currentVersion'], 2);
        }
        expect(db.documents['products/p1']!['stock'], beforeStock);
        expect(db.documents['products/p1']!['storeId'], product.storeId);
      }
    },
  );
  test(
    'Account switch while resolving legacy quote store cannot commit an offer',
    () async {
      String actor = 'seller1';
      final db = MemoryFirestore(
        fixtures.database().documents,
        beforeRead: (path) async {
          if (path == 'stores/seller1') actor = 'buyer';
        },
      );
      seedQuote(db);
      db.documents['products/p1']!['storeId'] = 'seller1';
      final repo = QuoteRepository(
        firestore: db,
        database: NoNetworkDatabase(),
        currentUid: () => actor,
        orderRepository: OrderRepository(
          firestore: db,
          currentUid: () => actor,
          localTransactionTesting: true,
        ),
      );
      await expectLater(
        repo.submitQuoteOffer(
          quoteId: 'q',
          expectedVersion: 2,
          itemPrice: 90000,
          shippingFee: 0,
          validHours: 1,
          notes: '',
        ),
        throwsStateError,
      );
      expect(db.commits, 0);
      expect(db.documents['quote_requests/q']!['currentVersion'], 2);
      expect(db.documents['products/p1']!['stock'], 10);
    },
  );

  for (final kind in ['cart', 'quote']) {
    test('A seller cannot buy their own $kind listing', () async {
      final db = fixtures.database();
      final repo = OrderRepository(
        localTransactionTesting: true,
        firestore: db,
        currentUid: () => 'seller1',
      );
      if (kind == 'quote') {
        final original = seedQuote(db).toMap()..['buyerId'] = 'seller1';
        final quote = QuoteRequestModel.fromMap(original, 'q');
        db.documents['quote_requests/q'] = quote.toMap();
        await expectLater(accept(repo, quote), throwsStateError);
      } else {
        await expectLater(
          repo.createOrdersFromCart(
            buyerId: 'seller1',
            buyerName: 'Seller',
            contactPhone: '0900000000',
            deliveryAddress: 'Đà Lạt',
            cartGroups: [
              CartGroupModel(
                sellerId: 'seller1',
                sellerName: 'Seller',
                items: [fixtures.line('p1', 'seller1')],
              ),
            ],
          ),
          throwsStateError,
        );
      }
      expect(db.documents['products/p1']!['stock'], 10);
    });
  }
  test('Accept requires the version actually reviewed by the buyer', () async {
    final db = fixtures.database();
    seedQuote(db);
    final repo = QuoteRepository(
      firestore: db,
      database: NoNetworkDatabase(),
      orderRepository: OrderRepository(
        localTransactionTesting: true,
        firestore: db,
        currentUid: () => 'buyer',
      ),
      currentUid: () => 'buyer',
    );
    await expectLater(
      repo.acceptQuoteOffer(
        quoteId: 'q',
        deliveryAddress: 'Đà Lạt',
        contactPhone: '0900000000',
      ),
      throwsStateError,
    );
    expect(db.documents['quote_requests/q']!['status'], 'quoted');
  });
  for (final reject in [false, true]) {
    test(
      'Valid owner offer ${reject ? 'rolls back on failed ACK' : 'commits a new version'}',
      () async {
        final db = fixtures.database();
        seedQuote(db);
        db.rejectCommit = reject;
        final repo = QuoteRepository(
          firestore: db,
          database: NoNetworkDatabase(),
          orderRepository: OrderRepository(
            localTransactionTesting: true,
            firestore: db,
          ),
          currentUid: () => 'seller1',
        );
        final result = repo.submitQuoteOffer(
          quoteId: 'q',
          expectedVersion: 2,
          itemPrice: 80000,
          shippingFee: 30000,
          validHours: 24,
          notes: 'Điều kiện mới',
        );
        if (reject) {
          await expectLater(result, throwsStateError);
        } else {
          await result;
        }
        expect(
          db.documents['quote_requests/q']!['currentVersion'],
          reject ? 2 : 3,
        );
        expect(db.documents['products/p1']!['stock'], 10);
      },
    );
  }
  for (final changed in ['stock', 'variant-stock']) {
    test(
      'Seller edit cannot overwrite $changed consumed since opening the form',
      () async {
        final db = fixtures.database();
        db.documents['products/p1']!['variants'] = [
          {'variantId': 'v', 'name': 'Túi', 'price': 100000, 'stock': 10},
        ];
        final original = ProductModel.fromMap(
          db.documents['products/p1']!,
          'p1',
        );
        if (changed == 'stock') db.documents['products/p1']!['stock'] = 9;
        if (changed == 'variant-stock') {
          (db.documents['products/p1']!['variants'] as List).first['stock'] = 9;
        }
        await expectLater(
          ProductRepository(
            firestore: db,
            currentUid: () => 'seller1',
          ).saveProduct(original, expectedProduct: original),
          throwsStateError,
        );
        expect(db.documents['products/p1']!['moderationStatus'], 'approved');
        expect(db.commits, 0);
      },
    );
  }
  for (final change in ['subset', 'superset']) {
    test(
      'Checkout receipt rejects seller $change on reuse of the same key',
      () async {
        final db = fixtures.database(secondSeller: true);
        final repo = OrderRepository(
          localTransactionTesting: true,
          firestore: db,
          currentUid: () => 'buyer',
        );
        final one = [fixtures.line('p1', 'seller1')];
        final two = [...one, fixtures.line('p2', 'seller2')];
        await fixtures.checkout(repo, change == 'subset' ? two : one);
        await expectLater(
          fixtures.checkout(repo, change == 'subset' ? one : two),
          throwsStateError,
        );
        expect(
          db.documents['products/p2']!['stock'],
          change == 'subset' ? 9 : 10,
        );
      },
    );
  }
  test(
    'Receipt and stock/cart/orders roll back together on rejected commit',
    () async {
      final db = fixtures.database()..rejectCommit = true;
      final repo = OrderRepository(
        localTransactionTesting: true,
        firestore: db,
        currentUid: () => 'buyer',
      );
      await expectLater(
        fixtures.checkout(repo, [fixtures.line('p1', 'seller1')]),
        throwsStateError,
      );
      expect(
        db.documents.containsKey('carts/buyer/checkouts/stable-request'),
        false,
      );
      expect(db.documents['products/p1']!['stock'], 10);
      expect(db.documents['carts/buyer']!['items'], hasLength(1));
    },
  );
  test(
    'Acknowledged retry returns original order even after store is suspended',
    () async {
      final db = fixtures.database();
      final repo = OrderRepository(
        localTransactionTesting: true,
        firestore: db,
        currentUid: () => 'buyer',
      );
      final rows = [fixtures.line('p1', 'seller1')];
      final ids = await fixtures.checkout(repo, rows);
      db.documents['stores/store1']!['operatingStatus'] = 'suspended';
      expect(await fixtures.checkout(repo, rows), ids);
      expect(db.documents['products/p1']!['stock'], 9);
    },
  );
  test(
    'A reused checkout key cannot silently change delivery details',
    () async {
      final db = fixtures.database();
      final repo = OrderRepository(
        localTransactionTesting: true,
        firestore: db,
        currentUid: () => 'buyer',
      );
      await fixtures.checkout(repo, [fixtures.line('p1', 'seller1')]);
      db.documents['orders/stable-request_seller1']!['contactPhone'] =
          'different';
      await expectLater(
        fixtures.checkout(repo, [fixtures.line('p1', 'seller1')]),
        throwsStateError,
      );
      expect(db.documents['products/p1']!['stock'], 9);
    },
  );
  test('Product cannot transact against an unrelated store ID', () async {
    final db = fixtures.database();
    db.documents['products/p1']!['storeId'] = 'unrelated-store';
    await expectLater(
      fixtures.checkout(
        OrderRepository(
          localTransactionTesting: true,
          firestore: db,
          currentUid: () => 'buyer',
        ),
        [fixtures.line('p1', 'seller1')],
      ),
      throwsStateError,
    );
    expect(db.documents['products/p1']!['stock'], 10);
  });
  for (final issue in ['deleted-product', 'new-owner', 'missing-variant']) {
    test(
      'Cancellation blocks $issue without losing reservation evidence',
      () async {
        final db = fixtures.database();
        final repo = OrderRepository(
          localTransactionTesting: true,
          firestore: db,
          currentUid: () => 'buyer',
        );
        final id = (await fixtures.checkout(repo, [
          fixtures.line('p1', 'seller1'),
        ])).single;
        if (issue == 'deleted-product') db.documents.remove('products/p1');
        if (issue == 'new-owner') {
          db.documents['products/p1']!['sellerId'] = 'other';
        }
        if (issue == 'missing-variant') {
          (db.documents['orders/$id']!['items'] as List).first['variantId'] =
              'removed';
        }
        await expectLater(
          repo.updateOrderStatus(orderId: id, newStatus: 'cancelled'),
          throwsStateError,
        );
        expect(db.documents['orders/$id']!['inventoryReserved'], true);
        expect(
          db.documents['orders/$id']!['status'],
          'pending_seller_confirmation',
        );
      },
    );
  }
  for (final issue in ['duplicate-id', 'missing-id', 'negative-stock']) {
    test('Inventory refuses ambiguous/corrupt variant schema: $issue', () {
      final variants = [
        {
          'variantId': issue == 'missing-id' ? '' : 'v',
          'name': 'Túi',
          'price': 100000,
          'stock': issue == 'negative-stock' ? -1 : 10,
        },
        if (issue == 'duplicate-id')
          {'variantId': 'v', 'name': 'Túi 2', 'price': 100000, 'stock': 10},
      ];
      final product = ProductModel.fromMap({
        ...fixtures.rawProduct('seller1'),
        'variants': variants,
      }, 'p1');
      expect(
        () => stockAfterPurchase(product, [
          fixtures.line('p1', 'seller1').copyWith(variantId: 'v'),
        ]),
        throwsStateError,
      );
    });
  }
  test(
    'Quote order preserves agreed notes and all accepted monetary terms',
    () async {
      final db = fixtures.database();
      final quote = seedQuote(db);
      final id = await accept(
        OrderRepository(
          localTransactionTesting: true,
          firestore: db,
          currentUid: () => 'buyer',
        ),
        quote,
      );
      expect(
        db.documents['orders/$id']!['acceptedQuote'],
        quote.latestVersion!.toMap(),
      );
    },
  );
  for (final issue in [
    'wrong-order-buyer',
    'wrong-quote-link',
    'wrong-version',
    'changed-unit',
    'wrong-store',
  ]) {
    test('Quote rejects $issue and never deducts inventory twice', () async {
      final db = fixtures.database();
      final quote = seedQuote(db);
      final repo = OrderRepository(
        localTransactionTesting: true,
        firestore: db,
        currentUid: () => 'buyer',
      );
      if (issue.startsWith('wrong-order') ||
          issue == 'wrong-quote-link' ||
          issue == 'wrong-version') {
        final id = await accept(repo, quote);
        if (issue == 'wrong-order-buyer') {
          db.documents['orders/$id']!['buyerId'] = 'other';
        }
        if (issue == 'wrong-quote-link') {
          db.documents['quote_requests/q']!['orderId'] = 'other';
        }
        if (issue == 'wrong-version') {
          db.documents['quote_requests/q']!['acceptedVersion'] = 1;
        }
      } else {
        db.documents['products/p1']![issue == 'changed-unit'
                ? 'unit'
                : 'storeId'] =
            'changed';
      }
      final stock = db.documents['products/p1']!['stock'];
      await expectLater(accept(repo, quote), throwsStateError);
      expect(db.documents['products/p1']!['stock'], stock);
    });
  }
  for (final issue in [
    'outsider',
    'suspended',
    'hidden-product',
    'wrong-store',
  ]) {
    test('Offer submission rechecks store owner and product: $issue', () async {
      final db = fixtures.database();
      seedQuote(db);
      if (issue == 'suspended') {
        db.documents['stores/store1']!['operatingStatus'] = 'suspended';
      }
      if (issue == 'hidden-product') {
        db.documents['products/p1']!['status'] = 'hidden';
      }
      if (issue == 'wrong-store') {
        db.documents['products/p1']!['storeId'] = 'other';
      }
      final repo = QuoteRepository(
        firestore: db,
        database: NoNetworkDatabase(),
        orderRepository: OrderRepository(
          localTransactionTesting: true,
          firestore: db,
        ),
        currentUid: () => issue == 'outsider' ? 'outsider' : 'seller1',
      );
      await expectLater(
        repo.submitQuoteOffer(
          quoteId: 'q',
          expectedVersion: 2,
          itemPrice: 90000,
          shippingFee: 30000,
          validHours: 24,
          notes: 'Test only',
        ),
        throwsStateError,
      );
      expect(db.documents['quote_requests/q']!['currentVersion'], 2);
    });
  }
}
