import 'dart:convert';
import 'package:collection/collection.dart';
import '../../../core/utils/text_utils.dart';
import '../../../core/services/application_api.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import '../../../core/providers/firebase_providers.dart';
import '../../auth/providers/auth_provider.dart';
import '../../../core/services/cloudinary_media_service.dart';
import '../models/store_model.dart';

final storeRepositoryProvider = Provider<StoreRepository>((ref) {
  return StoreRepository(
    firestore: ref.watch(firestoreProvider),
    cloudinaryService: ref.watch(cloudinaryMediaServiceProvider),
  );
});

final userStoreStreamProvider = StreamProvider.family<StoreModel?, String>((
  ref,
  ownerId,
) {
  return ref.watch(storeRepositoryProvider).watchUserStore(ownerId);
});

final publicStoreStreamProvider = StreamProvider.family<StoreModel?, String>((
  ref,
  storeId,
) {
  return ref.watch(storeRepositoryProvider).watchPublicStore(storeId);
});

/// Returns the server contract MIME type only for a supported document whose
/// bytes have the matching file signature. Extension and MIME metadata from a
/// picker are advisory and are never trusted for private uploads.
String verificationDocumentMimeType(String fileName, List<int> bytes) {
  if (bytes.isEmpty || bytes.length > 5 * 1024 * 1024) {
    throw StateError('Giấy tờ phải có dữ liệu và không vượt quá 5 MiB.');
  }
  final lower = fileName.toLowerCase();
  final isJpeg =
      bytes.length >= 3 &&
      bytes[0] == 0xff &&
      bytes[1] == 0xd8 &&
      bytes[2] == 0xff;
  final isPng =
      bytes.length >= 8 &&
      bytes[0] == 0x89 &&
      bytes[1] == 0x50 &&
      bytes[2] == 0x4e &&
      bytes[3] == 0x47 &&
      bytes[4] == 0x0d &&
      bytes[5] == 0x0a &&
      bytes[6] == 0x1a &&
      bytes[7] == 0x0a;
  final isPdf =
      bytes.length >= 5 &&
      bytes[0] == 0x25 &&
      bytes[1] == 0x50 &&
      bytes[2] == 0x44 &&
      bytes[3] == 0x46 &&
      bytes[4] == 0x2d;
  if (isJpeg && (lower.endsWith('.jpg') || lower.endsWith('.jpeg'))) {
    return 'image/jpeg';
  }
  if (isPng && lower.endsWith('.png')) return 'image/png';
  if (isPdf && lower.endsWith('.pdf')) return 'application/pdf';
  throw StateError(
    'Định dạng giấy tờ không được hỗ trợ hoặc nội dung không hợp lệ.',
  );
}

final storeRegistrationDetailProvider = StreamProvider.autoDispose
    .family<StoreModel?, String>((ref, storeId) {
      if (ref.watch(currentUserProvider) == null)
        return Stream.error(StateError('Authentication required.'));
      return ref
          .watch(firestoreProvider)
          .collection('stores')
          .doc(storeId)
          .snapshots()
          .map(
            (doc) =>
                doc.exists ? StoreModel.fromMap(doc.data()!, doc.id) : null,
          );
    });

final approvedStoresStreamProvider = StreamProvider<List<StoreModel>>((ref) {
  return ref.watch(storeRepositoryProvider).watchApprovedStores();
});

final adminStoresStreamProvider =
    StreamProvider.family<List<StoreModel>, String?>((ref, filterStatus) {
      return ref.watch(storeRepositoryProvider).watchAdminStores(filterStatus);
    });

class StoreRepository {
  final FirebaseFirestore _firestore;
  final CloudinaryMediaService _cloudinaryService;
  final String? Function() _currentUid;
  final ApplicationApi _api;

