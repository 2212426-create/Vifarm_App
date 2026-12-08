import 'package:firebase_auth/firebase_auth.dart'
    show User, FirebaseAuthException;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/providers/firebase_providers.dart';
import '../../../core/services/cloudinary_media_service.dart';
import '../../auth/models/profile_model.dart';
import '../../auth/providers/auth_provider.dart';
import '../../video_feed/models/video_summary_model.dart';
import '../repositories/profile_repository.dart';

// Same token lifecycle as Firebase client permissions: wait for restoration and
// invalidate user-scoped reads on sign-out/account changes/token refresh.
final followSessionProvider = StreamProvider<User?>((ref) async* {
  await ref.watch(authStateProvider.future);
  final session = await ref.watch(sessionProvider.future);
  final identity = ref.read(authStateProvider).valueOrNull;
  yield session?.uid == identity?.uid ? identity : null;
});

/// Provider cho ProfileRepository
final profileRepositoryProvider = Provider<ProfileRepository>((ref) {
  return ProfileRepository(
    firestore: ref.watch(firestoreProvider),
    database: ref.watch(realtimeDbProvider),
    cloudinaryService: ref.watch(cloudinaryMediaServiceProvider),
  );
});

/// StreamProvider theo dõi chi tiết hồ sơ người dùng
final userProfileStreamProvider = StreamProvider.family<ProfileModel?, String>((
  ref,
  uid,
) {
  return ref.watch(profileRepositoryProvider).watchProfile(uid);
});

/// StreamProvider theo dõi danh sách video tóm tắt của một người dùng
final userVideosStreamProvider =
    StreamProvider.family<List<VideoSummaryModel>, String>((ref, uid) {
      return ref.watch(profileRepositoryProvider).watchUserVideos(uid);
    });

/// StreamProvider theo dõi mối quan hệ follow giữa hai người dùng
/// Key truyền vào có dạng: "currentUid_targetUid"
final followStatusStreamProvider = StreamProvider.family<bool, String>((
  ref,
  compositeKey,
) {
  final parts = compositeKey.split('_');
  if (parts.length < 2) return Stream.value(false);
  final currentUid = parts[0];
  final targetUid = parts[1];
  return ref
      .watch(profileRepositoryProvider)
      .watchFollowStatus(currentUid: currentUid, targetUid: targetUid);
});

/// FutureProvider lấy danh sách người theo dõi
final followersFutureProvider =
    FutureProvider.family<List<ProfileModel>, String>((ref, uid) {
      return ref.watch(profileRepositoryProvider).getFollowers(uid);
    });

/// FutureProvider lấy danh sách người đang theo dõi
final followingFutureProvider =
    FutureProvider.family<List<ProfileModel>, String>((ref, uid) {
      return ref.watch(profileRepositoryProvider).getFollowing(uid);
    });

final relationshipStatusProvider = StreamProvider.autoDispose
    .family<bool, ({String currentUid, String targetUid})>((ref, ids) async* {
      if (ids.currentUid.isEmpty || ids.targetUid.isEmpty) {
        yield false;
        return;
      }
      final session = await ref.watch(followSessionProvider.future);
      if (session == null || session.uid != ids.currentUid) {
        yield false;
        return;
      }
      yield* ref
          .watch(profileRepositoryProvider)
          .watchFollowStatus(
            currentUid: ids.currentUid,
            targetUid: ids.targetUid,
          );
    });
final followCountProvider = StreamProvider.autoDispose
    .family<int, ({String uid, String relation})>((ref, key) async* {
      if (key.uid.isEmpty) {
        yield 0;
        return;
      }
      yield* ref
          .watch(profileRepositoryProvider)
          .watchFollowCount(key.uid, key.relation);
    });

final connectionListProvider = StreamProvider.autoDispose
    .family<List<ProfileModel>, ({String uid, String relation, int limit})>((
      ref,
      key,
    ) async* {
      final session = await ref.watch(followSessionProvider.future);
      if (session == null) throw FirebaseAuthException(code: 'unauthenticated');
      yield* ref
          .watch(profileRepositoryProvider)
          .watchConnections(key.uid, key.relation, key.limit);
    });
