import 'video_playback_overlay.dart';
import 'dart:math' as math;
import 'package:go_router/go_router.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:video_player/video_player.dart';
import 'package:visibility_detector/visibility_detector.dart';

import '../../../../shared/widgets/bottom_nav_shell.dart';
import '../../auth/providers/auth_provider.dart';
import '../models/video_model.dart';
import '../providers/video_provider.dart';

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

/// Widget phát Video chính, xử lý vòng đời của VideoPlayerController,
/// cử chỉ tap/double-tap, và phát tự động qua VisibilityDetector.
class VideoPlayerWidget extends ConsumerStatefulWidget {
  final VideoModel video;

  /// Nếu true, tự khởi tạo và phát ngay khi widget mount (dùng cho SingleVideoScreen)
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
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  VideoPlayerController? _controller;
  static VideoPlayerController? _playingController;
  GoRouter? _router;
  String? _ownPath;
  bool _pausedByUser = false;
  bool _resumed = true;
  bool _tickerEnabled = true;
  String? _initError;
  bool _isVisible = false;
  bool _hasLoggedWatch = false;
  bool _hasLoggedComplete = false;
  DateTime? _startTime;
  final List<FloatingHeart> _hearts = [];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _isVisible = widget.autoPlay;
    _initController();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _tickerEnabled = TickerMode.of(context);
    final router = GoRouter.maybeOf(context);
    if (_router != router) {
      _router?.routeInformationProvider.removeListener(_syncPlayback);
      _router = router;
      _ownPath = router?.routeInformationProvider.value.uri.path;
      router?.routeInformationProvider.addListener(_syncPlayback);
    }
    _syncPlayback();
  }

  @override
  void didUpdateWidget(covariant VideoPlayerWidget oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.video.videoId != widget.video.videoId ||
        oldWidget.video.videoUri != widget.video.videoUri) {
      _releaseController();
      _pausedByUser = false;
      _hasLoggedWatch = false;
      _hasLoggedComplete = false;
      _hearts.clear();
      _startTime = null;
      _initError = null;
      _isVisible = widget.autoPlay;
      _initController();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _resumed = state == AppLifecycleState.resumed;
    _syncPlayback();
  }

  void _syncPlayback() {
    if (!mounted) return;
    final controller = _controller;
    if (controller == null || !controller.value.isInitialized) return;
    final routeActive =
        _router == null ||
        _router!.routeInformationProvider.value.uri.path == _ownPath;
    final activeNavBranch = ref.read(activeBottomNavIndexProvider);
    final isHomeBranchActive = _ownPath != '/home' || activeNavBranch == 0;

    final shouldPlay =
        _isVisible &&
        _tickerEnabled &&
        routeActive &&
        isHomeBranchActive &&
        _resumed &&
        !_pausedByUser;
    if (shouldPlay) {
      if (_playingController != controller) {
        _playingController?.pause();
        _playingController = controller;
      }
      if (!controller.value.isPlaying) {
        controller.play();
        _startTime ??= DateTime.now();
        _trackWatch();
      }
    } else {
      _checkWatchProgress();
      controller.pause();
      if (_playingController == controller) _playingController = null;
    }
  }

  void _initController() {
    if (_controller != null) return;
    final uri = Uri.tryParse(widget.video.videoUri);
    if (uri == null ||
        !['http', 'https'].contains(uri.scheme) ||
        uri.host.isEmpty) {
      _initError = 'Liên kết video không hợp lệ.';
      return;
    }
    final controller = VideoPlayerController.networkUrl(uri);
    _controller = controller;
    controller.addListener(_checkWatchProgress);
    controller
        .initialize()
        .then((_) async {
          if (!mounted || _controller != controller) return;
          await controller.setLooping(true);
          if (!mounted || _controller != controller) return;
          await controller.setVolume(ref.read(videoMuteProvider) ? 0 : 1);
          if (!mounted || _controller != controller) return;
          _syncPlayback();
        })
        .catchError((Object error) {
          if (mounted && _controller == controller) {
            setState(
              () => _initError = 'Không tải được video. Vui lòng thử lại.',
            );
          }
        });
  }

  void _releaseController() {
    final controller = _controller;
    if (_playingController == controller) _playingController = null;
    _controller = null;
    controller?.removeListener(_checkWatchProgress);
    controller?.dispose();
  }

  @override
  void dispose() {
    _checkWatchProgress();
    WidgetsBinding.instance.removeObserver(this);
    _router?.routeInformationProvider.removeListener(_syncPlayback);
    _releaseController();
    super.dispose();
  }

  void _trackWatch() {
    if (_hasLoggedWatch) return;
    _hasLoggedWatch = true;

    final repo = ref.read(videoRepositoryProvider);

    _observeTelemetry(
      repo.incrementWatchCount(
        videoId: widget.video.videoId,
        authorId: widget.video.authorId,
      ),
    );

    final isDalatCampaign =
        widget.video.location == 'Da Lat' ||
        widget.video.hashtags.any(
          (tag) => const [
            'dalat',
            'dalatdulich',
            'khamphadalat',
          ].contains(tag.toLowerCase().replaceAll('#', '')),
        );
    if (isDalatCampaign) {
      _observeTelemetry(repo.recordCampaignView(widget.video.videoId));
    }
  }

  void _observeTelemetry(Future<void> operation) {
    operation.catchError((Object error) {
      debugPrint(
        '[VF21] telemetry-write code=${error is FirebaseException ? error.code : error.runtimeType}',
      );
    });
  }

  void _checkWatchProgress() {
    if (_controller == null || !mounted || !_isVisible) return;

    final duration = _controller!.value.duration;
    final position = _controller!.value.position;
    final user = ref.read(currentUserProvider);
    if (user == null) return;

    if (_startTime != null) {
      final elapsed = DateTime.now().difference(_startTime!).inSeconds;
      if (elapsed >= 3) {
        final repo = ref.read(videoRepositoryProvider);
        _observeTelemetry(
          repo.markVideoAsWatched(user.uid, widget.video.videoId),
        );

        repo.logRecSysInteraction(
          userId: user.uid,
          videoId: widget.video.videoId,
          playTimeMs: elapsed * 1000,
          isLike: false,
        );

        _observeTelemetry(
          repo.recordInterest(
            tags: widget.video.hashtags,
            currentUid: user.uid,
            weight: 1,
          ),
        );
        _startTime = null;
      }
    }

    if (duration.inMilliseconds > 0 && !_hasLoggedComplete) {
      final progress = position.inMilliseconds / duration.inMilliseconds;
      if (progress >= 0.9) {
        _hasLoggedComplete = true;
        final repo = ref.read(videoRepositoryProvider);
        _observeTelemetry(
          repo.recordInterest(
            tags: widget.video.hashtags,
            currentUid: user.uid,
            weight: 2,
          ),
        );
      }
    }
  }

  void _handleTap() {
    if (_controller == null || !_controller!.value.isInitialized) return;
    _pausedByUser = _controller!.value.isPlaying;
    _syncPlayback();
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

    final likesState = ref
        .read(videoLikesStateProvider(widget.video.videoId))
        .valueOrNull;
    final likedUsers = likesState?['users'] as Map<String, dynamic>? ?? {};
    final isAlreadyLiked = likedUsers[currentUser.uid] == true;

    if (!isAlreadyLiked) {
      final userProfile = ref.read(currentUserProfileProvider).valueOrNull;
      final username =
          userProfile?.username ?? currentUser.email?.split('@')[0] ?? '';
      try {
        await ref
            .read(videoRepositoryProvider)
            .toggleLike(
              videoId: widget.video.videoId,
              authorId: widget.video.authorId,
              currentUid: currentUser.uid,
              isLiked: true,
              currentUsername: username,
            );
      } catch (e) {
        debugPrint('[VideoPlayerWidget] Double tap like failed: $e');
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<int>(activeBottomNavIndexProvider, (_, __) {
      _syncPlayback();
    });

    // Chỉ gọi setVolume (qua platform channel) khi trạng thái tắt âm đổi,
    // thay vì ở mỗi lần build (mỗi lần double-tap thả tim cũng build lại).
    ref.listen<bool>(videoMuteProvider, (_, isMuted) {
      final controller = _controller;
      if (controller != null && controller.value.isInitialized) {
        controller.setVolume(isMuted ? 0 : 1);
      }
    });

    return VisibilityDetector(
      key: Key('video_vis_${widget.video.videoId}'),
      onVisibilityChanged: (info) {
        if (!mounted) return;

        final visible = info.visibleFraction > 0.5;
        if (visible != _isVisible) {
          if (!visible) _checkWatchProgress();
          _isVisible = visible;
          _syncPlayback();
        }
      },
      child: _initError != null
          ? Center(
              child: TextButton(
                onPressed: () {
                  setState(() {
                    _releaseController();
                    _initError = null;
                    _initController();
                  });
                },
                child: Text(
                  _initError!,
                  style: const TextStyle(color: Colors.white),
                ),
              ),
            )
          : _controller == null
          ? const Center(child: CircularProgressIndicator())
          : ValueListenableBuilder<VideoPlayerValue>(
              valueListenable: _controller!,
              builder: (context, value, child) {
                final hasController = value.isInitialized;
                if (value.hasError) {
                  return Center(
                    child: TextButton(
                      onPressed: () {
                        setState(() {
                          _releaseController();
                          _initError = null;
                          _initController();
                        });
                      },
                      child: const Text(
                        'Không phát được video. Thử lại',
                        style: TextStyle(color: Colors.white),
                      ),
                    ),
                  );
                }
                return Stack(
                  fit: StackFit.expand,
                  children: [
                    // Trình phát Video
                    GestureDetector(
                      onTap: _handleTap,
                      onDoubleTapDown: (details) =>
                          _handleDoubleTap(details.localPosition),
                      child: hasController
                          ? Center(
                              child: AspectRatio(
                                aspectRatio: _controller!.value.aspectRatio,
                                child: VideoPlayer(_controller!),
                              ),
                            )
                          : Container(
                              color: Colors.black,
                              child: const Center(
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  valueColor: AlwaysStoppedAnimation<Color>(
                                    Colors.white70,
                                  ),
                                ),
                              ),
                            ),
                    ),

                    VideoPlaybackOverlay(
                      value: value,
                      pausedByUser: _pausedByUser,
                    ),

                    // Thanh tiến trình phát ở cuối video
                    if (hasController)
                      Positioned(
                        left: 0,
                        right: 0,
                        bottom: 0,
                        child: VideoProgressIndicator(
                          _controller!,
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
              },
            ),
    );
  }
}
