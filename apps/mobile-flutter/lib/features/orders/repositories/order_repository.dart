import '../../auth/providers/auth_provider.dart';
import 'package:flutter/foundation.dart' show kReleaseMode, mapEquals, debugPrint;
import '../../delivery/models/shipping_configuration.dart';
import 'package:firebase_auth/firebase_auth.dart';
import '../../cart/models/cart_validation.dart';
import '../../products/models/product_model.dart';
import '../../store/models/store_model.dart';
import '../models/order_policy.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/providers/firebase_providers.dart';
import '../../cart/models/cart_model.dart';
import '../../quote_requests/models/quote_model.dart';
import '../models/order_model.dart';

final orderRepositoryProvider = Provider<OrderRepository>((ref) {
  return OrderRepository(
    firestore: ref.watch(firestoreProvider),
    localTransactionTesting: true,
  );
});

final userOrdersStreamProvider =
    StreamProvider.family<List<OrderModel>, String>((ref, userId) {
      final user = ref.watch(currentUserProvider);
      if (user == null || user.uid != userId)
        return Stream.error(StateError('Authentication required'));
      return ref.watch(orderRepositoryProvider).watchUserOrders(userId);
    });

final orderDetailStreamProvider = StreamProvider.family<OrderModel?, String>((
  ref,
  orderId,
) {
  if (ref.watch(currentUserProvider) == null)
    return Stream.error(StateError('Authentication required'));
  return ref.watch(orderRepositoryProvider).watchOrderDetail(orderId);
});

class OrderRepository {
  final FirebaseFirestore _firestore;

  final String? Function() _currentUid;
  final bool localTransactionTesting;
  void _requireBackend() {
    if (!localTransactionTesting || kReleaseMode)
      throw StateError(
        'Chưa có dịch vụ xác nhận giao dịch và tồn kho an toàn. Dữ liệu được giữ nguyên.',
      );
  }

  OrderRepository({
    required FirebaseFirestore firestore,
    this.localTransactionTesting = false,
    String? Function()? currentUid,
  }) : _firestore = firestore,
       _currentUid =
           currentUid ?? (() => FirebaseAuth.instance.currentUser?.uid);
  String newCheckoutId() => _firestore.collection('orders').doc().id;
  static const shippingFeePerSeller = 30000;
  void _buyer(String uid) {
    _requireBackend();
    if (_currentUid() != uid) {
      throw StateError('Tài khoản đặt hàng không hợp lệ.');
    }
  }

  Future<Map<String, DocumentReference<Map<String, dynamic>>>> _stores(
    Iterable<String> sellers,
  ) async {
    final stores = <String, DocumentReference<Map<String, dynamic>>>{};
    for (final seller in sellers.toSet()) {
      // 1. Truy vấn theo ownerId (tài khoản chủ gian hàng)
      var snapshot = await _firestore
          .collection('stores')
          .where('ownerId', isEqualTo: seller)
          .limit(5)
          .get(const GetOptions(source: Source.server));

      // 2. Nếu trống, truy vấn theo storeId (ID định danh gian hàng)
      if (snapshot.docs.isEmpty) {
        snapshot = await _firestore
            .collection('stores')
            .where('storeId', isEqualTo: seller)
            .limit(5)
            .get(const GetOptions(source: Source.server));
      }

      // 3. Nếu vẫn trống, thử đọc theo Document ID trực tiếp
      if (snapshot.docs.isEmpty) {
        final doc = await _firestore
            .collection('stores')
            .doc(seller)
            .get(const GetOptions(source: Source.server));
        if (doc.exists) {
          stores[seller] = doc.reference;
          continue;
        }
      }

      if (snapshot.docs.isEmpty) {
        throw StateError(
          'Không tìm thấy gian hàng của người bán.',
        );
      }
      final approved = snapshot.docs
          .where((doc) => doc.data()['status'] == 'approved')
          .toList();
      final targetDoc =
          approved.isNotEmpty ? approved.first : snapshot.docs.first;
      stores[seller] = targetDoc.reference;
    }
    return stores;
  }

