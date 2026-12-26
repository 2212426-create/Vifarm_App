import 'dart:async';
import '../../video_feed/models/video_access.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../../core/providers/firebase_providers.dart';
import '../../video_feed/models/video_model.dart';
import '../../auth/providers/auth_provider.dart';

final savedTechniquesRepositoryProvider = Provider<SavedTechniquesRepository>((
  ref,
) {
  return SavedTechniquesRepository(firestore: ref.watch(firestoreProvider));
});

final savedTechniquesStreamProvider = StreamProvider.autoDispose
    .family<List<VideoModel>, String>((ref, userId) {
      if (ref.watch(currentUserProvider.select((u) => u?.uid)) != userId) {
        return Stream.error(StateError('Phiên đăng nhập đã thay đổi.'));
      }
      return ref
          .watch(savedTechniquesRepositoryProvider)
          .watchSavedTechniques(userId);
    });

final isTechniqueSavedProvider = StreamProvider.autoDispose
    .family<bool, ({String userId, String videoId})>((ref, arg) {
      if (ref.watch(currentUserProvider.select((u) => u?.uid)) != arg.userId) {
        return Stream.value(false);
      }
      return ref
          .watch(savedTechniquesRepositoryProvider)
          .watchIsSaved(arg.userId, arg.videoId);
    });

/// Repository quản lý Kho Kỹ Thuật (Lưu video bài học / kỹ thuật nông nghiệp)
class SavedTechniquesRepository {
  final FirebaseFirestore _firestore;
  final String? Function() _currentUid;
  final Map<(String, String), Future<bool>> _toggles = {};
  final Map<(String, String), Future<bool>> _writes = {};

  SavedTechniquesRepository({
    required this._firestore,
    String? Function()? currentUid,
  }) : _currentUid =
           currentUid ?? (() => FirebaseAuth.instance.currentUser?.uid);

  void _requireOwner(String userId) {
    if (userId.isEmpty || _currentUid() != userId) {
      throw StateError('Phiên đăng nhập đã thay đổi.');
    }
  }

  Stream<List<VideoModel>> watchSavedTechniques(String userId) =>
      watchSavedEntries(userId).map(
        (entries) => [
          for (final entry in entries)
            if (entry.video != null) entry.video!,
        ],
      );

  Stream<List<SavedTechniqueEntry>> watchSavedEntries(String userId) {
    if (userId.isEmpty) return Stream.value([]);
    if (_currentUid() != userId)
      return Stream.error(StateError('Phiên đăng nhập đã thay đổi.'));
    return Stream<List<SavedTechniqueEntry>>.multi((controller) {
      var sources = <StreamSubscription<dynamic>>[];
      final entries = <String, SavedTechniqueEntry>{};
      var order = <String>[];
      var generation = 0;
      void emit() {
        if (_currentUid() != userId) {
          controller.addError(StateError('Phiên đăng nhập đã thay đổi.'));
          return;
        }
        controller.add([
          for (final id in order)
            entries[id] ??
                SavedTechniqueEntry(id: id, message: 'Đang tải video…'),
        ]);
      }

      final saved = _firestore
          .collection('users')
          .doc(userId)
          .collection('saved_techniques')
          .orderBy('savedAt', descending: true)
          .snapshots()
          .listen((snapshot) async {
            final current = ++generation;
            final previous = sources;
            sources = [];
            entries.clear();
            order = snapshot.docs.map((doc) => doc.id).toList();
            emit();
            for (final sub in previous) {
              await sub.cancel();
            }
            if (current != generation) return;
            if (_currentUid() != userId) return;
            for (final id in order) {
              sources.add(
                _firestore
                    .collection('videos')
                    .doc(id)
                    .snapshots()
                    .listen(
                      (doc) {
                        if (current != generation) return;
                        final data = doc.data();
                        if (data == null) {
                          entries[id] = SavedTechniqueEntry(
                            id: id,
                            message: 'Video nguồn đã xóa hoặc không tồn tại.',
                          );
                        } else {
                          try {
                            final access = videoAccess(data, userId);
                            entries[id] = access == VideoAccess.allowed
                                ? SavedTechniqueEntry(
                                    id: id,
                                    video: VideoModel.fromMap(data, doc.id),
                                  )
                                : SavedTechniqueEntry(
                                    id: id,
                                    message: videoAccessMessage(access),
                                  );
                          } catch (_) {
                            entries[id] = SavedTechniqueEntry(
                              id: id,
                              message:
                                  'Dữ liệu video nguồn không hợp lệ. Vui lòng thử lại.',
                            );
                          }
                        }
                        emit();
                      },
                      onError: (Object error) {
                        if (current != generation) return;
                        entries[id] = SavedTechniqueEntry(
                          id: id,
                          message:
                              error is FirebaseException &&
                                  error.code == 'permission-denied'
                              ? 'Bạn không có quyền xem video nguồn.'
                              : 'Không tải được video. Vui lòng thử lại.',
                        );
                        emit();
                      },
                    ),
              );
            }
          }, onError: controller.addError);
      controller.onCancel = () async {
        ++generation;
        await saved.cancel();
        for (final sub in sources) {
          await sub.cancel();
        }
      };
    });
  }

