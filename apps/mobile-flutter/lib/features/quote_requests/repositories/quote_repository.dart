// The repository intentionally keeps the auth callback injectable for tests.
// ignore_for_file: prefer_initializing_formals
import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:firebase_auth/firebase_auth.dart';
import '../../cart/models/cart_validation.dart';
import '../../chat/repositories/chat_repository.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_database/firebase_database.dart' hide Transaction;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/providers/firebase_providers.dart';
import '../../../core/services/application_api.dart';
import '../../../core/utils/commerce_money.dart';
import '../../orders/repositories/order_repository.dart';
import '../../products/models/product_model.dart';
import '../../store/models/store_model.dart';
import '../models/quote_model.dart';
import '../../auth/providers/auth_provider.dart';

final quoteRepositoryProvider = Provider<QuoteRepository>((ref) {
  return QuoteRepository(
    firestore: ref.watch(firestoreProvider),
    database: ref.watch(realtimeDbProvider),
    orderRepository: ref.watch(orderRepositoryProvider),
    api: ApplicationApi(),
  );
});

final userQuotesStreamProvider = StreamProvider.autoDispose
    .family<List<QuoteRequestModel>, String>((ref, userId) {
      if (ref.watch(currentUserProvider.select((u) => u?.uid)) != userId) {
        return Stream.error(StateError('Phiên đăng nhập đã thay đổi.'));
      }
      return ref.watch(quoteRepositoryProvider).watchUserQuotes(userId);
    });

final quoteDetailStreamProvider = StreamProvider.autoDispose
    .family<QuoteRequestModel?, String>((ref, quoteId) {
      if (ref.watch(currentUserProvider.select((u) => u?.uid)) == null) {
        return Stream.error(StateError('Vui lòng đăng nhập.'));
      }
      return ref.watch(quoteRepositoryProvider).watchQuoteDetail(quoteId);
    });

class QuoteRepository {
  final FirebaseFirestore _firestore;
  final FirebaseDatabase _database;
  final OrderRepository _orderRepository;
  final String? Function() _currentUid;
  final ApplicationApi? _api;
  final _rejectRequests = <(String, String, int, String, String), String>{};
  final _rejectInFlight =
      <(String, String, int, String, String), Future<void>>{};
  int _rejectSequence = 0;

  // The callback remains injectable for emulator tests; keep the explicit
  // assignment alongside the optional trusted API client.
  QuoteRepository({
    required this._firestore,
    required this._database,
    required this._orderRepository,
    String? Function()? currentUid,
    ApplicationApi? api,
  }) : _currentUid =
           currentUid ?? (() => FirebaseAuth.instance.currentUser?.uid),
       _api = api;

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

  Future<bool> _matchesStore(
    ProductModel product,
    String canonicalStoreId, {
    Transaction? transaction,
  }) async {
    final storedId = product.storeId;
    if (storedId == null || storedId.isEmpty || storedId == canonicalStoreId) {
      return true;
    }
    if (storedId != product.sellerId) return false;
    final alias = _firestore.collection('stores').doc(storedId);
    final snapshot = transaction == null
        ? await alias.get(const GetOptions(source: Source.server))
        : await transaction.get(alias);
    // _sellerStores has already established a unique owner-linked store.
    // An existing document at the old ID is never silently reinterpreted.
    return !snapshot.exists;
  }

