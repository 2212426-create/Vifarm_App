import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/utils/text_utils.dart';
import '../../../shared/widgets/shimmer_loading.dart';
import '../../../shared/widgets/safe_image.dart';
import '../../video_feed/models/video_model.dart';
import '../../../core/providers/firebase_providers.dart';
import '../../video_feed/repositories/video_feed_query.dart';

final hashtagVideosProvider =
    StreamProvider.family<List<VideoModel>, ({String tag, String sort})>((
      ref,
      arg,
    ) async* {
      final firestore = ref.watch(firestoreProvider);
      final rawTag = arg.tag.trim().replaceAll('#', '').toLowerCase();
      final cleanTag = TextUtils.normalizeHashtag(arg.tag);

      final variants = {
        cleanTag,
        rawTag,
        if (rawTag.isNotEmpty) '#$rawTag',
        if (cleanTag.isNotEmpty) '#$cleanTag',
      }.where((s) => s.isNotEmpty).toList();

      final baseQuery = publicVideoFeedQuery(firestore, ordered: false);

      Stream<List<VideoModel>> queryStream;
      try {
        queryStream = baseQuery
            .where('hashtags', arrayContainsAny: variants)
            .snapshots()
            .map(
              (snapshot) => snapshot.docs
                  .map((doc) => VideoModel.fromMap(doc.data(), doc.id))
                  .toList(),
            );
      } catch (_) {
        queryStream = baseQuery.limit(50).snapshots().map((snapshot) {
          return snapshot.docs
              .map((doc) => VideoModel.fromMap(doc.data(), doc.id))
              .where((v) {
                final text = '${v.description} ${v.hashtags.join(' ')}'.toLowerCase();
                final textNorm = TextUtils.removeDiacritics(text);
                return text.contains(rawTag) || (cleanTag.isNotEmpty && textNorm.contains(cleanTag));
              })
              .toList();
        });
      }

      await for (final list in queryStream) {
        var sortedList = List<VideoModel>.from(list);
        if (arg.sort == 'Mới nhất') {
          sortedList.sort((a, b) => b.timestamp.compareTo(a.timestamp));
        } else if (arg.sort == 'Thịnh hành') {
          sortedList.sort((a, b) {
            final scoreA = a.watchCount + (a.totalLikes * 2) + (a.totalComments * 3);
            final scoreB = b.watchCount + (b.totalLikes * 2) + (b.totalComments * 3);
            return scoreB.compareTo(scoreA);
          });
        }
        yield sortedList;
      }
    });

/// Màn hình Hashtag Thống Nhất (/hashtag/:tag)
class HashtagScreen extends ConsumerStatefulWidget {
  final String tag;

  const HashtagScreen({super.key, required this.tag});

  @override
  ConsumerState<HashtagScreen> createState() => _HashtagScreenState();
}

class _HashtagScreenState extends ConsumerState<HashtagScreen>
    with SingleTickerProviderStateMixin {
  late TabController _tabController;
  final List<String> _sortOptions = ['Mới nhất', 'Thịnh hành'];

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: _sortOptions.length, vsync: this);
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final displayTag = widget.tag.startsWith('#')
        ? widget.tag
        : '#${widget.tag}';

    return Scaffold(
      appBar: AppBar(
        title: Text(displayTag),
        leading: BackButton(
          onPressed: () =>
              context.canPop() ? context.pop() : context.go('/home'),
        ),
        bottom: TabBar(
          controller: _tabController,
          tabs: _sortOptions.map((s) => Tab(text: s)).toList(),
        ),
      ),
      body: TabBarView(
        controller: _tabController,
        children: _sortOptions.map((sortOption) {
          final videosAsync = ref.watch(
            hashtagVideosProvider((tag: widget.tag, sort: sortOption)),
          );

          return videosAsync.when(
            data: (videos) {
              if (videos.isEmpty) {
                return Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.tag, size: 64, color: Colors.grey),
                      const SizedBox(height: 12),
                      Text('Chưa có video nào với hashtag $displayTag'),
                    ],
                  ),
                );
              }

              return Column(
                children: [
                  Container(
                    padding: const EdgeInsets.all(12),
                    color: AppColors.primary.withAlpha(20),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        const Icon(
                          Icons.video_collection,
                          color: AppColors.primary,
                          size: 18,
                        ),
                        const SizedBox(width: 6),
                        Text(
                          'Tổng số: ${videos.length} video $displayTag',
                          style: const TextStyle(
                            fontWeight: FontWeight.bold,
                            color: AppColors.primary,
                          ),
                        ),
                      ],
                    ),
                  ),

                  Expanded(
                    child: GridView.builder(
                      padding: const EdgeInsets.all(12),
                      gridDelegate:
                          const SliverGridDelegateWithFixedCrossAxisCount(
                            crossAxisCount: 3,
                            childAspectRatio: 3 / 4,
                            crossAxisSpacing: 4,
                            mainAxisSpacing: 4,
                          ),
                      itemCount: videos.length,
                      itemBuilder: (context, index) {
                        final video = videos[index];
                        final thumbUrl = video.thumbnailUri.isNotEmpty
                            ? video.thumbnailUri
                            : (video.videoUri.contains('cloudinary.com')
                                ? video.videoUri.replaceAll('.mp4', '.jpg')
                                : null);

                        return GestureDetector(
                          onTap: () => context.push('/video/${video.videoId}'),
                          child: Stack(
                            fit: StackFit.expand,
                            children: [
                              SafeImage(
                                imageUrl: thumbUrl,
                                width: double.infinity,
                                height: double.infinity,
                                fit: BoxFit.cover,
                                placeholderIcon: Icons.play_circle_outline,
                              ),
                              Positioned(
                                left: 4,
                                bottom: 4,
                                child: Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
                                  decoration: BoxDecoration(
                                    color: Colors.black54,
                                    borderRadius: BorderRadius.circular(4),
                                  ),
                                  child: Row(
                                    children: [
                                      const Icon(
                                        Icons.play_arrow,
                                        color: Colors.white,
                                        size: 12,
                                      ),
                                      const SizedBox(width: 2),
                                      Text(
                                        '${video.watchCount}',
                                        style: const TextStyle(
                                          color: Colors.white,
                                          fontSize: 10,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ],
                          ),
                        );
                      },
                    ),
                  ),
                ],
              );
            },
            loading: () => const ShimmerVideoGrid(),
            error: (err, stack) => Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text('Không tải được danh sách video: $err'),
                  const SizedBox(height: 8),
                  TextButton(
                    onPressed: () => ref.invalidate(
                      hashtagVideosProvider((tag: widget.tag, sort: sortOption)),
                    ),
                    child: const Text('Thử lại'),
                  ),
                ],
              ),
            ),
          );
        }).toList(),
      ),
    );
  }
}
