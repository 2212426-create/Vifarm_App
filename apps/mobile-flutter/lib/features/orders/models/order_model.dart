import '../../../core/utils/data_value.dart';

/// Snapshot của từng mặt hàng trong đơn hàng tại thời điểm chốt
class OrderItemSnapshot {
  final String productId;
  final String productName;
  final String productImage;
  final String? variantId;
  final String? variantName;
  final String unit;
  final int price; // VND
  final double quantity;
  final int itemTotal; // VND

  OrderItemSnapshot({
    required this.productId,
    required this.productName,
    this.productImage = '',
    this.variantId,
    this.variantName,
    this.unit = 'kg',
    required this.price,
    required this.quantity,
    required this.itemTotal,
  });

  factory OrderItemSnapshot.fromMap(Map<String, dynamic> map) {
    return OrderItemSnapshot(
      productId: map['productId'] as String? ?? '',
      productName: map['productName'] as String? ?? '',
      productImage: map['productImage'] as String? ?? '',
      variantId: map['variantId'] as String?,
      variantName: map['variantName'] as String?,
      unit: map['unit'] as String? ?? 'kg',
      price: dataNumber(map['price'])?.toInt() ?? 0,
      quantity: dataNumber(map['quantity'])?.toDouble() ?? 1.0,
      itemTotal: dataNumber(map['itemTotal'])?.toInt() ?? 0,
    );
  }

  Map<String, dynamic> toMap() => {
    'productId': productId,
    'productName': productName,
    'productImage': productImage,
    'variantId': variantId,
    'variantName': variantName,
    'unit': unit,
    'price': price,
    'quantity': quantity,
    'itemTotal': itemTotal,
  };
}

/// Event ghi nhận dòng thời gian vận chuyển (Timeline event)
class ShipmentTimelineEvent {
  final String status;
  final String description;
  final int timestamp;
  final String? actor;

  ShipmentTimelineEvent({
    required this.status,
    required this.description,
    required this.timestamp,
    this.actor,
  });

  factory ShipmentTimelineEvent.fromMap(Map<String, dynamic> map) {
    return ShipmentTimelineEvent(
      status: map['status'] as String? ?? '',
      description: map['description'] as String? ?? '',
      timestamp: dataTimestamp(map['timestamp']),
      actor: map['actor'] as String?,
    );
  }

  Map<String, dynamic> toMap() => {
    'status': status,
    'description': description,
    'timestamp': timestamp,
    if (actor != null) 'actor': actor,
  };
}

/// Model Đơn hàng nông sản & Vận chuyển (Delivery Order Model)
class OrderModel {
  final String id;
  final String buyerId;
  final String buyerName;
  final String sellerId;
  final String sellerName;
  final List<OrderItemSnapshot> items;
  final int itemTotal;
  final int shippingFee;
  final bool isShippingFeeKnown;
  final int grandTotal;
  final String fulfillmentType; // 'pickup' | 'agreed_delivery'
  final String
  shippingMethod; // 'standard' | 'local_express' | 'seller_delivery' | 'farm_pickup'
  final String shippingMethodName;
  final String paymentMethod; // 'cod' | 'pickup_pay'
  final String contactPhone;
  final String deliveryAddress;
  final String
  status; // 'pending_seller_confirmation' | 'confirmed' | 'preparing' | 'shipping' | 'delivered' | 'completed' | 'cancelled'
  final Map<String, dynamic> deliveryAddressSnapshot;
  final Map<String, dynamic> shippingConditionsSnapshot;
  final String buyerNote;
  final String? trackingNumber;
  final List<ShipmentTimelineEvent> shipmentTimeline;
  final String? quoteId;
  final int createdAt;
  final int updatedAt;

  OrderModel({
    required this.id,
    required this.buyerId,
    this.buyerName = '',
    required this.sellerId,
    this.sellerName = '',
    required this.items,
    required this.itemTotal,
    this.shippingFee = 0,
    this.isShippingFeeKnown = true,
    required this.grandTotal,
    this.fulfillmentType = 'agreed_delivery',
    this.shippingMethod = 'standard',
    this.shippingMethodName = 'Giao hàng tiêu chuẩn',
    this.paymentMethod = 'cod',
    required this.contactPhone,
    required this.deliveryAddress,
    this.status = 'confirmed',
    this.deliveryAddressSnapshot = const {},
    this.shippingConditionsSnapshot = const {},
    this.buyerNote = '',
    this.trackingNumber,
    this.shipmentTimeline = const [],
    this.quoteId,
    required this.createdAt,
    required this.updatedAt,
  });

