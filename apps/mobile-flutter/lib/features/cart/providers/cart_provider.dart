import 'dart:async';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/providers/firebase_providers.dart';
import '../../auth/providers/auth_provider.dart';
import '../../products/models/product_model.dart';
import '../models/cart_model.dart';
import '../models/cart_validation.dart';
import '../repositories/cart_repository.dart';

final cartProvider = StateNotifierProvider<CartNotifier, List<CartItemModel>>((
  ref,
) {
  return CartNotifier(
    firestore: ref.watch(firestoreProvider),
    currentUserId: ref.watch(currentUserProvider)?.uid,
  );
});
final cartItemCountProvider = Provider<int>(
  (ref) => ref.watch(cartProvider).length,
);
final cartStatusProvider = StreamProvider<CartStatus>(
  (ref) => ref.watch(cartProvider.notifier).watchStatus(),
);

List<CartGroupModel> groupCartItems(List<CartItemModel> items) {
  final groups = <String, List<CartItemModel>>{};
  for (final item in items) {
    groups.putIfAbsent(item.sellerId, () => []).add(item);
  }
  return [
    for (final entry in groups.entries)
      CartGroupModel(
        sellerId: entry.key,
        sellerName: entry.value.first.sellerName.isNotEmpty
            ? entry.value.first.sellerName
            : 'Người bán',
        items: entry.value,
      ),
  ];
}

final cartGroupsProvider = Provider<List<CartGroupModel>>(
  (ref) => groupCartItems(ref.watch(cartProvider)),
);

class CartStatus {
  final bool loading;
  final bool saving;
  final String? error;
  const CartStatus({this.loading = false, this.saving = false, this.error});
}

class CartNotifier extends StateNotifier<List<CartItemModel>> {
  final String? currentUserId;
  final CartRepository? _repository;
  final _statuses = StreamController<CartStatus>.broadcast();
  CartStatus _status = const CartStatus(loading: true);
  late final Future<void> _ready;
  Future<void> _queue = Future.value();
  bool _closed = false;
  CartNotifier({
    FirebaseFirestore? firestore,
    required this.currentUserId,
    CartRepository? repository,
  }) : _repository =
           repository ??
           (currentUserId == null
               ? null
               : FirestoreCartRepository(
                   firestore: firestore!,
                   uid: currentUserId,
                 )),
       super([]) {
    _ready = _load();
  }
  Stream<CartStatus> watchStatus() async* {
    yield _status;
    yield* _statuses.stream;
  }

  void _report(CartStatus value) {
    if (_closed) return;
    _status = value;
    _statuses.add(value);
  }

  String _error(Object error) => error is StateError
      ? error.message.toString()
      : error is FirebaseException && error.code == 'permission-denied'
      ? 'Không có quyền truy cập giỏ hàng. Vui lòng thử đăng nhập lại.'
      : 'Không đồng bộ được giỏ hàng. Kiểm tra kết nối và thử lại.';

  Future<List<CartItemModel>> _validate(List<CartItemModel> items) async {
    final products = <String, ProductModel?>{};
    final errors = <String>{};
    await Future.wait(
      items.map((item) => item.productId).toSet().map((id) async {
        try {
          products[id] = await _repository!
              .product(id)
              .timeout(const Duration(seconds: 15));
        } catch (_) {
          errors.add(id);
        }
      }),
    );
    final stores = <String, bool>{};
    await Future.wait(
      items.map((item) => item.sellerId).toSet().map((id) async {
        try {
          stores[id] = await _repository!
              .sellerCanSell(id)
              .timeout(const Duration(seconds: 15));
        } catch (_) {
          /* An unknown store status is not permission to purchase. */
        }
      }),
    );
    return [
      for (final item in items)
        item.malformed
            ? item
            : errors.contains(item.productId) ||
                  !stores.containsKey(item.sellerId)
            ? item.copyWith(
                isValidated: false,
                isAvailable: false,
                issue:
                    'Không kiểm tra được sản phẩm hoặc gian hàng. Hãy tải lại.',
              )
            : stores[item.sellerId] != true
            ? item.copyWith(
                isValidated: true,
                isAvailable: false,
                issue: 'Gian hàng không còn được phép bán.',
              )
            : validateCartItem(item, products[item.productId]),
    ];
  }

  Future<void> _load() async {
    if (_repository == null ||
        currentUserId == null ||
        currentUserId!.trim().isEmpty) {
      _report(const CartStatus());
      return;
    }
    _report(const CartStatus(loading: true));
    try {
      if (state.isEmpty) {
        try {
          final cached = await _repository.cached();
          if (!_closed) state = cached;
        } catch (_) {
          /* Read server even when the local cache is malformed. */
        }
      }
      final loaded = await _repository.load().timeout(
        const Duration(seconds: 15),
      );
      final validated = await _validate(loaded);
      if (!_closed) state = validated;
      _report(const CartStatus());
    } catch (error) {
      _report(CartStatus(error: _error(error)));
    }
  }

