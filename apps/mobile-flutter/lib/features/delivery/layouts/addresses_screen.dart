import '../../../core/router/detail_navigation.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import '../../../core/router/auth_navigation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../auth/providers/auth_provider.dart';
import '../models/delivery_address_model.dart';
import '../repositories/delivery_repository.dart';

class AddressesScreen extends ConsumerWidget {
  final bool select;
  const AddressesScreen({super.key, this.select = false});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final user = ref.watch(currentUserProvider);
    return Scaffold(
      appBar: DetailAppBar(
        title: Text(select ? 'Chọn địa chỉ nhận hàng' : 'Địa chỉ nhận hàng'),
      ),
      floatingActionButton: user == null
          ? null
          : FloatingActionButton.extended(
              onPressed: () => context.push('/addresses/new'),
              icon: const Icon(Icons.add),
              label: const Text('Thêm địa chỉ'),
            ),
      body: user == null
          ? Center(
              child: TextButton(
                onPressed: () => requestAuthentication(context),
                child: const Text('Đăng nhập để xem sổ địa chỉ'),
              ),
            )
          : ref
                .watch(userAddressesStreamProvider(user.uid))
                .when(
                  loading: () =>
                      const Center(child: CircularProgressIndicator()),
                  error: (error, stack) => Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          error is FirebaseException &&
                                  error.code == 'permission-denied'
                              ? 'Không có quyền truy cập sổ địa chỉ. Vui lòng liên hệ quản trị viên.'
                              : 'Không tải được sổ địa chỉ. Kiểm tra kết nối rồi thử lại.',
                        ),
                        TextButton(
                          onPressed: () => ref.invalidate(
                            userAddressesStreamProvider(user.uid),
                          ),
                          child: const Text('Thử lại'),
                        ),
                      ],
                    ),
                  ),
                  data: (addresses) => addresses.isEmpty
                      ? const Center(
                          child: Text(
                            'Chưa có địa chỉ. Nhấn Thêm địa chỉ để bắt đầu.',
                          ),
                        )
                      : ListView(
                          padding: const EdgeInsets.only(bottom: 100),
                          children: addresses
                              .map(
                                (a) => Card(
                                  key: ValueKey('${user.uid}:${a.id}'),
                                  child: ListTile(
                                    title: Text(
                                      '${a.recipientName}${a.isDefault ? ' • Mặc định' : ''}',
                                    ),
                                    subtitle: Text(
                                      '${a.phone}\n${a.fullAddress}',
                                    ),
                                    onTap: select
                                        ? () => context.pop(a)
                                        : () => context.push(
                                            '/addresses/${a.id}/edit',
                                            extra: a,
                                          ),
                                    trailing: PopupMenuButton<String>(
                                      onSelected: (action) async {
                                        if (action == 'edit') {
                                          context.push(
                                            '/addresses/${a.id}/edit',
                                            extra: a,
                                          );
                                          return;
                                        }
                                        if (action == 'delete') {
                                          final confirmed =
                                              await showDialog<bool>(
                                                context: context,
                                                builder: (ctx) => AlertDialog(
                                                  title: const Text(
                                                    'Xóa địa chỉ?',
                                                  ),
                                                  actions: [
                                                    TextButton(
                                                      onPressed: () =>
                                                          Navigator.pop(
                                                            ctx,
                                                            false,
                                                          ),
                                                      child: const Text(
                                                        'Giữ lại',
                                                      ),
                                                    ),
                                                    TextButton(
                                                      onPressed: () =>
                                                          Navigator.pop(
                                                            ctx,
                                                            true,
                                                          ),
                                                      child: const Text('Xóa'),
                                                    ),
                                                  ],
                                                ),
                                              );
                                          if (confirmed != true) return;
                                        }
                                        try {
                                          final repo = ref.read(
                                            deliveryRepositoryProvider,
                                          );
                                          if (action == 'delete') {
                                            await repo.deleteAddress(
                                              user.uid,
                                              a.id,
                                            );
                                          } else {
                                            await repo.setDefaultAddress(
                                              user.uid,
                                              a.id,
                                            );
                                          }
                                        } catch (_) {
                                          if (context.mounted)
                                            ScaffoldMessenger.of(
                                              context,
                                            ).showSnackBar(
                                              const SnackBar(
                                                content: Text(
                                                  'Chưa lưu được thay đổi địa chỉ. Vui lòng thử lại.',
                                                ),
                                              ),
                                            );
                                        }
                                      },
                                      itemBuilder: (_) => [
                                        const PopupMenuItem(
                                          value: 'edit',
                                          child: Text('Chỉnh sửa'),
                                        ),
                                        PopupMenuItem(
                                          value: 'default',
                                          enabled: !a.isDefault,
                                          child: const Text('Đặt mặc định'),
                                        ),
                                        const PopupMenuItem(
                                          value: 'delete',
                                          child: Text('Xóa'),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              )
                              .toList(),
                        ),
                ),
    );
  }
}

class AddressFormScreen extends ConsumerStatefulWidget {
  final DeliveryAddressModel? address;
  const AddressFormScreen({super.key, this.address});
  @override
  ConsumerState<AddressFormScreen> createState() => _AddressFormScreenState();
}

class AddressEditScreen extends ConsumerWidget {
  final String addressId;
  const AddressEditScreen({super.key, required this.addressId});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final uid = ref.watch(currentUserProvider)?.uid;
    if (uid == null)
      return Scaffold(
        appBar: DetailAppBar(title: const Text('Địa chỉ')),
        body: const Center(child: Text('Vui lòng đăng nhập.')),
      );
    return ref
        .watch(userAddressesStreamProvider(uid))
        .when(
          loading: () => Scaffold(
            appBar: DetailAppBar(title: const Text('Địa chỉ')),
            body: const Center(child: CircularProgressIndicator()),
          ),
          error: (_, _) => Scaffold(
            appBar: DetailAppBar(title: const Text('Địa chỉ')),
            body: Center(
              child: TextButton(
                onPressed: () =>
                    ref.invalidate(userAddressesStreamProvider(uid)),
                child: const Text('Không tải được địa chỉ. Thử lại'),
              ),
            ),
          ),
          data: (list) {
            final matching = list.where((a) => a.id == addressId).toList();
            if (matching.isEmpty)
              return Scaffold(
                appBar: DetailAppBar(title: const Text('Địa chỉ')),
                body: const Center(child: Text('Địa chỉ không còn tồn tại.')),
              );
            return AddressFormScreen(
              key: ValueKey('$uid:$addressId'),
              address: matching.single,
            );
          },
        );
  }
}

