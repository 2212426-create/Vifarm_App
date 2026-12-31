// Repository/widget regression with local I/O doubles. Emulator contract and
// authorized Android journeys are separate acceptance layers.
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_database/firebase_database.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:toptop_flutter/features/auth/providers/auth_provider.dart';
import 'package:toptop_flutter/features/cart/models/cart_model.dart';
import 'package:toptop_flutter/features/delivery/layouts/addresses_screen.dart';
import 'package:toptop_flutter/features/delivery/models/delivery_address_model.dart';
import 'package:toptop_flutter/features/delivery/models/shipping_configuration.dart';
import 'package:toptop_flutter/features/delivery/repositories/delivery_repository.dart';
import 'package:toptop_flutter/features/orders/models/order_policy.dart';
import 'package:toptop_flutter/features/orders/repositories/order_repository.dart';
import 'package:toptop_flutter/features/profile/repositories/profile_repository.dart';
import 'package:toptop_flutter/core/services/application_api.dart';
import 'marketplace_stabilization_test.dart' show TestBuyer;
import 'marketplace_transactions_test.dart' as fixtures;
import 'support/memory_firestore.dart';

class NoDatabase implements FirebaseDatabase {
  @override
  dynamic noSuchMethod(Invocation invocation) => throw StateError('No network');
}

class RecordingOrderApi extends ApplicationApi {
  final List<String> paths = [];

  @override
  Future<Map<String, dynamic>> post(
    String path,
    Map<String, dynamic> body, {
    Duration timeout = const Duration(seconds: 15),
  }) async {
    paths.add(path);
    if (path == '/v1/checkout') {
      expect(body['requestId'], 'stable-request');
      expect(body['items'], hasLength(1));
      return {
        'orderIds': ['server-order'],
      };
    }
    expect(body['status'], 'completed');
    return {'status': 'completed'};
  }
}

class StatusAttemptApi extends ApplicationApi {
  final requests = <Map<String, dynamic>>[];
  bool loseAck = false;
  @override
  Future<Map<String, dynamic>> post(
    String path,
    Map<String, dynamic> body, {
    Duration timeout = const Duration(seconds: 15),
  }) async {
    requests.add(Map.of(body));
    if (loseAck) {
      loseAck = false;
      throw StateError('Committed but ACK lost');
    }
    return {'status': body['status']};
  }
}

DeliveryAddressModel address(String id, {bool isDefault = true}) =>
    DeliveryAddressModel(
      id: id,
      userId: 'buyer',
      recipientName: 'Test only',
      phone: '0900000000',
      province: 'Lâm Đồng',
      district: '',
      ward: 'Test ward',
      detailAddress: 'Test only',
      isDefault: isDefault,
      createdAt: 1,
      updatedAt: 1,
    );
Map<String, dynamic> config({
  int fee = 17000,
  String method = 'seller_delivery',
}) => {
  'methods': [
    {'id': method, 'name': 'Test configured delivery', 'fee': fee},
  ],
  'provinces': ['Lâm Đồng'],
  'pickupAddress': 'Test farm',
  'conditions': 'Seller terms',
  'revision': 10,
};
CartGroupModel fixturesGroup(CartItemModel item) => CartGroupModel(
  sellerId: item.sellerId,
  sellerName: item.sellerName,
  items: [item],
);