  Future<void> reload() {
    final operation = _queue.then((_) async {
      await _ready;
      await _load();
    });
    _queue = operation.catchError((Object _) {});
    return operation;
  }

  Future<void> _edit(CartEdit change) {
    final operation = _queue.then((_) async {
      await _ready;
      if (_closed) return;
      if (_repository == null ||
          currentUserId == null ||
          currentUserId!.trim().isEmpty) {
        throw StateError('Vui lòng đăng nhập để sửa giỏ hàng.');
      }
      _report(const CartStatus(saving: true));
      try {
        final next = await _repository.edit(change);
        final validated = await _validate(next);
        if (!_closed) state = validated;
        _report(const CartStatus());
      } catch (error) {
        _report(CartStatus(error: _error(error)));
        rethrow;
      }
    });
    _queue = operation.catchError((Object _) {});
    return operation;
  }

  Future<void> addToCart({
    required String userId,
    required ProductModel product,
    ProductVariantModel? variant,
    required double quantity,
  }) {
    if (userId.trim().isEmpty ||
        currentUserId == null ||
        userId != currentUserId ||
        _closed) {
      return Future.error(
        StateError('Giỏ hàng không thuộc tài khoản hiện tại.'),
      );
    }
    return _edit((items, read) async {
      if (!await _repository!.sellerCanSell(product.sellerId)) {
        throw StateError('Gian hàng không còn được phép bán.');
      }
      final live = await read(product.id);
      final matching = items
          .where(
            (item) =>
                item.productId == product.id &&
                item.variantId == variant?.variantId,
          )
          .toList();
      final total = matching.fold<double>(
        quantity,
        (subtotal, item) => subtotal + item.quantity,
      );
      final candidate = CartItemModel(
        cartItemId: '${product.id}_${variant?.variantId ?? "default"}',
        productId: product.id,
        sellerId: product.sellerId,
        sellerName: product.sellerName,
        productName: product.name,
        variantId: variant?.variantId,
        saleType: product.saleType,
        unitPrice: product.listedPrice,
        quantity: total,
      );
      final checked = validateCartItem(candidate, live);
      if (!checked.canCheckout) {
        throw StateError(checked.issue ?? 'Không thêm được sản phẩm.');
      }
      return [...items.where((item) => !matching.contains(item)), checked];
    });
  }

  Future<void> updateQuantity(String id, double quantity) =>
      _changeQuantity(id, (_) => quantity);
  Future<void> adjustQuantity(String id, double delta) =>
      _changeQuantity(id, (old) => old + delta);
  Future<void> _changeQuantity(
    String id,
    double Function(double) nextQuantity,
  ) => _edit((items, read) async {
    final next = <CartItemModel>[];
    for (final item in items) {
      if (item.cartItemId != id) {
        next.add(item);
        continue;
      }
      final product = await read(item.productId);
      final quantity = nextQuantity(item.quantity);
      final checked = validateCartItem(
        item.copyWith(quantity: quantity),
        product,
      );
      final reducingUnavailableStock =
          product != null &&
          quantity < item.quantity &&
          checked.stock != null &&
          quantityIssue(
                product,
                quantity,
                variant: resolveVariant(product, item.variantId),
                checkStock: false,
              ) ==
              null;
      if (!checked.canCheckout && !reducingUnavailableStock) {
        throw StateError(checked.issue ?? 'Số lượng không hợp lệ.');
      }
      next.add(checked);
    }
    return next;
  });
  Future<void> toggleItemSelection(String id) => _edit(
    (items, read) async => [
      for (final item in items)
        item.cartItemId == id
            ? item.copyWith(isSelected: !item.isSelected)
            : item,
    ],
  );
  Future<void> toggleGroupSelection(String sellerId, bool selected) => _edit(
    (items, read) async => [
      for (final item in items)
        item.sellerId == sellerId &&
                validateCartItem(item, await read(item.productId)).canCheckout
            ? item.copyWith(isSelected: selected)
            : item,
    ],
  );
  Future<void> removeItem(String id) => _edit(
    (items, read) async =>
        items.where((item) => item.cartItemId != id).toList(),
  );
  Future<void> clearPurchasedItems(List<CartItemModel> purchased) => _edit((
    items,
    read,
  ) async {
    final result = <CartItemModel>[];
    for (final item in items) {
      final bought = purchased
          .where(
            (row) =>
                row.productId == item.productId &&
                row.variantId == item.variantId,
          )
          .fold<double>(0, (subtotal, row) => subtotal + row.quantity);
      if (bought == 0) {
        result.add(item);
      } else if (item.quantity > bought) {
        result.add(item.copyWith(quantity: item.quantity - bought));
      }
    }
    return result;
  });
  Future<void> clearSelectedItems(String sellerId) => clearPurchasedItems(
    state
        .where(
          (item) =>
              item.sellerId == sellerId && item.isSelected && item.canCheckout,
        )
        .toList(),
  );
  @override
  void dispose() {
    _closed = true;
    _statuses.close();
    super.dispose();
  }
}
