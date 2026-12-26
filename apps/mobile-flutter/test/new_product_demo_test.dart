import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:toptop_flutter/core/theme/app_theme.dart';
import 'package:toptop_flutter/features/auth/providers/auth_provider.dart';
import 'package:toptop_flutter/features/products/layouts/edit_product_screen.dart';
import 'package:toptop_flutter/features/products/models/product_model.dart';
import 'package:toptop_flutter/features/products/repositories/product_repository.dart';
import 'package:toptop_flutter/features/store/models/store_model.dart';
import 'package:toptop_flutter/features/store/repositories/store_repository.dart';
import 'product_editor_recovery_test.dart' show EditorUser;

class CreationRepository implements ProductRepository {
  final intents = <String?>[];
  ProductModel? saved;
  @override
  String newProductId() => 'stable-intent';
  @override
  Future<String> saveProduct(
    ProductModel p, {
    ProductModel? expectedProduct,
    String? creationId,
  }) async {
    intents.add(creationId);
    saved = p;
    if (intents.length == 1) throw StateError('Acknowledgement unavailable');
    return creationId!;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class CreationUser extends EditorUser {
  CreationUser() : super('seller');
  @override
  String? get email => 'seller@emulator.invalid';
}

void main() {
  testWidgets(
    'new text-only product persists quantity and variant intent through retry on a narrow screen',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final repository = CreationRepository();
      final router = GoRouter(
        initialLocation: '/create',
        routes: [
          GoRoute(
            path: '/create',
            builder: (_, _) => const EditProductScreen(),
          ),
          GoRoute(
            path: '/marketplace/products/:id',
            builder: (_, s) =>
                Scaffold(body: Text('Saved ${s.pathParameters['id']}')),
          ),
        ],
      );
      addTearDown(router.dispose);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
          currentUserProvider.overrideWithValue(CreationUser()),
            currentUserProfileProvider.overrideWith((ref) async => null),
            productRepositoryProvider.overrideWithValue(repository),
            userStoreStreamProvider.overrideWith(
              (ref, uid) => Stream.value(
                StoreModel(
                  storeId: 's',
                  ownerId: uid,
                  storeName: 'Farm',
                  contactName: 'Seller',
                  phone: '',
                  address: '',
                  region: 'Lâm Đồng',
                  status: 'approved',
                  createdAt: 1,
                  updatedAt: 1,
                ),
              ),
            ),
          ],
          child: MaterialApp.router(
            theme: AppTheme.lightTheme,
            routerConfig: router,
          ),
        ),
      );
      await tester.pumpAndSettle();
      Future<void> fill(String label, String text) async {
        final finder = find.widgetWithText(TextFormField, label);
        await tester.ensureVisible(finder);
        await tester.enterText(finder, text);
        await tester.pump();
      }

      await fill('Tên sản phẩm nông nghiệp *', 'Nông sản vụ mới');
      await fill('Giá niêm yết (VND) *', '50000');
      await fill('Số lượng tồn kho *', '10');
      await tester.ensureVisible(find.text('Cho phép số lượng lẻ'));
      await tester.tap(find.text('Cho phép số lượng lẻ'));
      await tester.pump();
      await fill('Số lượng tối thiểu *', '0.25');
      await fill('Bước số lượng *', '0.25');
      await tester.ensureVisible(find.text('Thêm quy cách'));
      await tester.tap(find.text('Thêm quy cách'));
      await tester.pumpAndSettle();
      await fill('Tên quy cách *', 'Loại 1');
      await fill('Giá quy cách (đ) *', '55000');
      await fill('Tồn kho quy cách *', '8');
      await tester.tap(find.text('Áp dụng'));
      await tester.pumpAndSettle();
      await fill('Mô tả chi tiết sản phẩm *', 'Thông tin sản phẩm vụ mới');
      await tester.ensureVisible(find.text('Đăng Bán Sản Phẩm'));
      await tester.tap(find.text('Đăng Bán Sản Phẩm'));
      await tester.pumpAndSettle();
      expect(repository.intents, ['stable-intent']);
      expect(repository.saved!.minOrderQuantity, .25);
      expect(repository.saved!.quantityStep, .25);
      expect(repository.saved!.isDecimalAllowed, isTrue);
      expect(repository.saved!.variants.single.name, 'Loại 1');
      expect(repository.saved!.images, isEmpty);
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Đăng Bán Sản Phẩm'));
      await tester.tap(find.text('Đăng Bán Sản Phẩm'));
      await tester.pumpAndSettle();
      expect(repository.intents, ['stable-intent', 'stable-intent']);
      expect(find.text('Saved stable-intent'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