  StoreRepository({
    required FirebaseFirestore firestore,
    CloudinaryMediaService? cloudinaryService,
    String? Function()? currentUid,
    ApplicationApi? api,
  }) : _api = api ?? ApplicationApi(),
       _firestore = firestore,
       _cloudinaryService = cloudinaryService ?? CloudinaryMediaService(),
       _currentUid =
           currentUid ?? (() => FirebaseAuth.instance.currentUser?.uid);

  /// Stream thông tin gian hàng của user (Mỗi tài khoản tối đa 1 gian hàng)
  Stream<StoreModel?> watchUserStore(String ownerId) {
    if (ownerId.isEmpty) return Stream.value(null);
    return _firestore
        .collection('stores')
        .where('ownerId', isEqualTo: ownerId)
        .limit(2)
        .snapshots()
        .map((snapshot) {
          if (snapshot.docs.isEmpty) return null;
          if (snapshot.docs.length != 1) {
            throw StateError(
              'Có nhiều gian hàng cùng chủ. Cần đối soát trước khi tiếp tục.',
            );
          }
          final doc = snapshot.docs.first;
          return StoreModel.fromMap(doc.data(), doc.id);
        });
  }

  /// Lấy thông tin gian hàng theo ownerId bằng Future
  Future<StoreModel?> getStoreByOwner(String ownerId) async {
    if (ownerId.isEmpty) return null;
    final snapshot = await _firestore
        .collection('stores')
        .where('ownerId', isEqualTo: ownerId)
        .limit(2)
        .get();

    if (snapshot.docs.isEmpty) return null;
    if (snapshot.docs.length != 1) {
      throw StateError(
        'Có nhiều gian hàng cùng chủ. Cần đối soát trước khi tiếp tục.',
      );
    }
    final doc = snapshot.docs.first;
    return StoreModel.fromMap(doc.data(), doc.id);
  }

  /// Stream gian hàng công khai theo storeId
  Stream<StoreModel?> watchPublicStore(String storeId) {
    if (storeId.isEmpty) return Stream.value(null);
    return _firestore.collection('stores').doc(storeId).snapshots().map((doc) {
      if (!doc.exists) return null;
      final store = StoreModel.fromMap(doc.data()!, doc.id);
      return store.canSell ? store : null;
    });
  }

  /// Stream cac gian hang dang hoat dong
  Stream<List<StoreModel>> watchApprovedStores() {
    return _firestore
        .collection('stores')
        .where('status', isEqualTo: 'approved')
        .snapshots()
        .map(
          (snapshot) => snapshot.docs
              .map((doc) => StoreModel.fromMap(doc.data(), doc.id))
              .where((s) => s.operatingStatus == 'active')
              .toList(),
        );
  }

  /// Stream danh sách gian hàng dành cho Admin xét duyệt
  Stream<List<StoreModel>> watchAdminStores([String? filterStatus]) {
    Query query = _firestore.collection('stores');
    if (filterStatus != null && filterStatus.isNotEmpty) {
      query = query.where('status', isEqualTo: filterStatus);
    }
    return query.snapshots().map((snapshot) {
      final list = snapshot.docs
          .map(
            (doc) =>
                StoreModel.fromMap(doc.data() as Map<String, dynamic>, doc.id),
          )
          .toList();
      list.sort(
        (a, b) => (b.submittedAt ?? b.updatedAt).compareTo(
          a.submittedAt ?? a.updatedAt,
        ),
      );
      return list;
    });
  }

