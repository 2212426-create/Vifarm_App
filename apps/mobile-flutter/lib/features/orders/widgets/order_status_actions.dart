import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../auth/providers/auth_provider.dart';
import '../models/order_model.dart';
import '../models/order_policy.dart';
import '../models/order_presentation.dart';
import '../repositories/order_repository.dart';

class OrderStatusActions extends ConsumerStatefulWidget {
  final OrderModel order;
  final String currentUserId;
  final bool compact;
  const OrderStatusActions({
    super.key,
    required this.order,
    required this.currentUserId,
    this.compact = false,
  });
  @override
  ConsumerState<OrderStatusActions> createState() => _OrderStatusActionsState();
}

class _OrderStatusActionsState extends ConsumerState<OrderStatusActions> {
  bool _busy = false;

  Future<void> _perform(String target) async {
    if (_busy) return;
    final order = widget.order;
    final uid = widget.currentUserId;
    bool ownsView() =>
        mounted &&
        widget.order.id == order.id &&
        widget.currentUserId == uid &&
        ref.read(currentUserProvider)?.uid == uid;
    if (!ownsView() ||
        !canTransitionOrder(
          order.status,
          target,
          buyer: order.buyerId == uid,
          seller: order.sellerId == uid,
          pickup: order.shippingMethod == 'farm_pickup',
        ))
      return;
    setState(() => _busy = true);
    try {
      final confirmation = switch (target) {
        'cancelled' =>
          'Hủy đơn này? Hệ thống chỉ hoàn tồn kho đã giữ một lần khi đủ bằng chứng giao dịch.',
        'delivered' =>
          order.shippingMethod == 'farm_pickup'
              ? 'Chỉ xác nhận khi đã bàn giao hàng thực tế cho người mua tại vườn.'
              : 'Chỉ xác nhận khi đơn hàng đã được giao thực tế. Người mua sẽ xác nhận nhận hàng riêng.',
        'completed' =>
          'Bạn đã nhận và kiểm tra hàng? Xác nhận sẽ hoàn thành đơn hàng.',
        'delivery_failed' =>
          'Xác nhận lần giao này chưa thành công? Đơn chưa được hoàn tất và chưa tự hoàn tồn kho.',
        'return_requested' =>
          'Gửi yêu cầu trả hàng theo giao dịch này? Đây không phải xác nhận đã hoàn tiền.',
        'returned' =>
          'Chỉ xác nhận khi người bán đã nhận lại hàng thực tế. Đây không phải xác nhận đã hoàn tiền.',
        _ => null,
      };
      if (confirmation != null) {
        final confirmed = await showDialog<bool>(
          context: context,
          builder: (dialogContext) => AlertDialog(
            title: Text(orderActionLabel(order, target)),
            content: Text('Đơn ${order.id}\n\n$confirmation'),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogContext, false),
                child: const Text('Quay lại'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(dialogContext, true),
                child: const Text('Xác nhận'),
              ),
            ],
          ),
        );
        if (confirmed != true || !ownsView()) return;
      }
      await ref
          .read(orderRepositoryProvider)
          .updateOrderStatus(
            orderId: order.id,
            newStatus: target,
            expectedUpdatedAt: order.updatedAt,
            expectedTimelineLength: order.shipmentTimeline.length,
          );
      if (!ownsView()) return;
      ref.invalidate(orderDetailStreamProvider(order.id));
      ref.invalidate(userOrdersStreamProvider(uid));
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Đã cập nhật: ${orderActionLabel(order, target)}'),
        ),
      );
    } catch (error) {
      if (ownsView()) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Chưa xác nhận được cập nhật: ${error is StateError ? error.message : error.toString()}. Hãy tải lại đơn để kiểm tra trước khi thử lại.',
            ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final order = widget.order, uid = widget.currentUserId;
    if (ref.watch(currentUserProvider)?.uid != uid ||
        order.buyerId == order.sellerId)
      return const SizedBox.shrink();
    var actions = orderActionLabels.keys
        .where(
          (target) =>
              target != order.status &&
              !(order.status == 'confirmed' && target == 'shipping') &&
              canTransitionOrder(
                order.status,
                target,
                buyer: order.buyerId == uid,
                seller: order.sellerId == uid,
                pickup: order.shippingMethod == 'farm_pickup',
              ),
        )
        .toList();
    if (widget.compact) {
      actions = actions
          .where(
            (status) => ![
              'cancelled',
              'return_requested',
              'returned',
              'delivery_failed',
            ].contains(status),
          )
          .take(1)
          .toList();
    }
    if (actions.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 12),
        if (!widget.compact)
          const Text(
            'Thao tác đơn hàng',
            style: TextStyle(fontWeight: FontWeight.bold),
          ),
        for (final target in actions)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: FilledButton(
              onPressed: _busy ? null : () => _perform(target),
              style: target == 'cancelled'
                  ? FilledButton.styleFrom(
                      backgroundColor: Theme.of(context).colorScheme.error,
                    )
                  : null,
              child: Text(
                _busy ? 'Đang xử lý…' : orderActionLabel(order, target),
                textAlign: TextAlign.center,
              ),
            ),
          ),
      ],
    );
  }
}
