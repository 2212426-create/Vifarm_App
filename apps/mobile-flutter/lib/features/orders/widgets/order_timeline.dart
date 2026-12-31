import 'package:flutter/material.dart';
import '../models/order_model.dart';
import '../models/order_presentation.dart';

class OrderTimeline extends StatelessWidget {
  final OrderModel order;
  const OrderTimeline({super.key, required this.order});
  @override
  Widget build(BuildContext context) {
    if (order.shipmentTimeline.isEmpty)
      return const Text('Chưa có lịch sử xử lý được ghi nhận.');
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (var i = 0; i < order.shipmentTimeline.length; i++)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(
                      i == order.shipmentTimeline.length - 1
                          ? Icons.check_circle
                          : Icons.radio_button_checked,
                      size: 18,
                      color: Theme.of(context).colorScheme.primary,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            orderEventLabel(
                              order.shipmentTimeline[i].status,
                              pickup: order.shippingMethod == 'farm_pickup',
                            ),
                            style: const TextStyle(fontWeight: FontWeight.w600),
                          ),
                          if (order
                                  .shipmentTimeline[i]
                                  .description
                                  .isNotEmpty &&
                              order.shipmentTimeline[i].description !=
                                  'Cập nhật đơn hàng' &&
                              order.shipmentTimeline[i].description !=
                                  orderEventLabel(
                                    order.shipmentTimeline[i].status,
                                    pickup:
                                        order.shippingMethod == 'farm_pickup',
                                  ))
                            Text(order.shipmentTimeline[i].description),
                          Text(
                            orderTimestamp(order.shipmentTimeline[i].timestamp),
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                          if (order.shipmentTimeline[i].actor?.isNotEmpty ==
                              true)
                            Text(
                              'Cập nhật bởi: ${order.shipmentTimeline[i].actor}',
                              style: Theme.of(context).textTheme.bodySmall,
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}
