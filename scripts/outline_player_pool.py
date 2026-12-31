from pathlib import Path
p=Path('apps/mobile-flutter/lib/features/video_feed/providers/video_provider.dart');s=p.read_text(encoding='utf-8')
s=s.replace("import '../services/video_warm_cache.dart';", "import '../services/video_warm_cache.dart';\nimport '../services/video_controller_pool.dart';\nimport '../services/feed_metadata_cache.dart';")
pos=s.index('/// Provider cho RecSysService')
s=s[:pos]+'''final videoControllerPoolProvider = Provider<VideoControllerPool>((ref) {
  final pool = VideoControllerPool();
  ref.onDispose(pool.dispose);
  return pool;
});
final feedMetadataCacheProvider = Provider<FeedMetadataCache>((ref) {
  final cache = FeedMetadataCache(onVideoRevoked: (id) {
    ref.read(videoControllerPoolProvider).evictVideo(id);
    ref.read(videoFeedProvider.notifier).evictVideo(id);
    ref.read(lamDongVideoFeedProvider.notifier).evictVideo(id);
  });
  ref.onDispose(cache.clearAll);
  return cache;
});

'''+s[pos:];p.write_text(s,encoding='utf-8')
p=Path('apps/mobile-flutter/lib/features/video_feed/widgets/video_player_widget.dart');s=p.read_text(encoding='utf-8')
s=s.replace("import '../services/video_warm_cache.dart';", "import '../services/video_controller_pool.dart';")
s=s.replace('  static VideoPlayerController? _playingController;', '  VideoControllerPool? _pool;')
start=s.index('    final controller = _controller;',s.index('  void _syncPlayback()'))
end=s.index('\n  void _initController()',start)
s=s[:start]+'''    final pool = _pool;
    if (pool == null) return;
    final routeActive = _router == null || _router!.routeInformationProvider.value.uri.path == _ownPath;
    final navActive = _ownPath != '/home' || ref.read(activeBottomNavIndexProvider) == 0;
    if (widget.autoPlay || pool.activeVideoId == widget.video.videoId) {
      pool.setFeedVisible(_tickerEnabled && routeActive && navActive);
      pool.setAppResumed(_resumed);
      pool.setUserPaused(_pausedByUser);
    }
    if (_controller?.value.isPlaying == true) { _startTime ??= DateTime.now(); _trackWatch(); }
  }
'''+s[end:]
start=s.index('  void _initController()');end=s.index('\n  @override\n  void dispose()',start)
s=s[:start]+'''  void _initController() {
    _pool = ref.read(videoControllerPoolProvider);
    _pool!.addListener(_onPoolChanged);
    if (widget.autoPlay) _pool!.acquireExternalVideo(widget.video);
    _onPoolChanged();
  }

  void _onPoolChanged() {
    if (!mounted) return;
    final entry = _pool?.getController(widget.video.videoId);
    final controller = entry?.rawController;
    if (!identical(controller, _controller)) {
      _controller?.removeListener(_checkWatchProgress);
      _controller = controller;
      controller?.addListener(_checkWatchProgress);
    }
    // Pool owns initialization, playback, audio exclusivity and disposal.
    // Rebuild after the current frame because pool events may arrive in initState.
    WidgetsBinding.instance.addPostFrameCallback((_) { if (mounted) setState(() {}); });
    if (controller?.value.isPlaying == true) { _startTime ??= DateTime.now(); _trackWatch(); }
  }

  void _releaseController() {
    _pool?.removeListener(_onPoolChanged);
    _controller?.removeListener(_checkWatchProgress);
    _controller = null;
    if (widget.autoPlay) _pool?.releaseExternalVideo(widget.video.videoId);
    _pool = null;
  }
'''+s[end:]
s=s.replace("    if (_hasLoggedWatch) return;", "    if (_hasLoggedWatch || ref.read(isLocalDemoModeProvider)) return;")
start=s.index('  void _handleTap()');end=s.index('\n  void _handleDoubleTap',start)
s=s[:start]+'''  void _handleTap() {
    _pausedByUser = !_pausedByUser;
    _pool?.setUserPaused(_pausedByUser);
  }
'''+s[end:]
s=s.replace('        controller.setVolume(isMuted ? 0 : 1);', '        _pool?.setMuted(isMuted);')
s=s.replace('? const Center(child: CircularProgressIndicator())', "? (_pool?.isVideoInitialized(widget.video.videoId) == true ? const SizedBox.expand() : const Center(child: CircularProgressIndicator()))")
p.write_text(s,encoding='utf-8')
p=Path('apps/mobile-flutter/lib/features/video_feed/layouts/video_feed_screen.dart');s=p.read_text(encoding='utf-8').replace("import '../services/video_warm_cache.dart';",'')
s=s.replace('class VideoFeedScreen extends ConsumerWidget {', 'class VideoFeedScreen extends ConsumerStatefulWidget {')
s=s.replace('  Widget build(BuildContext context, WidgetRef ref) {', '''  ConsumerState<VideoFeedScreen> createState() => _VideoFeedScreenState();
}
class _VideoFeedScreenState extends ConsumerState<VideoFeedScreen> with WidgetsBindingObserver {
  List<FeedItem>? _items;
  int _index = 0;
  HomeTab? _tab;
  @override
  void initState() { super.initState(); WidgetsBinding.instance.addObserver(this); }
  @override
  void dispose() { WidgetsBinding.instance.removeObserver(this); super.dispose(); }
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) => ref.read(videoControllerPoolProvider).setAppResumed(state == AppLifecycleState.resumed);
  void _syncPool(List<FeedItem> items) => ref.read(videoControllerPoolProvider).updateFeedPosition(items: items, currentIndex: _index);
  @override
  Widget build(BuildContext context) {''')
s=s.replace('              data: (items) {', '''              data: (items) {
                if (_tab != selectedTab) { _index = 0; _tab = selectedTab; }
                if (!identical(_items, items)) {
                  _items = items;
                  WidgetsBinding.instance.addPostFrameCallback((_) { if (mounted && identical(_items, items)) _syncPool(items); });
                }''')
start=s.index('                      if (index + 1 < items.length');end=s.index('                      if (selectedTab',start)
s=s[:start]+'''                      _index = index; _syncPool(items);
'''+s[end:]
p.write_text(s,encoding='utf-8')
