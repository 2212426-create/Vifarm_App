import 'package:flutter_test/flutter_test.dart';
import 'package:toptop_flutter/features/cart/models/cart_model.dart';
import 'package:toptop_flutter/features/cart/models/cart_validation.dart';
import 'package:toptop_flutter/features/orders/models/order_policy.dart';
import 'package:toptop_flutter/features/orders/repositories/order_repository.dart';
import 'package:toptop_flutter/features/products/models/product_model.dart';
import 'package:toptop_flutter/features/quote_requests/models/quote_model.dart';
import 'support/memory_firestore.dart';

Map<String, dynamic> rawProduct(
  String seller, {
  num stock = 10,
  int price = 100000,
}) => {
  'sellerId': seller,
  'name': 'Dâu sấy',
  'description': '',
  'category': 'Nông sản',
  'region': 'Lâm Đồng',
  'status': 'active',
  'moderationStatus': 'approved',
  'saleType': 'fixed_price',
  'unit': 'kg',
  'stock': stock,
  'listedPrice': price,
  'createdAt': 1,
};
CartItemModel line(
  String id,
  String seller, {
  double quantity = 1,
  int price = 100000,
}) => CartItemModel(
  cartItemId: '${id}_default',
  productId: id,
  sellerId: seller,
  sellerName: 'Nhà vườn',
  productName: 'Dâu sấy',
  saleType: 'fixed_price',
  unitPrice: price,
  quantity: quantity,
  isValidated: true,
);
MemoryFirestore database({bool secondSeller = false}) {
  final rows = [line('p1', 'seller1'), if (secondSeller) line('p2', 'seller2')];
  return MemoryFirestore({
    'products/p1': rawProduct('seller1'),
    'stores/store1': {
      'ownerId': 'seller1',
      'storeName': 'Vườn 1',
      'status': 'approved',
      'operatingStatus': 'active',
      'shippingConfiguration': {
        'methods': [
          {'id': 'standard', 'name': 'Giao hàng tiêu chuẩn', 'fee': 30000},
        ],
        'provinces': ['*'],
      },
    },
    if (secondSeller) 'products/p2': rawProduct('seller2'),
    if (secondSeller)
      'stores/store2': {
        'ownerId': 'seller2',
        'storeName': 'Vườn 2',
        'status': 'approved',
        'operatingStatus': 'active',
        'shippingConfiguration': {
          'methods': [
            {'id': 'standard', 'name': 'Giao hàng tiêu chuẩn', 'fee': 30000},
          ],
          'provinces': ['*'],
        },
      },
    'carts/buyer': {'items': rows.map((item) => item.toMap()).toList()},
  });
}

Future<List<String>> checkout(OrderRepository repo, List<CartItemModel> rows) =>
    repo.createOrdersFromCart(
      buyerId: 'buyer',
      buyerName: 'Người mua',
      contactPhone: '0900000000',
      deliveryAddress: 'Đà Lạt',
      cartGroups: [
        for (final item in rows)
          CartGroupModel(
            sellerId: item.sellerId,
            sellerName: item.sellerName,
            items: [item],
          ),
      ],
      deliveryAddressSnapshot: const {'province': 'Lâm Đồng'},
      checkoutId: 'stable-request',
    );

