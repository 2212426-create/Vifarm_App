import '../../products/models/product_model.dart';
import 'cart_model.dart';

ProductVariantModel? resolveVariant(ProductModel product, String? id) {
  if (id == null || id.isEmpty) return null;
  for (final variant in product.variants) {
    if (variant.variantId == id) return variant;
  }
  return null;
}

String? quantityIssue(
  ProductModel product,
  double quantity, {
  ProductVariantModel? variant,
  bool checkStock = true,
}) {
  if (product.requiresVariantReconciliation) {
    return 'Dữ liệu biến thể cần được kiểm tra lại trước khi mua hoặc báo giá.';
  }
  if (!quantity.isFinite || quantity <= 0 || quantity > 1e9) {
    return 'Số lượng không hợp lệ.';
  }
  if (!product.minOrderQuantity.isFinite ||
      product.minOrderQuantity <= 0 ||
      !product.quantityStep.isFinite ||
      product.quantityStep <= 0) {
    return 'Thông tin số lượng sản phẩm không hợp lệ.';
  }
  if (!product.isDecimalAllowed && quantity != quantity.roundToDouble()) {
    return 'Sản phẩm chỉ bán theo số lượng nguyên.';
  }
  if (quantity < product.minOrderQuantity) {
    return 'Số lượng tối thiểu: ${product.minOrderQuantity} ${product.unit}.';
  }
  final steps = (quantity - product.minOrderQuantity) / product.quantityStep;
  if (!steps.isFinite || (steps - steps.roundToDouble()).abs() > 0.000001) {
    return 'Bước số lượng: ${product.quantityStep} ${product.unit}.';
  }
  final stock = variant?.stock ?? product.stock;
  if (checkStock && (!stock.isFinite || stock < 0 || quantity > stock)) {
    return 'Không đủ tồn kho.';
  }
  return null;
}

CartItemModel validateCartItem(CartItemModel item, ProductModel? product) {
  CartItemModel unavailable(String issue) =>
      item.copyWith(isAvailable: false, isValidated: true, issue: issue);
  if (item.malformed || item.productId.isEmpty || item.sellerId.isEmpty) {
    return unavailable('Dòng giỏ hàng thiếu định danh hợp lệ.');
  }
  if (product == null) {
    return unavailable('Sản phẩm đã bị xóa hoặc không tồn tại.');
  }
  if (product.sellerId != item.sellerId || product.sellerId.isEmpty) {
    return unavailable('Thông tin người bán không còn khớp.');
  }
  if (product.status != 'active' || product.moderationStatus != 'approved') {
    return unavailable('Sản phẩm không còn được phép bán.');
  }
  if (product.saleType != 'fixed_price') {
    return unavailable('Sản phẩm báo giá: vui lòng gửi yêu cầu báo giá.');
  }
  final variant = resolveVariant(product, item.variantId);
  if ((product.variants.isNotEmpty && variant == null) ||
      (item.variantId?.isNotEmpty == true && variant == null)) {
    return unavailable('Quy cách đã thay đổi. Vui lòng chọn lại sản phẩm.');
  }
  final price = variant?.price ?? product.listedPrice;
  if (price <= 0) return unavailable('Sản phẩm chưa có giá niêm yết hợp lệ.');
  final issue = quantityIssue(product, item.quantity, variant: variant);
  return item.copyWith(
    productName: product.name,
    productImage: product.images.isEmpty ? '' : product.images.first,
    variantName: variant?.name,
    unit: product.unit,
    saleType: product.saleType,
    unitPrice: price,
    minQuantity: product.minOrderQuantity,
    quantityStep: product.quantityStep,
    stock: (variant?.stock ?? product.stock).toDouble(),
    isAvailable: issue == null,
    isValidated: true,
    issue: issue,
    clearIssue: issue == null,
  );
}
