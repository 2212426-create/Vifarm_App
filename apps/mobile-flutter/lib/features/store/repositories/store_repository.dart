import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import '../../../core/providers/firebase_providers.dart';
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

  StoreRepository({
    required FirebaseFirestore firestore,
    CloudinaryMediaService? cloudinaryService,
  }) : _firestore = firestore,
       _cloudinaryService = cloudinaryService ?? CloudinaryMediaService();

  /// Stream thông tin gian hàng của user (Mỗi tài khoản tối đa 1 gian hàng)
  Stream<StoreModel?> watchUserStore(String ownerId) {
    if (ownerId.isEmpty) return Stream.value(null);
    return _firestore
        .collection('stores')
        .where('ownerId', isEqualTo: ownerId)
        .snapshots()
        .map((snapshot) {
          if (snapshot.docs.isEmpty) return null;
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
        .limit(1)
        .get();

    if (snapshot.docs.isEmpty) return null;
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
  }) async {
    final isAuthenticated = ownerId.isNotEmpty;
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
        return downloadUrl;
      } catch (e) {
        debugPrint('[StoreStorage] Cloudinary upload failed: $e');
        throw Exception('Không thể tải ảnh gian hàng lên Cloudinary ($e).');
      }
    } else {
      // Bảo vệ dữ liệu riêng tư: Giấy tờ xác minh / CCCD / Giấy phép kinh doanh
      throw Exception(
        'Tải lên giấy tờ xác minh bảo mật yêu cầu hạ tầng lưu trữ riêng tư có xác thực. Chức năng upload tài liệu riêng tư đang tạm dừng (BLOCKED) để bảo vệ thông tin định danh người dùng.',
      );
    }
  }

  /// Lưu bản nháp hồ sơ đăng ký gian hàng
  Future<String> saveStoreDraft(StoreModel store) async {
    final uid = FirebaseAuth.instance.currentUser?.uid;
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
      if (existing.exists && existing.data()?['ownerId'] != uid) {
        throw StateError('Không có quyền lưu hồ sơ.');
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
    // No private document store is configured. A public URL/folder is not access control.
    throw StateError(
      'Gửi duyệt cần hệ thống lưu trữ giấy tờ riêng tư. Vui lòng lưu nháp; chức năng xác minh đang chờ hạ tầng bảo mật.',
    );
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
    if (storeId.isEmpty || reviewerId.isEmpty) {
      throw Exception('Thông tin không hợp lệ để thực hiện xét duyệt.');
    }

    final docRef = _firestore.collection('stores').doc(storeId);

    await _firestore.runTransaction((transaction) async {
      final snapshot = await transaction.get(docRef);
      if (!snapshot.exists) {
        throw Exception('Hồ sơ gian hàng không tồn tại.');
      }

      final data = snapshot.data()!;
      final ownerId = data['ownerId'] as String? ?? '';
      final currentVersion = (data['version'] as num?)?.toInt() ?? 1;

      // 1. Chặn tự phê duyệt hồ sơ của chính mình
      if (reviewerId == ownerId) {
        throw Exception(
          'Quản trị viên không thể tự phê duyệt hồ sơ gian hàng của chính mình.',
        );
      }

      // 2. Kiểm tra xung đột phiên bản
      if (currentVersion != expectedVersion) {
        throw Exception(
          'Phiên bản hồ sơ đã thay đổi (v$currentVersion). Không thể xét duyệt phiên bản cũ v$expectedVersion.',
        );
      }

      final now = DateTime.now().millisecondsSinceEpoch;
      final existingAuditList =
          (data['auditHistory'] as List<dynamic>?)
              ?.map((e) => StoreAuditLog.fromMap(e as Map<String, dynamic>))
              .toList() ??
          <StoreAuditLog>[];

      final newAuditEntry = StoreAuditLog(
        version: currentVersion,
        status: action,
        reviewerId: reviewerId,
        reviewerName: reviewerName,
        reason: reason,
        internalNote: internalNote,
        timestamp: now,
      );

      existingAuditList.add(newAuditEntry);

      final updates = <String, dynamic>{
        'status': action,
        'rejectionReason': action == 'approved' ? null : reason,
        'reviewedBy': reviewerId,
        'reviewedByName': reviewerName,
        'reviewedAt': now,
        'updatedAt': now,
        'auditHistory': existingAuditList.map((a) => a.toMap()).toList(),
      };

      transaction.update(docRef, updates);
    });
  }

  /// Cập nhật thông tin gian hàng đã được duyệt
  Future<void> updateStoreSettings(
    String storeId,
    Map<String, dynamic> data,
  ) async {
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
    final uid = FirebaseAuth.instance.currentUser?.uid;
    final ref = _firestore.collection('stores').doc(storeId);
    await _firestore.runTransaction((tx) async {
      final doc = await tx.get(ref);
      if (!doc.exists || uid == null || doc.data()?['ownerId'] != uid) {
        throw StateError('Không có quyền sửa gian hàng.');
      }
      if (doc.data()?['status'] != 'approved') {
        throw StateError('Gian hàng chưa được duyệt.');
      }
      if (doc.data()?['operatingStatus'] != 'active') {
        throw StateError(
          'Gian hàng đang ngừng hoạt động. Vui lòng liên hệ quản trị viên.',
        );
      }
      if (data['operatingStatus'] != null &&
          !['active', 'suspended'].contains(data['operatingStatus'])) {
        throw StateError('Trạng thái không hợp lệ.');
      }
      tx.update(ref, {
        ...data,
        'updatedAt': DateTime.now().millisecondsSinceEpoch,
      });
    });
  }
}