  Stream<List<QuoteRequestModel>> watchUserQuotes(String userId) {
    if (userId.isEmpty) return Stream.value([]);
    if (_currentUid() != userId)
      return Stream.error(StateError('Phiên đăng nhập đã thay đổi.'));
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
          if (_currentUid() != userId)
            throw StateError('Phiên đăng nhập đã thay đổi.');
          final quotes = snapshot.docs
              .map((doc) => QuoteRequestModel.fromMap(doc.data(), doc.id))
              .toList();
          quotes.sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
          return quotes;
        });
  }

  Stream<QuoteRequestModel?> watchQuoteDetail(String quoteId) {
    if (quoteId.isEmpty) return Stream.value(null);
    final viewer = _currentUid();
    if (viewer == null) return Stream.error(StateError('Vui lòng đăng nhập.'));
    return _firestore.collection('quote_requests').doc(quoteId).snapshots().map(
      (doc) {
        if (_currentUid() != viewer)
          throw StateError('Phiên đăng nhập đã thay đổi.');
        if (!doc.exists) return null;
        if (doc.data()?['buyerId'] != viewer &&
            doc.data()?['sellerId'] != viewer) {
          throw StateError('Không có quyền xem báo giá này.');
        }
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
        !(await _matchesStore(live, storeDoc.id))) {
      throw StateError('Gian hàng không còn nhận yêu cầu báo giá.');
    }
    if (_currentUid() != buyerId) {
      throw StateError('Phiên đăng nhập đã thay đổi.');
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
        senderId: buyerId,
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
    required int expectedVersion,
    required int itemPrice,
    required int shippingFee,
    required int validHours,
    required String notes,
  }) async {
    if (itemPrice <= 0 ||
        shippingFee < 0 ||
        validHours <= 0 ||
        expectedVersion < 1) {
      throw StateError('Giá và thời hạn báo giá không hợp lệ.');
    }
    final sellerId = _currentUid();
    if (sellerId == null) throw StateError('Vui lòng đăng nhập.');
    final docRef = _firestore.collection('quote_requests').doc(quoteId);
    final quote = await _firestore.runTransaction((tx) async {
      final doc = await tx.get(docRef);
      if (!doc.exists) throw StateError('Yêu cầu báo giá không tồn tại.');
      final current = QuoteRequestModel.fromMap(doc.data()!, doc.id);
      if (_currentUid() != sellerId ||
          current.sellerId != sellerId ||
          current.buyerId == current.sellerId ||
          !['pending', 'quoted'].contains(current.status)) {
        throw StateError('Không có quyền gửi báo giá ở trạng thái này.');
      }
      if (current.currentVersion != expectedVersion) {
        final last = current.latestVersion;
        // An exact retry after an uncertain acknowledgement must not append a
        // second offer or send a second chat notice. Different stale intent fails.
        if (current.status == 'quoted' &&
            current.currentVersion == expectedVersion + 1 &&
            last != null &&
            last.version == current.currentVersion &&
            last.itemPrice == itemPrice &&
            last.shippingFee == shippingFee &&
            last.notes == notes &&
            last.validUntil - last.createdAt == validHours * 3600000 &&
            last.grandTotal ==
                quoteGrandTotal(
                  unitPrice: itemPrice,
                  quantity: current.quantity,
                  shippingFee: shippingFee,
                )) {
          return null;
        }
        throw StateError('Báo giá đã thay đổi. Hãy mở lại trước khi phản hồi.');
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
          !(await _matchesStore(product, storeDoc.id, transaction: tx))) {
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
        grandTotal: quoteGrandTotal(
          unitPrice: itemPrice,
          quantity: current.quantity,
          shippingFee: shippingFee,
        ),
        validUntil: now + validHours * 3600000,
        notes: notes,
        createdAt: now,
      );
      if (_currentUid() != sellerId) {
        throw StateError('Phiên đăng nhập đã thay đổi.');
      }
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
    if (quote == null) return;
    unawaited(
      _sendQuoteChatNotification(
        senderId: sellerId,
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
    if (_currentUid() == null) {
      throw StateError('Vui lòng đăng nhập để chấp nhận báo giá.');
    }
    final docRef = _firestore.collection('quote_requests').doc(quoteId);
    final doc = await docRef.get(const GetOptions(source: Source.server));
    if (!doc.exists) throw Exception('Yêu cầu báo giá không tồn tại');

    final quote = QuoteRequestModel.fromMap(doc.data()!, doc.id);
    if (_currentUid() != quote.buyerId || quote.buyerId == quote.sellerId) {
      throw StateError('Chỉ người mua của báo giá mới được chấp nhận.');
    }

    final version = quote.latestVersion;
    if (version == null) throw Exception('Chưa có báo giá nào được gửi!');
    if (expectedVersion == null || version.version != expectedVersion) {
      throw StateError('Báo giá đã thay đổi. Vui lòng xem lại phiên bản mới.');
    }
    if (DateTime.now().millisecondsSinceEpoch >= version.validUntil) {
      throw StateError('Báo giá đã hết hạn. Vui lòng yêu cầu phiên bản mới.');
    }

    final orderId = await _orderRepository.createOrderFromQuote(
      quote: quote,
      version: version,
      deliveryAddress: deliveryAddress,
      contactPhone: contactPhone,
    );

    return orderId;
  }

  Future<void> rejectQuote({
    required String quoteId,
    required int expectedVersion,
    required String expectedStatus,
    String reason = '',
  }) {
    final uid = _currentUid();
    if (uid == null) throw StateError('Vui lòng đăng nhập để từ chối báo giá.');
    if (expectedVersion < 1 ||
        !['pending', 'quoted'].contains(expectedStatus)) {
      throw StateError('Hãy mở lại báo giá trước khi từ chối.');
    }
    final api = _api;
    if (api == null) {
      throw StateError(
        'Từ chối báo giá cần dịch vụ giao dịch tin cậy của ViFarm.',
      );
    }
    final key = (uid, quoteId, expectedVersion, expectedStatus, reason.trim());
    return _rejectInFlight.putIfAbsent(key, () async {
      try {
        final health = await api.get('/health');
        if (_currentUid() != uid)
          throw StateError('Phiên đăng nhập đã thay đổi.');
        if (health['capabilities'] is! Map ||
            (health['capabilities'] as Map)['quoteActionPreimages'] != true) {
          throw StateError(
            'API cần nạp bản cập nhật báo giá trước khi từ chối.',
          );
        }
        final request = _rejectRequests.putIfAbsent(
          key,
          () =>
              'reject_${DateTime.now().microsecondsSinceEpoch}_${++_rejectSequence}',
        );
        await api.post('/v1/quotes/${Uri.encodeComponent(quoteId)}/reject', {
          'requestId': request,
          'expectedVersion': expectedVersion,
          'expectedStatus': expectedStatus,
          'reason': reason.trim(),
        });
        if (_currentUid() != uid)
          throw StateError('Phiên đăng nhập đã thay đổi.');
      } finally {
        _rejectInFlight.remove(key);
      }
    });
  }

  Future<void> _sendQuoteChatNotification({
    required String senderId,
    required String buyerId,
    required String sellerId,
    required String quoteId,
    required String message,
  }) async {
    if (_currentUid() != senderId || ![buyerId, sellerId].contains(senderId))
      return;
    try {
      await ChatRepository(
        firestore: _firestore,
        database: _database,
      ).sendMessage(
        senderId: senderId,
        receiverId: senderId == buyerId ? sellerId : buyerId,
        message: message,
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
