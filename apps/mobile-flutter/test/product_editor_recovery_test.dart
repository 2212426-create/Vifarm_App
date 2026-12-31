import 'dart:async';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:toptop_flutter/core/theme/app_theme.dart';
import 'package:toptop_flutter/features/auth/providers/auth_provider.dart';
import 'package:toptop_flutter/features/products/layouts/edit_product_screen.dart';
import 'package:toptop_flutter/features/products/models/product_model.dart';
import 'package:toptop_flutter/features/products/repositories/product_repository.dart';
import 'package:toptop_flutter/features/store/models/store_model.dart';
import 'package:toptop_flutter/features/store/repositories/store_repository.dart';

class EditorUser implements User {
  EditorUser(this.uid);
  @override
  final String uid;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class EditorRepository implements ProductRepository {
  EditorRepository(this.load);
  final Future<ProductModel?> Function() load;
  @override
  Future<ProductModel?> getProductOnce(String id) => load();
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

final editorActor = StateProvider<User?>((ref) => EditorUser('seller'));
final original = ProductModel(
  id: 'p',
  sellerId: 'seller',
  name: 'Stored crop',
  description: 'Stored description',
  category: 'Nông sản',
  region: 'Đà Lạt, Lâm Đồng',
  listedPrice: 10000,
  stock: 9,
  createdAt: 1,
);

Future<void> mountEditor(
  WidgetTester tester,
  EditorRepository repository, {
  bool storeError = false,
}) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        currentUserProvider.overrideWith((ref) => ref.watch(editorActor)),
        productRepositoryProvider.overrideWithValue(repository),
        userStoreStreamProvider.overrideWith(
          (ref, uid) => storeError
              ? Stream.error(StateError('offline'))
              : Stream.value(
                  StoreModel(
                    storeId: 's',
                    ownerId: uid,
                    storeName: 'Farm',
                    contactName: 'Seller',
                    phone: '0900000000',
                    address: 'Farm',
                    region: 'Region',
                    status: 'approved',
                    createdAt: 1,
                    updatedAt: 1,
                  ),
                ),
        ),
      ],
      child: MaterialApp(
        theme: AppTheme.lightTheme,
        home: const EditProductScreen(productId: 'p'),
      ),
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 20));
}

void main() {
  testWidgets(
    'pending product read cannot be overwritten by editing an empty form',
    (tester) async {
      final pending = Completer<ProductModel?>();
      await mountEditor(tester, EditorRepository(() => pending.future));
      expect(find.byType(TextFormField), findsNothing);
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      pending.complete(original);
      await tester.pumpAndSettle();
      expect(find.widgetWithText(TextFormField, 'Stored crop'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets('product read failure has retry and restores the actual form', (
    tester,
  ) async {
    var attempts = 0;
    await mountEditor(
      tester,
      EditorRepository(() async {
        if (attempts++ == 0) throw StateError('offline');
        return original;
      }),
    );
    await tester.pumpAndSettle();
    expect(find.byType(TextFormField), findsNothing);
    expect(find.text('Thử lại'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.tap(find.text('Thử lại'));
    await tester.pumpAndSettle();
    expect(find.widgetWithText(TextFormField, 'Stored crop'), findsOneWidget);
    expect(attempts, 2);
  });
  testWidgets('deleted product is not an editable blank form', (tester) async {
    await mountEditor(tester, EditorRepository(() async => null));
    await tester.pumpAndSettle();
    expect(find.text('Sản phẩm không còn tồn tại.'), findsOneWidget);
    expect(find.byType(TextFormField), findsNothing);
  });
  testWidgets(
    'late old-account response cannot populate the new account editor',
    (tester) async {
      final pending = Completer<ProductModel?>();
      await mountEditor(tester, EditorRepository(() => pending.future));
      final container = ProviderScope.containerOf(
        tester.element(find.byType(EditProductScreen)),
      );
      container.read(editorActor.notifier).state = EditorUser('other');
      await tester.pump();
      pending.complete(original);
      await tester.pumpAndSettle();
      expect(find.byType(TextFormField), findsNothing);
      expect(
        find.textContaining('Phiên đăng nhập đã thay đổi'),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets('store read error does not pretend the seller has no store', (
    tester,
  ) async {
    await mountEditor(
      tester,
      EditorRepository(() async => original),
      storeError: true,
    );
    await tester.pumpAndSettle();
    expect(find.text('Không tải được thông tin gian hàng.'), findsOneWidget);
    expect(find.text('Đăng ký gian hàng ngay'), findsNothing);
    expect(find.text('Thử lại'), findsOneWidget);
  });
}