  /// Tải tệp phương tiện (Avatar, Bìa, Giấy tờ) gian hàng
  Future<String> uploadStoreMedia({
    required String ownerId,
    required XFile file,
    required String type, // 'avatar' | 'cover' | 'doc'
    String? storeId,
    String? requestId,
  }) async {
    final isAuthenticated = ownerId.isNotEmpty && _currentUid() == ownerId;
    if (!isAuthenticated) {
      throw Exception('Thông tin người dùng không hợp lệ hoặc chưa đăng nhập.');
    }

    if (type == 'avatar' || type == 'cover') {
      try {
        final downloadUrl = await _cloudinaryService.uploadImage(
          file: file,
          folder: 'vifarm/stores/$ownerId',
        );
        if (downloadUrl.isEmpty) {
          throw Exception('Không nhận được liên kết ảnh gian hàng hợp lệ.');
        }
        if (_currentUid() != ownerId)
          throw StateError('Phiên đăng nhập đã thay đổi.');
        return downloadUrl;
      } catch (e) {
        debugPrint('[StoreStorage] Cloudinary upload failed: $e');
        throw Exception('Không thể tải ảnh gian hàng lên Cloudinary ($e).');
      }
    } else {
      if (type != 'doc' || storeId == null || _currentUid() != ownerId) {
        throw StateError(
          'Cần phiên đăng nhập đúng chủ gian hàng để gửi giấy tờ.',
        );
      }
      if (await file.length() > 5 * 1024 * 1024) {
        throw StateError('Giấy tờ không được vượt quá 5 MiB.');
      }
      final bytes = await file.readAsBytes();
      final mime = verificationDocumentMimeType(file.name, bytes);
      final result = await _api
          .post('/v1/stores/${Uri.encodeComponent(storeId)}/documents', {
            'requestId': requestId ?? _firestore.collection('stores').doc().id,
            'mimeType': mime,
            'contentBase64': base64Encode(bytes),
          });
      return result['documentId'] as String;
    }
  }

  /// Lưu bản nháp hồ sơ đăng ký gian hàng
  Future<String> saveStoreDraft(
    StoreModel store, {
    StoreModel? expected,
  }) async {
    final uid = _currentUid();
    if (uid == null || uid != store.ownerId) {
      throw StateError('Không có quyền lưu hồ sơ gian hàng.');
    }
    DocumentReference<Map<String, dynamic>> docRef;
    if (store.storeId.isNotEmpty) {
      docRef = _firestore.collection('stores').doc(store.storeId);
    } else {
      final existing = await _firestore
          .collection('stores')
          .where('ownerId', isEqualTo: uid)
          .limit(2)
          .get(const GetOptions(source: Source.server));
      if (existing.docs.length > 1) {
        throw StateError(
          'Tài khoản có nhiều hồ sơ gian hàng. Vui lòng liên hệ quản trị viên.',
        );
      }
      docRef = existing.docs.isEmpty
          ? _firestore.collection('stores').doc(uid)
          : existing.docs.single.reference;
    }
    await _firestore.runTransaction((tx) async {
      final existing = await tx.get(docRef);
      if (_currentUid() != uid)
        throw StateError('Phiên đăng nhập đã thay đổi.');
      if (existing.exists && existing.data()?['ownerId'] != uid) {
        throw StateError('Không có quyền lưu hồ sơ.');
      }
      if (existing.exists &&
          (existing.data()?['version'] ?? 1) != store.version) {
        throw StateError(
          'Hồ sơ đã thay đổi phiên bản. Hãy tải lại trước khi lưu.',
        );
      }
      if (expected != null) {
        const fields = [
          'ownerName',
          'storeType',
          'businessSubtype',
          'storeName',
          'avatarUrl',
          'coverUrl',
          'description',
          'contactName',
          'phone',
          'address',
          'region',
          'pickupLocation',
          'latitude',
          'longitude',
          'targetCategories',
          'fulfillmentMethods',
        ];
        final actual = existing.exists
            ? StoreModel.fromMap(
                existing.data()!,
                docRef.id,
              ).toRegistrationMap()
            : null;
        final baseline = expected.toRegistrationMap();
        if (actual == null ||
            expected.ownerId != uid ||
            fields.any(
              (key) => !const DeepCollectionEquality().equals(
                actual[key],
                baseline[key],
              ),
            )) {
          throw StateError('Bản nháp đã thay đổi. Hãy mở lại trước khi lưu.');
        }
      }
      if (existing.exists &&
          ![
            'draft',
            'needs_changes',
            'rejected',
          ].contains(existing.data()?['status'])) {
        throw StateError(
          'Không thể ghi đè hồ sơ đang xét duyệt hoặc đã duyệt bằng bản nháp.',
        );
      }
      final now = DateTime.now().millisecondsSinceEpoch;
      final map = store.toRegistrationMap();
      map.addAll({
        'storeId': docRef.id,
        'ownerId': uid,
        'status': 'draft',
        'version': existing.data()?['version'] ?? store.version,
        'updatedAt': now,
      });
      if (!existing.exists) {
        map.addAll({'createdAt': now, 'operatingStatus': 'active'});
      }
      tx.set(docRef, map, SetOptions(merge: true));
    });
    return docRef.id;
  }

