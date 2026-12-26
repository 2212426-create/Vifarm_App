import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:video_player/video_player.dart';

import '../constants/video_feed_constants.dart';
import '../models/feed_item.dart';
import '../models/video_model.dart';
import '../utils/video_media_url.dart';

/// Abstraction over [VideoPlayerController] so [VideoControllerPool] can be
/// exhaustively unit-tested with deterministic fake controllers.
abstract class FeedVideoController {
  bool get isInitialized;
  bool get isPlaying;
  bool get isBuffering;
  double get volume;
  double get aspectRatio;
  Duration get duration;
  Duration get position;
  String get dataSource;

  /// Non-null only for real platform [VideoPlayerController] instances.
  VideoPlayerController? get rawController;

  Future<void> initialize();
  Future<void> play();
  Future<void> pause();
  Future<void> setLooping(bool looping);
  Future<void> setVolume(double volume);
  Future<void> dispose();
  void addListener(VoidCallback listener);
  void removeListener(VoidCallback listener);
}

class RealFeedVideoController implements FeedVideoController {
  final VideoPlayerController _controller;
  @override
  final String dataSource;

  RealFeedVideoController._(this._controller, this.dataSource);

  factory RealFeedVideoController.networkUrl(String url) {
    final controller = VideoPlayerController.networkUrl(Uri.parse(url));
    return RealFeedVideoController._(controller, url);
  }

  @override
  VideoPlayerController? get rawController => _controller;

  @override
  bool get isInitialized => _controller.value.isInitialized;

  @override
  bool get isPlaying => _controller.value.isPlaying;

  @override
  bool get isBuffering => _controller.value.isBuffering;

  @override
  double get volume => _controller.value.volume;

  @override
  double get aspectRatio => _controller.value.aspectRatio;

  @override
  Duration get duration => _controller.value.duration;

  @override
  Duration get position => _controller.value.position;

  @override
  Future<void> initialize() => _controller.initialize();

  @override
  Future<void> play() => _controller.play();

  @override
  Future<void> pause() => _controller.pause();

  @override
  Future<void> setLooping(bool looping) => _controller.setLooping(looping);

  @override
  Future<void> setVolume(double volume) => _controller.setVolume(volume);

  @override
  Future<void> dispose() => _controller.dispose();

  @override
  void addListener(VoidCallback listener) => _controller.addListener(listener);

  @override
  void removeListener(VoidCallback listener) =>
      _controller.removeListener(listener);
}

typedef FeedVideoControllerFactory = FeedVideoController Function(String url);

/// Network policy modes for feed preloading and Cloudinary delivery quality.
enum FeedNetworkMode {
  highSpeed,
  constrained,
  dataSaver,
}

class _PoolEntry {
  final VideoModel video;
  final String resolvedUrl;
  final String? fallbackUrl;
  int index;
  int generation;
  FeedVideoController controller;
  bool isInitializing = false;
  bool isInitialized = false;
  bool hasError = false;
  bool isDisposed = false;
  bool usedFallback = false;
  bool isStartingPlayback = false;
  bool isExternalPinned = false;
  DateTime lastTouched = DateTime.now();

  _PoolEntry({
    required this.video,
    required this.resolvedUrl,
    required this.fallbackUrl,
    required this.index,
    required this.generation,
    required this.controller,
  });
}

/// Strict bounded [VideoPlayerController] pool for WP6:
/// - Zero duplicate controllers per `videoId`
/// - Strict single-active playback & audio exclusivity
/// - Generation-based cancellation of stale in-flight preloads on fast swipes
/// - Bounded sliding window (`index - 1`, `index`, `index + 1`, optional `index + 2`)
/// - Immediate eviction on visibility revocation (`copyright_restricted` / `isPublic == false`)
/// - Tab-switch, route-navigation, and app-lifecycle pause/resume
class VideoControllerPool extends ChangeNotifier {
  final FeedVideoControllerFactory _controllerFactory;
  final int maxControllers;
  final int keepBehindCount;
  final int disposeOutsideRadius;
  final Duration preloadDebounce;
  final Duration slowInitThreshold;
  final bool conserveBandwidth;

  final Map<String, _PoolEntry> _entries = {};
  final Map<String, VideoModel> _videosById = {};
  final Set<String> _externalPinnedIds = {};

