import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:toptop_flutter/core/theme/app_theme.dart';
import 'package:toptop_flutter/features/orders/layouts/order_detail_screen.dart';
import 'package:toptop_flutter/features/auth/providers/auth_provider.dart';
import 'package:toptop_flutter/features/orders/models/order_model.dart';
import 'package:toptop_flutter/features/orders/models/order_presentation.dart';
import 'package:toptop_flutter/features/orders/repositories/order_repository.dart';
import 'package:toptop_flutter/features/orders/widgets/order_list.dart';
import 'package:toptop_flutter/features/orders/widgets/order_status_actions.dart';
import 'package:toptop_flutter/features/orders/widgets/order_timeline.dart';
import 'support/memory_firestore.dart';

class _Operator implements User {
  @override
  final String uid;
  _Operator(this.uid);
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Actions extends OrderRepository {
  final calls = <Map<String, Object?>>[];
  _Actions()
    : super(firestore: MemoryFirestore({}), currentUid: () => 'seller');
  @override
  Future<void> updateOrderStatus({
    required String orderId,
    required String newStatus,
    int? expectedUpdatedAt,
    int? expectedTimelineLength,
  }) async {
    calls.add({
      'id': orderId,
      'status': newStatus,
      'at': expectedUpdatedAt,
      'count': expectedTimelineLength,
    });
  }
}

OrderModel _order(
  String status, {
  String id = 'order',
  int updatedAt = 10,
  String method = 'seller_delivery',
  List<ShipmentTimelineEvent> events = const [],
}) => OrderModel(
  id: id,
  buyerId: 'buyer',
  sellerId: 'seller',
  buyerName: 'Người mua',
  sellerName: 'Gian hàng nông sản',
  items: [
    OrderItemSnapshot(
      productId: 'p',
      productName: 'Nông sản',
      variantName: 'Túi nhỏ',
      unit: 'kg',
      price: 12000,
      quantity: 0.25,
      itemTotal: 3000,
    ),
  ],
  itemTotal: 3000,
  shippingFee: 2000,
  grandTotal: 5000,
  contactPhone: '0900000000',
  deliveryAddress: 'Địa chỉ đã chốt',
  shippingMethod: method,
  status: status,
  createdAt: 0,
  updatedAt: updatedAt,
  shipmentTimeline: events,
);

void main() {
  for (final width in [320.0, 1024.0]) {
    for (final dark in [false, true]) {
      testWidgets(
        'order detail preserves long frozen values at width=$width dark=$dark',
        (tester) async {
          tester.view.physicalSize = Size(width, 900);
          tester.view.devicePixelRatio = 1;
          addTearDown(tester.view.resetPhysicalSize);
          addTearDown(tester.view.resetDevicePixelRatio);
          final order = OrderModel.fromMap({
            ..._order(
              'completed',
              id: 'order_full_identifier_for_existing_transaction',
            ).toMap(),
            'sellerName':
                'Gian hàng nông sản có tên dài được ghi nhận trong giao dịch',
            'itemTotal': 9007199254740990,
            'shippingFee': 1,
            'grandTotal': 9007199254740991,
            'items': [
              {
                'productId': 'p',
                'productName':
                    'Tên nông sản dài đã được chốt và không đọc lại từ sản phẩm hiện tại',
                'variantName': 'Quy cách đã chốt',
                'price': 9007199254740990,
                'quantity': 1,
                'unit': 'thùng',
                'itemTotal': 9007199254740990,
              },
            ],
            'shipmentTimeline': [
              {
                'status': 'completed',
                'description': 'Cập nhật đơn hàng',
                'timestamp': 1700000000000,
                'actor': 'Người mua',
              },
            ],
          });
          await tester.pumpWidget(
            ProviderScope(
              overrides: [
                currentUserProvider.overrideWithValue(_Operator('buyer')),
                orderDetailStreamProvider.overrideWith(
                  (ref, id) => Stream.value(order),
                ),
              ],
              child: MaterialApp(
                theme: dark ? AppTheme.darkTheme : AppTheme.lightTheme,
                home: OrderDetailScreen(orderId: order.id),
              ),
            ),
          );
          await tester.pumpAndSettle();
          expect(find.text('Mã đơn hàng: ${order.id}'), findsOneWidget);
          expect(find.text('Quy cách: Quy cách đã chốt'), findsOneWidget);
          expect(find.textContaining('Chưa có thời gian'), findsOneWidget);
          expect(tester.takeException(), isNull);
        },
      );
    }
  }
  test(
    'legacy status/fee absence does not fabricate confirmed state or zero fee',
    () {
      final order = OrderModel.fromMap({});
      expect(order.status, isEmpty);
      expect(order.isShippingFeeKnown, isFalse);
      expect(orderTimestamp(0), contains('Chưa có thời gian'));
      expect(orderStatusLabel(order.status), contains('chưa được xác minh'));
      expect(
        orderStatusGroups
            .where((g) => g.statuses.contains('delivered'))
            .single
            .label,
        'Chờ xác nhận nhận hàng',
      );
    },
  );
  for (final uid in ['buyer', 'seller', 'outsider']) {
    testWidgets('delivered completion belongs only to buyer: $uid', (
      tester,
    ) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [currentUserProvider.overrideWithValue(_Operator(uid))],
          child: MaterialApp(
            home: Scaffold(
              body: OrderStatusActions(
                order: _order('delivered'),
                currentUserId: uid,
              ),
            ),
          ),
        ),
      );
      expect(
        find.text('Tôi đã nhận hàng'),
        uid == 'buyer' ? findsOneWidget : findsNothing,
      );
      expect(find.text('Xác nhận đã giao hàng'), findsNothing);
    });
  }
  testWidgets(
    'pickup uses handover instead of a delivery leg; terminal states have no actions',
    (tester) async {
      for (final status in [
        'ready_for_pickup',
        'completed',
        'cancelled',
        'returned',
      ]) {
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              currentUserProvider.overrideWithValue(_Operator('seller')),
            ],
            child: MaterialApp(
              home: Scaffold(
                body: OrderStatusActions(
                  order: _order(status, method: 'farm_pickup'),
                  currentUserId: 'seller',
                ),
              ),
            ),
          ),
        );
        expect(find.text('Bắt đầu giao hàng'), findsNothing);
        expect(
          find.text('Xác nhận đã bàn giao tại vườn'),
          status == 'ready_for_pickup' ? findsOneWidget : findsNothing,
        );
        if (status != 'ready_for_pickup')
          expect(find.byType(FilledButton), findsNothing);
      }
    },
  );
  testWidgets('new seller flow guides confirmed orders through preparation', (
    tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [currentUserProvider.overrideWithValue(_Operator('seller'))],
        child: MaterialApp(
          home: Scaffold(
            body: OrderStatusActions(
              order: _order('confirmed'),
              currentUserId: 'seller',
            ),
          ),
        ),
      ),
    );
    expect(find.text('Chuẩn bị hàng'), findsOneWidget);
    expect(find.text('Bắt đầu giao hàng'), findsNothing);
  });
  testWidgets(
    'confirmation keeps the original preimage and locks double taps',
    (tester) async {
      final repository = _Actions();
      final orders = ValueNotifier(_order('shipping'));
      addTearDown(orders.dispose);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            currentUserProvider.overrideWithValue(_Operator('seller')),
            orderRepositoryProvider.overrideWithValue(repository),
          ],
          child: MaterialApp(
            home: Scaffold(
              body: ValueListenableBuilder(
                valueListenable: orders,
                builder: (context, order, child) =>
                    OrderStatusActions(order: order, currentUserId: 'seller'),
              ),
            ),
          ),
        ),
      );
      final button = tester.widget<FilledButton>(
        find.widgetWithText(FilledButton, 'Xác nhận đã giao hàng'),
      );
      button.onPressed!();
      button.onPressed!();
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsOneWidget);
      orders.value = _order(
        'shipping',
        updatedAt: 20,
        events: [
          ShipmentTimelineEvent(
            status: 'shipping',
            description: '',
            timestamp: 20,
          ),
        ],
      );
      await tester.pump();
      await tester.tap(find.widgetWithText(FilledButton, 'Xác nhận'));
      await tester.pumpAndSettle();
      expect(repository.calls, [
        {'id': 'order', 'status': 'delivered', 'at': 10, 'count': 0},
      ]);
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets(
    'account change during a confirmation never updates another session',
    (tester) async {
      final viewer = StateProvider<User?>((ref) => _Operator('seller'));
      final repository = _Actions();
      final container = ProviderContainer(
        overrides: [
          currentUserProvider.overrideWith((ref) => ref.watch(viewer)),
          orderRepositoryProvider.overrideWithValue(repository),
        ],
      );
      addTearDown(container.dispose);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            home: Scaffold(
              body: OrderStatusActions(
                order: _order('shipping'),
                currentUserId: 'seller',
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Xác nhận đã giao hàng'));
      await tester.pumpAndSettle();
      container.read(viewer.notifier).state = _Operator('buyer');
      await tester.pump();
      await tester.tap(find.widgetWithText(FilledButton, 'Xác nhận'));
      await tester.pumpAndSettle();
      expect(repository.calls, isEmpty);
    },
  );
  testWidgets(
    'timeline renders only stored milestones and missing times are explicit',
    (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: OrderTimeline(
              order: _order(
                'shipping',
                events: [
                  ShipmentTimelineEvent(
                    status: 'confirmed',
                    description: 'Cập nhật đơn hàng',
                    timestamp: 0,
                    actor: 'Người bán',
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      expect(find.text('Đã xác nhận đơn'), findsOneWidget);
      expect(find.textContaining('Chưa có thời gian'), findsOneWidget);
      expect(find.textContaining('1970'), findsNothing);
      expect(find.textContaining('Đã giao hàng'), findsNothing);
      expect(find.textContaining('Đơn hoàn thành'), findsNothing);
    },
  );
  testWidgets(
    'seller filters delivered and pending orders without changing either record',
    (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            currentUserProvider.overrideWithValue(_Operator('seller')),
          ],
          child: MaterialApp(
            home: Scaffold(
              body: OrderList(
                orders: [
                  _order('pending_seller_confirmation', id: 'new'),
                  _order('delivered', id: 'delivered'),
                ],
                currentUserId: 'seller',
                selling: true,
              ),
            ),
          ),
        ),
      );
      expect(find.text('Nông sản'), findsNWidgets(2));
      final filter = find.widgetWithText(
        ChoiceChip,
        'Chờ xác nhận nhận hàng (1)',
      );
      await tester.ensureVisible(filter);
      await tester.tap(filter);
      await tester.pumpAndSettle();
      expect(find.text('Nông sản'), findsOneWidget);
      expect(find.text('Quy cách: Túi nhỏ'), findsOneWidget);
      expect(find.textContaining('0.25 kg'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