  factory OrderModel.fromMap(Map<String, dynamic> map, [String? docId]) {
    return OrderModel(
      id: docId ?? map['id'] as String? ?? '',
      buyerId: map['buyerId'] as String? ?? '',
      buyerName: map['buyerName'] as String? ?? '',
      sellerId: map['sellerId'] as String? ?? '',
      sellerName: map['sellerName'] as String? ?? '',
      items:
          (map['items'] is List ? map['items'] as List : null)
              ?.where((e) => e is Map)
              .map(
                (e) => OrderItemSnapshot.fromMap(
                  Map<String, dynamic>.from(e as Map),
                ),
              )
              .toList() ??
          const [],
      itemTotal: dataNumber(map['itemTotal'])?.toInt() ?? 0,
      shippingFee: dataNumber(map['shippingFee'])?.toInt() ?? 0,
      isShippingFeeKnown:
          (map['isShippingFeeKnown'] as bool? ?? true) &&
          dataNumber(map['shippingFee']) != null,
      grandTotal: dataNumber(map['grandTotal'])?.toInt() ?? 0,
      fulfillmentType: map['fulfillmentType'] as String? ?? 'agreed_delivery',
      shippingMethod: map['shippingMethod'] as String? ?? 'standard',
      shippingMethodName:
          map['shippingMethodName'] as String? ??
          'Chưa có phương thức được ghi nhận',
      paymentMethod: map['paymentMethod'] as String? ?? 'cod',
      contactPhone: map['contactPhone'] as String? ?? '',
      deliveryAddress: map['deliveryAddress'] as String? ?? '',
      status: map['status'] as String? ?? '',
      deliveryAddressSnapshot: Map<String, dynamic>.from(
        map['deliveryAddressSnapshot'] as Map? ?? {},
      ),
      shippingConditionsSnapshot: Map<String, dynamic>.from(
        map['shippingConditionsSnapshot'] as Map? ?? {},
      ),
      buyerNote: map['buyerNote'] as String? ?? '',
      trackingNumber: map['trackingNumber'] as String?,
      shipmentTimeline:
          (map['shipmentTimeline'] is List
                  ? map['shipmentTimeline'] as List
                  : null)
              ?.where((e) => e is Map)
              .map(
                (e) => ShipmentTimelineEvent.fromMap(
                  Map<String, dynamic>.from(e as Map),
                ),
              )
              .toList() ??
          const [],
      quoteId: map['quoteId'] as String?,
      createdAt: dataTimestamp(map['createdAt']),
      updatedAt: dataTimestamp(map['updatedAt']),
    );
  }

  Map<String, dynamic> toMap() => {
    'id': id,
    'buyerId': buyerId,
    'buyerName': buyerName,
    'sellerId': sellerId,
    'sellerName': sellerName,
    'items': items.map((i) => i.toMap()).toList(),
    'itemTotal': itemTotal,
    'shippingFee': shippingFee,
    'isShippingFeeKnown': isShippingFeeKnown,
    'grandTotal': grandTotal,
    'fulfillmentType': fulfillmentType,
    'shippingMethod': shippingMethod,
    'shippingMethodName': shippingMethodName,
    'paymentMethod': paymentMethod,
    'contactPhone': contactPhone,
    'deliveryAddress': deliveryAddress,
    'status': status,
    'deliveryAddressSnapshot': deliveryAddressSnapshot,
    'shippingConditionsSnapshot': shippingConditionsSnapshot,
    'buyerNote': buyerNote,
    if (trackingNumber != null) 'trackingNumber': trackingNumber,
    'shipmentTimeline': shipmentTimeline.map((e) => e.toMap()).toList(),
    'quoteId': quoteId,
    'createdAt': createdAt,
    'updatedAt': updatedAt,
  };
}
