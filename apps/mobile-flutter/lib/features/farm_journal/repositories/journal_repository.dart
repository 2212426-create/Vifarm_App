import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/providers/firebase_providers.dart';
import '../../auth/providers/auth_provider.dart';
import '../models/journal_model.dart';
import '../models/journal_write_contract.dart';
import '../models/journal_video_link.dart';

final journalRepositoryProvider = Provider<JournalRepository>((ref) {
  return JournalRepository(firestore: ref.watch(firestoreProvider));
});

final userJournalsStreamProvider = StreamProvider.autoDispose
    .family<List<JournalModel>, String>((ref, userId) {
      ref.watch(currentUserProvider.select((user) => user?.uid));
      return ref.watch(journalRepositoryProvider).watchUserJournals(userId);
    });

final publicJournalsStreamProvider =
    StreamProvider.autoDispose<List<JournalModel>>((ref) {
      ref.watch(currentUserProvider.select((user) => user?.uid));
      return ref.watch(journalRepositoryProvider).watchPublicJournals();
    });

final journalDetailStreamProvider = StreamProvider.autoDispose
    .family<JournalModel?, String>((ref, journalId) {
      ref.watch(currentUserProvider.select((user) => user?.uid));
      return ref.watch(journalRepositoryProvider).watchJournalDetail(journalId);
    });

final journalEntriesStreamProvider = StreamProvider.autoDispose
    .family<List<JournalEntryModel>, String>((ref, journalId) {
      final uid = ref.watch(currentUserProvider.select((user) => user?.uid));
      final parent = ref.watch(journalDetailStreamProvider(journalId));
      final repository = ref.watch(journalRepositoryProvider);
      if (parent.hasError) {
        return Stream.error(parent.error!, parent.stackTrace);
      }
      final journal = parent.valueOrNull;
      if (parent.isLoading || journal == null) return Stream.value([]);
      if (journal.ownerId != uid && journal.privacy != 'public') {
        return Stream.error(
          FirebaseException(
            plugin: 'cloud_firestore',
            code: 'permission-denied',
          ),
        );
      }
      return repository.watchJournalEntries(journalId);
    });

class JournalRepository {
  final FirebaseFirestore _firestore;
  final String? Function() _currentUid;

  JournalRepository({required this._firestore, String? Function()? currentUid})
    : _currentUid =
          currentUid ?? (() => FirebaseAuth.instance.currentUser?.uid);

  String newJournalId() => _firestore.collection('journals').doc().id;
  String newEntryId(String journalId) => _firestore
      .collection('journals')
      .doc(journalId)
      .collection('entries')
      .doc()
      .id;

  Map<String, dynamic> _entryData(JournalEntryModel entry) => {
    ...entry.toMap(),
    'attachedVideoUrl': journalVideoId(entry.attachedVideoUrl),
  };

  Future<void> _checkEntryVideo(
    Transaction tx,
    Map<String, dynamic> entry,
    String? uid,
  ) async {
    final id = entry['attachedVideoUrl'] as String?;
    if (id == null) return;
    final video = await tx.get(_firestore.collection('videos').doc(id));
    _requireCurrentSession(uid);
    final data = video.data();
    if (data == null || data['authorId'] != uid) {
      throw StateError('Chỉ liên kết video hiện có thuộc tài khoản của bạn.');
    }
    if (entry['privacy'] == 'public' &&
        (data['isPublic'] != true ||
            data['moderationStatus'] != 'approved' ||
            data['status'] != 'active')) {
      throw StateError('Ghi chép công khai cần video công khai đã được duyệt.');
    }
  }

  void _owner(Map<String, dynamic>? data, String? uid) {
    _requireCurrentSession(uid);
    if (uid == null || data == null || data['ownerId'] != uid)
      throw StateError('Không có quyền thay đổi nhật ký này.');
  }

  void _requireCurrentSession(String? uid) {
    if (_currentUid() != uid) {
      throw StateError('Phiên đăng nhập đã thay đổi.');
    }
  }

  void _requireConfirmedRead({
    required String? uid,
    required String ownerId,
    required bool fromCache,
  }) {
    _requireCurrentSession(uid);
    if (fromCache && (uid == null || ownerId != uid)) {
      throw FirebaseException(
        plugin: 'cloud_firestore',
        code: 'unavailable',
        message: 'Cần kết nối để xác minh quyền xem nhật ký.',
      );
    }
  }

