import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../models/video_model.dart';
import '../repositories/video_repository.dart';
import 'video_provider.dart';

class PagedVideoFeed extends AsyncNotifier<List<VideoModel>> {
  final bool local;
  PagedVideoFeed({this.local = false});
  DocumentSnapshot<Map<String, dynamic>>? _cursor;
  bool hasMore = true, _loadingMore = false;
  int _generation = 0;
  String? _uid;
  final Set<String> _revoked = {};
  @override
  Future<List<VideoModel>> build() async {
    final generation = ++_generation;
    final repo = ref.watch(videoRepositoryProvider);
    final uid = (await ref.watch(feedSessionProvider.future))?.uid;
    if (generation != _generation) return [];
    _uid = uid;
    _cursor = null;
    hasMore = true;
    _loadingMore = false;
    _revoked.clear();
    final page = await _page(repo, uid, {});
    if (generation != _generation) return [];
    _cursor = page.lastDocument;
    hasMore = page.hasMore;
    return page.videos.where((v) => v.isPubliclyApproved).toList();
  }

  Future<FeedPage> _page(
    VideoRepository repo,
    String? uid,
    Set<String> exclude,
  ) => local
      ? repo.fetchLamDongVideosPage(
          currentUid: uid,
          startAfter: _cursor,
          excludeIds: exclude,
        )
      : repo.fetchRecommendedVideosPage(
          currentUid: uid,
          startAfter: _cursor,
          excludeIds: exclude,
        );
  Future<void> loadMore() async {
    if (_loadingMore || !hasMore || !state.hasValue || state.isLoading) return;
    final generation = _generation;
    _loadingMore = true;
    try {
      final page = await _page(ref.read(videoRepositoryProvider), _uid, {
        ...state.value!.map((v) => v.videoId),
        ..._revoked,
      });
      if (generation != _generation) return;
      _cursor = page.lastDocument;
      hasMore = page.hasMore;
      final seen = {..._revoked};
      state = AsyncData(
        [
          ...state.value!,
          ...page.videos,
        ].where((v) => v.isPubliclyApproved && seen.add(v.videoId)).toList(),
      );
    } finally {
      if (generation == _generation) _loadingMore = false;
    }
  }

  void evictVideo(String id) {
    _revoked.add(id);
    if (state.hasValue)
      state = AsyncData(state.value!.where((v) => v.videoId != id).toList());
  }
}
