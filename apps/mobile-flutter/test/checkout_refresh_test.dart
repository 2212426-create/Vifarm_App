import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:toptop_flutter/core/services/application_api.dart';
import 'package:toptop_flutter/features/auth/providers/auth_provider.dart';
import 'package:toptop_flutter/features/cart/providers/cart_provider.dart';
import 'package:toptop_flutter/features/delivery/models/delivery_address_model.dart';
import 'package:toptop_flutter/features/delivery/models/shipping_configuration.dart';
import 'package:toptop_flutter/features/delivery/repositories/delivery_repository.dart';
import 'package:toptop_flutter/features/orders/layouts/checkout_screen.dart';
import 'package:toptop_flutter/features/orders/repositories/order_repository.dart';
import 'cart_navigation_checkout_test.dart' show SnapshotCart, PendingOrders;
import 'marketplace_stabilization_test.dart' show TestBuyer;
import 'marketplace_transactions_test.dart' show line;

DeliveryAddressModel address(String id, String province) =>
    DeliveryAddressModel(
      id: id,
      userId: 'buyer',
      recipientName: 'Fixture buyer',
      phone: '0900000000',
      province: province,
      district: '',
      ward: 'Fixture ward',
      detailAddress: 'Fixture detail',
      createdAt: 1,
      updatedAt: 1,
    );

Future<void> mount(WidgetTester tester, PendingOrders repo) async {
  final first = address('lamdong', 'Lâm Đồng');
  final second = address('haiphong', 'Hải Phòng');
  final router = GoRouter(
    routes: [
      GoRoute(path: '/', builder: (_, _) => const CheckoutScreen()),
      GoRoute(
        path: '/addresses',
        builder: (context, _) => Scaffold(
          body: TextButton(
            onPressed: () => context.pop(second),
            child: const Text('Chọn Hải Phòng'),
          ),
        ),
      ),
    ],
  );
  addTearDown(router.dispose);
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
          (ref, uid) => Stream.value([first, second]),
        ),
        sellerShippingProvider.overrideWith(
          (ref, uid) async => ShippingConfiguration.fromMap({
            'methods': [
              {'id': 'standard', 'name': 'Fixture standard', 'fee': 41000},
              {
                'id': 'seller_delivery',
                'name': 'Fixture delivery',
                'fee': 19000,
              },
            ],
            'provinces': ['Lâm Đồng'],
            'revision': 1,
          }),
        ),
      ],
      child: MaterialApp.router(routerConfig: router),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> choose(WidgetTester tester, String name) async {
  await tester.scrollUntilVisible(
    find.byType(DropdownButtonFormField<String>),
    -250,
    scrollable: find.byType(Scrollable).first,
  );
  await tester.tap(find.byType(DropdownButtonFormField<String>));
  await tester.pumpAndSettle();
  await tester.tap(find.textContaining(name).last);
  await tester.pumpAndSettle();
}

Future<void> action(WidgetTester tester) async {
  await tester.scrollUntilVisible(
    find.byType(ElevatedButton),
    250,
    scrollable: find.byType(Scrollable).first,
  );
  await tester.tap(find.byType(ElevatedButton));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('changing method back never reuses the old confirmed quote', (
    tester,
  ) async {
    final repo = PendingOrders();
    await mount(tester, repo);
    await choose(tester, 'Fixture standard');
    await action(tester);
    expect(repo.previews, 1);
    await choose(tester, 'Fixture delivery');
    await choose(tester, 'Fixture standard');
    await action(tester);
    expect(repo.previews, 2);
    expect(repo.attempts, 0);
  });
  testWidgets(
    'changing address clears method and quote and explains unsupported province',
    (tester) async {
      final repo = PendingOrders();
      await mount(tester, repo);
      await choose(tester, 'Fixture standard');
      await action(tester);
      await tester.scrollUntilVisible(
        find.text('Thêm / thay đổi địa chỉ'),
        -250,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.ensureVisible(find.text('Thêm / thay đổi địa chỉ'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Thêm / thay đổi địa chỉ'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Chọn Hải Phòng'));
      await tester.pumpAndSettle();
      expect(
        find.textContaining(
          'Cửa hàng chưa cấu hình phương thức phục vụ Hải Phòng',
        ),
        findsOneWidget,
      );
      await tester.scrollUntilVisible(
        find.byType(ElevatedButton),
        250,
        scrollable: find.byType(Scrollable).first,
      );
      expect(
        tester.widget<ElevatedButton>(find.byType(ElevatedButton)).onPressed,
        isNull,
      );
      expect(repo.attempts, 0);
    },
  );
  for (final code in ['checkout-quote-expired', 'checkout-quote-changed']) {
    testWidgets(
      '$code recovers by requesting a new quote with the same checkout attempt',
      (tester) async {
        final repo = PendingOrders();
        await mount(tester, repo);
        await choose(tester, 'Fixture standard');
        await action(tester);
        await action(tester);
        expect(repo.attempts, 1);
        expect(
          tester.widget<ElevatedButton>(find.byType(ElevatedButton)).onPressed,
          isNull,
        );
        repo.pending.completeError(
          ApplicationApiException(
            statusCode: 409,
            code: code,
            path: '/v1/checkout',
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('Kiểm tra tổng tiền'), findsOneWidget);
        // Let the error snackbar finish before tapping the button beneath it.
        await tester.pump(const Duration(seconds: 5));
        await tester.pumpAndSettle();
        await action(tester);
        expect(repo.previews, 2);
        expect(repo.attempts, 1);
      },
    );
  }
}
