import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:toptop_flutter/features/auth/providers/auth_provider.dart';
import 'package:toptop_flutter/features/cart/providers/cart_provider.dart';
import 'package:toptop_flutter/features/products/models/product_model.dart';
import 'package:toptop_flutter/features/products/repositories/product_repository.dart';
import 'package:toptop_flutter/features/products/widgets/product_bottom_sheet.dart';
import 'package:toptop_flutter/features/products/layouts/product_detail_screen.dart';
import 'package:toptop_flutter/features/store/repositories/store_repository.dart';
import 'package:toptop_flutter/features/chat/models/chat_preview_model.dart';
import 'package:toptop_flutter/features/chat/widgets/chat_options_popup.dart';
import 'marketplace_stabilization_test.dart' show TestBuyer, UnusedFirestore;

class PopupCart extends CartNotifier {
  PopupCart() : super(firestore: UnusedFirestore(), currentUserId: null);
  final pending = Completer<void>();
  double? quantity;
  @override
  Future<void> addToCart({
    required String userId,
    required ProductModel product,
    ProductVariantModel? variant,
    required double quantity,
  }) async {
    this.quantity = quantity;
    await pending.future;
  }
}

void main() {
  for (final outcome in ['switch', 'dispose']) {
    testWidgets('product detail ignores stale completion after $outcome', (
      tester,
    ) async {
      final cart = PopupCart();
      final session = StateProvider((ref) => true);
      final container = ProviderContainer(
        overrides: [
          currentUserProvider.overrideWith(
            (ref) => ref.watch(session) ? TestBuyer() : null,
          ),
          cartProvider.overrideWith((ref) => cart),
          productDetailStreamProvider('p').overrideWith(
            (ref) => Stream.value(
              ProductModel(
                id: 'p',
                sellerId: 'seller',
                name: 'Fixture',
                description: '',
                category: 'fruit',
                region: 'Fixture',
                createdAt: 1,
                listedPrice: 10000,
                stock: 10,
              ),
            ),
          ),
          userStoreStreamProvider(
            'seller',
          ).overrideWith((ref) => Stream.value(null)),
          relatedProductsProvider('p').overrideWith((ref) async => []),
        ],
      );
      addTearDown(container.dispose);
      final router = GoRouter(
        initialLocation: '/product',
        routes: [
          GoRoute(
            path: '/',
            builder: (_, _) => const Scaffold(body: Text('Home')),
          ),
          GoRoute(
            path: '/product',
            builder: (_, _) => const ProductDetailScreen(productId: 'p'),
          ),
          GoRoute(
            path: '/cart',
            builder: (_, _) => const Scaffold(body: Text('Cart destination')),
          ),
        ],
      );
      addTearDown(router.dispose);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp.router(routerConfig: router),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Thêm vào giỏ'));
      await tester.pump();
      if (outcome == 'switch') {
        container.read(session.notifier).state = false;
      } else {
        router.go('/');
      }
      await tester.pumpAndSettle();
      cart.pending.complete();
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('Đã thêm Fixture vào giỏ hàng!'), findsNothing);
    });
  }
  for (final checkMinimum in [false, true]) {
    testWidgets(
      'product popup uses a valid minimum and a live snackbar router; minimum=$checkMinimum',
      (tester) async {
        final cart = PopupCart();
        final product = ProductModel(
          id: 'p',
          sellerId: 'seller',
          name: 'Fixture',
          description: '',
          category: 'fruit',
          region: 'Fixture',
          createdAt: 1,
          listedPrice: 10000,
          stock: 10,
          isDecimalAllowed: true,
          minOrderQuantity: checkMinimum ? 2.5 : 1,
          quantityStep: 0.5,
        );
        final router = GoRouter(
          routes: [
            GoRoute(
              path: '/',
              builder: (context, _) => Scaffold(
                body: ElevatedButton(
                  onPressed: () =>
                      ProductBottomSheet.show(context, productId: 'p'),
                  child: const Text('Open'),
                ),
              ),
            ),
            GoRoute(
              path: '/cart',
              builder: (_, _) => const Scaffold(body: Text('Cart destination')),
            ),
          ],
        );
        addTearDown(router.dispose);
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              currentUserProvider.overrideWithValue(TestBuyer()),
              cartProvider.overrideWith((ref) => cart),
              productDetailStreamProvider(
                'p',
              ).overrideWith((ref) => Stream.value(product)),
            ],
            child: MaterialApp.router(routerConfig: router),
          ),
        );
        await tester.tap(find.text('Open'));
        await tester.pumpAndSettle();
        await tester.ensureVisible(find.text('Thêm vào giỏ'));
        await tester.tap(find.text('Thêm vào giỏ'));
        await tester.pump();
        cart.pending.complete();
        await tester.pumpAndSettle();
        if (checkMinimum) {
          expect(cart.quantity, 2.5);
        } else {
          await tester.tap(find.text('Xem giỏ'));
          await tester.pumpAndSettle();
          expect(find.text('Cart destination'), findsOneWidget);
          expect(tester.takeException(), isNull);
        }
      },
    );
  }
  testWidgets(
    'chat popup discards a result after its anchor context leaves the tree',
    (tester) async {
      final visible = ValueNotifier(true);
      addTearDown(visible.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ValueListenableBuilder<bool>(
              valueListenable: visible,
              builder: (_, show, _) => show
                  ? Builder(
                      builder: (context) => ElevatedButton(
                        child: const Text('Options'),
                        onPressed: () => showChatOptionsPopup(
                          context,
                          tapPosition: const Offset(20, 20),
                          chat: ChatPreview(
                            id: 'chat',
                            title: 'Fixture',
                            memberIds: ['a', 'b'],
                          ),
                          onMarkUnread: () {},
                          onArchive: () {},
                          onTogglePin: () {},
                          onToggleMute: () {},
                          onToggleStar: () {},
                          onDelete: () {},
                          onBlock: () {},
                          onCreateGroup: (_) {},
                        ),
                      ),
                    )
                  : const Text('Anchor removed'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Options'));
      await tester.pumpAndSettle();
      visible.value = false;
      await tester.pump();
      await tester.tap(find.text('Xóa'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('Xóa cuộc trò chuyện?'), findsNothing);
    },
  );
}
