import '../../../core/router/auth_navigation.dart';
import '../../auth/providers/auth_provider.dart';
import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../shared/widgets/shimmer_loading.dart';
import '../providers/video_provider.dart';

import '../widgets/video_action_bar.dart';
import '../widgets/video_overlay.dart';
import '../widgets/video_player_widget.dart';
import '../widgets/ad_player_widget.dart';
import '../models/feed_item.dart';
import '../services/volume_sync_service.dart';
import '../services/video_controller_pool.dart';

/// Màn hình chính phát video cuộn dọc (Video Feed)
class VideoFeedScreen extends ConsumerStatefulWidget {
  const VideoFeedScreen({super.key});

  @override
  ConsumerState<VideoFeedScreen> createState() => _VideoFeedScreenState();
}

class _VideoFeedScreenState extends ConsumerState<VideoFeedScreen>
    with WidgetsBindingObserver {
  List<FeedItem>? _items;
  int _index = 0;
  HomeTab? _tab;
  late VideoControllerPool _pool;
  bool _disposed = false;
  final _pages = PageController(keepPage: false);
  @override
  void initState() {
    super.initState();
    _pool = ref.read(videoControllerPoolProvider);
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    _disposed = true;
    _pages.dispose();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (!_disposed) _pool.setAppResumed(state == AppLifecycleState.resumed);
  }

  void _syncPool(List<FeedItem> items) {
    if (!_disposed)
      _pool.updateFeedPosition(items: items, currentIndex: _index);
  }

  @override
  Widget build(BuildContext context) {
    ref.watch(volumeSyncServiceProvider);
    final feedState = ref.watch(homeFeedProvider);
    final selectedTab = ref.watch(homeTabProvider);

    return Scaffold(
      backgroundColor: Colors.black,
      body: GestureDetector(
        behavior: HitTestBehavior.translucent,
        onHorizontalDragUpdate: (_) {
          // Chặn các thao tác vuốt ngang vô tình lôi sang trang cá nhân khi dùng tay trái
        },
        child: Stack(
          children: [
            // 1. Màn hình Feed chính
            feedState.when(
              skipLoadingOnReload: false,
              skipLoadingOnRefresh: false,
              data: (items) {
                if (_tab != selectedTab) {
                  _index = 0;
                  _tab = selectedTab;
                  _items = null;
                }
                if (!identical(_items, items)) {
                  final previous = _items;
                  final current = previous != null && _index < previous.length
                      ? previous[_index]
                      : null;
                  // An optional ad appearing/disappearing before this page must
                  // not move the user to a different ordinary video.
                  if (current is VideoItem) {
                    final retained = items.indexWhere(
                      (item) => item is VideoItem && item.id == current.id,
                    );
                    if (retained >= 0) _index = retained;
                  }
                  _index = items.isEmpty
                      ? 0
                      : _index.clamp(0, items.length - 1).toInt();
                  _items = items;
                  WidgetsBinding.instance.addPostFrameCallback((_) {
                    if (mounted && identical(_items, items)) {
                      if (_pages.hasClients && _pages.page?.round() != _index) {
                        _pages.jumpToPage(_index);
                      }
                      _syncPool(items);
                    }
                  });
                }
                if (items.isEmpty) {
                  return Center(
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
                              : selectedTab == HomeTab.following
                              ? 'Chưa có video từ người bạn theo dõi.'
                              : 'Chưa có video công khai đã được kiểm duyệt.',
                          style: const TextStyle(
                            color: Colors.white70,
                            fontSize: 16,
                          ),
                        ),
                        TextButton(
                          onPressed: () {
                            if (selectedTab == HomeTab.lamDong) {
                              ref.invalidate(lamDongVideoFeedProvider);
                            } else if (selectedTab == HomeTab.following) {
                              ref.invalidate(followingVideoFeedProvider);
                            } else {
                              ref.invalidate(videoFeedProvider);
                            }
                          },
                          child: const Text('Làm mới feed'),
                        ),
                        TextButton(
                          onPressed: () => context.push('/my-copyright-videos'),
                          child: const Text('Video của tôi'),
                        ),
                      ],
                    ),
                  );
                }

                return RefreshIndicator(
                  onRefresh: () async {
                    if (selectedTab == HomeTab.lamDong) {
                      ref.invalidate(lamDongVideoFeedProvider);
                      await ref.read(lamDongVideoFeedProvider.future);
                    } else if (selectedTab == HomeTab.following) {
                      ref.invalidate(followingAuthorIdsProvider);
                      ref.invalidate(followingVideoFeedProvider);
                      await ref.read(followingVideoFeedProvider.future);
                    } else {
                      ref.invalidate(videoFeedProvider);
                      await ref.read(videoFeedProvider.future);
                    }
                  },
                  color: Colors.white,
                  backgroundColor: Colors.black,
                  child: PageView.builder(
                    controller: _pages,
                    key: ValueKey(selectedTab),
                    scrollDirection: Axis.vertical,
                    itemCount: items.length,
                    onPageChanged: (index) async {
                      if (kDebugMode)
                        debugPrint(
                          '[Feed] page=$index kind=${items[index] is AdItem ? "ad" : "video"}',
                        );
                      _index = index;
                      _syncPool(items);
                      if (selectedTab != HomeTab.following &&
                          index >= items.length - 4) {
                        try {
                          await ref
                              .read(
                                selectedTab == HomeTab.lamDong
                                    ? lamDongVideoFeedProvider.notifier
                                    : videoFeedProvider.notifier,
                              )
                              .loadMore();
                        } catch (_) {
                          if (context.mounted)
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(
                                content: Text(
                                  'Không thể tải thêm video. Hãy kéo để thử lại.',
                                ),
                              ),
                            );
                        }
                      }
                    },
                    itemBuilder: (context, index) {
                      final item = items[index];

                      // Key theo id: khi quảng cáo được chèn vào sau, các trang dịch chỉ số;
                      // không có key thì State (và VideoPlayerController) của video cũ bị gán cho video khác.
                      if (item is AdItem) {
                        return Semantics(
                          key: ValueKey('ad_${item.id}_$index'),
                          identifier: 'feed-ad-${item.id}',
                          child: AdPlayerWidget(ad: item.ad),
                        );
                      } else if (item is VideoItem) {
                        final video = item.video;

                        return Semantics(
                          key: ValueKey('video_${video.videoId}_$index'),
                          identifier: 'feed-video-${video.videoId}',
                          child: Stack(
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
                          ),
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
                      'Không thể tải video. Vui lòng thử lại.',
                      style: const TextStyle(
                        color: Colors.white70,
                        fontSize: 14,
                      ),
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 12),
                    TextButton.icon(
                      onPressed: () {
                        switch (selectedTab) {
                          case HomeTab.forYou:
                            ref.invalidate(videoFeedProvider);
                          case HomeTab.lamDong:
                            ref.invalidate(lamDongVideoFeedProvider);
                          case HomeTab.following:
                            ref.invalidate(followingAuthorIdsProvider);
                            ref.invalidate(followingVideoFeedProvider);
                        }
                      },
                      icon: const Icon(Icons.refresh, color: Colors.white),
                      label: const Text(
                        'Thử lại',
                        style: TextStyle(color: Colors.white),
                      ),
                    ),
                  ],
                ),
              ),
            ),

            // 2. Header Shortcuts: Dùng Stack + Positioned + FittedBox để tuyệt đối không bao giờ tràn lề (overflow)
            SafeArea(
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
                        padding: const EdgeInsets.only(left: 48, right: 96),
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
                              icon: const Icon(
                                Icons.notifications_outlined,
                                color: Colors.white,
                                size: 22,
                              ),
                              tooltip: 'Thông báo',
                              onPressed: () => context.push('/notifications'),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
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
        style: TextStyle(color: Colors.white.withAlpha(80), fontSize: 11),
      ),
    );
  }

  Widget _buildTopTab(WidgetRef ref, String title, HomeTab tab, bool isActive) {
    return GestureDetector(
      onTap: () {
        if (tab == HomeTab.following && ref.read(currentUserProvider) == null) {
          requestAuthentication(ref.context);
          return;
        }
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