  /// Stream danh sách đơn hàng liên quan đến user (là buyer hoặc seller)
  Stream<List<OrderModel>> watchUserOrders(String userId) {
    if (userId.isEmpty) return Stream.value([]);
    return _firestore
        .collection('orders')
        .where(
          Filter.or(
            Filter('buyerId', isEqualTo: userId),
            Filter('sellerId', isEqualTo: userId),
          ),
        )
        .snapshots()
        .map((snapshot) {
          final orders = snapshot.docs
              .map((doc) => OrderModel.fromMap(doc.data(), doc.id))
              .toList();
          orders.sort((a, b) => b.createdAt.compareTo(a.createdAt));
          return orders;
        });
  }

  /// Stream chi tiết 1 đơn hàng
  Stream<OrderModel?> watchOrderDetail(String orderId) {
    if (orderId.isEmpty) return Stream.value(null);
    return _firestore.collection('orders').doc(orderId).snapshots().map((doc) {
      if (!doc.exists) return null;
      return OrderModel.fromMap(doc.data()!, doc.id);
    });
  }

  /// One commit across sellers. Failure preserves the cart; retries reuse stable order IDs.
  Future<List<String>> createOrdersFromCart({
    required String buyerId,
    required String buyerName,
    required String contactPhone,
    required String deliveryAddress,
    required List<CartGroupModel> cartGroups,
    Map<String, String>? selectedShippingMethods,
    Map<String, dynamic> deliveryAddressSnapshot = const {},
    String buyerNote = '',
    String? checkoutId,
  }) async {
    _buyer(buyerId);
    final pickupOnly =
        cartGroups.isNotEmpty &&
        cartGroups.every(
          (g) => selectedShippingMethods?[g.sellerId] == 'farm_pickup',
        );
    if (contactPhone.trim().isEmpty ||
        (deliveryAddress.trim().isEmpty && !pickupOnly)) {
      throw StateError('Thiếu thông tin giao hàng.');
    }
    final selected = [
      for (final group in cartGroups)
        ...group.items.where(
          (item) => item.isSelected && item.saleType == 'fixed_price',
        ),
    ];
    if (selected.isEmpty) throw StateError('Chưa chọn sản phẩm giá niêm yết.');
    if (selected
            .map((item) => '${item.productId}|${item.variantId}')
            .toSet()
            .length !=
        selected.length) {
      throw StateError('Giỏ hàng có dòng sản phẩm trùng. Vui lòng tải lại.');
    }
    final groups = <String, List<CartItemModel>>{};
    for (final item in selected) {
      if (item.sellerId.isEmpty || item.sellerId == buyerId) {
        throw StateError(
          'Người mua và người bán phải là hai tài khoản hợp lệ.',
        );
      }
      groups.putIfAbsent(item.sellerId, () => []).add(item);
    }
    final requestId = checkoutId ?? newCheckoutId();
    if (requestId.isEmpty || requestId.contains('/')) {
      throw StateError('Mã đặt hàng không hợp lệ.');
    }

    debugPrint(
      '[ORDER-01] VALIDATE_INPUT requestId=$requestId buyerId=$buyerId '
      'selectedCount=${selected.length} groupsCount=${groups.length} '
      'pickupOnly=$pickupOnly',
    );

    final orderRefs = {
      for (final seller in groups.keys)
        seller: _firestore
            .collection('orders')
            .doc('${requestId}_${Uri.encodeComponent(seller)}'),
    };
    final receiptRef = _firestore
        .collection('carts')
        .doc(buyerId)
        .collection('checkouts')
        .doc(requestId);

    try {
      final orderIds = await _firestore.runTransaction((tx) async {
        debugPrint('[ORDER-05] TRANSACTION_START orderRefs=${orderRefs.values.map((r) => r.id).join(",")}');
        debugPrint('[ORDER-05a] READ_RECEIPT ${receiptRef.path}');
        final receipt = await tx.get(receiptRef);
        final existing = <String, Map<String, dynamic>?>{};
        for (final entry in orderRefs.entries) {
          debugPrint('[ORDER-05b] READ_EXISTING_ORDER ${entry.value.path}');
          existing[entry.key] = (await tx.get(entry.value)).data();
        }
        if (existing.values.every((data) => data != null)) {
          final recorded = receipt.data()?['orderIds'];
          if (!receipt.exists ||
              recorded is! List ||
              recorded.length != orderRefs.length ||
              !recorded.toSet().containsAll(
                orderRefs.values.map((ref) => ref.id),
              )) {
            throw StateError(
              'Mã đặt hàng không khớp toàn bộ giao dịch trước. Vui lòng xem Đơn hàng.',
            );
          }
          for (final entry in existing.entries) {
            if (entry.value!['buyerId'] != buyerId ||
                entry.value!['sellerId'] != entry.key) {
              throw StateError('Mã đặt hàng đã được sử dụng.');
            }
            final previous = OrderModel.fromMap(
              entry.value!,
              orderRefs[entry.key]!.id,
            );
            if (previous.contactPhone != contactPhone.trim() ||
                (previous.shippingMethod != 'farm_pickup' &&
                    previous.deliveryAddress != deliveryAddress.trim()) ||
                !mapEquals(
                  previous.deliveryAddressSnapshot,
                  deliveryAddressSnapshot,
                ) ||
                previous.buyerNote != buyerNote ||
                (selectedShippingMethods != null &&
                    previous.shippingMethod !=
                        selectedShippingMethods[entry.key]) ||
                previous.items.length != groups[entry.key]!.length ||
                !previous.items.every(
                  (old) => groups[entry.key]!.any(
                    (item) =>
                        item.productId == old.productId &&
                        item.variantId == old.variantId &&
                        item.quantity == old.quantity &&
                        item.unitPrice == old.price,
                  ),
                )) {
              throw StateError(
                'Nội dung giỏ đã thay đổi so với yêu cầu đặt hàng trước. Vui lòng xem Đơn hàng.',
              );
            }
          }
          return orderRefs.values.map((ref) => ref.id).toList();
        }
        if (receipt.exists || existing.values.any((data) => data != null)) {
          throw StateError('Yêu cầu đặt hàng không nhất quán. Liên hệ hỗ trợ.');
        }
        final storeRefs = await _stores(groups.keys);
        final cartRef = _firestore.collection('carts').doc(buyerId);
        debugPrint('[ORDER-05c] READ_CART ${cartRef.path}');
        final cartDoc = await tx.get(cartRef);
        final serverCart = CartItemModel.parseItems(cartDoc.data()?['items']);
        for (final requested in selected) {
          final matches = serverCart
              .where(
                (item) =>
                    item.productId == requested.productId &&
                    item.variantId == requested.variantId,
              )
              .toList();
          if (matches.length != 1 ||
              matches.single.quantity < requested.quantity) {
            throw StateError('Giỏ hàng đã thay đổi. Vui lòng tải lại.');
          }
        }
        final stores = <String, StoreModel>{};
        final shippingConfigs = <String, ShippingConfiguration>{};
        for (final entry in storeRefs.entries) {
          debugPrint('[ORDER-05d] READ_STORE ${entry.value.path}');
          final doc = await tx.get(entry.value);
          if (!doc.exists) throw StateError('Gian hàng không còn tồn tại.');
          final store = StoreModel.fromMap(doc.data()!, doc.id);
          if (!store.canSell || (store.ownerId != entry.key && store.storeId != entry.key && doc.id != entry.key)) {
            throw StateError('Gian hàng chưa đủ điều kiện bán.');
          }
          stores[entry.key] = store;
          final rawConfig = doc.data()?['shippingConfiguration'];
          shippingConfigs[entry.key] = rawConfig is Map
              ? ShippingConfiguration.fromMap(Map<String, dynamic>.from(rawConfig))
              : ShippingConfiguration.defaultConfig;
        }
        final products = <String, ProductModel>{};
        for (final id in selected.map((item) => item.productId).toSet()) {
          if (id.isEmpty || id.contains('/')) {
            throw StateError('Mã sản phẩm không hợp lệ.');
          }
          debugPrint('[ORDER-05e] READ_PRODUCT reading products/$id');
          final doc = await tx.get(_firestore.collection('products').doc(id));
          if (!doc.exists) {
            throw StateError('Sản phẩm đã bị xóa. Vui lòng kiểm tra giỏ.');
          }
          products[id] = ProductModel.fromMap(doc.data()!, doc.id);
        }
        final stockUpdates = <String, Map<String, dynamic>>{};
        for (final entry in products.entries) {
          final rows = selected
              .where((item) => item.productId == entry.key)
              .toList();
          for (final item in rows) {
            final checked = validateCartItem(item, entry.value);
            if (!checked.canCheckout) {
              throw StateError(checked.issue ?? 'Sản phẩm không còn khả dụng.');
            }

            final product = entry.value;
            final store = stores[item.sellerId];

            debugPrint('[ORDER-STORE-01] PRODUCT_LOOKUP id=${product.id} name=${product.name} storeId=${product.storeId} sellerId=${product.sellerId}');
            if (store == null) {
              debugPrint('[ORDER-STORE-02] STORE_LOOKUP failed for sellerId=${item.sellerId}');
              throw StateError('Gian hàng không tồn tại.');
            }
            debugPrint('[ORDER-STORE-02] STORE_LOOKUP storeId=${store.storeId} ownerId=${store.ownerId} status=${store.status} operatingStatus=${store.operatingStatus}');

            final isOwnerMatch = product.sellerId == store.ownerId ||
                product.sellerId == store.storeId ||
                item.sellerId == store.ownerId ||
                item.sellerId == store.storeId;
            debugPrint('[ORDER-STORE-03] OWNER_MATCH result=$isOwnerMatch (product.sellerId=${product.sellerId}, store.ownerId=${store.ownerId}, item.sellerId=${item.sellerId})');

            final isStoreApproved = store.canSell;
            debugPrint('[ORDER-STORE-04] STORE_APPROVAL canSell=$isStoreApproved (status=${store.status}, operatingStatus=${store.operatingStatus})');

            bool isStoreIdValid = true;
            if (product.storeId != null && product.storeId!.isNotEmpty) {
              isStoreIdValid = product.storeId == store.storeId ||
                  product.storeId == store.ownerId ||
                  product.storeId == product.sellerId ||
                  product.storeId == item.sellerId ||
                  store.storeId == item.sellerId;
            }
            debugPrint('[ORDER-STORE-05] PRODUCT_VALIDATION storeIdValid=$isStoreIdValid (product.storeId=${product.storeId}, store.storeId=${store.storeId})');

            if (!isOwnerMatch || !isStoreApproved || !isStoreIdValid) {
              debugPrint('[ORDER-STORE-06] VALIDATION_RESULT FAILED - isOwnerMatch=$isOwnerMatch, isStoreApproved=$isStoreApproved, isStoreIdValid=$isStoreIdValid');
              throw StateError('Sản phẩm không thuộc gian hàng được xác minh.');
            }
            debugPrint('[ORDER-STORE-06] VALIDATION_RESULT PASSED for product ${product.id}');

            if (checked.unitPrice != item.unitPrice ||
                checked.unit != item.unit) {
              throw StateError(
                'Giá hoặc đơn vị đã thay đổi. Vui lòng tải lại giỏ trước khi xác nhận.',
              );
            }
            debugPrint('[ORDER-03] VALIDATE_STOCK product=${entry.key} requested=${item.quantity} available=${entry.value.stock}');
          }
          stockUpdates[entry.key] = stockAfterPurchase(entry.value, rows);
        }
        for (final entry in stockUpdates.entries) {
          debugPrint('[ORDER-07] UPDATE_STOCK tx.update products/${entry.key}');
          tx.update(
            _firestore.collection('products').doc(entry.key),
            entry.value,
          );
        }
        final now = DateTime.now().millisecondsSinceEpoch;
        for (final entry in groups.entries) {
          final methodId = selectedShippingMethods?[entry.key];
          final config = shippingConfigs[entry.key]!;
          final matches = config.methods
              .where((m) => m.id == (methodId ?? 'standard'))
              .toList();
          if (matches.length != 1)
            throw StateError('Phương thức không còn được gian hàng hỗ trợ.');
          final method = matches.single;
          if (method.id != 'farm_pickup' &&
              !config
                  .available(deliveryAddressSnapshot['province'] as String?)
                  .any((m) => m.id == method.id)) {
            throw StateError('Địa chỉ không thuộc khu vực giao hàng.');
          }

          debugPrint('[ORDER-04] VALIDATE_SHIPPING seller=${entry.key} method=${method.id} fee=${method.baseFee}');

          final snapshots = entry.value.map((item) {
            final live = validateCartItem(item, products[item.productId]);
            return OrderItemSnapshot(
              productId: live.productId,
              productName: live.productName,
              productImage: live.productImage,
              variantId: live.variantId,
              variantName: live.variantName,
              unit: live.unit,
              price: live.unitPrice,
              quantity: live.quantity,
              itemTotal: live.totalPrice,
            );
          }).toList();
          final total = snapshots.fold<int>(
            0,
            (subtotal, item) => subtotal + item.itemTotal,
          );
          final fee = method.baseFee;
          final initialTimeline = [
            ShipmentTimelineEvent(
              status: 'pending_seller_confirmation',
              description: 'Đơn hàng được tạo, chờ người bán xác nhận.',
              timestamp: now,
            ),
          ];

          final order = OrderModel(
            id: orderRefs[entry.key]!.id,
            buyerId: buyerId,
            buyerName: buyerName,
            sellerId: entry.key,
            sellerName: stores[entry.key]!.storeName,
            items: snapshots,
            itemTotal: total,
            shippingFee: fee,
            grandTotal: total + fee,
            shippingMethod: method.id,
            shippingMethodName: method.name,
            fulfillmentType: method.id == 'farm_pickup'
                ? 'pickup'
                : 'agreed_delivery',
            paymentMethod: method.id == 'farm_pickup' ? 'pickup_pay' : 'cod',
            deliveryAddressSnapshot: deliveryAddressSnapshot,
            shippingConditionsSnapshot: config.toMap(),
            buyerNote: buyerNote,
            contactPhone: contactPhone.trim(),
            deliveryAddress: method.id == 'farm_pickup'
                ? config.pickupAddress
                : deliveryAddress.trim(),
            status: 'pending_seller_confirmation',
            shipmentTimeline: initialTimeline,
            createdAt: now,
            updatedAt: now,
          );

          debugPrint('[ORDER-06] WRITE_ORDER setting doc orders/${orderRefs[entry.key]!.id}');
          tx.set(orderRefs[entry.key]!, {
            ...order.toMap(),
            'checkoutId': requestId,
            'inventoryReserved': true,
          });
        }
        final remaining = <CartItemModel>[];
        for (final item in serverCart) {
          final bought = selected
              .where(
                (row) =>
                    row.productId == item.productId &&
                    row.variantId == item.variantId,
              )
              .fold<double>(0, (subtotal, row) => subtotal + row.quantity);
          if (bought == 0) {
            remaining.add(item);
          } else if (item.quantity > bought) {
            remaining.add(item.copyWith(quantity: item.quantity - bought));
          }
        }
        debugPrint('[ORDER-08] UPDATE_CART tx.set carts/$buyerId remainingCount=${remaining.length}');
        tx.set(cartRef, {
          'items': remaining.map((item) => item.toStoredValue()).toList(),
          'updatedAt': now,
        }, SetOptions(merge: true));
        debugPrint('[ORDER-08b] STAGE_RECEIPT_WRITE ${receiptRef.path}');
        tx.set(receiptRef, {
          'buyerId': buyerId,
          'orderIds': orderRefs.values.map((ref) => ref.id).toList(),
          'createdAt': now,
        });
        debugPrint('[ORDER-08c] TRANSACTION_COMMITTING committing all staged operations');
        return orderRefs.values.map((ref) => ref.id).toList();
      });

      debugPrint('[ORDER-09] COMMITTED orderIds=${orderIds.join(",")}');
      return orderIds;
    } catch (e) {
      final code = e is FirebaseException ? e.code : 'unknown';
      debugPrint('[ORDER-09] FAILED code=$code message=$e');
      rethrow;
    }
  }

