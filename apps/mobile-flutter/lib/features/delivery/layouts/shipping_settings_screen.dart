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
      appBar: AppBar(title: const Text('Cài đặt vận chuyển')),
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
  @override
  void dispose() {
    for (final c in [
      ...fees.values,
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
            );
          })
          .toList();
      final config = ShippingConfiguration(
        methods: methods,
        provinces: provinces.text
            .split(',')
            .map((p) => p.trim())
            .where((p) => p.isNotEmpty)
            .toList(),
        pickupAddress: pickup.text.trim(),
        conditions: conditions.text.trim(),
        preparationTime: preparation.text.trim(),
        revision: DateTime.now().millisecondsSinceEpoch,
      );
      config.validate();
      setState(() => saving = true);
      await ref
          .read(deliveryRepositoryProvider)
          .saveShipping(widget.storeId, config);
      if (mounted)
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Đã lưu cấu hình vận chuyển.')),
        );
    } catch (error) {
      if (mounted)
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              error is StateError
                  ? error.message.toString()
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
            final initialMethods = config?.methods.isNotEmpty == true
                ? config!.methods
                : ShippingMethodModel.defaultMethods;
            for (final m in initialMethods) {
              enabled.add(m.id);
              fees[m.id]?.text = m.baseFee.toString();
            }
            provinces.text = config?.provinces.isNotEmpty == true
                ? config!.provinces.join(', ')
                : '*';
            pickup.text = config?.pickupAddress.isNotEmpty == true
                ? config!.pickupAddress
                : 'Địa chỉ nhà vườn';
            conditions.text = config?.conditions ?? '';
            preparation.text = config?.preparationTime.isNotEmpty == true
                ? config!.preparationTime
                : 'Trong ngày';
          }
          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              const Text(
                'Phương thức nội bộ / người bán cung cấp. Chưa tích hợp hãng vận chuyển bên ngoài. Chỉ bật các phương thức thực sự phục vụ.',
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
                  ],
                ),
              TextField(
                controller: provinces,
                enabled: !saving,
                decoration: const InputDecoration(
                  labelText:
                      'Tỉnh/thành phục vụ, cách nhau dấu phẩy (* = toàn quốc)',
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
                onPressed: saving ? null : save,
                child: Text(saving ? 'Đang lưu…' : 'Lưu cấu hình vận chuyển'),
              ),
            ],
          );
        },
      );
}