class _AddressFormScreenState extends ConsumerState<AddressFormScreen> {
  final _form = GlobalKey<FormState>();
  late final List<TextEditingController> fields;
  String? _openedForUid;
  DeliveryAddressModel? _originalAddress;
  bool _snapshotCaptured = false;
  bool isDefault = false;
  bool saving = false;
  @override
  void initState() {
    super.initState();
    _openedForUid = ref.read(currentUserProvider)?.uid;
    _originalAddress = widget.address;
    _snapshotCaptured = true;
    final a = widget.address;
    fields = [
      a?.recipientName,
      a?.phone,
      a?.province,
      a?.ward,
      a?.detailAddress,
      a?.district,
    ].map((s) => TextEditingController(text: s ?? '')).toList();
    isDefault = a?.isDefault ?? false;
  }

  @override
  void dispose() {
    for (final f in fields) {
      f.dispose();
    }
    super.dispose();
  }

  Future<void> save() async {
    if (saving || !_form.currentState!.validate()) return;
    final uid = ref.read(currentUserProvider)?.uid;
    if (!_snapshotCaptured ||
        uid == null ||
        uid != _openedForUid ||
        (_originalAddress != null && _originalAddress!.userId != uid)) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Phiên đăng nhập đã thay đổi. Hãy mở lại sổ địa chỉ.'),
        ),
      );
      return;
    }
    setState(() => saving = true);
    try {
      await ref
          .read(deliveryRepositoryProvider)
          .saveAddress(
            DeliveryAddressModel(
              id: _originalAddress?.id ?? '',
              userId: uid,
              recipientName: fields[0].text.trim(),
              phone: fields[1].text.trim(),
              province: fields[2].text.trim(),
              ward: fields[3].text.trim(),
              detailAddress: fields[4].text.trim(),
              district: fields[5].text.trim(),
              isDefault: isDefault,
              latitude: _originalAddress?.latitude,
              longitude: _originalAddress?.longitude,
              createdAt: _originalAddress?.createdAt ?? 0,
              updatedAt: 0,
            ),
            expectedAddress: _originalAddress,
          );
      if (mounted && ref.read(currentUserProvider)?.uid == uid) {
        if (context.canPop()) {
          context.pop();
        } else {
          context.go('/addresses');
        }
      }
    } catch (e) {
      if (mounted && ref.read(currentUserProvider)?.uid == uid) {
        final msg = e is StateError
            ? e.message
            : 'Chưa lưu được địa chỉ. Vui lòng kiểm tra lại thông tin.';
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(msg)));
      }
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: DetailAppBar(
      title: Text(
        widget.address == null ? 'Thêm địa chỉ' : 'Chỉnh sửa địa chỉ',
      ),
    ),
    body: Form(
      key: _form,
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          children: [
            const Text(
              'Nhập địa danh hiện hành. Quận/huyện cũ chỉ dùng bổ sung nếu cần; không bắt buộc.',
            ),
            for (int i = 0; i < fields.length; i++)
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: TextFormField(
                  controller: fields[i],
                  enabled: !saving,
                  keyboardType: i == 1
                      ? TextInputType.phone
                      : TextInputType.text,
                  decoration: InputDecoration(
                    labelText: const [
                      'Tên người nhận',
                      'Số điện thoại',
                      'Tỉnh / thành phố',
                      'Phường / xã',
                      'Địa chỉ chi tiết',
                      'Quận / huyện (không bắt buộc)',
                    ][i],
                  ),
                  validator: (v) => i == 5
                      ? null
                      : v == null || v.trim().isEmpty
                      ? 'Vui lòng nhập thông tin.'
                      : i == 1 &&
                            !RegExp(
                              r'^\+?[0-9]{9,15}$',
                            ).hasMatch(v.replaceAll(' ', ''))
                      ? 'Số điện thoại không hợp lệ.'
                      : null,
                ),
              ),
            SwitchListTile(
              title: const Text('Địa chỉ mặc định'),
              value: isDefault,
              onChanged: saving ? null : (v) => setState(() => isDefault = v),
            ),
            ElevatedButton(
              onPressed: saving ? null : save,
              child: Text(saving ? 'Đang lưu…' : 'Lưu địa chỉ'),
            ),
          ],
        ),
      ),
    ),
  );
}