  int _generation = 0;
  int _currentIndex = 0;
  String? _activeVideoId;
  bool _isMuted = kIsWeb;
  bool _isFeedVisible = true;
  bool _isAppResumed = true;
  bool _userPaused = false;
  bool _isAdActive = false;
  bool _dataSaverEnabled = false;
  bool _adaptiveThrottled = false;
  int _cooldownPagesRemaining = 0;
  List<FeedItem> _currentItems = const [];
  Timer? _preloadTimer;

  // Metrics for diagnostics and tests
  int totalCreatedControllers = 0;
  int totalDisposedControllers = 0;
  int totalCancelledInits = 0;

  VideoControllerPool({
    FeedVideoControllerFactory? controllerFactory,
    this.maxControllers = VideoFeedConstants.maxPoolControllers,
    this.keepBehindCount = VideoFeedConstants.keepBehindCount,
    this.disposeOutsideRadius = VideoFeedConstants.disposeOutsideRadius,
    this.preloadDebounce = const Duration(milliseconds: 60),
    this.slowInitThreshold = VideoFeedConstants.slowInitThreshold,
    this.conserveBandwidth = kIsWeb,
  }) : _controllerFactory =
           controllerFactory ?? RealFeedVideoController.networkUrl;

  int get activeControllerCount => _entries.length;
  int get currentGeneration => _generation;
  int get currentIndex => _currentIndex;
  String? get activeVideoId => _activeVideoId;
  bool get isMuted => _isMuted;
  bool get isFeedVisible => _isFeedVisible;
  bool get isAppResumed => _isAppResumed;
  bool get userPaused => _userPaused;
  bool get isDataSaverEnabled => _dataSaverEnabled;
  bool get isAdaptiveThrottled => _adaptiveThrottled;

  FeedNetworkMode get effectiveNetworkMode {
    if (_dataSaverEnabled) return FeedNetworkMode.dataSaver;
    if (_adaptiveThrottled) return FeedNetworkMode.constrained;
    return FeedNetworkMode.highSpeed;
  }

  int get effectivePreloadAhead {
    // Web initialization can fetch substantial video bytes even while paused.
    // Keep decoded history for back navigation, but fetch new media on demand.
    if (conserveBandwidth) return 0;
    switch (effectiveNetworkMode) {
      case FeedNetworkMode.dataSaver:
        return VideoFeedConstants.preloadAheadDataSaver;
      case FeedNetworkMode.constrained:
        return VideoFeedConstants.preloadAheadConstrained;
      case FeedNetworkMode.highSpeed:
        return VideoFeedConstants.preloadAheadGoodNetwork;
    }
  }

  /// Returns active controller for [videoId] if initialized and not disposed.
  FeedVideoController? getController(String videoId) {
    final entry = _entries[videoId];
    if (entry == null || entry.isDisposed) return null;
    return entry.controller;
  }

  bool isVideoInitialized(String videoId) {
    final entry = _entries[videoId];
    return entry != null && !entry.isDisposed && entry.isInitialized;
  }

  bool isVideoInitializing(String videoId) {
    final entry = _entries[videoId];
    return entry != null && !entry.isDisposed && entry.isInitializing;
  }

  bool hasVideoError(String videoId) {
    final entry = _entries[videoId];
    return entry != null && !entry.isDisposed && entry.hasError;
  }

  /// Exposed for tests/diagnostics: returns all videoIds currently playing or unmuted.
  List<String> debugPlayingVideoIds() => _entries.values
      .where((e) => !e.isDisposed && e.controller.isPlaying)
      .map((e) => e.video.videoId)
      .toList();

  List<String> debugUnmutedVideoIds() => _entries.values
      .where((e) => !e.isDisposed && e.controller.volume > 0)
      .map((e) => e.video.videoId)
      .toList();

  bool containsVideo(String videoId) =>
      _entries.containsKey(videoId) && !(_entries[videoId]!.isDisposed);

  void setDataSaver(bool enabled) {
    if (_dataSaverEnabled == enabled) return;
    _dataSaverEnabled = enabled;
    if (_currentItems.isNotEmpty) {
      _evictOutsideWindow();
      _schedulePreload();
    }
    notifyListeners();
  }

  void setMuted(bool muted) {
    if (_isMuted == muted) return;
    _isMuted = muted;
    _enforcePlaybackAndAudioExclusivity();
    notifyListeners();
  }

  void setUserPaused(bool paused) {
    if (_userPaused == paused) return;
    _userPaused = paused;
    _enforcePlaybackAndAudioExclusivity();
    notifyListeners();
  }

  void toggleUserPlayPause() {
    setUserPaused(!_userPaused);
  }

