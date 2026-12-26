import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:toptop_flutter/core/theme/app_theme.dart';
import 'package:toptop_flutter/features/auth/providers/auth_provider.dart';
import 'package:toptop_flutter/features/cart/layouts/cart_screen.dart';
import 'package:toptop_flutter/features/cart/models/cart_model.dart';
import 'package:toptop_flutter/features/cart/providers/cart_provider.dart';

class TestBuyer implements User {
  @override
  String get uid => 'test-buyer';
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class UnusedFirestore implements FirebaseFirestore {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class SeededCart extends CartNotifier {
  SeededCart() : super(firestore: UnusedFirestore(), currentUserId: null) {
    state = [
      CartItemModel(
        cartItemId: 'p_default',
        productId: 'p',
        sellerId: 'seller',
        sellerName: 'Nhà vườn',
        productName: 'Dâu sấy',
        saleType: 'fixed_price',
        unitPrice: 100000,
        quantity: 1,
      ),
    ];
  }
}

void main() {
  for (final dark in [false, true]) {
    testWidgets(
      'Cart renders content and checkout under actual ViFarm theme dark=$dark',
      (tester) async {
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              currentUserProvider.overrideWithValue(TestBuyer()),
              cartProvider.overrideWith((ref) => SeededCart()),
            ],
            child: MaterialApp(
              theme: dark ? AppTheme.darkTheme : AppTheme.lightTheme,
              home: const CartScreen(),
            ),
          ),
        );
        await tester.pump();
        expect(tester.takeException(), isNull);
        expect(find.text('Dâu sấy'), findsOneWidget);
        expect(find.textContaining('Đặt'), findsWidgets);
      },
    );
  }
}
