import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../auth/providers/auth_provider.dart';
import '../../orders/repositories/order_repository.dart';
import '../../orders/widgets/order_list.dart';
import '../../quote_requests/repositories/quote_repository.dart';
import '../../quote_requests/widgets/quote_card_widget.dart';

class SellerOrdersScreen extends ConsumerWidget {
  const SellerOrdersScreen({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final user = ref.watch(currentUserProvider);
    if (user == null)
      return const Scaffold(body: Center(child: Text('Vui lòng đăng nhập!')));
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Quản lý đơn bán'),
          bottom: const TabBar(
            tabs: [
              Tab(text: 'Đơn bán'),
              Tab(text: 'Yêu cầu báo giá'),
            ],
          ),
        ),
        body: TabBarView(
          children: [
            ref
                .watch(userOrdersStreamProvider(user.uid))
                .when(
                  data: (orders) => OrderList(
                    key: ValueKey('sell-${user.uid}'),
                    orders: orders,
                    currentUserId: user.uid,
                    selling: true,
                  ),
                  loading: () =>
                      const Center(child: CircularProgressIndicator()),
                  error: (_, __) => Center(
                    child: TextButton(
                      onPressed: () =>
                          ref.invalidate(userOrdersStreamProvider(user.uid)),
                      child: const Text('Không tải được đơn bán. Thử lại'),
                    ),
                  ),
                ),
            ref
                .watch(userQuotesStreamProvider(user.uid))
                .when(
                  data: (quotes) {
                    final own = quotes
                        .where((q) => q.sellerId == user.uid)
                        .toList();
                    if (own.isEmpty)
                      return const Center(
                        child: Text(
                          'Chưa có yêu cầu báo giá nào từ khách hàng.',
                        ),
                      );
                    return ListView.builder(
                      padding: const EdgeInsets.all(12),
                      itemCount: own.length,
                      itemBuilder: (context, index) => QuoteCardWidget(
                        key: ValueKey(own[index].id),
                        quote: own[index],
                      ),
                    );
                  },
                  loading: () =>
                      const Center(child: CircularProgressIndicator()),
                  error: (_, __) => Center(
                    child: TextButton(
                      onPressed: () =>
                          ref.invalidate(userQuotesStreamProvider(user.uid)),
                      child: const Text('Không tải được báo giá. Thử lại'),
                    ),
                  ),
                ),
          ],
        ),
      ),
    );
  }
}
