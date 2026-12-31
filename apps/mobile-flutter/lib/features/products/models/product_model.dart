import '../../../core/utils/text_utils.dart';
import '../../../core/utils/data_value.dart';

int _productPrice(dynamic value) {
  if (value == null) return 0;
  final number = dataNumber(value);
  if (number == null ||
      number < 0 ||
      number % 1 != 0 ||
      number > 9007199254740991) {
    throw StateError(
      'Giá sản phẩm không hợp lệ. Cần kiểm tra lại dữ liệu gốc.',
    );
  }
  return number.toInt();
}

/// Model quy cách / biến thể sản phẩm nông nghiệp
class ProductVariantModel {
  final String variantId;
  final String name;
  final int price;
  final num stock;
  final double? weightKg;
  final Map<String, dynamic>? originalData;

  ProductVariantModel({
    required this.variantId,
    required this.name,
    required this.price,
    required this.stock,
    this.weightKg,
    this.originalData,
  });

  factory ProductVariantModel.fromMap(Map<dynamic, dynamic> map) {
    return ProductVariantModel(
      originalData: Map<String, dynamic>.from(map),
      variantId: map['variantId']?.toString() ?? '',
      name: map['name']?.toString() ?? '',
      price: _productPrice(map['price']),
      stock: dataNumber(map['stock']) ?? 0,
      weightKg: dataNumber(map['weightKg'])?.toDouble(),
    );
  }

  Map<String, dynamic> toMap() => {
    ...?originalData,
    'variantId': variantId,
    'name': name,
    'price': price,
    'stock': stock,
    'weightKg': weightKg,
  };
}

/// Model sản phẩm nông nghiệp trên Chợ & Gắn video (Lưu cả storeId và sellerId)
class ProductModel {
  final String id;
  final String? storeId; // ID gian hàng
  final String sellerId; // ID tài khoản người bán
  final String sellerName;
  final String sellerPhone;
  final String name;
  final String description;
  final List<String> images;
  final String category;
  final List<ProductVariantModel> variants;
  final bool requiresVariantReconciliation;
  final String unit;
  final bool isDecimalAllowed;
  final String saleType; // 'fixed_price' | 'quote_required'
  final int listedPrice;
  final int referencePrice;
  final num stock;
  final double minOrderQuantity;
  final double quantityStep;
  final String region;
  final List<String> fulfillmentTypes;
  final String deliveryScope;
  final String status; // 'active' | 'hidden'
  final String moderationStatus; // 'pending' | 'approved' | 'rejected'
  final String? rejectionReason;
  final int createdAt;
  final Map<String, dynamic>? provenance;

  ProductModel({
    required this.id,
    this.storeId,
    required this.sellerId,
    this.sellerName = '',
    this.sellerPhone = '',
    required this.name,
    required this.description,
    this.images = const [],
    required this.category,
    this.variants = const [],
    this.requiresVariantReconciliation = false,
    this.unit = 'kg',
    this.isDecimalAllowed = false,
    this.saleType = 'fixed_price',
    this.listedPrice = 0,
    this.referencePrice = 0,
    this.stock = 0,
    this.minOrderQuantity = 1.0,
    this.quantityStep = 1.0,
    required this.region,
    this.fulfillmentTypes = const ['pickup', 'agreed_delivery'],
    this.deliveryScope = 'Toàn quốc',
    this.status = 'active',
    this.moderationStatus = 'approved',
    this.rejectionReason,
    required this.createdAt,
    this.provenance,
  });

