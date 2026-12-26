import '../../../core/router/detail_navigation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';

import '../../../core/router/auth_navigation.dart';
import '../../../core/theme/app_colors.dart';
import '../../../shared/widgets/safe_image.dart';
import '../../auth/providers/auth_provider.dart';
import '../../store/repositories/store_repository.dart';
import '../models/product_model.dart';
import '../repositories/product_repository.dart';

/// Màn hình Đăng / Sửa Sản phẩm Nông Nghiệp (Tích hợp ImagePicker, BottomSheet Danh mục & Khu vực)
class EditProductScreen extends ConsumerStatefulWidget {
  final String? productId;

  const EditProductScreen({super.key, this.productId});

  @override
  ConsumerState<EditProductScreen> createState() => _EditProductScreenState();
}

class _EditProductScreenState extends ConsumerState<EditProductScreen> {
  final _formKey = GlobalKey<FormState>();

  final _nameController = TextEditingController();
  final _descriptionController = TextEditingController();
  final _originController = TextEditingController();
  final _qualityController = TextEditingController();
  final _priceController = TextEditingController();
  final _regionController = TextEditingController(text: 'Đà Lạt, Lâm Đồng');
  final _unitController = TextEditingController(text: 'kg');
  final _stockController = TextEditingController();
  final _minimumController = TextEditingController(text: '1');
  final _stepController = TextEditingController(text: '1');
  bool _decimalAllowed = false;
  final List<ProductVariantModel> _variants = [];
  String? _creationId;
  String? _formActorUid;
  bool _variantEditing = false;

  String _category = 'Nông sản';
  String _saleType = 'fixed_price';
  String _selectedProvince = 'Lâm Đồng';
  String _selectedDistrict = 'Đà Lạt';

  bool _isLoading = false;
  bool _isLoadingProduct = false;
  String? _productLoadError;
  String? _loadedForUid;
  ProductModel? _originalProduct;
  bool _isUploadingImage = false;
  bool _allowPop = false;

  bool get _hasUnsavedChanges {
    return _nameController.text.trim().isNotEmpty ||
        _descriptionController.text.trim().isNotEmpty ||
        _productImages.isNotEmpty ||
        _priceController.text.trim().isNotEmpty;
  }

