import '../../../core/router/detail_navigation.dart';
import 'dart:async';
import '../../../core/utils/commerce_money.dart';
import 'package:geolocator/geolocator.dart';
import '../../near_me/providers/location_provider.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/theme/app_colors.dart';
import '../../../shared/widgets/share_button.dart';
import '../../../shared/widgets/universal_share_bottom_sheet.dart';
import '../../products/repositories/product_pager.dart';
import '../repositories/store_repository.dart';
import '../../chat/services/open_seller_chat.dart';
import '../../../shared/widgets/safe_avatar.dart';
import '../../../shared/widgets/safe_image.dart';

/// Màn hình Gian Hàng Công Khai (Khách hàng truy cập xem gian hàng)
class PublicStoreScreen extends ConsumerStatefulWidget {
  final String storeId;

  const PublicStoreScreen({super.key, required this.storeId});

  @override
  ConsumerState<PublicStoreScreen> createState() => _PublicStoreScreenState();
}

class _PublicStoreScreenState extends ConsumerState<PublicStoreScreen> {
  final _search = TextEditingController();
  Timer? _debounce;
  String _query = '';
  String? _saleType;

  @override
  void didUpdateWidget(covariant PublicStoreScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.storeId != widget.storeId) {
      _debounce?.cancel();
      _search.clear();
      _query = '';
      _saleType = null;
    }
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final storeId = widget.storeId;
    final storeAsync = ref.watch(publicStoreStreamProvider(storeId));

