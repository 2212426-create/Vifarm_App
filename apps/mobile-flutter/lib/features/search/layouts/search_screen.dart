import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../../shared/widgets/follow_button.dart';
import '../../../shared/widgets/safe_image.dart';
import '../../auth/models/profile_model.dart';
import '../../profile/providers/profile_provider.dart';
import '../../video_feed/models/video_model.dart';
import '../../products/models/product_model.dart';
import '../../store/models/store_model.dart';
import '../providers/search_provider.dart';
import '../../auth/providers/auth_provider.dart';

class SearchScreen extends ConsumerStatefulWidget {
  const SearchScreen({super.key});
  @override
  ConsumerState<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends ConsumerState<SearchScreen> {
  final _controller = TextEditingController();
  final _focusNode = FocusNode();
  Timer? _debounce;

  @override
  void initState() {
    super.initState();
    _controller.text = ref.read(searchQueryProvider);
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _controller.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  void _search(String value, {bool save = false}) {
    _debounce?.cancel();
    final uid = ref.read(currentUserProvider)?.uid;
    if (save) {
      ref.read(searchQueryProvider.notifier).state = value.trim();
      ref.read(searchHistoryProvider.notifier).addQuery(value, ref);
      FocusScope.of(context).unfocus();
    } else {
      _debounce = Timer(const Duration(milliseconds: 400), () {
        if (mounted && ref.read(currentUserProvider)?.uid == uid) {
          ref.read(searchQueryProvider.notifier).state = value.trim();
        }
      });
    }
  }

  void _select(String value) {
    _controller.text = value;
    _search(value, save: true);
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<String?>(currentUserProvider.select((user) => user?.uid), (
      previous,
      next,
    ) {
      if (previous != next) {
        _debounce?.cancel();
        _controller.clear();
      }
    });
    final query = ref.watch(searchQueryProvider);
    return DefaultTabController(
      length: 6,
      child: Scaffold(
        appBar: AppBar(
          leading: BackButton(
            onPressed: () =>
                context.canPop() ? context.pop() : context.go('/home'),
          ),
          titleSpacing: 0,
          title: TextField(
            controller: _controller,
            focusNode: _focusNode,
            textInputAction: TextInputAction.search,
            onChanged: (value) => _search(value),
            onSubmitted: (value) => _search(value, save: true),
            decoration: InputDecoration(
              hintText: 'Tìm nông sản, video, kỹ thuật...',
              hintStyle: const TextStyle(fontSize: 13),
              prefixIcon: const Icon(Icons.search),
              suffixIcon: _controller.text.isEmpty
                  ? null
                  : IconButton(
                      tooltip: 'Xóa từ khóa',
                      icon: const Icon(Icons.close),
                      onPressed: () {
                        _controller.clear();
                        _search('');
                      },
                    ),
              contentPadding: const EdgeInsets.symmetric(horizontal: 12),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(24),
              ),
            ),
          ),
          actions: const [SizedBox(width: 12)],
        ),
        body: SafeArea(
          top: false,
          child: query.isEmpty
              ? _discovery()
              : Column(
                  children: [
                    const TabBar(
                      isScrollable: true,
                      tabs: [
                        Tab(text: 'Tất cả'),
                        Tab(text: 'Nông sản'),
                        Tab(text: 'Video'),
                        Tab(text: 'Cửa hàng'),
                        Tab(text: 'Người dùng'),
                        Tab(text: 'Kỹ thuật'),
                      ],
                    ),
                    Expanded(
                      child: TabBarView(
                        children: [
                          _allResultsView(query),
                          _results(
                            ref.watch(productSearchResultsProvider(query)),
                            (product) => _productTile(product),
                            () => ref.invalidate(
                              productSearchResultsProvider(query),
                            ),
                          ),
                          _videosView(query),
                          _results(
                            ref.watch(storeSearchResultsProvider(query)),
                            (store) => _storeTile(store),
                            () => ref.invalidate(
                              storeSearchResultsProvider(query),
                            ),
                          ),
                          _pagedResults(
                            ref.watch(userSearchResultsProvider(query)),
                            (profile) => _SearchUser(profile: profile),
                            () => ref
                                .read(userSearchResultsProvider(query).notifier)
                                .loadMore(),
                          ),
                          _techniquesView(query),
                        ],
                      ),
                    ),
                  ],
                ),
        ),
      ),
    );
  }

  Widget _discovery() {
    final history = ref.watch(searchHistoryProvider);
    final tags = ref.watch(trendingTagsProvider);
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Text(
          'Khám phá nông nghiệp',
          style: Theme.of(context).textTheme.titleLarge,
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          children: [
            ActionChip(
              avatar: const Icon(Icons.storefront, size: 18),
              label: const Text('Chợ nông nghiệp'),
              onPressed: () => context.go('/marketplace'),
            ),
            ActionChip(
              avatar: const Icon(Icons.menu_book, size: 18),
              label: const Text('Kho kỹ thuật'),
              onPressed: () => context.push('/saved-techniques'),
            ),
          ],
        ),
        if (history.isNotEmpty) ...[
          const SizedBox(height: 16),
          Row(
            children: [
              const Expanded(
                child: Text(
                  'Lịch sử tìm kiếm',
                  style: TextStyle(fontWeight: FontWeight.bold),
                ),
              ),
              TextButton(
                onPressed: () =>
                    ref.read(searchHistoryProvider.notifier).clearHistory(),
                child: const Text('Xóa tất cả'),
              ),
            ],
          ),
          for (final item in history)
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.history),
              title: Text(item),
              onTap: () => _select(item),
              trailing: IconButton(
                tooltip: 'Xóa lịch sử',
                icon: const Icon(Icons.close),
                onPressed: () =>
                    ref.read(searchHistoryProvider.notifier).removeQuery(item),
              ),
            ),
        ],
        const SizedBox(height: 16),
        tags.when(
          data: (values) => values.isEmpty
              ? const SizedBox.shrink()
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Hashtag từ video công khai gần đây',
                      style: TextStyle(fontWeight: FontWeight.bold),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      children: [
                        for (final tag in values)
                          ActionChip(
                            label: Text(tag),
                            onPressed: () => _select(tag),
                          ),
                      ],
                    ),
                  ],
                ),
          loading: () => const LinearProgressIndicator(),
          error: (_, _) => TextButton(
            onPressed: () => ref.invalidate(trendingTagsProvider),
            child: const Text('Tải lại chủ đề'),
          ),
        ),
      ],
    );
  }

  Widget _allResultsView(String query) {
    final productsAsync = ref.watch(productSearchResultsProvider(query));
    final videosAsync = ref.watch(videoSearchResultsProvider(query));
    final storesAsync = ref.watch(storeSearchResultsProvider(query));
    final usersAsync = ref.watch(userSearchResultsProvider(query));
    final techniquesAsync = ref.watch(techniqueSearchResultsProvider(query));

    final isLoading =
        productsAsync.isLoading &&
        videosAsync.isLoading &&
        storesAsync.isLoading &&
        usersAsync.isLoading &&
        techniquesAsync.isLoading;

    if (isLoading) {
      return const Center(child: CircularProgressIndicator());
    }

    final products = productsAsync.valueOrNull ?? [];
    final videos = videosAsync.valueOrNull ?? [];
    final stores = storesAsync.valueOrNull ?? [];
    final users = usersAsync.valueOrNull ?? [];
    final techniques = techniquesAsync.valueOrNull ?? [];

    final hasAnyData =
        products.isNotEmpty ||
        videos.isNotEmpty ||
        stores.isNotEmpty ||
        users.isNotEmpty ||
        techniques.isNotEmpty;

    final searchPending =
        videosAsync.isLoading ||
        usersAsync.isLoading ||
        productsAsync.isLoading ||
        storesAsync.isLoading ||
        techniquesAsync.isLoading;
    final hasAnyError =
        productsAsync.hasError ||
        storesAsync.hasError ||
        techniquesAsync.hasError ||
        videosAsync.hasError ||
        usersAsync.hasError;
    final futureErrors = <Widget>[
      _futureSearchRetry(
        productsAsync,
        () => ref.invalidate(productSearchResultsProvider(query)),
        'nông sản',
      ),
      _futureSearchRetry(
        storesAsync,
        () => ref.invalidate(storeSearchResultsProvider(query)),
        'cửa hàng',
      ),
      _futureSearchRetry(
        techniquesAsync,
        () => ref.invalidate(techniqueSearchResultsProvider(query)),
        'kỹ thuật',
      ),
    ];
    if (!hasAnyData && searchPending)
      return const Center(child: CircularProgressIndicator());
    if (!hasAnyData) {
      return ListView(
        padding: const EdgeInsets.all(12),
        children: [
          ...futureErrors,
          _searchContinuation(
            videosAsync,
            () =>
                ref.read(videoSearchResultsProvider(query).notifier).loadMore(),
          ),
          _searchContinuation(
            usersAsync,
            () =>
                ref.read(userSearchResultsProvider(query).notifier).loadMore(),
          ),
          if (!videosAsync.hasMore && !usersAsync.hasMore && !hasAnyError)
            const Center(child: Text('Không tìm thấy kết quả phù hợp.')),
        ],
      );
    }

    return Builder(
      builder: (context) {
        final tabController = DefaultTabController.of(context);
        return ListView(
          padding: const EdgeInsets.all(12),
          children: [
            ...futureErrors,
            if (products.isNotEmpty) ...[
              _sectionHeader(
                'Nông sản (${products.length})',
                onSeeMore: () => tabController.animateTo(1),
              ),
              for (final p in products.take(3)) _productTile(p),
              const SizedBox(height: 12),
            ],
            if (videos.isNotEmpty) ...[
              _sectionHeader(
                'Video (${videos.length})',
                onSeeMore: () => tabController.animateTo(2),
              ),
              for (final v in videos.take(3)) _videoTile(v),
              const SizedBox(height: 12),
            ],
            if (stores.isNotEmpty) ...[
              _sectionHeader(
                'Cửa hàng (${stores.length})',
                onSeeMore: () => tabController.animateTo(3),
              ),
              for (final s in stores.take(3)) _storeTile(s),
              const SizedBox(height: 12),
            ],
            if (users.isNotEmpty) ...[
              _sectionHeader(
                'Người dùng (${users.length})',
                onSeeMore: () => tabController.animateTo(4),
              ),
              for (final u in users.take(3)) _SearchUser(profile: u),
              const SizedBox(height: 12),
            ],
            _searchContinuation(
              videosAsync,
              () => ref
                  .read(videoSearchResultsProvider(query).notifier)
                  .loadMore(),
            ),
            _searchContinuation(
              usersAsync,
              () => ref
                  .read(userSearchResultsProvider(query).notifier)
                  .loadMore(),
            ),
            if (techniques.isNotEmpty) ...[
              _sectionHeader(
                'Kỹ thuật (${techniques.length})',
                onSeeMore: () => tabController.animateTo(5),
              ),
              for (final t in techniques.take(3)) _videoTile(t),
            ],
          ],
        );
      },
    );
  }

  Widget _sectionHeader(String title, {required VoidCallback onSeeMore}) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(
          title,
          style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
        ),
        TextButton(onPressed: onSeeMore, child: const Text('Xem thêm')),
      ],
    );
  }

  Widget _futureSearchRetry<T>(
    AsyncValue<List<T>> state,
    VoidCallback retry,
    String label,
  ) => state.hasError
      ? TextButton(
          onPressed: retry,
          child: Text('Không tải được kết quả $label. Thử lại'),
        )
      : const SizedBox.shrink();

  Widget _searchContinuation<T>(SearchResults<T> state, VoidCallback more) {
    final label = T == VideoModel ? 'video' : 'người dùng';
    if (state.isLoading) return const LinearProgressIndicator();
    if (state.hasError)
      return TextButton(
        onPressed: more,
        child: Text('Không tải được $label. Thử lại'),
      );
    if (state.hasMore)
      return TextButton(onPressed: more, child: Text('Tìm thêm $label'));
    return const SizedBox.shrink();
  }

  Widget _pagedResults<T>(
    SearchResults<T> state,
    Widget Function(T) item,
    VoidCallback more,
  ) {
    if (state.items.isEmpty && state.isLoading)
      return const Center(child: CircularProgressIndicator());
    return ListView(
      padding: const EdgeInsets.all(12),
      children: [
        for (final value in state.items) item(value),
        if (state.items.isEmpty && !state.isLoading && !state.hasError)
          Padding(
            padding: const EdgeInsets.all(16),
            child: Text(
              state.hasMore
                  ? 'Chưa thấy kết quả trong phần đã tìm. Có thể tìm tiếp.'
                  : 'Không tìm thấy kết quả phù hợp.',
            ),
          ),
        _searchContinuation(state, more),
      ],
    );
  }

  Widget _results<T>(
    AsyncValue<List<T>> value,
    Widget Function(T) item,
    VoidCallback retry,
  ) => value.when(
    loading: () => const Center(child: CircularProgressIndicator()),
    error: (_, _) => Center(
      child: TextButton(
        onPressed: retry,
        child: const Text('Không tải được kết quả. Thử lại'),
      ),
    ),
    data: (items) => items.isEmpty
        ? const Center(child: Text('Không tìm thấy kết quả phù hợp.'))
        : ListView.builder(
            padding: const EdgeInsets.all(12),
            itemCount: items.length + 1,
            itemBuilder: (context, index) => index < items.length
                ? item(items[index])
                : const Padding(
                    padding: EdgeInsets.all(16),
                    child: Text(
                      'Hiển thị tối đa 20 kết quả. Thêm từ khóa để thu hẹp tìm kiếm.',
                    ),
                  ),
          ),
  );

  Widget _videosView(String query) => _pagedResults(
    ref.watch(videoSearchResultsProvider(query)),
    (video) => _videoTile(video),
    () => ref.read(videoSearchResultsProvider(query).notifier).loadMore(),
  );

  Widget _techniquesView(String query) => _results(
    ref.watch(techniqueSearchResultsProvider(query)),
    (video) => _videoTile(video),
    () => ref.invalidate(techniqueSearchResultsProvider(query)),
  );

  Widget _productTile(ProductModel product) => _tile(
    image: SafeImage.getFirstValidUrl(product.images),
    title: product.name,
    subtitle:
        '${product.saleType == 'fixed_price' ? '${product.listedPrice}đ / ${product.unit}' : 'Báo giá • Tham khảo ${product.referencePrice}đ'}\n${product.region}',
    onTap: () => context.push('/marketplace/products/${product.id}'),
  );

  Widget _storeTile(StoreModel store) => _tile(
    image: store.avatarUrl,
    title: store.storeName,
    subtitle: store.region,
    onTap: () => context.push('/store/${store.storeId}'),
  );

  Widget _videoTile(VideoModel video) => _tile(
    image: video.thumbnailUri,
    title: video.description,
    subtitle: '@${video.username} • ${video.watchCount} lượt xem',
    onTap: () => context.push('/video/${video.videoId}'),
  );

  Widget _tile({
    String? image,
    required String title,
    required String subtitle,
    required VoidCallback onTap,
  }) => Card(
    child: ListTile(
      isThreeLine: true,
      leading: SafeImage(
        imageUrl: image,
        width: 64,
        height: 64,
        fit: BoxFit.cover,
        borderRadius: BorderRadius.circular(10),
      ),
      title: Text(title, maxLines: 2, overflow: TextOverflow.ellipsis),
      subtitle: Text(subtitle, maxLines: 2, overflow: TextOverflow.ellipsis),
      onTap: onTap,
    ),
  );
}

class _SearchUser extends ConsumerWidget {
  final ProfileModel profile;
  const _SearchUser({required this.profile});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final current =
        ref.watch(userProfileStreamProvider(profile.userId)).valueOrNull ??
        profile;
    return Card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          ListTile(
            leading: SafeImage(
              imageUrl: current.avatarUrl,
              width: 44,
              height: 44,
              borderRadius: BorderRadius.circular(22),
              placeholderIcon: Icons.person,
            ),
            title: Text(
              current.fullname.isEmpty ? current.username : current.fullname,
            ),
            subtitle: Text('@${current.username}'),
            onTap: () => context.push('/user/${profile.userId}'),
          ),
          Padding(
            padding: const EdgeInsets.only(right: 12, bottom: 8),
            child: FollowButton(
              targetUid: profile.userId,
              targetUsername: current.username,
            ),
          ),
        ],
      ),
    );
  }
}