  void setFeedVisible(bool visible) {
    if (_isFeedVisible == visible) return;
    _isFeedVisible = visible;
    if (!visible) {
      _generation++;
      _preloadTimer?.cancel();
    }
    _enforcePlaybackAndAudioExclusivity();
    if (visible && _currentItems.isNotEmpty) {
      _schedulePreload();
    }
    notifyListeners();
  }

  void setAppResumed(bool resumed) {
    if (_isAppResumed == resumed) return;
    _isAppResumed = resumed;
    if (!resumed) {
      _generation++;
      _preloadTimer?.cancel();
    }
    _enforcePlaybackAndAudioExclusivity();
    if (resumed && _isFeedVisible && _currentItems.isNotEmpty) {
      _schedulePreload();
    }
    notifyListeners();
  }

  /// Synchronizes pool with the current feed list and active page index.
  /// Immediately activates the current item, pauses/mutes everything else,
  /// cancels stale preloads via generation increment, and evicts out-of-window entries.
  void updateFeedPosition({
    required List<FeedItem> items,
    required int currentIndex,
  }) {
    _currentItems = items;
    if (items.isEmpty) {
      _activeVideoId = null;
      _isAdActive = false;
      _generation++;
      _preloadTimer?.cancel();
      _disposeAllNonPinned();
      notifyListeners();
      return;
    }

    final clampedIndex = currentIndex.clamp(0, items.length - 1);
    final indexChanged = clampedIndex != _currentIndex;
    _currentIndex = clampedIndex;
    _generation++;
    _preloadTimer?.cancel();

    if (_cooldownPagesRemaining > 0 && indexChanged) {
      _cooldownPagesRemaining--;
      if (_cooldownPagesRemaining == 0) {
        _adaptiveThrottled = false;
      }
    }

    if (indexChanged) {
      _userPaused = false;
    }

    // Update index mapping and immediately evict non-public/revoked items.
    for (var i = 0; i < items.length; i++) {
      final item = items[i];
      if (item is VideoItem) {
        final video = item.video;
        if (!VideoMediaUrl.isPubliclyPlayable(video)) {
          evictVideo(video.videoId);
          continue;
        }
        _videosById[video.videoId] = video;
        final existing = _entries[video.videoId];
        if (existing != null && !existing.isDisposed) {
          existing.index = i;
        }
      }
    }

    final currentItem = items[clampedIndex];
    if (currentItem is AdItem) {
      _isAdActive = true;
      _activeVideoId = null;
      _enforcePlaybackAndAudioExclusivity();
      _evictOutsideWindow();
      _schedulePreload();
      notifyListeners();
      return;
    }

    _isAdActive = false;
    if (currentItem is VideoItem) {
      final video = currentItem.video;
      if (!VideoMediaUrl.isPubliclyPlayable(video)) {
        evictVideo(video.videoId);
        _activeVideoId = null;
        _enforcePlaybackAndAudioExclusivity();
        notifyListeners();
        return;
      }

      _activeVideoId = video.videoId;
      // Pause and mute all non-active videos BEFORE initializing or playing active.
      _enforcePlaybackAndAudioExclusivity();
      _evictOutsideWindow();

      final activeEntry = _ensureEntry(
        video: video,
        index: clampedIndex,
        generation: _generation,
      );
      if (activeEntry != null) {
        activeEntry.lastTouched = DateTime.now();
        if (!activeEntry.isInitialized && !activeEntry.isInitializing) {
          unawaited(_initializeEntry(activeEntry, isPriorityActive: true));
        } else {
          _enforcePlaybackAndAudioExclusivity();
          _schedulePreload();
        }
      }
    }

    notifyListeners();
  }

  /// Acquires/activates a standalone video (e.g. [SingleVideoScreen]) while
  /// enforcing single controller per `videoId` and pausing background feed playback.
  void acquireExternalVideo(VideoModel video, {bool autoPlay = true}) {
    // SingleVideoScreen can be used by the owner for their own pending video,
    // so only enforce public check if not explicitly pinned; caller decides visibility.
    final url = video.isPubliclyApproved
        ? VideoMediaUrl.resolvePlaybackUrl(video, dataSaver: _dataSaverEnabled)
        : VideoMediaUrl.normalizeLoopbackHost(video.videoUri);
    if (url.isEmpty) return;

    _externalPinnedIds.add(video.videoId);
    _generation++;
    _preloadTimer?.cancel();
    _activeVideoId = video.videoId;
    _userPaused = !autoPlay;
    _isAdActive = false;

    final existing = _entries[video.videoId];
    if (existing != null && !existing.isDisposed) {
      existing.isExternalPinned = true;
      existing.generation = _generation;
      existing.lastTouched = DateTime.now();
      _enforcePlaybackAndAudioExclusivity();
      if (!existing.isInitialized && !existing.isInitializing) {
        unawaited(_initializeEntry(existing, isPriorityActive: true));
      }
      notifyListeners();
      return;
    }

    final entry = _createEntry(
      video: video,
      resolvedUrl: url,
      fallbackUrl: VideoMediaUrl.normalizeLoopbackHost(video.videoUri),
      index: _currentIndex,
      generation: _generation,
      isExternalPinned: true,
    );
    _enforcePoolHardCap();
    _enforcePlaybackAndAudioExclusivity();
    unawaited(_initializeEntry(entry, isPriorityActive: true));
    notifyListeners();
  }