void main() {
  test(
    'A quote accepts once with atomic inventory reservation and a stable order ID',
    () async {
      final db = database();
      db.documents['products/p1']!['saleType'] = 'quote_required';
      final offer = QuoteVersionModel(
        version: 2,
        itemPrice: 90000,
        shippingFee: 30000,
        grandTotal: 120000,
        validUntil: DateTime.now().millisecondsSinceEpoch + 3600000,
        createdAt: 1,
      );
      final quote = QuoteRequestModel(
        id: 'q',
        buyerId: 'buyer',
        sellerId: 'seller1',
        productId: 'p1',
        productName: 'Dâu sấy',
        quantity: 1,
        currentVersion: 2,
        status: 'quoted',
        versions: [offer],
        createdAt: 1,
        updatedAt: 1,
      );
      db.documents['quote_requests/q'] = quote.toMap();
      final repo = OrderRepository(
        localTransactionTesting: true,
        firestore: db,
        currentUid: () => 'buyer',
      );
      final id = await repo.createOrderFromQuote(
        quote: quote,
        version: offer,
        deliveryAddress: 'Đà Lạt',
        deliveryAddressSnapshot: const {'province': 'Lâm Đồng'},
        contactPhone: '0900000000',
      );
      expect(
        await repo.createOrderFromQuote(
          quote: quote,
          version: offer,
          deliveryAddress: 'Đà Lạt',
          deliveryAddressSnapshot: const {'province': 'Lâm Đồng'},
          contactPhone: '0900000000',
        ),
        id,
      );
      expect(db.documents['products/p1']!['stock'], 9);
      expect(db.documents['quote_requests/q']!['status'], 'accepted');
      expect(db.documents['orders/$id']!['inventoryReserved'], true);
    },
  );
  test(
    'Historic orders without reservation evidence cannot inflate stock when cancelled',
    () async {
      final db = database();
      final repo = OrderRepository(
        localTransactionTesting: true,
        firestore: db,
        currentUid: () => 'buyer',
      );
      final id = (await checkout(repo, [line('p1', 'seller1')])).single;
      db.documents['orders/$id']!.remove('inventoryReserved');
      await expectLater(
        repo.updateOrderStatus(orderId: id, newStatus: 'cancelled'),
        throwsStateError,
      );
      expect(db.documents['products/p1']!['stock'], 9);
      expect(
        db.documents['orders/$id']!['status'],
        'pending_seller_confirmation',
      );
    },
  );
  test(
    'Multi-seller checkout reads everything first and atomically commits snapshots, stock and cart',
    () async {
      final db = database(secondSeller: true);
      final repo = OrderRepository(
        localTransactionTesting: true,
        firestore: db,
        currentUid: () => 'buyer',
      );
      final ids = await checkout(repo, [
        line('p1', 'seller1'),
        line('p2', 'seller2'),
      ]);
      expect(ids, hasLength(2));
      expect(db.documents['products/p1']!['stock'], 9);
      expect(db.documents['products/p2']!['stock'], 9);
      expect(db.documents['carts/buyer']!['items'], isEmpty);
      expect(db.documents['orders/${ids.first}']!['grandTotal'], 130000);
      expect(
        db.documents['orders/${ids.first}']!['items'][0]['productName'],
        'Dâu sấy',
      );
    },
  );
  test(
    'An acknowledged checkout retry reuses IDs and never deducts twice',
    () async {
      final db = database();
      final repo = OrderRepository(
        localTransactionTesting: true,
        firestore: db,
        currentUid: () => 'buyer',
      );
      final first = await checkout(repo, [line('p1', 'seller1')]);
      expect(await checkout(repo, [line('p1', 'seller1')]), first);
      expect(db.documents['products/p1']!['stock'], 9);
      expect(
        db.documents.keys.where((key) => key.startsWith('orders/')),
        hasLength(1),
      );
    },
  );
  for (final failure in [
    'commit',
    'price',
    'stock',
    'deleted',
    'hidden',
    'store',
  ]) {
    test(
      '$failure failure retains every cart line and creates no partial orders',
      () async {
        final db = database(secondSeller: true);
        if (failure == 'commit') db.rejectCommit = true;
        if (failure == 'price') {
          db.documents['products/p2']!['listedPrice'] = 200000;
        }
        if (failure == 'stock') db.documents['products/p2']!['stock'] = 0;
        if (failure == 'deleted') db.documents.remove('products/p2');
        if (failure == 'hidden') {
          db.documents['products/p2']!['status'] = 'hidden';
        }
        if (failure == 'store') {
          db.documents['stores/store2']!['operatingStatus'] = 'suspended';
        }
        final repo = OrderRepository(
          localTransactionTesting: true,
          firestore: db,
          currentUid: () => 'buyer',
        );
        await expectLater(
          checkout(repo, [line('p1', 'seller1'), line('p2', 'seller2')]),
          throwsStateError,
        );
        expect(db.documents['carts/buyer']!['items'], hasLength(2));
        expect(db.documents['products/p1']!['stock'], 10);
        expect(
          db.documents.keys.where((key) => key.startsWith('orders/')),
          isEmpty,
        );
      },
    );
  }
  test(
    'Cancellation restores once; unauthorized state transitions fail',
    () async {
      final db = database();
      var uid = 'buyer';
      final repo = OrderRepository(
        localTransactionTesting: true,
        firestore: db,
        currentUid: () => uid,
      );
      final id = (await checkout(repo, [line('p1', 'seller1')])).single;
      uid = 'outsider';
      await expectLater(
        repo.updateOrderStatus(orderId: id, newStatus: 'shipping'),
        throwsStateError,
      );
      uid = 'buyer';
      await expectLater(
        repo.updateOrderStatus(orderId: id, newStatus: 'shipping'),
        throwsStateError,
      );
      await repo.updateOrderStatus(orderId: id, newStatus: 'cancelled');
      await repo.updateOrderStatus(orderId: id, newStatus: 'cancelled');
      expect(db.documents['products/p1']!['stock'], 10);
    },
  );
  test(
    'Decimal quantity and variant inventory are never truncated or clamped',
    () {
      final product = ProductModel.fromMap({
        ...rawProduct('seller'),
        'stock': 2.5,
        'isDecimalAllowed': true,
        'minOrderQuantity': 0.5,
        'quantityStep': 0.25,
        'variants': [
          {'variantId': 'bag', 'name': 'Túi', 'price': 100000, 'stock': 2.5},
        ],
      }, 'p');
      final item = line(
        'p',
        'seller',
        quantity: 0.75,
      ).copyWith(variantId: 'bag');
      expect(stockAfterPurchase(product, [item])['variants'][0]['stock'], 1.75);
      expect(
        () => stockAfterPurchase(product, [item.copyWith(quantity: 3)]),
        throwsStateError,
      );
      expect(quantityIssue(product, 0.6), isNotNull);
    },
  );
  test(
    'Quantity validation matches minimum-based API increments and bounds',
    () {
      ProductModel product({
        double min = 0.3,
        double step = 0.2,
        num stock = 3,
      }) => ProductModel(
        id: 'p',
        sellerId: 'seller',
        name: 'Fixture',
        description: '',
        category: '',
        region: '',
        createdAt: 1,
        isDecimalAllowed: true,
        minOrderQuantity: min,
        quantityStep: step,
        stock: stock,
      );
      for (final quantity in [0.3, 0.5, 0.7, 0.3 + 3 * 0.2]) {
        expect(quantityIssue(product(), quantity), isNull);
      }
      for (final quantity in [0.2, 0.4, 0.6, 1e9 + 1, double.nan]) {
        expect(quantityIssue(product(), quantity), isNotNull);
      }
      for (final invalid in [0.0, -1.0, double.nan, double.infinity]) {
        expect(quantityIssue(product(min: invalid), 0.5), isNotNull);
        expect(quantityIssue(product(step: invalid), 0.5), isNotNull);
        expect(quantityIssue(product(stock: invalid), 0.5), isNotNull);
      }
    },
  );
  test(
    'Legacy malformed cart entries are isolated and preserved for explicit removal',
    () {
      final items = CartItemModel.parseItems([
        {
          'productId': 'p',
          'sellerId': 's',
          'unitPrice': '120000',
          'quantity': '1.5',
        },
        'broken',
      ]);
      expect(items.first.unitPrice, 120000);
      expect(items.first.quantity, 1.5);
      expect(items.last.isAvailable, false);
      expect(items.last.toStoredValue(), 'broken');
      expect(validateCartItem(items.first, null).canCheckout, false);
    },
  );
  test('Order state policy respects actor and terminal status', () {
    expect(
      canTransitionOrder('confirmed', 'shipping', buyer: false, seller: true),
      true,
    );
    expect(
      canTransitionOrder('confirmed', 'completed', buyer: false, seller: true),
      false,
    );
    expect(
      canTransitionOrder('completed', 'cancelled', buyer: true, seller: false),
      false,
    );
  });
  for (final failure in ['commit', 'expired', 'replaced', 'wrong-user']) {
    test(
      'Quote $failure does not leave accepted status or deduct inventory',
      () async {
        final db = database();
        db.documents['products/p1']!['saleType'] = 'quote_required';
        final offer = QuoteVersionModel(
          version: 2,
          itemPrice: 90000,
          shippingFee: 30000,
          grandTotal: 120000,
          validUntil:
              DateTime.now().millisecondsSinceEpoch +
              (failure == 'expired' ? -1000 : 3600000),
          createdAt: 1,
        );
        final quote = QuoteRequestModel(
          id: 'q',
          buyerId: 'buyer',
          sellerId: 'seller1',
          productId: 'p1',
          productName: 'Dâu sấy',
          quantity: 1,
          currentVersion: 2,
          status: 'quoted',
          versions: [offer],
          createdAt: 1,
          updatedAt: 1,
        );
        db.documents['quote_requests/q'] = quote.toMap();
        if (failure == 'commit') db.rejectCommit = true;
        final repo = OrderRepository(
          localTransactionTesting: true,
          firestore: db,
          currentUid: () => failure == 'wrong-user' ? 'outsider' : 'buyer',
        );
        final expected = failure == 'replaced'
            ? QuoteVersionModel(
                version: 1,
                itemPrice: 90000,
                shippingFee: 30000,
                grandTotal: 120000,
                validUntil: offer.validUntil,
                createdAt: 1,
              )
            : offer;
        await expectLater(
          repo.createOrderFromQuote(
            quote: quote,
            version: expected,
            deliveryAddress: 'Đà Lạt',
            deliveryAddressSnapshot: const {'province': 'Lâm Đồng'},
            contactPhone: '0900000000',
          ),
          throwsStateError,
        );
        expect(db.documents['quote_requests/q']!['status'], 'quoted');
        expect(db.documents['products/p1']!['stock'], 10);
        expect(db.documents.containsKey('orders/quote_q'), false);
      },
    );
  }
}
