import 'package:flutter_test/flutter_test.dart';
import 'package:toptop_flutter/features/delivery/models/delivery_address_model.dart';
import 'package:toptop_flutter/features/delivery/models/shipping_method_model.dart';
import 'package:toptop_flutter/features/orders/models/order_model.dart';
import 'package:toptop_flutter/features/orders/models/order_policy.dart';
import 'package:toptop_flutter/features/delivery/repositories/delivery_repository.dart';
import 'support/memory_firestore.dart';

void main() {
  Map<String, dynamic> storedAddress() => {
    'id': 'a',
    'userId': 'buyer',
    'recipientName': 'Buyer',
    'phone': '0900000000',
    'province': 'Lâm Đồng',
    'ward': 'Ward',
    'detailAddress': 'Existing test address',
    'district': '',
    'isDefault': true,
    'createdAt': 1,
    'updatedAt': 1,
    'latitude': 11.9,
    'longitude': 108.4,
    'deliveryInstructions': 'Preserve this legacy field',
  };

  test(
    'setting the current default is idempotent without timestamp writes',
    () async {
      final db = MemoryFirestore({
        'users/buyer': {'defaultDeliveryAddressId': 'a'},
        'users/buyer/addresses/a': storedAddress(),
      });
      final before = Map<String, dynamic>.from(
        db.documents['users/buyer/addresses/a']!,
      );
      await DeliveryRepository(
        firestore: db,
        currentUid: () => 'buyer',
      ).setDefaultAddress('buyer', 'a');
      expect(db.documents['users/buyer/addresses/a'], before);
      expect(db.documents['users/buyer'], {'defaultDeliveryAddressId': 'a'});
    },
  );
  test('stale address form cannot overwrite a concurrent edit', () async {
    final db = MemoryFirestore({
      'users/buyer': {'defaultDeliveryAddressId': 'a'},
      'users/buyer/addresses/a': storedAddress(),
    });
    final original = DeliveryAddressModel.fromMap(storedAddress(), 'a');
    db.documents['users/buyer/addresses/a']!['recipientName'] = 'Newer edit';
    await expectLater(
      DeliveryRepository(
        firestore: db,
        currentUid: () => 'buyer',
      ).saveAddress(original, expectedAddress: original),
      throwsStateError,
    );
    expect(db.commits, 0);
    expect(
      db.documents['users/buyer/addresses/a']!['recipientName'],
      'Newer edit',
    );
  });

  test(
    'address save preserves legacy fields and rejects a changed session',
    () async {
      final original = DeliveryAddressModel.fromMap(storedAddress(), 'a');
      final db = MemoryFirestore({
        'users/buyer': {'defaultDeliveryAddressId': 'a'},
        'users/buyer/addresses/a': storedAddress(),
      });
      await DeliveryRepository(
        firestore: db,
        currentUid: () => 'buyer',
      ).saveAddress(original, expectedAddress: original);
      expect(
        db.documents['users/buyer/addresses/a']!['deliveryInstructions'],
        'Preserve this legacy field',
      );
      expect(db.documents['users/buyer/addresses/a']!['latitude'], 11.9);
      String? uid = 'buyer';
      final changed = MemoryFirestore(
        {
          'users/buyer': {'defaultDeliveryAddressId': 'a'},
          'users/buyer/addresses/a': storedAddress(),
        },
        beforeRead: (path) async {
          uid = 'other';
        },
      );
      await expectLater(
        DeliveryRepository(
          firestore: changed,
          currentUid: () => uid,
        ).saveAddress(original, expectedAddress: original),
        throwsStateError,
      );
      expect(changed.commits, 0);
    },
  );

  group('VIFARM Delivery System Unit Tests', () {
    test('DLV-01: DeliveryAddressModel formatting and serialization', () {
      final now = DateTime.now().millisecondsSinceEpoch;
      final address = DeliveryAddressModel(
        id: 'addr_123',
        userId: 'buyer_999',
        recipientName: 'Nguyễn Văn Nông',
        phone: '0987654321',
        province: 'Lâm Đồng',
        district: 'Đức Trọng',
        ward: 'Liên Nghĩa',
        detailAddress: 'Số 15 đường 27/4',
        isDefault: true,
        createdAt: now,
        updatedAt: now,
      );

      expect(
        address.fullAddress,
        equals('Số 15 đường 27/4, Liên Nghĩa, Đức Trọng, Lâm Đồng'),
      );
      expect(address.isDefault, isTrue);

      final map = address.toMap();
      final restored = DeliveryAddressModel.fromMap(map, address.id);

      expect(restored.recipientName, equals('Nguyễn Văn Nông'));
      expect(restored.phone, equals('0987654321'));
      expect(restored.fullAddress, equals(address.fullAddress));
    });

    test('DLV-02: ShippingMethodModel lookup and default fees', () {
      final standard = ShippingMethodModel.findById('standard');
      expect(standard.name, contains('Giao hàng tiêu chuẩn'));
      expect(standard.baseFee, equals(30000));

      final express = ShippingMethodModel.findById('local_express');
      expect(express.name, contains('Giao nhanh nội vùng'));
      expect(express.baseFee, equals(25000));

      final pickup = ShippingMethodModel.findById('farm_pickup');
      expect(pickup.baseFee, equals(0));
    });

    test('DLV-03: OrderModel shipment snapshot & timeline serialization', () {
      final now = DateTime.now().millisecondsSinceEpoch;
      final timeline = [
        ShipmentTimelineEvent(
          status: 'confirmed',
          description: 'Đơn hàng đã được khởi tạo',
          timestamp: now,
        ),
        ShipmentTimelineEvent(
          status: 'preparing',
          description: 'Người bán đang đóng gói',
          timestamp: now + 1000,
        ),
      ];

      final order = OrderModel(
        id: 'order_dlv_123',
        buyerId: 'buyer_1',
        sellerId: 'seller_1',
        items: [],
        itemTotal: 100000,
        shippingFee: 25000,
        grandTotal: 125000,
        shippingMethod: 'local_express',
        shippingMethodName: 'Giao nhanh nội vùng',
        contactPhone: '0912345678',
        deliveryAddress: 'Đà Lạt, Lâm Đồng',
        status: 'preparing',
        shipmentTimeline: timeline,
        createdAt: now,
        updatedAt: now + 1000,
      );

      final map = order.toMap();
      final restored = OrderModel.fromMap(map, order.id);

      expect(restored.shippingMethod, equals('local_express'));
      expect(restored.shippingFee, equals(25000));
      expect(restored.shipmentTimeline.length, equals(2));
      expect(restored.shipmentTimeline.last.status, equals('preparing'));
    });

    test('DLV-04: Order delivery state transitions policy', () {
      // Seller transitions
      expect(
        canTransitionOrder(
          'confirmed',
          'preparing',
          buyer: false,
          seller: true,
        ),
        isTrue,
      );
      expect(
        canTransitionOrder('preparing', 'shipping', buyer: false, seller: true),
        isTrue,
      );
      expect(
        canTransitionOrder('shipping', 'delivered', buyer: false, seller: true),
        isTrue,
      );

      // Buyer receipt confirmation
      expect(
        canTransitionOrder(
          'delivered',
          'completed',
          buyer: true,
          seller: false,
        ),
        isTrue,
      );

      // Cancellation rules before delivery
      expect(
        canTransitionOrder(
          'preparing',
          'cancelled',
          buyer: true,
          seller: false,
        ),
        isTrue,
      );
      expect(
        canTransitionOrder(
          'preparing',
          'cancelled',
          buyer: false,
          seller: true,
        ),
        isTrue,
      );

      // Unauthorized buyer trying to mark as delivered
      expect(
        canTransitionOrder(
          'preparing',
          'delivered',
          buyer: true,
          seller: false,
        ),
        isFalse,
      );
    });
  });
}
