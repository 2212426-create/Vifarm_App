import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:toptop_flutter/features/auth/providers/auth_provider.dart';
import 'package:toptop_flutter/features/products/models/product_model.dart';
import 'package:toptop_flutter/features/products/repositories/product_repository.dart';
import 'package:toptop_flutter/features/products/widgets/product_bottom_sheet.dart';

void main() {
  testWidgets(
    'open product picker follows live variant prices/removal and preserves fractional quantity',
    (tester) async {
      final source = StreamController<ProductModel?>();
      addTearDown(source.close);
      ProductModel product(List<ProductVariantModel> variants) => ProductModel(
        id: 'p',
        sellerId: 'seller',
        name: 'Nông sản',
        description: '',
        category: 'Nông sản',
        saleType: 'fixed_price',
        unit: 'kg',
        region: 'Lâm Đồng',
        images: [],
        createdAt: 1,
        variants: variants,
        listedPrice: 45000,
        stock: 20,
        minOrderQuantity: 0.25,
        quantityStep: 0.25,
        isDecimalAllowed: true,
      );
      ProductVariantModel variant(int price) => ProductVariantModel(
        variantId: 'v',
        name: 'Quy cách đang chọn',
        price: price,
        stock: 10,
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            currentUserProvider.overrideWithValue(null),
            productDetailStreamProvider(
              'p',
            ).overrideWith((ref) => source.stream),
          ],
          child: const MaterialApp(
            home: Scaffold(body: ProductBottomSheet(productId: 'p')),
          ),
        ),
      );
      source.add(product([variant(30000)]));
      await tester.pumpAndSettle();
      expect(find.text('0.25'), findsOneWidget);
      expect(find.text('30.000đ'), findsOneWidget);
      source.add(product([variant(35000)]));
      await tester.pumpAndSettle();
      expect(find.text('35.000đ'), findsOneWidget);
      expect(find.text('30.000đ'), findsNothing);
      source.add(product([]));
      await tester.pumpAndSettle();
      expect(find.text('45.000đ'), findsOneWidget);
      expect(find.text('Quy cách đang chọn'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );
}