  /// Stream danh sách nhật ký của người dùng
  Stream<List<JournalModel>> watchUserJournals(String userId) {
    if (userId.isEmpty) return Stream.value([]);
    final uid = _currentUid();
    Query<Map<String, dynamic>> query = _firestore
        .collection('journals')
        .where('ownerId', isEqualTo: userId);
    if (uid != userId) query = query.where('privacy', isEqualTo: 'public');
    return query.snapshots(includeMetadataChanges: true).map((snapshot) {
      _requireConfirmedRead(
        uid: uid,
        ownerId: userId,
        fromCache: snapshot.metadata.isFromCache,
      );
      final list = snapshot.docs
          .map((doc) => JournalModel.fromMap(doc.data(), doc.id))
          .toList();
      list.sort((a, b) => b.createdAt.compareTo(a.createdAt));
      return list;
    });
  }

  /// Stream nhật ký công khai
  Stream<List<JournalModel>> watchPublicJournals() {
    final uid = _currentUid();
    return _firestore
        .collection('journals')
        .where('privacy', isEqualTo: 'public')
        .snapshots(includeMetadataChanges: true)
        .map((snapshot) {
          _requireCurrentSession(uid);
          final list = snapshot.docs
              .map((doc) => JournalModel.fromMap(doc.data(), doc.id))
              .toList();
          for (final journal in list) {
            _requireConfirmedRead(
              uid: uid,
              ownerId: journal.ownerId,
              fromCache: snapshot.metadata.isFromCache,
            );
          }
          list.sort((a, b) => b.createdAt.compareTo(a.createdAt));
          return list;
        });
  }

  /// Stream thông tin chi tiết 1 nhật ký
  Stream<JournalModel?> watchJournalDetail(String journalId) {
    if (journalId.isEmpty) return Stream.value(null);
    final uid = _currentUid();
    return _firestore
        .collection('journals')
        .doc(journalId)
        .snapshots(includeMetadataChanges: true)
        .map((doc) {
          _requireCurrentSession(uid);
          if (!doc.exists) return null;
          final journal = JournalModel.fromMap(doc.data()!, doc.id);
          // Cached public data may belong to a journal made private since the last
          // successful read. Only its current owner can present it without server
          // confirmation. A later server event can still recover this stream.
          _requireConfirmedRead(
            uid: uid,
            ownerId: journal.ownerId,
            fromCache: doc.metadata.isFromCache,
          );
          return journal;
        });
  }

  /// Stream các mục nhật ký (sắp xếp theo recordDate tăng dần - từ cũ đến mới, từ trên xuống)
  Stream<List<JournalEntryModel>> watchJournalEntries(String journalId) async* {
    if (journalId.isEmpty) {
      yield [];
      return;
    }
    final uid = _currentUid();
    final journal = _firestore.collection('journals').doc(journalId);
    final parent = await journal
        .get(const GetOptions(source: Source.server))
        .timeout(const Duration(seconds: 20));
    if (_currentUid() != uid) throw StateError('Phiên đăng nhập đã thay đổi.');
    if (!parent.exists) {
      yield [];
      return;
    }
    final isOwner = uid != null && parent.data()?['ownerId'] == uid;
    Query<Map<String, dynamic>> entries = journal.collection('entries');
    if (!isOwner) {
      if (parent.data()?['privacy'] != 'public') {
        throw FirebaseException(
          plugin: 'cloud_firestore',
          code: 'permission-denied',
        );
      }
      // Rules are not filters: nonowners must query only public children.
      entries = entries.where('privacy', isEqualTo: 'public');
    }
    yield* entries.snapshots(includeMetadataChanges: true).map((snapshot) {
      _requireConfirmedRead(
        uid: uid,
        ownerId: parent.data()!['ownerId'] as String? ?? '',
        fromCache: snapshot.metadata.isFromCache,
      );
      final list = snapshot.docs
          .map(
            (doc) => JournalEntryModel.fromMap({
              ...doc.data(),
              'journalId': journalId,
            }, doc.id),
          )
          .toList();
      list.sort(JournalModel.compareEntries);
      return list;
    });
  }

  Future<String> createJournal(JournalModel journal) async {
    final uid = _currentUid();
    if (uid == null || journal.ownerId != uid)
      throw StateError('Chủ nhật ký không hợp lệ.');
    JournalWriteContract.validateParent(journal, changingDate: true);
    final ref = _firestore
        .collection('journals')
        .doc(journal.id.isEmpty ? null : journal.id);
      // Query the stored, Rules-validated id field rather than documentId. An
      // exact document-key query can evaluate read Rules against a nonexistent
      // resource, even with an owner constraint. The stored-field query remains
      // an owner-constrained list, including for the first, empty result. This
      // is retry reconciliation, not cross-client atomic create-if-absent.
    final matches = await _firestore
        .collection('journals')
        .where('ownerId', isEqualTo: uid)
          .where('id', isEqualTo: ref.id)
        .get(const GetOptions(source: Source.server));
    _requireCurrentSession(uid);
    if (matches.docs.isNotEmpty) {
      final current = matches.docs.single;
      _owner(current.data(), uid);
      if (!JournalWriteContract.matches(
        JournalModel.fromMap(current.data(), ref.id).toMap(),
        journal.toMap(),
        JournalWriteContract.parentFields,
      ))
        throw StateError(
          'Yêu cầu tạo đã có dữ liệu khác. Hãy mở nhật ký trước khi thử lại.',
        );
      return ref.id;
    }
    await ref.set({
      ...journal.toMap(),
      'id': ref.id,
      'createdAt': DateTime.now().millisecondsSinceEpoch,
      'mutationRevision': 0,
    });
    return ref.id;
  }