  void releaseExternalVideo(String videoId) {
    _externalPinnedIds.remove(videoId);
    final entry = _entries[videoId];
    if (entry != null) {
      entry.isExternalPinned = false;
    }
    if (_activeVideoId == videoId) {
      _activeVideoId = null;
    }
    _evictOutsideWindow();
    if (_currentItems.isNotEmpty && _isFeedVisible && _isAppResumed) {
      updateFeedPosition(items: _currentItems, currentIndex: _currentIndex);
    } else {
      _enforcePlaybackAndAudioExclusivity();
      notifyListeners();
    }
  }

  /// Immediately stops playback, mutes, disposes, and removes [videoId] from the pool
  /// (e.g. when moderation status changes to `copyright_restricted` or `isPublic: false`).
  void evictVideo(String videoId) {
    _videosById.remove(videoId);
    _externalPinnedIds.remove(videoId);
    final entry = _entries.remove(videoId);
    if (entry != null) {
      _disposeEntry(entry, cancelledInit: entry.isInitializing);
    }
    if (_activeVideoId == videoId) {
      _activeVideoId = null;
    }
    notifyListeners();
  }

  /// Pauses and mutes all controllers immediately without disposing cached window items.
  void pauseAll() {
    _generation++;
    _preloadTimer?.cancel();
    for (final entry in _entries.values) {
      if (entry.isDisposed || !entry.isInitialized) continue;
      if (entry.controller.volume != 0) {
        unawaited(entry.controller.setVolume(0));
      }
      if (entry.controller.isPlaying) {
        unawaited(entry.controller.pause());
      }
    }
  }

  _PoolEntry? _ensureEntry({
    required VideoModel video,
    required int index,
    required int generation,
  }) {
    if (!VideoMediaUrl.isPubliclyPlayable(video)) {
      evictVideo(video.videoId);
      return null;
    }

    final existing = _entries[video.videoId];
    if (existing != null && !existing.isDisposed) {
      existing.index = index;
      existing.generation = generation;
      existing.lastTouched = DateTime.now();
      return existing;
    }

    final primaryUrl = VideoMediaUrl.resolvePlaybackUrl(
      video,
      dataSaver: _dataSaverEnabled,
    );
    if (primaryUrl.isEmpty) return null;

    final fallbackUrl = VideoMediaUrl.resolveFallbackPlaybackUrl(video);
    final entry = _createEntry(
      video: video,
      resolvedUrl: primaryUrl,
      fallbackUrl: fallbackUrl != primaryUrl ? fallbackUrl : null,
      index: index,
      generation: generation,
      isExternalPinned: _externalPinnedIds.contains(video.videoId),
    );
    _enforcePoolHardCap();
    return entry;
  }

  _PoolEntry _createEntry({
    required VideoModel video,
    required String resolvedUrl,
    required String? fallbackUrl,
    required int index,
    required int generation,
    required bool isExternalPinned,
  }) {
    final controller = _controllerFactory(resolvedUrl);
    totalCreatedControllers++;
    final entry = _PoolEntry(
      video: video,
      resolvedUrl: resolvedUrl,
      fallbackUrl: fallbackUrl,
      index: index,
      generation: generation,
      controller: controller,
    )..isExternalPinned = isExternalPinned;

    _entries[video.videoId] = entry;
    return entry;
  }

