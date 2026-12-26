import 'package:flutter_test/flutter_test.dart';
import 'package:toptop_flutter/features/cart/models/cart_model.dart';
import 'package:toptop_flutter/features/cart/providers/cart_provider.dart';
import 'package:toptop_flutter/features/cart/repositories/cart_repository.dart';
import 'package:toptop_flutter/features/products/models/product_model.dart';
import 'marketplace_transactions_test.dart' show rawProduct, line;

class ControlledCartRepository implements CartRepository {
  List<CartItemModel> rows;
  Map<String, ProductModel> products;
  bool failLoad = false, failWrite = false, storeOpen = true;
  int writes = 0, active = 0, maximumActive = 0;
  ControlledCartRepository(this.rows, this.products);
  @override
  Future<List<CartItemModel>> cached() async =>
      rows.map((item) => CartItemModel.fromMap(item.toMap())).toList();
  @override
  Future<List<CartItemModel>> load() async {
    if (failLoad) throw StateError('offline');
    return List.of(rows);
  }

  @override
  Future<ProductModel?> product(String id) async => products[id];
  @override
  Future<bool> sellerCanSell(String sellerId) async => storeOpen;
  @override
  Future<List<CartItemModel>> edit(CartEdit change) async {
    active++;
    if (active > maximumActive) maximumActive = active;
    try {
      await Future<void>.delayed(const Duration(milliseconds: 1));
      if (failWrite) throw StateError('denied');
      final next = await change(List.of(rows), product);
      rows = next;
      writes++;
      return List.of(rows);
    } finally {
      active--;
    }
  }
}

void main() {
  late ControlledCartRepository repository;
  late CartNotifier cart;
  setUp(() async {
    repository = ControlledCartRepository(
      [line('p', 's')],
      {'p': ProductModel.fromMap(rawProduct('s'), 'p')},
    );
    cart = CartNotifier(currentUserId: 'buyer', repository: repository);
    await cart.reload();
  });
  tearDown(() => cart.dispose());
  test(
    'Loading is read-only; failures keep cache unvalidated instead of writing it back',
    () async {
      expect(repository.writes, 0);
      final offline = ControlledCartRepository([line('p', 's')], {})
        ..failLoad = true;
      final cached = CartNotifier(currentUserId: 'buyer', repository: offline);
      await cached.reload();
      expect(cached.state.single.canCheckout, false);
      expect(offline.writes, 0);
      cached.dispose();
    },
  );
  test('Rejected quantity write keeps original quantity', () async {
    repository.failWrite = true;
    await expectLater(cart.updateQuantity('p_default', 2), throwsStateError);
    expect(cart.state.single.quantity, 1);
    expect(repository.rows.single.quantity, 1);
  });
  test(
    'Rapid mutations serialize; new quantities cannot be overwritten by an older completion',
    () async {
      await Future.wait([
        cart.updateQuantity('p_default', 2),
        cart.updateQuantity('p_default', 3),
      ]);
      expect(repository.maximumActive, 1);
      expect(cart.state.single.quantity, 3);
    },
  );
  test('Minimum, step and stock are validated before write', () async {
    await expectLater(cart.updateQuantity('p_default', 0), throwsStateError);
    await expectLater(cart.updateQuantity('p_default', 1.5), throwsStateError);
    await expectLater(cart.updateQuantity('p_default', 11), throwsStateError);
    expect(repository.writes, 0);
  });
  test(
    'Adding same product and variant merges into one authoritative cart row',
    () async {
      await cart.addToCart(
        userId: 'buyer',
        product: repository.products['p']!,
        quantity: 2,
      );
      expect(cart.state, hasLength(1));
      expect(cart.state.single.quantity, 3);
      await expectLater(
        cart.addToCart(
          userId: 'someone-else',
          product: repository.products['p']!,
          quantity: 1,
        ),
        throwsStateError,
      );
    },
  );
  test(
    'Quote-only and unavailable stores never enter fixed-price purchase',
    () async {
      repository.products['p'] = ProductModel.fromMap({
        ...rawProduct('s'),
        'saleType': 'quote_required',
      }, 'p');
      await cart.reload();
      expect(cart.state.single.canCheckout, false);
      await expectLater(
        cart.addToCart(
          userId: 'buyer',
          product: repository.products['p']!,
          quantity: 1,
        ),
        throwsStateError,
      );
      repository.storeOpen = false;
      await cart.reload();
      expect(cart.state.single.issue, contains('Gian hàng'));
    },
  );
  test(
    'One missing product does not hide valid rows; removal is explicit',
    () async {
      repository.rows.add(line('missing', 's'));
      await cart.reload();
      expect(cart.state, hasLength(2));
      expect(cart.state.first.canCheckout, true);
      expect(cart.state.last.canCheckout, false);
      await cart.removeItem('missing_default');
      expect(cart.state, hasLength(1));
    },
  );
  test('Short and missing seller names do not throw during grouping', () {
    final groups = groupCartItems([
      line('a', 'x').copyWith(sellerName: ''),
      line('b', '').copyWith(sellerName: ''),
    ]);
    expect(groups, hasLength(2));
    expect(groups.first.sellerName, 'Người bán');
  });
}