void main() {
  test(
    'Order actions retry one ID but a later delivery attempt has a new ID and snapshot',
    () async {
      final db = MemoryFirestore({});
      final api = StatusAttemptApi()..loseAck = true;
      var uid = 'seller';
      final repo = OrderRepository(
        firestore: db,
        currentUid: () => uid,
        api: api,
      );
      await expectLater(
        repo.updateOrderStatus(
          orderId: 'o',
          newStatus: 'shipping',
          expectedUpdatedAt: 10,
        ),
        throwsStateError,
      );
      await repo.updateOrderStatus(
        orderId: 'o',
        newStatus: 'shipping',
        expectedUpdatedAt: 10,
      );
      expect(api.requests[0]['requestId'], api.requests[1]['requestId']);
      await repo.updateOrderStatus(
        orderId: 'o',
        newStatus: 'delivery_failed',
        expectedUpdatedAt: 20,
      );
      await repo.updateOrderStatus(
        orderId: 'o',
        newStatus: 'shipping',
        expectedUpdatedAt: 30,
      );
      expect(
        api.requests.last['requestId'],
        isNot(api.requests.first['requestId']),
      );
      expect(api.requests.last['expectedUpdatedAt'], 30);
      uid = 'other';
      await repo.updateOrderStatus(
        orderId: 'o',
        newStatus: 'shipping',
        expectedUpdatedAt: 30,
      );
      expect(
        api.requests.last['requestId'],
        isNot(api.requests[3]['requestId']),
      );
      expect(db.commits, 0);
    },
  );
  test(
    'Seller delivery terms allow disabled pickup and blank optional fields without invented values',
    () async {
      final db = MemoryFirestore({
        'stores/s': {'ownerId': 'seller', 'status': 'approved'},
      });
      final data = <String, dynamic>{
        'methods': [
          {'id': 'standard', 'name': 'Giao hàng tiêu chuẩn', 'fee': 200000},
          {'id': 'local_express', 'name': 'Giao nhanh nội vùng', 'fee': 5000},
          {'id': 'seller_delivery', 'name': 'Nhà vườn tự giao', 'fee': 40000},
        ],
        'provinces': ['Lâm Đồng'],
        'pickupAddress': '',
        'conditions': '',
        'preparationTime': '',
        'revision': 1,
      };
      final repo = DeliveryRepository(
        firestore: db,
        currentUid: () => 'seller',
      );
      await repo.saveShipping(
        's',
        ShippingConfiguration.fromMap(data),
        expectedRevision: 0,
      );
      final saved = db.documents['stores/s']!['shippingConfiguration'] as Map;
      expect((saved['methods'] as List).map((m) => m['fee']), [
        200000,
        5000,
        40000,
      ]);
      expect(saved['pickupAddress'], '');
      expect(saved['conditions'], '');
      expect(saved['preparationTime'], '');
      expect(
        ShippingConfiguration.fromMap(
          data,
        ).available('Lâm Đồng').map((m) => m.baseFee),
        [200000, 5000, 40000],
      );
      final free = {
        ...data,
        'methods': [
          {'id': 'standard', 'name': 'Miễn phí', 'fee': 0},
        ],
        'revision': 2,
      };
      await repo.saveShipping(
        's',
        ShippingConfiguration.fromMap(free),
        expectedRevision: 1,
      );
      await expectLater(
        repo.saveShipping(
          's',
          ShippingConfiguration.fromMap(data),
          expectedRevision: 1,
        ),
        throwsStateError,
      );
      final after = db.documents['stores/s']!['shippingConfiguration'] as Map;
      expect(after['revision'], 2);
      expect((after['methods'] as List).single['fee'], 0);
    },
  );

  test('Shipping rejects no enabled methods and blank delivery regions', () {
    expect(
      () => ShippingConfiguration.fromMap({...config(), 'methods': []}),
      throwsStateError,
    );
    expect(
      () => ShippingConfiguration.fromMap({
        ...config(),
        'provinces': ['  '],
      }),
      throwsStateError,
    );
  });
  test(
    'Stale seller settings cannot overwrite another shipping revision',
    () async {
      final db = MemoryFirestore({
        'stores/s': {'ownerId': 'seller', 'shippingConfiguration': config()},
      });
      final repo = DeliveryRepository(
        firestore: db,
        currentUid: () => 'seller',
      );
      await expectLater(
        repo.saveShipping(
          's',
          ShippingConfiguration.fromMap(config(fee: 22000)),
          expectedRevision: 9,
        ),
        throwsStateError,
      );
      expect(db.commits, 0);
      expect(
        (db.documents['stores/s']!['shippingConfiguration'] as Map)['revision'],
        10,
      );
    },
  );
  test(
    'Address default change and target save rollback as one transaction',
    () async {
      final db = MemoryFirestore({
        'users/buyer': {'role': 'user', 'defaultDeliveryAddressId': 'old'},
        'users/buyer/addresses/old': address('old').toMap(),
      });
      final repo = DeliveryRepository(firestore: db, currentUid: () => 'buyer');
      db.rejectCommit = true;
      await expectLater(repo.saveAddress(address('new')), throwsStateError);
      expect(db.documents['users/buyer/addresses/old']!['isDefault'], true);
      expect(db.documents.containsKey('users/buyer/addresses/new'), false);
      db.rejectCommit = false;
      await repo.saveAddress(address('new'));
      expect(db.documents['users/buyer/addresses/old']!['isDefault'], false);
      expect(db.documents['users/buyer/addresses/new']!['isDefault'], true);
      expect(db.documents['users/buyer']!['role'], 'user');
      expect(db.documents['users/buyer']!['defaultDeliveryAddressId'], 'new');
    },
  );
  test('Nonexistent default selection cannot clear previous default', () async {
    final db = MemoryFirestore({
      'users/buyer': {'defaultDeliveryAddressId': 'old'},
    });
    await expectLater(
      DeliveryRepository(
        firestore: db,
        currentUid: () => 'buyer',
      ).setDefaultAddress('buyer', 'missing'),
      throwsStateError,
    );
    expect(db.commits, 0);
  });
  test('Private address actor is checked before any read/write', () async {
    final db = MemoryFirestore({});
    final repo = DeliveryRepository(firestore: db, currentUid: () => 'other');
    expect(() => repo.watchUserAddresses('buyer'), throwsStateError);
    await expectLater(repo.saveAddress(address('a')), throwsStateError);
    expect(db.commits, 0);
  });
  test('Shipping methods require seller config and destination coverage', () {
    final parsed = ShippingConfiguration.fromMap(config());
    expect(parsed.available('Lâm Đồng').single.baseFee, 17000);
    expect(parsed.available('Hà Nội'), isEmpty);
    expect(parsed.available(null), isEmpty);
    expect(
      () => ShippingConfiguration.fromMap(config(fee: -1)),
      throwsStateError,
    );
  });
  test('Fractional shipping fee is rejected without rounding', () {
    final value = config();
    (value['methods'] as List).first['fee'] = 12.5;
    expect(() => ShippingConfiguration.fromMap(value), throwsStateError);
  });
  test('Farm pickup is available without inventing a delivery address', () {
    final parsed = ShippingConfiguration.fromMap(
      config(method: 'farm_pickup', fee: 0),
    );
    expect(parsed.available(null).single.id, 'farm_pickup');
    expect(parsed.pickupAddress, 'Test farm');
  });
  test('Buyer cannot change seller shipping config', () async {
    final db = MemoryFirestore({
      'stores/s': {'ownerId': 'seller'},
    });
    final repo = DeliveryRepository(firestore: db, currentUid: () => 'buyer');
    await expectLater(
      repo.saveShipping('s', ShippingConfiguration.fromMap(config())),
      throwsStateError,
    );
    expect(db.commits, 0);
  });
  test(
    'Normal repository delegates checkout and status to API without client stock writes',
    () async {
      final db = fixtures.database();
      final api = RecordingOrderApi();
      final repo = OrderRepository(
        firestore: db,
        currentUid: () => 'buyer',
        api: api,
      );
      expect(await fixtures.checkout(repo, [fixtures.line('p1', 'seller1')]), [
        'server-order',
      ]);
      await repo.updateOrderStatus(orderId: 'anything', newStatus: 'completed');
      expect(api.paths, ['/v1/checkout', '/v1/orders/anything/status']);
      expect(db.commits, 0);
      expect(db.documents['products/p1']!['stock'], 10);
    },
  );
  test(
    'Local checkout validates configured fee and freezes shipping terms',
    () async {
      final db = fixtures.database();
      db.documents['stores/store1']!['shippingConfiguration'] = config();
      final repo = OrderRepository(
        firestore: db,
        currentUid: () => 'buyer',
        localTransactionTesting: true,
      );
      final item = fixtures.line('p1', 'seller1');
      final ids = await repo.createOrdersFromCart(
        buyerId: 'buyer',
        buyerName: 'Test',
        contactPhone: '0900000000',
        deliveryAddress: address('a').fullAddress,
        deliveryAddressSnapshot: address('a').toMap(),
        buyerNote: 'Test note',
        cartGroups: [fixturesGroup(item)],
        selectedShippingMethods: {'seller1': 'seller_delivery'},
        checkoutId: 'configured',
      );
      final stored = db.documents['orders/${ids.single}']!;
      expect(stored['shippingFee'], 17000);
      expect(stored['grandTotal'], 117000);
      expect(stored['buyerNote'], 'Test note');
      expect(stored['status'], 'pending_seller_confirmation');
      db.documents['stores/store1']!['shippingConfiguration'] = config(
        fee: 99000,
      );
      expect((stored['shippingConditionsSnapshot'] as Map)['revision'], 10);
      expect(stored['shippingFee'], 17000);
    },
  );
  test(
    'Follow uses route owner IDs and no cross-user counter writes',
    () async {
      final db = MemoryFirestore({
        'profiles/a': {'username': 'A'},
        'profiles/b': {'username': 'B'},
      });
      final repo = ProfileRepository(
        firestore: db,
        database: NoDatabase(),
        currentUid: () => 'a',
      );
      await repo.followUser(
        currentUid: 'a',
        targetUid: 'b',
        currentUsername: 'A',
      );
      await repo.followUser(
        currentUid: 'a',
        targetUid: 'b',
        currentUsername: 'A',
      );
      expect(
        db.documents.keys
            .where((p) => p.startsWith('profiles/a/following/'))
            .length,
        1,
      );
      expect((await repo.getFollowing('a')).single.userId, 'b');
      expect((await repo.getFollowers('b')).single.userId, 'a');
      expect(db.documents['profiles/b']!.containsKey('followers'), false);
      await repo.unfollowUser(currentUid: 'a', targetUid: 'b');
      expect(await repo.getFollowing('a'), isEmpty);
    },
  );
  test('Follow rollback keeps both relationship mirrors unchanged', () async {
    final db = MemoryFirestore({
      'profiles/b': {'username': 'B'},
    })..rejectCommit = true;
    final repo = ProfileRepository(
      firestore: db,
      database: NoDatabase(),
      currentUid: () => 'a',
    );
    await expectLater(
      repo.followUser(currentUid: 'a', targetUid: 'b', currentUsername: 'A'),
      throwsStateError,
    );
    expect(db.documents.containsKey('profiles/a/following/b'), false);
    expect(db.documents.containsKey('profiles/b/followers/a'), false);
  });
  test(
    'Deleted profile remains an explicit row instead of erasing valid users',
    () async {
      final db = MemoryFirestore({
        'profiles/a/following/b': {'userID': 'wrong-legacy-field'},
        'profiles/a/following/deleted': {},
        'profiles/b': {'username': 'B', 'userId': 'wrong'},
      });
      final repo = ProfileRepository(
        firestore: db,
        database: NoDatabase(),
        currentUid: () => 'a',
      );
      final users = await repo.getFollowing('a');
      expect(users.first.userId, 'b');
      expect(users.last.fullname, 'Tài khoản không còn tồn tại');
    },
  );
  test(
    'Pickup never ships; completion needs buyer receipt; dispatched cancel cannot restock',
    () {
      expect(
        canTransitionOrder(
          'preparing',
          'shipping',
          buyer: false,
          seller: true,
          pickup: true,
        ),
        false,
      );
      expect(
        canTransitionOrder(
          'preparing',
          'ready_for_pickup',
          buyer: false,
          seller: true,
          pickup: true,
        ),
        true,
      );
      expect(
        canTransitionOrder(
          'ready_for_pickup',
          'delivered',
          buyer: false,
          seller: true,
          pickup: true,
        ),
        true,
      );
      expect(
        canTransitionOrder('shipping', 'completed', buyer: true, seller: false),
        false,
      );
      expect(
        canTransitionOrder(
          'delivered',
          'completed',
          buyer: false,
          seller: true,
        ),
        false,
      );
      expect(
        canTransitionOrder('shipping', 'cancelled', buyer: true, seller: false),
        false,
      );
      expect(
        canTransitionOrder(
          'delivery_failed',
          'shipping',
          buyer: false,
          seller: true,
        ),
        true,
      );
    },
  );
  testWidgets(
    'Address entry opens the actual add form and validates without network',
    (tester) async {
      final router = GoRouter(
        initialLocation: '/addresses',
        routes: [
          GoRoute(
            path: '/addresses',
            builder: (_, _) => const AddressesScreen(),
          ),
          GoRoute(
            path: '/addresses/new',
            builder: (_, _) => const AddressFormScreen(),
          ),
        ],
      );
      addTearDown(router.dispose);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            currentUserProvider.overrideWithValue(TestBuyer()),
            userAddressesStreamProvider.overrideWith(
              (ref, uid) => Stream.value([]),
            ),
          ],
          child: MaterialApp.router(routerConfig: router),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Thêm địa chỉ'));
      await tester.pumpAndSettle();
      expect(find.text('Tên người nhận'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text('Lưu địa chỉ'),
        300,
        scrollable: find.byType(Scrollable).last,
      );
      await tester.tap(find.text('Lưu địa chỉ'));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.text('Tên người nhận'),
        -300,
        scrollable: find.byType(Scrollable).last,
      );
      expect(find.text('Vui lòng nhập thông tin.'), findsWidgets);
    },
  );
  testWidgets('Address permission failure shows retry and is never empty', (
    tester,
  ) async {
    int calls = 0;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          currentUserProvider.overrideWithValue(TestBuyer()),
          userAddressesStreamProvider.overrideWith((ref, uid) {
            calls++;
            return Stream.error(
              FirebaseException(
                plugin: 'cloud_firestore',
                code: 'permission-denied',
              ),
            );
          }),
        ],
        child: const MaterialApp(home: AddressesScreen()),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('Chưa có địa chỉ'), findsNothing);
    await tester.tap(find.text('Thử lại'));
    await tester.pumpAndSettle();
    expect(calls, 2);
  });
}
