import '../models/order_policy.dart';
import '../models/order_model.dart';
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
            appBar: AppBar(title: const Text('Chi tiết đơn hàng')),
            body: const Center(child: Text('Không tìm thấy đơn hàng!')),
          );
        }

        if (currentUser?.uid != order.buyerId &&
            currentUser?.uid != order.sellerId) {
          return Scaffold(
            appBar: AppBar(title: const Text('Đơn hàng')),
            body: const Center(child: Text('Bạn không có quyền xem đơn hàng.')),
          );
        }
        final isSeller = currentUser?.uid == order.sellerId;

        return Scaffold(
          appBar: AppBar(
            title: Text(
              'Đơn hàng #${order.id.length > 6 ? order.id.substring(0, 6) : order.id}',
            ),
          ),
          body: SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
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
                          'Trạng thái: ${_getStatusLabel(order.status)}',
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
                            'Địa chỉ giao hàng (${order.contactPhone})',
                          ),
                          subtitle: Text(order.deliveryAddress),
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
                            Text(
                              'Hình thức: ${order.shippingMethodName}',
                              style: const TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 16),

                if (order.trackingNumber?.trim().isNotEmpty == true)
                  Text('Mã vận đơn: ${order.trackingNumber}'),
                // Shipment Timeline
                if (order.shipmentTimeline.isNotEmpty) ...[
                  const Text(
                    'Hành trình vận chuyển',
                    style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
                  ),
                  const SizedBox(height: 8),
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Column(
                        children: order.shipmentTimeline.asMap().entries.map((
                          entry,
                        ) {
                          final event = entry.value;
                          final isLatest =
                              entry.key == order.shipmentTimeline.length - 1;
                          final dt = DateTime.fromMillisecondsSinceEpoch(
                            event.timestamp,
                          );
                          final timeStr =
                              '${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')} ${dt.day}/${dt.month}/${dt.year}';
                          return Padding(
                            padding: const EdgeInsets.symmetric(vertical: 6),
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Icon(
                                  isLatest
                                      ? Icons.check_circle
                                      : Icons.radio_button_unchecked,
                                  color: isLatest
                                      ? AppColors.primary
                                      : Colors.grey,
                                  size: 18,
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        event.description,
                                        style: TextStyle(
                                          fontWeight: isLatest
                                              ? FontWeight.bold
                                              : FontWeight.normal,
                                          fontSize: 13,
                                        ),
                                      ),
                                      Text(
                                        timeStr,
                                        style: const TextStyle(
                                          fontSize: 11,
                                          color: Colors.grey,
                                        ),
                                      ),
                                    ],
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
                ],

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
                                        item.productImage,
                                        fit: BoxFit.cover,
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
                                    Text(
                                      '${_formatVND(item.price)} x ${item.quantity} ${item.unit}',
                                      style: const TextStyle(
                                        fontSize: 12,
                                        color: Colors.grey,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              Text(
                                _formatVND(item.itemTotal),
                                style: const TextStyle(
                                  fontWeight: FontWeight.bold,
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
                            const Text('Tiền hàng:'),
                            Text(_formatVND(order.itemTotal)),
                          ],
                        ),
                        const SizedBox(height: 4),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            const Text('Phí giao hàng:'),
                            Text(_formatVND(order.shippingFee)),
                          ],
                        ),
                        const Divider(),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            const Text(
                              'Tổng thanh toán:',
                              style: TextStyle(
                                fontWeight: FontWeight.bold,
                                fontSize: 16,
                              ),
                            ),
                            Text(
                              _formatVND(order.grandTotal),
                              style: const TextStyle(
                                fontWeight: FontWeight.bold,
                                fontSize: 18,
                                color: AppColors.primary,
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
                  onPressed: () => context.push(
                    '/chat/${isSeller ? order.buyerId : order.sellerId}',
                  ),
                  icon: const Icon(Icons.chat_outlined),
                  label: Text(
                    isSeller ? 'Liên hệ người mua' : 'Liên hệ người bán',
                  ),
                ),
                if (order.shipmentTimeline.isEmpty)
                  const Text('Chưa có lịch sử vận chuyển được ghi nhận.'),
                if (order.buyerNote.isNotEmpty)
                  Text('Ghi chú: ${order.buyerNote}'),
                if (order.shippingConditionsSnapshot['conditions'] is String)
                  Text(
                    'Điều kiện đã chốt: ${order.shippingConditionsSnapshot['conditions']}',
                  ),
                _StatusTransitionButtons(
                  order: order,
                  isSeller: isSeller,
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
        appBar: AppBar(title: const Text('Chi tiết đơn hàng')),
        body: Center(
          child: TextButton(
            onPressed: () => ref.invalidate(orderDetailStreamProvider(orderId)),
            child: const Text('Không tải được đơn hàng. Thử lại'),
          ),
        ),
      ),
    );
  }

  String _getStatusLabel(String status) {
    switch (status) {
      case 'pending_seller_confirmation':
        return 'Chờ người bán nhận đơn';
      case 'confirmed':
        return 'Đã xác nhận đơn';
      case 'ready_for_pickup':
        return 'Sẵn sàng nhận tại vườn';
      case 'delivery_failed':
        return 'Giao chưa thành công';
      case 'return_requested':
        return 'Yêu cầu hoàn hàng';
      case 'returned':
        return 'Đã nhận lại hàng';
      case 'preparing':
        return 'Đang chuẩn bị hàng';
      case 'shipping':
        return 'Đang giao hàng';
      case 'delivered':
        return 'Đã giao hàng';
      case 'completed':
        return 'Hoàn thành';
      case 'cancelled':
        return 'Đã hủy';
      default:
        return status;
    }
  }

  String _formatVND(int price) {
    if (price <= 0) return '0đ';
    return '${price.toString().replaceAllMapped(RegExp(r'\B(?=(\d{3})+(?!\d))'), (m) => '.')}đ';
  }
}