  Future<void> _initializeEntry(
    _PoolEntry entry, {
    required bool isPriorityActive,
  }) async {
    if (entry.isDisposed || entry.isInitializing || entry.isInitialized) return;
    final initGeneration = entry.generation;
    entry.isInitializing = true;
    entry.hasError = false;
    final stopwatch = Stopwatch()..start();

    try {
      await entry.controller.initialize();
      stopwatch.stop();

      // Cancellation check: if disposed or generation moved out of active window, discard!
      if (entry.isDisposed || !_isGenerationStillRelevant(entry, initGeneration)) {
        totalCancelledInits++;
        if (!entry.isDisposed) {
          _entries.remove(entry.video.videoId);
          _disposeEntry(entry, cancelledInit: false);
        }
        return;
      }

      if (stopwatch.elapsed > slowInitThreshold) {
        _adaptiveThrottled = true;
        _cooldownPagesRemaining = VideoFeedConstants.slowInitCooldownPages;
      }

      entry.isInitializing = false;
      entry.isInitialized = true;
      entry.lastTouched = DateTime.now();

      await entry.controller.setLooping(true);
      _enforcePlaybackAndAudioExclusivity();

      // Sequential preload: advance to next uninitialized preload item in window
      // only after active (or previous preload) completes, avoiding decoder contention.
      if (_isFeedVisible &&
          _isAppResumed &&
          !_isAdActive &&
          initGeneration == _generation) {
        if (isPriorityActive) {
          _schedulePreload();
        } else {
          _runNextPreload(initGeneration);
        }
      }
      notifyListeners();
    } catch (_) {
      stopwatch.stop();
      if (entry.isDisposed) return;

      // Fallback once to raw videoUri if derived/optimized playbackUrl failed
      final fallback = entry.fallbackUrl;
      if (!entry.usedFallback &&
          fallback != null &&
          fallback.isNotEmpty &&
          _isGenerationStillRelevant(entry, initGeneration)) {
        entry.usedFallback = true;
        entry.isInitializing = false;
        final oldController = entry.controller;
        unawaited(oldController.dispose());
        totalDisposedControllers++;

        entry.controller = _controllerFactory(fallback);
        totalCreatedControllers++;
        await _initializeEntry(entry, isPriorityActive: isPriorityActive);
        return;
      }

      entry.isInitializing = false;
      entry.hasError = true;
      notifyListeners();
    }
  }

  bool _isGenerationStillRelevant(_PoolEntry entry, int initGeneration) {
    if (entry.isExternalPinned) return true;
    if (entry.video.videoId == _activeVideoId) return true;
    if (initGeneration != _generation) {
      // Allow preload entries to finish ONLY if they are still inside current window!
      return _isIndexInKeepWindow(entry.index);
    }
    return _isIndexInKeepWindow(entry.index);
  }

  void _schedulePreload() {
    _preloadTimer?.cancel();
    if (!_isFeedVisible || !_isAppResumed) return;
    final ahead = effectivePreloadAhead;
    if (ahead <= 0 || _currentItems.isEmpty) return;

    final scheduledGen = _generation;
    if (preloadDebounce <= Duration.zero) {
      _runNextPreload(scheduledGen);
    } else {
      _preloadTimer = Timer(preloadDebounce, () {
        if (scheduledGen != _generation) return;
        _runNextPreload(scheduledGen);
      });
    }
  }

  void _runNextPreload(int expectedGen) {
    if (expectedGen != _generation || !_isFeedVisible || !_isAppResumed) {
      return;
    }

    final ahead = effectivePreloadAhead;
    for (var offset = 1; offset <= ahead; offset++) {
      final targetIdx = _currentIndex + offset;
      if (targetIdx >= _currentItems.length) break;
      final item = _currentItems[targetIdx];
      if (item is! VideoItem) continue;
      if (!VideoMediaUrl.isPubliclyPlayable(item.video)) continue;

      final entry = _ensureEntry(
        video: item.video,
        index: targetIdx,
        generation: expectedGen,
      );
      if (entry == null) continue;
      if (entry.isInitializing) {
        // Wait for the current preload item to finish before starting the next.
        return;
      }
      if (!entry.isInitialized && !entry.hasError) {
        unawaited(_initializeEntry(entry, isPriorityActive: false));
        return;
      }
    }
  }

  bool _isIndexInKeepWindow(int index) {
    if (_currentItems.isEmpty) return false;
    final minKeep = _currentIndex - keepBehindCount;
    final maxKeep = _currentIndex + effectivePreloadAhead;
    if (index < minKeep || index > maxKeep) return false;
    return (index - _currentIndex).abs() <= disposeOutsideRadius;
  }

