import 'package:flutter_test/flutter_test.dart';
import 'package:toptop_flutter/features/orders/repositories/order_repository.dart';
import 'package:toptop_flutter/features/quote_requests/repositories/quote_repository.dart';
import 'transaction_integrity_test.dart' show NoNetworkDatabase, seedQuote;
import 'marketplace_transactions_test.dart' as fixtures;

void main() {
  test(
    'seller cannot accept buyer quote and expired quote is rejected before order',
    () async {
      final db = fixtures.database();
      seedQuote(db);
      final quote = QuoteRepository(
        firestore: db,
        database: NoNetworkDatabase(),
        currentUid: () => 'seller1',
        orderRepository: OrderRepository(
          localTransactionTesting: true,
          firestore: db,
          currentUid: () => 'seller1',
        ),
      );
      final version =
          (db.documents['quote_requests/q']!['versions'] as List).last as Map;
      await expectLater(
        quote.acceptQuoteOffer(
          quoteId: 'q',
          expectedVersion: version['version'] as int,
          deliveryAddress: 'QA',
          contactPhone: '0900000000',
        ),
        throwsStateError,
      );

    final expired = <String, dynamic>{...Map<String, dynamic>.from(version), 'validUntil': 1};
      db.documents['quote_requests/q']!['versions'] = [expired];
      final buyer = QuoteRepository(
        firestore: db,
        database: NoNetworkDatabase(),
        currentUid: () => 'buyer',
        orderRepository: OrderRepository(
          localTransactionTesting: true,
          firestore: db,
          currentUid: () => 'buyer',
        ),
      );
      await expectLater(
        buyer.acceptQuoteOffer(
          quoteId: 'q',
          expectedVersion: expired['version'] as int,
          deliveryAddress: 'QA',
          contactPhone: '0900000000',
        ),
        throwsStateError,
      );
    },
  );
}
