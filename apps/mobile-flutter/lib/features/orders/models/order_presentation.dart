import 'order_model.dart';

class OrderStatusGroup {
  final String label;
  final Set<String> statuses;
  const OrderStatusGroup(this.label, this.statuses);
  bool includes(String status) => statuses.isEmpty || statuses.contains(status);
}

const orderStatusGroups = [
  OrderStatusGroup('Tất cả', {}),
  OrderStatusGroup('Chờ xác nhận', {
    'pending_seller_confirmation',
    'pending_buyer_confirmation',
    'pending',
  }),
  OrderStatusGroup('Đang chuẩn bị', {'confirmed', 'preparing'}),
  OrderStatusGroup('Chờ nhận tại vườn', {'ready_for_pickup'}),
  OrderStatusGroup('Đang giao', {'shipping'}),
  OrderStatusGroup('Chờ xác nhận nhận hàng', {'delivered'}),
  OrderStatusGroup('Giao chưa thành công', {'delivery_failed'}),
  OrderStatusGroup('Hoàn thành', {'completed'}),
  OrderStatusGroup('Đã hủy', {'cancelled'}),
  OrderStatusGroup('Trả hàng', {'return_requested', 'returned'}),
];

String orderStatusLabel(String status, {bool pickup = false}) =>
    switch (status) {
      'pending' || 'pending_seller_confirmation' => 'Chờ người bán xác nhận',
      'pending_buyer_confirmation' => 'Chờ người mua xác nhận',
      'confirmed' => 'Đã xác nhận đơn',
      'preparing' => 'Đang chuẩn bị hàng',
      'ready_for_pickup' => 'Sẵn sàng nhận tại vườn',
      'shipping' => 'Đang giao hàng',
      'delivered' =>
        pickup
            ? 'Đã bàn giao · Chờ người mua xác nhận'
            : 'Đã giao · Chờ người mua xác nhận',
      'delivery_failed' => 'Giao chưa thành công',
      'completed' => 'Hoàn thành',
      'cancelled' => 'Đã hủy',
      'return_requested' => 'Yêu cầu trả hàng',
      'returned' => 'Đã nhận lại hàng',
      _ => 'Trạng thái chưa được xác minh',
    };

String orderEventLabel(String status, {bool pickup = false}) =>
    switch (status) {
      'delivered' => pickup ? 'Đã bàn giao tại vườn' : 'Đã giao hàng',
      'completed' => 'Người mua xác nhận đã nhận hàng · Đơn hoàn thành',
      _ => orderStatusLabel(status, pickup: pickup),
    };

String orderTimestamp(int milliseconds) {
  if (milliseconds <= 0 || milliseconds > 8640000000000000) {
    return 'Chưa có thời gian được ghi nhận';
  }
  final date = DateTime.fromMillisecondsSinceEpoch(milliseconds);
  String two(int v) => v.toString().padLeft(2, '0');
  return '${two(date.hour)}:${two(date.minute)} ${two(date.day)}/${two(date.month)}/${date.year}';
}

String orderMoney(int amount) =>
    '${amount.toString().replaceAllMapped(RegExp(r'\B(?=(\d{3})+(?!\d))'), (m) => '.')}đ';

const orderActionLabels = {
  'confirmed': 'Xác nhận đơn hàng',
  'preparing': 'Chuẩn bị hàng',
  'ready_for_pickup': 'Sẵn sàng nhận tại vườn',
  'shipping': 'Bắt đầu giao hàng',
  'delivery_failed': 'Giao không thành công',
  'delivered': 'Xác nhận đã giao hàng',
  'completed': 'Tôi đã nhận hàng',
  'cancelled': 'Hủy đơn hàng',
  'return_requested': 'Yêu cầu trả hàng',
  'returned': 'Xác nhận đã nhận lại hàng',
};

String orderActionLabel(OrderModel order, String target) {
  if (target == 'delivered' && order.shippingMethod == 'farm_pickup')
    return 'Xác nhận đã bàn giao tại vườn';
  if (target == 'shipping' && order.status == 'delivery_failed')
    return 'Giao lại đơn hàng';
  return orderActionLabels[target]!;
}