  void _evictOutsideWindow() {
    final toRemove = <String>[];
    for (final entry in _entries.entries) {
      final poolEntry = entry.value;
      if (poolEntry.isExternalPinned) continue;
      if (entry.key == _activeVideoId) continue;

      if (!VideoMediaUrl.isPubliclyPlayable(poolEntry.video) ||
          !_isIndexInKeepWindow(poolEntry.index)) {
        toRemove.add(entry.key);
      }
    }
    for (final id in toRemove) {
      final removed = _entries.remove(id);
      if (removed != null) {
        _disposeEntry(removed, cancelledInit: removed.isInitializing);
      }
    }
    _enforcePoolHardCap();
  }

  void _enforcePoolHardCap() {
    while (_entries.length > maxControllers) {
      _PoolEntry? candidate;
      var maxDistance = -1;
      for (final entry in _entries.values) {
        if (entry.isExternalPinned) continue;
        if (entry.video.videoId == _activeVideoId) continue;
        final distance = (entry.index - _currentIndex).abs();
        if (distance > maxDistance) {
          maxDistance = distance;
          candidate = entry;
        }
      }
      if (candidate == null) break;
      _entries.remove(candidate.video.videoId);
      _disposeEntry(candidate, cancelledInit: candidate.isInitializing);
    }
  }

  void _disposeAllNonPinned() {
    final toRemove = <String>[];
    for (final entry in _entries.entries) {
      if (!entry.value.isExternalPinned) {
        toRemove.add(entry.key);
      }
    }
    for (final id in toRemove) {
      final removed = _entries.remove(id);
      if (removed != null) {
        _disposeEntry(removed, cancelledInit: removed.isInitializing);
      }
    }
  }

  void _enforcePlaybackAndAudioExclusivity() {
    final canPlayActive =
        _isFeedVisible && _isAppResumed && !_userPaused && !_isAdActive;

    for (final entry in _entries.values) {
      if (entry.isDisposed || !entry.isInitialized) continue;

      final isTargetActive =
          entry.video.videoId == _activeVideoId && canPlayActive;

      if (isTargetActive) {
        unawaited(_playActiveEntry(entry));
      } else {
        if (entry.controller.volume != 0.0) {
          unawaited(entry.controller.setVolume(0.0));
        }
        if (entry.controller.isPlaying) {
          unawaited(entry.controller.pause());
        }
      }
    }
  }

  Future<void> _playActiveEntry(_PoolEntry entry) async {
    if (entry.isStartingPlayback) return;
    entry.isStartingPlayback = true;
    try {
      final targetVolume = _isMuted ? 0.0 : 1.0;
      if ((entry.controller.volume - targetVolume).abs() > 0.01) {
        // Applying mute must complete before play, otherwise Chrome can reject
        // the first frame as audible autoplay and poison the controller state.
        await entry.controller.setVolume(targetVolume);
      }
      if (entry.isDisposed || entry.video.videoId != _activeVideoId ||
          !_isFeedVisible || !_isAppResumed || _userPaused || _isAdActive) {
        return;
      }
      if (!entry.controller.isPlaying) await entry.controller.play();
    } catch (error) {
      if (!entry.isDisposed) {
        debugPrint('[VideoControllerPool] playback failed: ${error.runtimeType}');
      }
    } finally {
      entry.isStartingPlayback = false;
    }
  }

  void retryVideo(String videoId) {
    final entry = _entries.remove(videoId);
    if (entry == null) return;
    final replacement = _createEntry(
      video: entry.video,
      resolvedUrl: entry.resolvedUrl,
      fallbackUrl: entry.fallbackUrl,
      index: entry.index,
      generation: _generation,
      isExternalPinned: entry.isExternalPinned,
    );
    _disposeEntry(entry, cancelledInit: entry.isInitializing);
    unawaited(_initializeEntry(replacement, isPriorityActive: videoId == _activeVideoId));
    notifyListeners();
  }

  void _disposeEntry(_PoolEntry entry, {required bool cancelledInit}) {
    if (entry.isDisposed) return;
    entry.isDisposed = true;
    if (cancelledInit) {
      totalCancelledInits++;
    }
    totalDisposedControllers++;
    if (entry.isInitialized) {
      unawaited(entry.controller.setVolume(0));
      unawaited(entry.controller.pause());
    }
    unawaited(entry.controller.dispose());
  }

  @override
  void dispose() {
    _preloadTimer?.cancel();
    for (final entry in _entries.values.toList()) {
      _disposeEntry(entry, cancelledInit: entry.isInitializing);
    }
    _entries.clear();
    _videosById.clear();
    _externalPinnedIds.clear();
    super.dispose();
  }
}
