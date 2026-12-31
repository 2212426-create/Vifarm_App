import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:toptop_flutter/features/auth/providers/auth_provider.dart';
import 'package:toptop_flutter/features/products/models/product_model.dart';
import 'package:toptop_flutter/features/products/repositories/product_repository.dart';
import 'package:toptop_flutter/features/products/widgets/product_bottom_sheet.dart';

void main() {
  testWidgets(
    'second linked product remains reachable when first is unavailable',
    (tester) async {
      final second = ProductModel(
        id: 'second',
        sellerId: 'seller',
        name: 'Dâu sấy',
        description: '',
        category: 'Nông sản',
        region: 'Lâm Đồng',
        listedPrice: 50000,
        stock: 10,
        createdAt: 1,
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            currentUserProvider.overrideWithValue(null),
            productDetailStreamProvider(
              'first',
            ).overrideWith((ref) => Stream.value(null)),
            productDetailStreamProvider(
              'second',
            ).overrideWith((ref) => Stream.value(second)),
          ],
          child: MaterialApp(
            home: Builder(
              builder: (context) => Scaffold(
                body: TextButton(
                  onPressed: () => ProductBottomSheet.showLinked(
                    context,
                    productIds: ['first', 'second', 'second'],
                  ),
                  child: const Text('Mở sản phẩm'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Mở sản phẩm'));
      await tester.pumpAndSettle();
      expect(find.text('Sản phẩm trong video'), findsOneWidget);
      expect(
        find.text('Sản phẩm không còn được bán công khai'),
        findsOneWidget,
      );
      expect(find.text('Dâu sấy'), findsOneWidget);
      await tester.tap(find.text('Dâu sấy'));
      await tester.pumpAndSettle();
      expect(find.byType(ProductBottomSheet), findsOneWidget);
      expect(
        tester
            .widget<ProductBottomSheet>(find.byType(ProductBottomSheet))
            .productId,
        'second',
      );
      expect(find.text('Sản phẩm trong video'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );
}
