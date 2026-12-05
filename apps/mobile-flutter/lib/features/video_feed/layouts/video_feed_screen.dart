import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../shared/widgets/shimmer_loading.dart';
import '../../auth/providers/auth_provider.dart';
import '../constants/video_feed_constants.dart';
import '../models/feed_item.dart';
import '../providers/video_provider.dart';
import '../services/video_controller_pool.dart';
import '../services/volume_sync_service.dart';
import '../widgets/ad_player_widget.dart';
import '../widgets/video_action_bar.dart';
import '../widgets/video_overlay.dart';
import '../widgets/video_player_widget.dart';

/// Màn hình chính phát video cuộn dọc (Video Feed)
class VideoFeedScreen extends ConsumerStatefulWidget {
  const VideoFeedScreen({super.key});

  @override
  ConsumerState<VideoFeedScreen> createState() => _VideoFeedScreenState();
}

class _VideoFeedScreenState extends ConsumerState<VideoFeedScreen>
    with WidgetsBindingObserver {
  PageController _pageController = PageController();
  int _currentIndex = 0;
  HomeTab? _lastTab;
  bool _lastTickerActive = true;
  VideoControllerPool? _pool;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _syncCurrentFeedToPool();
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _pool ??= ref.read(videoControllerPoolProvider);
    final isTickerActive = TickerMode.valuesOf(context).enabled;
    if (isTickerActive != _lastTickerActive) {
      _lastTickerActive = isTickerActive;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _pool?.setFeedVisible(isTickerActive);
      });
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final pool = _pool;
    if (pool == null) return;
    if (state == AppLifecycleState.resumed) {
      pool.setAppResumed(true);
    } else if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.inactive ||
        state == AppLifecycleState.hidden ||
        state == AppLifecycleState.detached) {
      pool.setAppResumed(false);
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _pageController.dispose();
    super.dispose();
  }

  void _syncCurrentFeedToPool([List<FeedItem>? explicitItems]) {
    if (!mounted) return;
    final VideoControllerPool pool =
        _pool ?? ref.read(videoControllerPoolProvider);
    _pool = pool;
    final items = explicitItems ?? ref.read(homeFeedProvider).valueOrNull;
    if (items == null) return;

    final safeIndex =
        items.isEmpty ? 0 : _currentIndex.clamp(0, items.length - 1);
    _currentIndex = safeIndex;
    pool.updateFeedPosition(items: items, currentIndex: safeIndex);
  }

  void _onTabChanged(HomeTab nextTab) {
    if (_lastTab == nextTab) return;
    _lastTab = nextTab;
    _currentIndex = 0;
    final oldController = _pageController;
    _pageController = PageController(initialPage: 0);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      oldController.dispose();
      if (!mounted) return;
      _syncCurrentFeedToPool();
    });
  }

  void _maybeLoadMore(HomeTab tab, int index, int totalLength) {
    if (totalLength == 0) return;
    if (index < totalLength - VideoFeedConstants.loadMoreThreshold) return;

    if (tab == HomeTab.forYou) {
      ref.read(videoFeedProvider.notifier).loadMore();
    } else if (tab == HomeTab.lamDong) {
      ref.read(lamDongVideoFeedProvider.notifier).loadMore();
    }
  }

  Future<void> _refreshTab(HomeTab selectedTab) async {
    _currentIndex = 0;
    if (_pageController.hasClients) {
      _pageController.jumpToPage(0);
    }
    if (selectedTab == HomeTab.lamDong) {
      ref.invalidate(lamDongVideoFeedProvider);
      await ref.read(lamDongVideoFeedProvider.future);
    } else if (selectedTab == HomeTab.following) {
      ref.invalidate(followingVideoFeedProvider);
      await ref.read(followingVideoFeedProvider.future);
    } else {
      ref.read(recsysServiceProvider).invalidateUrlCache();
      ref.invalidate(videoFeedProvider);
      await ref.read(videoFeedProvider.future);
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.watch(volumeSyncServiceProvider);
    final feedState = ref.watch(homeFeedProvider);
    final selectedTab = ref.watch(homeTabProvider);
    _lastTab ??= selectedTab;

    ref.listen<HomeTab>(homeTabProvider, (prev, next) {
      if (prev != next) {
        _onTabChanged(next);
      }
    });

    ref.listen<AsyncValue<List<FeedItem>>>(homeFeedProvider, (_, next) {
      final items = next.valueOrNull;
      if (items != null) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _syncCurrentFeedToPool(items);
        });
      }
    });

    return Scaffold(
      backgroundColor: Colors.black,
      body: GestureDetector(
        behavior: HitTestBehavior.translucent,
        onHorizontalDragUpdate: (_) {
          // Chặn các thao tác vuốt ngang vô tình lôi sang trang cá nhân khi dùng tay trái
        },
        child: Stack(
          fit: StackFit.expand,
          children: [
            // 1. Màn hình Feed chính
            feedState.when(
              data: (items) {
                if (items.isEmpty) {
                  final isDemo = ref.watch(isLocalDemoModeProvider);
                  return RefreshIndicator(
                    onRefresh: () => _refreshTab(selectedTab),
                    child: LayoutBuilder(
                      builder: (context, constraints) => SingleChildScrollView(
                        physics: const AlwaysScrollableScrollPhysics(),
                        child: SizedBox(
                          width: constraints.maxWidth,
                          height: constraints.maxHeight,
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 24),
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                const Icon(
                                  Icons.video_library_outlined,
                                  color: Colors.white54,
                                  size: 64,
                                ),
                                const SizedBox(height: 16),
                                Text(
                                  selectedTab == HomeTab.lamDong
                                      ? 'Chưa có video nào về Lâm Đồng.'
                                      : (isDemo
                                            ? 'Chưa có video công khai đã được kiểm duyệt.'
                                            : 'Không có video nào được đăng.'),
                                  style: const TextStyle(
                                    color: Colors.white70,
                                    fontSize: 16,
                                  ),
                                  textAlign: TextAlign.center,
                                ),
                                if (isDemo) ...[
                                  const SizedBox(height: 16),
                                  Wrap(
                                    alignment: WrapAlignment.center,
                                    spacing: 12,
                                    runSpacing: 8,
                                    children: [
                                      OutlinedButton.icon(
                                        onPressed: () =>
                                            ref.invalidate(videoFeedProvider),
                                        icon: const Icon(
                                          Icons.refresh,
                                          color: Colors.white,
                                        ),
                                        label: const Text(
                                          'Làm mới feed',
                                          style: TextStyle(color: Colors.white),
                                        ),
                                      ),
                                      ElevatedButton.icon(
                                        onPressed: () =>
                                            context.push('/my-videos'),
                                        icon: const Icon(
                                          Icons.verified_user_outlined,
                                        ),
                                        label: const Text('Video của tôi'),
                                      ),
                                    ],
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  );
                }

                return RefreshIndicator(
                  onRefresh: () => _refreshTab(selectedTab),
                  color: Colors.white,
                  backgroundColor: Colors.black,
                  child: PageView.builder(
                    key: ValueKey(selectedTab),
                    controller: _pageController,
                    scrollDirection: Axis.vertical,
                    itemCount: items.length,
                    onPageChanged: (index) {
                      _currentIndex = index;
                      _syncCurrentFeedToPool(items);
                      _maybeLoadMore(selectedTab, index, items.length);
                    },
                    itemBuilder: (context, index) {
                      final item = items[index];

                      if (item is AdItem) {
                        return AdPlayerWidget(
                          key: ValueKey('ad_${item.id}_$index'),
                          ad: item.ad,
                        );
                      } else if (item is VideoItem) {
                        final video = item.video;

                        return Stack(
                          key: ValueKey('video_${video.videoId}_$index'),
                          fit: StackFit.expand,
                          children: [
                            VideoPlayerWidget(video: video),
                            VideoOverlay(
                              video: video,
                              onCampaignBadgeTap: () {
                                ref
                                    .read(videoRepositoryProvider)
                                    .recordCampaignClick(video.videoId);
                                ScaffoldMessenger.of(context).showSnackBar(
                                  const SnackBar(
                                    content: Text(
                                      'Cảm ơn bạn đã tham gia chiến dịch nông nghiệp Lâm Đồng! 🌲',
                                    ),
                                    duration: Duration(seconds: 2),
                                  ),
                                );
                              },
                            ),
                            VideoActionBar(video: video),
                          ],
                        );
                      }
                      return const SizedBox.shrink();
                    },
                  ),
                );
              },
              loading: () => const ShimmerVideoFeed(),
              error: (error, stackTrace) => Center(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    const Icon(
                      Icons.error_outline,
                      color: Colors.redAccent,
                      size: 64,
                    ),
                    const SizedBox(height: 16),
                    Text(
                      'Lỗi tải danh sách video: ${error.toString()}',
                      style: const TextStyle(color: Colors.white70, fontSize: 14),
                      textAlign: TextAlign.center,
                    ),
                  ],
                ),
              ),
            ),

            // 2. Header Shortcuts: Dùng Stack + Positioned + FittedBox để tuyệt đối không bao giờ tràn lề (overflow)
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              child: SafeArea(
                child: Container(
                  height: 48,
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  child: Stack(
                    children: [
                      // Nút Tìm kiếm ở góc trái
                      Positioned(
                        left: 0,
                        top: 0,
                        bottom: 0,
                        child: Center(
                          child: IconButton(
                            padding: EdgeInsets.zero,
                            constraints: const BoxConstraints(
                              minWidth: 36,
                              minHeight: 36,
                            ),
                            icon: const Icon(
                              Icons.search,
                              color: Colors.white,
                              size: 24,
                            ),
                            tooltip: 'Tìm kiếm',
                            onPressed: () => context.push('/search'),
                          ),
                        ),
                      ),

                      // Cụm 3 Tab ở chính giữa - dùng FittedBox scaleDown tự động co giãn vừa khít màn hình
                      Align(
                        alignment: Alignment.center,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 72),
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                _buildTopTab(
                                  ref,
                                  'Follow',
                                  HomeTab.following,
                                  selectedTab == HomeTab.following,
                                ),
                                _buildDivider(),
                                _buildTopTab(
                                  ref,
                                  'Lâm Đồng',
                                  HomeTab.lamDong,
                                  selectedTab == HomeTab.lamDong,
                                ),
                                _buildDivider(),
                                _buildTopTab(
                                  ref,
                                  'Dành cho bạn',
                                  HomeTab.forYou,
                                  selectedTab == HomeTab.forYou,
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),

                      // Nút Tin nhắn & Thông báo ở góc phải
                      Positioned(
                        right: 0,
                        top: 0,
                        bottom: 0,
                        child: Center(
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              IconButton(
                                padding: EdgeInsets.zero,
                                constraints: const BoxConstraints(
                                  minWidth: 32,
                                  minHeight: 32,
                                ),
                                icon: const Icon(
                                  Icons.chat_bubble_outline,
                                  color: Colors.white,
                                  size: 22,
                                ),
                                tooltip: 'Tin nhắn',
                                onPressed: () => context.push('/inbox'),
                              ),
                              IconButton(
                                padding: EdgeInsets.zero,
                                constraints: const BoxConstraints(
                                  minWidth: 32,
                                  minHeight: 32,
                                ),
                                icon: Icon(
                                  ref.watch(isLocalDemoModeProvider)
                                      ? Icons.verified_user_outlined
                                      : Icons.notifications_outlined,
                                  color: Colors.white,
                                  size: 22,
                                ),
                                tooltip: ref.watch(isLocalDemoModeProvider)
                                    ? 'Video của tôi & Bản quyền'
                                    : 'Thông báo',
                                onPressed: () {
                                  if (ref.read(isLocalDemoModeProvider)) {
                                    context.push('/my-videos');
                                  } else {
                                    context.push('/notifications');
                                  }
                                },
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildDivider() {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 6),
      child: Text(
        '|',
        style: TextStyle(
          color: Colors.white.withAlpha(80),
          fontSize: 11,
        ),
      ),
    );
  }

  Widget _buildTopTab(WidgetRef ref, String title, HomeTab tab, bool isActive) {
    return GestureDetector(
      onTap: () {
        ref.read(homeTabProvider.notifier).state = tab;
      },
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            title,
            style: TextStyle(
              color: isActive ? Colors.white : Colors.white60,
              fontSize: 13,
              fontWeight: isActive ? FontWeight.bold : FontWeight.w600,
              shadows: const [
                Shadow(
                  blurRadius: 8,
                  color: Colors.black54,
                  offset: Offset(0, 1),
                ),
              ],
            ),
          ),
          if (isActive)
            Container(
              margin: const EdgeInsets.only(top: 2),
              height: 2,
              width: 20,
              color: Colors.white,
            ),
        ],
      ),
    );
  }
}
