import '../../../core/router/detail_navigation.dart';
import '../../../core/media/cloudinary_image.dart';
import '../models/order_presentation.dart';
import '../widgets/order_status_actions.dart';
import '../widgets/order_timeline.dart';
import '../../../core/utils/commerce_quantity.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/theme/app_colors.dart';
import '../../auth/providers/auth_provider.dart';
import '../repositories/order_repository.dart';

/// Màn hình Chi Tiết Đơn Hàng & Vận Chuyển (Delivery Tracking & State Machine)
class OrderDetailScreen extends ConsumerWidget {
  final String orderId;

  const OrderDetailScreen({super.key, required this.orderId});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final currentUser = ref.watch(currentUserProvider);
    final orderAsync = ref.watch(orderDetailStreamProvider(orderId));

    return orderAsync.when(
      data: (order) {
        if (order == null) {
          return Scaffold(
            appBar: DetailAppBar(title: const Text('Chi tiết đơn hàng')),
            body: const Center(child: Text('Không tìm thấy đơn hàng!')),
          );
        }

        if (currentUser?.uid != order.buyerId &&
            currentUser?.uid != order.sellerId) {
          return Scaffold(
            appBar: DetailAppBar(title: const Text('Đơn hàng')),
            body: const Center(child: Text('Bạn không có quyền xem đơn hàng.')),
          );
        }
        final isSeller = currentUser?.uid == order.sellerId;
        final peerId = isSeller ? order.buyerId : order.sellerId;

        return Scaffold(
          appBar: DetailAppBar(
            title: Text(
              'Đơn hàng #${order.id.length > 6 ? order.id.substring(0, 6) : order.id}',
            ),
          ),
          body: SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SelectableText('Mã đơn hàng: ${order.id}'),
                Text('Đặt lúc: ${orderTimestamp(order.createdAt)}'),
                Text(
                  isSeller
                      ? 'Người mua: ${order.buyerName}'
                      : 'Gian hàng: ${order.sellerName}',
                ),
                if (order.quoteId?.isNotEmpty == true)
                  Text('Đơn từ báo giá: ${order.quoteId}'),
                const SizedBox(height: 12),
                // Status Banner
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: AppColors.primary.withAlpha(30),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Row(
                    children: [
                      const Icon(
                        Icons.local_shipping,
                        color: AppColors.primary,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'Trạng thái: ${orderStatusLabel(order.status, pickup: order.shippingMethod == 'farm_pickup')}',
                          style: const TextStyle(
                            fontWeight: FontWeight.bold,
                            color: AppColors.primary,
                            fontSize: 15,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),

                // Delivery Info
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        ListTile(
                          contentPadding: EdgeInsets.zero,
                          leading: const Icon(
                            Icons.location_on,
                            color: AppColors.primary,
                          ),
                          title: Text(
                            '${order.shippingMethod == 'farm_pickup' ? 'Địa điểm nhận tại vườn' : 'Địa chỉ giao hàng'} (${order.contactPhone})',
                          ),
                          subtitle: Text(order.deliveryAddress),
                        ),
                        if (order.deliveryAddressSnapshot['recipientName']
                                is String &&
                            (order.deliveryAddressSnapshot['recipientName']
                                    as String)
                                .trim()
                                .isNotEmpty)
                          Text(
                            'Người nhận: ${order.deliveryAddressSnapshot['recipientName']}',
                          ),
                        const Divider(),
                        Row(
                          children: [
                            const Icon(
                              Icons.local_shipping_outlined,
                              size: 18,
                              color: Colors.grey,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                'Hình thức: ${order.shippingMethodName}',
                                style: const TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 16),

                Text(
                  order.shippingMethod == 'farm_pickup'
                      ? 'Nhận hàng trực tiếp tại vườn/kho. Người bán cập nhật việc bàn giao; người mua xác nhận đã nhận hàng.'
                      : 'Người bán tự quản lý giao nhận và cập nhật trạng thái. Chưa có theo dõi trực tiếp từ đơn vị vận chuyển.',
                ),
                const SizedBox(height: 12),
                if (order.trackingNumber?.trim().isNotEmpty == true)
                  Text('Mã vận đơn: ${order.trackingNumber}'),
                const Text(
                  'Lịch sử xử lý đơn hàng',
                  style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
                ),
                const SizedBox(height: 8),
                OrderTimeline(order: order),
                const SizedBox(height: 16),
                // Items list
                const Text(
                  'Danh sách sản phẩm',
                  style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
                ),
                const SizedBox(height: 8),

                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Column(
                      children: order.items.map((item) {
                        return Padding(
                          padding: const EdgeInsets.symmetric(vertical: 6),
                          child: Row(
                            children: [
                              Container(
                                width: 50,
                                height: 50,
                                decoration: BoxDecoration(
                                  color: AppColors.primary.withAlpha(20),
                                  borderRadius: BorderRadius.circular(6),
                                ),
                                child: item.productImage.isNotEmpty
                                    ? Image.network(
                                        cloudinaryImageDelivery(
                                          item.productImage,
                                          displayWidth: 80,
                                        ),
                                        fit: BoxFit.cover,
                                        errorBuilder: (_, __, ___) =>
                                            const Icon(
                                              Icons
                                                  .image_not_supported_outlined,
                                            ),
                                      )
                                    : const Icon(
                                        Icons.grass,
                                        color: AppColors.primary,
                                      ),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      item.productName,
                                      style: const TextStyle(
                                        fontWeight: FontWeight.bold,
                                      ),
                                    ),
                                    if (item.variantName?.isNotEmpty == true)
                                      Text('Quy cách: ${item.variantName}'),
                                    Text(
                                      '${_formatVND(item.price)} x ${commerceQuantity(item.quantity)} ${item.unit}',
                                      style: const TextStyle(
                                        fontSize: 12,
                                        color: Colors.grey,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              Flexible(
                                child: Text(
                                  _formatVND(item.itemTotal),
                                  textAlign: TextAlign.end,
                                  style: const TextStyle(
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        );
                      }).toList(),
                    ),
                  ),
                ),
                const SizedBox(height: 16),

                // Summary Total
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Column(
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            const Expanded(child: Text('Tiền hàng:')),
                            Flexible(
                              child: Text(
                                _formatVND(order.itemTotal),
                                textAlign: TextAlign.end,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 4),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            const Expanded(child: Text('Phí giao hàng:')),
                            Flexible(
                              child: Text(
                                order.isShippingFeeKnown
                                    ? _formatVND(order.shippingFee)
                                    : 'Chưa được xác nhận',
                                textAlign: TextAlign.end,
                              ),
                            ),
                          ],
                        ),
                        const Divider(),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            const Expanded(
                              child: Text(
                                'Tổng thanh toán:',
                                style: TextStyle(
                                  fontWeight: FontWeight.bold,
                                  fontSize: 16,
                                ),
                              ),
                            ),
                            Flexible(
                              child: Text(
                                _formatVND(order.grandTotal),
                                textAlign: TextAlign.end,
                                style: const TextStyle(
                                  fontWeight: FontWeight.bold,
                                  fontSize: 18,
                                  color: AppColors.primary,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 24),

                OutlinedButton.icon(
                  onPressed: peerId.isEmpty || peerId == currentUser?.uid
                      ? null
                      : () => context.push(
                          '/chat/${Uri.encodeComponent(peerId)}',
                        ),
                  icon: const Icon(Icons.chat_outlined),
                  label: Text(
                    isSeller ? 'Liên hệ người mua' : 'Liên hệ người bán',
                  ),
                ),
                if (order.buyerNote.isNotEmpty)
                  Text('Ghi chú: ${order.buyerNote}'),
                if (order.shippingConditionsSnapshot['conditions'] is String)
                  Text(
                    'Điều kiện đã chốt: ${order.shippingConditionsSnapshot['conditions']}',
                  ),
                OrderStatusActions(
                  order: order,
                  currentUserId: currentUser?.uid ?? '',
                ),
              ],
            ),
          ),
        );
      },
      loading: () =>
          const Scaffold(body: Center(child: CircularProgressIndicator())),
      error: (err, stack) => Scaffold(
        appBar: DetailAppBar(title: const Text('Chi tiết đơn hàng')),
        body: Center(
          child: TextButton(
            onPressed: () => ref.invalidate(orderDetailStreamProvider(orderId)),
            child: const Text('Không tải được đơn hàng. Thử lại'),
          ),
        ),
      ),
    );
  }

  String _formatVND(int price) {
    if (price <= 0) return '0đ';
    return '${price.toString().replaceAllMapped(RegExp(r'\B(?=(\d{3})+(?!\d))'), (m) => '.')}đ';
  }
}
