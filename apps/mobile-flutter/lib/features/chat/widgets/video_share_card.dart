import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../../core/providers/firebase_providers.dart';
import '../../../shared/widgets/safe_image.dart';
import '../../video_feed/models/video_access.dart';
import '../../video_feed/models/video_model.dart';
import '../providers/chat_provider.dart';

final sharedVideoProvider = StreamProvider.autoDispose
    .family<DocumentSnapshot<Map<String, dynamic>>, String>((ref, id) {
      return ref
          .watch(firestoreProvider)
          .collection('videos')
          .doc(id)
          .snapshots(includeMetadataChanges: true);
    });

/// Resolve the canonical document before displaying any shared metadata.
class VideoShareCard extends ConsumerWidget {
  final String videoId;
  final String? roomId;
  const VideoShareCard({super.key, required this.videoId, this.roomId});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    Widget state(String message, {bool retry = false}) => SizedBox(
      width: 220,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(message),
            if (retry)
              TextButton(
                onPressed: () => ref.invalidate(sharedVideoProvider(videoId)),
                child: const Text('Thử lại'),
              ),
          ],
        ),
      ),
    );
    if (videoId.trim().isEmpty || videoId.contains('/')) {
      return state('Dữ liệu chia sẻ video không hợp lệ.');
    }
    final snapshot = ref.watch(sharedVideoProvider(videoId));
    return Card(
      clipBehavior: Clip.antiAlias,
      child: snapshot.when(
        loading: () => const SizedBox(
          width: 220,
          height: 140,
          child: Center(child: CircularProgressIndicator()),
        ),
        error: (error, _) => state(
          error is FirebaseException && error.code == 'permission-denied'
              ? 'Bạn không có quyền xem video này.'
              : 'Không tải được video. Kiểm tra kết nối.',
          retry: true,
        ),
        data: (doc) {
          final data = doc.data();
          if (data == null) return state('Video đã bị xóa hoặc không tồn tại.');
          final access = videoAccess(
            data,
            ref.watch(authStateProvider).valueOrNull?.uid,
          );
          if (access != VideoAccess.allowed) {
            return state(videoAccessMessage(access));
          }
          final video = VideoModel.fromMap(data, doc.id);
          if (video.videoUri.isEmpty) {
            return state('Dữ liệu video không hợp lệ.');
          }
          final author = ref
              .watch(chatProfileProvider(video.authorId))
              .valueOrNull;
          return SizedBox(
            width: 220,
            child: InkWell(
              onTap: () =>
                  context.push('/video/${Uri.encodeComponent(doc.id)}'),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Stack(
                    alignment: Alignment.center,
                    children: [
                      SafeImage(
                        imageUrl: video.thumbnailUri,
                        width: 220,
                        height: 170,
                        fit: BoxFit.cover,
                        placeholderIcon: Icons.video_library_outlined,
                      ),
                      const CircleAvatar(
                        backgroundColor: Colors.black54,
                        child: Icon(
                          Icons.play_arrow_rounded,
                          color: Colors.white,
                        ),
                      ),
                    ],
                  ),
                  Padding(
                    padding: const EdgeInsets.all(12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          video.description.isEmpty
                              ? 'Video ViFarm'
                              : video.description,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                        const SizedBox(height: 6),
                        Text(
                          author?.username.isNotEmpty == true
                              ? author!.username
                              : video.username,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}
