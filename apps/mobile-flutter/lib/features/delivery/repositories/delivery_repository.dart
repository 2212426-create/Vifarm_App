import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:collection/collection.dart';
import '../../../core/providers/firebase_providers.dart';
import '../../../core/services/application_api.dart';
import '../models/delivery_address_model.dart';
import '../../auth/providers/auth_provider.dart';
import '../models/shipping_configuration.dart';

class MissingShippingConfiguration extends StateError {
  MissingShippingConfiguration()
    : super('Gian hàng chưa cấu hình phương thức và phí giao hàng.');
}

final deliveryRepositoryProvider = Provider<DeliveryRepository>(
  (ref) => DeliveryRepository(firestore: ref.watch(firestoreProvider)),
);
final userAddressesStreamProvider = StreamProvider.autoDispose
    .family<List<DeliveryAddressModel>, String>((ref, uid) {
      final user = ref.watch(currentUserProvider);
      if (user == null || user.uid != uid)
        return Stream.error(StateError('Vui lòng đăng nhập đúng tài khoản.'));
      return ref.watch(deliveryRepositoryProvider).watchUserAddresses(uid);
    });
final shippingConfigurationProvider = StreamProvider.autoDispose
    .family<ShippingConfiguration?, String>(
      (ref, storeId) =>
          ref.watch(deliveryRepositoryProvider).watchShipping(storeId),
    );
final sellerShippingProvider = FutureProvider.autoDispose
    .family<ShippingConfiguration, String>(
      (ref, sellerId) =>
          ref.watch(deliveryRepositoryProvider).shippingForSeller(sellerId),
    );

class DeliveryRepository {
  final FirebaseFirestore _firestore;
  final String? Function() _uid;
  DeliveryRepository({
    required FirebaseFirestore firestore,
    String? Function()? currentUid,
  }) : _firestore = firestore,
       _uid = currentUid ?? (() => FirebaseAuth.instance.currentUser?.uid);
  void _owner(String uid) {
    if (uid.isEmpty || uid != _uid())
      throw StateError('Vui lòng đăng nhập đúng tài khoản.');
  }

  Stream<List<DeliveryAddressModel>> watchUserAddresses(String userId) {
    _owner(userId);
    return _firestore
        .collection('users')
        .doc(userId)
        .collection('addresses')
        .snapshots()
        .map((snap) {
          final list = snap.docs
              .map(
                (d) => DeliveryAddressModel.fromMap({
                  ...d.data(),
                  'userId': userId,
                }, d.id),
              )
              .toList();
          list.sort(
            (a, b) => a.isDefault != b.isDefault
                ? (a.isDefault ? -1 : 1)
                : b.createdAt.compareTo(a.createdAt),
          );
          return list;
        });
  }

  Future<String> saveAddress(
    DeliveryAddressModel address, {
    DeliveryAddressModel? expectedAddress,
  }) async {
    _owner(address.userId);
    if (address.recipientName.trim().isEmpty ||
        !RegExp(
          r'^\+?[0-9]{9,15}$',
        ).hasMatch(address.phone.replaceAll(' ', '')) ||
        address.province.trim().isEmpty ||
        address.ward.trim().isEmpty ||
        address.detailAddress.trim().isEmpty) {
      throw StateError(
        'Vui lòng nhập tên, số điện thoại, tỉnh/thành, phường/xã và địa chỉ chi tiết hợp lệ.',
      );
    }
    final owner = _firestore.collection('users').doc(address.userId);
    final addresses = owner.collection('addresses');
    final target = address.id.isEmpty
        ? addresses.doc()
        : addresses.doc(address.id);
    await _firestore.runTransaction((tx) async {
      final parent = await tx.get(owner);
      final previous = await tx.get(target);
      final defaultId = parent.data()?['defaultDeliveryAddressId'] as String?;
      final priorDefault =
          defaultId != null && defaultId.isNotEmpty && defaultId != target.id
          ? await tx.get(addresses.doc(defaultId))
          : null;
      _owner(address.userId);
      if (expectedAddress != null) {
        final live = previous.exists
            ? DeliveryAddressModel.fromMap({
                ...previous.data()!,
                'userId': address.userId,
              }, target.id)
            : null;
        if (expectedAddress.id != target.id ||
            expectedAddress.userId != address.userId ||
            live == null ||
            !const DeepCollectionEquality().equals(
              live.toMap(),
              expectedAddress.toMap(),
            )) {
          throw StateError(
            'Địa chỉ đã thay đổi hoặc bị xóa. Hãy mở lại trước khi lưu.',
          );
        }
      }
      if (previous.exists &&
          defaultId == target.id &&
          previous.data()?['isDefault'] == true &&
          address.isDefault &&
          const DeepCollectionEquality().equals(
            DeliveryAddressModel.fromMap({
              ...previous.data()!,
              'userId': address.userId,
            }, target.id).toMap(),
            address.toMap(),
          )) {
        return;
      }
      final now = DateTime.now().millisecondsSinceEpoch;

      final isFirstAddress = defaultId == null || defaultId.isEmpty;
      final effectiveDefault = address.isDefault || isFirstAddress;

      if (effectiveDefault) {
        if (defaultId != null &&
            defaultId.isNotEmpty &&
            defaultId != target.id &&
            priorDefault?.exists == true) {
          tx.set(addresses.doc(defaultId), {
            'isDefault': false,
            'updatedAt': now,
          }, SetOptions(merge: true));
        }
      }

      final addressMap = address.toMap();
      addressMap['isDefault'] = effectiveDefault;
      addressMap['phone'] = address.phone.replaceAll(' ', '');
      addressMap['id'] = target.id;
      addressMap['createdAt'] = previous.data()?['createdAt'] ?? now;
      addressMap['updatedAt'] = now;

      tx.set(target, addressMap, SetOptions(merge: true));
      final userPayload = <String, dynamic>{
        'addressBookUpdatedAt': now,
        if (effectiveDefault) 'defaultDeliveryAddressId': target.id,
        if (!effectiveDefault && defaultId == target.id)
          'defaultDeliveryAddressId': null,
      };
      if (!parent.exists) {
        userPayload['userId'] = address.userId;
        userPayload['role'] = 'user';
        userPayload['status'] = 'active';
        userPayload['createdAt'] = now;
      }
      tx.set(owner, userPayload, SetOptions(merge: true));
    });
    return target.id;
  }

