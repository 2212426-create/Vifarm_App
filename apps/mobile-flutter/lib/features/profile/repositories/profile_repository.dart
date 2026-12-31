import '../../../core/utils/text_utils.dart';
import '../../../core/utils/validators.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:firebase_database/firebase_database.dart';
import 'package:image_picker/image_picker.dart';

import '../../../core/constants/app_constants.dart';
import '../../../core/services/cloudinary_media_service.dart';
import '../../auth/models/profile_model.dart';
import '../models/profile_bio_preimage.dart';
import '../../video_feed/models/video_summary_model.dart';
import '../../video_upload/services/firebase_copyright_service.dart';
import '../../video_upload/services/copyright_coordinator_service.dart';

/// Explicit per-row failure. Never substitute private profile metadata.
class UnavailableFollowProfile extends ProfileModel {
  final String reason;
  UnavailableFollowProfile({required String uid, required this.reason})
    : super(
        userId: uid,
        username: '',
        fullname: reason == 'missing'
            ? 'Tài khoản không còn tồn tại'
            : 'Không tải được hồ sơ',
      );
}

/// Repository xử lý thông tin hồ sơ, chỉnh sửa avatar/bio/username, theo dõi (follow/unfollow)
class ProfileRepository {
  final FirebaseFirestore _firestore;
  final CloudinaryMediaService _cloudinaryService;
  final String? Function() _currentUid;

  // In-memory set để khóa các thao tác follow đang chờ xử lý (chống spam / double tap)
  final Set<String> _pendingFollowLocks = {};

  ProfileRepository({
    required FirebaseFirestore firestore,
    required FirebaseDatabase database,
    CloudinaryMediaService? cloudinaryService,
    String? Function()? currentUid,
  }) : _firestore = firestore,
       _cloudinaryService = cloudinaryService ?? CloudinaryMediaService(),
       _currentUid =
           currentUid ?? (() => FirebaseAuth.instance.currentUser?.uid);

  Future<ProfileModel?> getProfile(String uid) async {
    if (uid.trim().isEmpty) return null;
    final doc = await _firestore
        .collection(AppConstants.profilesCollection)
        .doc(uid)
        .get();

    if (!doc.exists || doc.data() == null) return null;
    return ProfileModel.fromMap({...doc.data()!, 'userId': doc.id});
  }

  Stream<ProfileModel?> watchProfile(String uid) {
    if (uid.trim().isEmpty) return Stream.value(null);
    return _firestore
        .collection(AppConstants.profilesCollection)
        .doc(uid)
        .snapshots()
        .map((doc) {
          if (!doc.exists || doc.data() == null) return null;
          return ProfileModel.fromMap({...doc.data()!, 'userId': doc.id});
        });
  }

  Future<ProfileBioPreimage> readBioPreimage(String uid) async {
    if (uid.isEmpty || _currentUid() != uid)
      throw StateError('Phiên đăng nhập đã thay đổi.');
    final doc = await _firestore
        .collection(AppConstants.profilesCollection)
        .doc(uid)
        .get(const GetOptions(source: Source.server));
    if (_currentUid() != uid) throw StateError('Phiên đăng nhập đã thay đổi.');
    if (!doc.exists) throw StateError('Hồ sơ không còn tồn tại.');
    return ProfileBioPreimage.fromMap(doc.data()!);
  }

  Future<void> updateBio(
    String uid,
    String bio, {
    ProfileBioPreimage? expected,
  }) async {
    final value = bio.trim();
    if (uid.isEmpty || _currentUid() != uid || value.length > 80) {
      throw StateError(
        'Phiên đăng nhập đã thay đổi hoặc tiểu sử vượt 80 ký tự.',
      );
    }
    final profile = _firestore
        .collection(AppConstants.profilesCollection)
        .doc(uid);
    await _firestore.runTransaction((tx) async {
      final previous = await tx.get(profile);
      if (_currentUid() != uid)
        throw StateError('Phiên đăng nhập đã thay đổi.');
      if (!previous.exists) throw StateError('Hồ sơ không còn tồn tại.');
      if (expected != null && !expected.matches(previous.data()!)) {
        throw StateError(
          'Tiểu sử đã thay đổi. Hãy mở lại hồ sơ trước khi lưu.',
        );
      }
      if (previous.data()?['bio'] == value) return;
      tx.update(profile, {'bio': value});
    });
  }

