import '../../../core/media/cloudinary_image.dart';
import 'package:toptop_flutter/core/router/auth_navigation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/utils/commerce_quantity.dart';
import '../../auth/providers/auth_provider.dart';
import '../../cart/providers/cart_provider.dart';
import '../../quote_requests/repositories/quote_repository.dart';
import '../models/product_model.dart';
import '../repositories/product_repository.dart';

/// Modal Bottom Sheet hiển thị sản phẩm gắn trên Video Feed
/// Mở trực tiếp mà KHÔNG làm reset, dừng hay tái khởi tạo Video Player!
class ProductBottomSheet extends ConsumerStatefulWidget {
  final String productId;

  const ProductBottomSheet({super.key, required this.productId});

  static Future<void> show(BuildContext context, {required String productId}) {
    return showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (context) => ProductBottomSheet(productId: productId),
    );
  }

  static Future<void> showLinked(
    BuildContext context, {
    required List<String> productIds,
  }) async {
    final ids = productIds
        .map((id) => id.trim())
        .where((id) => id.isNotEmpty)
        .toSet()
        .toList();
    if (ids.isEmpty) return;
    var selected = ids.first;
    if (ids.length > 1) {
      final choice = await showDialog<String>(
        context: context,
        builder: (dialogContext) => SimpleDialog(
          title: const Text('Sản phẩm trong video'),
          children: [
            SizedBox(
              width: 360,
              height: MediaQuery.sizeOf(dialogContext).height * .45,
              child: ListView(
                children: [
                  for (final id in ids) _LinkedProductChoice(productId: id),
                ],
              ),
            ),
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('Đóng'),
            ),
          ],
        ),
      );
      if (choice == null) return;
      selected = choice;
    }
    if (context.mounted) await show(context, productId: selected);
  }

  @override
  ConsumerState<ProductBottomSheet> createState() => _ProductBottomSheetState();
}

class _LinkedProductChoice extends ConsumerWidget {
  final String productId;
  const _LinkedProductChoice({required this.productId});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final provider = productDetailStreamProvider(productId);
    return ref
        .watch(provider)
        .when(
          data: (product) {
            if (product == null ||
                product.status != 'active' ||
                product.moderationStatus != 'approved') {
              return const ListTile(
                enabled: false,
                title: Text('Sản phẩm không còn được bán công khai'),
              );
            }
            return ListTile(
              leading: const Icon(Icons.shopping_bag_outlined),
              title: Text(product.name),
              subtitle: Text(
                product.saleType == 'quote_required'
                    ? 'Yêu cầu báo giá'
                    : 'Xem quy cách và giá bán',
              ),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => Navigator.pop(context, productId),
            );
          },
          loading: () => const ListTile(title: Text('Đang tải sản phẩm…')),
          error: (_, _) => ListTile(
            title: const Text('Chưa thể tải sản phẩm'),
            trailing: TextButton(
              onPressed: () => ref.invalidate(provider),
              child: const Text('Thử lại'),
            ),
          ),
        );
  }
}

class _ProductBottomSheetState extends ConsumerState<ProductBottomSheet> {
  ProductVariantModel? _selectedVariant;
  double _quantity = 1.0;
  bool _initialized = false;
  bool _acting = false;

  @override
  Widget build(BuildContext context) {
    final currentUser = ref.watch(currentUserProvider);
    final productAsync = ref.watch(
      productDetailStreamProvider(widget.productId),
    );
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Container(
      decoration: BoxDecoration(
        color: isDark ? AppColors.darkSurface : AppColors.lightBg,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
      ),
      padding: const EdgeInsets.all(16),
      child: SafeArea(
        child: productAsync.when(
          data: (product) {
            if (product == null) {
              return const Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  SizedBox(height: 20),
                  Text('Sản phẩm đã bị xóa hoặc tạm ẩn!'),
                  SizedBox(height: 20),
                ],
              );
            }

            if (!_initialized) {
              _quantity = product.minOrderQuantity;
              _initialized = true;
            }
            final selectedId = _selectedVariant?.variantId;
            final index = product.variants.indexWhere(
              (variant) => variant.variantId == selectedId,
            );
            _selectedVariant = product.variants.isEmpty
                ? null
                : product.variants[index >= 0 ? index : 0];

            final isFixedPrice = product.saleType == 'fixed_price';
            final displayPrice = _selectedVariant != null
                ? _selectedVariant!.price
                : (isFixedPrice ? product.listedPrice : product.referencePrice);

            return Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Top handle & Close
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: isFixedPrice
                            ? AppColors.primary.withAlpha(40)
                            : AppColors.accentBrown.withAlpha(40),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        isFixedPrice ? 'Giá niêm yết' : 'Yêu cầu báo giá',
                        style: TextStyle(
                          color: isFixedPrice
                              ? AppColors.primary
                              : AppColors.accentBrown,
                          fontSize: 11,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                    IconButton(
                      icon: const Icon(Icons.close),
                      onPressed: () => Navigator.pop(context),
                    ),
                  ],
                ),

                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      width: 80,
                      height: 80,
                      decoration: BoxDecoration(
                        color: AppColors.primary.withAlpha(20),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: product.images.isNotEmpty
                          ? Image.network(
                              cloudinaryImageDelivery(
                                product.images.first,
                                displayWidth: 80,
                              ),
                              fit: BoxFit.cover,
                              errorBuilder: (context, error, stackTrace) =>
                                  const Icon(Icons.image, color: Colors.grey),
                            )
                          : const Icon(
                              Icons.grass,
                              color: AppColors.primary,
                              size: 36,
                            ),
                    ),
                    const SizedBox(width: 12),

                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            product.name,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: 15,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            _formatVND(displayPrice),
                            style: TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.bold,
                              color: isFixedPrice
                                  ? AppColors.primary
                                  : AppColors.accentBrown,
                            ),
                          ),
                          Text(
                            'Khu vực: ${product.region}',
                            style: const TextStyle(
                              fontSize: 12,
                              color: Colors.grey,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),

                // Variants if present
                if (product.variants.isNotEmpty) ...[
                  const Text(
                    'Chọn quy cách:',
                    style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                  ),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: product.variants.map((v) {
                      final isSelected =
                          _selectedVariant?.variantId == v.variantId;
                      return ChoiceChip(
                        label: Text('${v.name} (${_formatVND(v.price)})'),
                        selected: isSelected,
                        selectedColor: AppColors.primary,
                        labelStyle: TextStyle(
                          fontSize: 11,
                          color: isSelected
                              ? Colors.white
                              : (isDark ? Colors.white : Colors.black87),
                        ),
                        onSelected: (selected) {
                          if (selected) setState(() => _selectedVariant = v);
                        },
                      );
                    }).toList(),
                  ),
                  const SizedBox(height: 12),
                ],

