import 'dart:async';
import 'package:flutter_test/flutter_test.dart';
import 'package:toptop_flutter/core/services/application_api.dart';
import 'package:toptop_flutter/core/utils/commerce_quantity.dart';
import 'package:toptop_flutter/features/orders/repositories/order_repository.dart';
import 'package:toptop_flutter/features/quote_requests/repositories/quote_repository.dart';
import 'marketplace_transactions_test.dart' as fixtures;
import 'transaction_integrity_test.dart' show NoNetworkDatabase, seedQuote;

class ActionApi extends ApplicationApi {
  bool supported = true;
  bool failAck = false;
  Completer<void>? waiting;
  final requests = <Map<String, dynamic>>[];
  @override
  Future<Map<String, dynamic>> get(String path) async => {
    'capabilities': {'quoteActionPreimages': supported},
  };
  @override
  Future<Map<String, dynamic>> post(
    String path,
    Map<String, dynamic> body, {
    Duration timeout = const Duration(seconds: 15),
  }) async {
    requests.add(Map.of(body));
    if (waiting != null) await waiting!.future;
    if (failAck) throw StateError('Acknowledgement unavailable');
    return {'status': 'rejected'};
  }
}

void main() {
  test(
    'quantity labels preserve fractional steps rather than rounding to one decimal',
    () {
      for (final value in [0.25, 0.05, 1.125, 0.001]) {
        expect(commerceQuantity(value), value.toString());
      }
      expect(commerceQuantity(2.0), '2');
    },
  );
  test(
    'stale seller offer cannot overwrite a later negotiation; exact retry adds no version',
    () async {
      final db = fixtures.database();
      seedQuote(db);
      db.documents['products/p1']!['saleType'] = 'quote_required';
      final repo = QuoteRepository(
        firestore: db,
        database: NoNetworkDatabase(),
        currentUid: () => 'seller1',
        orderRepository: OrderRepository(
          firestore: db,
          currentUid: () => 'seller1',
          localTransactionTesting: true,
        ),
      );
      Future<void> offer(int version, int price) => repo.submitQuoteOffer(
        quoteId: 'q',
        expectedVersion: version,
        itemPrice: price,
        shippingFee: 30000,
        validHours: 24,
        notes: 'Điều kiện thực tế',
      );
      await offer(2, 80000);
      final saved = Map<String, dynamic>.from(
        db.documents['quote_requests/q']!,
      );
      await offer(2, 80000);
      expect(db.documents['quote_requests/q'], saved);
      await expectLater(offer(2, 85000), throwsStateError);
      expect(db.documents['quote_requests/q'], saved);
      await offer(3, 85000);
      expect(db.documents['quote_requests/q']!['currentVersion'], 4);
    },
  );
  test(
    'reject keeps the same bounded request ID after an uncertain ACK and coalesces clicks',
    () async {
      final db = fixtures.database(), api = ActionApi()..failAck = true;
      final repo = QuoteRepository(
        firestore: db,
        database: NoNetworkDatabase(),
        currentUid: () => 'buyer',
        api: api,
        orderRepository: OrderRepository(
          firestore: db,
          currentUid: () => 'buyer',
          localTransactionTesting: true,
        ),
      );
      Future<void> reject() => repo.rejectQuote(
        quoteId: 'q',
        expectedVersion: 2,
        expectedStatus: 'quoted',
      );
      await expectLater(reject(), throwsStateError);
      api.failAck = false;
      api.waiting = Completer<void>();
      final first = reject(), second = reject();
      expect(identical(first, second), isTrue);
      api.waiting!.complete();
      await Future.wait([first, second]);
      expect(api.requests, hasLength(2));
      expect(api.requests[0], api.requests[1]);
      expect(api.requests[0]['expectedVersion'], 2);
      expect(api.requests[0]['expectedStatus'], 'quoted');
      expect(
        (api.requests[0]['requestId'] as String).length,
        lessThanOrEqualTo(128),
      );
    },
  );
  test('obsolete API and changed UID cannot send rejection', () async {
    final db = fixtures.database(), api = ActionApi()..supported = false;
    var uid = 'buyer';
    final repo = QuoteRepository(
      firestore: db,
      database: NoNetworkDatabase(),
      currentUid: () => uid,
      api: api,
      orderRepository: OrderRepository(
        firestore: db,
        currentUid: () => uid,
        localTransactionTesting: true,
      ),
    );
    await expectLater(
      repo.rejectQuote(
        quoteId: 'q',
        expectedVersion: 2,
        expectedStatus: 'quoted',
      ),
      throwsStateError,
    );
    expect(api.requests, isEmpty);
    api.supported = true;
    final action = repo.rejectQuote(
      quoteId: 'q',
      expectedVersion: 2,
      expectedStatus: 'quoted',
    );
    uid = 'other';
    await expectLater(action, throwsStateError);
    expect(api.requests, isEmpty);
  });
}
