import '../../../core/utils/data_value.dart';

/// Model dòng sản phẩm trong Giỏ hàng
class CartItemModel {
  final String cartItemId;
  final String productId;
  final String sellerId;
  final String sellerName;
  final String productName;
  final String productImage;
  final String? variantId;
  final String? variantName;
  final String unit;
  final String saleType; // 'fixed_price' | 'quote_required'
  final int unitPrice; // VND integer
  final double quantity;
  final bool isSelected;
  final bool isAvailable;
  final double minQuantity;
  final double quantityStep;
  final double? stock;
  final bool isValidated;
  final String? issue;
  final Object? originalData;
  final bool malformed;
  bool get canCheckout =>
      isAvailable &&
      isValidated &&
      issue == null &&
      saleType == 'fixed_price' &&
      quantity > 0;

  CartItemModel({
    required this.cartItemId,
    required this.productId,
    required this.sellerId,
    required this.sellerName,
    required this.productName,
    this.productImage = '',
    this.variantId,
    this.variantName,
    this.unit = 'kg',
    required this.saleType,
    required this.unitPrice,
    required this.quantity,
    this.isSelected = true,
    this.isAvailable = true,
    this.minQuantity = 1,
    this.quantityStep = 1,
    this.stock,
    this.isValidated = false,
    this.issue,
    this.originalData,
    this.malformed = false,
  });

  int get totalPrice =>
      (saleType == 'fixed_price') ? (unitPrice * quantity).round() : 0;

  CartItemModel copyWith({
    String? cartItemId,
    String? productId,
    String? sellerId,
    String? sellerName,
    String? productName,
    String? productImage,
    String? variantId,
    String? variantName,
    String? unit,
    String? saleType,
    int? unitPrice,
    double? quantity,
    bool? isSelected,
    bool? isAvailable,
    double? minQuantity,
    double? quantityStep,
    double? stock,
    bool? isValidated,
    String? issue,
    bool clearIssue = false,
  }) {
    return CartItemModel(
      cartItemId: cartItemId ?? this.cartItemId,
      productId: productId ?? this.productId,
      sellerId: sellerId ?? this.sellerId,
      sellerName: sellerName ?? this.sellerName,
      productName: productName ?? this.productName,
      productImage: productImage ?? this.productImage,
      variantId: variantId ?? this.variantId,
      variantName: variantName ?? this.variantName,
      unit: unit ?? this.unit,
      saleType: saleType ?? this.saleType,
      unitPrice: unitPrice ?? this.unitPrice,
      quantity: quantity ?? this.quantity,
      isSelected: isSelected ?? this.isSelected,
      isAvailable: isAvailable ?? this.isAvailable,
      minQuantity: minQuantity ?? this.minQuantity,
      quantityStep: quantityStep ?? this.quantityStep,
      stock: stock ?? this.stock,
      isValidated: isValidated ?? this.isValidated,
      issue: clearIssue ? null : issue ?? this.issue,
      originalData: originalData,
      malformed: malformed,
    );
  }

  factory CartItemModel.fromMap(Map<String, dynamic> map) {
    final productId = (map['productId'] ?? map['product_id'] ?? '').toString();
    final variantId = map['variantId']?.toString();
    return CartItemModel(
      cartItemId:
          (map['cartItemId'] ?? '${productId}_${variantId ?? "default"}')
              .toString(),
      productId: productId,
      sellerId: (map['sellerId'] ?? '').toString(),
      sellerName: (map['sellerName'] ?? '').toString(),
      productName: (map['productName'] ?? '').toString(),
      productImage: (map['productImage'] ?? '').toString(),
      variantId: variantId,
      variantName: map['variantName']?.toString(),
      unit: (map['unit'] ?? 'kg').toString(),
      saleType: (map['saleType'] ?? 'fixed_price').toString(),
      unitPrice: dataNumber(map['unitPrice'])?.toInt() ?? 0,
      quantity: dataNumber(map['quantity'])?.toDouble() ?? 0,
      isSelected: map['isSelected'] != false,
      isAvailable: map['isAvailable'] != false,
      originalData: map,
    );
  }

  static List<CartItemModel> parseItems(Object? raw) {
    if (raw == null) return [];
    if (raw is! List) {
      throw const FormatException('Danh sách giỏ hàng không hợp lệ.');
    }
    return [
      for (var i = 0; i < raw.length; i++)
        if (raw[i] is Map)
          CartItemModel.fromMap(Map<String, dynamic>.from(raw[i] as Map))
        else
          CartItemModel(
            cartItemId: 'invalid_$i',
            productId: '',
            sellerId: '',
            sellerName: '',
            productName: 'Dòng giỏ hàng không hợp lệ',
            saleType: '',
            unitPrice: 0,
            quantity: 0,
            isAvailable: false,
            issue: 'Dữ liệu cũ không hợp lệ. Bạn có thể loại bỏ dòng này.',
            originalData: raw[i],
            malformed: true,
          ),
    ];
  }

  Object? toStoredValue() => malformed ? originalData : toMap();

  Map<String, dynamic> toMap() => {
    if (originalData is Map) ...Map<String, dynamic>.from(originalData as Map),
    'cartItemId': cartItemId,
    'productId': productId,
    'sellerId': sellerId,
    'sellerName': sellerName,
    'productName': productName,
    'productImage': productImage,
    'variantId': variantId,
    'variantName': variantName,
    'unit': unit,
    'saleType': saleType,
    'unitPrice': unitPrice,
    'quantity': quantity,
    'isSelected': isSelected,
    'isAvailable': isAvailable,
  };
}

/// Nhóm giỏ hàng theo từng Người bán (Seller)
class CartGroupModel {
  final String sellerId;
  final String sellerName;
  final List<CartItemModel> items;

  CartGroupModel({
    required this.sellerId,
    required this.sellerName,
    required this.items,
  });

  bool get isAllSelected => items.every((i) => i.isSelected);

  int get selectedFixedPriceTotal {
    return items
        .where(
          (i) => i.isSelected && i.saleType == 'fixed_price' && i.isAvailable,
        )
        .fold(0, (sum, item) => sum + item.totalPrice);
  }
}