  Future<String> updateAvatar(String uid, XFile file) async {
    if (uid.isEmpty || _currentUid() != uid) {
      throw Exception('Vui lòng đăng nhập để thay đổi ảnh đại diện.');
    }

    final String downloadUrl;
    try {
      downloadUrl = await _cloudinaryService.uploadImage(
        file: file,
        folder: 'vifarm/avatars/$uid',
      );
    } catch (e) {
      throw Exception('Không thể tải ảnh đại diện lên máy chủ ($e).');
    }

    final uri = Uri.tryParse(downloadUrl);
    if (uri == null || uri.scheme != 'https' || uri.host.isEmpty) {
      throw Exception('Không nhận được liên kết ảnh đại diện hợp lệ.');
    }
    if (_currentUid() != uid) throw StateError('Phiên đăng nhập đã thay đổi.');

    // Both canonical mirrors must succeed together; preserve all other fields.
    final batch = _firestore.batch();
    final avatar = {'avatar': downloadUrl, 'avatarUrl': downloadUrl};
    batch.update(
      _firestore.collection(AppConstants.profilesCollection).doc(uid),
      avatar,
    );
    batch.update(_firestore.collection(AppConstants.usersCollection).doc(uid), {
      'avatarUrl': downloadUrl,
    });
    await batch.commit();

    try {
      final user = FirebaseAuth.instance.currentUser;
      if (user?.uid == uid) await user!.updatePhotoURL(downloadUrl);
    } catch (_) {}

    return downloadUrl;
  }

  Future<bool> updateUsername({
    required String uid,
    required String newUsername,
  }) async {
    if (_currentUid() != uid ||
        !RegExp(r'^[a-z0-9_]{3,30}$').hasMatch(newUsername)) {
      throw StateError(
        'Tên tài khoản cần 3–30 chữ thường, chữ số hoặc dấu gạch dưới.',
      );
    }
    final account = _firestore.collection('users').doc(uid);
    final profile = _firestore.collection('profiles').doc(uid);
    final key = _firestore.collection('username_keys').doc(newUsername);
    // Surface readiness failures before entering the web transaction bridge.
    // The transaction rechecks the contract to preserve atomic enforcement.
    final registryRef = _firestore
        .collection('system_contracts')
        .doc('username_registry');
    final registry = await registryRef.get(
      const GetOptions(source: Source.server),
    );
    if (registry.data()?['ready'] != true) {
      throw StateError('Tên tài khoản đang chờ đối soát dữ liệu.');
    }
    if (_currentUid() != uid) {
      throw StateError('Phiên đăng nhập đã thay đổi.');
    }
    return _firestore.runTransaction((tx) async {
      final registry = await tx.get(registryRef);
      final previous = await tx.get(profile);
      final claimed = await tx.get(key);
      if (_currentUid() != uid)
        throw StateError('Phiên đăng nhập đã thay đổi.');
      if (registry.data()?['ready'] != true)
        throw StateError('Tên tài khoản đang chờ đối soát dữ liệu.');
      if (claimed.exists && claimed.data()?['uid'] != uid) return false;
      final oldKey = previous.data()?['usernameKey'] as String?;
      tx.set(key, {'uid': uid});
      tx.update(account, {'username': newUsername});
      tx.update(profile, {
        'username': newUsername,
        'usernameKey': newUsername,
        'searchPrefixes': TextUtils.searchPrefixes([
          newUsername,
          previous.data()?['fullname'] as String? ?? '',
        ]),
      });
      if (oldKey != null && oldKey != newUsername)
        tx.delete(_firestore.collection('username_keys').doc(oldKey));
      return true;
    });
  }

  Future<void> updateBirthdate({
    required String uid,
    required String birthdate,
  }) async {
    final value = birthdate.trim();
    if (uid.isEmpty ||
        _currentUid() != uid ||
        Validators.validateBirthdate(value) != null) {
      throw StateError(
        'Phiên đăng nhập đã thay đổi hoặc ngày sinh không hợp lệ.',
      );
    }
    final account = _firestore
        .collection(AppConstants.usersCollection)
        .doc(uid);
    await _firestore.runTransaction((tx) async {
      final previous = await tx.get(account);
      if (_currentUid() != uid)
        throw StateError('Phiên đăng nhập đã thay đổi.');
      if (!previous.exists) throw StateError('Tài khoản không còn tồn tại.');
      if (previous.data()?['birthdate'] == value) return;
      // Birthdate is private PII; never copy it to publicly readable profiles.
      tx.update(account, {'birthdate': value});
    });
  }

  Stream<List<CoordinatorVideoStatus>> watchCreatorVideos(
    String uid, {
    String? viewerUid,
  }) {
    if (_currentUid() != uid || (viewerUid != null && viewerUid != uid))
      return Stream.value([]);
    return _firestore
        .collection(AppConstants.videosCollection)
        .where('authorId', isEqualTo: uid)
        .limit(50)
        .snapshots()
        .map((snapshot) {
          final list = snapshot.docs
              .map((d) => FirebaseCopyrightService.mapVideoDoc(d.id, d.data()))
              .toList();
          list.sort((a, b) => (b.createdAt ?? 0).compareTo(a.createdAt ?? 0));
          return list;
        });
  }

