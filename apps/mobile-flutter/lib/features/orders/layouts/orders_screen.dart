import '../../../core/router/detail_navigation.dart';
import '../../../core/router/auth_navigation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../auth/providers/auth_provider.dart';
import '../repositories/order_repository.dart';
import '../widgets/order_list.dart';

class OrdersScreen extends ConsumerWidget {
  const OrdersScreen({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final user = ref.watch(currentUserProvider);
    return Scaffold(
      appBar: DetailAppBar(title: const Text('Đơn mua / Theo dõi đơn hàng')),
      body: user == null
          ? Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text('Vui lòng đăng nhập để xem đơn hàng!'),
                  FilledButton(
                    onPressed: () => requestAuthentication(context),
                    child: const Text('Đăng nhập'),
                  ),
                ],
              ),
            )
          : ref
                .watch(userOrdersStreamProvider(user.uid))
                .when(
                  data: (orders) => OrderList(
                    key: ValueKey('buy-${user.uid}'),
                    orders: orders,
                    currentUserId: user.uid,
                  ),
                  loading: () =>
                      const Center(child: CircularProgressIndicator()),
                  error: (_, __) => Center(
                    child: TextButton(
                      onPressed: () =>
                          ref.invalidate(userOrdersStreamProvider(user.uid)),
                      child: const Text('Không tải được đơn mua. Thử lại'),
                    ),
                  ),
                ),
    );
  }
}