    return storeAsync.when(
      data: (store) {
        if (store == null) {
          return Scaffold(
            appBar: DetailAppBar(title: const Text('Gian hàng')),
            body: const Center(
              child: Text('Gian hàng không tồn tại hoặc đã ngưng hoạt động!'),
            ),
          );
        }

        final pageProvider = productPagerProvider((
          seller: store.ownerId,
          owner: false,
          status: null,
          category: null,
          region: null,
          saleType: _saleType,
          query: _query,
        ));
        final page = ref.watch(pageProvider);
        final productsAsync = page.content;

        return Scaffold(
          appBar: DetailAppBar(
            leading: IconButton(
              icon: const Icon(Icons.arrow_back),
              onPressed: () {
                if (context.canPop()) {
                  context.pop();
                } else {
                  context.go('/marketplace');
                }
              },
            ),
            title: Text(store.storeName),
            actions: [ShareButton(content: ShareContentModel.fromStore(store))],
          ),
          body: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Header Banner & Avatar
                Stack(
                  clipBehavior: Clip.none,
                  children: [
                    Container(
                      height: 120,
                      width: double.infinity,
                      color: AppColors.primary.withAlpha(40),
                      child: store.coverUrl.isNotEmpty
                          ? SafeImage(
                              imageUrl: store.coverUrl,
                              fit: BoxFit.cover,
                            )
                          : const Icon(
                              Icons.storefront,
                              size: 48,
                              color: AppColors.primary,
                            ),
                    ),
                    Positioned(
                      left: 16,
                      bottom: -30,
                      child: SafeAvatar(
                        imageUrl: store.avatarUrl,
                        name: store.storeName,
                        radius: 36,
                        backgroundColor: AppColors.primary,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 36),

                // Store info
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              store.storeName,
                              style: const TextStyle(
                                fontSize: 20,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 3,
                            ),
                            decoration: BoxDecoration(
                              color: AppColors.success.withAlpha(30),
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: const Row(
                              children: [
                                Icon(
                                  Icons.verified,
                                  size: 14,
                                  color: AppColors.success,
                                ),
                                SizedBox(width: 4),
                                Text(
                                  'Đã xác minh',
                                  style: TextStyle(
                                    color: AppColors.success,
                                    fontSize: 11,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Builder(
                        builder: (context) {
                          final locState = ref.watch(nearMeLocationProvider);
                          String? distanceBadge;
                          if (store.latitude != null &&
                              store.longitude != null &&
                              store.latitude!.isFinite &&
                              store.longitude!.isFinite &&
                              store.latitude!.abs() <= 90 &&
                              store.longitude!.abs() <= 180) {
                            final distM = Geolocator.distanceBetween(
                              locState.latitude,
                              locState.longitude,
                              store.latitude!,
                              store.longitude!,
                            );
                            if (distM < 1000) {
                              distanceBadge = '${distM.round()} m';
                            } else {
                              distanceBadge =
                                  '${(distM / 1000).toStringAsFixed(1)} km';
                            }
                          }

                          return Row(
                            children: [
                              Expanded(
                                child: Text(
                                  'Khu vực: ${store.region} • Nhận hàng: ${store.address}',
                                  style: const TextStyle(
                                    color: Colors.grey,
                                    fontSize: 13,
                                  ),
                                ),
                              ),
                              if (distanceBadge != null)
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                    vertical: 3,
                                  ),
                                  decoration: BoxDecoration(
                                    color: AppColors.primary.withAlpha(20),
                                    borderRadius: BorderRadius.circular(6),
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      const Icon(
                                        Icons.near_me,
                                        size: 12,
                                        color: AppColors.primary,
                                      ),
                                      const SizedBox(width: 4),
                                      Text(
                                        locState.isGps
                                            ? 'Cách $distanceBadge'
                                            : 'Từ tâm ${locState.regionName}: $distanceBadge',
                                        style: const TextStyle(
                                          color: AppColors.primary,
                                          fontSize: 11,
                                          fontWeight: FontWeight.bold,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                            ],
                          );
                        },
                      ),
                      if (store.description.isNotEmpty) ...[
                        const SizedBox(height: 8),
                        Text(
                          store.description,
                          style: const TextStyle(fontSize: 13, height: 1.4),
                        ),
                      ],
                      const SizedBox(height: 12),

                      SizedBox(
                        width: double.infinity,
                        child: OutlinedButton.icon(
                          icon: const Icon(Icons.chat),
                          label: const Text('Nhắn Tin Cho Gian Hàng'),
                          onPressed: () => openSellerChat(
                            context,
                            ref,
                            ownerUid: store.ownerId,
                            storeName: store.storeName,
                            avatarUrl: store.avatarUrl,
                          ),
                        ),
                      ),
                      const SizedBox(height: 20),

                      const Text(
                        'Sản phẩm công khai',
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 16,
                          color: AppColors.primary,
                        ),
                      ),
                      const SizedBox(height: 10),

                      TextField(
                        controller: _search,
                        decoration: InputDecoration(
                          labelText: 'Tìm sản phẩm trong gian hàng',
                          prefixIcon: const Icon(Icons.search),
                          suffixIcon: IconButton(
                            tooltip: 'Xóa từ khóa',
                            icon: const Icon(Icons.clear),
                            onPressed: () {
                              _debounce?.cancel();
                              _search.clear();
                              setState(() => _query = '');
                            },
                          ),
                        ),
                        onChanged: (value) {
                          _debounce?.cancel();
                          _debounce = Timer(
                            const Duration(milliseconds: 300),
                            () {
                              if (mounted)
                                setState(() => _query = value.trim());
                            },
                          );
                        },
                      ),
                      DropdownButtonFormField<String>(
                        key: ValueKey(widget.storeId),
                        initialValue: _saleType ?? 'all',
                        decoration: const InputDecoration(
                          labelText: 'Hình thức bán',
                        ),
                        items: const [
                          DropdownMenuItem(
                            value: 'all',
                            child: Text('Tất cả hình thức'),
                          ),
                          DropdownMenuItem(
                            value: 'fixed_price',
                            child: Text('Giá niêm yết'),
                          ),
                          DropdownMenuItem(
                            value: 'quote_required',
                            child: Text('Cần báo giá'),
                          ),
                        ],
                        onChanged: (value) => setState(
                          () => _saleType = value == 'all' ? null : value,
                        ),
                      ),
                      const SizedBox(height: 12),

                      productsAsync.when(
                        data: (products) {
                          final publicProducts = products
                              .where(
                                (p) =>
                                    p.status == 'active' &&
                                    p.moderationStatus == 'approved',
                              )
                              .toList();
                          if (publicProducts.isEmpty) {
                            return Center(
                              child: Padding(
                                padding: EdgeInsets.all(24),
                                child: Text(
                                  page.hasMore
                                      ? 'Chưa có kết quả trong phần đã tải. Chọn Tải thêm để tiếp tục.'
                                      : 'Không có sản phẩm phù hợp.',
                                ),
                              ),
                            );
                          }

                          return GridView.builder(
                            shrinkWrap: true,
                            physics: const NeverScrollableScrollPhysics(),
                            gridDelegate:
                                const SliverGridDelegateWithFixedCrossAxisCount(
                                  crossAxisCount: 2,
                                  childAspectRatio: 0.75,
                                  crossAxisSpacing: 10,
                                  mainAxisSpacing: 10,
                                ),
                            itemCount: publicProducts.length,
                            itemBuilder: (context, index) {
                              final product = publicProducts[index];
                              return Card(
                                clipBehavior: Clip.antiAlias,
                                child: InkWell(
                                  onTap: () => context.push(
                                    '/marketplace/products/${product.id}',
                                  ),
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Expanded(
                                        child: Container(
                                          color: AppColors.primary.withAlpha(
                                            20,
                                          ),
                                          width: double.infinity,
                                          child: product.images.isNotEmpty
                                              ? SafeImage(
                                                  imageUrl:
                                                      product.images.first,
                                                  fit: BoxFit.cover,
                                                )
                                              : const Icon(
                                                  Icons.grass,
                                                  color: AppColors.primary,
                                                ),
                                        ),
                                      ),
                                      Padding(
                                        padding: const EdgeInsets.all(8),
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Text(
                                              product.name,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: const TextStyle(
                                                fontWeight: FontWeight.bold,
                                                fontSize: 12,
                                              ),
                                            ),
                                            Text(
                                              product.saleType == 'fixed_price'
                                                  ? '${formatVnd(product.listedPrice)} / ${product.unit}'
                                                  : 'Báo giá',
                                              style: const TextStyle(
                                                color: AppColors.primary,
                                                fontWeight: FontWeight.bold,
                                                fontSize: 12,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              );
                            },
                          );
                        },
                        loading: () =>
                            const Center(child: CircularProgressIndicator()),
                        error: (err, stack) => Text('Lỗi: $err'),
                      ),
                      ProductPageControls(
                        page: page,
                        pager: ref.read(pageProvider.notifier),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      },
      loading: () => Scaffold(
        appBar: _stateAppBar(context),
        body: const Center(child: CircularProgressIndicator()),
      ),
      error: (err, stack) => Scaffold(
        appBar: _stateAppBar(context),
        body: Center(
          child: TextButton(
            onPressed: () => ref.invalidate(publicStoreStreamProvider(storeId)),
            child: const Text('Không tải được gian hàng. Thử lại'),
          ),
        ),
      ),
    );
  }

  AppBar _stateAppBar(BuildContext context) => DetailAppBar(
    title: const Text('Gian hàng'),
    leading: BackButton(
      onPressed: () =>
          context.canPop() ? context.pop() : context.go('/marketplace'),
    ),
  );
}
