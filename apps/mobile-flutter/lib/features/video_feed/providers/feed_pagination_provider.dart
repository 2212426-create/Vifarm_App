import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../auth/providers/auth_provider.dart';
import '../models/video_model.dart';
import '../repositories/video_repository.dart';
import 'video_provider.dart';

class FeedContinuation extends StateNotifier<List<VideoModel>> {
  FeedContinuation(this.readRepository, this.uid, this.initial) : super([]);
  final VideoRepository Function() readRepository;
  bool _started = false;
  final String? uid;
  final List<VideoModel> initial;
  DocumentSnapshot<Map<String, dynamic>>? _cursor;
  bool hasMore = true;
  bool loading = false;
  Future<void> loadMore() async {
    if (loading || !hasMore) return;
    loading = true;
    try {
      final repository = readRepository();
      if (!_started) {
        _cursor = repository.firstRecommendedPage?.lastDocument;
        hasMore = repository.firstRecommendedPage?.hasMore ?? true;
        _started = true;
      }
      if (!hasMore) return;
      final page = await repository.fetchRecommendedVideosPage(
        currentUid: uid,
        startAfter: _cursor,
        excludeIds: {
          ...initial.map((v) => v.videoId),
          ...state.map((v) => v.videoId),
        },
      );
      if (!mounted) return;
      _cursor = page.lastDocument;
      hasMore = page.hasMore;
      state = [...state, ...page.videos];
    } finally {
      loading = false;
    }
  }
}

final feedContinuationProvider =
    StateNotifierProvider<FeedContinuation, List<VideoModel>>((ref) {
      final initial =
          ref.watch(videoFeedProvider).valueOrNull ?? const <VideoModel>[];
      return FeedContinuation(
        () => ref.read(videoRepositoryProvider),
        ref.watch(currentUserProvider)?.uid,
        initial,
      );
    });
