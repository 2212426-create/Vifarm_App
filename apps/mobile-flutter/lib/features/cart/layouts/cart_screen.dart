import 'package:toptop_flutter/core/router/auth_navigation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../../shared/widgets/safe_image.dart';
import '../../auth/providers/auth_provider.dart';
import '../providers/cart_provider.dart';

String cartMoney(int price) =>
    '${price.toString().replaceAllMapped(RegExp(r'\B(?=(\d{3})+(?!\d))'), (m) => '.')}đ';
String cartQuantity(double value) => value == value.roundToDouble()
    ? value.toInt().toString()
    : value.toString();

class CartScreen extends ConsumerWidget {
  const CartScreen({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final user = ref.watch(currentUserProvider);
    final items = ref.watch(cartProvider);
    final groups = ref.watch(cartGroupsProvider);
    final status =
        ref.watch(cartStatusProvider).valueOrNull ??
        const CartStatus(loading: true);
    final selected = items
        .where((item) => item.isSelected && item.canCheckout)
        .toList();
    final total = selected.fold<int>(0, (sum, item) => sum + item.totalPrice);
    Future<void> change(Future<void> Function() action) async {
      try {
        await action();
      } catch (error) {
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                error is StateError
                    ? error.message.toString()
                    : 'Chưa lưu được thay đổi. Vui lòng thử lại.',
              ),
            ),
          );
        }
      }
    }

    Widget retry(String message) => Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(message),
            TextButton(
              onPressed: () => ref.read(cartProvider.notifier).reload(),
              child: const Text('Thử lại'),
            ),
          ],
        ),
      ),
    );
    return Scaffold(
      appBar: AppBar(
        title: Text('Giỏ hàng (${items.length})'),
        leading: BackButton(
          onPressed: () =>
              context.canPop() ? context.pop() : context.go('/marketplace'),
        ),
        actions: [
          IconButton(
            tooltip: 'Tải lại giỏ hàng',
            icon: const Icon(Icons.refresh),
            onPressed: status.loading || status.saving
                ? null
                : () => ref.read(cartProvider.notifier).reload(),
          ),
        ],
      ),
      body: SafeArea(
        top: false,
        child: user == null
            ? Center(
                child: TextButton(
                  onPressed: () => requestAuthentication(context),
                  child: const Text('Đăng nhập để xem giỏ hàng'),
                ),
              )
            : Column(
                children: [
                  if (status.loading || status.saving)
                    const LinearProgressIndicator(),
                  if (status.error != null && items.isNotEmpty)
                    MaterialBanner(
                      content: Text(status.error!),
                      actions: [
                        TextButton(
                          onPressed: () =>
                              ref.read(cartProvider.notifier).reload(),
                          child: const Text('Thử lại'),
                        ),
                      ],
                    ),
                  Expanded(
                    child: items.isEmpty
                        ? status.loading
                              ? const Center(child: CircularProgressIndicator())
                              : status.error != null
                              ? retry(status.error!)
                              : Center(
                                  child: Column(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      const Icon(
                                        Icons.shopping_cart_outlined,
                                        size: 64,
                                      ),
                                      const SizedBox(height: 16),
                                      const Text(
                                        'Giỏ hàng của bạn đang trống!',
                                      ),
                                      TextButton(
                                        onPressed: () => context.canPop()
                                            ? context.pop()
                                            : context.go('/marketplace'),
                                        child: const Text('Khám phá sản phẩm'),
                                      ),
                                    ],
                                  ),
                                )
                        : ListView.builder(
                            padding: const EdgeInsets.all(12),
                            itemCount: groups.length,
                            itemBuilder: (context, index) {
                              final group = groups[index];
                              return Card(
                                child: Padding(
                                  padding: const EdgeInsets.all(12),
                                  child: Column(
                                    children: [
                                      Row(
                                        children: [
                                          Checkbox(
                                            value:
                                                group.items.any(
                                                  (item) => item.canCheckout,
                                                ) &&
                                                group.items
                                                    .where(
                                                      (item) =>
                                                          item.canCheckout,
                                                    )
                                                    .every(
                                                      (item) => item.isSelected,
                                                    ),
                                            onChanged:
                                                status.saving || status.loading
                                                ? null
                                                : (value) => change(
                                                    () => ref
                                                        .read(
                                                          cartProvider.notifier,
                                                        )
                                                        .toggleGroupSelection(
                                                          group.sellerId,
                                                          value == true,
                                                        ),
                                                  ),
                                          ),
                                          const Icon(
                                            Icons.storefront,
                                            size: 20,
                                          ),
                                          const SizedBox(width: 8),
                                          Expanded(
                                            child: Text(
                                              group.sellerName,
                                              style: Theme.of(
                                                context,
                                              ).textTheme.titleSmall,
                                            ),
                                          ),
                                        ],
                                      ),
                                      const Divider(),
                                      for (final item in group.items)
                                        Padding(
                                          padding: const EdgeInsets.symmetric(
                                            vertical: 8,
                                          ),
                                          child: Column(
                                            children: [
                                              Row(
                                                crossAxisAlignment:
                                                    CrossAxisAlignment.start,
                                                children: [
                                                  Checkbox(
                                                    value:
                                                        item.isSelected &&
                                                        item.canCheckout,
                                                    onChanged:
                                                        status.saving ||
                                                            !item.canCheckout
                                                        ? null
                                                        : (_) => change(
                                                            () => ref
                                                                .read(
                                                                  cartProvider
                                                                      .notifier,
                                                                )
                                                                .toggleItemSelection(
                                                                  item.cartItemId,
                                                                ),
                                                          ),
                                                  ),
                                                  SafeImage(
                                                    imageUrl: item.productImage,
                                                    width: 60,
                                                    height: 70,
                                                    borderRadius:
                                                        BorderRadius.circular(
                                                          8,
                                                        ),
                                                  ),
                                                  const SizedBox(width: 8),
                                                  Expanded(
                                                    child: Column(
                                                      crossAxisAlignment:
                                                          CrossAxisAlignment
                                                              .start,
                                                      children: [
                                                        Text(
                                                          item
                                                                  .productName
                                                                  .isEmpty
                                                              ? 'Sản phẩm không hợp lệ'
                                                              : item.productName,
                                                          maxLines: 2,
                                                          overflow: TextOverflow
                                                              .ellipsis,
                                                        ),
                                                        if (item
                                                                .variantName
                                                                ?.isNotEmpty ==
                                                            true)
                                                          Text(
                                                            'Quy cách: ${item.variantName}',
                                                          ),
                                                        Text(
                                                          '${cartMoney(item.unitPrice)} / ${item.unit}',
                                                        ),
                                                        if (item.issue != null)
                                                          Text(
                                                            item.issue!,
                                                            style: TextStyle(
                                                              color: Theme.of(
                                                                context,
                                                              ).colorScheme.error,
                                                            ),
                                                          ),
                                                        if (!item.isValidated &&
                                                            item.issue == null)
                                                          const Text(
                                                            'Đang kiểm tra sản phẩm…',
                                                          ),
                                                      ],
                                                    ),
                                                  ),
                                                ],
                                              ),
                                              Row(
                                                children: [
                                                  const SizedBox(width: 44),
                                                  IconButton(
                                                    tooltip: 'Giảm số lượng',
                                                    icon: const Icon(
                                                      Icons.remove,
                                                    ),
                                                    onPressed:
                                                        status.saving ||
                                                            item.stock ==
                                                                null ||
                                                            item.quantity <=
                                                                item.minQuantity
                                                        ? null
                                                        : () => change(
                                                            () => ref
                                                                .read(
                                                                  cartProvider
                                                                      .notifier,
                                                                )
                                                                .adjustQuantity(
                                                                  item.cartItemId,
                                                                  -item
                                                                      .quantityStep,
                                                                ),
                                                          ),
                                                  ),
                                                  Expanded(
                                                    child: Text(
                                                      '${cartQuantity(item.quantity)} ${item.unit}',
                                                      maxLines: 1,
                                                      overflow:
                                                          TextOverflow.ellipsis,
                                                      textAlign:
                                                          TextAlign.center,
                                                    ),
                                                  ),
                                                  IconButton(
                                                    tooltip: 'Tăng số lượng',
                                                    icon: const Icon(Icons.add),
                                                    onPressed:
                                                        status.saving ||
                                                            item.stock ==
                                                                null ||
                                                            item.quantity +
                                                                    item.quantityStep >
                                                                item.stock!
                                                        ? null
                                                        : () => change(
                                                            () => ref
                                                                .read(
                                                                  cartProvider
                                                                      .notifier,
                                                                )
                                                                .adjustQuantity(
                                                                  item.cartItemId,
                                                                  item.quantityStep,
                                                                ),
                                                          ),
                                                  ),
                                                  IconButton(
                                                    tooltip: 'Xóa sản phẩm',
                                                    icon: Icon(
                                                      Icons.delete_outline,
                                                      color: Theme.of(
                                                        context,
                                                      ).colorScheme.error,
                                                    ),
                                                    onPressed: status.saving
                                                        ? null
                                                        : () => change(
                                                            () => ref
                                                                .read(
                                                                  cartProvider
                                                                      .notifier,
                                                                )
                                                                .removeItem(
                                                                  item.cartItemId,
                                                                ),
                                                          ),
                                                  ),
                                                ],
                                              ),
                                            ],
                                          ),
                                        ),
                                    ],
                                  ),
                                ),
                              );
                            },
                          ),
                  ),
                  if (items.isNotEmpty)
                    Container(
                      padding: const EdgeInsets.all(16),
                      color: Theme.of(context).colorScheme.surface,
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Text('Tổng tiền hàng'),
                                Text(
                                  cartMoney(total),
                                  style: Theme.of(
                                    context,
                                  ).textTheme.titleMedium,
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: ElevatedButton(
                              style: ElevatedButton.styleFrom(
                                minimumSize: const Size(0, 48),
                              ),
                              onPressed:
                                  selected.isEmpty ||
                                      status.loading ||
                                      status.saving
                                  ? null
                                  : () => context.push('/checkout'),
                              child: Text('Đặt hàng (${selected.length})'),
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
