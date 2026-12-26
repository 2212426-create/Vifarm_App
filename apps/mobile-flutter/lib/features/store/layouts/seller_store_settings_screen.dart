import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/theme/app_colors.dart';
import '../../auth/providers/auth_provider.dart';
import '../providers/app_mode_provider.dart';
import '../repositories/store_repository.dart';
import '../models/store_model.dart';

/// Màn hình Cài Đặt Gian Hàng & Nút Chuyển Về Chế Độ Mua Sắm
class SellerStoreSettingsScreen extends ConsumerWidget {
  const SellerStoreSettingsScreen({super.key});

  Future<void> _editPublicInfo(
    BuildContext context,
    WidgetRef ref,
    StoreModel store,
  ) async {
    final uid = ref.read(currentUserProvider)?.uid;
    if (uid == null || uid != store.ownerId) return;
    final initial = <String, String>{
      'storeName': store.storeName,
      'contactName': store.contactName,
      'phone': store.phone,
      'address': store.address,
      'region': store.region,
      'description': store.description,
    };
    final controls = initial.map(
      (key, value) => MapEntry(key, TextEditingController(text: value)),
    );
    final form = GlobalKey<FormState>();
    var saving = false;
    try {
      await showDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (dialogContext) => StatefulBuilder(
          builder: (dialogContext, update) => PopScope(
            canPop: !saving,
            child: AlertDialog(
              title: const Text('Chỉnh sửa thông tin công khai'),
              content: SizedBox(
                width: 480,
                child: SingleChildScrollView(
                  child: Form(
                    key: form,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        for (final entry in const {
                          'storeName': 'Tên gian hàng',
                          'contactName': 'Người liên hệ',
                          'phone': 'Số điện thoại',
                          'address': 'Địa chỉ',
                          'region': 'Tỉnh / Khu vực',
                          'description': 'Giới thiệu gian hàng',
                        }.entries)
                          TextFormField(
                            controller: controls[entry.key],
                            enabled: !saving,
                            maxLines: entry.key == 'description' ? 3 : 1,
                            decoration: InputDecoration(labelText: entry.value),
                            validator: (value) {
                              if (entry.key != 'description' &&
                                  (value?.trim().isEmpty ?? true))
                                return 'Vui lòng nhập ${entry.value.toLowerCase()}.';
                              if (entry.key == 'phone' &&
                                  !RegExp(
                                    r'^\+?[0-9]{9,15}$',
                                  ).hasMatch(value!.trim()))
                                return 'Số điện thoại không hợp lệ.';
                              return null;
                            },
                          ),
                      ],
                    ),
                  ),
                ),
              ),
              actions: [
                TextButton(
                  onPressed: saving ? null : () => Navigator.pop(dialogContext),
                  child: const Text('Hủy'),
                ),
                FilledButton(
                  onPressed: saving
                      ? null
                      : () async {
                          if (saving ||
                              form.currentState?.validate() != true ||
                              ref.read(currentUserProvider)?.uid != uid)
                            return;
                          final patch = <String, dynamic>{
                            for (final entry in controls.entries)
                              if (entry.value.text != initial[entry.key]) entry.key: entry.value.text.trim(),
                          };
                          if (patch.isEmpty) {
                            Navigator.pop(dialogContext);
                            return;
                          }
                          update(() => saving = true);
                          try {
                            await ref
                                .read(storeRepositoryProvider)
                                .updateStoreSettings(
                                  store.storeId,
                                  patch,
                                  expected: {
                                    for (final key in patch.keys)
                                      key: initial[key],
                                  },
                                );
                            if (dialogContext.mounted &&
                                ref.read(currentUserProvider)?.uid == uid)
                              Navigator.pop(dialogContext);
                          } catch (error) {
                            if (dialogContext.mounted &&
                                ref.read(currentUserProvider)?.uid == uid)
                              ScaffoldMessenger.of(dialogContext).showSnackBar(
                                SnackBar(
                                  content: Text(
                                    'Chưa lưu được thông tin gian hàng: $error',
                                  ),
                                ),
                              );
                          } finally {
                            if (dialogContext.mounted)
                              update(() => saving = false);
                          }
                        },
                  child: Text(saving ? 'Đang lưu…' : 'Lưu'),
                ),
              ],
            ),
          ),
        ),
      );
    } finally {
      for (final control in controls.values) {
        control.dispose();
      }
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final currentUser = ref.watch(currentUserProvider);
    if (currentUser == null) {
      return const Scaffold(body: Center(child: Text('Vui lòng đăng nhập!')));
    }

    final storeAsync = ref.watch(userStoreStreamProvider(currentUser.uid));

    return Scaffold(
      appBar: AppBar(title: const Text('Quản Lý Gian Hàng')),
      body: storeAsync.when(
        data: (store) {
          if (store == null) {
            return const Center(child: Text('Chưa khởi tạo gian hàng.'));
          }

          return SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Switch to Normal Mode Button Header
                Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: AppColors.primary.withAlpha(20),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: AppColors.primary.withAlpha(50)),
                  ),
                  child: Row(
                    children: [
                      const Icon(
                        Icons.shopping_bag_outlined,
                        color: AppColors.primary,
                        size: 28,
                      ),
                      const SizedBox(width: 12),
                      const Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Chế độ Bán Hàng',
                              style: TextStyle(
                                fontWeight: FontWeight.bold,
                                fontSize: 15,
                              ),
                            ),
                            Text(
                              'Đang quản lý gian hàng của bạn',
                              style: TextStyle(
                                fontSize: 12,
                                color: Colors.grey,
                              ),
                            ),
                          ],
                        ),
                      ),
                      ElevatedButton(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: AppColors.primary,
                          minimumSize: const Size(0, 48),
                        ),
                        onPressed: () async {
                          await ref
                              .read(appModeProvider.notifier)
                              .switchToNormalMode();
                          if (context.mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(
                                content: Text(
                                  'Đã chuyển sang chế độ Mua sắm thông thường!',
                                ),
                              ),
                            );
                            context.go('/home');
                          }
                        },
                        child: const Text(
                          'Sang Mua Sắm',
                          style: TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 20),

                // Public Storefront Preview Link
                Card(
                  child: ListTile(
                    leading: const Icon(
                      Icons.storefront,
                      color: AppColors.primary,
                    ),
                    title: const Text('Xem Trang Gian Hàng Công Khai'),
                    subtitle: const Text(
                      'Trang hiển thị sản phẩm và thông tin cho khách mua',
                    ),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () {
                      context.push('/store/${store.storeId}');
                    },
                  ),
                ),
                const SizedBox(height: 12),

                // Shipping Settings Link
                Card(
                  child: ListTile(
                    leading: const Icon(
                      Icons.local_shipping_outlined,
                      color: AppColors.primary,
                    ),
                    title: const Text('Cài đặt vận chuyển gian hàng'),
                    subtitle: const Text(
                      'Thiết lập phí, phạm vi giao hàng & nhận tại cửa hàng',
                    ),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () {
                      context.push('/seller/shipping');
                    },
                  ),
                ),
                const SizedBox(height: 16),

                // Store Details & Verification Card
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            const Text(
                              'Hồ sơ xác minh gian hàng',
                              style: TextStyle(
                                fontWeight: FontWeight.bold,
                                fontSize: 15,
                                color: AppColors.primary,
                              ),
                            ),
                            const Spacer(),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 3,
                              ),
                              decoration: BoxDecoration(
                                color: AppColors.success.withAlpha(30),
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: const Text(
                                'Đã xác minh',
                                style: TextStyle(
                                  color: AppColors.success,
                                  fontSize: 11,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const Divider(),
                        Text('Tên gian hàng: ${store.storeName}'),
                        if (store.status == 'approved' &&
                            [
                              'active',
                              'closed',
                            ].contains(store.operatingStatus))
                          TextButton.icon(
                            onPressed: () =>
                                _editPublicInfo(context, ref, store),
                            icon: const Icon(Icons.edit_outlined),
                            label: const Text('Chỉnh sửa thông tin công khai'),
                          ),
                        Text(
                          'Loại hình: ${store.storeType == "individual" ? "Cá nhân / Nhà vườn" : "Đơn vị kinh doanh"}',
                        ),
                        Text('Người liên hệ: ${store.contactName}'),
                        Text('Số điện thoại: ${store.phone}'),
                        Text('Địa chỉ: ${store.address}, ${store.region}'),
                        if (store.taxCode != null)
                          Text('Mã số thuế: ${store.taxCode}'),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 16),

                // Operating status toggle
                Card(
                  child: SwitchListTile(
                    title: const Text('Trạng thái hoạt động gian hàng'),
                    subtitle: Text(
                      store.operatingStatus == 'active'
                          ? 'Đang mở cửa kinh doanh'
                          : store.operatingStatus == 'closed'
                          ? 'Bạn đã tạm đóng cửa; có thể bật lại để nhận đơn'
                          : 'Gian hàng bị quản trị tạm ngưng; vui lòng liên hệ hỗ trợ',
                    ),
                    value: store.operatingStatus == 'active',
                    activeThumbColor: AppColors.primary,
                    onChanged: !store.canOwnerChangeOperatingStatus
                        ? null
                        : (val) async {
                            try {
                              final newStatus = val ? 'active' : 'closed';
                              await ref
                                  .read(storeRepositoryProvider)
                                  .updateStoreSettings(store.storeId, {
                                    'operatingStatus': newStatus,
                                  });
                            } catch (_) {
                              if (context.mounted) {
                                ScaffoldMessenger.of(context).showSnackBar(
                                  const SnackBar(
                                    content: Text(
                                      'Không cập nhật được trạng thái. Vui lòng liên hệ quản trị viên nếu gian hàng bị khóa.',
                                    ),
                                  ),
                                );
                              }
                            }
                          },
                  ),
                ),
              ],
            ),
          );
        },
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (err, stack) => Center(child: Text('Lỗi: $err')),
      ),
    );
  }
}
