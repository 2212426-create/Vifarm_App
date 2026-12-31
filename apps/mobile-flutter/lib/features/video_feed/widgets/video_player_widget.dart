import 'video_playback_overlay.dart';
import 'dart:async';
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
import '../repositories/video_repository.dart';
import '../services/video_controller_pool.dart';
import '../../../core/services/application_telemetry.dart';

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
  VideoControllerPool? _pool;
  GoRouter? _router;
  String? _ownPath;
  bool _pausedByUser = false;
  bool _resumed = true;
  bool _tickerEnabled = true;
  bool _disposed = false;
  bool _localDemo = false;
  int _activeNavIndex = 0;
  VideoRepository? _watchRepository;
  String? _watchUid;
  late VideoModel _watchVideo;
  final Set<Timer> _heartTimers = {};
  String? _initError;
  bool _isVisible = false;
  bool _hasLoggedWatch = false;
  bool _hasLoggedComplete = false;
  bool _hasQualifiedView = false;
  bool _hasLoggedShortWatch = false;
  DateTime? _startTime;
  Duration? _sampleStartPosition;
  final List<FloatingHeart> _hearts = [];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _watchVideo = widget.video;
    final demo = ref.read(isLocalDemoModeProvider);
    _bindWatchSession(
      demo ? null : ref.read(videoRepositoryProvider),
      demo ? null : ref.read(currentUserProvider)?.uid,
      demo,
    );
    _activeNavIndex = ref.read(activeBottomNavIndexProvider);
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
      _releaseController(
        externalId: oldWidget.autoPlay ? oldWidget.video.videoId : null,
        releaseExternal: oldWidget.autoPlay,
      );
      _watchVideo = widget.video;
      _pausedByUser = false;
      _hasLoggedWatch = false;
      _hasLoggedComplete = false;
      _hasQualifiedView = false;
      _hasLoggedShortWatch = false;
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

  bool get _canTrackWatch =>
      _isVisible &&
      _tickerEnabled &&
      _resumed &&
      !_pausedByUser &&
      _pool?.activeVideoId == widget.video.videoId &&
      (_ownPath != '/home' || _activeNavIndex == 0) &&
      (_router == null ||
          _router!.routeInformationProvider.value.uri.path == _ownPath);

  void _syncPlayback() {
    if (_disposed || !mounted) return;
    final pool = _pool;
    if (pool == null) return;
    final routeActive =
        _router == null ||
        _router!.routeInformationProvider.value.uri.path == _ownPath;
    final navActive = _ownPath != '/home' || _activeNavIndex == 0;
    if (!_tickerEnabled ||
        !routeActive ||
        !navActive ||
        !_resumed ||
        _pausedByUser) {
      _collectWatchProgress(finalizing: true);
      _startTime = null;
    }
    if (widget.autoPlay || pool.activeVideoId == widget.video.videoId) {
      pool.setFeedVisible(_tickerEnabled && routeActive && navActive);
      pool.setAppResumed(_resumed);
      pool.setUserPaused(_pausedByUser);
    }
    if (_controller?.value.isPlaying == true && _canTrackWatch) {
      if (!_hasQualifiedView && _isVisible) _beginWatchSample();
      _trackWatch();
    }
  }

  void _initController() {
    _pool = ref.read(videoControllerPoolProvider);
    _pool!.addListener(_onPoolChanged);
    if (widget.autoPlay) _pool!.acquireExternalVideo(widget.video);
    _onPoolChanged();
  }

  void _onPoolChanged() {
    if (_disposed || !mounted) return;
    final entry = _pool?.getController(widget.video.videoId);
    final controller = entry?.rawController;
    if (!identical(controller, _controller)) {
      _controller?.removeListener(_checkWatchProgress);
      _collectWatchProgress(finalizing: true);
      _startTime = null;
      _controller = controller;
      controller?.addListener(_checkWatchProgress);
    }
    // Pool owns initialization, playback, audio exclusivity and disposal.
    // Rebuild after the current frame because pool events may arrive in initState.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_disposed && mounted) setState(() {});
    });
    if (controller?.value.isPlaying == true && _canTrackWatch) {
      if (!_hasQualifiedView && _isVisible) _beginWatchSample();
      _trackWatch();
    }
  }

  void _releaseController({String? externalId, bool? releaseExternal}) {
    _pool?.removeListener(_onPoolChanged);
    _controller?.removeListener(_checkWatchProgress);
    // Riverpod closes Consumer dependencies before State.dispose. This final
    // business sample uses only captured dependencies, never WidgetRef/context.
    _collectWatchProgress(finalizing: true);
    _startTime = null;
    _controller = null;
    if (releaseExternal ?? widget.autoPlay) {
      _pool?.releaseExternalVideo(externalId ?? _watchVideo.videoId);
    }
    _pool = null;
  }

  @override
  void dispose() {
    _disposed = true;
    for (final timer in _heartTimers) {
      timer.cancel();
    }
    _heartTimers.clear();
    WidgetsBinding.instance.removeObserver(this);
    _router?.routeInformationProvider.removeListener(_syncPlayback);
    _releaseController();
    super.dispose();
  }

  void _trackWatch() {
    final repo = _watchRepository;
    if (_hasLoggedWatch ||
        _localDemo ||
        repo == null ||
        _watchUid == null ||
        repo.currentUserId != _watchUid) {
      return;
    }
    _hasLoggedWatch = true;

    _observeTelemetry(
      repo.incrementWatchCount(
        videoId: widget.video.videoId,
        authorId: widget.video.authorId,
      ),
      operation: 'watch-count',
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
      _observeTelemetry(
        repo.recordCampaignView(widget.video.videoId),
        operation: 'campaign-view',
      );
    }
  }

  void _observeTelemetry(
    Future<void> request, {
    String operation = 'watch-progress',
  }) {
    request.catchError((Object error) {
      debugPrint(
        '[VF21] telemetry-write operation=$operation code=${error is FirebaseException ? error.code : error.runtimeType}',
      );
    });
  }

  void _checkWatchProgress() {
    if (_disposed || !mounted) return;
    _collectWatchProgress();
  }

  void _bindWatchSession(VideoRepository? repository, String? uid, bool demo) {
    if (_watchUid != uid || _localDemo != demo) {
      _startTime = null;
      _hasLoggedWatch = false;
      _hasQualifiedView = false;
      _hasLoggedShortWatch = false;
      _hasLoggedComplete = false;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!_disposed && mounted) _syncPlayback();
      });
    }
    _localDemo = demo;
    _watchUid = uid;
    _watchRepository = repository;
  }

  void _beginWatchSample() {
    if (_startTime != null) return;
    _startTime = DateTime.now();
    _sampleStartPosition = _controller?.value.position;
  }

  void _collectWatchProgress({bool finalizing = false}) {
    final repo = _watchRepository;
    final uid = _watchUid;
    if (_controller == null || !_isVisible) return;
    if (_localDemo ||
        repo == null ||
        uid == null ||
        repo.currentUserId != uid) {
      _startTime = null;
      return;
    }
    if (!finalizing && (!_controller!.value.isPlaying || !_canTrackWatch)) {
      _collectWatchProgress(finalizing: true);
      _startTime = null;
      return;
    }
    if (!finalizing && !_hasQualifiedView) _beginWatchSample();

    final duration = _controller!.value.duration;
    final position = _controller!.value.position;
    final hasActiveSample = _startTime != null || _canTrackWatch;
    // Send only an observed short playback, never an unplayed/preloaded item.
    // The server applies its existing label rule and merges any historical like.
    if (finalizing &&
        !_hasLoggedShortWatch &&
        !_hasQualifiedView &&
        _startTime != null &&
        _sampleStartPosition != null &&
        _controller!.value.isInitialized &&
        !_controller!.value.hasError) {
      final elapsedMs = DateTime.now().difference(_startTime!).inMilliseconds;
      final advancedMs = (position - _sampleStartPosition!).inMilliseconds;
      final watchedMs = math.min(elapsedMs, advancedMs);
      if (elapsedMs < 3000 && watchedMs > 0) {
        _hasLoggedShortWatch = true;
        repo.logRecSysInteraction(
          userId: uid,
          videoId: _watchVideo.videoId,
          playTimeMs: watchedMs,
          isLike: false,
        );
      }
    }
    if (!_hasQualifiedView && _startTime != null) {
      final elapsed = DateTime.now().difference(_startTime!).inSeconds;
      if (elapsed >= 3) {
        _hasQualifiedView = true;
        ApplicationTelemetry.emit('video_view', {
          'videoId': _watchVideo.videoId,
          'watchedMs': elapsed * 1000,
        });
        _observeTelemetry(repo.markVideoAsWatched(uid, _watchVideo.videoId));

        repo.logRecSysInteraction(
          userId: uid,
          videoId: _watchVideo.videoId,
          playTimeMs: elapsed * 1000,
          isLike: false,
        );

        _observeTelemetry(
          repo.recordInterest(
            tags: _watchVideo.hashtags,
            currentUid: uid,
            weight: 1,
          ),
        );
        _startTime = null;
      }
    }

    if (hasActiveSample && duration.inMilliseconds > 0 && !_hasLoggedComplete) {
      final progress = position.inMilliseconds / duration.inMilliseconds;
      if (progress >= 0.9) {
        _hasLoggedComplete = true;
        _observeTelemetry(
          repo.recordInterest(
            tags: _watchVideo.hashtags,
            currentUid: uid,
            weight: 2,
          ),
        );
      }
    }
  }

  void _handleTap() {
    if (_disposed) return;
    _pausedByUser = !_pausedByUser;
    _pool?.setUserPaused(_pausedByUser);
  }

  void _handleDoubleTap(Offset localPosition) {
    if (_disposed) return;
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

    late Timer timer;
    timer = Timer(const Duration(milliseconds: 700), () {
      _heartTimers.remove(timer);
      if (!_disposed && mounted) {
        setState(() {
          _hearts.removeWhere((heart) => heart.key == newHeart.key);
        });
      }
    });
    _heartTimers.add(timer);

    _likeVideoIfNotAlready();
  }

  Future<void> _likeVideoIfNotAlready() async {
    if (_disposed) return;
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
    final demo = ref.watch(isLocalDemoModeProvider);
    _bindWatchSession(
      demo ? null : ref.watch(videoRepositoryProvider),
      demo ? null : ref.watch(currentUserProvider)?.uid,
      demo,
    );
    ref.listen<int>(activeBottomNavIndexProvider, (_, next) {
      _activeNavIndex = next;
      _syncPlayback();
    });

    // Chỉ gọi setVolume (qua platform channel) khi trạng thái tắt âm đổi,
    // thay vì ở mỗi lần build (mỗi lần double-tap thả tim cũng build lại).
    ref.listen<bool>(videoMuteProvider, (_, isMuted) {
      final controller = _controller;
      if (controller != null && controller.value.isInitialized) {
        _pool?.setMuted(isMuted);
      }
    });

    return VisibilityDetector(
      key: Key('video_vis_${widget.video.videoId}'),
      onVisibilityChanged: (info) {
        if (_disposed || !mounted) return;

        final visible = info.visibleFraction > 0.5;
        if (visible != _isVisible) {
          if (!visible) _collectWatchProgress(finalizing: true);
          if (!visible) _startTime = null;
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
          ? (_pool?.isVideoInitialized(widget.video.videoId) == true
                ? const SizedBox.expand()
                : const Center(child: CircularProgressIndicator()))
          : ValueListenableBuilder<VideoPlayerValue>(
              valueListenable: _controller!,
              builder: (context, value, child) {
                final hasController = value.isInitialized;
                if (value.hasError) {
                  return Center(
                    child: TextButton(
                      onPressed: () {
                        setState(() {
                          _initError = null;
                          _pool?.retryVideo(widget.video.videoId);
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