                // Quantity & Buttons
                Row(
                  children: [
                    Container(
                      decoration: BoxDecoration(
                        border: Border.all(color: Colors.grey.shade400),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Row(
                        children: [
                          IconButton(
                            icon: const Icon(Icons.remove, size: 16),
                            onPressed: _quantity > product.minOrderQuantity
                                ? () => setState(
                                    () => _quantity -= product.quantityStep,
                                  )
                                : null,
                          ),
                          Text(
                            commerceQuantity(_quantity),
                            style: const TextStyle(fontWeight: FontWeight.bold),
                          ),
                          IconButton(
                            icon: const Icon(Icons.add, size: 16),
                            onPressed: () => setState(
                              () => _quantity += product.quantityStep,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),

                    Expanded(
                      child: ElevatedButton(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: isFixedPrice
                              ? AppColors.primary
                              : AppColors.accentBrown,
                        ),
                        onPressed: _acting
                            ? null
                            : () async {
                                if (_acting) return;
                                if (currentUser == null) {
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    const SnackBar(
                                      content: Text(
                                        'Vui lòng đăng nhập để thao tác!',
                                      ),
                                    ),
                                  );
                                  requestAuthentication(context);
                                  return;
                                }

                                final navigator = Navigator.of(context);
                                final messenger = ScaffoldMessenger.of(context);
                                final router = GoRouter.of(context);
                                setState(() => _acting = true);
                                try {
                                  if (isFixedPrice) {
                                    await ref
                                        .read(cartProvider.notifier)
                                        .addToCart(
                                          userId: currentUser.uid,
                                          product: product,
                                          variant: _selectedVariant,
                                          quantity: _quantity,
                                        );
                                    if (context.mounted &&
                                        ref.read(currentUserProvider)?.uid ==
                                            currentUser.uid) {
                                      navigator.pop();
                                      messenger.showSnackBar(
                                        SnackBar(
                                          content: Text(
                                            'Đã thêm ${product.name} vào giỏ!',
                                          ),
                                          action: SnackBarAction(
                                            label: 'Xem giỏ',
                                            textColor: Colors.yellow,
                                            onPressed: () =>
                                                router.push('/cart'),
                                          ),
                                        ),
                                      );
                                    }
                                  } else {
                                    await ref
                                        .read(quoteRepositoryProvider)
                                        .createQuoteRequest(
                                          buyerId: currentUser.uid,
                                          buyerName:
                                              currentUser.email?.split(
                                                '@',
                                              )[0] ??
                                              'Người mua',
                                          product: product,
                                          variant: _selectedVariant,
                                          quantity: _quantity,
                                        );
                                    if (context.mounted &&
                                        ref.read(currentUserProvider)?.uid ==
                                            currentUser.uid) {
                                      navigator.pop();
                                      messenger.showSnackBar(
                                        const SnackBar(
                                          content: Text(
                                            'Đã gửi yêu cầu báo giá!',
                                          ),
                                        ),
                                      );
                                      router.push(
                                        '/chat/${product.sellerId}?name=${Uri.encodeComponent(product.sellerName)}',
                                      );
                                    }
                                  }
                                } catch (_) {
                                  if (context.mounted) {
                                    messenger.showSnackBar(
                                      const SnackBar(
                                        content: Text(
                                          'Chưa thực hiện được. Vui lòng thử lại.',
                                        ),
                                      ),
                                    );
                                  }
                                } finally {
                                  if (mounted) setState(() => _acting = false);
                                }
                              },
                        child: Text(
                          isFixedPrice ? 'Thêm vào giỏ' : 'Báo Giá',
                          style: const TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            );
          },
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (err, stack) => Center(child: Text('Lỗi: $err')),
        ),
      ),
    );
  }

  String _formatVND(int price) {
    if (price <= 0) return 'Liên hệ';
    return '${price.toString().replaceAllMapped(RegExp(r'\B(?=(\d{3})+(?!\d))'), (m) => '.')}đ';
  }
}
