import '../../products/models/product_model.dart';
import '../../cart/models/cart_model.dart';
import '../../cart/models/cart_validation.dart';

/// Kiểm tra quyền chuyển đổi trạng thái đơn hàng & vận chuyển
bool canTransitionOrder(
  String from,
  String to, {
  required bool buyer,
  required bool seller,
  bool pickup = false,
}) {
  if (!buyer && !seller) return false;
  if (from == to) return true;
  if (to == 'cancelled')
    return const [
      'pending_seller_confirmation',
      'pending_buyer_confirmation',
      'confirmed',
      'preparing',
      'ready_for_pickup',
    ].contains(from);
  if (to == 'completed') return buyer && from == 'delivered';
  if (to == 'return_requested')
    return (buyer || seller) &&
        const ['shipping', 'delivered', 'delivery_failed'].contains(from);
  if (!seller) return false;
  if (from == 'return_requested' && to == 'returned') return true;
  if (from == 'pending_seller_confirmation' && to == 'confirmed') return true;
  if (from == 'confirmed' && to == 'preparing') return true;
  if (pickup)
    return (from == 'preparing' && to == 'ready_for_pickup') ||
        (from == 'ready_for_pickup' && to == 'delivered');
  return (from == 'preparing' && to == 'shipping') ||
      (from == 'confirmed' && to == 'shipping') ||
      (from == 'shipping' && (to == 'delivered' || to == 'delivery_failed')) ||
      (from == 'delivery_failed' && to == 'shipping');
}

/// Shared transaction policy. Never clamp an oversell or truncate decimal units.
Map<String, dynamic> stockAfterPurchase(
  ProductModel product,
  List<CartItemModel> items, {
  bool restore = false,
}) {
  if (product.variants.any((variant) => variant.variantId.isEmpty) ||
      product.variants.map((variant) => variant.variantId).toSet().length !=
          product.variants.length ||
      !product.stock.isFinite ||
      product.stock < 0) {
    throw StateError('Dữ liệu tồn kho hoặc định danh quy cách không hợp lệ.');
  }
  var stock = product.stock;
  final variants = product.variants.map((variant) => variant.toMap()).toList();
  for (final item in items) {
    if (!item.quantity.isFinite || item.quantity <= 0) {
      throw StateError('Số lượng không hợp lệ.');
    }
    final index = variants.indexWhere(
      (variant) => variant['variantId'] == item.variantId,
    );
    if (item.variantId?.isNotEmpty == true && index < 0) {
      throw StateError('Quy cách không còn tồn tại.');
    }
    final variant = resolveVariant(product, item.variantId);
    if ((product.variants.isNotEmpty && variant == null) ||
        (variant != null && (!variant.stock.isFinite || variant.stock < 0))) {
      throw StateError('Không xác định được tồn kho quy cách.');
    }
    if (!restore) {
      final issue = quantityIssue(product, item.quantity, variant: variant);
      if (issue != null) throw StateError(issue);
    }
    final delta = restore ? item.quantity : -item.quantity;
    if (index >= 0) {
      final next = (variants[index]['stock'] as num) + delta;
      if (next < 0) throw StateError('Không đủ tồn kho quy cách.');
      variants[index]['stock'] = next;
    } else {
      stock += delta;
      if (stock < 0) throw StateError('Không đủ tồn kho.');
    }
  }
  return {'stock': stock, if (variants.isNotEmpty) 'variants': variants};
}
