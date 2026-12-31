import '../../../core/router/detail_navigation.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../auth/providers/auth_provider.dart';
import '../../store/repositories/store_repository.dart';
import '../models/shipping_configuration.dart';
import '../models/shipping_method_model.dart';
import '../repositories/delivery_repository.dart';

class ShippingSettingsScreen extends ConsumerWidget {
  const ShippingSettingsScreen({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final uid = ref.watch(currentUserProvider)?.uid;
    return Scaffold(
      appBar: DetailAppBar(title: const Text('Cài đặt vận chuyển')),
      body: uid == null
          ? const Center(child: Text('Vui lòng đăng nhập.'))
          : ref
                .watch(userStoreStreamProvider(uid))
                .when(
                  loading: () =>
                      const Center(child: CircularProgressIndicator()),
                  error: (_, _) => Center(
                    child: TextButton(
                      onPressed: () =>
                          ref.invalidate(userStoreStreamProvider(uid)),
                      child: const Text('Không tải được gian hàng. Thử lại'),
                    ),
                  ),
                  data: (store) => store == null || store.ownerId != uid
                      ? const Center(
                          child: Text(
                            'Bạn chưa có gian hàng thuộc quyền quản lý.',
                          ),
                        )
                      : _ShippingForm(
                          key: ValueKey(store.storeId),
                          storeId: store.storeId,
                        ),
                ),
    );
  }
}

class _ShippingForm extends ConsumerStatefulWidget {
  final String storeId;
  const _ShippingForm({super.key, required this.storeId});
  @override
  ConsumerState<_ShippingForm> createState() => _ShippingFormState();
}

class _ShippingFormState extends ConsumerState<_ShippingForm> {
  // Enable only after the API capability and V2 Rules have been deployed.
  static const methodScopesEnabled = bool.fromEnvironment(
    'ENABLE_METHOD_SHIPPING_V2',
  );
  bool useMethodScopes = false;
  final methodProvinces = {
    for (final m in ShippingMethodModel.defaultMethods)
      m.id: TextEditingController(),
  };
  final enabled = <String>{};
  final fees = {
    for (final m in ShippingMethodModel.defaultMethods)
      m.id: TextEditingController(),
  };
  final provinces = TextEditingController(),
      pickup = TextEditingController(),
      conditions = TextEditingController(),
      preparation = TextEditingController();
  bool initialized = false, saving = false;
  int loadedRevision = 0;
  @override
  void dispose() {
    for (final c in [
      ...fees.values,
      ...methodProvinces.values,
      provinces,
      pickup,
      conditions,
      preparation,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> save() async {
    if (saving) return;
    try {
      final methods = ShippingMethodModel.defaultMethods
          .where((m) => enabled.contains(m.id))
          .map((m) {
            final fee = int.tryParse(fees[m.id]!.text);
            if (fee == null || fee < 0)
              throw StateError('Nhập phí hợp lệ cho ${m.name}.');
            return ShippingMethodModel(
              id: m.id,
              name: m.name,
              description: 'Vận chuyển nội bộ / do người bán cung cấp',
              baseFee: fee,
              estimatedTime: '',
              provinces: useMethodScopes && m.id != 'farm_pickup'
                  ? methodProvinces[m.id]!.text
                        .split(',')
                        .map((p) => p.trim())
                        .where((p) => p.isNotEmpty)
                        .toList()
                  : null,
            );
          })
          .toList();
      final config = ShippingConfiguration(
        methods: methods,
        coverageVersion: useMethodScopes ? 2 : 1,
        provinces: useMethodScopes
            ? []
            : provinces.text
                  .split(',')
                  .map((p) => p.trim())
                  .where((p) => p.isNotEmpty)
                  .toList(),
        pickupAddress: pickup.text.trim(),
        conditions: conditions.text.trim(),
        preparationTime: preparation.text.trim(),
        revision: loadedRevision + 1,
      );
      config.validate();
      setState(() => saving = true);
      await ref
          .read(deliveryRepositoryProvider)
          .saveShipping(
            widget.storeId,
            config,
            expectedRevision: loadedRevision,
          );
      loadedRevision = config.revision;
      if (mounted) {
        final uid = ref.read(currentUserProvider)?.uid;
        if (uid != null) ref.invalidate(sellerShippingProvider(uid));
      }
      if (mounted)
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Đã lưu cấu hình vận chuyển.')),
        );
    } catch (error) {
      if (error is FirebaseException) {
        debugPrint('[SellerShipping] save code=${error.code}');
      }
      if (mounted)
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              error is StateError
                  ? error.message.toString()
                  : error is FirebaseException &&
                        error.code == 'permission-denied'
                  ? 'Quyền lưu cấu hình vận chuyển bị từ chối. Nội dung đã nhập vẫn được giữ. Vui lòng liên hệ hỗ trợ kiểm tra quyền gian hàng.'
                  : error is FirebaseException && error.code == 'unavailable'
                  ? 'Chưa kết nối được dịch vụ lưu cấu hình. Nội dung đã nhập vẫn được giữ; vui lòng thử lại.'
                  : 'Chưa lưu được cấu hình. Kiểm tra kết nối và quyền truy cập.',
            ),
          ),
        );
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  @override
  Widget build(BuildContext context) => ref
      .watch(shippingConfigurationProvider(widget.storeId))
      .when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (_, _) => Center(
          child: TextButton(
            onPressed: () =>
                ref.invalidate(shippingConfigurationProvider(widget.storeId)),
            child: const Text('Không tải được cấu hình. Thử lại'),
          ),
        ),
        data: (config) {
          if (!initialized) {
            initialized = true;
            loadedRevision = config?.revision ?? 0;
            useMethodScopes = config?.coverageVersion == 2;
            final initialMethods = config?.methods ?? <ShippingMethodModel>[];
            for (final m in initialMethods) {
              enabled.add(m.id);
              fees[m.id]?.text = m.baseFee.toString();
              methodProvinces[m.id]?.text = m.provinces?.join(', ') ?? '';
            }
            provinces.text = config?.provinces.join(', ') ?? '';
            pickup.text = config?.pickupAddress ?? '';
            conditions.text = config?.conditions ?? '';
            preparation.text = config?.preparationTime ?? '';
          }
          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              const Text(
                'Phương thức nội bộ / người bán cung cấp. Chưa tích hợp hãng vận chuyển bên ngoài. Chỉ bật các phương thức thực sự phục vụ.',
              ),
              if (methodScopesEnabled)
                SwitchListTile(
                  title: const Text('Phạm vi riêng cho từng phương thức'),
                  subtitle: const Text(
                    'Chỉ lưu sau khi backend và Rules hỗ trợ phiên bản 2. Tự nhập lại phạm vi để xác nhận; không tự mở rộng khu vực.',
                  ),
                  value: useMethodScopes,
                  onChanged: saving || config?.coverageVersion == 2
                      ? null
                      : (v) => setState(() => useMethodScopes = v),
                ),
              if (useMethodScopes && !methodScopesEnabled)
                const Text(
                  'Cấu hình phiên bản 2 đang được bảo vệ khỏi ghi đè. Cần bản chạy đã bật hỗ trợ phạm vi riêng để chỉnh sửa.',
                ),
              for (final m in ShippingMethodModel.defaultMethods)
                Column(
                  children: [
                    SwitchListTile(
                      title: Text(m.name),
                      value: enabled.contains(m.id),
                      onChanged: saving
                          ? null
                          : (v) => setState(
                              () =>
                                  v ? enabled.add(m.id) : enabled.remove(m.id),
                            ),
                    ),
                    if (enabled.contains(m.id))
                      TextField(
                        controller: fees[m.id],
                        enabled: !saving,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(
                          labelText:
                              'Phí mỗi đơn của gian hàng (VND; nhập 0 nếu miễn phí)',
                        ),
                      ),
                    if (useMethodScopes &&
                        enabled.contains(m.id) &&
                        m.id != 'farm_pickup')
                      TextField(
                        controller: methodProvinces[m.id],
                        enabled: !saving && methodScopesEnabled,
                        decoration: InputDecoration(
                          labelText: 'Khu vực của ${m.name}',
                          helperText: m.id == 'standard'
                              ? 'Tỉnh/thành cách nhau dấu phẩy; * = toàn quốc'
                              : 'Nhập các tỉnh/thành được phục vụ; không dùng *',
                        ),
                      ),
                  ],
                ),
              if (!useMethodScopes)
                TextField(
                  controller: provinces,
                  enabled: !saving,
                  decoration: const InputDecoration(
                    labelText:
                        'Khu vực CHUNG của tất cả phương thức (* = toàn quốc)',
                    helperText:
                        'Cấu hình cũ dùng chung phạm vi, kể cả giao nhanh và tự giao. Không nhập * nếu chỉ giao nội vùng.',
                    helperMaxLines: 3,
                  ),
                ),
              TextField(
                controller: pickup,
                enabled: !saving,
                decoration: const InputDecoration(
                  labelText: 'Địa chỉ nhận tại cửa hàng / nhà vườn',
                ),
              ),
              TextField(
                controller: preparation,
                enabled: !saving,
                decoration: const InputDecoration(
                  labelText: 'Thời gian chuẩn bị (do người bán cam kết)',
                ),
              ),
              TextField(
                controller: conditions,
                enabled: !saving,
                maxLines: 3,
                decoration: const InputDecoration(
                  labelText: 'Điều kiện giao hàng',
                ),
              ),
              const SizedBox(height: 16),
              ElevatedButton(
                onPressed: saving || (useMethodScopes && !methodScopesEnabled)
                    ? null
                    : save,
                child: Text(saving ? 'Đang lưu…' : 'Lưu cấu hình vận chuyển'),
              ),
            ],
          );
        },
      );
}
