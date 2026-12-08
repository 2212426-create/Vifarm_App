import '../../../core/utils/text_utils.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:firebase_database/firebase_database.dart';
import 'package:image_picker/image_picker.dart';

import '../../../core/constants/app_constants.dart';
import '../../../core/services/cloudinary_media_service.dart';
import '../../auth/models/profile_model.dart';
import '../../video_feed/models/video_summary_model.dart';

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

  Future<void> updateBio(String uid, String bio) async {
    await _firestore
        .collection(AppConstants.profilesCollection)
        .doc(uid)
        .update({'bio': bio});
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
    final checkQuery = await _firestore
        .collection(AppConstants.usersCollection)
        .where('username', isEqualTo: newUsername)
        .get();

    for (final doc in checkQuery.docs) {
      if (doc.id != uid) {
        return false;
      }
    }

    await _firestore.collection(AppConstants.usersCollection).doc(uid).update({
      'username': newUsername,
    });

    await _firestore
        .collection(AppConstants.profilesCollection)
        .doc(uid)
        .update({
          'username': newUsername,
          'searchPrefixes': TextUtils.searchPrefixes([
            newUsername,
            (await getProfile(uid))?.fullname ?? '',
          ]),
        });

    final videosQuery = await _firestore
        .collection(AppConstants.videosCollection)
        .where('authorId', isEqualTo: uid)
        .get();

    if (videosQuery.docs.isNotEmpty) {
      final batch = _firestore.batch();
      for (final doc in videosQuery.docs) {
        batch.update(doc.reference, {'username': newUsername});
      }
      await batch.commit();
    }

    return true;
  }

  Future<void> updateBirthdate({
    required String uid,
    required String birthdate,
  }) async {
    await _firestore.collection(AppConstants.usersCollection).doc(uid).update({
      'birthdate': birthdate,
    });

    await _firestore
        .collection(AppConstants.profilesCollection)
        .doc(uid)
        .update({'birthdate': birthdate});
  }

  Stream<List<VideoSummaryModel>> watchUserVideos(String uid) {
    var query = _firestore
        .collection(AppConstants.videosCollection)
        .where('authorId', isEqualTo: uid);
    if (_currentUid() != uid) {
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
      await _firestore.runTransaction((tx) async {
        operation = 'get profiles/$targetUid';
        final target = await tx.get(profiles.doc(targetUid));
        if (follow && !target.exists)
          throw StateError('Tài khoản không còn tồn tại.');
        // Read before writes: the deterministic document IDs make this idempotent.
        operation = 'get ${following.path}';
        await tx.get(following);
        operation =
            '${follow ? 'set' : 'delete'} ${following.path} + ${follower.path}';
        if (follow) {
          tx.set(following, {'userID': targetUid});
          tx.set(follower, {'userID': currentUid});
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
    try {
      final snapshots = _firestore
          .collection(AppConstants.profilesCollection)
          .doc(uid)
          .collection(relation)
          .snapshots();
      await for (final snapshot in snapshots) {
        yield snapshot.docs.where((doc) => doc.id != 'dump').length;
      }
    } catch (error) {
      debugPrint(
        '[PROFILE_REPO] watchFollowCount path=profiles/$uid/$relation error=$error. Falling back to profile doc counters.',
      );
      try {
        final profileDoc = await _firestore
            .collection(AppConstants.profilesCollection)
            .doc(uid)
            .get();
        if (profileDoc.exists) {
          final data = profileDoc.data();
          final fieldKey = relation == 'followers' ? 'followers' : 'following';
          final count = (data?[fieldKey] as num?)?.toInt() ?? 0;
          yield count;
        } else {
          yield 0;
        }
      } catch (_) {
        yield 0;
      }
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