  Future<String> createOrderFromQuote({
    required QuoteRequestModel quote,
    required QuoteVersionModel version,
    required String deliveryAddress,
    required String contactPhone,
    Map<String, dynamic> deliveryAddressSnapshot = const {},
  }) async {
    _buyer(quote.buyerId);
    if (quote.buyerId == quote.sellerId) {
      throw StateError('Không thể tự mua sản phẩm của mình.');
    }
    if (deliveryAddress.trim().isEmpty || contactPhone.trim().isEmpty) {
      throw StateError('Thiếu thông tin giao hàng.');
    }
    final orderRef = _firestore.collection('orders').doc('quote_${quote.id}');
    final quoteRef = _firestore.collection('quote_requests').doc(quote.id);
    return _firestore.runTransaction((tx) async {
      final doc = await tx.get(quoteRef);
      final existing = await tx.get(orderRef);
      if (!doc.exists) throw StateError('Yêu cầu báo giá không tồn tại.');
      final current = QuoteRequestModel.fromMap(doc.data()!, doc.id);
      if (current.buyerId != _currentUid() ||
          current.sellerId != quote.sellerId) {
        throw StateError('Không có quyền chấp nhận báo giá.');
      }
      if (current.status == 'accepted' && existing.exists) {
        final data = existing.data()!;
        if (data['buyerId'] != current.buyerId ||
            data['sellerId'] != current.sellerId ||
            data['quoteId'] != current.id ||
            doc.data()?['orderId'] != existing.id ||
            doc.data()?['acceptedVersion'] != version.version) {
          throw StateError('Đơn và phiên bản báo giá không nhất quán.');
        }
        return existing.id;
      }
      final offer = current.latestVersion;
      if (current.status != 'quoted' || offer == null || current.isExpired) {
        throw StateError('Báo giá không còn hiệu lực.');
      }
      if (offer.version != version.version ||
          offer.version != current.currentVersion) {
        throw StateError(
          'Báo giá đã được thay thế. Vui lòng xem lại phiên bản mới.',
        );
      }
      if (existing.exists) throw StateError('Đơn báo giá không nhất quán.');
      final storeRefs = await _stores([current.sellerId]);
      final storeDoc = await tx.get(storeRefs[current.sellerId]!);
      final productDoc = await tx.get(
        _firestore.collection('products').doc(current.productId),
      );
      if (!storeDoc.exists ||
          !StoreModel.fromMap(storeDoc.data()!, storeDoc.id).canSell ||
          StoreModel.fromMap(storeDoc.data()!, storeDoc.id).ownerId !=
              current.sellerId) {
        throw StateError('Gian hàng không còn được phép bán.');
      }
      if (!productDoc.exists) throw StateError('Sản phẩm đã bị xóa.');
      final product = ProductModel.fromMap(productDoc.data()!, productDoc.id);
      if (product.sellerId != current.sellerId ||
          (product.storeId?.isNotEmpty == true &&
              product.storeId != storeDoc.id) ||
          product.unit != current.unit ||
          product.status != 'active' ||
          product.moderationStatus != 'approved' ||
          product.saleType != 'quote_required') {
        throw StateError('Sản phẩm không còn đủ điều kiện báo giá.');
      }
      var variantId = current.variantId;
      if (variantId == null && current.variantName != null) {
        final matches = product.variants
            .where((variant) => variant.name == current.variantName)
            .toList();
        if (matches.length != 1) {
          throw StateError('Quy cách báo giá cũ không còn xác định được.');
        }
        variantId = matches.single.variantId;
      }
      if (product.variants.isNotEmpty &&
          resolveVariant(product, variantId) == null) {
        throw StateError('Quy cách không còn tồn tại.');
      }
      if (offer.itemPrice <= 0 || offer.shippingFee < 0) {
        throw StateError('Giá báo không hợp lệ.');
      }
      final line = CartItemModel(
        cartItemId: 'quote',
        productId: product.id,
        sellerId: product.sellerId,
        sellerName: current.sellerName,
        productName: product.name,
        variantId: variantId,
        saleType: product.saleType,
        unitPrice: offer.itemPrice,
        quantity: current.quantity,
      );
      final update = stockAfterPurchase(product, [line]);
      final itemTotal = (offer.itemPrice * current.quantity).round();
      if (offer.grandTotal != itemTotal + offer.shippingFee) {
        throw StateError('Tổng báo giá không hợp lệ.');
      }
      final snapshot = OrderItemSnapshot(
        productId: product.id,
        productName: product.name,
        productImage: product.images.isEmpty ? '' : product.images.first,
        variantId: variantId,
        variantName: current.variantName,
        unit: product.unit,
        price: offer.itemPrice,
        quantity: current.quantity,
        itemTotal: itemTotal,
      );
      final now = DateTime.now().millisecondsSinceEpoch;
      final order = OrderModel(
        id: orderRef.id,
        buyerId: current.buyerId,
        buyerName: current.buyerName,
        sellerId: current.sellerId,
        sellerName: current.sellerName,
        items: [snapshot],
        itemTotal: itemTotal,
        shippingFee: offer.shippingFee,
        shippingMethod: 'agreed_quote',
        shippingMethodName: 'Theo báo giá đã chấp nhận',
        deliveryAddressSnapshot: deliveryAddressSnapshot,
        shippingConditionsSnapshot: {'acceptedQuote': offer.toMap()},
        grandTotal: itemTotal + offer.shippingFee,
        contactPhone: contactPhone,
        deliveryAddress: deliveryAddress,
        status: 'confirmed',
        quoteId: current.id,
        createdAt: now,
        updatedAt: now,
      );
      tx.update(productDoc.reference, update);
      tx.set(orderRef, {
        ...order.toMap(),
        'inventoryReserved': true,
        'acceptedQuote': offer.toMap(),
      });
      tx.update(quoteRef, {
        'status': 'accepted',
        'orderId': orderRef.id,
        'acceptedVersion': offer.version,
        'updatedAt': now,
      });
      return orderRef.id;
    });
  }

