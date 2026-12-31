import 'package:firebase_auth/firebase_auth.dart';
import 'package:collection/collection.dart';
import '../../store/models/store_model.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import '../../../core/providers/firebase_providers.dart';
import '../../../core/services/cloudinary_media_service.dart';
import '../../../core/services/application_api.dart';
import '../../auth/providers/auth_provider.dart';
import '../../../core/utils/text_utils.dart';
import '../models/product_model.dart';

final productRepositoryProvider = Provider<ProductRepository>((ref) {
  return ProductRepository(
    firestore: ref.watch(firestoreProvider),
    cloudinaryService: ref.watch(cloudinaryMediaServiceProvider),
  );
});

final relatedProductsProvider = FutureProvider.autoDispose
    .family<List<ProductModel>, String>((ref, productId) async {
      if (ref.watch(currentUserProvider) == null) return [];
      final result = await ApplicationApi().get(
        '/v1/products/${Uri.encodeComponent(productId)}/related',
      );
      return (result['products'] as List)
          .map((p) => ProductModel.fromMap(Map<String, dynamic>.from(p as Map)))
          .toList();
    });

// autoDispose: mỗi chuỗi tìm kiếm là một tham số family; không tự hủy thì mỗi phím gõ
// để lại một listener Firestore sống mãi trên toàn bộ collection products.
final marketplaceProductsStreamProvider = StreamProvider.autoDispose
    .family<
      List<ProductModel>,
      ({String? category, String? region, String? saleType, String? query})
    >((ref, arg) {
      return ref
          .watch(productRepositoryProvider)
          .watchMarketplaceProducts(
            category: arg.category,
            region: arg.region,
            saleType: arg.saleType,
            searchQuery: arg.query,
          );
    });

// Overview metrics retain the complete existing stream; never count only the
// loaded product page. Server stock aggregation needs an undeployed index.
final sellerProductsStreamProvider = StreamProvider.autoDispose
    .family<List<ProductModel>, String>((ref, sellerId) {
      if (ref.watch(currentUserProvider)?.uid != sellerId) {
        return Stream.error(
          StateError('Không có quyền xem số liệu gian hàng.'),
        );
      }
      return ref.watch(productRepositoryProvider).watchSellerProducts(sellerId);
    });

final productDetailStreamProvider = StreamProvider.autoDispose
    .family<ProductModel?, String>((ref, productId) {
      return ref.watch(productRepositoryProvider).watchProductDetail(productId);
    });

class ProductRepository {
  static const Map<String, List<String>> provinceDistricts = {
    'Lâm Đồng': [
      'Đà Lạt',
      'Bảo Lộc',
      'Đức Trọng',
      'Đơn Dương',
      'Di Linh',
      'Lạc Dương',
      'Lâm Hà',
      'Bảo Lâm',
      'Đạ Huoai',
      'Đạ Tẻh',
      'Cát Tiên',
    ],
    'Đắk Lắk': [
      'Buôn Ma Thuột',
      'Buôn Hồ',
      'Krông Pắc',
      'Cư M\'gar',
      'Ea Kar',
      'Krông Năng',
      'Krông Búk',
    ],
    'Gia Lai': ['Pleiku', 'An Khê', 'Ayun Pa', 'Chư Sê', 'Đak Đoa', 'Ia Grai'],
    'Đồng Nai': [
      'Biên Hòa',
      'Long Khánh',
      'Long Thành',
      'Nhơn Trạch',
      'Định Quán',
      'Xuân Lộc',
    ],
    'Cần Thơ': [
      'Ninh Kiều',
      'Cái Răng',
      'Bình Thủy',
      'Ô Môn',
      'Thốt Nốt',
      'Phong Điền',
    ],
    'TP.HCM': ['Củ Chi', 'Hóc Môn', 'Bình Chánh', 'Cần Giờ', 'Thủ Đức'],
  };

  /// [provinceDistricts] đã bỏ dấu, tính một lần (trước đây tính lại cho từng sản phẩm).
  static final Map<String, List<String>> _normalizedProvinceDistricts = {
    for (final entry in provinceDistricts.entries)
      TextUtils.removeDiacritics(entry.key): entry.value
          .map(TextUtils.removeDiacritics)
          .toList(),
  };

