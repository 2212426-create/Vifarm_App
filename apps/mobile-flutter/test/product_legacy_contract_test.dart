import 'package:flutter_test/flutter_test.dart';
import 'package:toptop_flutter/features/products/models/product_model.dart';
import 'package:toptop_flutter/features/cart/models/cart_validation.dart';
import 'package:toptop_flutter/features/products/repositories/product_repository.dart';
import 'marketplace_transactions_test.dart' as fixtures;

void main() {
  test(
    'legacy variant structures stay readable but cannot be mistaken for no variants',
    () {
      for (final variants in [
        <String, dynamic>{},
        'legacy',
        [null],
        [
          {'price': 100, 1: 'bad key'},
        ],
      ]) {
        final product = ProductModel.fromMap({'variants': variants});
        expect(product.requiresVariantReconciliation, true);
        expect(quantityIssue(product, 1, checkStock: false), isNotNull);
      }
    },
  );
  test(
    'editing readable malformed legacy product cannot erase its original variants',
    () async {
      final db = fixtures.database();
      db.documents['products/p1']!['variants'] = 'legacy';
      final original = ProductModel.fromMap(db.documents['products/p1']!, 'p1');
      final edited = ProductModel.fromMap({
        ...original.toMap(),
        'description': 'Edited',
      }, 'p1');
      await expectLater(
        ProductRepository(
          firestore: db,
          currentUid: () => 'seller1',
        ).saveProduct(edited, expectedProduct: original),
        throwsStateError,
      );
      expect(db.documents['products/p1']!['variants'], 'legacy');
      expect(db.commits, 0);
    },
  );
  test(
    'legacy fractional or unsafe prices are not silently truncated into a new price',
    () {
      for (final price in [1.5, '1.5', -1, double.infinity, 9007199254740992]) {
        expect(
          () => ProductModel.fromMap({'listedPrice': price}),
          throwsStateError,
        );
        expect(
          () => ProductVariantModel.fromMap({'price': price}),
          throwsStateError,
        );
      }
    },
  );
  test(
    'valid legacy numeric strings and absent optional variants still decode',
    () {
      final p = ProductModel.fromMap({
        'price': '1000',
        'quantity': '2.5',
        'seller_id': 'seller',
      });
      expect(p.listedPrice, 1000);
      expect(p.stock, 2.5);
      expect(p.variants, isEmpty);
      expect(p.sellerId, 'seller');
    },
  );
}
