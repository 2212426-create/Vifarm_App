import 'package:toptop_flutter/features/delivery/models/shipping_configuration.dart';
import 'package:toptop_flutter/features/delivery/repositories/delivery_repository.dart';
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
  SnapshotCart(List<CartItemModel> rows) : super(currentUserId: null) {
    state = rows;
  }
}

class PendingOrders implements OrderRepository {
  final pending = Completer<List<String>>();
  int attempts = 0;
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
  }) {
    attempts++;
    return pending.future;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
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
            sellerShippingProvider.overrideWith((ref, uid) async => ShippingConfiguration.defaultConfig),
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
