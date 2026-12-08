import 'dart:convert';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../products/models/product_model.dart';
import '../../store/models/store_model.dart';
import '../models/cart_model.dart';

typedef ProductReader = Future<ProductModel?> Function(String id);
typedef CartEdit =
    Future<List<CartItemModel>> Function(
      List<CartItemModel> current,
      ProductReader readProduct,
    );

abstract class CartRepository {
  Future<List<CartItemModel>> load();
  Future<List<CartItemModel>> cached();
  Future<List<CartItemModel>> edit(CartEdit change);
  Future<ProductModel?> product(String id);
  Future<bool> sellerCanSell(String sellerId);
}

class FirestoreCartRepository implements CartRepository {
  final FirebaseFirestore firestore;
  final String uid;
  final String? Function() _currentUid;
  FirestoreCartRepository({
    required this.firestore,
    required this.uid,
    String? Function()? currentUid,
  }) : _currentUid =
           currentUid ?? (() => FirebaseAuth.instance.currentUser?.uid);
  void _owner() {
    if (uid.trim().isEmpty || uid.contains('/') || _currentUid() != uid) {
      throw StateError(
        'Vui lòng đăng nhập đúng tài khoản để truy cập giỏ hàng.',
      );
    }
  }

  DocumentReference<Map<String, dynamic>> get _cart => _ownedCart();
  DocumentReference<Map<String, dynamic>> _ownedCart() {
    _owner();
    return firestore.collection('carts').doc(uid);
  }

  @override
  Future<List<CartItemModel>> cached() async {
    _owner();
    final raw = (await SharedPreferences.getInstance()).getString('cart_$uid');
    return raw == null ? [] : CartItemModel.parseItems(jsonDecode(raw));
  }

  Future<void> _cache(List<CartItemModel> items) async {
    // Local cache failure must never turn an acknowledged server write into a retry.
    try {
      _owner();
      await (await SharedPreferences.getInstance()).setString(
        'cart_$uid',
        jsonEncode(items.map((item) => item.toStoredValue()).toList()),
      );
    } catch (_) {
      /* Server remains authoritative. */
    }
  }

  @override
  Future<List<CartItemModel>> load() async {
    final doc = await _cart.get(const GetOptions(source: Source.server));
    final items = CartItemModel.parseItems(doc.data()?['items']);
    await _cache(items);
    return items;
  }

  @override
  Future<ProductModel?> product(String id) async {
    if (id.isEmpty || id.contains('/')) return null;
    final doc = await firestore
        .collection('products')
        .doc(id)
        .get(const GetOptions(source: Source.server));
    return doc.exists ? ProductModel.fromMap(doc.data()!, doc.id) : null;
  }

  @override
  Future<bool> sellerCanSell(String sellerId) async {
    if (sellerId.isEmpty) return false;
    final stores = await firestore
        .collection('stores')
        .where('ownerId', isEqualTo: sellerId)
        .limit(2)
        .get(const GetOptions(source: Source.server));
    return stores.docs.length == 1 &&
        StoreModel.fromMap(
          stores.docs.single.data(),
          stores.docs.single.id,
        ).canSell;
  }

  @override
  Future<List<CartItemModel>> edit(CartEdit change) async {
    // Read current server cart inside the transaction: concurrent edits cannot overwrite
    // another device's lines. All transform/product reads happen before the only write.
    final next = await firestore.runTransaction((tx) async {
      final doc = await tx.get(_cart);
      final current = CartItemModel.parseItems(doc.data()?['items']);
      final next = await change(current, (id) async {
        if (id.isEmpty || id.contains('/')) return null;
        final product = await tx.get(firestore.collection('products').doc(id));
        return product.exists
            ? ProductModel.fromMap(product.data()!, product.id)
            : null;
      });
      tx.set(_cart, {
        'userId': uid,
        'items': next.map((item) => item.toStoredValue()).toList(),
        'updatedAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));
      return next;
    });
    await _cache(next);
    return next;
  }
}