  factory ProductModel.fromMap(Map<String, dynamic> map, [String? docId]) {
    final rawVariants = map['variants'];
    final malformedVariants =
        rawVariants != null &&
        (rawVariants is! List ||
            rawVariants.any(
              (entry) =>
                  entry is! Map || entry.keys.any((key) => key is! String),
            ));
    final sellerIdVal =
        map['sellerId']?.toString() ??
        map['seller_id']?.toString() ??
        map['ownerId']?.toString() ??
        map['userId']?.toString() ??
        '';

    // Parse images array or legacy single image string
    List<String> parsedImages = [];
    final imagesVal = map['images'];
    if (imagesVal is List) {
      parsedImages = imagesVal
          .map((e) => e.toString())
          .where((e) => e.trim().isNotEmpty)
          .toList();
    } else if (imagesVal is String && imagesVal.trim().isNotEmpty) {
      parsedImages = [imagesVal.trim()];
    }
    final singleImage =
        map['imageUrl'] ??
        map['image'] ??
        map['photoUrl'] ??
        map['thumbnailUri'] ??
        map['thumbnail'];
    if (parsedImages.isEmpty &&
        singleImage != null &&
        singleImage.toString().trim().isNotEmpty) {
      parsedImages = [singleImage.toString().trim()];
    }

    return ProductModel(
      id: docId ?? map['id']?.toString() ?? '',
      storeId: map['storeId']?.toString() ?? map['store_id']?.toString(),
      sellerId: sellerIdVal,
      sellerName:
          map['sellerName']?.toString() ?? map['seller_name']?.toString() ?? '',
      sellerPhone:
          map['sellerPhone']?.toString() ??
          map['seller_phone']?.toString() ??
          '',
      name:
          map['name']?.toString() ??
          map['productName']?.toString() ??
          'Sản phẩm chưa đặt tên',
      description:
          map['description']?.toString() ?? map['desc']?.toString() ?? '',
      images: parsedImages,
      category:
          map['category']?.toString() ??
          map['categoryName']?.toString() ??
          'Nông sản',
      variants:
          (map['variants'] is List ? map['variants'] as List : null)
              ?.where((e) => e is Map && e.keys.every((key) => key is String))
              .map(
                (e) => ProductVariantModel.fromMap(
                  Map<String, dynamic>.from(e as Map),
                ),
              )
              .toList() ??
          const [],
      requiresVariantReconciliation: malformedVariants,
      unit: map['unit']?.toString() ?? 'kg',
      isDecimalAllowed:
          map['isDecimalAllowed'] == true || map['is_decimal_allowed'] == true,
      saleType:
          map['saleType']?.toString() ??
          map['sale_type']?.toString() ??
          'fixed_price',
      listedPrice: _productPrice(
        map['listedPrice'] ?? map['listed_price'] ?? map['price'],
      ),
      referencePrice: _productPrice(
        map['referencePrice'] ?? map['reference_price'] ?? map['price'],
      ),
      stock: dataNumber(map['stock']) ?? dataNumber(map['quantity']) ?? 0,
      minOrderQuantity:
          (dataNumber(map['minOrderQuantity'])?.toDouble() ?? 1.0) > 0
          ? dataNumber(map['minOrderQuantity'])?.toDouble() ?? 1.0
          : 1.0,
      quantityStep: (dataNumber(map['quantityStep'])?.toDouble() ?? 1.0) > 0
          ? dataNumber(map['quantityStep'])?.toDouble() ?? 1.0
          : 1.0,
      region:
          map['region']?.toString() ??
          map['province']?.toString() ??
          map['location']?.toString() ??
          '',
      fulfillmentTypes:
          (map['fulfillmentTypes'] is List
                  ? map['fulfillmentTypes'] as List
                  : null)
              ?.map((e) => e.toString())
              .toList() ??
          const ['pickup', 'agreed_delivery'],
      deliveryScope: map['deliveryScope']?.toString() ?? 'Toàn quốc',
      status: map['status']?.toString() ?? 'active',
      moderationStatus: map['moderationStatus']?.toString() ?? 'approved',
      rejectionReason: map['rejectionReason']?.toString(),
      createdAt: dataTimestamp(map['createdAt'] ?? map['created_at']),
      provenance: map['provenance'] is Map
          ? Map<String, dynamic>.from(map['provenance'] as Map)
          : null,
    );
  }

  Map<String, dynamic> toMap() => {
    'id': id,
    'storeId': storeId,
    'sellerId': sellerId,
    'searchPrefixes': TextUtils.searchPrefixes([name, category, region]),
    'sellerName': sellerName,
    'sellerPhone': sellerPhone,
    'name': name,
    'description': description,
    'images': images,
    'category': category,
    'variants': variants.map((v) => v.toMap()).toList(),
    'unit': unit,
    'isDecimalAllowed': isDecimalAllowed,
    'saleType': saleType,
    'listedPrice': listedPrice,
    'referencePrice': referencePrice,
    'stock': stock,
    'minOrderQuantity': minOrderQuantity,
    'quantityStep': quantityStep,
    'region': region,
    'fulfillmentTypes': fulfillmentTypes,
    'deliveryScope': deliveryScope,
    'status': status,
    'moderationStatus': moderationStatus,
    'rejectionReason': rejectionReason,
    'createdAt': createdAt,
    if (provenance != null) 'provenance': provenance,
  };
}
