import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:toptop_flutter/core/theme/app_theme.dart';
import 'package:toptop_flutter/features/auth/providers/auth_provider.dart';
import 'package:toptop_flutter/features/orders/layouts/orders_screen.dart';
import 'package:toptop_flutter/features/orders/models/order_model.dart';
import 'package:toptop_flutter/features/orders/repositories/order_repository.dart';
import 'package:toptop_flutter/features/store/layouts/seller_orders_screen.dart';
import 'package:toptop_flutter/features/quote_requests/repositories/quote_repository.dart';
import 'marketplace_stabilization_test.dart' show TestBuyer;

void main() {
  for (final seller in [false, true]) {
    for (final width in [320.0, 1024.0]) {
      for (final dark in [false, true]) {
        testWidgets(
          '${seller ? 'Seller' : 'Purchase'} order card renders with actual theme width=$width dark=$dark',
          (tester) async {
            tester.view.physicalSize = Size(width, 900);
            tester.view.devicePixelRatio = 1;
            addTearDown(tester.view.resetPhysicalSize);
            addTearDown(tester.view.resetDevicePixelRatio);
            final order = OrderModel.fromMap({
              'id': 'order',
              'buyerId': 'test-buyer',
              'sellerId': seller ? 'test-buyer' : 'seller',
              'sellerName': 'QA Farm',
              'buyerName': 'QA Buyer',
              'status': 'pending_seller_confirmation',
              'itemTotal': 100000,
              'shippingFee': 22500,
              'grandTotal': 122500,
              'createdAt': 1,
              'items': [
                {
                  'productId': 'fruit',
                  'productName': 'QA Fruit',
                  'price': 50000,
                  'quantity': 2,
                  'unit': 'kg',
                  'itemTotal': 100000,
                },
              ],
            }, 'order');
            await tester.pumpWidget(
              ProviderScope(
                overrides: [
                  currentUserProvider.overrideWithValue(TestBuyer()),
                  userOrdersStreamProvider.overrideWith(
                    (ref, uid) => Stream.value([order]),
                  ),
                  userQuotesStreamProvider.overrideWith(
                    (ref, uid) => Stream.value([]),
                  ),
                ],
                child: MaterialApp(
                  theme: dark ? AppTheme.darkTheme : AppTheme.lightTheme,
                  home: seller
                      ? const SellerOrdersScreen()
                      : const OrdersScreen(),
                ),
              ),
            );
            await tester.pump();
            await tester.pump(const Duration(milliseconds: 200));
            expect(find.textContaining('QA Fruit'), findsOneWidget);
            expect(find.byType(OutlinedButton), findsOneWidget);
            expect(tester.takeException(), isNull);
          },
        );
      }
    }
  }
}
