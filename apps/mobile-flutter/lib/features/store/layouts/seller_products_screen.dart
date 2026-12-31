import '../../../core/media/cloudinary_image.dart';
import 'dart:async';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/theme/app_colors.dart';
import '../../auth/providers/auth_provider.dart';
import '../../products/repositories/product_repository.dart';
import '../../products/repositories/product_pager.dart';
import '../../products/models/product_model.dart';

/// Màn hình Quản Lý Sản Phẩm của Gian hàng (Seller Workspace)
class SellerProductsScreen extends ConsumerStatefulWidget {
  const SellerProductsScreen({super.key});

  @override
  ConsumerState<SellerProductsScreen> createState() =>
      _SellerProductsScreenState();
}

class _SellerProductsScreenState extends ConsumerState<SellerProductsScreen> {
  final _searchController = TextEditingController();
  Timer? _searchDebounce;
  String _query = '';
  String _filterStatus = 'Tất cả';
  final Set<String> _updating = {};

  Future<void> _toggle(ProductModel product, String ownerUid) async {
    if (_updating.contains(product.id) ||
        ref.read(currentUserProvider)?.uid != ownerUid)
      return;
    final repository = ref.read(productRepositoryProvider);
    setState(() => _updating.add(product.id));
    try {
      await repository.toggleProductStatus(
        product.id,
        product.status == 'active' ? 'hidden' : 'active',
        expectedStatus: product.status,
      );
    } catch (error) {
      if (!mounted || ref.read(currentUserProvider)?.uid != ownerUid) return;
      final message = error is StateError
          ? error.message.toString()
          : error is FirebaseException
          ? 'Chưa đổi được trạng thái sản phẩm (${error.code}). Hãy tải lại và thử lại.'
          : 'Chưa đổi được trạng thái sản phẩm. Hãy tải lại và thử lại.';
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(message)));
    } finally {
      if (mounted) setState(() => _updating.remove(product.id));
    }
  }

  @override
  void dispose() {
    _searchDebounce?.cancel();
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final currentUser = ref.watch(currentUserProvider);
    if (currentUser == null)
      return const Scaffold(body: Center(child: Text('Vui lòng đăng nhập!')));

    final pageProvider = productPagerProvider((
      seller: currentUser.uid,
      owner: true,
      status: _filterStatus,
      category: null,
      region: null,
      saleType: null,
      query: _query,
    ));
    final page = ref.watch(pageProvider);
    final pager = ref.read(pageProvider.notifier);
    final productsAsync = page.content;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Quản Lý Sản Phẩm'),
        actions: [
          IconButton(
            icon: const Icon(Icons.add),
            onPressed: () => context.push('/marketplace/products/create'),
          ),
        ],
      ),
      body: Column(
        children: [
          // Filter & Search Header
          Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              children: [
                TextField(
                  controller: _searchController,
                  decoration: const InputDecoration(
                    hintText: 'Tìm kiếm sản phẩm gian hàng...',
                    prefixIcon: Icon(Icons.search),
                  ),
                  onChanged: (value) {
                    _searchDebounce?.cancel();
                    _searchDebounce = Timer(
                      const Duration(milliseconds: 300),
                      () {
                        if (mounted) {
                          setState(() => _query = value.trim());
                        }
                      },
                    );
                  },
                ),
                const SizedBox(height: 8),

                Row(
                  children: ['Tất cả', 'active', 'hidden'].map((status) {
                    final isSelected = _filterStatus == status;
                    String label = 'Tất cả';
                    if (status == 'active') label = 'Đang bán';
                    if (status == 'hidden') label = 'Tạm ẩn';

                    return Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: ChoiceChip(
                        label: Text(label),
                        selected: isSelected,
                        selectedColor: AppColors.primary,
                        onSelected: (selected) {
                          if (selected) setState(() => _filterStatus = status);
                        },
                      ),
                    );
                  }).toList(),
                ),
              ],
            ),
          ),

          // Products List
          Expanded(
            child: productsAsync.when(
              data: (products) {
                final list = products;
                if (list.isEmpty) {
                  return Center(
                    child: Text(
                      page.hasMore
                          ? 'Chưa có kết quả trong các trang đã tải.'
                          : 'Không có sản phẩm nào.',
                    ),
                  );
                }

                return ListView.builder(
                  padding: const EdgeInsets.all(12),
                  itemCount: list.length,
                  itemBuilder: (context, index) {
                    final product = list[index];
                    return Card(
                      key: ValueKey('${currentUser.uid}:${product.id}'),
                      margin: const EdgeInsets.only(bottom: 10),
                      child: ListTile(
                        leading: Container(
                          width: 50,
                          height: 50,
                          decoration: BoxDecoration(
                            color: AppColors.primary.withAlpha(20),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: product.images.isNotEmpty
                              ? Image.network(
                                  cloudinaryImageDelivery(
                                    product.images.first,
                                    displayWidth: 50,
                                  ),
                                  fit: BoxFit.cover,
                                  cacheWidth: 160,
                                  errorBuilder: (context, error, stackTrace) =>
                                      const Icon(
                                        Icons.image_not_supported_outlined,
                                        color: Colors.grey,
                                      ),
                                )
                              : const Icon(
                                  Icons.grass,
                                  color: AppColors.primary,
                                ),
                        ),
                        title: Text(
                          product.name,
                          style: const TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 14,
                          ),
                        ),
                        subtitle: Text(
                          'Tồn: ${product.stock} ${product.unit} • ${product.saleType == "fixed_price" ? _formatVND(product.listedPrice) : "Báo giá tham khảo"}',
                          style: const TextStyle(fontSize: 12),
                        ),
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            IconButton(
                              tooltip: product.status == 'active'
                                  ? 'Ẩn sản phẩm ${product.name}'
                                  : 'Hiển thị sản phẩm ${product.name}',
                              icon: Icon(
                                product.status == 'active'
                                    ? Icons.visibility
                                    : Icons.visibility_off,
                                color: product.status == 'active'
                                    ? AppColors.primary
                                    : Colors.grey,
                              ),
                              onPressed: _updating.contains(product.id)
                                  ? null
                                  : () => _toggle(product, currentUser.uid),
                            ),
                            IconButton(
                              tooltip: 'Chỉnh sửa sản phẩm ${product.name}',
                              icon: const Icon(
                                Icons.edit_note,
                                color: AppColors.accentBrown,
                              ),
                              onPressed: _updating.contains(product.id)
                                  ? null
                                  : () {
                                      context.push(
                                        '/marketplace/products/edit/${product.id}',
                                      );
                                    },
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                );
              },
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (err, stack) => Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Text(
                      'Chưa tải được sản phẩm. Kiểm tra kết nối và thử lại.',
                    ),
                    TextButton(
                      onPressed: pager.refresh,
                      child: const Text('Thử lại'),
                    ),
                  ],
                ),
              ),
            ),
          ),
          ProductPageControls(page: page, pager: pager),
        ],
      ),
    );
  }

  String _formatVND(int price) {
    if (price <= 0) return '0đ';
    return '${price.toString().replaceAllMapped(RegExp(r'\B(?=(\d{3})+(?!\d))'), (m) => '.')}đ';
  }
}
