import 'dart:async';
import 'dart:math' as math;
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:video_player/video_player.dart';

import '../../auth/providers/auth_provider.dart';
import '../constants/video_feed_constants.dart';
import '../models/video_model.dart';
import '../providers/video_provider.dart';
import '../services/video_controller_pool.dart';
import '../utils/video_media_url.dart';

/// Trạng thái hoạt ảnh trái tim khi double tap
class FloatingHeart {
  final UniqueKey key;
  final Offset position;
  final double rotation;

  FloatingHeart({
    required this.key,
    required this.position,
    required this.rotation,
  });
}

/// Widget phát Video sử dụng [VideoControllerPool] giới hạn tài nguyên (WP6)
/// và hiển thị thumbnail tối ưu trong lúc chờ khung hình đầu tiên (WP7).
class VideoPlayerWidget extends ConsumerStatefulWidget {
  final VideoModel video;

  /// Nếu true, tự mượn & phát qua pool ngay khi widget mount (dùng cho SingleVideoScreen).
  final bool autoPlay;

  const VideoPlayerWidget({
    super.key,
    required this.video,
    this.autoPlay = false,
  });

  @override
  ConsumerState<VideoPlayerWidget> createState() => _VideoPlayerWidgetState();
}

class _VideoPlayerWidgetState extends ConsumerState<VideoPlayerWidget>
    with SingleTickerProviderStateMixin {
  VideoControllerPool? _pool;
  FeedVideoController? _attachedController;
  Timer? _progressTimer;
  bool _hasLoggedWatch = false;
  bool _hasLogged3sWatch = false;
  bool _hasLoggedComplete = false;
  int _activePlaySeconds = 0;
  final List<FloatingHeart> _hearts = [];

  @override
  void initState() {
    super.initState();
    if (widget.autoPlay) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _pool ??= ref.read(videoControllerPoolProvider);
        _pool!.acquireExternalVideo(widget.video, autoPlay: true);
      });
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _pool ??= ref.read(videoControllerPoolProvider);
  }

  @override
  void didUpdateWidget(covariant VideoPlayerWidget oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.video.videoId != widget.video.videoId) {
      _detachControllerListener();
      _resetWatchMetrics();
      if (widget.autoPlay && _pool != null) {
        _pool!.releaseExternalVideo(oldWidget.video.videoId);
        _pool!.acquireExternalVideo(widget.video, autoPlay: true);
      }
    } else if (!widget.autoPlay &&
        !VideoMediaUrl.isPubliclyPlayable(widget.video)) {
      // Thu hồi tức thì nếu metadata chuyển sang copyright_restricted / không công khai
      _pool?.evictVideo(widget.video.videoId);
    }
  }

  void _resetWatchMetrics() {
    _progressTimer?.cancel();
    _progressTimer = null;
    _hasLoggedWatch = false;
    _hasLogged3sWatch = false;
    _hasLoggedComplete = false;
    _activePlaySeconds = 0;
  }

  void _attachControllerListener(FeedVideoController? controller) {
    if (identical(_attachedController, controller)) return;
    _detachControllerListener();
    _attachedController = controller;
    _attachedController?.addListener(_onControllerChanged);
  }

  void _detachControllerListener() {
    _attachedController?.removeListener(_onControllerChanged);
    _attachedController = null;
  }

  void _onControllerChanged() {
    if (!mounted) return;
    _syncWatchTimer();
    setState(() {});
  }

  void _syncWatchTimer() {
    final pool = _pool;
    final controller = _attachedController;
    final isActive = pool != null &&
        pool.activeVideoId == widget.video.videoId &&
        pool.isFeedVisible &&
        pool.isAppResumed;
    final isPlaying = controller != null &&
        controller.isInitialized &&
        controller.isPlaying;

    if (isActive && isPlaying) {
      _trackWatchOnce();
      _progressTimer ??= Timer.periodic(
        VideoFeedConstants.watchProgressPollInterval,
        (_) => _onProgressTick(),
      );
    } else {
      _progressTimer?.cancel();
      _progressTimer = null;
    }
  }

  void _onProgressTick() {
    if (!mounted) return;
    final controller = _attachedController;
    final pool = _pool;
    if (controller == null ||
        pool == null ||
        !controller.isInitialized ||
        !controller.isPlaying ||
        pool.activeVideoId != widget.video.videoId) {
      return;
    }

    _activePlaySeconds++;
    if (ref.read(isLocalDemoModeProvider)) return;
    final user = ref.read(currentUserProvider);
    if (user == null) return;

    if (!_hasLogged3sWatch &&
        _activePlaySeconds >= VideoFeedConstants.watchLogThresholdSeconds) {
      _hasLogged3sWatch = true;
      final repo = ref.read(videoRepositoryProvider);
      repo.markVideoAsWatched(user.uid, widget.video.videoId);
      repo.logRecSysInteraction(
        userId: user.uid,
        videoId: widget.video.videoId,
        playTimeMs: _activePlaySeconds * 1000,
        isLike: false,
      );
      repo.recordInterest(
        tags: widget.video.hashtags,
        currentUid: user.uid,
        weight: 1,
      );
    }

    final durationMs = controller.duration.inMilliseconds;
    if (durationMs > 0 && !_hasLoggedComplete) {
      final progress = controller.position.inMilliseconds / durationMs;
      if (progress >= VideoFeedConstants.completeWatchProgressRatio) {
        _hasLoggedComplete = true;
        ref.read(videoRepositoryProvider).recordInterest(
              tags: widget.video.hashtags,
              currentUid: user.uid,
              weight: 2,
            );
      }
    }
  }

  void _trackWatchOnce() {
    if (_hasLoggedWatch) return;
    _hasLoggedWatch = true;
    if (ref.read(isLocalDemoModeProvider)) return;
    if (!VideoMediaUrl.isPubliclyPlayable(widget.video)) return;

    final repo = ref.read(videoRepositoryProvider);
    repo.incrementWatchCount(
      videoId: widget.video.videoId,
      authorId: widget.video.authorId,
    );

    final isDalatCampaign = widget.video.location == 'Da Lat' ||
        widget.video.hashtags.any((tag) => const ['dalat', 'dalatdulich', 'khamphadalat']
            .contains(tag.toLowerCase().replaceAll('#', '')));
    if (isDalatCampaign) {
      repo.recordCampaignView(widget.video.videoId);
    }
  }

  @override
  void dispose() {
    _progressTimer?.cancel();
    _detachControllerListener();
    if (widget.autoPlay && _pool != null) {
      try {
        _pool!.releaseExternalVideo(widget.video.videoId);
      } catch (_) {}
    }
    super.dispose();
  }

  void _handleTap() {
    final pool = _pool;
    final controller = _attachedController;
    if (pool == null || controller == null || !controller.isInitialized) return;
    if (pool.activeVideoId != widget.video.videoId) return;
    pool.toggleUserPlayPause();
  }

  void _handleDoubleTap(Offset localPosition) {
    HapticFeedback.mediumImpact();

    final randomAngle = (math.Random().nextDouble() * 40 - 20) * math.pi / 180;
    final newHeart = FloatingHeart(
      key: UniqueKey(),
      position: localPosition,
      rotation: randomAngle,
    );

    setState(() {
      _hearts.add(newHeart);
    });

    Future.delayed(const Duration(milliseconds: 700), () {
      if (mounted) {
        setState(() {
          _hearts.removeWhere((heart) => heart.key == newHeart.key);
        });
      }
    });

    _likeVideoIfNotAlready();
  }

  Future<void> _likeVideoIfNotAlready() async {
    final currentUser = ref.read(currentUserProvider);
    if (currentUser == null) return;

    final likesState =
        ref.read(videoLikesStateProvider(widget.video.videoId)).valueOrNull;
    final likedUsers = likesState?['users'] as Map<String, dynamic>? ?? {};
    final isAlreadyLiked = likedUsers[currentUser.uid] == true;

    if (!isAlreadyLiked) {
      final userProfile = ref.read(currentUserProfileProvider).valueOrNull;
      final username =
          userProfile?.username ?? currentUser.email?.split('@')[0] ?? '';
      await ref.read(videoRepositoryProvider).toggleLike(
            videoId: widget.video.videoId,
            authorId: widget.video.authorId,
            currentUid: currentUser.uid,
            isLiked: true,
            currentUsername: username,
          );
    }
  }

  Widget _buildPosterFallback() {
    final thumbUrl = VideoMediaUrl.resolveThumbnailUrl(widget.video);
    return ColoredBox(
      color: Colors.black,
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (thumbUrl.isNotEmpty)
            CachedNetworkImage(
              imageUrl: thumbUrl,
              fit: BoxFit.cover,
              fadeInDuration: Duration.zero,
              placeholder: (context, url) => const ColoredBox(color: Colors.black),
              errorWidget: (context, url, error) => const ColoredBox(color: Colors.black),
            ),
          const Center(
            child: CircularProgressIndicator(
              strokeWidth: 2,
              valueColor: AlwaysStoppedAnimation<Color>(Colors.white70),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final pool = ref.watch(videoControllerPoolProvider);
    _pool = pool;

    final controller = pool.getController(widget.video.videoId);
    _attachControllerListener(controller);

    final isInitialized = pool.isVideoInitialized(widget.video.videoId);
    final hasError = pool.hasVideoError(widget.video.videoId);
    final isActive = pool.activeVideoId == widget.video.videoId;
    final rawController = controller?.rawController;

    // Đồng bộ timer khi chuyển trang hoặc quay lại feed
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _syncWatchTimer();
    });

    if (!widget.autoPlay && !VideoMediaUrl.isPubliclyPlayable(widget.video)) {
      return const ColoredBox(
        color: Colors.black,
        child: Center(
          child: Icon(Icons.visibility_off_outlined, color: Colors.white54, size: 48),
        ),
      );
    }

    return Stack(
      fit: StackFit.expand,
      children: [
        GestureDetector(
          onTap: _handleTap,
          onDoubleTapDown: (details) => _handleDoubleTap(details.localPosition),
          child: isInitialized && controller != null
              ? (rawController != null
                  ? Center(
                      child: AspectRatio(
                        aspectRatio: controller.aspectRatio,
                        child: VideoPlayer(rawController),
                      ),
                    )
                  : const ColoredBox(color: Colors.black))
              : (hasError
                  ? const ColoredBox(
                      color: Colors.black,
                      child: Center(
                        child: Icon(
                          Icons.error_outline,
                          color: Colors.white54,
                          size: 44,
                        ),
                      ),
                    )
                  : _buildPosterFallback()),
        ),

        // Icon Play khi người dùng tự tạm dừng video đang xem
        if (isInitialized &&
            controller != null &&
            isActive &&
            pool.userPaused &&
            !controller.isPlaying)
          Align(
            alignment: Alignment.center,
            child: IgnorePointer(
              child: Semantics(
                label: 'Phát video',
                button: true,
                child: Container(
                  padding: const EdgeInsets.all(16),
                  decoration: const BoxDecoration(
                    color: Colors.black45,
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(
                    Icons.play_arrow,
                    size: 50,
                    color: Colors.white,
                  ),
                ),
              ),
            ),
          ),

        // Vòng xoay tải khi video đang buffer giữa chừng
        if (isInitialized && controller != null && controller.isBuffering)
          const Align(
            alignment: Alignment.center,
            child: CircularProgressIndicator(
              valueColor: AlwaysStoppedAnimation<Color>(Colors.white70),
            ),
          ),

        // Thanh tiến trình phát ở cuối video
        if (isInitialized && rawController != null)
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: VideoProgressIndicator(
              rawController,
              allowScrubbing: true,
              colors: const VideoProgressColors(
                playedColor: Colors.white70,
                bufferedColor: Colors.white10,
                backgroundColor: Colors.transparent,
              ),
            ),
          ),

        // Hoạt ảnh trái tim khi Double Tap
        ..._hearts.map((heart) {
          return Positioned(
            left: heart.position.dx - 50,
            top: heart.position.dy - 50,
            child: RepaintBoundary(
              child: TweenAnimationBuilder<double>(
                key: heart.key,
                duration: const Duration(milliseconds: 700),
                tween: Tween<double>(begin: 0.0, end: 1.0),
                builder: (context, value, child) {
                  double scale = 1.0;
                  double opacity = 1.0;
                  double translateUp = 0.0;

                  if (value < 0.3) {
                    scale = (value / 0.3) * 1.3;
                    opacity = value / 0.3;
                  } else {
                    scale = 1.3 - ((value - 0.3) / 0.7) * 0.5;
                    opacity = 1.0 - (value - 0.3) / 0.7;
                    translateUp = ((value - 0.3) / 0.7) * -120;
                  }

                  return Opacity(
                    opacity: opacity.clamp(0.0, 1.0),
                    child: Transform.translate(
                      offset: Offset(0, translateUp),
                      child: Transform.rotate(
                        angle: heart.rotation * (value * 1.5),
                        child: Transform.scale(
                          scale: scale.clamp(0.0, 2.0),
                          child: const Icon(
                            Icons.favorite,
                            size: 100,
                            color: Color(0xFFFE2C55),
                          ),
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
          );
        }),
      ],
    );
  }
}
