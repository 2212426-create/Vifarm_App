import '../../../core/router/detail_navigation.dart';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../auth/providers/auth_provider.dart';
import '../../cart/layouts/cart_screen.dart' show cartMoney, cartQuantity;
import '../../cart/models/cart_model.dart' show CartGroupModel;
import '../../cart/providers/cart_provider.dart';
import '../../delivery/models/delivery_address_model.dart';
import '../../delivery/repositories/delivery_repository.dart';
import '../../delivery/models/shipping_configuration.dart';
import '../repositories/order_repository.dart';
import '../../../core/services/application_api.dart';

class CheckoutScreen extends ConsumerStatefulWidget {
  const CheckoutScreen({super.key});
  @override
  ConsumerState<CheckoutScreen> createState() => _CheckoutScreenState();
}

class _CheckoutScreenState extends ConsumerState<CheckoutScreen> {
  String? addressId;
  final methods = <String, String>{};
  final notes = TextEditingController();
  bool submitting = false;
  String? _checkoutId;
  Map<String, dynamic>? _quote;
  String? _quoteSelection;
  void _invalidateQuote() {
    _quote = null;
    _quoteSelection = null;
  }

  String _selectionKey(
    List<CartGroupModel> groups,
    DeliveryAddressModel? address,
  ) => jsonEncode({
    'items': [
      for (final g in groups)
        for (final i in g.items) [i.productId, i.variantId, i.quantity],
    ],
    'methods': {for (final g in groups) g.sellerId: methods[g.sellerId]},
    'address': address?.toMap(),
    'shipping': {
      for (final g in groups)
        g.sellerId: ref
            .read(sellerShippingProvider(g.sellerId))
            .valueOrNull
            ?.toMap(),
    },
  });
  bool _hasQuote(String key) =>
      _quoteSelection == key &&
      (_quote?['expiresAtMs'] as num? ?? 0) >
          DateTime.now().millisecondsSinceEpoch;

  @override
  void dispose() {
    notes.dispose();
    super.dispose();
  }

