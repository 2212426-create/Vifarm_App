import 'package:toptop_flutter/features/delivery/models/shipping_configuration.dart';
import 'package:toptop_flutter/features/delivery/repositories/delivery_repository.dart';
import 'package:toptop_flutter/features/delivery/models/delivery_address_model.dart';
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:toptop_flutter/core/theme/app_theme.dart';
import 'package:toptop_flutter/features/auth/providers/auth_provider.dart';
import 'package:toptop_flutter/features/cart/layouts/cart_screen.dart';
import 'package:toptop_flutter/features/cart/models/cart_model.dart';
import 'package:toptop_flutter/features/cart/providers/cart_provider.dart';
import 'package:toptop_flutter/features/orders/layouts/checkout_screen.dart';
import 'package:toptop_flutter/features/orders/repositories/order_repository.dart';
import 'marketplace_stabilization_test.dart' show TestBuyer;
import 'marketplace_transactions_test.dart' show line;

class SnapshotCart extends CartNotifier {
  int quantityUpdates = 0;
  SnapshotCart(List<CartItemModel> rows) : super(currentUserId: null) {
    state = rows;
  }
  @override
  Future<void> updateQuantity(String id, double quantity) async {
    quantityUpdates++;
    state = [
      for (final row in state)
        row.cartItemId == id ? row.copyWith(quantity: quantity) : row,
    ];
  }
}

class PendingOrders implements OrderRepository {
  final pending = Completer<List<String>>();
  int attempts = 0;
  int previews = 0;
  @override
  Future<Map<String, dynamic>> previewOrdersFromCart({
    required String checkoutId,
    required String contactPhone,
    required String deliveryAddress,
    required List<CartGroupModel> cartGroups,
    required Map<String, String> selectedShippingMethods,
    required Map<String, dynamic> deliveryAddressSnapshot,
  }) async {
    previews++;
    return {
      'checkoutQuoteId': 'server-quote',
      'expiresAtMs': DateTime.now().millisecondsSinceEpoch + 120000,
      'itemTotal': 100000,
      'shippingFee': 22500,
      'grandTotal': 122500,
    };
  }

