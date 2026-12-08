import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:firebase_auth/firebase_auth.dart';
import '../../cart/models/cart_validation.dart';
import '../../chat/repositories/chat_repository.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_database/firebase_database.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/providers/firebase_providers.dart';
import '../../orders/repositories/order_repository.dart';
import '../../products/models/product_model.dart';
import '../../store/models/store_model.dart';
import '../models/quote_model.dart';

final quoteRepositoryProvider = Provider<QuoteRepository>((ref) {
  return QuoteRepository(
    firestore: ref.watch(firestoreProvider),
    database: ref.watch(realtimeDbProvider),
    orderRepository: ref.watch(orderRepositoryProvider),
  );
});

final userQuotesStreamProvider =
    StreamProvider.family<List<QuoteRequestModel>, String>((ref, userId) {
      return ref.watch(quoteRepositoryProvider).watchUserQuotes(userId);
    });

final quoteDetailStreamProvider =
    StreamProvider.family<QuoteRequestModel?, String>((ref, quoteId) {
      return ref.watch(quoteRepositoryProvider).watchQuoteDetail(quoteId);
    });

class QuoteRepository {
  final FirebaseFirestore _firestore;
  final FirebaseDatabase _database;
  final OrderRepository _orderRepository;
  final String? Function() _currentUid;

  QuoteRepository({
    required this._firestore,
    required this._database,
    required this._orderRepository,
    String? Function()? currentUid,
  }) : _currentUid =
           currentUid ?? (() => FirebaseAuth.instance.currentUser?.uid);

  Future<List<DocumentReference<Map<String, dynamic>>>> _sellerStores(
    String seller,
  ) async {
    final result = await _firestore
        .collection('stores')
        .where('ownerId', isEqualTo: seller)
        .limit(2)
        .get(const GetOptions(source: Source.server));
    if (result.docs.length != 1) {
      throw StateError('Không xác định được gian hàng hợp lệ.');
    }
    return result.docs.map((doc) => doc.reference).toList();
  }

  Stream<List<QuoteRequestModel>> watchUserQuotes(String userId) {
    if (userId.isEmpty) return Stream.value([]);
    return _firestore
        .collection('quote_requests')
        .where(
          Filter.or(
            Filter('buyerId', isEqualTo: userId),
            Filter('sellerId', isEqualTo: userId),
          ),
        )
        .snapshots()
        .map((snapshot) {
          final quotes = snapshot.docs
              .map((doc) => QuoteRequestModel.fromMap(doc.data(), doc.id))
              .toList();
          quotes.sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
          return quotes;
        });
  }

  Stream<QuoteRequestModel?> watchQuoteDetail(String quoteId) {
    if (quoteId.isEmpty) return Stream.value(null);
    return _firestore.collection('quote_requests').doc(quoteId).snapshots().map(
      (doc) {
        if (!doc.exists) return null;
        return QuoteRequestModel.fromMap(doc.data()!, doc.id);
      },
    );
  }

  Future<String> createQuoteRequest({
    required String buyerId,
    required String buyerName,
    required ProductModel product,
    ProductVariantModel? variant,
    required double quantity,
  }) async {
    if (_currentUid() != buyerId || buyerId == product.sellerId) {
      throw StateError('Tài khoản yêu cầu không hợp lệ.');
    }
    final liveDoc = await _firestore
        .collection('products')
        .doc(product.id)
        .get(const GetOptions(source: Source.server));
    if (!liveDoc.exists) throw StateError('Sản phẩm không tồn tại.');
    final live = ProductModel.fromMap(liveDoc.data()!, liveDoc.id);
    if (live.sellerId != product.sellerId ||
        live.status != 'active' ||
        live.moderationStatus != 'approved' ||
        live.saleType != 'quote_required') {
      throw StateError('Sản phẩm không còn nhận báo giá.');
    }
    final chosen = resolveVariant(live, variant?.variantId);
    if (live.variants.isNotEmpty && chosen == null) {
      throw StateError('Vui lòng chọn quy cách hợp lệ.');
    }
    final issue = quantityIssue(
      live,
      quantity,
      variant: chosen,
      checkStock: false,
    );
    if (issue != null) throw StateError(issue);
    final stores = await _sellerStores(live.sellerId);
    final storeDoc = await stores.single.get(
      const GetOptions(source: Source.server),
    );
    final store = StoreModel.fromMap(storeDoc.data() ?? {}, storeDoc.id);
    if (!store.canSell ||
        store.ownerId != live.sellerId ||
        (live.storeId?.isNotEmpty == true && live.storeId != storeDoc.id)) {
      throw StateError('Gian hàng không còn nhận yêu cầu báo giá.');
    }
    final docRef = _firestore.collection('quote_requests').doc();
    final now = DateTime.now().millisecondsSinceEpoch;

    final request = QuoteRequestModel(
      id: docRef.id,
      buyerId: buyerId,
      buyerName: buyerName,
      sellerId: live.sellerId,
      sellerName: store.storeName,
      productId: live.id,
      productName: live.name,
      productImage: live.images.isNotEmpty ? live.images.first : '',
      variantName: chosen?.name,
      variantId: chosen?.variantId,
      quantity: quantity,
      unit: live.unit,
      currentVersion: 1,
      status: 'pending',
      versions: [],
      createdAt: now,
      updatedAt: now,
    );

    await docRef.set(request.toMap());

    unawaited(
      _sendQuoteChatNotification(
        buyerId: buyerId,
        sellerId: product.sellerId,
        quoteId: docRef.id,
        message: '🏷️ Đã gửi yêu cầu báo giá cho: ${product.name}',
      ),
    );

    return docRef.id;
  }