  Future<void> _placeOrder({
    required String uid,
    required DeliveryAddressModel? address,
    required List<CartGroupModel> groups,
    required bool feesKnown,
  }) async {
    if (submitting) return;

    final pickupOnly =
        groups.isNotEmpty &&
        groups.every((g) => methods[g.sellerId] == 'farm_pickup');

    if (address == null && !pickupOnly) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Vui lòng chọn địa chỉ nhận hàng.')),
      );
      return;
    }

    if (groups.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Chưa có sản phẩm hợp lệ trong giỏ.')),
      );
      return;
    }

    for (final g in groups) {
      final method = methods[g.sellerId];
      if (method == null || method.isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Vui lòng chọn phương thức giao hàng cho cửa hàng "${g.sellerName}".',
            ),
          ),
        );
        return;
      }
    }

    if (!feesKnown) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Phí vận chuyển chưa được xác định hoàn toàn. Vui lòng kiểm tra lại.',
          ),
        ),
      );
      return;
    }

    setState(() => submitting = true);

    try {
      final profile = ref.read(currentUserProfileProvider).valueOrNull;
      final buyerName = profile?.fullname.isNotEmpty == true
          ? profile!.fullname
          : (profile?.username.isNotEmpty == true
                ? profile!.username
                : 'Người mua ViFarm');

      final contactPhone = address?.phone.isNotEmpty == true
          ? address!.phone
          : '';
      if (contactPhone.isEmpty)
        throw StateError(
          'Vui lòng lưu thông tin liên hệ thật trước khi đặt hàng.',
        );
      final deliveryAddress = address?.fullAddress.isNotEmpty == true
          ? address!.fullAddress
          : '';
      final deliveryAddressSnapshot = address?.toMap() ?? <String, dynamic>{};
      _checkoutId ??= ref.read(orderRepositoryProvider).newCheckoutId();

      final selection = _selectionKey(groups, address);
      if (!_hasQuote(selection)) {
        final quote = await ref
            .read(orderRepositoryProvider)
            .previewOrdersFromCart(
              checkoutId: _checkoutId!,
              contactPhone: contactPhone,
              deliveryAddress: deliveryAddress,
              deliveryAddressSnapshot: deliveryAddressSnapshot,
              cartGroups: groups,
              selectedShippingMethods: Map.of(methods),
            );
        if (mounted)
          setState(() {
            _quote = quote;
            _quoteSelection = selection;
          });
        return;
      }

      final orderIds = await ref
          .read(orderRepositoryProvider)
          .createOrdersFromCart(
            buyerId: uid,
            checkoutId: _checkoutId,
            checkoutQuoteId: _quote!['checkoutQuoteId'] as String,
            buyerName: buyerName,
            contactPhone: contactPhone,
            deliveryAddress: deliveryAddress,
            deliveryAddressSnapshot: deliveryAddressSnapshot,
            cartGroups: groups,
            selectedShippingMethods: methods,
            buyerNote: notes.text.trim(),
          );

      if (mounted) {
        ref.invalidate(cartProvider);
        ref.invalidate(userOrdersStreamProvider(uid));
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Đặt hàng thành công! Đã tạo ${orderIds.length} đơn hàng.',
            ),
          ),
        );
        context.go('/orders');
      }
    } catch (error) {
      if (mounted) {
        if (error is ApplicationApiException &&
            [
              'checkout-quote-expired',
              'checkout-quote-changed',
            ].contains(error.code)) {
          setState(_invalidateQuote);
          for (final group in groups) {
            ref.invalidate(sellerShippingProvider(group.sellerId));
          }
        }
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Không thể đặt hàng: ${error is StateError ? error.message : error.toString()}',
            ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final user = ref.watch(currentUserProvider);
    final addresses = user == null
        ? const AsyncValue<List<DeliveryAddressModel>>.data([])
        : ref.watch(userAddressesStreamProvider(user.uid));
    final list = addresses.valueOrNull ?? <DeliveryAddressModel>[];
    DeliveryAddressModel? address;
    for (final a in list) {
      if (a.id == addressId) address = a;
    }
    if (addressId == null && list.isNotEmpty) address = list.first;

    final selected = ref
        .watch(cartProvider)
        .where((i) => i.isSelected && i.canCheckout)
        .toList();
    final groups = groupCartItems(selected);
    final itemTotal = selected.fold<int>(0, (s, i) => s + i.totalPrice);
    final confirmedQuote = _hasQuote(_selectionKey(groups, address))
        ? _quote
        : null;
    final configurations = <String, AsyncValue<ShippingConfiguration?>>{
      for (final g in groups)
        g.sellerId: ref.watch(sellerShippingProvider(g.sellerId)),
    };
    int shippingTotal = 0;
    bool feesKnown = groups.isNotEmpty;
    for (final g in groups) {
      final config = configurations[g.sellerId]?.valueOrNull;
      final available = config == null
          ? []
          : config.available(address?.province);
      final chosen = available
          .where((m) => m.id == methods[g.sellerId])
          .toList();
      if (chosen.length != 1) {
        feesKnown = false;
      } else {
        shippingTotal += chosen.single.baseFee as int;
      }
    }

    return Scaffold(
      appBar: DetailAppBar(
        title: const Text('Xác nhận đặt hàng'),
        leading: BackButton(
          onPressed: () =>
              context.canPop() ? context.pop() : context.go('/cart'),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text(
            'Địa chỉ nhận hàng',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          addresses.when(
            loading: () => const LinearProgressIndicator(),
            error: (_, _) => Column(
              children: [
                const Text(
                  'Không tải được địa chỉ. Kiểm tra kết nối hoặc quyền truy cập.',
                ),
                TextButton(
                  onPressed: user == null
                      ? null
                      : () => ref.invalidate(
                          userAddressesStreamProvider(user.uid),
                        ),
                  child: const Text('Thử lại'),
                ),
              ],
            ),
            data: (_) => address == null
                ? const Text(
                    'Chưa chọn địa chỉ. Giao tận nơi yêu cầu địa chỉ hợp lệ.',
                  )
                : ListTile(
                    title: Text('${address.recipientName} • ${address.phone}'),
                    subtitle: Text(address.fullAddress),
                  ),
          ),
          OutlinedButton.icon(
            icon: const Icon(Icons.location_on_outlined),
            label: const Text('Thêm / thay đổi địa chỉ'),
            onPressed: submitting
                ? null
                : () async {
                    final chosen = await context.push<DeliveryAddressModel>(
                      '/addresses?select=true',
                    );
                    if (chosen != null && mounted) {
                      setState(() {
                        addressId = chosen.id;
                        methods.clear();
                        _invalidateQuote();
                      });
                    }
                  },
          ),
          if (groups.isEmpty)
            const Padding(
              padding: EdgeInsets.all(12),
              child: Text('Chưa có sản phẩm giá niêm yết hợp lệ được chọn.'),
            ),
          for (final g in groups)
            Card(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      g.sellerName,
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    for (final i in g.items)
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text(i.productName),
                        subtitle: Text(
                          '${i.variantName ?? ''} × ${cartQuantity(i.quantity)} ${i.unit}',
                        ),
                        trailing: Text(cartMoney(i.totalPrice)),
                      ),
                    configurations[g.sellerId]!.when(
                      loading: () => const LinearProgressIndicator(),
                      error: (error, _) => Column(
                        children: [
                          Text(
                            error is MissingShippingConfiguration
                                ? 'Cửa hàng chưa thiết lập phương thức và phí giao hàng. Vui lòng liên hệ người bán bổ sung cấu hình trước khi đặt hàng.'
                                : 'Không tải được cấu hình giao hàng của cửa hàng.',
                          ),
                          TextButton(
                            onPressed: () => ref.invalidate(
                              sellerShippingProvider(g.sellerId),
                            ),
                            child: const Text('Thử lại'),
                          ),
                        ],
                      ),
                      data: (config) {
                        if (config == null || config.methods.isEmpty) {
                          return const Text(
                            'Cửa hàng chưa cấu hình phương thức giao hàng. Chưa thể xác nhận đơn.',
                          );
                        }
                        final available = config.available(address?.province);
                        if (available.isEmpty) {
                          return Text(
                            address == null || address.province.trim().isEmpty
                                ? 'Chọn địa chỉ có tỉnh/thành để kiểm tra khu vực giao hàng.'
                                : 'Cửa hàng chưa cấu hình phương thức phục vụ ${address.province}. Hãy liên hệ người bán hoặc chọn địa chỉ khác. Không tự áp dụng phí ngoài khu vực.',
                          );
                        }
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              'Vận chuyển nội bộ / người bán cung cấp',
                            ),
                            Semantics(
                              identifier:
                                  'checkout-shipping-method-${g.sellerId}',
                              button: true,
                              child: DropdownButtonFormField<String>(
                                value:
                                    available.any(
                                      (m) => m.id == methods[g.sellerId],
                                    )
                                    ? methods[g.sellerId]
                                    : null,
                                isExpanded: true,
                                decoration: const InputDecoration(
                                  labelText: 'Chọn phương thức giao hàng',
                                ),
                                items: available
                                    .map(
                                      (m) => DropdownMenuItem(
                                        value: m.id,
                                        child: Text(
                                          '${m.name} • ${cartMoney(m.baseFee)}',
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                      ),
                                    )
                                    .toList(),
                                onChanged: submitting
                                    ? null
                                    : (v) {
                                        if (v == null) return;
                                        setState(() {
                                          methods[g.sellerId] = v;
                                          _invalidateQuote();
                                        });
                                      },
                              ),
                            ),
                            if (methods[g.sellerId] == 'farm_pickup')
                              Text('Nhận tại: ${config.pickupAddress}'),
                            if (config.preparationTime.isNotEmpty)
                              Text('Chuẩn bị: ${config.preparationTime}'),
                            if (config.conditions.isNotEmpty)
                              Text('Điều kiện: ${config.conditions}'),
                          ],
                        );
                      },
                    ),
                  ],
                ),
              ),
            ),
          TextField(
            controller: notes,
            maxLines: 2,
            decoration: const InputDecoration(
              labelText: 'Ghi chú cho người bán',
            ),
          ),
          const SizedBox(height: 16),
          const Text(
            'Thanh toán khi nhận hàng (COD); nhận tại cửa hàng: thanh toán khi nhận.',
          ),
          Text(
            'Tiền hàng: ${cartMoney((confirmedQuote?['itemTotal'] as num?)?.toInt() ?? itemTotal)}',
          ),
          Text(
            'Tổng phí vận chuyển: ${feesKnown ? cartMoney((confirmedQuote?['shippingFee'] as num?)?.toInt() ?? shippingTotal) : 'Chưa xác định — hãy chọn phương thức cho từng cửa hàng'}',
          ),
          Text(
            'Tổng thanh toán: ${feesKnown ? cartMoney((confirmedQuote?['grandTotal'] as num?)?.toInt() ?? itemTotal + shippingTotal) : 'Chưa xác định'}',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 16),
          Text(
            confirmedQuote == null
                ? 'Tổng tiền tạm tính. Kiểm tra giá và phí vận chuyển với ViFarm trước khi xác nhận.'
                : 'Tổng tiền đã được ViFarm xác nhận. Báo giá có hiệu lực 2 phút; hệ thống kiểm tra lại tồn kho khi đặt hàng.',
          ),
          if (_quote != null)
            TextButton(
              onPressed: submitting
                  ? null
                  : () {
                      setState(() => _quote = null);
                      for (final group in groups) {
                        ref.invalidate(sellerShippingProvider(group.sellerId));
                      }
                    },
              child: const Text('Cập nhật báo giá'),
            ),
          ElevatedButton(
            onPressed:
                (submitting || user == null || !feesKnown || groups.isEmpty)
                ? null
                : () => _placeOrder(
                    uid: user.uid,
                    address: address,
                    groups: groups,
                    feesKnown: feesKnown,
                  ),
            child: Text(
              submitting
                  ? 'Đang xử lý đơn hàng…'
                  : confirmedQuote == null
                  ? 'Kiểm tra tổng tiền'
                  : 'Đặt hàng (${cartMoney((confirmedQuote['grandTotal'] as num).toInt())})',
            ),
          ),
        ],
      ),
    );
  }
}
