import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../../core/providers/firebase_providers.dart';
import '../../auth/providers/auth_provider.dart';
import '../../auth/models/profile_model.dart';
import '../../video_feed/models/video_model.dart';
import '../../video_feed/providers/video_provider.dart';
import '../../products/models/product_model.dart';
import '../../store/models/store_model.dart';
import '../repositories/search_repository.dart';

/// Provider cho SearchRepository
final searchRepositoryProvider = Provider<SearchRepository>((ref) {
  return SearchRepository(firestore: ref.watch(firestoreProvider));
});

/// StateProvider lưu trữ từ khóa tìm kiếm hiện tại
final searchQueryProvider = StateProvider<String>((ref) {
  ref.watch(currentUserProvider.select((user) => user?.uid));
  return '';
});

/// StateNotifier quản lý lịch sử tìm kiếm người dùng (lưu trữ trong SharedPreferences)
class SearchHistoryNotifier extends StateNotifier<List<String>> {
  SearchHistoryNotifier({this.userId}) : super([]) {
    _ready = _loadHistory();
  }

  final String? userId;
  late final Future<void> _ready;
  String? get _prefsKey => userId == null ? null : 'search_history.v2.$userId';
  int _version = 0;
  Future<void> _writes = Future.value();

  Future<void> _persist(List<String> snapshot) {
    final key = _prefsKey;
    if (key == null) return Future.value(); // Guest history stays in memory.
    _writes = _writes.catchError((Object _) {}).then((_) async {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringList(key, snapshot);
    });
    return _writes;
  }

  /// Tải lịch sử từ bộ nhớ cục bộ
  Future<void> _loadHistory() async {
    try {
      final key = _prefsKey;
      if (key == null) return;
      final version = _version;
      final prefs = await SharedPreferences.getInstance();
      final history = prefs.getStringList(key) ?? [];
      if (mounted && version == _version) state = history;
    } catch (_) {}
  }

  /// Thêm một từ khóa tìm kiếm mới vào lịch sử
  Future<void> addQuery(String query, WidgetRef? ref) async {
    final cleanQuery = query.trim();
    if (!mounted || cleanQuery.isEmpty) return;
    final actor = ref?.read(currentUserProvider)?.uid;
    await _ready;
    if (!mounted) return;

    final newList = List<String>.from(state);
    newList.remove(cleanQuery); // Xóa nếu đã tồn tại để đưa lên đầu
    newList.insert(0, cleanQuery); // Thêm vào đầu danh sách

    if (newList.length > 10) {
      newList.removeLast(); // Giới hạn tối đa 10 mục
    }

    ++_version;
    state = newList;
    await _persist(List.unmodifiable(newList));

    // Ghi nhận sở thích từ tìm kiếm (Search weight: 2)
    if (ref != null && mounted && actor != null && actor == userId) {
      final user = ref.read(currentUserProvider);
      if (user?.uid == actor) {
        await ref
            .read(videoRepositoryProvider)
            .recordInterest(
              tags: [cleanQuery], // Coi từ khóa là 1 tag tiềm năng
              currentUid: actor,
              weight: 2,
            );
      }
    }
  }

  /// Xóa toàn bộ lịch sử tìm kiếm
  Future<void> clearHistory() async {
    await _ready;
    if (!mounted) return;
    ++_version;
    state = [];
    await _persist(const []);
  }

  Future<void> removeQuery(String query) async {
    await _ready;
    if (!mounted) return;
    ++_version;
    state = state.where((item) => item != query).toList();
    await _persist(List.unmodifiable(state));
  }
}

/// Provider lịch sử tìm kiếm
final searchHistoryProvider =
    StateNotifierProvider<SearchHistoryNotifier, List<String>>((ref) {
      return SearchHistoryNotifier(userId: ref.watch(currentUserProvider)?.uid);
    });

/// FutureProvider danh sách hashtag thịnh hành
final trendingTagsProvider = FutureProvider<List<String>>((ref) {
  return ref.watch(searchRepositoryProvider).loadTrendingTags();
});

/// FutureProvider danh sách video thịnh hành (khi ô tìm kiếm trống)
final trendingVideosProvider = FutureProvider<List<VideoModel>>((ref) {
  return ref.watch(searchRepositoryProvider).loadTrendingVideos();
});

/// FutureProvider danh sách kết quả tìm kiếm người dùng
class SearchResults<T> {
  final List<T> items;
  final DocumentSnapshot<Map<String, dynamic>>? cursor;
  final bool isLoading;
  final bool hasMore;
  final Object? error;
  bool get hasError => error != null;
  List<T>? get valueOrNull => items;
  const SearchResults({
    this.items = const [],
    this.cursor,
    this.isLoading = false,
    this.hasMore = true,
    this.error,
  });
}

/// Only pagination state: the matching algorithm lives in the repository.
class SearchResultsController<T> extends StateNotifier<SearchResults<T>> {
  final Future<SearchPage<T>> Function(DocumentSnapshot<Map<String, dynamic>>?)
  _load;
  SearchResultsController(this._load) : super(SearchResults<T>()) {
    loadMore();
  }
  Future<void> loadMore() async {
    if (state.isLoading || !state.hasMore) return;
    final previous = state;
    state = SearchResults(
      items: previous.items,
      cursor: previous.cursor,
      isLoading: true,
      hasMore: previous.hasMore,
    );
    try {
      final page = await _load(previous.cursor);
      if (!mounted) return;
      state = SearchResults(
        items: [...previous.items, ...page.items],
        cursor: page.cursor,
        hasMore: page.hasMore,
      );
    } catch (error) {
      if (!mounted) return;
      state = SearchResults(
        items: previous.items,
        cursor: previous.cursor,
        hasMore: previous.hasMore,
        error: error,
      );
    }
  }
}

final userSearchResultsProvider = StateNotifierProvider.autoDispose
    .family<
      SearchResultsController<ProfileModel>,
      SearchResults<ProfileModel>,
      String
    >((ref, key) {
      final repo = ref.watch(searchRepositoryProvider);
      return SearchResultsController(
        (cursor) => repo.searchUsersPage(key, after: cursor),
      );
    });
final videoSearchResultsProvider = StateNotifierProvider.autoDispose
    .family<
      SearchResultsController<VideoModel>,
      SearchResults<VideoModel>,
      String
    >((ref, key) {
      final repo = ref.watch(searchRepositoryProvider);
      return SearchResultsController(
        (cursor) => repo.searchVideosPage(key, after: cursor),
      );
    });

final productSearchResultsProvider = FutureProvider.autoDispose
    .family<List<ProductModel>, String>((ref, query) {
      return ref.watch(searchRepositoryProvider).searchProducts(query);
    });
final storeSearchResultsProvider = FutureProvider.autoDispose
    .family<List<StoreModel>, String>((ref, query) {
      return ref.watch(searchRepositoryProvider).searchStores(query);
    });
final techniqueSearchResultsProvider = FutureProvider.autoDispose
    .family<List<VideoModel>, String>((ref, query) {
      return ref
          .watch(searchRepositoryProvider)
          .searchVideos(query, techniquesOnly: true);
    });