  Stream<List<VideoSummaryModel>> watchUserVideos(
    String uid, {
    String? viewerUid,
  }) {
    var query = _firestore
        .collection(AppConstants.videosCollection)
        .where('authorId', isEqualTo: uid);
    if (_currentUid() != uid || (viewerUid != null && viewerUid != uid)) {
      query = query
          .where('isPublic', isEqualTo: true)
          .where('moderationStatus', isEqualTo: 'approved')
          .where('status', isEqualTo: 'active');
    }
    return query.limit(50).snapshots().map((snapshot) {
      final docs = snapshot.docs.toList();
      docs.sort((a, b) {
        final aTime = (a.data()['timestamp'] as num?)?.toInt() ?? 0;
        final bTime = (b.data()['timestamp'] as num?)?.toInt() ?? 0;
        return bTime.compareTo(aTime);
      });

      final list = <VideoSummaryModel>[];
      final limitedDocs = docs.take(50);

      for (final doc in limitedDocs) {
        final data = doc.data();
        final modStatus = data['moderationStatus'] as String?;
        if (modStatus == 'rejected') continue;

        String thumb = data['thumbnailUri'] as String? ?? '';
        if (thumb.isEmpty) {
          thumb = data['thumbnailUrl'] as String? ?? '';
        }
        if (thumb.isEmpty) {
          final videoUri = data['videoUri'] as String? ?? '';
          if (videoUri.contains('cloudinary.com')) {
            thumb = videoUri.replaceAll('.mp4', '.jpg');
            if (thumb.contains('/upload/')) {
              thumb = thumb.replaceAll('/upload/', '/upload/so_0/');
            }
          } else {
            thumb = '';
          }
        }

        list.add(
          VideoSummaryModel(
            videoId: doc.id,
            thumbnailUri: thumb,
            watchCount: (data['watchCount'] as num?)?.toInt() ?? 0,
          ),
        );
      }
      return list;
    });
  }

  Stream<bool> watchFollowStatus({
    required String currentUid,
    required String targetUid,
  }) {
    if (currentUid.isEmpty || targetUid.isEmpty) return Stream.value(false);
    return _firestore
        .collection(AppConstants.profilesCollection)
        .doc(currentUid)
        .collection('following')
        .doc(targetUid)
        .snapshots()
        .map((doc) => doc.exists);
  }

  Future<bool> followUser({
    required String currentUid,
    required String targetUid,
    required String currentUsername,
  }) => _setFollow(currentUid, targetUid, true);

  Future<bool> unfollowUser({
    required String currentUid,
    required String targetUid,
  }) => _setFollow(currentUid, targetUid, false);

  Future<bool> _setFollow(
    String currentUid,
    String targetUid,
    bool follow,
  ) async {
    if (currentUid.isEmpty ||
        targetUid.isEmpty ||
        currentUid == targetUid ||
        targetUid == 'dump' ||
        currentUid == 'dump' ||
        targetUid.contains('/')) {
      return false;
    }
    if (_currentUid() != currentUid) {
      throw StateError('Phiên đăng nhập đã thay đổi. Vui lòng thử lại.');
    }
    final key = '$currentUid|$targetUid';
    if (!_pendingFollowLocks.add(key)) return false;
    var operation = 'transaction-start';
    try {
      final profiles = _firestore.collection(AppConstants.profilesCollection);
      final following = profiles
          .doc(currentUid)
          .collection('following')
          .doc(targetUid);
      final follower = profiles
          .doc(targetUid)
          .collection('followers')
          .doc(currentUid);
      final event = _firestore.collection('social_events').doc();
      await _firestore.runTransaction((tx) async {
        operation = 'get profiles/$targetUid';
        final target = await tx.get(profiles.doc(targetUid));
        if (follow && !target.exists)
          throw StateError('Tài khoản không còn tồn tại.');
        // Read before writes: the deterministic document IDs make this idempotent.
        operation = 'get ${following.path}';
        final previous = await tx.get(following);
        if (previous.exists == follow) return;
        operation =
            '${follow ? 'set' : 'delete'} ${following.path} + ${follower.path}';
        if (follow) {
          tx.set(following, {
            'userID': targetUid,
            'notificationEventId': event.id,
          });
          tx.set(follower, {
            'userID': currentUid,
            'notificationEventId': event.id,
          });
          tx.set(event, {
            'actorUid': currentUid,
            'targetUid': targetUid,
            'type': 'follow',
            'status': 'pending',
            'createdAt': FieldValue.serverTimestamp(),
          });
        } else {
          tx.delete(following);
          tx.delete(follower);
        }
      });

      // Relation documents are authoritative. Cross-user counter writes are not
      // permitted client work; counts below derive from the same relations.
      debugPrint(
        '[FOLLOW] acknowledged=${follow ? 'follow' : 'unfollow'} actor=$currentUid target=$targetUid',
      );
      return true;
    } on FirebaseException catch (error) {
      debugPrint(
        '[FOLLOW] operation=$operation signedIn=${_currentUid() != null} code=${error.code}',
      );
      rethrow;
    } finally {
      _pendingFollowLocks.remove(key);
    }
  }

