import 'package:toptop_flutter/core/router/auth_navigation.dart';
import 'feed_author_avatar.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/app_theme.dart';
import '../../auth/providers/auth_provider.dart';
import '../../saved_techniques/repositories/saved_techniques_repository.dart';
import '../models/video_model.dart';
import '../providers/video_provider.dart';
import '../services/volume_sync_service.dart';
import '../../../shared/widgets/share_button.dart';
import '../../../shared/widgets/universal_share_bottom_sheet.dart';
import '../../comments/widgets/comment_bottom_sheet.dart';

/// Sidebar chứa các nút tương tác (Avatar, Like, Bình luận, Lưu kỹ thuật, Chia sẻ, Tắt/Bật âm)
class VideoActionBar extends ConsumerStatefulWidget {
  final VideoModel video;

  const VideoActionBar({super.key, required this.video});

  @override
  ConsumerState<VideoActionBar> createState() => _VideoActionBarState();
}

class _VideoActionBarState extends ConsumerState<VideoActionBar> {
  VideoModel get video => widget.video;
  bool? _savedIntent;
  bool _bookmarkPending = false;
  int _bookmarkRevision = 0;

  @override
  void didUpdateWidget(covariant VideoActionBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.video.videoId != video.videoId) {
      _bookmarkRevision++;
      _savedIntent = null;
      _bookmarkPending = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(currentUserProvider, (previous, next) {
      if (previous?.uid != next?.uid) {
        setState(() {
          _bookmarkRevision++;
          _savedIntent = null;
          _bookmarkPending = false;
        });
      }
    });
    return Positioned(
      right: 12,
      bottom: 50,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          FeedAuthorAvatar(
            key: ValueKey(video.authorId),
            authorId: video.authorId,
          ),

          // 2. Nút Thích (Like)
          Consumer(
            builder: (context, ref, child) {
              final currentUser = ref.watch(currentUserProvider);
              final userProfile = ref
                  .watch(currentUserProfileProvider)
                  .valueOrNull;
              final likesState = ref.watch(
                videoLikesStateProvider(video.videoId),
              );
              final likesCount =
                  likesState.valueOrNull?['count'] as int? ?? video.totalLikes;
              final likedUsers =
                  likesState.valueOrNull?['users'] as Map<String, dynamic>? ??
                  {};
              final isLiked =
                  currentUser != null && likedUsers[currentUser.uid] == true;

              return _buildActionButton(
                icon: Icon(
                  Icons.favorite,
                  color: isLiked ? AppTheme.primaryColor : Colors.white,
                  size: 34,
                ),
                label: _formatCount(likesCount),
                onTap: () async {
                  HapticFeedback.lightImpact();
                  if (currentUser == null) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                        content: Text('Vui lòng đăng nhập để thích video!'),
                      ),
                    );
                    requestAuthentication(context);
                    return;
                  }
                  final targetState = !isLiked;
                  debugPrint(
                    '[LIKE_TAP] LIKE_BUTTON_TAP videoId=${video.videoId}, currentUid=${currentUser.uid}',
                  );
                  debugPrint('[LIKE_TAP] CURRENT_STATE isLiked=$isLiked');
                  debugPrint(
                    '[LIKE_TAP] DESIRED_STATE targetState=$targetState',
                  );

                  final username =
                      userProfile?.username ??
                      currentUser.email?.split('@')[0] ??
                      '';
                  try {
                    await ref
                        .read(videoRepositoryProvider)
                        .toggleLike(
                          videoId: video.videoId,
                          authorId: video.authorId,
                          currentUid: currentUser.uid,
                          isLiked: targetState,
                          currentUsername: username,
                        );

                    debugPrint(
                      '[LIKE_TAP] UI_STATE_UPDATED videoId=${video.videoId}, targetState=$targetState',
                    );

                    ref
                        .read(videoRepositoryProvider)
                        .logRecSysInteraction(
                          userId: currentUser.uid,
                          videoId: video.videoId,
                          playTimeMs: 0,
                          isLike: targetState,
                        );
                  } catch (e) {
                    debugPrint('[LIKE_TAP] TRANSACTION_FAILED error=$e');
                    if (context.mounted) {
                      String msg =
                          'Không thể cập nhật lượt thích. Vui lòng thử lại sau.';
                      if (e is FirebaseException) {
                        if (e.code == 'permission-denied') {
                          msg = 'Chưa được cấp quyền cập nhật lượt thích.';
                        } else if (e.code == 'unauthenticated') {
                          msg = 'Vui lòng đăng nhập lại để thích video.';
                        } else if (e.code == 'unavailable') {
                          msg = 'Máy chủ tạm thời bận. Vui lòng thử lại sau.';
                        } else if (e.code == 'network-request-failed') {
                          msg =
                              'Không thể kết nối mạng. Vui lòng kiểm tra internet.';
                        }
                      }
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text(msg),
                          duration: const Duration(seconds: 2),
                        ),
                      );
                    }
                  }
                },
              );
            },
          ),
          const SizedBox(height: 16),

          // 3. Nút Bình luận
          Consumer(
            builder: (context, ref, child) {
              final currentUser = ref.watch(currentUserProvider);
              final commentsCount =
                  ref
                      .watch(videoCommentsCountProvider(video.videoId))
                      .valueOrNull ??
                  video.totalComments;

              return _buildActionButton(
                icon: const Icon(Icons.comment, color: Colors.white, size: 32),
                label: _formatCount(commentsCount),
                onTap: () {
                  HapticFeedback.lightImpact();
                  if (currentUser == null) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                        content: Text('Vui lòng đăng nhập để bình luận!'),
                      ),
                    );
                    requestAuthentication(context);
                    return;
                  }
                  _showCommentsBottomSheet(
                    context,
                    video.videoId,
                    video.authorId,
                  );
                },
              );
            },
          ),
          const SizedBox(height: 16),

          // 4. Nút "Lưu video" (Bookmark icon)
          Consumer(
            builder: (context, ref, child) {
              final currentUser = ref.watch(currentUserProvider);
              final canonicalSaved = currentUser != null
                  ? ref
                            .watch(
                              isTechniqueSavedProvider((
                                userId: currentUser.uid,
                                videoId: video.videoId,
                              )),
                            )
                            .valueOrNull ??
                        false
                  : false;
              final isSaved = _savedIntent ?? canonicalSaved;
              if (currentUser != null) {
                ref.listen(
                  isTechniqueSavedProvider((
                    userId: currentUser.uid,
                    videoId: video.videoId,
                  )),
                  (_, next) {
                    if (!_bookmarkPending &&
                        _savedIntent != null &&
                        next.valueOrNull == _savedIntent &&
                        mounted) {
                      setState(() => _savedIntent = null);
                    }
                  },
                );
              }

              return _buildActionButton(
                icon: Icon(
                  isSaved ? Icons.bookmark : Icons.bookmark_border,
                  color: isSaved ? AppTheme.secondaryColor : Colors.white,
                  size: 32,
                ),
                label: isSaved ? 'Đã lưu' : 'Lưu',
                onTap: () async {
                  HapticFeedback.lightImpact();
                  if (currentUser == null) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                        content: Text('Vui lòng đăng nhập để lưu video!'),
                      ),
                    );
                    requestAuthentication(context);
                    return;
                  }

                  final revision = ++_bookmarkRevision;
                  final desired = !isSaved;
                  setState(() {
                    _savedIntent = desired;
                    _bookmarkPending = true;
                  });
                  try {
                    final saved = await ref
                        .read(savedTechniquesRepositoryProvider)
                        .setSavedTechnique(
                          userId: currentUser.uid,
                          videoId: video.videoId,
                          saved: desired,
                        );

                    if (context.mounted &&
                        revision == _bookmarkRevision &&
                        ref.read(currentUserProvider)?.uid == currentUser.uid) {
                      setState(() {
                        _bookmarkPending = false;
                        if (ref
                                .read(
                                  isTechniqueSavedProvider((
                                    userId: currentUser.uid,
                                    videoId: video.videoId,
                                  )),
                                )
                                .valueOrNull ==
                            saved) {
                          _savedIntent = null;
                        }
                      });
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text(
                            saved
                                ? 'Đã lưu video thành công!'
                                : 'Đã bỏ lưu video!',
                          ),
                        ),
                      );
                    }
                  } catch (_) {
                    if (context.mounted &&
                        revision == _bookmarkRevision &&
                        ref.read(currentUserProvider)?.uid == currentUser.uid) {
                      setState(() {
                        _savedIntent = null;
                        _bookmarkPending = false;
                      });
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                          content: Text(
                            'Không cập nhật được trạng thái lưu. Vui lòng thử lại.',
                          ),
                        ),
                      );
                    }
                  }
                },
              );
            },
          ),
          const SizedBox(height: 16),

          // 5. Nút Chia sẻ
          ShareButton(
            content: ShareContentModel.fromVideo(video),
            isVideoOverlay: true,
            iconSize: 28,
          ),
          const SizedBox(height: 16),

          // 6. Nút Bật/Tắt âm
          Consumer(
            builder: (context, ref, child) {
              final isMuted = ref.watch(videoMuteProvider);

              return _buildActionButton(
                icon: Icon(
                  isMuted ? Icons.volume_off : Icons.volume_up,
                  color: Colors.white,
                  size: 28,
                ),
                label: isMuted ? 'Tắt' : 'Mở',
                onTap: () {
                  HapticFeedback.lightImpact();
                  final nextMute = !isMuted;
                  ref.read(videoMuteProvider.notifier).state = nextMute;
                  ref.read(volumeSyncServiceProvider).setMute(nextMute);
                },
              );
            },
          ),
        ],
      ),
    );
  }

  Widget _buildActionButton({
    required Widget icon,
    required String label,
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            padding: const EdgeInsets.all(4),
            decoration: const BoxDecoration(
              shape: BoxShape.circle,
              boxShadow: [
                BoxShadow(
                  color: Colors.black26,
                  blurRadius: 4,
                  offset: Offset(0, 1),
                ),
              ],
            ),
            child: icon,
          ),
          const SizedBox(height: 2),
          Text(
            label,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 11,
              fontWeight: FontWeight.w500,
              shadows: [
                Shadow(
                  blurRadius: 4,
                  color: Colors.black54,
                  offset: Offset(0, 1),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  String _formatCount(int count) {
    if (count >= 1000000) {
      return '${(count / 1000000).toStringAsFixed(1)}M';
    } else if (count >= 1000) {
      return '${(count / 1000).toStringAsFixed(1)}K';
    }
    return count.toString();
  }

  void _showCommentsBottomSheet(
    BuildContext context,
    String videoId,
    String authorId,
  ) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (context) {
        return CommentBottomSheet(videoId: videoId, authorVideoId: authorId);
      },
    );
  }
}
