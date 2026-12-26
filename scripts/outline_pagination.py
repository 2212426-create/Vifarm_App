from pathlib import Path
p=Path('apps/mobile-flutter/lib/features/video_feed/providers/video_provider.dart');s=p.read_text(encoding='utf-8')
s=s.replace("import 'feed_pagination_provider.dart';", "import 'paged_video_feed.dart';\nexport '../../auth/providers/local_demo_auth_provider.dart' show isLocalDemoModeProvider;")
start=s.index('final videoFeedProvider = FutureProvider');end=s.index('/// FutureProvider',s.index('final lamDongVideoFeedProvider',start))
s=s[:start]+'''final videoFeedProvider = AsyncNotifierProvider<PagedVideoFeed, List<VideoModel>>(PagedVideoFeed.new);
final lamDongVideoFeedProvider = AsyncNotifierProvider<PagedVideoFeed, List<VideoModel>>(() => PagedVideoFeed(local: true));

'''+s[end:]
s=s.replace('  final continuation = ref.watch(feedContinuationProvider);','').replace('        if (selectedTab == HomeTab.forYou) ...continuation,','')
p.write_text(s,encoding='utf-8')
p=Path('apps/mobile-flutter/lib/features/video_feed/layouts/video_feed_screen.dart');s=p.read_text(encoding='utf-8').replace("import '../providers/feed_pagination_provider.dart';",'')
s=s.replace('selectedTab == HomeTab.forYou &&', 'selectedTab != HomeTab.following &&')
s=s.replace('.read(feedContinuationProvider.notifier)', '.read(selectedTab == HomeTab.lamDong ? lamDongVideoFeedProvider.notifier : videoFeedProvider.notifier)')
p.write_text(s,encoding='utf-8')
p=Path('apps/mobile-flutter/test/video_feed_permission_test.dart');s=p.read_text(encoding='utf-8')
s="import 'package:toptop_flutter/features/video_feed/providers/paged_video_feed.dart';\nimport 'package:toptop_flutter/features/video_feed/models/video_model.dart';\n"+s
pos=s.index('void main()')
s=s[:pos]+'''class _FeedOverride extends PagedVideoFeed {
  final Future<List<VideoModel>> Function() load;
  _FeedOverride(this.load);
  @override
  Future<List<VideoModel>> build() => load();
}

'''+s[pos:]
s=s.replace('videoFeedProvider.overrideWith((ref) async {','videoFeedProvider.overrideWith(() => _FeedOverride(() async {').replace("lamDongVideoFeedProvider.overrideWith((ref) async => []),", "lamDongVideoFeedProvider.overrideWith(() => _FeedOverride(() async => [])),")
s=s.replace("code: 'permission-denied',\n              );\n            }),", "code: 'permission-denied',\n              );\n            })),")
p.write_text(s,encoding='utf-8')