  Future<void> removeSavedTechnique(String userId, String videoId) async {
    await _enqueue(userId, videoId, false);
  }

  Future<bool> setSavedTechnique({
    required String userId,
    required String videoId,
    required bool saved,
  }) => _enqueue(userId, videoId, saved);

  Future<bool> _enqueue(String userId, String videoId, bool? desired) {
    final key = (userId, videoId);
    final previous = _writes[key];
    late final Future<bool> pending;
    pending =
        (() async {
          if (previous != null) {
            try {
              await previous;
            } catch (_) {
              /* A later explicit intent may retry. */
            }
          }
          _requireOwner(userId);
          return _write(userId, videoId, desired);
        })().whenComplete(() {
          if (identical(_writes[key], pending)) _writes.remove(key);
        });
    _writes[key] = pending;
    return pending;
  }

  /// Check video đã được lưu hay chưa
  Stream<bool> watchIsSaved(String userId, String videoId) {
    if (userId.isEmpty || videoId.isEmpty) return Stream.value(false);
    if (_currentUid() != userId)
      return Stream.error(StateError('Phiên đăng nhập đã thay đổi.'));
    return _firestore
        .collection('users')
        .doc(userId)
        .collection('saved_techniques')
        .doc(videoId)
        .snapshots()
        .map((doc) {
          _requireOwner(userId);
          return doc.exists;
        });
  }

  /// Toggle lưu / bỏ lưu kỹ thuật (Lưu cả Firestore & SharedPreferences)
  Future<bool> toggleSaveTechnique({
    required String userId,
    required VideoModel video,
  }) {
    if (userId.isEmpty) return Future.value(false);
    final key = (userId, video.videoId);
    return _toggles.putIfAbsent(
      key,
      () => _enqueue(userId, video.videoId, null).whenComplete(() {
        _toggles.remove(key);
      }),
    );
  }

  Future<bool> _write(String userId, String videoId, bool? desired) async {
    _requireOwner(userId);

    final ref = _firestore
        .collection('users')
        .doc(userId)
        .collection('saved_techniques')
        .doc(videoId);

    final prefs = await SharedPreferences.getInstance();
    final localKey = 'saved_tech_${userId}_$videoId';

    final saved = await _firestore.runTransaction<bool>((transaction) async {
      final doc = await transaction.get(ref);
      _requireOwner(userId);
      final target = desired ?? !doc.exists;
      if (!target) {
        if (doc.exists) transaction.delete(ref);
        return false;
      }
      final source = await transaction.get(
        _firestore.collection('videos').doc(videoId),
      );
      _requireOwner(userId);
      if (source.data() == null ||
          videoAccess(source.data()!, null) != VideoAccess.allowed) {
        throw StateError('Video không còn được phép lưu.');
      }
      // Store only the reference. Source content is read with current access.
      if (!doc.exists) {
        transaction.set(ref, {
          'videoId': videoId,
          'savedAt': DateTime.now().millisecondsSinceEpoch,
        });
      }
      return true;
    });
    _requireOwner(userId);
    await prefs.setBool(localKey, saved);
    return saved;
  }
}

/// Unavailable entries carry only a reference and a safe state, never snapshots of private content.
class SavedTechniqueEntry {
  final String id;
  final VideoModel? video;
  final String? message;
  const SavedTechniqueEntry({required this.id, this.video, this.message});
}

final savedTechniqueEntriesProvider = StreamProvider.autoDispose
    .family<List<SavedTechniqueEntry>, String>((ref, uid) {
      if (ref.watch(currentUserProvider.select((u) => u?.uid)) != uid) {
        return Stream.error(StateError('Phiên đăng nhập đã thay đổi.'));
      }
      return ref
          .watch(savedTechniquesRepositoryProvider)
          .watchSavedEntries(uid);
    });