  Future<bool> _handlePopScope() async {
    if (!_hasUnsavedChanges && !_isUploadingImage) return true;

    final result = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Rời khỏi trang?'),
        content: Text(
          _isUploadingImage
              ? 'Đang có hình ảnh đang được tải lên. Bạn có chắc muốn hủy?'
              : 'Thông tin sản phẩm chưa được lưu sẽ bị mất.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Ở lại'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: ElevatedButton.styleFrom(backgroundColor: Colors.red),
            child: const Text('Thoát'),
          ),
        ],
      ),
    );

    return result ?? false;
  }

  final List<String> _productImages = [];
  final ImagePicker _picker = ImagePicker();

  static const List<String> _categories = [
    'Nông sản',
    'Vật tư nông nghiệp',
    'Phân bón & Thuốc BVTV',
    'Cây giống & Hạt giống',
    'Thiết bị & Máy nông nghiệp',
  ];

  static const List<String> _provinces = [
    'Lâm Đồng',
    'Đắk Lắk',
    'Gia Lai',
    'Đồng Nai',
    'Cần Thơ',
    'TP.HCM',
  ];

  static const Map<String, List<String>> _provinceDistricts = {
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

  @override
  void initState() {
    super.initState();
    _formActorUid = ref.read(currentUserProvider)?.uid;
    if (widget.productId != null && widget.productId!.isNotEmpty) {
      _loadProductData();
    }
  }

  Future<void> _loadProductData() async {
    final actor = ref.read(currentUserProvider)?.uid;
    setState(() {
      _isLoadingProduct = true;
      _productLoadError = null;
    });
    try {
      final product = await ref
          .read(productRepositoryProvider)
          .getProductOnce(widget.productId!);
      if (!mounted) return;
      if (actor == null || ref.read(currentUserProvider)?.uid != actor) {
        throw StateError(
          'Phiên đăng nhập đã thay đổi. Vui lòng tải lại sản phẩm.',
        );
      }
      if (product == null) throw StateError('Sản phẩm không còn tồn tại.');
      if (product.sellerId != actor) {
        throw StateError('Bạn không có quyền sửa sản phẩm này.');
      }
      _originalProduct = product;
      _nameController.text = product.name;
      _descriptionController.text = product.description;
      final origin = product.provenance?['originDescription'];
      final quality = product.provenance?['qualityDescription'];
      _originController.text = origin is String ? origin : '';
      _qualityController.text = quality is String ? quality : '';
      _priceController.text = product.saleType == 'fixed_price'
          ? product.listedPrice.toString()
          : product.referencePrice.toString();
      _productImages.clear();
      _productImages.addAll(product.images);
      _regionController.text = product.region;
      _unitController.text = product.unit;
      _stockController.text = product.stock.toString();
      _minimumController.text = product.minOrderQuantity.toString();
      _stepController.text = product.quantityStep.toString();
      _decimalAllowed = product.isDecimalAllowed;
      _variants
        ..clear()
        ..addAll(product.variants);

      // Phân tích tỉnh / huyện nếu có
      for (final prov in _provinces) {
        if (product.region.contains(prov)) {
          _selectedProvince = prov;
          final districts = _provinceDistricts[prov] ?? [];
          for (final d in districts) {
            if (product.region.contains(d)) {
              _selectedDistrict = d;
              break;
            }
          }
          break;
        }
      }

      setState(() {
        _loadedForUid = actor;
        _category = product.category;
        _saleType = product.saleType;
      });
    } catch (error) {
      if (mounted) {
        setState(() {
          _productLoadError = error is StateError
              ? error.message
              : 'Không tải được sản phẩm. Kiểm tra kết nối rồi thử lại.';
        });
      }
    } finally {
      if (mounted) setState(() => _isLoadingProduct = false);
    }
  }

  Future<void> _pickProductImages() async {
    if (_isLoading || _isUploadingImage) return;
    final currentUser = ref.read(currentUserProvider);
    if (currentUser == null) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Vui lòng đăng nhập để tải ảnh sản phẩm!'),
          ),
        );
      }
      return;
    }

    setState(() => _isUploadingImage = true);
    int successCount = 0;
    final repository = ref.read(productRepositoryProvider);
    try {
      final selected = await _picker.pickMultiImage(imageQuality: 85);
      if (!mounted || ref.read(currentUserProvider)?.uid != currentUser.uid)
        return;
      for (final file in selected) {
        if (!mounted || ref.read(currentUserProvider)?.uid != currentUser.uid)
          break;
        final url = await repository.uploadProductMedia(
          sellerId: currentUser.uid,
          file: file,
        );
        if (mounted &&
            ref.read(currentUserProvider)?.uid == currentUser.uid &&
            url.isNotEmpty) {
          setState(() {
            _productImages.add(url);
          });
          successCount++;
        }
      }
      if (mounted &&
          ref.read(currentUserProvider)?.uid == currentUser.uid &&
          successCount > 0) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Đã tải lên $successCount hình ảnh sản phẩm!'),
          ),
        );
      }
    } catch (_) {
      if (mounted && ref.read(currentUserProvider)?.uid == currentUser.uid) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Chưa chọn hoặc tải được ảnh. Kiểm tra quyền truy cập và kết nối rồi thử lại.',
            ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _isUploadingImage = false);
    }
  }

  void _showCategoryPicker() {
    showModalBottomSheet(
      context: context,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) {
        final isDark = Theme.of(ctx).brightness == Brightness.dark;
        return SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 16),
                child: Text(
                  'Chọn Danh Mục Sản Phẩm',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                    color: isDark
                        ? AppColors.darkTextPrimary
                        : AppColors.lightTextPrimary,
                  ),
                ),
              ),
              const Divider(height: 1),
              ..._categories.map(
                (c) => ListTile(
                  title: Text(
                    c,
                    style: TextStyle(
                      fontWeight: _category == c
                          ? FontWeight.bold
                          : FontWeight.normal,
                      color: _category == c ? AppColors.primary : null,
                    ),
                  ),
                  trailing: _category == c
                      ? const Icon(Icons.check_circle, color: AppColors.primary)
                      : null,
                  onTap: () {
                    setState(() => _category = c);
                    Navigator.pop(ctx);
                  },
                ),
              ),
              const SizedBox(height: 12),
            ],
          ),
        );
      },
    );
  }

  String? _quantityError(String? value) {
    final number = double.tryParse(value?.trim() ?? '');
    if (number == null || !number.isFinite || number <= 0 || number > 1e9) {
      return 'Nhập số dương hợp lệ (tối đa 1 tỷ).';
    }
    if (!_decimalAllowed && number % 1 != 0) {
      return 'Bật số lượng lẻ hoặc nhập số nguyên.';
    }
    return null;
  }

  Future<void> _editVariant([int? index]) async {
    if (_variantEditing || _isLoading || _isUploadingImage) return;
    _variantEditing = true;
    final before = index == null ? null : _variants[index];
    final name = TextEditingController(text: before?.name ?? '');
    final price = TextEditingController(text: before?.price.toString() ?? '');
    final stock = TextEditingController(text: before?.stock.toString() ?? '');
    final key = GlobalKey<FormState>();
    final uid = ref.read(currentUserProvider)?.uid;
    try {
      final saved = await showDialog<bool>(
        context: context,
        builder: (dialog) => AlertDialog(
          scrollable: true,
          title: Text(before == null ? 'Thêm quy cách' : 'Sửa quy cách'),
          content: Form(
            key: key,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextFormField(
                  controller: name,
                  decoration: const InputDecoration(
                    labelText: 'Tên quy cách *',
                  ),
                  validator: (v) => v == null || v.trim().isEmpty
                      ? 'Nhập tên quy cách'
                      : null,
                ),
                TextFormField(
                  controller: price,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: 'Giá quy cách (đ) *',
                  ),
                  validator: (v) {
                    final n = int.tryParse(v?.trim() ?? '');
                    return n == null || n <= 0 || n > 9007199254740991
                        ? 'Nhập giá nguyên dương hợp lệ'
                        : null;
                  },
                ),
                TextFormField(
                  controller: stock,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: const InputDecoration(
                    labelText: 'Tồn kho quy cách *',
                  ),
                  validator: (v) {
                    final n = num.tryParse(v?.trim() ?? '');
                    return n == null || !n.isFinite || n < 0
                        ? 'Nhập tồn kho không âm'
                        : null;
                  },
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialog, false),
              child: const Text('Hủy'),
            ),
            FilledButton(
              onPressed: () {
                if (key.currentState!.validate()) Navigator.pop(dialog, true);
              },
              child: const Text('Áp dụng'),
            ),
          ],
        ),
      );
      if (!mounted ||
          saved != true ||
          ref.read(currentUserProvider)?.uid != uid)
        return;
      var id =
          before?.variantId ?? 'v_${DateTime.now().microsecondsSinceEpoch}';
      if (before == null) {
        while (_variants.any((v) => v.variantId == id)) {
          id += 'x';
        }
      }
      final variant = ProductVariantModel(
        variantId: id,
        name: name.text.trim(),
        price: int.parse(price.text.trim()),
        stock: num.parse(stock.text.trim()),
        weightKg: before?.weightKg,
        originalData: before?.originalData,
      );
      setState(() {
        if (index == null) {
          _variants.add(variant);
        } else {
          _variants[index] = variant;
        }
      });
    } finally {
      _variantEditing = false;
      // Wait until the dialog's closing animation no longer references fields.
      await Future<void>.delayed(const Duration(milliseconds: 300));
      name.dispose();
      price.dispose();
      stock.dispose();
    }
  }

  void _showProvincePicker() {
    showModalBottomSheet(
      context: context,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) {
        return SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 16),
                child: Text(
                  'Chọn Tỉnh / Khu Vực',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                ),
              ),
              const Divider(height: 1),
              ..._provinces.map(
                (p) => ListTile(
                  title: Text(
                    p,
                    style: TextStyle(
                      fontWeight: _selectedProvince == p
                          ? FontWeight.bold
                          : FontWeight.normal,
                      color: _selectedProvince == p ? AppColors.primary : null,
                    ),
                  ),
                  trailing: _selectedProvince == p
                      ? const Icon(Icons.check_circle, color: AppColors.primary)
                      : null,
                  onTap: () {
                    setState(() {
                      _selectedProvince = p;
                      final districts = _provinceDistricts[p] ?? [];
                      _selectedDistrict = districts.isNotEmpty
                          ? districts.first
                          : '';
                      _regionController.text =
                          '$_selectedDistrict, $_selectedProvince';
                    });
                    Navigator.pop(ctx);
                  },
                ),
              ),
              const SizedBox(height: 12),
            ],
          ),
        );
      },
    );
  }

  void _showDistrictPicker() {
    final districts = _provinceDistricts[_selectedProvince] ?? [];
    if (districts.isEmpty) return;

    showModalBottomSheet(
      context: context,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) {
        return SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 16),
                child: Text(
                  'Chọn Thành Phố / Thị Trấn ($_selectedProvince)',
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
              const Divider(height: 1),
              Expanded(
                child: ListView(
                  children: districts
                      .map(
                        (d) => ListTile(
                          title: Text(
                            d,
                            style: TextStyle(
                              fontWeight: _selectedDistrict == d
                                  ? FontWeight.bold
                                  : FontWeight.normal,
                              color: _selectedDistrict == d
                                  ? AppColors.primary
                                  : null,
                            ),
                          ),
                          trailing: _selectedDistrict == d
                              ? const Icon(
                                  Icons.check_circle,
                                  color: AppColors.primary,
                                )
                              : null,
                          onTap: () {
                            setState(() {
                              _selectedDistrict = d;
                              _regionController.text =
                                  '$_selectedDistrict, $_selectedProvince';
                            });
                            Navigator.pop(ctx);
                          },
                        ),
                      )
                      .toList(),
                ),
              ),
              const SizedBox(height: 12),
            ],
          ),
        );
      },
    );
  }

  @override
  void dispose() {
    _nameController.dispose();
    _descriptionController.dispose();
    _originController.dispose();
    _qualityController.dispose();
    _priceController.dispose();
    _regionController.dispose();
    _unitController.dispose();
    _stockController.dispose();
    _minimumController.dispose();
    _stepController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_isLoading ||
        _isUploadingImage ||
        _isLoadingProduct ||
        _productLoadError != null)
      return;
    if (widget.productId != null &&
        (_originalProduct == null ||
            _loadedForUid != ref.read(currentUserProvider)?.uid)) {
      return;
    }
    if (!_formKey.currentState!.validate()) return;

    final currentUser = ref.read(currentUserProvider);
    if (currentUser == null || currentUser.uid != _formActorUid) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Vui lòng đăng nhập để thao tác!')),
      );
      return;
    }

    if (currentUser.uid != _formActorUid) return;
    final userProfile = ref.read(currentUserProfileProvider).valueOrNull;
    final sellerName =
        userProfile?.username ?? currentUser.email?.split('@')[0] ?? '';

    setState(() => _isLoading = true);

    try {
      final priceVal = int.tryParse(_priceController.text.trim()) ?? 0;
      final stockVal = num.tryParse(_stockController.text.trim());
      if (stockVal == null || !stockVal.isFinite || stockVal < 0) {
        throw StateError('Tồn kho không hợp lệ.');
      }

      final product = ProductModel(
        id: widget.productId ?? '',
        sellerId: currentUser.uid,
        storeId: _originalProduct?.storeId,
        variants: List.of(_variants),
        isDecimalAllowed: _decimalAllowed,
        minOrderQuantity: double.parse(_minimumController.text.trim()),
        quantityStep: double.parse(_stepController.text.trim()),
        fulfillmentTypes:
            _originalProduct?.fulfillmentTypes ??
            const ['pickup', 'agreed_delivery'],
        deliveryScope: _originalProduct?.deliveryScope ?? 'Toàn quốc',
        sellerName: sellerName,
        sellerPhone: '',
        name: _nameController.text.trim(),
        description: _descriptionController.text.trim(),
        provenance:
            _originController.text.trim().isEmpty &&
                _qualityController.text.trim().isEmpty
            ? _originalProduct?.provenance
            : {
                'version': 1,
                'originDescription': _originController.text.trim(),
                'qualityDescription': _qualityController.text.trim(),
                'verificationStatus': 'self_declared',
              },
        images: _productImages,
        category: _category,
        unit: _unitController.text.trim(),
        saleType: _saleType,
        listedPrice: _saleType == 'fixed_price' ? priceVal : 0,
        referencePrice: _saleType == 'quote_required' ? priceVal : 0,
        stock: stockVal,
        region: _regionController.text.trim(),
        status: _originalProduct?.status ?? 'active',
        moderationStatus: 'pending',
        createdAt: DateTime.now().millisecondsSinceEpoch,
      );

      final newId = await ref
          .read(productRepositoryProvider)
          .saveProduct(
            product,
            expectedProduct: _originalProduct,
            creationId: widget.productId == null
                ? (_creationId ??= ref
                      .read(productRepositoryProvider)
                      .newProductId())
                : null,
          );

      if (mounted && ref.read(currentUserProvider)?.uid == currentUser.uid) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Đã lưu sản phẩm, chờ xét duyệt.')),
        );
        context.pushReplacement('/marketplace/products/$newId');
      }
    } catch (e) {
      if (mounted && ref.read(currentUserProvider)?.uid == currentUser.uid) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('Lỗi khi lưu sản phẩm: $e')));
      }
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Widget _loadProblem(String message, VoidCallback retry) {
    return Scaffold(
      appBar: DetailAppBar(
        title: Text(
          widget.productId != null ? 'Sửa Sản Phẩm' : 'Đăng Sản Phẩm Mới',
        ),
      ),
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(message, textAlign: TextAlign.center),
              const SizedBox(height: 16),
              ElevatedButton(onPressed: retry, child: const Text('Thử lại')),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final currentUser = ref.watch(currentUserProvider);
    if (_formActorUid != null && currentUser?.uid != _formActorUid) {
      return _loadProblem(
        'Phiên đăng nhập đã thay đổi. Hãy mở lại form sản phẩm.',
        () => context.go('/seller/products'),
      );
    }
    if (currentUser == null) {
      return Scaffold(
        appBar: DetailAppBar(title: const Text('Đăng Sản Phẩm Mới')),
        body: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.account_circle, size: 64, color: Colors.grey),
              const SizedBox(height: 16),
              const Text('Vui lòng đăng nhập để đăng sản phẩm.'),
              const SizedBox(height: 16),
              ElevatedButton(
                onPressed: () => requestAuthentication(context),
                child: const Text('Đăng nhập'),
              ),
            ],
          ),
        ),
      );
    }

    if (_isLoadingProduct) {
      return Scaffold(
        appBar: DetailAppBar(title: const Text('Sửa Sản Phẩm')),
        body: const Center(child: CircularProgressIndicator()),
      );
    }
    if (_productLoadError != null ||
        (widget.productId != null && _loadedForUid != currentUser.uid)) {
      return _loadProblem(
        _productLoadError ??
            'Phiên đăng nhập đã thay đổi. Vui lòng tải lại sản phẩm.',
        _loadProductData,
      );
    }

    final userStoreAsync = ref.watch(userStoreStreamProvider(currentUser.uid));
    final store = userStoreAsync.valueOrNull;

    if (userStoreAsync.hasError) {
      return _loadProblem(
        'Không tải được thông tin gian hàng.',
        () => ref.invalidate(userStoreStreamProvider(currentUser.uid)),
      );
    }

    if (userStoreAsync.isLoading) {
      return Scaffold(
        appBar: DetailAppBar(title: const Text('Đăng Sản Phẩm Mới')),
        body: const Center(child: CircularProgressIndicator()),
      );
    }

    if (store == null) {
      return Scaffold(
        appBar: DetailAppBar(title: const Text('Đăng Sản Phẩm Mới')),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(
                  Icons.storefront,
                  size: 64,
                  color: AppColors.primary,
                ),
                const SizedBox(height: 16),
                const Text(
                  'Bạn chưa đăng ký gian hàng',
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 8),
                const Text(
                  'Để đăng sản phẩm trên Chợ Nông Nghiệp, bạn cần đăng ký thông tin gian hàng.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: Colors.grey),
                ),
                const SizedBox(height: 20),
                ElevatedButton(
                  onPressed: () => context.push('/store/register'),
                  child: const Text('Đăng ký gian hàng ngay'),
                ),
              ],
            ),
          ),
        ),
      );
    }

    if (store.status == 'pending' || store.status == 'draft') {
      return Scaffold(
        appBar: DetailAppBar(title: const Text('Đăng Sản Phẩm Mới')),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(
                  Icons.hourglass_empty,
                  size: 64,
                  color: Colors.orange,
                ),
                const SizedBox(height: 16),
                const Text(
                  'Gian hàng đang chờ xét duyệt',
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 8),
                const Text(
                  'Hồ sơ gian hàng của bạn đang trong quá trình xét duyệt. Vui lòng quay lại sau.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: Colors.grey),
                ),
              ],
            ),
          ),
        ),
      );
    }

    if (!store.canSell) {
      return Scaffold(
        appBar: DetailAppBar(title: const Text('Đăng Sản Phẩm Mới')),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.block, size: 64, color: Colors.red),
                const SizedBox(height: 16),
                const Text(
                  'Gian hàng chưa đủ điều kiện bán hàng',
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 8),
                Text(
                  store.rejectionReason ??
                      'Gian hàng của bạn hiện đang bị tạm ngưng hoặc không hoạt động.',
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: Colors.grey),
                ),
              ],
            ),
          ),
        ),
      );
    }

    return PopScope(
      canPop: _allowPop,
      onPopInvokedWithResult: (didPop, result) async {
        if (didPop) return;
        final shouldPop = await _handlePopScope();
        if (shouldPop && context.mounted) {
          setState(() {
            _allowPop = true;
          });
          if (context.canPop()) {
            context.pop();
          } else {
            context.go(
              detailFallback(GoRouterState.of(context).uri.toString()),
            );
          }
        }
      },
      child: Scaffold(
        appBar: DetailAppBar(
          title: Text(
            widget.productId != null ? 'Sửa Sản Phẩm' : 'Đăng Sản Phẩm Mới',
          ),
        ),
        body: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: Form(
            key: _formKey,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Product Image Picker Row
                const Text(
                  'Hình ảnh sản phẩm (không bắt buộc)',
                  style: TextStyle(fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 8),

                SizedBox(
                  height: 90,
                  child: ListView(
                    scrollDirection: Axis.horizontal,
                    children: [
                      InkWell(
                        onTap: _isUploadingImage || _isLoading
                            ? null
                            : _pickProductImages,
                        borderRadius: BorderRadius.circular(8),
                        child: Container(
                          width: 90,
                          decoration: BoxDecoration(
                            color: AppColors.primary.withAlpha(20),
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(
                              color: AppColors.primary,
                              width: 1,
                            ),
                          ),
                          child: _isUploadingImage
                              ? const Center(child: CircularProgressIndicator())
                              : const Column(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    Icon(
                                      Icons.add_a_photo,
                                      color: AppColors.primary,
                                    ),
                                    SizedBox(height: 4),
                                    Text(
                                      'Thêm ảnh',
                                      style: TextStyle(
                                        fontSize: 10,
                                        color: AppColors.primary,
                                        fontWeight: FontWeight.bold,
                                      ),
                                    ),
                                  ],
                                ),
                        ),
                      ),
                      const SizedBox(width: 8),

                      ..._productImages.asMap().entries.map((entry) {
                        final idx = entry.key;
                        final url = entry.value;

                        return Stack(
                          children: [
                            Container(
                              width: 90,
                              margin: const EdgeInsets.only(right: 8),
                              child: SafeImage(
                                imageUrl: url,
                                width: 90,
                                height: 90,
                                fit: BoxFit.cover,
                                borderRadius: BorderRadius.circular(8),
                              ),
                            ),
                            Positioned(
                              top: 2,
                              right: 10,
                              child: GestureDetector(
                                onTap: () {
                                  setState(() => _productImages.removeAt(idx));
                                },
                                child: Container(
                                  padding: const EdgeInsets.all(2),
                                  decoration: const BoxDecoration(
                                    color: Colors.red,
                                    shape: BoxShape.circle,
                                  ),
                                  child: const Icon(
                                    Icons.close,
                                    color: Colors.white,
                                    size: 14,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        );
                      }),
                    ],
                  ),
                ),
                const SizedBox(height: 16),

                TextFormField(
                  controller: _nameController,
                  decoration: const InputDecoration(
                    labelText: 'Tên sản phẩm nông nghiệp *',
                    hintText:
                        'VD: Sầu riêng Ri6 Hữu Cơ, Phân bón NPK 16-16-8...',
                  ),
                  validator: (val) => val == null || val.trim().isEmpty
                      ? 'Vui lòng nhập tên sản phẩm'
                      : null,
                ),
                const SizedBox(height: 12),

                // Category Picker Sheet (Không bị nhảy che khuất UI)
                InkWell(
                  onTap: _showCategoryPicker,
                  borderRadius: BorderRadius.circular(12),
                  child: InputDecorator(
                    decoration: const InputDecoration(
                      labelText: 'Danh mục sản phẩm *',
                      suffixIcon: Icon(Icons.arrow_drop_down),
                    ),
                    child: Text(
                      _category,
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 12),

                // SaleType
                const Text(
                  'Hình thức bán *',
                  style: TextStyle(fontWeight: FontWeight.bold),
                ),
                Row(
                  children: [
                    Expanded(
                      child: RadioListTile<String>(
                        title: const Text('Giá niêm yết'),
                        value: 'fixed_price',
                        groupValue: _saleType,
                        onChanged: (val) => setState(() => _saleType = val!),
                      ),
                    ),
                    Expanded(
                      child: RadioListTile<String>(
                        title: const Text('Báo giá'),
                        value: 'quote_required',
                        groupValue: _saleType,
                        onChanged: (val) => setState(() => _saleType = val!),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),

                Row(
                  children: [
                    Expanded(
                      flex: 2,
                      child: TextFormField(
                        controller: _priceController,
                        keyboardType: TextInputType.number,
                        decoration: InputDecoration(
                          labelText: _saleType == 'fixed_price'
                              ? 'Giá niêm yết (VND) *'
                              : 'Giá tham khảo (VND) *',
                          hintText: 'VD: 85000',
                        ),
                        validator: (val) => val == null || val.trim().isEmpty
                            ? 'Vui lòng nhập giá'
                            : null,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      flex: 1,
                      child: TextFormField(
                        controller: _unitController,
                        decoration: const InputDecoration(
                          labelText: 'Đơn vị *',
                          hintText: 'VD: kg, bao, chai',
                        ),
                        validator: (val) => val == null || val.trim().isEmpty
                            ? 'Nhập đơn vị'
                            : null,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),

                // Khu vực: Tỉnh & Thành phố / Huyện
                Row(
                  children: [
                    Expanded(
                      child: InkWell(
                        onTap: _showProvincePicker,
                        borderRadius: BorderRadius.circular(12),
                        child: InputDecorator(
                          decoration: const InputDecoration(
                            labelText: 'Tỉnh / Vùng *',
                            suffixIcon: Icon(Icons.arrow_drop_down),
                          ),
                          child: Text(
                            _selectedProvince,
                            style: const TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: InkWell(
                        onTap: _showDistrictPicker,
                        borderRadius: BorderRadius.circular(12),
                        child: InputDecorator(
                          decoration: const InputDecoration(
                            labelText: 'TP / Huyện *',
                            suffixIcon: Icon(Icons.arrow_drop_down),
                          ),
                          child: Text(
                            _selectedDistrict.isNotEmpty
                                ? _selectedDistrict
                                : 'Chọn huyện',
                            style: const TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),

                Row(
                  children: [
                    Expanded(
                      child: TextFormField(
                        controller: _stockController,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(
                          labelText: 'Số lượng tồn kho *',
                          hintText: 'VD: 500',
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: TextFormField(
                        controller: _regionController,
                        decoration: const InputDecoration(
                          labelText: 'Địa chỉ cụ thể *',
                          hintText: 'VD: Đà Lạt, Lâm Đồng',
                        ),
                        validator: (val) => val == null || val.trim().isEmpty
                            ? 'Nhập khu vực'
                            : null,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),

                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Cho phép số lượng lẻ'),
                  value: _decimalAllowed,
                  onChanged: _isLoading
                      ? null
                      : (v) => setState(() => _decimalAllowed = v),
                ),
                Row(
                  children: [
                    Expanded(
                      child: TextFormField(
                        controller: _minimumController,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        decoration: const InputDecoration(
                          labelText: 'Số lượng tối thiểu *',
                        ),
                        validator: _quantityError,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: TextFormField(
                        controller: _stepController,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        decoration: const InputDecoration(
                          labelText: 'Bước số lượng *',
                        ),
                        validator: _quantityError,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                const Text(
                  'Quy cách bán (không bắt buộc)',
                  style: TextStyle(fontWeight: FontWeight.bold),
                ),
                const Text(
                  'Nếu có quy cách, tồn kho tính riêng theo quy cách được chọn; tồn kho mặc định dùng khi không có quy cách.',
                ),
                for (var i = 0; i < _variants.length; i++)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(_variants[i].name),
                    subtitle: Text(
                      '${_variants[i].price}đ • Tồn: ${_variants[i].stock}',
                    ),
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        IconButton(
                          tooltip: 'Sửa quy cách',
                          onPressed: _isLoading ? null : () => _editVariant(i),
                          icon: const Icon(Icons.edit_outlined),
                        ),
                        IconButton(
                          tooltip: 'Bỏ quy cách',
                          onPressed: _isLoading
                              ? null
                              : () => setState(() => _variants.removeAt(i)),
                          icon: const Icon(Icons.remove_circle_outline),
                        ),
                      ],
                    ),
                  ),
                OutlinedButton.icon(
                  onPressed: _isLoading || _isUploadingImage
                      ? null
                      : () => _editVariant(),
                  icon: const Icon(Icons.add),
                  label: const Text('Thêm quy cách'),
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: _originController,
                  maxLength: 2000,
                  decoration: const InputDecoration(
                    labelText: 'Nguồn gốc (tự khai, không bắt buộc)',
                  ),
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: _qualityController,
                  maxLength: 2000,
                  decoration: const InputDecoration(
                    labelText: 'Chất lượng / phương pháp canh tác (tự khai)',
                  ),
                ),
                const Text(
                  'Thông tin tự khai không thay thế chứng nhận hoặc xác minh chất lượng.',
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: _descriptionController,
                  maxLines: 4,
                  decoration: const InputDecoration(
                    labelText: 'Mô tả chi tiết sản phẩm *',
                    hintText:
                        'Đặc điểm, xuất xứ, hướng dẫn sử dụng, bảo quản...',
                  ),
                  validator: (val) => val == null || val.trim().isEmpty
                      ? 'Vui lòng nhập mô tả'
                      : null,
                ),
                const SizedBox(height: 24),

                SizedBox(
                  width: double.infinity,
                  height: 50,
                  child: ElevatedButton(
                    onPressed: _isLoading || _isUploadingImage ? null : _submit,
                    child: _isLoading
                        ? const CircularProgressIndicator(color: Colors.white)
                        : Text(
                            widget.productId != null
                                ? 'Lưu Thay Đổi'
                                : 'Đăng Bán Sản Phẩm',
                          ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