  /// Kiểm tra sản phẩm có khớp khu vực tìm kiếm / lọc (hỗ trợ cả cấp Tỉnh và cấp Huyện/Xã)
  static bool isRegionMatched(String productRegion, String queryRegion) {
    if (queryRegion.isEmpty || queryRegion == 'Tất cả') return true;
    final pNorm = TextUtils.removeDiacritics(productRegion);
    final qNorm = TextUtils.removeDiacritics(queryRegion);
    if (pNorm.contains(qNorm) || qNorm.contains(pNorm)) return true;

    for (final entry in _normalizedProvinceDistricts.entries) {
      final provNorm = entry.key;
      if (qNorm == provNorm || qNorm.contains(provNorm)) {
        for (final distNorm in entry.value) {
          if (pNorm.contains(distNorm) || distNorm.contains(pNorm)) {
            return true;
          }
        }
      }
    }
    return false;
  }

  final FirebaseFirestore _firestore;
  final CloudinaryMediaService _cloudinaryService;
  final String? Function() _currentUid;

  ProductRepository({
    required FirebaseFirestore firestore,
    CloudinaryMediaService? cloudinaryService,
    String? Function()? currentUid,
  }) : _firestore = firestore,
       _cloudinaryService = cloudinaryService ?? CloudinaryMediaService(),
       _currentUid =
           currentUid ?? (() => FirebaseAuth.instance.currentUser?.uid);

  /// Tải tệp hình ảnh sản phẩm lên Cloudinary (phân vùng vifarm/products/$sellerId)
  Future<String> uploadProductMedia({
    required String sellerId,
    required XFile file,
  }) async {
    if (sellerId.isEmpty) {
      throw Exception('Vui lòng đăng nhập trước khi tải ảnh sản phẩm.');
    }

    try {
      final downloadUrl = await _cloudinaryService.uploadImage(
        file: file,
        folder: 'vifarm/products/$sellerId',
      );
      if (downloadUrl.isEmpty) {
        throw Exception('Không nhận được liên kết hình ảnh hợp lệ.');
      }
      return downloadUrl;
    } catch (e) {
      debugPrint('[ProductStorage] Cloudinary Upload failed: $e');
      throw Exception('Không thể tải hình ảnh sản phẩm lên Cloudinary ($e).');
    }
  }

  /// Stream danh sách sản phẩm hiển thị trên Chợ
  Stream<List<ProductModel>> watchMarketplaceProducts({
    String? category,
    String? region,
    String? saleType,
    String? searchQuery,
  }) {
    Query<Map<String, dynamic>> query = _firestore
        .collection('products')
        .where('status', isEqualTo: 'active')
        .where('moderationStatus', isEqualTo: 'approved');
    if (category != null && category.isNotEmpty && category != 'Tất cả') {
      query = query.where('category', isEqualTo: category);
    }
    if (saleType != null && saleType.isNotEmpty && saleType != 'Tất cả') {
      query = query.where('saleType', isEqualTo: saleType);
    }
    return query.limit(200).snapshots().map((snapshot) {
      var list = snapshot.docs
          .map((doc) => ProductModel.fromMap(doc.data(), doc.id))
          .toList();

      if (category != null && category.isNotEmpty && category != 'Tất cả') {
        list = list.where((p) => p.category == category).toList();
      }
      if (region != null && region.isNotEmpty && region != 'Tất cả') {
        list = list.where((p) => isRegionMatched(p.region, region)).toList();
      }
      if (saleType != null && saleType.isNotEmpty && saleType != 'Tất cả') {
        list = list.where((p) => p.saleType == saleType).toList();
      }
      if (searchQuery != null && searchQuery.trim().isNotEmpty) {
        final q = searchQuery.trim().toLowerCase();
        final qNorm = TextUtils.removeDiacritics(q);
        list = list.where((p) {
          final name = p.name.toLowerCase();
          final desc = p.description.toLowerCase();
          final nameNorm = TextUtils.removeDiacritics(name);
          final descNorm = TextUtils.removeDiacritics(desc);
          return name.contains(q) ||
              desc.contains(q) ||
              nameNorm.contains(qNorm) ||
              descNorm.contains(qNorm) ||
              nameNorm.startsWith(qNorm);
        }).toList();
      }

      list.sort((a, b) => b.createdAt.compareTo(a.createdAt));
      return list;
    });
  }

