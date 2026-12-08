import 'dart:async';
import '../../video_feed/models/video_access.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../../core/providers/firebase_providers.dart';
import '../../video_feed/models/video_model.dart';

final savedTechniquesRepositoryProvider = Provider<SavedTechniquesRepository>((
  ref,
) {
  return SavedTechniquesRepository(firestore: ref.watch(firestoreProvider));
});

final savedTechniquesStreamProvider =
    StreamProvider.family<List<VideoModel>, String>((ref, userId) {
      return ref
          .watch(savedTechniquesRepositoryProvider)
          .watchSavedTechniques(userId);
    });

final isTechniqueSavedProvider =
    StreamProvider.family<bool, ({String userId, String videoId})>((ref, arg) {
      return ref
          .watch(savedTechniquesRepositoryProvider)
          .watchIsSaved(arg.userId, arg.videoId);
    });

/// Repository quản lý Kho Kỹ Thuật (Lưu video bài học / kỹ thuật nông nghiệp)
class SavedTechniquesRepository {
  final FirebaseFirestore _firestore;

  SavedTechniquesRepository({required this._firestore});

  Stream<List<VideoModel>> watchSavedTechniques(String userId) =>
      watchSavedEntries(userId).map(
        (entries) => [
          for (final entry in entries)
            if (entry.video != null) entry.video!,
        ],
      );

  Stream<List<SavedTechniqueEntry>> watchSavedEntries(String userId) {
    if (userId.isEmpty) return Stream.value([]);
    return Stream<List<SavedTechniqueEntry>>.multi((controller) {
      var sources = <StreamSubscription<dynamic>>[];
      final entries = <String, SavedTechniqueEntry>{};
      var order = <String>[];
      var generation = 0;
      void emit() => controller.add([
        for (final id in order)
          entries[id] ??
              SavedTechniqueEntry(id: id, message: 'Đang tải video…'),
      ]);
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
    await _firestore
        .collection('users')
        .doc(userId)
        .collection('saved_techniques')
        .doc(videoId)
        .delete();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('saved_tech_${userId}_$videoId', false);
  }

  /// Check video đã được lưu hay chưa
  Stream<bool> watchIsSaved(String userId, String videoId) {
    if (userId.isEmpty || videoId.isEmpty) return Stream.value(false);
    return _firestore
        .collection('users')
        .doc(userId)
        .collection('saved_techniques')
        .doc(videoId)
        .snapshots()
        .map((doc) => doc.exists);
  }

  /// Toggle lưu / bỏ lưu kỹ thuật (Lưu cả Firestore & SharedPreferences)
  Future<bool> toggleSaveTechnique({
    required String userId,
    required VideoModel video,
  }) async {
    if (userId.isEmpty) return false;

    final ref = _firestore
        .collection('users')
        .doc(userId)
        .collection('saved_techniques')
        .doc(video.videoId);

    final prefs = await SharedPreferences.getInstance();
    final localKey = 'saved_tech_${userId}_${video.videoId}';

    final doc = await ref.get();
    if (doc.exists) {
      await ref.delete();
      await prefs.setBool(localKey, false);
      return false; // đã bỏ lưu
    } else {
      await ref.set({
        'videoId': video.videoId,
        'title': video.description,
        'crop': video.crop,
        'growthStage': video.growthStage,
        'savedAt': DateTime.now().millisecondsSinceEpoch,
      });
      await prefs.setBool(localKey, true);
      return true; // đã lưu
    }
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
      return ref
          .watch(savedTechniquesRepositoryProvider)
          .watchSavedEntries(uid);
    });