  Future<void> setDefaultAddress(String uid, String id) async {
    _owner(uid);
    final owner = _firestore.collection('users').doc(uid);
    final addresses = owner.collection('addresses');
    final target = addresses.doc(id);
    await _firestore.runTransaction((tx) async {
      final parent = await tx.get(owner);
      final current = await tx.get(target);
      final previousId = parent.data()?['defaultDeliveryAddressId'] as String?;
      final previous =
          previousId != null && previousId.isNotEmpty && previousId != id
          ? await tx.get(addresses.doc(previousId))
          : null;
      _owner(uid);
      if (!parent.exists || !current.exists)
        throw StateError('Địa chỉ không còn tồn tại.');
      if (previousId == id && current.data()?['isDefault'] == true) return;
      final now = DateTime.now().millisecondsSinceEpoch;
      // A default switch changes flags only. Never normalize/rewrite the
      // legacy recipient, phone, coordinates or unknown address fields.
      if (previous?.exists == true) {
        tx.update(addresses.doc(previousId), {
          'isDefault': false,
          'updatedAt': now,
        });
      }
      tx.update(target, {'isDefault': true, 'updatedAt': now});
      tx.update(owner, {
        'defaultDeliveryAddressId': id,
        'addressBookUpdatedAt': now,
      });
    });
  }

  Future<void> deleteAddress(String uid, String id) async {
    _owner(uid);
    final parent = _firestore.collection('users').doc(uid);
    await _firestore.runTransaction((tx) async {
      final doc = await tx.get(parent);
      _owner(uid);
      tx.delete(parent.collection('addresses').doc(id));
      tx.set(parent, {
        'addressBookUpdatedAt': DateTime.now().millisecondsSinceEpoch,
        if (doc.data()?['defaultDeliveryAddressId'] == id)
          'defaultDeliveryAddressId': null,
      }, SetOptions(merge: true));
    });
  }

  Stream<ShippingConfiguration?> watchShipping(String storeId) => _firestore
      .collection('stores')
      .doc(storeId)
      .snapshots()
      .map(
        (d) => d.exists && d.data()?['shippingConfiguration'] is Map
            ? ShippingConfiguration.fromMap(
                Map<String, dynamic>.from(d.data()!['shippingConfiguration']),
              )
            : null,
      );
  Future<ShippingConfiguration> shippingForSeller(String sellerId) async {
    if (sellerId.isEmpty) throw StateError('Thiếu mã gian hàng.');
    final stores = await _firestore
        .collection('stores')
        .where('ownerId', isEqualTo: sellerId)
        .where('status', isEqualTo: 'approved')
        .limit(2)
        .get(const GetOptions(source: Source.server));
    if (stores.docs.length != 1)
      throw StateError('Gian hàng cần được đối soát.');
    final raw = stores.docs.single.data()['shippingConfiguration'];
    if (raw is! Map) throw MissingShippingConfiguration();
    return ShippingConfiguration.fromMap(Map<String, dynamic>.from(raw));
  }

  Future<void> saveShipping(
    String storeId,
    ShippingConfiguration config, {
    int? expectedRevision,
  }) async {
    config.validate();
    if (config.coverageVersion == 2 &&
        !const bool.fromEnvironment('ENABLE_METHOD_SHIPPING_V2')) {
      throw StateError(
        'Phạm vi riêng chưa được bật cho môi trường này. Cần triển khai backend và Rules đồng bộ trước khi lưu.',
      );
    }
    if (config.coverageVersion == 2) {
      final health = await ApplicationApi().get('/health');
      if ((health['capabilities'] as Map?)?['methodShippingScopes'] != true) {
        throw StateError(
          'Backend hiện tại chưa hỗ trợ phạm vi riêng. Chưa thay đổi cấu hình gian hàng.',
        );
      }
    }
    final ref = _firestore.collection('stores').doc(storeId);
    await _firestore.runTransaction((tx) async {
      final doc = await tx.get(ref);
      _owner(doc.data()?['ownerId'] as String? ?? '');
      final existing = doc.data()?['shippingConfiguration'];
      if (existing is Map &&
          existing['coverageVersion'] == 2 &&
          config.coverageVersion != 2) {
        throw StateError(
          'Không thể ghi đè phạm vi riêng bằng cấu hình cũ. Hãy cập nhật ứng dụng.',
        );
      }
      final currentRevision = existing is Map
          ? (existing['revision'] as num?)?.toInt() ?? 0
          : 0;
      if (expectedRevision != null && currentRevision != expectedRevision) {
        throw StateError(
          'Cấu hình đã thay đổi ở phiên khác. Hãy tải lại trước khi lưu.',
        );
      }
      tx.update(ref, {'shippingConfiguration': config.toMap()});
    });
  }
}