  /// Gửi hồ sơ đăng ký gian hàng lên chờ xét duyệt (pending)
  Future<String> submitStoreRegistration(StoreModel store) async {
    if (_currentUid() != store.ownerId)
      throw StateError('Store owner session required.');
    final storeId = store.storeId.isEmpty
        ? await saveStoreDraft(store)
        : store.storeId;
    await _api.post('/v1/stores/${Uri.encodeComponent(storeId)}/registration', {
      'requestId': 'registration_v${store.version}',
      'expectedVersion': store.version,
      'profile': store.toRegistrationMap(),
      'documentIds': store.verificationDocs,
      'taxCode': store.taxCode ?? '',
      'representative': store.representative ?? '',
    });
    return storeId;
  }

  Future<Map<String, dynamic>> privateRegistration(String storeId) =>
      _api.get('/v1/stores/${Uri.encodeComponent(storeId)}/registration');

  Future<Map<String, dynamic>> privateDocument(
    String storeId,
    String documentId,
  ) => _api.get(
    '/v1/stores/${Uri.encodeComponent(storeId)}/documents/${Uri.encodeComponent(documentId)}',
  );

  bool _atomicDraftAvailable = false;
  Future<void> ensureAtomicDraftSupport() async {
    if (_atomicDraftAvailable) return;
    final health = await _api.get('/health');
    if (health['capabilities'] is! Map ||
        (health['capabilities'] as Map)['atomicStoreDraft'] != true) {
      throw StateError(
        'API cần nạp bản cập nhật lưu nháp đồng bộ trước khi lưu.',
      );
    }
    _atomicDraftAvailable = true;
  }

  Future<void> saveRegistrationDraft(
    StoreModel store, {
    required StoreModel expected,
    required Map<String, dynamic> expectedPrivate,
  }) async {
    final uid = _currentUid();
    if (uid == null ||
        uid != store.ownerId ||
        expected.ownerId != uid ||
        store.storeId.isEmpty) {
      throw StateError('Không có quyền lưu hồ sơ.');
    }
    await ensureAtomicDraftSupport();
    if (_currentUid() != uid) throw StateError('Phiên đăng nhập đã thay đổi.');
    final result = await _api.post(
      '/v1/stores/${Uri.encodeComponent(store.storeId)}/registration/draft',
      {
        'expectedVersion': store.version,
        'profile': store.toRegistrationMap(),
        'expectedProfile': expected.toRegistrationMap(),
        'expectedPrivate': expectedPrivate,
        'documentIds': store.verificationDocs,
        'taxCode': store.taxCode ?? '',
        'representative': store.representative ?? '',
      },
    );
    if (_currentUid() != uid) throw StateError('Phiên đăng nhập đã thay đổi.');
    if (result['saved'] != true || result['draftContractVersion'] != 2) {
      throw StateError('Chưa có xác nhận lưu đồng bộ hồ sơ.');
    }
  }

  Future<void> savePrivateDraft(StoreModel store, String storeId) async {
    await _api
        .post('/v1/stores/${Uri.encodeComponent(storeId)}/registration/draft', {
          'expectedVersion': store.version,
          'documentIds': store.verificationDocs,
          'taxCode': store.taxCode ?? '',
          'representative': store.representative ?? '',
        });
  }