  Future<void> submitQuoteOffer({
    required String quoteId,
    required int itemPrice,
    required int shippingFee,
    required int validHours,
    required String notes,
  }) async {
    if (itemPrice <= 0 || shippingFee < 0 || validHours <= 0) {
      throw StateError('Giá và thời hạn báo giá không hợp lệ.');
    }
    final docRef = _firestore.collection('quote_requests').doc(quoteId);
    final quote = await _firestore.runTransaction((tx) async {
      final doc = await tx.get(docRef);
      if (!doc.exists) throw StateError('Yêu cầu báo giá không tồn tại.');
      final current = QuoteRequestModel.fromMap(doc.data()!, doc.id);
      if (current.sellerId != _currentUid() ||
          current.buyerId == current.sellerId ||
          !['pending', 'quoted'].contains(current.status)) {
        throw StateError('Không có quyền gửi báo giá ở trạng thái này.');
      }
      final stores = await _sellerStores(current.sellerId);
      final storeDoc = await tx.get(stores.single);
      final productDoc = await tx.get(
        _firestore.collection('products').doc(current.productId),
      );
      final store = StoreModel.fromMap(storeDoc.data() ?? {}, storeDoc.id);
      if (!storeDoc.exists ||
          !store.canSell ||
          store.ownerId != _currentUid() ||
          !productDoc.exists) {
        throw StateError('Gian hàng hoặc sản phẩm không còn hợp lệ.');
      }
      final product = ProductModel.fromMap(productDoc.data()!, productDoc.id);
      if (product.sellerId != current.sellerId ||
          product.saleType != 'quote_required' ||
          product.status != 'active' ||
          product.moderationStatus != 'approved' ||
          product.unit != current.unit ||
          (product.storeId?.isNotEmpty == true &&
              product.storeId != storeDoc.id)) {
        throw StateError('Sản phẩm không còn đủ điều kiện gửi báo giá.');
      }
      var variant = resolveVariant(product, current.variantId);
      if (variant == null &&
          current.variantId == null &&
          current.variantName != null) {
        final matches = product.variants
            .where((v) => v.name == current.variantName)
            .toList();
        if (matches.length == 1) variant = matches.single;
      }
      if ((product.variants.isNotEmpty || current.variantId != null) &&
          variant == null) {
        throw StateError('Quy cách yêu cầu báo giá không còn hợp lệ.');
      }
      final issue = quantityIssue(
        product,
        current.quantity,
        variant: variant,
        checkStock: false,
      );
      if (issue != null) throw StateError(issue);
      final now = DateTime.now().millisecondsSinceEpoch;
      final version = QuoteVersionModel(
        version: current.currentVersion + 1,
        itemPrice: itemPrice,
        shippingFee: shippingFee,
        grandTotal: (itemPrice * current.quantity).round() + shippingFee,
        validUntil: now + validHours * 3600000,
        notes: notes,
        createdAt: now,
      );
      tx.update(docRef, {
        'currentVersion': version.version,
        'status': 'quoted',
        'versions': [
          ...current.versions.map((v) => v.toMap()),
          version.toMap(),
        ],
        'updatedAt': now,
      });
      return current;
    });
    unawaited(
      _sendQuoteChatNotification(
        buyerId: quote.buyerId,
        sellerId: quote.sellerId,
        quoteId: quoteId,
        message: 'Người bán đã gửi báo giá mới. Vui lòng xem chi tiết.',
      ),
    );
  }

  Future<String> acceptQuoteOffer({
    required String quoteId,
    int? expectedVersion,
    required String deliveryAddress,
    required String contactPhone,
  }) async {
    final docRef = _firestore.collection('quote_requests').doc(quoteId);
    final doc = await docRef.get(const GetOptions(source: Source.server));
    if (!doc.exists) throw Exception('Yêu cầu báo giá không tồn tại');

    final quote = QuoteRequestModel.fromMap(doc.data()!, doc.id);

    final version = quote.latestVersion;
    if (version == null) throw Exception('Chưa có báo giá nào được gửi!');
    if (expectedVersion == null || version.version != expectedVersion) {
      throw StateError('Báo giá đã thay đổi. Vui lòng xem lại phiên bản mới.');
    }

    final orderId = await _orderRepository.createOrderFromQuote(
      quote: quote,
      version: version,
      deliveryAddress: deliveryAddress,
      contactPhone: contactPhone,
    );

    return orderId;
  }

  Future<void> _sendQuoteChatNotification({
    required String buyerId,
    required String sellerId,
    required String quoteId,
    required String message,
  }) async {
    final sender = _currentUid();
    if (sender == null || ![buyerId, sellerId].contains(sender)) return;
    try {
      await ChatRepository(
        firestore: _firestore,
        database: _database,
      ).sendMessage(
        senderId: sender,
        receiverId: sender == buyerId ? sellerId : buyerId,
        message: message,
        metadata: {'quoteId': quoteId},
      );
    } catch (error) {
      // The quote already has its own acknowledged record and realtime inbox.
      // A chat permission/network failure must not undo it or invite duplicate offers.
      debugPrint(
        'Quote saved; chat notification not acknowledged: ${error.runtimeType}',
      );
    }
  }
}
