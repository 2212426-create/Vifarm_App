import 'package:firebase_database/firebase_database.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:toptop_flutter/features/orders/repositories/order_repository.dart';
import 'package:toptop_flutter/features/quote_requests/repositories/quote_repository.dart';
import 'support/memory_firestore.dart';

class _Database extends Fake implements FirebaseDatabase {}

void main() {
  for (final actor in ['other', 'reader']) {
    for (final changeDuringRead in [false, true]) {
      test(
        'private order/quote reads bind viewer $actor, change=$changeDuringRead',
        () async {
          var uid = actor;
          final db = MemoryFirestore(
            {
              'orders/o': {'buyerId': 'reader', 'sellerId': 'seller'},
              'quote_requests/q': {'buyerId': 'reader', 'sellerId': 'seller'},
            },
            beforeRead: (_) async {
              if (changeDuringRead) uid = 'changed';
            },
          );
          final orders = OrderRepository(
            firestore: db,
            localTransactionTesting: true,
            currentUid: () => uid,
          );
          final quotes = QuoteRepository(
            firestore: db,
            database: _Database(),
            orderRepository: orders,
            currentUid: () => uid,
          );
          if (actor == 'reader' && !changeDuringRead) {
            expect(await orders.watchOrderDetail('o').first, isNotNull);
            expect(await quotes.watchQuoteDetail('q').first, isNotNull);
          } else {
            await expectLater(
              orders.watchOrderDetail('o').first,
              throwsStateError,
            );
            uid = actor;
            await expectLater(
              quotes.watchQuoteDetail('q').first,
              throwsStateError,
            );
          }
          expect(db.commits, 0);
        },
      );
    }
  }
}