  Future<void> updateJournal(
    JournalModel journal,
    String currentUserId, {
    JournalModel? expected,
  }) async {
    if (currentUserId != _currentUid() || journal.ownerId != currentUserId)
      throw StateError('Không có quyền thay đổi chủ nhật ký.');
    final ref = _firestore.collection('journals').doc(journal.id);
    final baseline = await ref.get(const GetOptions(source: Source.server));
    _owner(baseline.data(), currentUserId);
    final before = JournalModel.fromMap(baseline.data()!, ref.id);
    final changingDate = journal.startDate != before.startDate;
    JournalWriteContract.validateParent(journal, changingDate: changingDate);
    if (changingDate) {
      final entries = await ref
          .collection('entries')
          .get(const GetOptions(source: Source.server));
      _requireCurrentSession(currentUserId);
      for (final doc in entries.docs) {
        final entry = JournalEntryModel.fromMap(doc.data(), doc.id);
        if (entry.recordDate > 0 &&
            DateTime.fromMillisecondsSinceEpoch(
              entry.recordDate,
            ).isBefore(DateTime.fromMillisecondsSinceEpoch(journal.startDate)))
          throw StateError('Ngày bắt đầu mới nằm sau một ghi chép hiện có.');
      }
    }
    await _firestore.runTransaction((tx) async {
      final live = await tx.get(ref);
      _owner(live.data(), currentUserId);
      final data = live.data()!;
      // A prior commit may have succeeded even when its acknowledgement was
      // lost. Reconcile the exact desired content without another write/fence.
      if (JournalWriteContract.matches(
        JournalModel.fromMap(data, ref.id).toMap(),
        journal.toMap(),
        JournalWriteContract.parentFields,
      ))
        return;
      if (!JournalWriteContract.matches(
            JournalModel.fromMap(data, ref.id).toMap(),
            (expected ?? before).toMap(),
            JournalWriteContract.parentFields,
          ) ||
          (changingDate &&
              JournalWriteContract.revision(data) !=
                  JournalWriteContract.revision(baseline.data()!)))
        throw StateError('Nhật ký đã thay đổi. Hãy mở lại trước khi lưu.');
      final patch = journal.toMap();
      patch.removeWhere(
        (key, _) => !JournalWriteContract.parentFields.contains(key),
      );
      tx.update(ref, {
        ...patch,
        'mutationRevision': JournalWriteContract.revision(data) + 1,
      });
    });
  }

  // Current app writers fence entry/video links through the parent revision.
  // Large deletes fail before writing; they are never split into partial batches.
  Future<void> deleteJournal(
    String journalId,
    String currentUserId, {
    JournalModel? expected,
  }) async {
    if (currentUserId != _currentUid() || journalId.isEmpty)
      throw StateError('Không có quyền xóa nhật ký.');
    final ref = _firestore.collection('journals').doc(journalId);
    final before = await ref.get(const GetOptions(source: Source.server));
    _owner(before.data(), currentUserId);
    if (expected != null &&
        (expected.id != journalId ||
            expected.ownerId != currentUserId ||
            !JournalWriteContract.matches(
              JournalModel.fromMap(before.data()!, ref.id).toMap(),
              expected.toMap(),
              JournalWriteContract.parentFields,
            ))) {
      throw StateError('Nhật ký đã thay đổi. Hãy mở lại trước khi xóa.');
    }
    final entries = await ref
        .collection('entries')
        .limit(500)
        .get(const GetOptions(source: Source.server));
    final videos = await _firestore
        .collection('videos')
        .where('authorId', isEqualTo: currentUserId)
        .where('relatedJournalId', isEqualTo: journalId)
        .limit(500)
        .get(const GetOptions(source: Source.server));
    if (entries.docs.length + videos.docs.length + 1 > 500)
      throw StateError(
        'Nhật ký lớn cần được máy chủ xóa đồng bộ. Chưa xóa dữ liệu.',
      );
    await _firestore.runTransaction((tx) async {
      final live = await tx.get(ref);
      _owner(live.data(), currentUserId);
      if (!JournalWriteContract.same(live.data(), before.data()))
        throw StateError('Nhật ký đã thay đổi. Hãy tải lại trước khi xóa.');
      final children = await Future.wait(
        entries.docs.map((doc) => tx.get(doc.reference)),
      );
      final linked = await Future.wait(
        videos.docs.map((doc) => tx.get(doc.reference)),
      );
      _requireCurrentSession(currentUserId);
      for (var i = 0; i < children.length; i++) {
        if (!children[i].exists ||
            !JournalWriteContract.same(
              children[i].data(),
              entries.docs[i].data(),
            ))
          throw StateError('Ghi chép đã thay đổi. Chưa xóa nhật ký.');
      }
      for (var i = 0; i < linked.length; i++) {
        if (!linked[i].exists ||
            !JournalWriteContract.same(linked[i].data(), videos.docs[i].data()))
          throw StateError('Video liên kết đã thay đổi. Chưa xóa nhật ký.');
      }
      for (final doc in children) {
        tx.delete(doc.reference);
      }
      for (final doc in linked) {
        tx.update(doc.reference, {'relatedJournalId': FieldValue.delete()});
      }
      tx.delete(ref);
    });
  }