  Future<void> updateOrderStatus({
    required String orderId,
    required String newStatus,
  }) async {
    _requireBackend();
    final uid = _currentUid();
    if (uid == null) throw StateError('Vui lòng đăng nhập.');
    final ref = _firestore.collection('orders').doc(orderId);
    await _firestore.runTransaction((tx) async {
      final doc = await tx.get(ref);
      if (!doc.exists) throw StateError('Đơn hàng không tồn tại.');
      final order = OrderModel.fromMap(doc.data()!, doc.id);
      if (!canTransitionOrder(
        order.status,
        newStatus,
        buyer: order.buyerId == uid,
        seller: order.sellerId == uid,
        pickup: order.shippingMethod == 'farm_pickup',
      )) {
        throw StateError('Không có quyền chuyển trạng thái đơn hàng này.');
      }
      if (order.status == newStatus) return;
      final restocks =
          <DocumentReference<Map<String, dynamic>>, Map<String, dynamic>>{};
      if (newStatus == 'cancelled' &&
          doc.data()?['inventoryReserved'] == null) {
        throw StateError(
          'Đơn cũ chưa có dấu giữ tồn kho. Cần quản trị viên đối soát trước khi hủy.',
        );
      }
      if (newStatus == 'cancelled' &&
          doc.data()?['inventoryReserved'] == true) {
        for (final id in order.items.map((item) => item.productId).toSet()) {
          final productDoc = await tx.get(
            _firestore.collection('products').doc(id),
          );
          if (!productDoc.exists) {
            throw StateError(
              'Sản phẩm giữ tồn kho đã bị xóa. Cần đối soát trước khi hủy.',
            );
          }
          final product = ProductModel.fromMap(productDoc.data()!, id);
          if (product.sellerId != order.sellerId) {
            throw StateError('Chủ sản phẩm đã thay đổi. Cần đối soát tồn kho.');
          }
          final rows = order.items
              .where((item) => item.productId == id)
              .map(
                (item) => CartItemModel(
                  cartItemId: id,
                  productId: id,
                  sellerId: order.sellerId,
                  sellerName: order.sellerName,
                  productName: item.productName,
                  variantId: item.variantId,
                  saleType: 'fixed_price',
                  unitPrice: item.price,
                  quantity: item.quantity,
                ),
              )
              .toList();
          restocks[productDoc.reference] = stockAfterPurchase(
            product,
            rows,
            restore: true,
          );
        }
      }
      for (final entry in restocks.entries) {
        tx.update(entry.key, entry.value);
      }
      final now = DateTime.now().millisecondsSinceEpoch;
      final updatedTimeline = List<ShipmentTimelineEvent>.from(
        order.shipmentTimeline,
      );
      String description;
      switch (newStatus) {
        case 'ready_for_pickup':
          description = 'Hàng đã sẵn sàng để nhận tại cửa hàng / nhà vườn.';
          break;
        case 'delivery_failed':
          description = 'Người bán báo giao hàng chưa thành công.';
          break;
        case 'return_requested':
          description = 'Đã yêu cầu hoàn hàng, chưa hoàn tồn kho.';
          break;
        case 'returned':
          description =
              'Người bán xác nhận đã nhận lại hàng; tồn kho cần đối soát qua dịch vụ giao dịch.';
          break;
        case 'preparing':
          description = 'Người bán đang đóng gói và chuẩn bị đơn hàng.';
          break;
        case 'shipping':
          description =
              'Người bán xác nhận bắt đầu giao hàng theo phương thức đã chọn.';
          break;
        case 'delivered':
          description = 'Đơn hàng đã được giao đến địa chỉ nhận.';
          break;
        case 'completed':
          description = 'Đơn hàng đã hoàn thành thành công.';
          break;
        case 'cancelled':
          description = 'Đơn hàng đã bị hủy. Tồn kho đã được hoàn lại.';
          break;
        default:
          description = 'Cập nhật trạng thái đơn hàng: $newStatus';
      }
      updatedTimeline.add(
        ShipmentTimelineEvent(
          status: newStatus,
          description: description,
          timestamp: now,
          actor: uid == order.sellerId ? 'Người bán' : 'Người mua',
        ),
      );

      tx.update(ref, {
        'status': newStatus,
        if (newStatus == 'cancelled') 'inventoryReserved': false,
        'shipmentTimeline': updatedTimeline.map((e) => e.toMap()).toList(),
        'updatedAt': now,
      });
    });
  }
}