  /// Authoritative server counts, not writes to legacy users/profiles counters.
  /// The caller receives an error when the query is denied/offline, never fake 0.
  Future<({int followers, int following})> syncFollowCounts(String uid) async {
    if (uid.isEmpty) throw ArgumentError('UID required');
    final profile = _firestore.collection('profiles').doc(uid);
    final snapshots = await Future.wait([
      profile
          .collection('followers')
          .get(const GetOptions(source: Source.server)),
      profile
          .collection('following')
          .get(const GetOptions(source: Source.server)),
    ]);
    int count(QuerySnapshot<Map<String, dynamic>> s) =>
        s.docs.where((d) => d.id != 'dump').length;
    return (followers: count(snapshots[0]), following: count(snapshots[1]));
  }

  Stream<int> watchFollowCount(String uid, String relation) async* {
    if (uid.isEmpty) {
      yield 0;
      return;
    }
    final actor = _currentUid();
    if (actor == null) throw FirebaseAuthException(code: 'unauthenticated');
    try {
      final snapshots = _firestore
          .collection(AppConstants.profilesCollection)
          .doc(uid)
          .collection(relation)
          .snapshots();
      await for (final snapshot in snapshots) {
        if (_currentUid() != actor) return;
        yield snapshot.docs.where((doc) => doc.id != 'dump').length;
      }
    } catch (error, stack) {
      // Auth revocation can reach Firestore before the provider cancellation.
      // End the old session quietly; genuine errors for the same UID propagate.
      if (_currentUid() != actor) return;
      Error.throwWithStackTrace(error, stack);
    }
  }

  Stream<List<ProfileModel>> watchConnections(
    String uid,
    String relation,
    int limit,
  ) async* {
    if (uid.isEmpty) {
      yield [];
      return;
    }
    if (!const ['following', 'followers'].contains(relation)) {
      throw ArgumentError('Unknown relation');
    }
    try {
      final snapshots = _firestore
          .collection('profiles')
          .doc(uid)
          .collection(relation)
          .limit(limit + 1)
          .snapshots();
      await for (final snap in snapshots) {
        yield await _resolveConnections(
          snap.docs.map((d) => d.id).where((id) => id != 'dump').take(limit),
        );
      }
    } catch (error, stack) {
      debugPrint(
        '[VF23] operation=list path=profiles/$uid/$relation limit=${limit + 1} '
        'signedIn=${_currentUid() != null} code=${error is FirebaseException ? error.code : error.runtimeType}',
      );
      Error.throwWithStackTrace(error, stack);
    }
  }

  // Historical Flutter resolver: document-ID whereIn chunks. Keep the current
  // row-level error/missing handling and never query account/PII collections.
  Future<List<ProfileModel>> _resolveConnections(Iterable<String> ids) async {
    final ordered = ids.where((id) => id.isNotEmpty && id != 'dump').toList();
    final result = <ProfileModel>[];
    for (var offset = 0; offset < ordered.length; offset += 10) {
      final chunk = ordered.skip(offset).take(10).toList();
      final profiles = <String, ProfileModel>{};
      try {
        final snapshot = await _firestore
            .collection('profiles')
            .where(FieldPath.documentId, whereIn: chunk)
            .get(const GetOptions(source: Source.server));
        for (final doc in snapshot.docs) {
          try {
            profiles[doc.id] = ProfileModel.fromMap({
              ...doc.data(),
              'userId': doc.id,
            });
          } catch (_) {
            profiles[doc.id] = UnavailableFollowProfile(
              uid: doc.id,
              reason: 'invalid-data',
            );
          }
        }
        result.addAll(
          chunk.map(
            (id) =>
                profiles[id] ??
                UnavailableFollowProfile(uid: id, reason: 'missing'),
          ),
        );
      } on FirebaseException {
        // A failed member batch must not hide which rows are unavailable.
        for (final id in chunk) {
          try {
            final profile = await getProfile(id);
            result.add(
              profile ?? UnavailableFollowProfile(uid: id, reason: 'missing'),
            );
          } catch (error) {
            result.add(
              UnavailableFollowProfile(
                uid: id,
                reason: error is FirebaseException
                    ? error.code
                    : 'invalid-data',
              ),
            );
          }
        }
      }
    }
    return result;
  }

  Future<List<ProfileModel>> getFollowers(String uid) =>
      watchConnections(uid, 'followers', 50).first;
  Future<List<ProfileModel>> getFollowing(String uid) =>
      watchConnections(uid, 'following', 50).first;
}
