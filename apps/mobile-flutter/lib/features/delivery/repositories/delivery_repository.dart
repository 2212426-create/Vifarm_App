import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/providers/firebase_providers.dart';
import '../models/delivery_address_model.dart';
import '../../auth/providers/auth_provider.dart';
import '../models/shipping_configuration.dart';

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

  Future<String> saveAddress(DeliveryAddressModel address) async {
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

      tx.set(target, addressMap);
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
    final doc = await _firestore
        .collection('users')
        .doc(uid)
        .collection('addresses')
        .doc(id)
        .get(const GetOptions(source: Source.server));
    if (!doc.exists) throw StateError('Địa chỉ không còn tồn tại.');
    final map = {...doc.data()!, 'userId': uid, 'isDefault': true};
    await saveAddress(DeliveryAddressModel.fromMap(map, id));
  }

  Future<void> deleteAddress(String uid, String id) async {
    _owner(uid);
    final parent = _firestore.collection('users').doc(uid);
    await _firestore.runTransaction((tx) async {
      final doc = await tx.get(parent);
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
    if (sellerId.isEmpty) return ShippingConfiguration.defaultConfig;
    try {
      final stores = await _firestore
          .collection('stores')
          .where('ownerId', isEqualTo: sellerId)
          .limit(5)
          .get(const GetOptions(source: Source.server));

      if (stores.docs.isEmpty) {
        debugPrint('[DELIVERY_DIAGNOSTIC] sellerId=$sellerId storeFound=false, returning defaultConfig');
        return ShippingConfiguration.defaultConfig;
      }

      final approvedStores = stores.docs
          .where((doc) => doc.data()['status'] == 'approved')
          .toList();
      final targetStore =
          approvedStores.isNotEmpty ? approvedStores.first : stores.docs.first;

      final data = targetStore.data();
      final rawConfig = data['shippingConfiguration'];
      final config = rawConfig is Map
          ? ShippingConfiguration.fromMap(Map<String, dynamic>.from(rawConfig))
          : ShippingConfiguration.defaultConfig;

      debugPrint(
        '[DELIVERY_DIAGNOSTIC] sellerId=$sellerId storeId=${targetStore.id} '
        'status=${data['status']} shippingConfigExists=${rawConfig is Map} '
        'methodsCount=${config.methods.length} '
        'enabledMethods=${config.methods.map((m) => m.id).join(",")}',
      );

      return config;
    } catch (e) {
      debugPrint('[DELIVERY_DIAGNOSTIC] sellerId=$sellerId error=$e, returning defaultConfig');
      return ShippingConfiguration.defaultConfig;
    }
  }

  Future<void> saveShipping(
    String storeId,
    ShippingConfiguration config,
  ) async {
    config.validate();
    final ref = _firestore.collection('stores').doc(storeId);
    await _firestore.runTransaction((tx) async {
      final doc = await tx.get(ref);
      _owner(doc.data()?['ownerId'] as String? ?? '');
      tx.update(ref, {'shippingConfiguration': config.toMap()});
    });
  }
}