  /// Admin xét duyệt hồ sơ gian hàng (Transaction với kiểm tra phiên bản & chống tự duyệt)
  Future<void> reviewStoreRegistration({
    required String storeId,
    required int expectedVersion,
    required String action, // 'approved' | 'needs_changes' | 'rejected'
    required String reviewerId,
    required String reviewerName,
    required String reason,
    String internalNote = '',
  }) async {
    if (_currentUid() != reviewerId) throw StateError('Staff session changed.');
    await _api.post('/v1/admin/stores/${Uri.encodeComponent(storeId)}/review', {
      'requestId': 'review_${expectedVersion}_$action',
      'expectedVersion': expectedVersion,
      'action': action,
      'reason': reason,
      'internalNote': internalNote,
    });
  }

  /// Cập nhật thông tin gian hàng đã được duyệt
  Future<void> updateStoreSettings(
    String storeId,
    Map<String, dynamic> data, {
    Map<String, dynamic>? expected,
  }) async {
    const allowed = {
      'storeName',
      'description',
      'avatarUrl',
      'coverUrl',
      'contactName',
      'phone',
      'address',
      'region',
      'operatingStatus',
    };
    if (data.keys.any((key) => !allowed.contains(key))) {
      throw StateError('Không được thay đổi trường quản trị gian hàng.');
    }
    if (data.isEmpty) return;
    if (data.values.any((value) => value is! String))
      throw StateError('Thông tin gian hàng không đúng định dạng.');
    if (data.containsKey('phone') &&
        !RegExp(r'^\+?[0-9]{9,15}$').hasMatch(data['phone'] as String))
      throw StateError('Số điện thoại gian hàng không hợp lệ.');
    final uid = _currentUid();
    final ref = _firestore.collection('stores').doc(storeId);
    await _firestore.runTransaction((tx) async {
      final doc = await tx.get(ref);
      if (!doc.exists ||
          uid == null ||
          _currentUid() != uid ||
          doc.data()?['ownerId'] != uid) {
        throw StateError('Không có quyền sửa gian hàng.');
      }
      if (doc.data()?['status'] != 'approved') {
        throw StateError('Gian hàng chưa được duyệt.');
      }
      if (expected != null &&
          expected.keys.any(
            (key) => (doc.data()?[key] ?? '') != expected[key],
          )) {
        throw StateError(
          'Thông tin gian hàng đã thay đổi. Hãy mở lại trước khi lưu.',
        );
      }
      for (final key in [
        'storeName',
        'contactName',
        'phone',
        'address',
        'region',
      ]) {
        if (data.containsKey(key) &&
            (data[key] is! String || (data[key] as String).trim().isEmpty))
          throw StateError('Thông tin gian hàng bắt buộc chưa hợp lệ.');
      }
      // Owners may close/reopen their store. Administrative suspension remains
      // locked; these states match the existing Firestore owner policy.
      if (!const [
        'active',
        'closed',
      ].contains(doc.data()?['operatingStatus'] ?? 'active')) {
        throw StateError(
          'Gian hàng đang ngừng hoạt động. Vui lòng liên hệ quản trị viên.',
        );
      }
      if (data['operatingStatus'] != null &&
          !['active', 'closed'].contains(data['operatingStatus'])) {
        throw StateError('Trạng thái không hợp lệ.');
      }
      tx.update(ref, {
        ...data,
        if (data.containsKey('storeName') || data.containsKey('region'))
          'searchPrefixes': TextUtils.searchPrefixes([
            (data['storeName'] ?? doc.data()?['storeName'] ?? '') as String,
            (data['region'] ?? doc.data()?['region'] ?? '') as String,
          ]),
        'updatedAt': DateTime.now().millisecondsSinceEpoch,
      });
    });
  }
}
