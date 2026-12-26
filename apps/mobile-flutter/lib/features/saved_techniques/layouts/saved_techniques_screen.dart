import '../../../core/router/detail_navigation.dart';
import 'package:toptop_flutter/core/router/auth_navigation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../../shared/widgets/safe_image.dart';
import '../../auth/providers/auth_provider.dart';
import '../../profile/providers/profile_provider.dart';
import '../repositories/saved_techniques_repository.dart';
import '../models/saved_technique_filter.dart';
import '../../video_feed/models/video_model.dart';

class SavedTechniquesScreen extends ConsumerWidget {
  const SavedTechniquesScreen({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final user = ref.watch(currentUserProvider);
    return Scaffold(
      appBar: DetailAppBar(title: const Text('Kho kỹ thuật')),
      body: user == null
          ? Center(
              child: TextButton(
                onPressed: () => requestAuthentication(context),
                child: const Text('Đăng nhập để xem kỹ thuật đã lưu'),
              ),
            )
          : ref
                .watch(savedTechniqueEntriesProvider(user.uid))
                .when(
                  loading: () =>
                      const Center(child: CircularProgressIndicator()),
                  error: (_, _) => Center(
                    child: TextButton(
                      onPressed: () => ref.invalidate(
                        savedTechniqueEntriesProvider(user.uid),
                      ),
                      child: const Text('Không tải được kho kỹ thuật. Thử lại'),
                    ),
                  ),
                  skipLoadingOnRefresh: false,
                  skipError: false,
                  data: (entries) => _SavedTechniqueBrowser(
                    key: ValueKey(user.uid),
                    userId: user.uid,
                    entries: entries,
                  ),
                ),
    );
  }
}

class _SavedTechniqueBrowser extends ConsumerStatefulWidget {
  const _SavedTechniqueBrowser({
    super.key,
    required this.userId,
    required this.entries,
  });
  final String userId;
  final List<SavedTechniqueEntry> entries;
  @override
  ConsumerState<_SavedTechniqueBrowser> createState() =>
      _SavedTechniqueBrowserState();
}

class _SavedTechniqueBrowserState
    extends ConsumerState<_SavedTechniqueBrowser> {
  final _query = TextEditingController();
  String? _crop;
  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final user = ref.watch(currentUserProvider);
    if (user == null || user.uid != widget.userId) {
      return const Center(child: Text('Phiên đăng nhập đã thay đổi.'));
    }
    if (widget.entries.isEmpty) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: Text(
            'Chưa có kỹ thuật đã lưu. Nhấn Lưu trên video để xem lại tại đây.',
          ),
        ),
      );
    }
    final crops =
        widget.entries
            .map((entry) => entry.video?.crop?.trim())
            .whereType<String>()
            .where((crop) => crop.isNotEmpty)
            .toSet()
            .toList()
          ..sort();
    final selectedCrop = crops.contains(_crop) ? _crop : null;
    final entries = widget.entries.where((entry) {
      final video = entry.video;
      return matchesSavedTechniqueFilter(
        query: _query.text,
        selectedCrop: selectedCrop,
        crop: video?.crop,
        available: video != null,
        searchFields: video == null
            ? const []
            : [
                video.description,
                video.crop ?? '',
                video.region ?? '',
                video.technicalTopic ?? '',
                video.growthStage ?? '',
                VideoModel.getTopicDisplayName(video.topic),
                ...video.hashtags,
              ],
      );
    }).toList();
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 4),
          child: TextField(
            controller: _query,
            decoration: InputDecoration(
              labelText: 'Tìm trong kho kỹ thuật',
              hintText: 'Tên kỹ thuật, cây trồng, khu vực',
              prefixIcon: const Icon(Icons.search),
              suffixIcon: _query.text.isEmpty
                  ? null
                  : IconButton(
                      tooltip: 'Xóa bộ lọc tìm kiếm',
                      icon: const Icon(Icons.clear),
                      onPressed: () => setState(() => _query.clear()),
                    ),
            ),
            onChanged: (_) => setState(() {}),
          ),
        ),
        if (crops.isNotEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  ChoiceChip(
                    label: const Text('Tất cả cây trồng'),
                    selected: selectedCrop == null,
                    onSelected: (_) => setState(() => _crop = null),
                  ),
                  for (final crop in crops)
                    Padding(
                      padding: const EdgeInsets.only(left: 8),
                      child: ChoiceChip(
                        label: Text(crop),
                        selected: selectedCrop == crop,
                        onSelected: (_) => setState(() => _crop = crop),
                      ),
                    ),
                ],
              ),
            ),
          ),
        Expanded(
          child: entries.isEmpty
              ? const Center(
                  child: Text('Không có kỹ thuật phù hợp với bộ lọc.'),
                )
              : ListView.builder(
                  padding: const EdgeInsets.all(12),
                  itemCount: entries.length,
                  itemBuilder: (context, index) {
                    final entry = entries[index];
                    final video = entry.video;
                    final author = video == null
                        ? null
                        : ref
                              .watch(userProfileStreamProvider(video.authorId))
                              .valueOrNull;
                    return Card(
                      clipBehavior: Clip.antiAlias,
                      child: InkWell(
                        onTap: video == null
                            ? null
                            : () => context.push('/video/${entry.id}'),
                        child: Padding(
                          padding: const EdgeInsets.all(12),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Stack(
                                alignment: Alignment.center,
                                children: [
                                  SafeImage(
                                    imageUrl: video?.thumbnailUri,
                                    width: 92,
                                    height: 124,
                                    borderRadius: BorderRadius.circular(10),
                                    placeholderIcon: Icons.menu_book_outlined,
                                  ),
                                  if (video != null)
                                    const CircleAvatar(
                                      radius: 16,
                                      backgroundColor: Colors.black54,
                                      child: Icon(
                                        Icons.play_arrow_rounded,
                                        color: Colors.white,
                                        size: 22,
                                      ),
                                    ),
                                ],
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      video?.description.isNotEmpty == true
                                          ? video!.description
                                          : entry.message ?? 'Video kỹ thuật',
                                      maxLines: 3,
                                      overflow: TextOverflow.ellipsis,
                                      style: Theme.of(
                                        context,
                                      ).textTheme.titleSmall,
                                    ),
                                    if (video != null) ...[
                                      const SizedBox(height: 8),
                                      Wrap(
                                        spacing: 4,
                                        runSpacing: 4,
                                        children: [
                                          const Text('Video • Đã lưu'),
                                          if (video.crop?.isNotEmpty == true)
                                            Text(video.crop!),
                                          if (video
                                                  .technicalTopic
                                                  ?.isNotEmpty ==
                                              true)
                                            Text(video.technicalTopic!),
                                        ],
                                      ),
                                      const SizedBox(height: 6),
                                      Text(
                                        '@${author?.username ?? video.username}',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: Theme.of(
                                          context,
                                        ).textTheme.bodySmall,
                                      ),
                                    ] else
                                      TextButton(
                                        onPressed: () => ref.invalidate(
                                          savedTechniqueEntriesProvider(
                                            user.uid,
                                          ),
                                        ),
                                        child: const Text('Tải lại'),
                                      ),
                                  ],
                                ),
                              ),
                              IconButton(
                                tooltip: 'Bỏ lưu',
                                icon: const Icon(
                                  Icons.bookmark_remove_outlined,
                                ),
                                onPressed: () async {
                                  try {
                                    await ref
                                        .read(savedTechniquesRepositoryProvider)
                                        .removeSavedTechnique(
                                          user.uid,
                                          entry.id,
                                        );
                                  } catch (_) {
                                    if (context.mounted) {
                                      ScaffoldMessenger.of(
                                        context,
                                      ).showSnackBar(
                                        const SnackBar(
                                          content: Text(
                                            'Không thể bỏ lưu. Vui lòng thử lại.',
                                          ),
                                        ),
                                      );
                                    }
                                  }
                                },
                              ),
                            ],
                          ),
                        ),
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }
}