  /// Complete owner-only overview input, independent from list pagination.
  Stream<List<ProductModel>> watchSellerProducts(String sellerId) {
    return _firestore
        .collection('products')
        .where('sellerId', isEqualTo: sellerId)
        .snapshots()
        .map(
          (snapshot) => snapshot.docs
              .map((doc) => ProductModel.fromMap(doc.data(), doc.id))
              .toList(),
        );
  }

  /// Stream chi tiết một sản phẩm.
  Stream<ProductModel?> watchProductDetail(String productId) {
    if (productId.isEmpty) return Stream.value(null);
    return _firestore.collection('products').doc(productId).snapshots().map((
      doc,
    ) {
      if (!doc.exists) return null;
      return ProductModel.fromMap(doc.data()!, doc.id);
    });
  }

  /// Lấy 1 sản phẩm dạng Future (dùng khi open bottom sheet khẩn cấp)
  Future<ProductModel?> getProductOnce(String productId) async {
    if (productId.isEmpty) return null;
    final doc = await _firestore.collection('products').doc(productId).get();
    if (!doc.exists) return null;
    return ProductModel.fromMap(doc.data()!, doc.id);
  }

  /// Tạo sản phẩm mới
  String newProductId() => _firestore.collection('products').doc().id;

  Future<String> saveProduct(
    ProductModel product, {
    ProductModel? expectedProduct,
    String? creationId,
  }) async {
    if (creationId != null &&
        (creationId.isEmpty ||
            creationId.contains('/') ||
            product.id.isNotEmpty ||
            expectedProduct != null)) {
      throw StateError('Yêu cầu tạo sản phẩm không hợp lệ.');
    }
    final uid = _currentUid();
    if (uid == null || uid != product.sellerId) {
      throw StateError('Không có quyền lưu sản phẩm này.');
    }
    if (product.requiresVariantReconciliation ||
        product.name.trim().isEmpty ||
        product.unit.trim().isEmpty ||
        product.category.trim().isEmpty ||
        product.stock < 0 ||
        !product.stock.isFinite ||
        !product.minOrderQuantity.isFinite ||
        product.minOrderQuantity <= 0 ||
        !product.quantityStep.isFinite ||
        product.quantityStep <= 0 ||
        !['fixed_price', 'quote_required'].contains(product.saleType)) {
      throw StateError('Thông tin sản phẩm không hợp lệ.');
    }
    final price = product.saleType == 'fixed_price'
        ? product.listedPrice
        : product.referencePrice;
    if (price <= 0) throw StateError('Giá phải lớn hơn 0.');
    for (final url in product.images) {
      final uri = Uri.tryParse(url);
      if (uri == null || uri.scheme != 'https' || uri.host.isEmpty) {
        throw StateError('Liên kết ảnh sản phẩm không hợp lệ.');
      }
    }
    if (product.variants.map((variant) => variant.variantId).toSet().length !=
            product.variants.length ||
        product.variants.any(
          (variant) =>
              variant.variantId.isEmpty ||
              variant.price <= 0 ||
              variant.stock < 0 ||
              !variant.stock.isFinite,
        )) {
      throw StateError('Quy cách sản phẩm không hợp lệ.');
    }
    final stores = await _firestore
        .collection('stores')
        .where('ownerId', isEqualTo: uid)
        .limit(2)
        .get(const GetOptions(source: Source.server));
    if (_currentUid() != uid) {
      throw StateError('Phiên đăng nhập đã thay đổi.');
    }
    if (stores.docs.length != 1) {
      throw StateError('Không xác định được gian hàng của bạn.');
    }
    final storeRef = stores.docs.single.reference;
    final docRef = product.id.isEmpty
        ? _firestore.collection('products').doc(creationId)
        : _firestore.collection('products').doc(product.id);
    await _firestore.runTransaction((tx) async {
      final existing = await tx.get(docRef);
      final storeDoc = await tx.get(storeRef);
      if (_currentUid() != uid) {
        throw StateError('Phiên đăng nhập đã thay đổi.');
      }
      if (!storeDoc.exists ||
          !StoreModel.fromMap(storeDoc.data()!, storeDoc.id).canSell ||
          StoreModel.fromMap(storeDoc.data()!, storeDoc.id).ownerId != uid) {
        throw StateError('Gian hàng chưa được duyệt hoặc đã ngừng hoạt động.');
      }
      if (existing.exists && existing.data()?['sellerId'] != uid) {
        throw StateError('Sản phẩm không thuộc quyền quản lý của bạn.');
      }
      if (existing.exists && creationId != null) {
        // A lost acknowledgement must not create another product or overwrite
        // later stock/moderation changes. Compare the exact creation intent.
        final desired = {
          ...product.toMap(),
          'id': docRef.id,
          'sellerId': uid,
          'storeId': storeRef.id,
          'moderationStatus': 'pending',
          'rejectionReason': null,
        };
        final actual = Map<String, dynamic>.from(existing.data()!);
        desired.remove('createdAt');
        actual.remove('createdAt');
        if (const DeepCollectionEquality().equals(desired, actual)) return;
        throw StateError(
          'Yêu cầu tạo trước đã có kết quả khác. Hãy mở lại danh sách sản phẩm để kiểm tra trước khi tạo thêm.',
        );
      }
      if (product.id.isNotEmpty && !existing.exists) {
        throw StateError('Sản phẩm đã bị xóa.');
      }
      if (existing.exists) {
        final live = ProductModel.fromMap(existing.data()!, existing.id);
        if (live.requiresVariantReconciliation) {
          throw StateError(
            'Dữ liệu biến thể gốc cần được kiểm tra; chưa thể ghi đè bằng form này.',
          );
        }
        // Compare the form's original snapshot inside the transaction. This
        // protects stock and later edits/moderation, including transaction retries.
        if (expectedProduct == null ||
            expectedProduct.id != live.id ||
            !const DeepCollectionEquality().equals(
              expectedProduct.toMap(),
              live.toMap(),
            )) {
          throw StateError(
            'Sản phẩm đã thay đổi. Vui lòng mở lại sản phẩm trước khi lưu.',
          );
        }
      }
      final data = product.toMap();
      data.addAll({
        'id': docRef.id,
        'sellerId': uid,
        'storeId': storeRef.id,
        'moderationStatus': 'pending',
        'rejectionReason': null,
        'createdAt': existing.exists
            ? existing.data()!['createdAt'] ?? product.createdAt
            : DateTime.now().millisecondsSinceEpoch,
      });
      tx.set(docRef, data, SetOptions(merge: true));
    });
    return docRef.id;
  }

  /// Đổi trạng thái ẩn/hiện sản phẩm
  Future<void> toggleProductStatus(
    String productId,
    String newStatus, {
    String? expectedStatus,
  }) async {
    if (!['active', 'hidden'].contains(newStatus)) {
      throw StateError('Trạng thái sản phẩm không hợp lệ.');
    }
    final uid = _currentUid();
    if (uid == null) throw StateError('Vui lòng đăng nhập.');
    final ref = _firestore.collection('products').doc(productId);
    await _firestore.runTransaction((tx) async {
      final doc = await tx.get(ref);
      if (_currentUid() != uid ||
          !doc.exists ||
          doc.data()?['sellerId'] != uid) {
        throw StateError('Không có quyền sửa sản phẩm.');
      }
      final currentStatus = doc.data()?['status'] as String? ?? 'active';
      if (expectedStatus != null && currentStatus != expectedStatus) {
        throw StateError(
          'Sản phẩm đã thay đổi. Hãy tải lại trước khi ẩn hoặc hiển thị.',
        );
      }
      if (currentStatus == newStatus) return;
      tx.update(ref, {'status': newStatus});
    });
  }
}