class _StatusTransitionButtons extends ConsumerStatefulWidget {
  final OrderModel order;
  final bool isSeller;
  final String currentUserId;
  const _StatusTransitionButtons({
    required this.order,
    required this.isSeller,
    required this.currentUserId,
  });

  @override
  ConsumerState<_StatusTransitionButtons> createState() =>
      __StatusTransitionButtonsState();
}

class __StatusTransitionButtonsState
    extends ConsumerState<_StatusTransitionButtons> {
  bool _updating = false;

  Future<void> _updateStatus(String newStatus, String label) async {
    if (_updating) return;

    if (newStatus == 'cancelled') {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Xác nhận hủy đơn hàng?'),
          content: const Text(
            'Tồn kho sản phẩm sẽ được tự động hoàn lại cho cửa hàng.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Giữ đơn'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Hủy đơn', style: TextStyle(color: Colors.red)),
            ),
          ],
        ),
      );
      if (confirmed != true) return;
    }

    setState(() => _updating = true);
    try {
      await ref.read(orderRepositoryProvider).updateOrderStatus(
            orderId: widget.order.id,
            newStatus: newStatus,
          );
      if (mounted) {
        ref.invalidate(orderDetailStreamProvider(widget.order.id));
        ref.invalidate(userOrdersStreamProvider(widget.currentUserId));
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Đã cập nhật: $label')),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Chưa cập nhật được trạng thái: ${e is StateError ? e.message : e.toString()}',
            ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _updating = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final order = widget.order;
    final isSeller = widget.isSeller;

    final transitions = <String, String>{
      'confirmed': 'Xác nhận đơn hàng',
      'preparing': 'Đang chuẩn bị hàng',
      'ready_for_pickup': 'Sẵn sàng nhận tại vườn',
      'shipping': 'Bắt đầu giao hàng',
      'delivery_failed': 'Giao không thành công',
      'delivered': 'Xác nhận đã giao hàng',
      'completed': 'Người mua xác nhận đã nhận hàng',
      'cancelled': 'Hủy đơn hàng',
      'return_requested': 'Yêu cầu hoàn hàng',
      'returned': 'Xác nhận đã nhận lại hàng',
    };

    final available = transitions.entries.where(
      (e) =>
          e.key != order.status &&
          canTransitionOrder(
            order.status,
            e.key,
            buyer: !isSeller,
            seller: isSeller,
            pickup: order.shippingMethod == 'farm_pickup',
          ),
    ).toList();

    if (available.isEmpty) return const SizedBox.shrink();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 16),
        const Text(
          'Thao tác trạng thái đơn hàng',
          style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
        ),
        const SizedBox(height: 8),
        for (final entry in available)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: ElevatedButton(
              onPressed: _updating ? null : () => _updateStatus(entry.key, entry.value),
              style: ElevatedButton.styleFrom(
                backgroundColor: entry.key == 'cancelled' ? Colors.red[700] : AppColors.primary,
              ),
              child: Text(entry.value),
            ),
          ),
      ],
    );
  }
}