  @override
  String newCheckoutId() => 'stable';
  @override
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
    String? checkoutQuoteId,
  }) {
    attempts++;
    return pending.future;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  testWidgets(
    'cart direct quantity input submits once and cancel does not save',
    (tester) async {
      final cart = SnapshotCart([
        line('a', 'seller-a').copyWith(quantity: 5, stock: 10),
      ]);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            currentUserProvider.overrideWithValue(TestBuyer()),
            cartProvider.overrideWith((ref) => cart),
            cartStatusProvider.overrideWith(
              (ref) => Stream.value(const CartStatus()),
            ),
          ],
          child: MaterialApp(
            theme: AppTheme.lightTheme,
            home: const CartScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('5 kg'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextFormField), '0');
      await tester.tap(find.text('Cập nhật số lượng'));
      await tester.pumpAndSettle();
      expect(cart.quantityUpdates, 0);
      await tester.enterText(find.byType(TextFormField), '1');
      await tester.tap(find.text('Cập nhật số lượng'));
      await tester.pumpAndSettle();
      expect(cart.quantityUpdates, 1);
      expect(cart.state.single.quantity, 1);
      await tester.tap(find.text('1 kg'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextFormField), '3');
      await tester.tap(find.text('Hủy'));
      await tester.pumpAndSettle();
      expect(cart.quantityUpdates, 1);
      expect(cart.state.single.quantity, 1);
    },
  );
  testWidgets('Checkout displays server quote before sending an order', (
    tester,
  ) async {
    final repo = PendingOrders();
    final address = DeliveryAddressModel(
      id: 'a',
      userId: 'buyer',
      recipientName: 'QA Buyer',
      phone: '0900000000',
      province: 'QA Province',
      district: 'QA District',
      ward: 'QA Ward',
      detailAddress: 'QA Address',
      createdAt: 1,
      updatedAt: 1,
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          currentUserProvider.overrideWithValue(TestBuyer()),
          currentUserProfileProvider.overrideWith((ref) async => null),
          cartProvider.overrideWith(
            (ref) => SnapshotCart([line('a', 'seller-a')]),
          ),
          cartStatusProvider.overrideWith(
            (ref) => Stream.value(const CartStatus()),
          ),
          orderRepositoryProvider.overrideWithValue(repo),
          userAddressesStreamProvider.overrideWith(
            (ref, uid) => Stream.value([address]),
          ),
          sellerShippingProvider.overrideWith(
            (ref, uid) async => ShippingConfiguration.fromMap({
              'methods': [
                {'id': 'seller_delivery', 'name': 'QA delivery', 'fee': 17000},
              ],
              'provinces': ['QA Province'],
              'revision': 1,
            }),
          ),
        ],
        child: MaterialApp(
          theme: AppTheme.lightTheme,
          home: const CheckoutScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.byType(DropdownButtonFormField<String>),
      250,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.byType(DropdownButtonFormField<String>));
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('QA delivery').last);
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.byType(ElevatedButton),
      250,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.byType(ElevatedButton));
    await tester.pumpAndSettle();
    expect(repo.previews, 1);
    expect(repo.attempts, 0);
    expect(find.textContaining('122.500'), findsWidgets);
    expect(
      find.textContaining('Tổng tiền đã được ViFarm xác nhận'),
      findsOneWidget,
    );
    await tester.scrollUntilVisible(
      find.byType(ElevatedButton),
      250,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.byType(ElevatedButton));
    await tester.pump();
    expect(repo.attempts, 1);
  });

  testWidgets(
    'Missing seller shipping explains the required setup and disables checkout',
    (tester) async {
      final repo = PendingOrders();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            currentUserProvider.overrideWithValue(TestBuyer()),
            currentUserProfileProvider.overrideWith((ref) async => null),
            cartProvider.overrideWith(
              (ref) => SnapshotCart([line('a', 'seller-a')]),
            ),
            cartStatusProvider.overrideWith(
              (ref) => Stream.value(const CartStatus()),
            ),
            orderRepositoryProvider.overrideWithValue(repo),
            userAddressesStreamProvider.overrideWith(
              (ref, uid) => Stream.value([]),
            ),
            sellerShippingProvider.overrideWith(
              (ref, uid) async => throw MissingShippingConfiguration(),
            ),
          ],
          child: MaterialApp(
            theme: AppTheme.lightTheme,
            home: const CheckoutScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('Vui lòng liên hệ người bán'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.byType(ElevatedButton),
        300,
        scrollable: find.byType(Scrollable).first,
      );
      expect(
        tester.widget<ElevatedButton>(find.byType(ElevatedButton)).onPressed,
        isNull,
      );
      expect(repo.attempts, 0);
      expect(find.textContaining('Chưa xác định'), findsWidgets);
    },
  );

  testWidgets(
    'farm pickup appears after shipping configuration resolves asynchronously',
    (tester) async {
      final shipping = Completer<ShippingConfiguration>();
      final address = DeliveryAddressModel(
        id: 'a',
        userId: 'buyer',
        recipientName: 'QA Buyer',
        phone: '0900000000',
        province: 'QA Province',
        district: 'QA District',
        ward: 'QA Ward',
        detailAddress: 'QA Address',
        createdAt: 1,
        updatedAt: 1,
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            currentUserProvider.overrideWithValue(TestBuyer()),
            currentUserProfileProvider.overrideWith((ref) async => null),
            cartProvider.overrideWith(
              (ref) => SnapshotCart([line('a', 'seller-a')]),
            ),
            cartStatusProvider.overrideWith(
              (ref) => Stream.value(const CartStatus()),
            ),
            orderRepositoryProvider.overrideWithValue(PendingOrders()),
            userAddressesStreamProvider.overrideWith(
              (ref, uid) => Stream.value([address]),
            ),
            sellerShippingProvider.overrideWith((ref, uid) => shipping.future),
          ],
          child: MaterialApp(
            theme: AppTheme.lightTheme,
            home: const CheckoutScreen(),
          ),
        ),
      );
      await tester.pump();
      expect(
        find.bySemanticsIdentifier('checkout-shipping-method-seller-a'),
        findsNothing,
      );
      shipping.complete(
        ShippingConfiguration.fromMap({
          'methods': [
            {'id': 'farm_pickup', 'name': 'QA pickup', 'fee': 0},
          ],
          'pickupAddress': 'QA fixture pickup',
          'provinces': [],
          'revision': 1,
        }),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(
        find.bySemanticsIdentifier('checkout-shipping-method-seller-a'),
        findsOneWidget,
      );
      await tester.tap(
        find.bySemanticsIdentifier('checkout-shipping-method-seller-a'),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('QA pickup'), findsWidgets);
      await tester.tap(find.textContaining('QA pickup').last);
      await tester.pump();
      expect(find.textContaining('QA fixture pickup'), findsOneWidget);
    },
  );

  for (final scenario in ['content', 'empty', 'loading', 'error', 'partial']) {
    testWidgets('AppBar Back returns to source while cart is $scenario', (
      tester,
    ) async {
      final router = GoRouter(
        initialLocation: '/marketplace',
        routes: [
          GoRoute(
            path: '/marketplace',
            builder: (context, state) =>
                const Scaffold(body: Text('Source marketplace')),
          ),
          GoRoute(
            path: '/cart',
            builder: (context, state) => const CartScreen(),
          ),
        ],
      );
      addTearDown(router.dispose);
      final rows =
          scenario == 'empty' || scenario == 'loading' || scenario == 'error'
          ? <CartItemModel>[]
          : [
              line('p', 's'),
              if (scenario == 'partial')
                line(
                  'removed',
                  's',
                ).copyWith(isAvailable: false, issue: 'Sản phẩm đã bị xóa'),
            ];
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            currentUserProvider.overrideWithValue(TestBuyer()),
            cartProvider.overrideWith((ref) => SnapshotCart(rows)),
            cartStatusProvider.overrideWith(
              (ref) => Stream.value(
                CartStatus(
                  loading: scenario == 'loading',
                  error: scenario == 'error' ? 'Mất kết nối' : null,
                ),
              ),
            ),
          ],
          child: MaterialApp.router(
            theme: AppTheme.darkTheme,
            routerConfig: router,
          ),
        ),
      );
      await tester.pumpAndSettle();
      router.push('/cart');
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.byType(BackButton), findsOneWidget);
      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      expect(find.text('Source marketplace'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }
  testWidgets(
    'Checkout refuses unprotected production order and preserves cart; no fabricated shipping total',
    (tester) async {
      final rows = [line('a', 'seller-a'), line('b', 'seller-b')];
      final repo = PendingOrders();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            currentUserProvider.overrideWithValue(TestBuyer()),
            currentUserProfileProvider.overrideWith((ref) async => null),
            cartProvider.overrideWith((ref) => SnapshotCart(rows)),
            cartStatusProvider.overrideWith(
              (ref) => Stream.value(const CartStatus()),
            ),
            orderRepositoryProvider.overrideWithValue(repo),
            userAddressesStreamProvider.overrideWith(
              (ref, uid) => Stream.value([]),
            ),
            sellerShippingProvider.overrideWith(
              (ref, uid) async => ShippingConfiguration.defaultConfig,
            ),
          ],
          child: MaterialApp(
            theme: AppTheme.lightTheme,
            home: const CheckoutScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.byType(ElevatedButton),
        300,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.textContaining('Chưa xác định'), findsWidgets);
      final button = tester.widget<ElevatedButton>(find.byType(ElevatedButton));
      expect(button.onPressed, isNull);
      expect(repo.attempts, 0);
      expect(find.textContaining('Đã tạo'), findsNothing);
      final context = tester.element(find.byType(CheckoutScreen));
      expect(
        ProviderScope.containerOf(context).read(cartProvider),
        hasLength(2),
      );
      expect(tester.takeException(), isNull);
    },
  );
}
