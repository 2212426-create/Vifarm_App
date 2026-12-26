import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import '../../../core/media/cloudinary_image.dart';
import '../../../core/utils/commerce_quantity.dart';
import '../models/order_model.dart';
import '../models/order_presentation.dart';
import 'order_status_actions.dart';

class OrderList extends StatefulWidget {
  final List<OrderModel> orders;
  final String currentUserId;
  final bool selling;
  const OrderList({
    super.key,
    required this.orders,
    required this.currentUserId,
    this.selling = false,
  });
  @override
  State<OrderList> createState() => _OrderListState();
}

class _OrderListState extends State<OrderList> {
  int _group = 0;
  @override
  Widget build(BuildContext context) {
    final own = widget.orders
        .where(
          (o) => widget.selling
              ? o.sellerId == widget.currentUserId
              : o.buyerId == widget.currentUserId,
        )
        .toList();
    final filtered = own
        .where((o) => orderStatusGroups[_group].includes(o.status))
        .toList();
    return Column(
      children: [
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          child: Row(
            children: [
              for (var i = 0; i < orderStatusGroups.length; i++)
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: ChoiceChip(
                    label: Text(
                      '${orderStatusGroups[i].label} (${own.where((o) => orderStatusGroups[i].includes(o.status)).length})',
                    ),
                    selected: i == _group,
                    onSelected: (_) => setState(() => _group = i),
                  ),
                ),
            ],
          ),
        ),
        Expanded(
          child: filtered.isEmpty
              ? const Center(
                  child: Text('Không có đơn hàng nào trong mục này.'),
                )
              : ListView.builder(
                  padding: const EdgeInsets.all(12),
                  itemCount: filtered.length,
                  itemBuilder: (context, index) => OrderSummaryCard(
                    key: ValueKey(filtered[index].id),
                    order: filtered[index],
                    currentUserId: widget.currentUserId,
                    selling: widget.selling,
                  ),
                ),
        ),
      ],
    );
  }
}

class OrderSummaryCard extends StatelessWidget {
  final OrderModel order;
  final String currentUserId;
  final bool selling;
  const OrderSummaryCard({
    super.key,
    required this.order,
    required this.currentUserId,
    this.selling = false,
  });
  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              selling
                  ? 'Người mua: ${order.buyerName.isEmpty ? 'Chưa có tên được ghi nhận' : order.buyerName}'
                  : order.sellerName.isEmpty
                  ? 'Chưa có tên gian hàng được ghi nhận'
                  : order.sellerName,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 6),
            Text(
              orderStatusLabel(
                order.status,
                pickup: order.shippingMethod == 'farm_pickup',
              ),
              style: TextStyle(
                color: colors.primary,
                fontWeight: FontWeight.w600,
              ),
            ),
            Text(
              'Đặt lúc: ${orderTimestamp(order.createdAt)}',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const Divider(),
            for (final item in order.items)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Row(
                  children: [
                    SizedBox(
                      width: 48,
                      height: 48,
                      child: item.productImage.isEmpty
                          ? const Icon(Icons.grass)
                          : Image.network(
                              cloudinaryImageDelivery(
                                item.productImage,
                                displayWidth: 80,
                              ),
                              fit: BoxFit.cover,
                              errorBuilder: (_, __, ___) => const Icon(
                                Icons.image_not_supported_outlined,
                              ),
                            ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            item.productName,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontWeight: FontWeight.w600),
                          ),
                          if (item.variantName?.isNotEmpty == true)
                            Text('Quy cách: ${item.variantName}'),
                          Text(
                            '${orderMoney(item.price)} × ${commerceQuantity(item.quantity)} ${item.unit}',
                          ),
                          Text(
                            orderMoney(item.itemTotal),
                            style: const TextStyle(fontWeight: FontWeight.bold),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            const Divider(),
            Text(
              'Tổng thanh toán: ${orderMoney(order.grandTotal)}',
              style: TextStyle(
                color: colors.primary,
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 8),
            OutlinedButton(
              onPressed: () =>
                  context.push('/orders/${Uri.encodeComponent(order.id)}'),
              child: const Text('Chi tiết / Theo dõi'),
            ),
            OrderStatusActions(
              order: order,
              currentUserId: currentUserId,
              compact: true,
            ),
          ],
        ),
      ),
    );
  }
}