  Future<void> addJournalEntry(JournalEntryModel entry) async {
    final uid = _currentUid();
    final parent = _firestore.collection('journals').doc(entry.journalId);
    final ref = parent
        .collection('entries')
        .doc(entry.id.isEmpty ? null : entry.id);
    await _firestore.runTransaction((tx) async {
      final journal = await tx.get(parent);
      final previous = await tx.get(ref);
      _owner(journal.data(), uid);
      JournalWriteContract.validateEntry(
        entry,
        JournalModel.fromMap(journal.data()!, parent.id),
      );
      if (previous.exists) {
        if (!JournalWriteContract.matches(
          JournalEntryModel.fromMap(previous.data()!, ref.id).toMap(),
          _entryData(entry),
          JournalWriteContract.entryFields,
        ))
          throw StateError(
            'Yêu cầu ghi chép đã có dữ liệu khác. Hãy mở lại nhật ký.',
          );
        return;
      }
      final data = _entryData(entry);
      await _checkEntryVideo(tx, data, uid);
      tx.set(ref, {
        ...data,
        'id': ref.id,
        'postDate': DateTime.now().millisecondsSinceEpoch,
      });
      tx.update(parent, {
        'mutationRevision': JournalWriteContract.revision(journal.data()!) + 1,
      });
    });
  }

  Future<void> updateJournalEntry(
    JournalEntryModel entry, {
    JournalEntryModel? expected,
  }) async {
    final uid = _currentUid();
    final parent = _firestore.collection('journals').doc(entry.journalId);
    final ref = parent.collection('entries').doc(entry.id);
    await _firestore.runTransaction((tx) async {
      final journal = await tx.get(parent);
      final current = await tx.get(ref);
      _owner(journal.data(), uid);
      if (!current.exists) throw StateError('Ghi chép không còn tồn tại.');
      final data = current.data()!;
      if ((data['journalId'] ?? entry.journalId) != entry.journalId)
        throw StateError('Ghi chép không thuộc mùa vụ này.');
      JournalWriteContract.validateEntry(
        entry,
        JournalModel.fromMap(journal.data()!, parent.id),
      );
      final patch = _entryData(entry)..remove('postDate');
      if (JournalWriteContract.matches(
        JournalEntryModel.fromMap(data, ref.id).toMap(),
        patch,
        JournalWriteContract.entryFields,
      ))
        return;
      if (expected != null &&
          !JournalWriteContract.matches(
            JournalEntryModel.fromMap(data, ref.id).toMap(),
            expected.toMap(),
            JournalWriteContract.entryFields,
          ))
        throw StateError('Ghi chép đã thay đổi. Hãy mở lại trước khi lưu.');
      await _checkEntryVideo(tx, patch, uid);
      tx.update(ref, patch);
      tx.update(parent, {
        'mutationRevision': JournalWriteContract.revision(journal.data()!) + 1,
      });
    });
  }

  Future<void> deleteJournalEntry(
    String journalId,
    String entryId, {
    JournalEntryModel? expected,
  }) async {
    final uid = _currentUid();
    final parent = _firestore.collection('journals').doc(journalId);
    final ref = parent.collection('entries').doc(entryId);
    await _firestore.runTransaction((tx) async {
      final journal = await tx.get(parent);
      final entry = await tx.get(ref);
      _owner(journal.data(), uid);
      if (!entry.exists) return;
      if (expected != null &&
          !JournalWriteContract.matches(
            JournalEntryModel.fromMap(entry.data()!, ref.id).toMap(),
            expected.toMap(),
            JournalWriteContract.entryFields,
          ))
        throw StateError('Ghi chép đã thay đổi. Chưa xóa dữ liệu.');
      tx.delete(ref);
      tx.update(parent, {
        'mutationRevision': JournalWriteContract.revision(journal.data()!) + 1,
      });
    });
  }
}
