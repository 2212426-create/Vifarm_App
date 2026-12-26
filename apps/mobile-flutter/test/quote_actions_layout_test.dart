import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:toptop_flutter/core/theme/app_theme.dart';
import 'package:toptop_flutter/features/auth/providers/auth_provider.dart';
import 'package:toptop_flutter/features/quote_requests/models/quote_model.dart';
import 'package:toptop_flutter/features/quote_requests/widgets/quote_card_widget.dart';
import 'package:toptop_flutter/features/quote_requests/repositories/quote_repository.dart';
import 'package:toptop_flutter/features/orders/repositories/order_repository.dart';
import 'marketplace_transactions_test.dart' as fixtures;
import 'transaction_integrity_test.dart' show NoNetworkDatabase;

class _Seller implements User {
  @override
  String get uid => 'seller';
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Buyer extends _Seller {
  @override
  String get uid => 'buyer';
}

class _ReviewRepository extends QuoteRepository {
  int? acceptedVersion;
  _ReviewRepository()
    : super(
        firestore: fixtures.database(),
        database: NoNetworkDatabase(),
        currentUid: () => 'buyer',
        orderRepository: OrderRepository(
          firestore: fixtures.database(),
          currentUid: () => 'buyer',
          localTransactionTesting: true,
        ),
      );
  @override
  Future<String> acceptQuoteOffer({
    required String quoteId,
    int? expectedVersion,
    required String deliveryAddress,
    required String contactPhone,
  }) async {
    acceptedVersion = expectedVersion;
    throw StateError('Stop at the isolated repository boundary');
  }
}

void main() {
  testWidgets(
    'buyer confirmation keeps the reviewed version when realtime data changes',
    (tester) async {
      final repository = _ReviewRepository();
      QuoteRequestModel snapshot(int version) => QuoteRequestModel(
        id: 'q',
        buyerId: 'buyer',
        sellerId: 'seller',
        productId: 'p',
        productName: 'Nông sản',
        quantity: 0.25,
        currentVersion: version,
        status: 'quoted',
        createdAt: 1,
        updatedAt: version,
        versions: [
          QuoteVersionModel(
            version: version,
            itemPrice: 100000,
            shippingFee: version * 1000,
            grandTotal: 25000 + version * 1000,
            validUntil: DateTime.now().millisecondsSinceEpoch + 100000,
            createdAt: 1,
          ),
        ],
      );
      final quotes = ValueNotifier(snapshot(2));
      addTearDown(quotes.dispose);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            currentUserProvider.overrideWithValue(_Buyer()),
            quoteRepositoryProvider.overrideWithValue(repository),
          ],
          child: MaterialApp(
            home: Scaffold(
              body: SingleChildScrollView(
                child: ValueListenableBuilder(
                  valueListenable: quotes,
                  builder: (context, value, child) =>
                      QuoteCardWidget(quote: value),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Xác Nhận & Đặt Hàng'));
      await tester.pumpAndSettle();
      expect(find.text('Phiên bản 2'), findsOneWidget);
      expect(find.text('Nông sản: 0.25 kg'), findsOneWidget);
      quotes.value = snapshot(3);
      await tester.pump();
      expect(find.text('Phiên bản 2'), findsOneWidget);
      final fields = find.descendant(
        of: find.byType(BottomSheet),
        matching: find.byType(TextField),
      );
      await tester.enterText(fields.at(0), '0900000000');
      await tester.enterText(fields.at(1), 'Địa chỉ nhận đã chọn');
      await tester.ensureVisible(find.text('Chốt Đơn Hàng Ngay'));
      await tester.tap(find.text('Chốt Đơn Hàng Ngay'));
      await tester.pumpAndSettle();
      expect(repository.acceptedVersion, 2);
      expect(tester.takeException(), isNull);
    },
  );
  for (final width in [360.0, 600.0]) {
    testWidgets('seller offer and rejection remain tappable at width $width', (
      tester,
    ) async {
      tester.view.physicalSize = Size(width, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final quote = QuoteRequestModel(
        id: 'test',
        buyerId: 'buyer',
        sellerId: 'seller',
        productId: 'crop',
        productName: '[VIFARM TEST] crop',
        quantity: 1,
        createdAt: 1,
        updatedAt: 1,
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [currentUserProvider.overrideWithValue(_Seller())],
          child: MaterialApp(
            theme: AppTheme.lightTheme,
            home: Scaffold(body: QuoteCardWidget(quote: quote)),
          ),
        ),
      );
      await tester.pump();
      expect(tester.takeException(), isNull);
      final offer = find.widgetWithText(OutlinedButton, 'Báo Giá Ngay');
      final reject = find.widgetWithText(OutlinedButton, 'Từ chối');
      expect(tester.getSize(offer).width, greaterThan(120));
      expect(
        tester.getRect(offer).right,
        lessThanOrEqualTo(tester.getRect(reject).left),
      );
      await tester.tap(offer);
      await tester.pumpAndSettle();
      expect(find.text('Giá đơn vị sản phẩm (VND) *'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }
}
